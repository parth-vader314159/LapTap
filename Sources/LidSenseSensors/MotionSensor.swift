import Foundation
import IOKit
import IOKit.hid
import LidSenseCore
import os

public enum MachClock {
    public static let tick: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom) / 1e9
    }()
    public static func now() -> Double { Double(mach_absolute_time()) * tick }
}

let sensorLog = Logger(subsystem: "app.lidsense", category: "sensor")

/// What this Mac offers, discoverable without any permission (registry lookups only).
public struct HardwareReport: Sendable, Equatable {
    public var model: String
    public var hasAccelerometer: Bool
    public var hasGyroscope: Bool
    public var hasLidAngle: Bool
    public var isAppleSilicon: Bool

    public var isSupported: Bool { hasGyroscope && hasAccelerometer }

    public var explanation: String {
        if isSupported { return "Motion sensor found" }
        if !isAppleSilicon { return "This Mac has an Intel processor. LapTap needs an Apple silicon MacBook with a built-in motion sensor." }
        return "No motion sensor found. It's built into MacBook Air and MacBook Pro models with M2 or later, and the 14″/16″ MacBook Pro with M1 Pro or M1 Max — not the M1 MacBook Air, the 13″ M1 MacBook Pro, or desktop Macs."
    }

    public static func probe() -> HardwareReport {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        let model = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        var accel = false, gyro = false, lid = false
        for s in IOServices.matching("AppleSPUHIDDevice") {
            let page = IOServices.int(s, "PrimaryUsagePage"), usage = IOServices.int(s, "PrimaryUsage")
            if page == 0xFF00, usage == 3 { accel = true }
            if page == 0xFF00, usage == 9 { gyro = true }
            if page == 0x20, usage == 0x8A { lid = true }
            IOObjectRelease(s)
        }
        #if arch(arm64)
        let arm = true
        #else
        let arm = false
        #endif
        return HardwareReport(model: model, hasAccelerometer: accel, hasGyroscope: gyro, hasLidAngle: lid, isAppleSilicon: arm)
    }
}

enum IOServices {
    static func matching(_ className: String) -> [io_service_t] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [io_service_t] = []
        while case let s = IOIteratorNext(it), s != 0 { out.append(s) }
        return out
    }

    static func int(_ s: io_service_t, _ key: String) -> Int? {
        (IORegistryEntryCreateCFProperty(s, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
    }
}

public enum SensorState: Sendable, Equatable {
    case stopped
    case starting
    case running
    /// Devices exist but opening them failed — almost always the Input Monitoring permission.
    case permissionDenied
    case unsupported(String)
    case stalled
}

/// Reads the undocumented Bosch IMU (accelerometer + gyroscope, ~800 Hz) and the lid-angle sensor via
/// IOKit HID. Public findings this relies on: yamete, olvvier/apple-silicon-accelerometer,
/// LidAngleSensor, and the LidTap research notes.
///
/// Threading: one dedicated thread owns the run loop and the devices; `onSample` is called on it for every
/// report, so the consumer must be fast and non-blocking (the detector is O(1) per sample).
public final class MotionSensor: @unchecked Sendable {
    /// Called on the sensor thread.
    public var onSample: (@Sendable (MotionSample) -> Void)?
    public var onStateChange: (@Sendable (SensorState) -> Void)?

    private let lock = OSAllocatedUnfairLock()
    private var _state: SensorState = .stopped
    private var _lidAngle: Int?
    private var _stop = false
    private var _reopenRequested = false
    private var thread: Thread?

    // Sensor-thread state.
    private var devices: [IOHIDDevice] = []
    private var lidDevice: IOHIDDevice?
    private var boxes: [CallbackBox] = []
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    fileprivate var lastReport = 0.0

    public init() {}

    public var state: SensorState { lock.withLock { _state } }
    public var lidAngle: Int? { lock.withLock { _lidAngle } }

    public func start() {
        lock.withLock { _stop = false }
        guard thread == nil else { return }
        setState(.starting)
        let t = Thread { [weak self] in self?.run() }
        t.name = "LapTap.Motion"
        t.qualityOfService = .userInteractive
        t.start()
        thread = t
    }

    /// Stops streaming and releases the devices (the thread exits within ~50 ms).
    public func stop() {
        lock.withLock { _stop = true }
        thread = nil
    }

    public func requestReopen() { lock.withLock { _reopenRequested = true } }

    private func setState(_ s: SensorState) {
        let changed = lock.withLock { () -> Bool in
            defer { _state = s }
            return _state != s
        }
        if changed { onStateChange?(s) }
    }

    private func run() {
        openAll()
        var lastReopen = MachClock.now()
        lastReport = MachClock.now()
        var lidBuf = [UInt8](repeating: 0, count: 8)
        var lidPoll = 0
        while !lock.withLock({ _stop }) {
            if devices.isEmpty { Thread.sleep(forTimeInterval: 0.05) } else { CFRunLoopRunInMode(.defaultMode, 0.05, false) }
            let now = MachClock.now()
            let requested = lock.withLock { () -> Bool in defer { _reopenRequested = false }; return _reopenRequested }
            // Watchdog: reports stop after sleep/wake or when another process powers the hub down.
            if requested || (!devices.isEmpty && now - lastReport > 2.0 && now - lastReport < 1e9 && now - lastReopen > 4) {
                if !requested { setState(.stalled) }
                sensorLog.notice("Reopening motion sensor")
                lastReopen = now
                closeAll()
                openAll()
                lastReport = now
            }
            lidPoll += 1
            if lidPoll % 2 == 0, let lid = lidDevice {
                var len: CFIndex = lidBuf.count
                if IOHIDDeviceGetReport(lid, kIOHIDReportTypeFeature, 1, &lidBuf, &len) == kIOReturnSuccess, len >= 3 {
                    let angle = Int(lidBuf[1]) | Int(lidBuf[2]) << 8
                    lock.withLock { _lidAngle = angle }
                }
            }
            if state == .stalled, now - lastReport < 0.5 { setState(.running) }
        }
        closeAll()
        setState(.stopped)
    }

    private final class CallbackBox {
        weak var sensor: MotionSensor?
        let kind: SensorKind
        init(_ s: MotionSensor, _ k: SensorKind) { sensor = s; kind = k }
    }

    private func openAll() {
        // Wake the sensor hub: must be set on the driver services before the devices are opened.
        for driver in IOServices.matching("AppleSPUHIDDriver") {
            for (k, v) in [("SensorPropertyReportingState", 1), ("SensorPropertyPowerState", 1), ("ReportInterval", 1000)] {
                IORegistryEntrySetCFProperty(driver, k as CFString, NSNumber(value: v))
            }
            IOObjectRelease(driver)
        }
        guard let loop = CFRunLoopGetCurrent() else { return }
        var sawMotionDevice = false, openFailed = false
        var have: Set<SensorKind> = []
        for service in IOServices.matching("AppleSPUHIDDevice") {
            defer { IOObjectRelease(service) }
            let page = IOServices.int(service, "PrimaryUsagePage"), usage = IOServices.int(service, "PrimaryUsage")
            if page == 0x20, usage == 0x8A, lidDevice == nil {
                if let dev = IOHIDDeviceCreate(kCFAllocatorDefault, service),
                   IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess { lidDevice = dev }
                continue
            }
            guard page == 0xFF00, usage == 3 || usage == 9 else { continue }
            let kind: SensorKind = usage == 3 ? .accel : .gyro
            sawMotionDevice = true
            guard !have.contains(kind), IOServices.int(service, "MaxInputReportSize") == 22 else { continue }
            guard let dev = IOHIDDeviceCreate(kCFAllocatorDefault, service) else { continue }
            // Never seize: other system clients share these reports.
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { openFailed = true; continue }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
            let box = CallbackBox(self, kind)
            boxes.append(box)
            buffers.append(buffer)
            devices.append(dev)
            have.insert(kind)
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(dev, buffer, 64, { ctx, _, _, _, _, report, length, timestamp in
                guard let ctx, length == 22 else { return }
                let box = Unmanaged<CallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                guard let sensor = box.sensor else { return }
                @inline(__always) func q16(_ o: Int) -> Double {
                    Double(Int32(littleEndian: UnsafeRawPointer(report + o).loadUnaligned(as: Int32.self))) / 65536
                }
                let t = Double(timestamp) * MachClock.tick
                sensor.lastReport = t
                sensor.onSample?(MotionSample(box.kind, t: t, v: Vec3(q16(6), q16(10), q16(14))))
            }, Unmanaged.passUnretained(box).toOpaque())
            IOHIDDeviceScheduleWithRunLoop(dev, loop, CFRunLoopMode.defaultMode.rawValue)
        }
        if have.contains(.gyro) {
            setState(.running)
        } else if openFailed {
            setState(.permissionDenied)
        } else if !sawMotionDevice {
            setState(.unsupported(HardwareReport.probe().explanation))
        } else {
            setState(.unsupported("The motion sensor reports an unexpected format."))
        }
    }

    private func closeAll() {
        let loop = CFRunLoopGetCurrent()
        for dev in devices {
            if let loop { IOHIDDeviceUnscheduleFromRunLoop(dev, loop, CFRunLoopMode.defaultMode.rawValue) }
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if let lid = lidDevice { IOHIDDeviceClose(lid, IOOptionBits(kIOHIDOptionsTypeNone)) }
        devices = []
        lidDevice = nil
        // Safe to free: callbacks only run on this thread's run loop, which the devices just left.
        boxes = []
        for b in buffers { b.deallocate() }
        buffers = []
    }
}
