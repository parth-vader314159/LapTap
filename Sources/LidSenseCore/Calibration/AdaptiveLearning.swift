import Foundation

/// How LapTap learns from everyday taps.
public struct LearningPolicy: Equatable, Sendable {
    /// Only taps the model was this sure about.
    public var minConfidence = 0.9
    /// Novelty limit for learning; nil = whatever the live rules accept. 1.5 keeps wrong actions at the
    /// no-learning level on REAL replayed taps (2.0 or none: slightly more wrong actions), `lidbench learning`.
    public var maxNovelty: Double? = 1.5
    /// Learned taps kept per zone (oldest replaced first, so the model follows how you tap now).
    public var perZoneCap = 15
    /// A tap that was ignored as unfamiliar/uncertain, followed quickly by an accepted tap on the zone it was
    /// guessed as, was a real tap the model didn't know well enough: learn it with that zone.
    public var learnRetries = true
    public var retryWindow = 3.0

    public init() {}

    public static let standard = LearningPolicy()
    /// Before 2026-12: very familiar taps only, six per zone, zone layouts only.
    public static let previous: LearningPolicy = {
        var p = LearningPolicy(); p.maxNovelty = 1.0; p.perZoneCap = 6; p.learnRetries = false; return p
    }()
}

/// Gradual, guarded improvement of a calibration from everyday taps.
///
/// Drift is the risk of any self-training system: a misread tap that is learned makes the next misread more
/// likely. The guards: (1) only taps the model was very sure about, or a missed tap confirmed by the user's
/// immediate retry; (2) a per-zone cap with oldest-first replacement; (3) a drift check — learned taps are
/// kept only if the model including them still classifies the user's own calibration taps (leave-one-out) at
/// least as well as before; (4) the user can clear learned taps at any time.
/// REAL taps replayed through this policy: `lidbench learning`.
public enum AdaptiveLearning {
    public static var perZoneCap: Int { LearningPolicy.standard.perZoneCap }

    public static func shouldConsider(confidence: Double, novelty: Double?, noveltyLimit: Double,
                                      policy: LearningPolicy = .standard) -> Bool {
        confidence >= policy.minConfidence && (novelty ?? .infinity) <= min(policy.maxNovelty ?? noveltyLimit, noveltyLimit)
    }

    /// Whether an ignored tap counts as a retry of the accepted tap on `zone` that followed it.
    public static func isRetry(ignored reason: RejectionReason, guess: Int?, at t0: Double, acceptedZone zone: Int, at t: Double,
                               policy: LearningPolicy = .standard) -> Bool {
        policy.learnRetries && (reason == .unfamiliar || reason == .uncertain) && guess == zone && t > t0 && t - t0 <= policy.retryWindow
    }

    /// Returns the updated calibration if the taps were learned, nil if declined. When several taps are offered
    /// and together they fail the drift check, the last one alone is tried.
    public static func learn(_ taps: [(window: TapWindow, zone: Int)], into cal: Calibration, options: ModelOptions,
                             policy: LearningPolicy = .standard) -> Calibration? {
        guard !taps.isEmpty else { return nil }
        // Taught knocks count as calibration taps too: a learned tap must not make knocks look like taps.
        let original = cal.samples + (cal.knocks.count >= Calibration.knocksNeeded ? cal.knocks : [])
        let before = looAccuracy(original: original, extra: cal.learned, options: options)
        func attempt(_ ts: [(window: TapWindow, zone: Int)]) -> Calibration? {
            var learned = cal.learned
            for t in ts {
                let same = learned.indices.filter { learned[$0].zone == t.zone }
                if same.count >= policy.perZoneCap, let oldest = same.first { learned.remove(at: oldest) }
                learned.append(TrainingSample(zone: t.zone, window: t.window, quality: 0.5))
            }
            let after = looAccuracy(original: original, extra: learned, options: options)
            guard after >= before - 1e-9 else { return nil }
            var updated = cal
            updated.learned = learned
            updated.updatedAt = Date()
            return updated
        }
        if let u = attempt(taps) { return u }
        return taps.count > 1 ? attempt([taps.last!]) : nil
    }

    public static func learn(_ window: TapWindow, zone: Int, into cal: Calibration, options: ModelOptions) -> Calibration? {
        learn([(window, zone)], into: cal, options: options)
    }

    /// Accuracy on each original calibration tap when it is left out and the model sees everything else.
    static func looAccuracy(original: [TrainingSample], extra: [TrainingSample], options: ModelOptions) -> Double {
        var correct = 0
        for i in original.indices {
            var rest = original
            let s = rest.remove(at: i)
            guard let m = ZoneModel(samples: rest + extra, options: options) else { continue }
            if m.predict(s.window).zone == s.zone { correct += 1 }
        }
        return Double(correct) / Double(max(original.count, 1))
    }
}
