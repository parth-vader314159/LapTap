import Foundation
import LidSenseCore
import LidSenseSensors
import os

/// Connects the motion sensor thread to the tap engine and hands outcomes to the main actor.
///
/// Per sample: one uncontended unfair-lock acquire + O(1) detector work, no allocation. The main thread
/// touches the engine only to reconfigure it or to read a status snapshot for drawing.
final class SensorPipeline: @unchecked Sendable {
    private let sensor = MotionSensor()
    private let engineLock: OSAllocatedUnfairLock<TapEngine>
    let inputLog = InputLog()
    private lazy var inputMonitor = InputMonitor(log: inputLog)
    private var lidCounter = 0   // sensor thread only

    /// Called on the main actor.
    var onOutcome: (@MainActor (TapOutcome) -> Void)?
    var onState: (@MainActor (SensorState) -> Void)?
    /// Lid nudges (recognised from the lid-angle sensor).
    var onLidGesture: (@MainActor (LidGesture) -> Void)?

    init(config: DetectorConfig) {
        engineLock = OSAllocatedUnfairLock(initialState: TapEngine(config: config))
        sensor.onStateChange = { [weak self] state in
            Task { @MainActor in self?.onState?(state) }
        }
        sensor.onSample = { [weak self] s in self?.handle(s) }
    }

    private func handle(_ s: MotionSample) {
        if s.kind == .gyro {
            lidCounter &+= 1
            if lidCounter % 80 == 0, let deg = sensor.lidAngle,
               let g = engineLock.withLock({ $0.noteLidAngle(deg, at: s.t) }) {
                Task { @MainActor [weak self] in self?.onLidGesture?(g) }
            }
        }
        let log = inputLog
        let outcome = engineLock.withLock { engine in
            engine.process(s) { log.snapshot(since: s.t - 1) }
        }
        if let outcome {
            Task { @MainActor [weak self] in self?.onOutcome?(outcome) }
        }
    }

    func start() {
        sensor.start()
        inputMonitor.start()
    }

    func stop() {
        sensor.stop()
        inputMonitor.stop()
    }

    func restartInputMonitor() { inputMonitor.start() }
    var inputMonitorIsPrecise: Bool { inputMonitor.usesEventTap }
    var state: SensorState { sensor.state }
    var lidAngle: Int? { sensor.lidAngle }
    func reopenSensor() { sensor.requestReopen() }

    func configure(_ change: @Sendable (inout TapEngine) -> Void) { engineLock.withLock { change(&$0) } }

    struct Snapshot: Sendable {
        var status: DetectorStatus
        var magnitudes: [Double]
    }

    func snapshot(points: Int = 240) -> Snapshot {
        engineLock.withLock { Snapshot(status: $0.status, magnitudes: $0.recentMagnitudes(count: points, step: 4)) }
    }
}
