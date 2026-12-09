import Foundation

public struct ConfusionMatrix: Sendable, Equatable {
    public var labels: [Int]
    public var counts: [[Int]]   // [truth][predicted]

    public init(labels: [Int]) {
        self.labels = labels
        counts = Array(repeating: Array(repeating: 0, count: labels.count), count: labels.count)
    }

    public mutating func add(truth: Int, predicted: Int) {
        guard let i = labels.firstIndex(of: truth), let j = labels.firstIndex(of: predicted) else { return }
        counts[i][j] += 1
    }

    public var total: Int { counts.joined().reduce(0, +) }
    public var correct: Int { labels.indices.reduce(0) { $0 + counts[$1][$1] } }
    public var accuracy: Double { total == 0 ? .nan : Double(correct) / Double(total) }

    public var macroF1: Double {
        var f1s: [Double] = []
        for c in labels.indices {
            let tp = Double(counts[c][c])
            let fp = Double(labels.indices.reduce(0) { $0 + counts[$1][c] }) - tp
            let fn = Double(counts[c].reduce(0, +)) - tp
            let p = tp + fp > 0 ? tp / (tp + fp) : 0, r = tp + fn > 0 ? tp / (tp + fn) : 0
            f1s.append(p + r > 0 ? 2 * p * r / (p + r) : 0)
        }
        return Stats.mean(f1s)
    }

    public func render(names: (Int) -> String) -> String {
        var s = "| truth \\ predicted | " + labels.map(names).joined(separator: " | ") + " |\n"
        s += "|---|" + labels.map { _ in "---:" }.joined(separator: "|") + "|\n"
        for (i, l) in labels.enumerated() {
            s += "| \(names(l)) | " + counts[i].map(String.init).joined(separator: " | ") + " |\n"
        }
        return s
    }
}

public struct ClassifierScore: Sendable {
    public var options: ModelOptions
    public var accuracyMean: Double
    public var accuracyStd: Double
    public var macroF1: Double
    public var confusion: ConfusionMatrix
    public var trainMillis: Double
    public var predictMicros: Double
    /// Accuracy when only taps that pass the confidence/novelty gate are counted, and the fraction kept.
    public var acceptedAccuracy: Double
    public var acceptRate: Double
}

public enum ClassifierEvaluation {
    /// Stratified k-fold, repeated with different shuffles. Augmentation only ever touches training folds.
    public static func crossValidate(_ samples: [TrainingSample], options: ModelOptions, folds: Int = 5, repeats: Int = 10,
                                     minConfidence: Double = 0.6, maxNovelty: Double = 2.0) -> ClassifierScore {
        let zones = Array(Set(samples.map(\.zone))).sorted()
        var cm = ConfusionMatrix(labels: zones)
        var accs: [Double] = []
        var trainTime = 0.0, predictTime = 0.0, predictions = 0, trainings = 0
        var accepted = 0, acceptedCorrect = 0
        for rep in 0..<repeats {
            var rng = SplitMix64(seed: UInt64(rep) &+ 1)
            var fold = [Int](repeating: 0, count: samples.count)
            for z in zones {
                let idx = samples.indices.filter { samples[$0].zone == z }.shuffled(using: &rng)
                for (j, i) in idx.enumerated() { fold[i] = j % folds }
            }
            var correct = 0
            for f in 0..<folds {
                let train = samples.indices.filter { fold[$0] != f }.map { samples[$0] }
                let test = samples.indices.filter { fold[$0] == f }.map { samples[$0] }
                let t0 = DispatchTime.now().uptimeNanoseconds
                guard let model = ZoneModel(samples: train, options: options) else { continue }
                trainTime += Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
                trainings += 1
                for s in test {
                    let t1 = DispatchTime.now().uptimeNanoseconds
                    let p = model.predict(s.window)
                    predictTime += Double(DispatchTime.now().uptimeNanoseconds - t1) / 1e3
                    predictions += 1
                    cm.add(truth: s.zone, predicted: p.zone)
                    if p.zone == s.zone { correct += 1 }
                    if p.confidence >= minConfidence && p.novelty <= maxNovelty {
                        accepted += 1
                        if p.zone == s.zone { acceptedCorrect += 1 }
                    }
                }
            }
            accs.append(Double(correct) / Double(samples.count))
        }
        let m = Stats.mean(accs)
        let sd = (accs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(max(accs.count - 1, 1))).squareRoot()
        return ClassifierScore(options: options, accuracyMean: m, accuracyStd: sd, macroF1: cm.macroF1, confusion: cm,
                               trainMillis: trainTime / Double(max(trainings, 1)), predictMicros: predictTime / Double(max(predictions, 1)),
                               acceptedAccuracy: accepted > 0 ? Double(acceptedCorrect) / Double(accepted) : .nan,
                               acceptRate: Double(accepted) / Double(max(predictions, 1)))
    }

    /// Accuracy with `n` training taps per zone, the rest held out; averaged over `repeats` draws.
    public static func learningCurve(_ samples: [TrainingSample], options: ModelOptions, sizes: [Int], repeats: Int = 20) -> [(Int, Double)] {
        let zones = Array(Set(samples.map(\.zone))).sorted()
        let smallest = zones.map { z in samples.filter { $0.zone == z }.count }.min() ?? 0
        return sizes.filter { $0 < smallest }.map { n in
            var accs: [Double] = []
            for rep in 0..<repeats {
                var rng = SplitMix64(seed: UInt64(1000 + rep))
                var train: [TrainingSample] = [], test: [TrainingSample] = []
                for z in zones {
                    let s = samples.filter { $0.zone == z }.shuffled(using: &rng)
                    train += s.prefix(n); test += s.dropFirst(n)
                }
                guard let model = ZoneModel(samples: train, options: options) else { continue }
                accs.append(Double(test.filter { model.predict($0.window).zone == $0.zone }.count) / Double(test.count))
            }
            return (n, Stats.mean(accs))
        }
    }

    /// Open-set test on real taps: train without one zone, then ask whether that zone's taps are rejected
    /// (unknown) while held-out taps of known zones are kept. Returns (unknown rejected, known kept) per factor.
    public static func openSet(_ samples: [TrainingSample], options: ModelOptions, factors: [Double]) -> [(Double, Double, Double)] {
        let zones = Array(Set(samples.map(\.zone))).sorted()
        var unknownNovelty: [Double] = [], knownNovelty: [Double] = []
        for held in zones {
            // Split known zones in half: train on even positions, test on odd.
            var train: [TrainingSample] = [], knownTest: [TrainingSample] = []
            for z in zones where z != held {
                for (i, s) in samples.filter({ $0.zone == z }).enumerated() { if i % 2 == 0 { train.append(s) } else { knownTest.append(s) } }
            }
            guard let model = ZoneModel(samples: train, options: options) else { continue }
            unknownNovelty += samples.filter { $0.zone == held }.map { model.predict($0.window).novelty }
            knownNovelty += knownTest.map { model.predict($0.window).novelty }
        }
        return factors.map { f in
            (f, Double(unknownNovelty.filter { $0 > f }.count) / Double(max(unknownNovelty.count, 1)),
             Double(knownNovelty.filter { $0 <= f }.count) / Double(max(knownNovelty.count, 1)))
        }
    }
}
