import Foundation
import Testing
@testable import LidSenseCore

@Suite("Hinge-aware thresholds, palm-rest zones, easier calibration")
struct HingeAndBodyTests {
    // MARK: Layout

    @Test func bodyZonesFollowTheLidZones() throws {
        let g = ZoneGrid.twoByTwo.withBody(true)
        #expect(g.count == 6 && g.lidCount == 4 && Array(g.bodyZones) == [4, 5])
        #expect(g.name(of: 4) == "Left palm rest" && g.name(of: 5) == "Right palm rest")
        #expect(g.isBody(5) && !g.isBody(3))
        #expect(g.lidOnly == .twoByTwo && g != .twoByTwo)
        // Files written before body zones existed still decode.
        let old = try JSONDecoder().decode(ZoneGrid.self, from: Data(#"{"rows":2,"cols":2}"#.utf8))
        #expect(old == .twoByTwo && !old.hasBodyZones)
        let back = try JSONDecoder().decode(ZoneGrid.self, from: JSONEncoder().encode(g))
        #expect(back == g)
    }

    @Test func switchingPalmRestsKeepsTheLidCalibrationAndActions() {
        var p = Profile(name: "Desk", symbol: "desktopcomputer")
        let samples = Synth.samples(grid: .twoByTwo, perZone: 5)
        p.calibration = Calibration(grid: .twoByTwo, samples: samples, windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.17)
        p.zones[1].action = .mute
        p.setBodyZones(true)
        #expect(p.zones.count == 6 && p.zones[1].action == .mute && p.zones[4].action == .none)
        #expect(p.isCalibrated && p.calibration?.samples.count == 20)
        #expect(p.uncalibratedZones == [4, 5])
        // Changing the lid layout keeps the palm-rest switch.
        var q = p
        q.setGrid(.threeByThree)
        #expect(q.grid.hasBodyZones && q.zones.count == 11 && q.calibration == nil)
        p.calibration?.samples += (0..<4).map { TrainingSample(zone: 4, window: Synth.bodyWindow(left: true, seed: UInt64($0))) }
        p.setBodyZones(false)
        #expect(p.zones.count == 4 && p.calibration?.samples.allSatisfy { $0.zone < 4 } == true && p.isCalibrated)
    }

    // MARK: Hinge-aware strength

    @Test func thresholdsFollowTheWeakestZoneNotTheAverage() {
        var p = Profile(name: "Desk", symbol: "desktopcomputer")
        p.style = .zones
        // Top-row taps twist the Mac ~8 °/s, bottom-row (near the hinge) taps only ~1.5 °/s.
        let report = CalibrationReport(zoneReliability: [:], overall: 1, sampleCount: 20, medianStrength: 5,
                                       zoneStrength: [0: 8, 1: 8, 2: 1.5, 3: 1.6])
        p.calibration = Calibration(grid: .twoByTwo, samples: Synth.samples(grid: .twoByTwo, perZone: 3),
                                    windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.17, report: report)
        let c = AppSettings().detectorConfig(for: p)
        #expect(abs(c.floor - 0.6) < 1e-9)                     // trigger floor lowered for the weak row
        #expect((c.validator?.minPeak ?? 9) <= 0.6 + 1e-9)     // a 0.7 °/s bottom tap is no longer "too soft"
        #expect(c.accelTrigger == nil)
        // Without per-zone data (older calibrations) the overall median is used, as before.
        p.calibration?.report?.zoneStrength = nil
        let old = AppSettings().detectorConfig(for: p)
        #expect(abs((old.validator?.minPeak ?? 0) - max(old.floor, 0.35 * 5)) < 1e-9)
        p.setBodyZones(true)
        #expect(AppSettings().detectorConfig(for: p).accelTrigger != nil)
    }

    @Test func calibrationReportsStrengthPerZone() {
        var samples = Synth.samples(grid: .twoByTwo, perZone: 5)
        for i in samples.indices where samples[i].zone >= 2 {
            samples[i].window = Synth.tapWindow(zone: samples[i].zone, grid: .twoByTwo, strength: 2, seed: UInt64(i))
        }
        let r = CalibrationSession.evaluate(samples, grid: .twoByTwo)
        let s = r.zoneStrength ?? [:]
        #expect(s[2]! < s[0]! / 2)
        #expect(r.weakestLidStrength(grid: .twoByTwo) == min(s[2]!, s[3]!))
    }

    // MARK: Easier calibration

    @Test func undoPutsTheTapBack() {
        var s = CalibrationSession(grid: .twoByTwo)
        for i in 0..<5 {
            let w = Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: UInt64(i), post: 0.17)
            _ = s.submit(window: w, measures: ImpulseValidator.measure(w, preMotion: 0.1, slowRotation: 0.1), rejection: nil)
        }
        #expect(s.currentZone == 1 && s.samples.count == 5 && s.canUndo)
        s.undoLast()
        #expect(s.currentZone == 0 && s.remainingInVisit == 1 && s.samples.count == 4)
    }

    @Test func nearHingeTooSoftAdviceIsSpecific() {
        let soft = CalibrationSession.screen(measures: Synth.measures(peak: 0.6), rejection: nil, nearHinge: true)
        #expect(soft?.detail.contains("hinge") == true)
        let top = CalibrationSession.screen(measures: Synth.measures(peak: 0.6), rejection: nil)
        #expect(top?.detail.contains("hinge") == false)
    }

    @Test func palmRestCalibrationAcceptsBumpLikeTaps() {
        var s = CalibrationSession(grid: .twoByTwo.withBody(true), zones: [4, 5])
        #expect(s.currentZone == 4)
        let w = Synth.bodyWindow(left: true, seed: 1)
        let m = ImpulseValidator.measure(w, preMotion: 0.05, slowRotation: 0.1)
        #expect(ImpulseValidator.check(m, ValidatorConfig()) == .translational)   // a lid tap check would refuse it
        let fb = s.submit(window: w, measures: m, rejection: .translational)
        #expect(fb.kind == .good && s.count(for: 4) == 1)
        // Typing still isn't a palm-rest tap.
        #expect(s.submit(window: w, measures: m, rejection: .inputActivity).kind == .retry)
    }

    @Test func practiceFeedbackCoversTheRange() {
        #expect(TapCoach.assess(Synth.measures(peak: 0.5), rejection: nil).kind == .retry)
        #expect(TapCoach.assess(Synth.measures(peak: 80), rejection: nil).kind == .retry)
        #expect(TapCoach.assess(Synth.measures(peak: 7), rejection: nil).kind == .good)
        #expect(TapCoach.assess(Synth.measures(peak: 7), rejection: .translational).kind == .retry)
        #expect(TapCoach.gaugePosition(peakGyro: 7) > TapCoach.gaugePosition(peakGyro: 2))
        #expect(TapCoach.idealGauge.contains(TapCoach.gaugePosition(peakGyro: 7)))
    }

    // MARK: Engine: palm-rest decisions

    func bodyModel() -> ZoneModel {
        let grid = ZoneGrid.twoByTwo.withBody(true)
        var samples = Synth.samples(grid: .twoByTwo, perZone: 8).map { s -> TrainingSample in
            var x = s; x.window = s.window.truncated(post: 0.08); return x
        }
        for i in 0..<8 {
            samples.append(TrainingSample(zone: 4, window: Synth.bodyWindow(left: true, seed: UInt64(10 + i))))
            samples.append(TrainingSample(zone: 5, window: Synth.bodyWindow(left: false, seed: UInt64(10 + i))))
        }
        #expect(grid.count == 6)
        var o = ModelOptions(); o.post = 0.08
        return ZoneModel(samples: samples, options: o)!
    }

    func event(_ w: TapWindow, _ r: RejectionReason?) -> DetectedEvent {
        DetectedEvent(triggerTime: 1, decisionTime: 1.08, window: w, threshold: 1, noiseLevel: 0.1,
                      measures: ImpulseValidator.measure(w, preMotion: 0.05, slowRotation: 0.1), rejection: r, source: .accel)
    }

    @Test func bumpThatMatchesAPalmRestIsAccepted() {
        var e = TapEngine(config: .lidSense)
        e.model = bodyModel()
        e.mode = .live
        let w = Synth.bodyWindow(left: false, seed: 999)
        // Without palm-rest zones switched on, the validator's verdict stands.
        #expect(e.decide(event(w, .translational), inputTimes: []).result == .rejected(.translational, guess: nil))
        e.bodyZones = [4, 5]
        #expect(e.decide(event(w, .translational), inputTimes: []).acceptedZone == 5)
        // Typing next to the trackpad is still gated.
        #expect(e.decide(event(w, .translational), inputTimes: [1.0]).acceptedZone == nil)
        // A bump that looks like a lid tap does not get the palm-rest exemption.
        let lid = Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: 4242, post: 0.08)
        #expect(e.decide(event(lid, .translational), inputTimes: []).acceptedZone == nil)
        // A turned-off palm rest is reported as such.
        e.enabledZones = [0, 1, 2, 3, 4]
        #expect(e.decide(event(w, .translational), inputTimes: []).result == .rejected(.zoneOff, guess: 5))
    }

    @Test func accelerometerTriggerCatchesJoltsTheGyroMisses() {
        // A palm-rest-like jolt: clear on the accelerometer, below the gyro trigger.
        var samples: [MotionSample] = []
        var rng = SplitMix64(seed: 5)
        for i in 0..<Int(6 * 800.0) {
            let t = 100 + Double(i) / 800
            let dt = t - 104
            var g = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.06
            var a = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008 + Vec3(0, 0, -1)
            if dt >= 0 {
                a += Vec3(0, 0, -0.1) * exp(-dt / 0.008) * cos(2 * .pi * 40 * dt)
                g += Vec3(0.3, 0.3, 0) * exp(-dt / 0.02) * sin(2 * .pi * 18 * dt)
            }
            samples.append(MotionSample(.gyro, t: t, v: g))
            samples.append(MotionSample(.accel, t: t + 0.0004, v: a))
        }
        var gyroOnly = StreamingDetector(config: .lidSense)
        #expect(samples.compactMap { gyroOnly.process($0) }.isEmpty)
        var c = DetectorConfig.lidSense
        c.accelTrigger = AccelTrigger()
        var both = StreamingDetector(config: c)
        let events = samples.compactMap { both.process($0) }
        #expect(events.count == 1)
        #expect(events.first?.source == .accel)
        #expect(abs((events.first?.triggerTime ?? 0) - 104) < 0.02)
    }
}
