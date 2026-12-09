import ApplicationServices
import CoreGraphics
import Foundation
import LidSenseCore

/// Feeds keyboard / click / scroll times (host clock) into an `InputLog` for the tap engine's input gate.
///
/// Preferred: a listen-only CGEventTap (exact timestamps; covered by the Input Monitoring permission the
/// motion sensor already needs). Fallback: polling the system's per-type event counters, which needs no
/// permission at all and is accurate to the 20 ms poll interval. Event *contents* are never read or stored —
/// only the time and the coarse kind.
public final class InputMonitor: @unchecked Sendable {
    public let log: InputLog
    public private(set) var usesEventTap = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: DispatchSourceTimer?
    private var lastCounters: [UInt32] = []

    static let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp,
                                       .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]

    public init(log: InputLog) { self.log = log }

    public func start() {
        stop()
        let mask = Self.types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        if CGPreflightListenEventAccess(),
           let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                       eventsOfInterest: mask, callback: { _, type, event, user in
               let monitor = Unmanaged<InputMonitor>.fromOpaque(user!).takeUnretainedValue()
               if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                   if let t = monitor.tap { CGEvent.tapEnable(tap: t, enable: true) }
               } else {
                   // CGEvent timestamps are mach-clock nanoseconds: the same clock as the sensor reports.
                   monitor.log.record(event.timestamp > 0 ? Double(event.timestamp) / 1e9 : MachClock.now())
               }
               return Unmanaged.passUnretained(event)
           }, userInfo: Unmanaged.passUnretained(self).toOpaque()) {
            self.tap = tap
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            usesEventTap = true
            return
        }
        usesEventTap = false
        lastCounters = counters()
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(5))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = self.counters()
            if now != self.lastCounters { self.log.record(MachClock.now()) }
            self.lastCounters = now
        }
        t.resume()
        timer = t
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        timer?.cancel()
        timer = nil
    }

    private func counters() -> [UInt32] { Self.types.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) } }
}

/// Permission state, queried without prompting.
public enum Permissions {
    /// Needed to read the motion sensor (and for exact typing timestamps).
    public static var inputMonitoring: Bool { CGPreflightListenEventAccess() }
    /// Needed only for actions that press keys (desktops, media keys, keyboard shortcuts, New Note).
    public static var accessibility: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt (once per app; afterwards macOS only lists the app in System Settings).
    public static func requestInputMonitoring() { _ = CGRequestListenEventAccess() }
    public static func requestAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    public static let inputMonitoringSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
    public static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
}
