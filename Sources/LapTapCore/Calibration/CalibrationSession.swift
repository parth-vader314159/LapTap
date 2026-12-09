import Foundation

/// Immediate, plain-language feedback for one calibration tap.
public struct SampleFeedback: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case good, retry }
    public var kind: Kind
    public var title: String
    public var detail: String
    /// 0…1 for accepted taps.
    public var quality: Double

    public init(kind: Kind, title: String, detail: String, quality: Double) {
        self.kind = kind; self.title = title; self.detail = detail; self.quality = quality
    }

    static func good(_ q: Double, _ detail: String = "") -> SampleFeedback {
        SampleFeedback(kind: .good, title: q > 0.75 ? "Great tap" : "Good tap", detail: detail, quality: q)
    }
    static func retry(_ title: String, _ detail: String) -> SampleFeedback { SampleFeedback(kind: .retry, title: title, detail: detail, quality: 0) }
}

/// Guided calibration as a pure state machine (no UI, no sensors): the app feeds it detected events and
/// renders its state. Codable, so an interrupted calibration resumes where it stopped.
public struct CalibrationSession: Codable, Sendable, Equatable {
    public enum Phase: Codable, Sendable, Equatable {
        case collecting
        /// Extra taps requested for zones whose calibration taps disagree with each other.
        case refining
        case complete
    }

    public let grid: ZoneGrid
    public let zonesToCollect: [Int]
    /// Taps per zone in each pass; passes visit zones in different orders.
    public let passes: [Int]
    public let maxPerZone: Int
    /// Decision delay the windows were recorded with.
    public let post: Double
    public private(set) var phase: Phase = .collecting
    public private(set) var plan: [Int]          // remaining zone visits, one entry per required tap
    public private(set) var samples: [TrainingSample]
    public private(set) var rejectedCount = 0
    public private(set) var report: CalibrationReport?
    private var refinementRounds = 0
    private let fixed: [TrainingSample]          // samples kept from an existing calibration (single-zone recalibration)
    public var startedAt = Date()

    public static let softLimit = 1.2      // °/s — below this a tap barely clears the sensor noise
    public static let hardLimit = 45.0     // °/s — firmer than any tap needs to be; protect the display

    public init(grid: ZoneGrid, existing: [TrainingSample] = [], zones: [Int]? = nil, passes: [Int] = [5], maxPerZone: Int = 10, post: Double = 0.08, seed: UInt64 = 1) {
        self.grid = grid
        self.post = post
        let zones = zones ?? Array(grid.zones)
        zonesToCollect = zones
        self.passes = passes
        self.maxPerZone = maxPerZone
        fixed = existing.filter { !zones.contains($0.zone) && grid.zones.contains($0.zone) }
        samples = []
        var rng = SplitMix64(seed: seed)
        var plan: [Int] = []
        for (i, n) in passes.enumerated() {
            // First pass in reading order (easy to follow), later passes shuffled.
            let order = i == 0 ? zones : zones.shuffled(using: &rng)
            for z in order { plan += Array(repeating: z, count: n) }
        }
        self.plan = plan
    }

    public var currentZone: Int? { plan.first }
    public var totalRequired: Int { samples.count + plan.count }
    public var progress: Double { totalRequired == 0 ? 1 : Double(samples.count) / Double(totalRequired) }
    public func count(for zone: Int) -> Int { samples.filter { $0.zone == zone }.count }
    /// Taps still needed in the current visit to the current zone.
    public var remainingInVisit: Int {
        guard let z = plan.first else { return 0 }
        return plan.prefix { $0 == z }.count
    }
    public var allSamples: [TrainingSample] { fixed + samples }
    /// Feature length for the in-session model and report (nil = `post`). Left/right uses only the tap's
    /// first 40 ms, before the lid's wobble takes over.
    public var featurePost: Double? = nil
    var options: ModelOptions { var o = ModelOptions(); o.post = featurePost ?? post; return o }

    /// Submit a detected event for the current zone.
    public mutating func submit(window: TapWindow, measures: ValidationMeasures, rejection: RejectionReason?) -> SampleFeedback {
        guard phase != .complete, let zone = plan.first else { return .retry("All done", "Calibration is complete.") }
        let body = grid.isBody(zone)
        // Palm-rest taps are bumps by nature; only the gates (typing, moving Mac) still apply to them.
        let rejection = body && rejection.map(TapEngine.bodyTolerated.contains) == true ? nil : rejection
        if let fb = Self.screen(measures: measures, rejection: rejection, body: body, nearHinge: isNearHinge(zone)) {
            rejectedCount += 1
            return fb
        }
        let candidate = TrainingSample(zone: zone, window: window)
        // Does it look like a *different* zone the user has already taught? (needs ≥3 taps in ≥2 zones)
        let pool = allSamples
        let established = Set(pool.map(\.zone)).filter { z in pool.filter { $0.zone == z }.count >= 3 }
        if established.count >= 2, established.contains(where: { $0 != zone }) {
            if let model = ZoneModel(samples: pool, options: options) {
                let p = model.predict(window)
                // Only when it is unmistakable — a wrong "try again" is the most frustrating part of calibrating.
                if p.zone != zone, p.confidence >= 0.95, count(for: zone) >= 3 {
                    rejectedCount += 1
                    return .retry("That felt like \(grid.name(of: p.zone).lowercased())",
                                  "Tap a little closer to the highlighted dot.")
                }
            }
        }
        // Outlier against this zone's own taps.
        let own = pool.filter { $0.zone == zone }
        if own.count >= 4, Self.isOutlier(candidate, among: own, reference: pool, post: post) {
            rejectedCount += 1
            return .retry("That one was different", "Tap the same spot, the same way, once more.")
        }
        var accepted = candidate
        accepted.quality = Self.quality(measures: measures, strengths: pool.map { $0.window.peakGyro })
        samples.append(accepted)
        plan.removeFirst()
        if plan.isEmpty { finishPass() }
        let q = accepted.quality
        return .good(q, measures.peakGyro > 25 ? "Gentler is fine — light taps work best." : "")
    }

    /// Bottom-row zones sit near the hinge, where the same tap twists the Mac less.
    public func isNearHinge(_ zone: Int) -> Bool { !grid.isBody(zone) && grid.rows > 1 && grid.row(of: zone) == grid.rows - 1 }

    /// Take back the last accepted tap (e.g. it was aimed at the wrong place).
    public var canUndo: Bool { !samples.isEmpty && phase != .complete }
    public mutating func undoLast() {
        guard canUndo else { return }
        let s = samples.removeLast()
        plan.insert(s.zone, at: 0)
    }

    /// Validator and strength screening, phrased for people. Also used by the tap practice.
    public static func screen(measures m: ValidationMeasures, rejection: RejectionReason?, body: Bool = false,
                              nearHinge: Bool = false) -> SampleFeedback? {
        switch rejection {
        case .inputActivity?: return .retry("Hands off the keyboard", "Taps right after typing or clicking are ignored.")
        case .lidMoving?: return .retry("Hold the lid still", "Tap without moving the screen.")
        case .alreadyMoving?, .carried?: return .retry("Let the Mac settle", "Wait a moment between taps.")
        case .translational?, .highFrequency?, .notATap?: return .retry("That didn't feel like a tap", "Use a quick, light flick with a fingertip on the dot.")
        default: break
        }
        if body {
            if m.peakGyro < 0.4 && m.peakAccel < 0.012 { return .retry("A little firmer", "Tap the palm rest with two fingertips, crisply.") }
            return nil
        }
        if m.peakGyro < softLimit || rejection == .tooSoft {
            return .retry("A little firmer", nearHinge ? "Near the hinge the Mac moves less — flick a bit firmer here."
                                                       : "Quick and crisp — no need to press.")
        }
        if m.peakGyro > hardLimit { return .retry("Much gentler, please", "A light flick is enough, and kinder to the display.") }
        return nil
    }

    static func quality(measures m: ValidationMeasures, strengths: [Double]) -> Double {
        // Crispness (lower effective frequency is cleaner), stillness before the tap, and consistency of strength.
        let crisp = max(0, min(1, (38 - m.effectiveFrequency) / 25))
        let still = max(0, min(1, 1 - m.preMotionRatio / 0.4))
        var steady = 1.0
        if strengths.count >= 3 {
            let med = Stats.median(strengths)
            steady = max(0, 1 - abs(log(m.peakGyro / max(med, 1e-6))) / log(3))
        }
        return (crisp + still + steady) / 3
    }

    static func isOutlier(_ c: TrainingSample, among own: [TrainingSample], reference: [TrainingSample], post: Double) -> Bool {
        let scaler = Standardizer(fit: reference.map { FeatureExtractor.extract($0.window.truncated(post: post)) })
        let z = own.map { scaler.transform(FeatureExtractor.extract($0.window.truncated(post: post))) }
        let x = scaler.transform(FeatureExtractor.extract(c.window.truncated(post: post)))
        let centre = (0..<x.count).map { j in Stats.median(z.map { $0[j] }) }
        let spread = z.map { sqDist($0, centre).squareRoot() }
        let mad = max(Stats.median(spread), 1e-6)
        return sqDist(x, centre).squareRoot() > 4.5 * mad + 1.5
    }

    private mutating func finishPass() {
        let r = CalibrationSession.evaluate(allSamples, grid: grid, options: options)
        report = r
        let weak = r.weakZones.filter { zonesToCollect.contains($0) && count(for: $0) < maxPerZone }
        if !weak.isEmpty && refinementRounds < 1 {
            refinementRounds += 1
            phase = .refining
            for z in weak { plan += Array(repeating: z, count: min(3, maxPerZone - count(for: z))) }
        } else {
            phase = .complete
        }
    }

    /// Skip the remaining refinement taps and accept the calibration as it is.
    public mutating func finishEarly() {
        guard phase == .refining else { return }
        plan = []
        phase = .complete
    }

    /// Leave-one-out reliability per zone on the calibration taps themselves.
    public static func evaluate(_ samples: [TrainingSample], grid: ZoneGrid, options: ModelOptions = ModelOptions()) -> CalibrationReport {
        var correct: [Int: Int] = [:], total: [Int: Int] = [:]
        for i in samples.indices {
            var rest = samples
            let s = rest.remove(at: i)
            total[s.zone, default: 0] += 1
            guard let m = ZoneModel(samples: rest, options: options) else { continue }
            if m.predict(s.window).zone == s.zone { correct[s.zone, default: 0] += 1 }
        }
        var rel: [Int: Double] = [:]
        for (z, n) in total { rel[z] = Double(correct[z] ?? 0) / Double(n) }
        let overall = Double(correct.values.reduce(0, +)) / Double(max(samples.count, 1))
        var strength: [Int: Double] = [:]
        for z in Set(samples.map(\.zone)) { strength[z] = Stats.median(samples.filter { $0.zone == z }.map { $0.window.peakGyro }) }
        let lidStrengths = samples.filter { !grid.isBody($0.zone) }.map { $0.window.peakGyro }
        return CalibrationReport(zoneReliability: rel, overall: overall, sampleCount: samples.count,
                                 medianStrength: Stats.median(lidStrengths.isEmpty ? samples.map { $0.window.peakGyro } : lidStrengths),
                                 zoneStrength: strength)
    }

    /// The finished calibration (nil until complete).
    public func result(windowFilter: FilterSpec, post: Double) -> Calibration? {
        guard phase == .complete else { return nil }
        return Calibration(grid: grid, samples: allSamples, windowFilter: windowFilter, post: post,
                           report: report ?? CalibrationSession.evaluate(allSamples, grid: grid, options: options))
    }
}

/// Feedback for practice taps (no zone, nothing stored): is this what a good tap feels like?
public enum TapCoach {
    /// Where a tap's strength sits on a 0…1 gauge (log scale from barely-there to too hard).
    public static func gaugePosition(peakGyro g: Double) -> Double {
        let lo = log(0.5), hi = log(CalibrationSession.hardLimit * 1.2)
        return min(1, max(0, (log(max(g, 0.01)) - lo) / (hi - lo)))
    }
    /// The comfortable range on that gauge: firm enough to stand out, far from the hard limit.
    public static let idealRange: ClosedRange<Double> = 2.5...20
    public static var idealGauge: ClosedRange<Double> { gaugePosition(peakGyro: idealRange.lowerBound)...gaugePosition(peakGyro: idealRange.upperBound) }

    public static func assess(_ m: ValidationMeasures, rejection: RejectionReason?) -> SampleFeedback {
        if let fb = CalibrationSession.screen(measures: m, rejection: rejection) { return fb }
        let q = CalibrationSession.quality(measures: m, strengths: [])
        if m.peakGyro < idealRange.lowerBound { return SampleFeedback(kind: .good, title: "Good — a touch firmer is safer", detail: "That one only just stood out from the background.", quality: q) }
        if m.peakGyro > idealRange.upperBound { return SampleFeedback(kind: .good, title: "Good — you can go lighter", detail: "Lighter taps work just as well and are kinder to the display.", quality: q) }
        return SampleFeedback(kind: .good, title: q > 0.75 ? "Perfect tap" : "Good tap", detail: q > 0.75 ? "Exactly like that." : "Try making it quicker — flick and let go.", quality: q)
    }
}
