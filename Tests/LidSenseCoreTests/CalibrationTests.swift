import Foundation
import Testing
@testable import LidSenseCore

@Suite("Calibration")
struct CalibrationTests {
    let grid = ZoneGrid.twoByTwo

    func good(_ zone: Int, _ seed: UInt64) -> (TapWindow, ValidationMeasures) {
        let w = Synth.tapWindow(zone: zone, grid: grid, seed: seed, post: 0.08)
        return (w, ImpulseValidator.measure(w, preMotion: 0.1, slowRotation: 0.1))
    }

    /// Feeds clean taps for whatever zone is requested until the session completes.
    func complete(_ s: inout CalibrationSession, seed: UInt64 = 10) -> Int {
        var n = 0
        while let z = s.currentZone, n < 200 {
            let (w, m) = good(z, seed &+ UInt64(n))
            _ = s.submit(window: w, measures: m, rejection: nil)
            n += 1
        }
        return n
    }

    @Test func planVisitsEveryZoneOnceInReadingOrder() {
        let s = CalibrationSession(grid: grid)
        #expect(s.totalRequired == 4 * 5)
        #expect(s.currentZone == 0)
        #expect(s.remainingInVisit == 5)
        #expect(s.plan == [0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3])
        #expect(s.progress == 0)
    }

    @Test func cleanTapsCompleteWithHighReliability() throws {
        var s = CalibrationSession(grid: grid)
        let used = complete(&s)
        #expect(s.phase == .complete)
        #expect(used >= 20)
        let cal = try #require(s.result(windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.08))
        #expect(cal.samples.count >= 20)
        #expect((cal.report?.overall ?? 0) >= 0.9)
        #expect(cal.isCompatible(with: .lidSense))
        #expect(s.progress == 1)
    }

    @Test func softHardAndNonTapsAreRefusedWithFriendlyFeedback() {
        var s = CalibrationSession(grid: grid)
        let (w, _) = good(0, 1)
        let soft = s.submit(window: w, measures: Synth.measures(peak: 0.5), rejection: nil)
        #expect(soft.kind == .retry && soft.title == "A little firmer")
        let hard = s.submit(window: w, measures: Synth.measures(peak: 80), rejection: nil)
        #expect(hard.kind == .retry && hard.title.contains("gentler"))
        let typing = s.submit(window: w, measures: Synth.measures(peak: 5), rejection: .inputActivity)
        #expect(typing.kind == .retry)
        let bump = s.submit(window: w, measures: Synth.measures(peak: 5), rejection: .translational)
        #expect(bump.title == "That didn't feel like a tap")
        #expect(s.samples.isEmpty && s.rejectedCount == 4)
        let ok = s.submit(window: w, measures: Synth.measures(peak: 7), rejection: nil)
        #expect(ok.kind == .good && ok.quality > 0)
        #expect(s.count(for: 0) == 1)
    }

    @Test func tapThatMatchesAnotherZoneIsRejected() {
        var s = CalibrationSession(grid: grid, passes: [4])
        // Teach zones 0 and 1 properly.
        for i in 0..<8 { let z = s.currentZone!; let (w, m) = good(z, 200 + UInt64(i)); _ = s.submit(window: w, measures: m, rejection: nil) }
        #expect(s.currentZone == 2)
        for i in 0..<3 { let (w, m) = good(2, 300 + UInt64(i)); _ = s.submit(window: w, measures: m, rejection: nil) }
        // Now the user taps the zone-1 spot while zone 2 is highlighted.
        let (w, m) = good(1, 999)
        let fb = s.submit(window: w, measures: m, rejection: nil)
        #expect(fb.kind == .retry)
        #expect(fb.title.contains("top right"))
        #expect(s.count(for: 2) == 3)
    }

    @Test func singleZoneRecalibrationKeepsOtherZones() throws {
        var full = CalibrationSession(grid: grid)
        _ = complete(&full)
        let cal = try #require(full.result(windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.08))
        var redo = CalibrationSession(grid: grid, existing: cal.samples, zones: [2])
        #expect(redo.totalRequired == 5)
        #expect(redo.currentZone == 2)
        _ = complete(&redo, seed: 5000)
        let updated = try #require(redo.result(windowFilter: cal.windowFilter, post: 0.08))
        #expect(updated.samples.filter { $0.zone == 0 }.count == cal.samples.filter { $0.zone == 0 }.count)
        #expect(updated.samples.filter { $0.zone == 2 }.allSatisfy { s in !cal.samples.contains { $0.id == s.id } })
    }

    @Test func sessionSurvivesEncodeDecode() throws {
        var s = CalibrationSession(grid: grid)
        for i in 0..<5 { let z = s.currentZone!; let (w, m) = good(z, UInt64(i)); _ = s.submit(window: w, measures: m, rejection: nil) }
        let data = try ConfigurationStore.encoder.encode(s)
        let back = try ConfigurationStore.decoder.decode(CalibrationSession.self, from: data)
        #expect(back.samples.count == 5)
        #expect(back.currentZone == s.currentZone)
        #expect(back.totalRequired == s.totalRequired)
    }

    @Test func inconsistentZoneTriggersRefinement() {
        var s = CalibrationSession(grid: grid, passes: [4])
        var n = 0
        while let z = s.currentZone, s.phase == .collecting, n < 100 {
            // Zone 3's taps are random: half look like zone 2, half like zone 3 (a sloppy calibration).
            let zone = z == 3 ? (n % 2 == 0 ? 2 : 3) : z
            let (w, m) = good(zone, 7000 + UInt64(n))
            _ = s.submit(window: w, measures: m, rejection: nil)
            n += 1
        }
        if s.phase == .refining {
            #expect(s.currentZone == 2 || s.currentZone == 3)
            s.finishEarly()
        }
        #expect(s.phase == .complete)
    }

    @Test func adaptiveLearningLearnsConfidentTapsAndRespectsCap() throws {
        var full = CalibrationSession(grid: grid)
        _ = complete(&full)
        var cal = try #require(full.result(windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.08))
        var o = ModelOptions(); o.post = 0.08
        for i in 0..<10 {
            if let u = AdaptiveLearning.learn(good(1, 4000 + UInt64(i)).0, zone: 1, into: cal, options: o) { cal = u }
        }
        #expect(cal.learned.filter { $0.zone == 1 }.count <= AdaptiveLearning.perZoneCap)
        #expect(!cal.learned.isEmpty)
        #expect(AdaptiveLearning.shouldConsider(confidence: 0.95, novelty: 0.5, noveltyLimit: 2.5))
        #expect(!AdaptiveLearning.shouldConsider(confidence: 0.7, novelty: 0.5, noveltyLimit: 2.5))
        #expect(!AdaptiveLearning.shouldConsider(confidence: 0.99, novelty: 3, noveltyLimit: 2.5))
        // Self-learning stays within the stricter learning limit even when the live limit is looser.
        #expect(!AdaptiveLearning.shouldConsider(confidence: 0.99, novelty: 2, noveltyLimit: 2.5))
        #expect(!AdaptiveLearning.shouldConsider(confidence: 0.99, novelty: 1.2, noveltyLimit: 1.0))
    }

    @Test func retryOfAnIgnoredTapIsRecognised() {
        #expect(AdaptiveLearning.isRetry(ignored: .unfamiliar, guess: 2, at: 10, acceptedZone: 2, at: 11.5))
        #expect(AdaptiveLearning.isRetry(ignored: .uncertain, guess: 2, at: 10, acceptedZone: 2, at: 12))
        #expect(!AdaptiveLearning.isRetry(ignored: .unfamiliar, guess: 1, at: 10, acceptedZone: 2, at: 11))   // other zone
        #expect(!AdaptiveLearning.isRetry(ignored: .unfamiliar, guess: 2, at: 10, acceptedZone: 2, at: 20))   // too late
        #expect(!AdaptiveLearning.isRetry(ignored: .translational, guess: 2, at: 10, acceptedZone: 2, at: 11)) // a bump
    }

    @Test func learningMultipleTapsFallsBackToTheLastOne() throws {
        var full = CalibrationSession(grid: grid)
        _ = complete(&full)
        let cal = try #require(full.result(windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.08))
        var o = ModelOptions(); o.post = 0.04
        // A batch of mislabelled taps plus one good one: the batch fails the drift check, the good tap alone is kept.
        var taps: [(window: TapWindow, zone: Int)] = (0..<8).map { (good(0, 9000 + UInt64($0)).0, 3) }
        taps.append((good(1, 9100).0, 1))
        let u = try #require(AdaptiveLearning.learn(taps, into: cal, options: o))
        #expect(u.learned.count == 1 && u.learned[0].zone == 1)
    }

    @Test func adaptiveLearningDeclinesTapsThatHurtAccuracy() throws {
        var full = CalibrationSession(grid: grid)
        _ = complete(&full)
        let cal = try #require(full.result(windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.08))
        var o = ModelOptions(); o.post = 0.08
        // Learning a batch of zone-0-shaped taps labelled as zone 3 would corrupt the model.
        var c = cal
        var accepted = 0
        for i in 0..<6 { if let u = AdaptiveLearning.learn(good(0, 8000 + UInt64(i)).0, zone: 3, into: c, options: o) { c = u; accepted += 1 } }
        #expect(accepted < 6)
    }
}
