import Foundation

/// One labelled calibration tap. The raw window is stored, never just features, so improving the
/// feature code improves old calibrations too.
public struct TrainingSample: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var zone: Int
    public var window: TapWindow
    public var recordedAt: Date
    public var quality: Double

    public init(id: UUID = UUID(), zone: Int, window: TapWindow, recordedAt: Date = Date(), quality: Double = 1) {
        self.id = id; self.zone = zone; self.window = window; self.recordedAt = recordedAt; self.quality = quality
    }
}

public struct ModelOptions: Codable, Equatable, Sendable {
    public var kind: ClassifierKind = .shrinkageLDA
    /// Seconds after the trigger used for features (must not exceed the detector's `post`).
    public var post: Double = 0.08
    /// Augmented copies per training tap (gain, jitter, noise). 0 disables.
    public var augmentCopies: Int = 0
    public var templateLength: Int = 64
    /// Typical spread measured on held-out taps (each tap's distance from a model trained without it) instead of
    /// on the training taps themselves, which look closer than new taps do — with 4–7 taps per zone, real new
    /// taps were often rejected as "unfamiliar" (REAL, `lidbench regions`).
    public var heldOutSpread: Bool = false
    public init() {}
}

public struct ZonePrediction: Sendable, Equatable {
    public var zone: Int
    /// Per class index (see `ZoneModel.zones`), not per zone id.
    public var probabilities: [Double]
    /// Probability of the predicted zone. Stored, because zone ids and class indices differ whenever the
    /// model doesn't cover zones 0…n-1 (e.g. a gesture profile using four of the six regions).
    public var confidence: Double
    /// Distance from the predicted zone relative to the typical calibration spread (1.0 = 95th percentile).
    public var novelty: Double
}

/// A trained zone classifier with open-set rejection. Cheap to rebuild (milliseconds), so it is never
/// persisted: the calibration samples are.
public struct ZoneModel: Sendable {
    /// Class id of taught desk knocks ("not a tap"): predicted means ignore.
    public static let knockZone = -1
    public let options: ModelOptions
    public let zones: [Int]                 // class index → zone id
    let scaler: Standardizer
    let classifier: (any ProbabilisticClassifier)?
    let templates: TemplateMatcher?
    let noveltyScale: Double

    public init?(samples: [TrainingSample], options: ModelOptions = ModelOptions()) {
        let zones = Array(Set(samples.map(\.zone))).sorted()
        guard zones.count >= 2 else { return nil }
        let index = Dictionary(uniqueKeysWithValues: zones.enumerated().map { ($1, $0) })
        self.options = options
        self.zones = zones

        var windows = samples.map { $0.window.truncated(post: options.post) }
        var y = samples.map { index[$0.zone]! }
        if options.augmentCopies > 0 {
            var rng = SplitMix64(seed: 42)
            for (w, c) in zip(windows, y) {
                for _ in 0..<options.augmentCopies { windows.append(Augment.vary(w, rng: &rng)); y.append(c) }
            }
        }
        let X = windows.map(FeatureExtractor.extract)
        let scaler = Standardizer(fit: X)
        let Z = X.map(scaler.transform)
        self.scaler = scaler

        let kind = options.kind
        let needsTemplates = kind == .template || kind == .ensemble
        templates = needsTemplates
            ? TemplateMatcher(windows: windows.map { FeatureExtractor.template($0, length: options.templateLength) }, y: y, classes: zones.count)
            : nil
        let clf: any ProbabilisticClassifier
        switch kind {
        case .nearestCentroid, .template: clf = NearestCentroid(Z: Z, y: y, classes: zones.count)
        case .knn: clf = KNearest(Z: Z, y: y, classes: zones.count)
        case .shrinkageLDA, .ensemble: clf = ShrinkageLDA(Z: Z, y: y, classes: zones.count)
        case .logistic: clf = LogisticRegression(Z: Z, y: y, classes: zones.count)
        }
        classifier = clf
        // Typical spread: 95th percentile of each real tap's distance to its own zone.
        let real = Array(Z.prefix(samples.count)), realY = Array(y.prefix(samples.count))
        var d = (clf as? KNearest)?.leaveOneOutDistances(count: samples.count).filter(\.isFinite)
            ?? zip(real, realY).map { clf.distance($0, to: $1) }
        if options.heldOutSpread, !(clf is KNearest), options.augmentCopies == 0, kind != .logistic {
            d = []
            for i in real.indices {
                var Zi = Z, yi = y
                Zi.remove(at: i); yi.remove(at: i)
                guard Set(yi).count == zones.count, yi.filter({ $0 == realY[i] }).count >= 1 else { continue }
                let c: any ProbabilisticClassifier = kind == .nearestCentroid || kind == .template
                    ? NearestCentroid(Z: Zi, y: yi, classes: zones.count) : ShrinkageLDA(Z: Zi, y: yi, classes: zones.count)
                d.append(c.distance(real[i], to: realY[i]))
            }
        }
        noveltyScale = max(Stats.percentile(d, 95), 1e-6)
    }

    public func predict(_ window: TapWindow) -> ZonePrediction {
        let w = window.truncated(post: options.post)
        let z = scaler.transform(FeatureExtractor.extract(w))
        var p: [Double]
        switch options.kind {
        case .template:
            p = templates!.probabilities(FeatureExtractor.template(w, length: options.templateLength))
        case .ensemble:
            let a = classifier!.probabilities(z)
            let b = templates!.probabilities(FeatureExtractor.template(w, length: options.templateLength))
            // Geometric mean of the two experts, renormalised.
            p = zip(a, b).map { ($0 * $1).squareRoot() }
            let t = p.reduce(0, +)
            p = p.map { $0 / max(t, 1e-12) }
        default:
            p = classifier!.probabilities(z)
        }
        let c = p.indices.max { p[$0] < p[$1] } ?? 0
        let novelty = classifier!.distance(z, to: c) / noveltyScale
        return ZonePrediction(zone: zones[c], probabilities: p, confidence: p.indices.contains(c) ? p[c] : 0, novelty: novelty)
    }

    /// Map class probabilities back onto zone ids.
    public func probability(of zone: Int, in p: ZonePrediction) -> Double {
        guard let i = zones.firstIndex(of: zone) else { return 0 }
        return p.probabilities[i]
    }
}

/// Training-time augmentation: gain ±35 %, ±3 samples of jitter and a little sensor noise.
public enum Augment {
    public static func vary(_ w: TapWindow, rng: inout SplitMix64) -> TapWindow {
        let gain = Double.random(in: 0.65...1.35, using: &rng)
        let shift = Int.random(in: -3...3, using: &rng)
        let sigma = 0.08
        var g = w.gyro, a = w.accel
        for i in g.indices {
            let j = min(max(i - shift, 0), g.count - 1)
            g[i] = w.gyro[j] * gain + Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * sigma
            if j < w.accel.count, i < a.count { a[i] = w.accel[j] * gain }
        }
        return TapWindow(gyro: g, accel: a, trigger: w.trigger, sampleRate: w.sampleRate)
    }
}

public enum Stats {
    public static func percentile(_ values: [Double], _ q: Double) -> Double {
        let s = values.sorted()
        guard !s.isEmpty else { return .nan }
        let pos = q / 100 * Double(s.count - 1)
        let lo = Int(pos.rounded(.down)), hi = min(lo + 1, s.count - 1)
        return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
    }
    public static func mean(_ v: [Double]) -> Double { v.isEmpty ? .nan : v.reduce(0, +) / Double(v.count) }
    public static func median(_ v: [Double]) -> Double { percentile(v, 50) }
}
