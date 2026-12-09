import CoreGraphics
import Foundation
import LidSenseCore
import LidSenseSensors

// lidrec — development-only sensor recorder. Captures labelled, timestamped accelerometer + gyroscope
// streams into `.lsrec` bundles that `lidbench` replays through every detector variant.
//
//   lidrec probe                                   hardware + live sample rates
//   lidrec idle     --seconds 30 --out idle.lsrec  label everything as idle
//   lidrec taps     --grid 2x2|regions --per-zone 10 --out taps.lsrec [--surface desk]
//   lidrec negative --category typing --seconds 60 --out typing.lsrec
//
// Recordings stay on this Mac. Nothing is uploaded.

final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [MotionSample] = []
    private var lid: [LidAngleReading] = []
    private var input: [InputEventRecord] = []
    func addInput(_ r: InputEventRecord) { lock.lock(); input.append(r); lock.unlock() }
    func inputs() -> [InputEventRecord] { lock.lock(); defer { lock.unlock() }; return input }
    var gyroCount = 0, accelCount = 0
    func add(_ s: MotionSample) {
        lock.lock(); samples.append(s)
        if s.kind == .gyro { gyroCount += 1 } else { accelCount += 1 }
        lock.unlock()
    }
    func addLid(_ r: LidAngleReading) { lock.lock(); lid.append(r); lock.unlock() }
    func snapshot() -> ([MotionSample], [LidAngleReading]) { lock.lock(); defer { lock.unlock() }; return (samples, lid) }
    func counts() -> (Int, Int) { lock.lock(); defer { lock.unlock() }; return (gyroCount, accelCount) }
}

func arg(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: "--\(name)"), i + 1 < a.count else { return nil }
    return a[i + 1]
}

func fail(_ msg: String) -> Never { FileHandle.standardError.write((msg + "\n").data(using: .utf8)!); exit(1) }

func osVersion() -> String { ProcessInfo.processInfo.operatingSystemVersionString }

let mode = CommandLine.arguments.dropFirst().first ?? "help"
let hw = HardwareReport.probe()
let sensor = MotionSensor()
let collector = Collector()

func startSensor() {
    guard hw.isSupported else { fail(hw.explanation) }
    sensor.onSample = { collector.add($0) }
    sensor.start()
    let deadline = Date().addingTimeInterval(3)
    while Date() < deadline {
        if collector.counts().0 > 50 { return }
        if sensor.state == .permissionDenied {
            fail("Could not open the motion sensor. Grant Input Monitoring to the app running lidrec (System Settings › Privacy & Security › Input Monitoring), then retry.")
        }
        Thread.sleep(forTimeInterval: 0.05)
    }
    fail("No motion data arrived within 3 s (state: \(sensor.state)). Input Monitoring is the usual cause.")
}

/// System-wide event counters need no permission; a counter change means that input happened in the
/// last poll interval (≤ 10 ms), which is precise enough to label typing/clicking around a trigger.
let counterTypes: [(InputEventRecord.Kind, [CGEventType])] = [
    (.key, [.keyDown, .keyUp, .flagsChanged]),
    (.click, [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]),
    (.scroll, [.scrollWheel]),
    (.pointer, [.mouseMoved, .leftMouseDragged]),
]
func counters() -> [UInt32] { counterTypes.flatMap { $0.1.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) } } }

func pollLid(until end: Date) {
    var last = counters()
    var tick = 0
    while Date() < end {
        let now = counters()
        var i = 0
        for (kind, types) in counterTypes {
            if (0..<types.count).contains(where: { now[i + $0] != last[i + $0] }) { collector.addInput(InputEventRecord(t: MachClock.now(), kind: kind)) }
            i += types.count
        }
        last = now
        tick += 1
        if tick % 10 == 0, let a = sensor.lidAngle { collector.addLid(LidAngleReading(t: MachClock.now(), degrees: a)) }
        Thread.sleep(forTimeInterval: 0.01)
    }
}

func save(name: String, labels: [LabelInterval], grid: ZoneGrid? = nil) {
    sensor.stop()
    Thread.sleep(forTimeInterval: 0.2)
    let (samples, lid) = collector.snapshot()
    let g = samples.filter { $0.kind == .gyro }, a = samples.filter { $0.kind == .accel }
    func rate(_ s: [MotionSample]) -> Double? { s.count > 1 ? Double(s.count - 1) / (s.last!.t - s.first!.t) : nil }
    var meta = RecordingMeta(name: name, source: .hardware, hardwareModel: hw.model, osVersion: osVersion(),
                             gyroRate: rate(g), accelRate: rate(a), grid: grid, surface: arg("surface"),
                             lidAngle: lid.last?.degrees, notes: arg("notes"), labels: labels, lidAngles: lid)
    meta.inputEvents = collector.inputs()
    let out = URL(fileURLWithPath: arg("out") ?? "\(name).lsrec")
    do { try Recording(meta: meta, samples: samples).write(to: out) } catch { fail("Could not write \(out.path): \(error)") }
    print(String(format: "Saved %@ — %d gyro @ %.1f Hz, %d accel @ %.1f Hz, %d labels, %d input events",
                 out.path, g.count, rate(g) ?? 0, a.count, rate(a) ?? 0, labels.count, meta.inputEvents?.count ?? 0))
}

switch mode {
case "probe":
    print("Model: \(hw.model)  accel: \(hw.hasAccelerometer)  gyro: \(hw.hasGyroscope)  lid: \(hw.hasLidAngle)")
    print(hw.explanation)
    guard hw.isSupported else { exit(0) }
    startSensor()
    Thread.sleep(forTimeInterval: 2)
    let (g, a) = collector.counts()
    let (samples, _) = collector.snapshot()
    let span = (samples.last?.t ?? 0) - (samples.first?.t ?? 0)
    print(String(format: "Streaming: gyro %.1f Hz, accel %.1f Hz, lid %@°", Double(g) / span, Double(a) / span,
                 sensor.lidAngle.map(String.init) ?? "–"))
    sensor.stop()

case "idle", "negative":
    let seconds = Double(arg("seconds") ?? "30") ?? 30
    var category = EventCategory.idle
    if mode == "negative" {
        guard let c = EventCategory(rawValue: arg("category") ?? ""), c != .tap else {
            fail("--category must be one of: " + EventCategory.allCases.filter { $0 != .tap }.map(\.rawValue).joined(separator: ", "))
        }
        category = c
    }
    startSensor()
    print("Recording \(category.title.lowercased()) for \(Int(seconds)) s…")
    let t0 = MachClock.now()
    pollLid(until: Date().addingTimeInterval(seconds))
    save(name: arg("name") ?? mode, labels: [LabelInterval(start: t0, end: MachClock.now(), category: category)])

case "taps":
    let grid: ZoneGrid
    if arg("grid") == "regions" {
        grid = .regions   // lid edges, palm rests and the strip above the keys
    } else {
        let parts = (arg("grid") ?? "2x2").split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2 else { fail("--grid like 2x2, or regions") }
        grid = ZoneGrid(rows: parts[0], cols: parts[1])
    }
    let perZone = Int(arg("per-zone") ?? "10") ?? 10
    var order: [Int] = []
    for _ in 0..<perZone { order += grid.zones.shuffled() }
    startSensor()
    print("Tap the named zone once when prompted. Keep your hands off the keyboard and trackpad.")
    Thread.sleep(forTimeInterval: 2)
    var labels: [LabelInterval] = []
    for (i, zone) in order.enumerated() {
        print("[\(i + 1)/\(order.count)] Tap \(grid.name(of: zone).uppercased()) now")
        print("\u{07}", terminator: "")
        fflush(stdout)
        let start = MachClock.now()
        pollLid(until: Date().addingTimeInterval(2.2))
        labels.append(LabelInterval(start: start, end: start + 2.0, category: .tap, zone: zone))
    }
    save(name: arg("name") ?? "taps-\(grid.id)", labels: labels, grid: grid)

default:
    print("""
    lidrec probe | idle | taps | negative   (see source header for options)
    """)
}
