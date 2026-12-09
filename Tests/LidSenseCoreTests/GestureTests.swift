import Foundation
import Testing
@testable import LidSenseCore

@Suite("Tap regions: multi-tap, region sequencing, lid nudge")
struct GestureTests {
    // MARK: Helpers

    static var fixture: [TrainingSample]? {
        guard let url = ReferenceDataset.locate() else { return nil }
        return try? ReferenceDataset.load(url).samples
    }

    /// A quiet sensor stream with the given (already high-passed) tap windows added at times `t`.
    static func stream(seconds: Double, taps: [(t: Double, window: TapWindow)], seed: UInt64 = 9) -> [MotionSample] {
        var rng = SplitMix64(seed: seed)
        var out: [MotionSample] = []
        let fs = 800.0
        for i in 0..<Int(seconds * fs) {
            let t = 100 + Double(i) / fs
            var g = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.06 + Vec3(0.2, -0.1, 0)
            var a = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008 + Vec3(0, 0, -1)
            for (tt, w) in taps {
                let k = Int(((t - 100 - tt) * fs).rounded()) + w.trigger
                if k >= 0 && k < w.count {
                    // Fade out the last 40 ms: the recordings stop abruptly, and a hard edge makes the filters ring.
                    let fade = min(1, Double(w.count - 1 - k) / 32)
                    let gain = 0.5 - 0.5 * cos(.pi * fade)
                    g += w.gyro[k] * gain; a += w.accel[min(k, w.accel.count - 1)] * gain
                }
            }
            out.append(MotionSample(.gyro, t: t, v: g))
            out.append(MotionSample(.accel, t: t + 0.0004, v: a))
        }
        return out
    }

    static var gestureConfig: DetectorConfig {
        var c = DetectorConfig.lidSense
        c.followUp = FollowUpTrigger()
        return c
    }

    static func events(_ samples: [MotionSample], config: DetectorConfig = gestureConfig) -> [DetectedEvent] {
        var d = StreamingDetector(config: config)
        return samples.compactMap { d.process($0) }
    }

    // MARK: Multi-tap detection on REAL taps

    @Test(.enabled(if: GestureTests.fixture != nil))
    func wobbleAfterARealTapIsNotASecondTap() throws {
        let taps = try #require(Self.fixture)
        var extra = 0
        for (i, s) in taps.enumerated() {
            let ev = Self.events(Self.stream(seconds: 5, taps: [(4, s.window)], seed: UInt64(i)))
            #expect(ev.count >= 1)
            extra += max(0, ev.count - 1)
        }
        // Every one of the 60 real taps rings for >150 ms; none of that ringing may count as another tap.
        #expect(extra == 0, "follow-up triggers on wobble: \(extra) of \(taps.count)")
    }

    @Test(.enabled(if: GestureTests.fixture != nil))
    func realLidTapWobbleNeverStartsANewTapWithTheBaseTriggerOn() throws {
        let taps = try #require(Self.fixture)
        var config = Self.gestureConfig
        config.accelTrigger = AccelTrigger()
        var newTaps = 0, followUps = 0
        for (i, s) in taps.enumerated() {
            let ev = Self.events(Self.stream(seconds: 5, taps: [(4, s.window)], seed: UInt64(i)), config: config)
            newTaps += ev.filter { !$0.followUp }.count - 1
            followUps += ev.filter(\.followUp).count
        }
        // Follow-ups after a lid-edge tap are dropped by the sequencer; a *new* tap would run a second action.
        #expect(newTaps == 0, "wobble started \(newTaps) new taps (follow-ups: \(followUps))")
    }

    @Test(.enabled(if: GestureTests.fixture != nil))
    func relaxedRealDoubleTapsAreCounted() throws {
        let taps = try #require(Self.fixture)
        func rate(gap: Double, _ config: DetectorConfig) -> Double {
            var found = 0, total = 0
            for i in stride(from: 0, to: taps.count - 1, by: 2) where taps[i].zone == taps[i + 1].zone {
                let s = Self.stream(seconds: 5, taps: [(4, taps[i].window), (4 + gap, taps[i + 1].window)], seed: UInt64(i))
                total += 1
                if Self.events(s, config: config).count == 2 { found += 1 }
            }
            return Double(found) / Double(total)
        }
        // A relaxed "knock… knock" (0.25–0.3 s apart) is counted; the zone detector alone never saw both taps.
        #expect(rate(gap: 0.3, Self.gestureConfig) >= 0.95)
        #expect(rate(gap: 0.25, Self.gestureConfig) >= 0.8)
        #expect(rate(gap: 0.3, .lidSense) == 0)
    }

    // MARK: Left / right on REAL taps

    @Test(.enabled(if: GestureTests.fixture != nil))
    func topCornerSidesAreToldApartFromFourTapsEach() throws {
        let all = try #require(Self.fixture)
        let top = all.filter { $0.zone < 2 }   // fixture zones 0/1 = top-left/top-right
        var o = ModelOptions(); o.post = GestureSettings.featurePost
        let curve = ClassifierEvaluation.learningCurve(top, options: o, sizes: [GestureSettings.calibrationTapsPerRegion], repeats: 50)
        let acc = try #require(curve.first?.1)
        #expect(acc >= 0.97, "left/right accuracy \(acc)")
    }

    // MARK: Sequencer

    @Test func lidEdgeTapsActAtOnceAndBaseTapsWaitForMore() {
        var q = TapSequencer(settings: GestureSettings())   // base: up to 3 taps
        // A lid edge takes single taps only: final immediately.
        #expect(q.add(region: .topEdge, at: 10) == [.taps(region: .topEdge, count: 1)])
        // The lid's wobble arriving as a follow-up after that is ignored.
        #expect(q.add(region: nil, at: 10.3).isEmpty)
        #expect(q.flush(now: 12) == nil)
        // A base tap waits; a follow-up counts towards it; the gap ends it.
        #expect(q.add(region: .leftPalmRest, at: 20).isEmpty)
        #expect(q.add(region: nil, at: 20.3).isEmpty)
        #expect(q.flush(now: 20.8) == nil)
        #expect(q.flush(now: 20.91) == .taps(region: .leftPalmRest, count: 2))
        // Three taps complete at once; the region is the first tap's.
        _ = q.add(region: .aboveKeys, at: 30); _ = q.add(region: nil, at: 30.3)
        #expect(q.add(region: .aboveKeys, at: 30.6) == [.taps(region: .aboveKeys, count: 3)])
        // A tap elsewhere ends a pending gesture and starts its own.
        _ = q.add(region: .rightPalmRest, at: 40)
        #expect(q.add(region: .leftEdge, at: 40.2) == [.taps(region: .rightPalmRest, count: 1), .taps(region: .leftEdge, count: 1)])
        // A late tap ends the previous gesture first.
        _ = q.add(region: .rightPalmRest, at: 50)
        #expect(q.add(region: .rightPalmRest, at: 51) == [.taps(region: .rightPalmRest, count: 1)])
        // With one tap allowed on the base, every tap is final at once.
        var g = GestureSettings(); g.multiTapRegions = []
        var single = TapSequencer(settings: g)
        #expect(single.add(region: .leftPalmRest, at: 1) == [.taps(region: .leftPalmRest, count: 1)])
    }

    @Test func baseTapsWaitOnlyForTapCountsThatHaveActions() {
        var g = GestureSettings()
        // Left palm rest: no double- or triple-tap action → acts at once.
        g.set(ZoneSettings(action: .none), for: .taps(region: .leftPalmRest, count: 2))
        g.set(ZoneSettings(action: .none), for: .taps(region: .leftPalmRest, count: 3))
        // Right palm rest: triple tap switched off, double tap kept → waits for two at most.
        var off = g.setting(for: .taps(region: .rightPalmRest, count: 3)); off.enabled = false
        g.set(off, for: .taps(region: .rightPalmRest, count: 3))
        #expect(g.listenedTaps(for: .leftPalmRest) == 1)
        #expect(g.listenedTaps(for: .rightPalmRest) == 2)
        #expect(g.listenedTaps(for: .aboveKeys) == 3)
        #expect(g.listenedTaps(for: .topEdge) == 1)
        var q = TapSequencer(settings: g)
        #expect(q.add(region: .leftPalmRest, at: 1) == [.taps(region: .leftPalmRest, count: 1)])
        #expect(q.add(region: .rightPalmRest, at: 5).isEmpty)
        #expect(q.add(region: nil, at: 5.3) == [.taps(region: .rightPalmRest, count: 2)])
        // Only single-tap actions anywhere: no multi-tap listening at all.
        g.regions = [.topEdge, .leftPalmRest]
        #expect(!g.usesMultiTap)
    }

    // MARK: Lid nudge

    static func feed(_ d: inout LidNudgeDetector, _ angles: [(Double, Int)]) -> [LidGesture] {
        angles.compactMap { d.add($0.1, at: $0.0) }
    }

    /// Lid-angle readings at 20 Hz from a function of time.
    static func lid(_ seconds: Double, from t0: Double = 0, _ f: (Double) -> Double) -> [(Double, Int)] {
        stride(from: 0.0, to: seconds, by: 0.05).map { (t0 + $0, Int(f($0).rounded())) }
    }

    @Test func lidNudgeBackAndForward() {
        var d = LidNudgeDetector()
        // Rest at 110°, push back 5° and return within ~0.7 s.
        let back = Self.lid(4) { t in t < 2 ? 110 : t < 2.7 ? 110 + 5 * sin(.pi * (t - 2) / 0.7) : 110 }
        #expect(Self.feed(&d, back) == [.lidBack])
        let fwd = Self.lid(4, from: 4) { t in t < 2 ? 110 : t < 2.8 ? 110 - 6 * sin(.pi * (t - 2) / 0.8) : 110 }
        #expect(Self.feed(&d, fwd) == [.lidForward])
    }

    @Test func adjustingOrClosingTheLidIsNotANudge() {
        var d = LidNudgeDetector()
        // Move from 110° to 118° and leave it there.
        #expect(Self.feed(&d, Self.lid(5) { t in t < 2 ? 110 : min(118, 110 + 16 * (t - 2)) }).isEmpty)
        // Slowly close it.
        #expect(Self.feed(&d, Self.lid(6, from: 5) { t in 118 - 10 * t }).isEmpty)
        // Sensor jitter of ±1°.
        #expect(Self.feed(&d, Self.lid(5, from: 11) { t in 100 + (Int(t * 20) % 3 == 0 ? 1 : 0) }).isEmpty)
        // Too slow a there-and-back (3 s) is an adjustment, not a nudge.
        #expect(Self.feed(&d, Self.lid(7, from: 16) { t in t < 2 ? 100 : t < 5 ? 100 + 6 * sin(.pi * (t - 2) / 3) : 100 }).isEmpty)
    }

    // MARK: Settings

    @Test func gestureListFollowsTheSettings() {
        var g = GestureSettings()
        // Lid edges: single taps; base regions: up to 3 by default. Lid nudge is off by default.
        #expect(g.gestures.map(\.id) == ["topEdge1", "leftEdge1", "rightEdge1",
                                         "aboveKeys1", "aboveKeys2", "aboveKeys3",
                                         "leftPalmRest1", "leftPalmRest2", "leftPalmRest3",
                                         "rightPalmRest1", "rightPalmRest2", "rightPalmRest3"])
        g.multiTapRegions = [.rightPalmRest]; g.lidNudge = true; g.regions = [.topEdge, .rightPalmRest, .leftPalmRest]
        #expect(g.gestures.map(\.id) == ["topEdge1", "leftPalmRest1", "rightPalmRest1", "rightPalmRest2", "rightPalmRest3", "lidBack", "lidForward"])
        #expect(!g.takesMultiTap(.leftPalmRest) && g.takesMultiTap(.rightPalmRest))
        g.regions = [.topEdge, .rightPalmRest]
        #expect(g.usesBody && g.usesMultiTap)
        g.regions = [.leftEdge, .rightEdge]
        #expect(!g.usesBody && !g.usesMultiTap)   // lid edges never wait for more taps
        #expect(!g.isReady && g.uncalibratedRegions == [.leftEdge, .rightEdge])
        #expect(g.setting(for: .taps(region: .leftEdge, count: 1)).action == .desktopLeft)
        g.set(ZoneSettings(action: .toggleWiFi), for: .taps(region: .leftEdge, count: 1))
        #expect(g.setting(for: .taps(region: .leftEdge, count: 1)).action == .toggleWiFi)
        // Region ids are the zone ids of the regions grid.
        #expect(ZoneGrid.regions.count == 6 && ZoneGrid.regions.lidCount == 3)
        #expect(TapRegion.allCases.allSatisfy { ZoneGrid.regions.isBody($0.rawValue) == !$0.isLid })
        #expect(ZoneGrid.regions.name(of: TapRegion.aboveKeys.rawValue) == "Above the keys")
    }

    /// SIMULATED: modelled base taps and a modelled knock (buzz-like jolt); real knocks come from the user.
    func knockCalibration(knocks: Int) -> Calibration {
        var samples: [TrainingSample] = []
        for i in 0..<5 {
            samples.append(TrainingSample(zone: TapRegion.topEdge.rawValue, window: Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: UInt64(i))))
            samples.append(TrainingSample(zone: TapRegion.leftPalmRest.rawValue, window: Synth.bodyWindow(left: true, seed: UInt64(i))))
            samples.append(TrainingSample(zone: TapRegion.rightPalmRest.rawValue, window: Synth.bodyWindow(left: false, seed: UInt64(i))))
        }
        var cal = Calibration(grid: .regions, samples: samples, windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.17)
        cal.knocks = (0..<knocks).map { TrainingSample(zone: ZoneModel.knockZone, window: Synth.buzzWindow(seed: 500 + UInt64($0))) }
        return cal
    }

    @Test func taughtKnocksAreIgnoredAndTapsStillRecognised() throws {
        let active: Set<Int> = [1, 3, 5]
        let cal = knockCalibration(knocks: 8)
        let m = try #require(cal.regionModel(active: active))
        #expect(m.zones.first == ZoneModel.knockZone)
        for i in 0..<5 { #expect(m.predict(Synth.buzzWindow(seed: 900 + UInt64(i))).zone == ZoneModel.knockZone) }
        for i in 0..<5 { #expect(m.predict(Synth.bodyWindow(left: true, seed: 700 + UInt64(i))).zone == TapRegion.leftPalmRest.rawValue) }
        // Too few knocks: not used as a class yet.
        #expect(knockCalibration(knocks: 3).regionModel(active: active)?.zones.contains(ZoneModel.knockZone) == false)
        // The engine turns a knock prediction into an ignored event, never an action.
        var e = TapEngine(config: .lidSense)
        e.bodyZones = [3, 5]
        #expect(e.judge(m.predict(Synth.buzzWindow(seed: 950))) == .rejected(.deskKnock, guess: nil))
    }

    @Test func teachingKnocksDropsKnockLikeLearnedTaps() {
        var cal = knockCalibration(knocks: 8)
        cal.learned = [TrainingSample(zone: TapRegion.leftPalmRest.rawValue, window: Synth.buzzWindow(seed: 990)),
                       TrainingSample(zone: TapRegion.leftPalmRest.rawValue, window: Synth.bodyWindow(left: true, seed: 991))]
        let clean = cal.droppingKnockLikeLearned(active: [1, 3, 5])
        #expect(clean.learned.count == 1)
    }

    @Test func calibrationsSavedBeforeKnocksLoad() throws {
        var cal = knockCalibration(knocks: 0)
        let data = try JSONEncoder().encode(cal)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "knocks")
        let old = try JSONSerialization.data(withJSONObject: json)
        let loaded = try JSONDecoder().decode(Calibration.self, from: old)
        #expect(loaded.knocks.isEmpty && loaded.samples.count == cal.samples.count)
        cal.knocks = [TrainingSample(zone: -1, window: Synth.buzzWindow(seed: 1))]
        #expect(try JSONDecoder().decode(Calibration.self, from: JSONEncoder().encode(cal)) == cal)
    }

    @Test func readinessNeedsThreeTapsOnEveryRegionInUse() {
        var g = GestureSettings()
        g.regions = [.topEdge, .leftPalmRest]
        let samples = (0..<3).flatMap { i in [TrainingSample(zone: 1, window: Synth.tapWindow(zone: 0, grid: .twoByTwo, seed: UInt64(i))),
                                              TrainingSample(zone: 3, window: Synth.bodyWindow(left: true, seed: UInt64(i)))] }
        g.calibration = Calibration(grid: .regions, samples: samples, windowFilter: DetectorConfig.lidSense.windowFilter, post: 0.17)
        #expect(g.isReady)
        g.regions.insert(.aboveKeys)
        #expect(!g.isReady && g.uncalibratedRegions == [.aboveKeys])
    }

    @Test func settingsFromTheLeftRightVersionLoadCleanly() throws {
        // Saved by the previous version: left/right bindings and a 1 × 2 side calibration.
        let old = """
        {"useSides": true, "maxTaps": 2, "lidNudge": true, "bindings": {"L1": {"action": {"mute": {}}, "enabled": true, "sensitivity": 0}},
         "sideCalibration": null}
        """
        let g = try JSONDecoder().decode(GestureSettings.self, from: Data(old.utf8))
        #expect(g.regions == Set(TapRegion.allCases))
        #expect(g.bindings.isEmpty && g.calibration == nil)
        #expect(g.multiTapRegions == [.leftPalmRest, .aboveKeys, .rightPalmRest] && g.lidNudge)   // old "up to 2" → on everywhere
        let single = try JSONDecoder().decode(GestureSettings.self, from: Data(#"{"maxTaps": 1}"#.utf8))
        #expect(single.multiTapRegions.isEmpty)
        let round = try JSONDecoder().decode(GestureSettings.self, from: JSONEncoder().encode(g))
        #expect(round == g)
    }

    @Test func everyActionKindRoundTrips() throws {
        for k in ActionSpec.Kind.allCases {
            let a = ActionSpec.make(k)
            #expect(a.kind == k)
            #expect(try JSONDecoder().decode(ActionSpec.self, from: JSONEncoder().encode(a)) == a)
        }
        // Every kind is offered in the action menu exactly once (besides "No action").
        let listed = ActionSpec.Kind.groups.flatMap(\.1)
        #expect(Set(listed).count == listed.count && Set(listed).union([.none]) == Set(ActionSpec.Kind.allCases))
        #expect(!ActionSpec.openFile(path: "", name: "").isComplete && ActionSpec.openFile(path: "/tmp", name: "tmp").isComplete)
    }

    // MARK: Engine and profile wiring

    @Test(.enabled(if: GestureTests.fixture != nil))
    func engineInGestureModeAcceptsTapsAndFollowUpsWithoutAModel() throws {
        let taps = try #require(Self.fixture)
        var e = TapEngine(config: Self.gestureConfig)
        e.mode = .live
        e.gestureMode = true
        e.inputGate = nil
        let s = Self.stream(seconds: 5, taps: [(2, taps[0].window), (2.3, taps[1].window)])
        let outs = s.compactMap { e.process($0) }
        #expect(outs.count == 2)
        guard outs.count == 2 else { return }
        if case .accepted(let z, _) = outs[0].result { #expect(z == 0) } else { Issue.record("first tap not accepted: \(outs[0].result)") }
        #expect(!outs[0].followUp)
        #expect(outs[1].followUp)
        if case .accepted = outs[1].result {} else { Issue.record("follow-up not accepted: \(outs[1].result)") }
    }

    @Test func oldProfilesOpenInGestureStyleAndKeepTheirZones() throws {
        var p = Profile(name: "Desk", symbol: "desktopcomputer")
        p.zones[0].action = .mute
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
        json.removeValue(forKey: "style"); json.removeValue(forKey: "gestures")
        let q = try JSONDecoder().decode(Profile.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(q.style == .gestures)
        #expect(q.gestures == GestureSettings())
        #expect(q.zones[0].action == .mute)
        #expect(!q.isReady)   // left/right still has to be taught
    }

    @Test func followUpTriggerOnlyWhenMultiTapGesturesAreOn() {
        var p = Profile(name: "Desk", symbol: "desktopcomputer")
        let settings = AppSettings()
        #expect(settings.detectorConfig(for: p).followUp != nil)
        p.gestures.multiTapRegions = []
        #expect(settings.detectorConfig(for: p).followUp == nil)
        #expect(settings.detectorConfig(for: p).accelTrigger != nil)   // base regions in use
        p.gestures.multiTapRegions = [.aboveKeys]
        #expect(settings.detectorConfig(for: p).followUp != nil)
        p.gestures.regions = [.topEdge, .leftEdge]
        #expect(settings.detectorConfig(for: p).followUp == nil)       // lid edges: single taps only
        #expect(settings.detectorConfig(for: p).accelTrigger == nil)
        p.style = .zones
        #expect(settings.detectorConfig(for: p).followUp == nil)
    }

    // MARK: Base taps (SIMULATED: no real palm-rest or above-the-keys recordings exist yet)

    @Test func simulatedDoubleTapOnThePalmRestIsCountedOnce() {
        var config = Self.gestureConfig
        config.accelTrigger = AccelTrigger()
        let a = Synth.bodyWindow(left: true, seed: 1, post: 0.17), b = Synth.bodyWindow(left: true, seed: 2, post: 0.17)
        let single = Self.events(Self.stream(seconds: 5, taps: [(3, a)]), config: config)
        #expect(single.count == 1)
        let double = Self.events(Self.stream(seconds: 5, taps: [(3, a), (3.3, b)]), config: config)
        #expect(double.count == 2)
        #expect(double.map(\.followUp) == [false, true])
    }
}
