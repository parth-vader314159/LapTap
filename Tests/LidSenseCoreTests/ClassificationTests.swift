import Foundation
import Testing
@testable import LidSenseCore

@Suite("Classification")
struct ClassificationTests {
    @Test func featureDimensionAndNames() {
        let f = FeatureExtractor.extract(Synth.tapWindow(zone: 1, grid: .twoByTwo, seed: 3))
        #expect(f.count == FeatureExtractor.dimension)
        #expect(FeatureExtractor.names().count == FeatureExtractor.dimension)
        let finite = f.allSatisfy { $0.isFinite }
        #expect(finite)
    }

    @Test func featuresAreStrengthInvariantExceptLogStrength() {
        let w = Synth.tapWindow(zone: 2, grid: .twoByTwo, seed: 4)
        var strong = w
        strong.gyro = w.gyro.map { $0 * 3 }
        strong.accel = w.accel.map { $0 * 3 }
        let a = FeatureExtractor.extract(w), b = FeatureExtractor.extract(strong)
        let strengthIndex = FeatureExtractor.names().firstIndex(of: "log.strength")!
        for i in a.indices where i != strengthIndex { #expect(abs(a[i] - b[i]) < 1e-6) }
        #expect(abs((b[strengthIndex] - a[strengthIndex]) - log(3)) < 1e-6)
    }

    @Test(arguments: ClassifierKind.allCases)
    func everyClassifierSeparatesSyntheticZones(kind: ClassifierKind) {
        let grid = ZoneGrid.twoByThree
        var o = ModelOptions(); o.kind = kind
        let model = ZoneModel(samples: Synth.samples(grid: grid, perZone: 8, seed: 1), options: o)!
        let test = Synth.samples(grid: grid, perZone: 6, seed: 2)
        let correct = test.filter { model.predict($0.window).zone == $0.zone }.count
        #expect(Double(correct) / Double(test.count) >= 0.9)
    }

    @Test func probabilitiesAreNormalisedAndConfidenceMatchesZone() {
        let model = ZoneModel(samples: Synth.samples(grid: .twoByTwo, perZone: 6))!
        let p = model.predict(Synth.tapWindow(zone: 3, grid: .twoByTwo, seed: 77))
        #expect(abs(p.probabilities.reduce(0, +) - 1) < 1e-9)
        #expect(p.zone == 3)
        #expect(p.confidence == p.probabilities.max())
        #expect(model.probability(of: 3, in: p) == p.confidence)
    }

    @Test func unfamiliarInputHasHighNovelty() {
        let model = ZoneModel(samples: Synth.samples(grid: .twoByTwo, perZone: 8))!
        let known = model.predict(Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: 500)).novelty
        let buzz = model.predict(Synth.buzzWindow(seed: 3)).novelty
        #expect(known < 2.5)
        #expect(buzz > 2.5)
    }

    @Test func modelNeedsTwoZones() {
        #expect(ZoneModel(samples: Synth.samples(grid: .twoByTwo, perZone: 3).filter { $0.zone == 0 }) == nil)
    }

    @Test func kNNNoveltyUsesLeaveOneOut() {
        var o = ModelOptions(); o.kind = .knn
        let model = ZoneModel(samples: Synth.samples(grid: .twoByTwo, perZone: 8), options: o)!
        // With self-distances (0) the scale would collapse and every tap would look unfamiliar.
        #expect(model.predict(Synth.tapWindow(zone: 1, grid: .twoByTwo, seed: 900)).novelty < 5)
    }

    @Test func crossValidationAndConfusion() {
        let s = ClassifierEvaluation.crossValidate(Synth.samples(grid: .twoByTwo, perZone: 6), options: ModelOptions(), folds: 3, repeats: 2)
        #expect(s.accuracyMean > 0.9)
        #expect(s.confusion.total == 48)
        #expect(s.macroF1 > 0.9)
    }

    @Test func confusionMatrixMath() {
        var cm = ConfusionMatrix(labels: [0, 1])
        cm.add(truth: 0, predicted: 0); cm.add(truth: 0, predicted: 1); cm.add(truth: 1, predicted: 1); cm.add(truth: 1, predicted: 1)
        #expect(cm.accuracy == 0.75)
        #expect(abs(cm.macroF1 - (2.0 / 3 + 0.8) / 2) < 1e-9)
    }

    /// Accuracy regression on the REAL reference recording, when it has been fetched locally.
    @Test(.enabled(if: ReferenceDataset.locate() != nil || FileManager.default.fileExists(atPath: "data/reference/dataset_2x2.json")))
    func realReferenceTapsAccuracy() throws {
        let url = ReferenceDataset.locate() ?? URL(fileURLWithPath: "data/reference/dataset_2x2.json")
        let (_, samples, _) = try ReferenceDataset.load(url)
        #expect(samples.count == 60)
        let s = ClassifierEvaluation.crossValidate(samples, options: ModelOptions(), repeats: 3)
        #expect(s.accuracyMean >= 0.9)
        #expect(s.acceptRate >= 0.85)
        // Every real tap passes the physics validator in the default 80 ms window.
        for t in samples {
            let w = t.window.truncated(post: 0.08)
            let pre = w.gyroMagnitude.prefix(max(0, w.onset() - 8)).max() ?? 0
            #expect(ImpulseValidator.check(ImpulseValidator.measure(w, preMotion: pre, slowRotation: 0), ValidatorConfig()) == nil)
        }
    }

    @Test func confidenceIsRightWhenZoneIdsSkipNumbers() throws {
        // Gesture profiles may use, say, regions 1, 3, 4 and 5 only: zone ids are not class indices.
        let base = Synth.samples(grid: .twoByTwo, perZone: 6)
        let ids = [0: 1, 1: 3, 2: 4, 3: 5]
        let samples = base.map { s -> TrainingSample in var x = s; x.zone = ids[s.zone]!; return x }
        let m = try #require(ZoneModel(samples: samples))
        for s in samples.prefix(8) {
            let p = m.predict(s.window)
            #expect(abs(p.confidence - (p.probabilities.max() ?? 0)) < 1e-12)
            #expect(p.confidence > 0.5)
        }
    }
}
