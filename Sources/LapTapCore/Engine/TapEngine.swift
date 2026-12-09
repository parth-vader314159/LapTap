import Foundation

/// What happened to one candidate tap.
public struct TapOutcome: Sendable, Identifiable, Equatable {
    public enum Result: Sendable, Equatable {
        /// A tap on `zone`, confident enough to act on.
        case accepted(zone: Int, confidence: Double)
        /// Rejected; `guess` is the most likely zone when the classifier got that far.
        case rejected(RejectionReason, guess: Int?)
        /// Calibration is running: the event is handed to the calibration session instead.
        case calibration
    }

    public var id: UUID = UUID()
    public var date: Date
    public var triggerTime: Double
    public var latency: Double
    public var result: Result
    public var measures: ValidationMeasures
    public var probabilities: [Int: Double]
    public var novelty: Double?
    public var window: TapWindow
    /// Second/third tap of a multi-tap gesture (see `DetectedEvent.followUp`).
    public var followUp = false

    public var acceptedZone: Int? { if case .accepted(let z, _) = result { z } else { nil } }

    public init(date: Date, triggerTime: Double, latency: Double, result: Result, measures: ValidationMeasures,
                probabilities: [Int: Double], novelty: Double?, window: TapWindow) {
        self.date = date; self.triggerTime = triggerTime; self.latency = latency; self.result = result
        self.measures = measures; self.probabilities = probabilities; self.novelty = novelty; self.window = window
    }

    public static func == (a: TapOutcome, b: TapOutcome) -> Bool { a.id == b.id }
}

public enum EngineMode: Sendable, Equatable {
    case paused
    case live
    /// Every validated event becomes a calibration candidate (OS-input and lid gates still apply).
    case calibrating
}

/// The whole recognition pipeline as one value type: detector → gates → zone model → decision.
/// Owns no threads and no OS resources, so it runs identically live, in replay and in tests.
public struct TapEngine: Sendable {
    public private(set) var detector: StreamingDetector
    public var model: ZoneModel?
    public var mode: EngineMode = .paused
    public var enabledZones: Set<Int> = []
    /// Per-zone confidence adjustment (−1…+1) from zone sensitivity.
    public var zoneSensitivity: [Int: Double] = [:]
    public var minConfidence: Double = 0.6
    public var noveltyLimit: Double = 2.5
    public var inputGate: InputGate? = InputGate()
    public var lidGate = true
    /// Palm-rest zone ids (experimental). Body taps jolt rather than twist the Mac, so the lid-tap physics
    /// check rejects them; for these zones a stricter classifier decision stands in for it (see `decide`).
    public var bodyZones: Set<Int> = []
    public static let bodyMinConfidence = 0.85
    /// Real-tap open-set data: a 2.0 limit keeps ~94 % of familiar taps (1.5 only ~86 %), see docs/02.
    public static let bodyMaxNovelty = 2.0
    /// Validator verdicts a palm-rest tap is expected to get (they describe a bump, not a lid tap).
    public static let bodyTolerated: Set<RejectionReason> = [.translational, .highFrequency, .tooSoft, .notATap]
    private var lidHistory: [(t: Double, deg: Int)] = []
    /// Tap gestures: with no side model every validated tap is accepted (zone 0), with one the zone is the
    /// side (0 left, 1 right); follow-up taps are accepted after the input/lid gates only.
    public var gestureMode = false
    /// Recognise lid nudges (gesture mode, live only).
    public var lidNudges = false
    private var nudge = LidNudgeDetector()

    public init(config: DetectorConfig, sampleRate: Double = 800) {
        detector = StreamingDetector(config: config, sampleRate: sampleRate)
    }

    public mutating func update(config: DetectorConfig) { detector.update(config: config) }

    /// Feed a lid-angle reading; returns a lid nudge when one completes.
    @discardableResult
    public mutating func noteLidAngle(_ degrees: Int, at t: Double) -> LidGesture? {
        let g: LidGesture? = gestureMode && lidNudges && mode == .live ? nudge.add(degrees, at: t) : nil
        if let last = lidHistory.last, last.deg == degrees, t - last.t < 0.5 { return g }
        lidHistory.append((t, degrees))
        if lidHistory.count > 64 { lidHistory.removeFirst(lidHistory.count - 32) }
        return g
    }

    private func lidMoved(around t: Double) -> Bool {
        let recent = lidHistory.filter { $0.t >= t - 0.6 && $0.t <= t + 0.2 }.map(\.deg)
        guard let lo = recent.min(), let hi = recent.max() else { return false }
        return hi - lo >= 2
    }

    /// Feed one sensor sample. `inputTimes` is consulted only when an event is decided (rare), so callers
    /// pass a closure rather than a snapshot.
    public mutating func process(_ s: MotionSample, inputTimes: () -> [Double] = { [] }) -> TapOutcome? {
        guard mode != .paused else {
            _ = detector.process(s)   // keep filters and the noise floor warm
            return nil
        }
        guard let e = detector.process(s) else { return nil }
        let o = decide(e, inputTimes: inputTimes())
        if e.provisional {
            // Two-stage decision: act now only on a clear accept; anything else waits for the full window.
            guard o.acceptedZone != nil else { return nil }
            detector.confirmProvisional()
        }
        return o
    }

    public func decide(_ e: DetectedEvent, inputTimes: [Double]) -> TapOutcome {
        func outcome(_ r: TapOutcome.Result, _ p: ZonePrediction? = nil) -> TapOutcome {
            var probs: [Int: Double] = [:]
            if let p, let m = model { for (i, z) in m.zones.enumerated() where i < p.probabilities.count { probs[z] = p.probabilities[i] } }
            var o = TapOutcome(date: Date(), triggerTime: e.triggerTime, latency: e.latency, result: r, measures: e.measures,
                               probabilities: probs, novelty: p?.novelty, window: e.window)
            o.followUp = e.followUp
            return o
        }
        if let gate = inputGate, gate.blocks(trigger: e.triggerTime, times: inputTimes) { return outcome(.rejected(.inputActivity, guess: nil)) }
        if lidGate, lidMoved(around: e.triggerTime) { return outcome(.rejected(.lidMoving, guess: nil)) }
        if e.followUp {
            // Only meaningful as part of a gesture under way; the sequencer decides.
            return outcome(mode == .calibrating ? .rejected(.alreadyMoving, guess: nil) : .accepted(zone: 0, confidence: 1))
        }
        if let r = e.rejection {
            // During calibration a too-soft tap is still reported so the user gets "a little firmer" feedback.
            if mode == .calibrating, r == .tooSoft { return outcome(.calibration) }
            // A bump-like event may still be a palm-rest tap: only the classifier can tell, so it must be a
            // confident, familiar match to a body zone. Otherwise the validator's verdict stands.
            if mode == .live, !bodyZones.isEmpty, Self.bodyTolerated.contains(r), let model {
                let p = model.predict(e.window)
                if p.zone == ZoneModel.knockZone { return outcome(.rejected(.deskKnock, guess: nil), p) }
                if bodyZones.contains(p.zone), let accepted = judge(p) { return outcome(accepted, p) }
            }
            return outcome(.rejected(r, guess: nil))
        }
        if mode == .calibrating { return outcome(.calibration) }
        guard let model else { return outcome(gestureMode ? .accepted(zone: 0, confidence: 1) : .rejected(.uncertain, guess: nil)) }
        let p = model.predict(e.window)
        return outcome(judge(p) ?? .rejected(.uncertain, guess: p.zone), p)
    }

    /// The decision for a classified event (nil only for a rejected body-zone candidate).
    func judge(_ p: ZonePrediction) -> TapOutcome.Result? {
        if p.zone == ZoneModel.knockZone { return .rejected(.deskKnock, guess: nil) }
        let body = bodyZones.contains(p.zone)
        let novelty = body ? min(noveltyLimit, Self.bodyMaxNovelty) : noveltyLimit
        if p.novelty > novelty { return body ? nil : .rejected(.unfamiliar, guess: p.zone) }
        // Zone sensitivity shifts the confidence bar: +1 → 0.2 lower, −1 → 0.2 higher.
        var bar = min(0.9, max(0.4, minConfidence - 0.2 * (zoneSensitivity[p.zone] ?? 0)))
        if body { bar = max(bar, Self.bodyMinConfidence) }
        if p.confidence < bar { return body ? nil : .rejected(.uncertain, guess: p.zone) }
        if !enabledZones.isEmpty, !enabledZones.contains(p.zone) { return .rejected(.zoneOff, guess: p.zone) }
        return .accepted(zone: p.zone, confidence: p.confidence)
    }

    public var status: DetectorStatus { detector.status }
    public func recentMagnitudes(count: Int, step: Int = 4) -> [Double] { detector.recentMagnitudes(count: count, step: step) }
}
