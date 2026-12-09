import Foundation
import Testing
@testable import LidSenseCore

@Suite("Detection")
struct DetectionTests {
    func run(_ samples: [MotionSample], _ config: DetectorConfig = .lidSense) -> [DetectedEvent] {
        var d = StreamingDetector(config: config)
        return samples.compactMap { d.process($0) }
    }

    @Test func detectsEachTapOnceWithFixedLatency() {
        let taps: [(Double, Int)] = [(2.0, 0), (4.0, 1), (6.0, 2), (8.0, 3)]
        let events = run(Synth.stream(seconds: 10, taps: taps))
        #expect(events.count == 4)
        for (e, (t, _)) in zip(events, taps) {
            #expect(abs(e.triggerTime - (100 + t)) < 0.03)
            #expect(abs(e.latency - DetectorConfig.lidSense.post) < 0.003)
            #expect(e.rejection == nil)
        }
    }

    @Test func clearTapsAreDecidedEarlyAndOnlyOnce() {
        var c = DetectorConfig.lidSense; c.early = 0.04
        var e = TapEngine(config: c)
        e.mode = .live; e.gestureMode = true; e.inputGate = nil; e.lidGate = false
        let taps: [(Double, Int)] = [(2.0, 0), (4.0, 1), (6.0, 2), (8.0, 3)]
        let out = Synth.stream(seconds: 10, taps: taps).compactMap { e.process($0) }
        #expect(out.count == 4)
        for o in out { #expect(abs(o.latency - 0.04) < 0.003); #expect(o.acceptedZone != nil) }
    }

    @Test func unclearTapsWaitForTheFullWindow() {
        var c = DetectorConfig.lidSense; c.early = 0.04
        var e = TapEngine(config: c)
        e.mode = .calibrating   // never an accept: every provisional event must fall through to `post`
        e.inputGate = nil; e.lidGate = false
        let out = Synth.stream(seconds: 6, taps: [(2.0, 0), (4.0, 1)]).compactMap { e.process($0) }
        #expect(out.count == 2)
        for o in out { #expect(abs(o.latency - c.post) < 0.003) }
    }

    @Test func plainDetectorWithoutEarlyIsUnchanged() {
        #expect(DetectorConfig.lidSense.early == nil)
        #expect(DetectorConfig.lidSense.featurePost == DetectorConfig.lidSense.post)
        var c = DetectorConfig.lidSense; c.early = 0.04
        #expect(c.featurePost == 0.04)
    }

    @Test func quietStreamProducesNothing() {
        #expect(run(Synth.stream(seconds: 20)).isEmpty)
    }

    @Test func noTriggerDuringWarmUp() {
        // A tap in the first 0.3 s (noise floor not yet estimated) is not reported.
        #expect(run(Synth.stream(seconds: 1, taps: [(0.2, 0)])).isEmpty)
    }

    @Test func refractoryPreventsDoubleTriggersFromRinging() {
        // Two taps 150 ms apart: the second falls inside the refractory period.
        let events = run(Synth.stream(seconds: 4, taps: [(2.0, 0), (2.15, 0)]))
        #expect(events.count == 1)
    }

    @Test func sensitivityChangesTrigger() {
        let lo = DetectorConfig.lidSense.withSensitivity(0), hi = DetectorConfig.lidSense.withSensitivity(1)
        #expect(lo.k > DetectorConfig.lidSense.k && hi.k < DetectorConfig.lidSense.k)
        #expect(abs(DetectorConfig.lidSense.withSensitivity(0.5).k - DetectorConfig.lidSense.k) < 1e-9)
    }

    @Test func validatorAcceptsTapsAndRejectsOtherMotion() {
        let v = ValidatorConfig()
        #expect(ImpulseValidator.check(Synth.measures(peak: 6), v) == nil)
        #expect(ImpulseValidator.check(Synth.measures(peak: 6, freq: 70), v) == .highFrequency)
        #expect(ImpulseValidator.check(Synth.measures(peak: 6, ratio: 15), v) == .translational)
        #expect(ImpulseValidator.check(Synth.measures(peak: 6, ratio: 900), v) == .notATap)
        #expect(ImpulseValidator.check(Synth.measures(peak: 6, pre: 0.8), v) == .alreadyMoving)
        #expect(ImpulseValidator.check(Synth.measures(peak: 6, slow: 9), v) == .carried)
        var strict = v
        strict.minPeak = 3
        #expect(ImpulseValidator.check(Synth.measures(peak: 2), strict) == .tooSoft)
    }

    @Test func validatorMeasuresSyntheticTapVersusBuzz() {
        let tap = ImpulseValidator.measure(Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: 1, post: 0.08), preMotion: 0, slowRotation: 0)
        let buzz = ImpulseValidator.measure(Synth.buzzWindow(seed: 2), preMotion: 0, slowRotation: 0)
        #expect(tap.effectiveFrequency < 25)
        #expect(buzz.effectiveFrequency > 60)
        #expect(ImpulseValidator.check(buzz, ValidatorConfig()) != nil)
    }

    @Test func inputGateWindow() {
        let g = InputGate(before: 0.3, after: 0.06)
        let times = [10.0, 20.0]
        #expect(g.blocks(trigger: 10.2, times: times))
        #expect(g.blocks(trigger: 19.95, times: times))
        #expect(!g.blocks(trigger: 10.31, times: times))
        #expect(!g.blocks(trigger: 19.9, times: times))
        #expect(!g.blocks(trigger: 5, times: []))
    }

    /// Regression on a REAL recording from an M2 MacBook Air during ordinary use (typing, clicking, scrolling;
    /// no intentional taps). Every accepted event is a false positive.
    @Test func realEverydayRecordingFalsePositives() throws {
        let rec = try Recording.read(from: Synth.fixturesURL.appendingPathComponent("everyday-60s.lsrec"))
        #expect(rec.meta.source == .hardware)
        #expect(rec.duration > 55)
        let lidsense = DetectionEvaluation.run(rec, config: .lidSense, gate: InputGate())
        let reference = DetectionEvaluation.run(rec, config: .reference, gate: InputGate(before: 0.3, after: 0.15))
        #expect(lidsense.totalFalsePositives <= 1)
        #expect(reference.totalFalsePositives > lidsense.totalFalsePositives)
    }

    @Test func recordingRoundTrip() throws {
        let samples = Array(Synth.stream(seconds: 0.5).prefix(100))
        let meta = RecordingMeta(name: "rt", source: .simulated, labels: [LabelInterval(start: 1, end: 2, category: .tap, zone: 3)])
        let url = Synth.tempDir().appendingPathComponent("rt.lsrec")
        try Recording(meta: meta, samples: samples).write(to: url)
        let back = try Recording.read(from: url)
        #expect(back.samples.count == 100)
        #expect(back.meta.labels == meta.labels)
        #expect(abs(back.samples[7].v.x - samples[7].v.x) < 1e-5)
        #expect(back.samples[7].t == samples[7].t)
    }

    @Test func simulatorIsReproducibleAndLabelled() {
        let taps = Synth.samples(grid: .twoByTwo, perZone: 2).map { ($0.window, $0.zone) }
        var a = Simulator(seed: 5), b = Simulator(seed: 5)
        let ra = a.scenario(taps: taps, background: nil, negativeSeconds: 3)
        let rb = b.scenario(taps: taps, background: nil, negativeSeconds: 3)
        #expect(ra.samples.count == rb.samples.count)
        #expect(ra.samples[5000].v == rb.samples[5000].v)
        #expect(ra.meta.labels.filter { $0.category == .tap }.count == 8)
        #expect(ra.meta.source == .simulated)
        #expect(!(ra.meta.inputEvents ?? []).isEmpty)
    }
}
