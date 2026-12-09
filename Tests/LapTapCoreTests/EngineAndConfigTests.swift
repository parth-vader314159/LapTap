import Foundation
import Testing
@testable import LapTapCore

@Suite("Engine, profiles and persistence")
struct EngineAndConfigTests {
    /// Trains exactly like the app: calibration taps go through the same detector, so the model sees the
    /// same filtering and windowing as live taps.
    func trainedEngine(grid: ZoneGrid = .twoByTwo) -> TapEngine {
        var e = TapEngine(config: .lapTap)
        e.mode = .calibrating
        let plan = (0..<24).map { (t: 1.0 + Double($0) * 1.5, zone: $0 % grid.count) }
        var samples: [TrainingSample] = []
        var i = 0
        for s in Synth.stream(seconds: 38, taps: plan, grid: grid, seed: 77) {
            if let o = e.process(s), o.result == .calibration { samples.append(TrainingSample(zone: plan[i].zone, window: o.window)); i += 1 }
        }
        #expect(samples.count == 24)
        e.model = ZoneModel(samples: samples)
        e.mode = .live
        return e
    }

    func outcomes(_ e: inout TapEngine, _ samples: [MotionSample], inputs: [Double] = []) -> [TapOutcome] {
        samples.compactMap { e.process($0, inputTimes: { inputs }) }
    }

    @Test func acceptsTapsOnTheRightZones() {
        var e = trainedEngine()
        let out = outcomes(&e, Synth.stream(seconds: 8, taps: [(2, 0), (4, 3), (6, 1)]))
        #expect(out.compactMap(\.acceptedZone) == [0, 3, 1])
        #expect(out.allSatisfy { $0.latency < 0.1 })
    }

    @Test func clockDiscontinuityResetsCleanly() {
        // e.g. sleep/wake: a 30 s gap, or a replay restarting the clock. Taps afterwards still work.
        var e = trainedEngine()
        _ = outcomes(&e, Synth.stream(seconds: 3, taps: [(1, 2)]))
        let later = Synth.stream(seconds: 4, taps: [(2, 1)]).map { MotionSample($0.kind, t: $0.t + 30, v: $0.v) }
        #expect(outcomes(&e, later).compactMap(\.acceptedZone) == [1])
    }

    @Test func pausedEngineReportsNothing() {
        var e = trainedEngine()
        e.mode = .paused
        #expect(outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 0)])).isEmpty)
    }

    @Test func typingNearATapSuppressesIt() {
        var e = trainedEngine()
        let out = outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 0)]), inputs: [100 + 1.9])
        #expect(out.count == 1)
        #expect(out[0].result == .rejected(.inputActivity, guess: nil))
    }

    @Test func lidMovementSuppressesTaps() {
        var e = trainedEngine()
        e.noteLidAngle(110, at: 101.7)
        e.noteLidAngle(114, at: 101.9)
        let out = outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 0)]))
        #expect(out.first?.result == .rejected(.lidMoving, guess: nil))
    }

    @Test func disabledZoneIsNotActedOn() {
        var e = trainedEngine()
        e.enabledZones = [1, 2, 3]
        let out = outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 0)]))
        #expect(out.first?.result == .rejected(.zoneOff, guess: 0))
    }

    @Test func calibrationModeHandsEventsToCalibration() {
        var e = TapEngine(config: .lapTap)
        e.mode = .calibrating
        let out = outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 2)]))
        #expect(out.first?.result == .calibration)
    }

    @Test func uncalibratedEngineNeverActs() {
        var e = TapEngine(config: .lapTap)
        e.mode = .live
        let out = outcomes(&e, Synth.stream(seconds: 4, taps: [(2, 2)]))
        #expect(out.allSatisfy { $0.acceptedZone == nil })
    }

    @Test func profileDefaultsAndGridChange() {
        var p = Profile.starter("desk")
        #expect(p.zones.count == 4)
        #expect(p.zones[0].action == .desktopLeft)
        p.calibration = Calibration(grid: .twoByTwo, samples: Synth.samples(grid: .twoByTwo, perZone: 1), windowFilter: .bandPass(low: 3, high: nil), post: 0.08)
        #expect(p.isCalibrated)
        p.setGrid(.threeByThree)
        #expect(p.zones.count == 9)
        #expect(p.calibration == nil)
        #expect(!p.isCalibrated)
    }

    @Test func zoneNames() {
        #expect(ZoneGrid.twoByTwo.name(of: 0) == "Top left")
        #expect(ZoneGrid.threeByThree.name(of: 4) == "Centre")
        #expect(ZoneGrid.threeByThree.name(of: 7) == "Bottom centre")
        #expect(ZoneGrid.leftRight.name(of: 1) == "Right")
        #expect(ZoneGrid.topBottom.name(of: 0) == "Top")
        #expect(ZoneGrid(rows: 9, cols: 0).count == 3)
    }

    @Test func settingsDeriveDetectorConfig() {
        var s = AppSettings()
        var p = Profile.starter("desk")
        p.sensitivity = 0.8
        p.style = .zones
        s.advanced.responsiveness = .careful
        let c = s.detectorConfig(for: p)
        #expect(c.post == 0.17)
        #expect(c.k < DetectorConfig.lapTap.k)
        p.calibration = Calibration(grid: .twoByTwo, samples: [], windowFilter: .bandPass(low: 3, high: nil), post: 0.08,
                                    report: CalibrationReport(zoneReliability: [:], overall: 1, sampleCount: 0, medianStrength: 8))
        #expect(abs((s.detectorConfig(for: p).validator?.minPeak ?? 0) - 2.8) < 1e-9)
    }

    @Test func storeRoundTripAndCorruptionHandling() throws {
        let dir = Synth.tempDir()
        let store = ConfigurationStore(root: dir)
        var settings = AppSettings()
        settings.soundFeedback = true
        var p = Profile.starter("lap")
        p.zones[2].action = .shortcut(name: "Focus")
        p.calibration = Calibration(grid: .twoByTwo, samples: Synth.samples(grid: .twoByTwo, perZone: 2), windowFilter: .bandPass(low: 3, high: nil), post: 0.08)
        settings.activeProfileID = p.id
        try store.save(settings)
        try store.save(p)
        #expect(try store.loadSettings() == settings)
        let (profiles, errors) = store.loadProfiles()
        #expect(errors.isEmpty)
        #expect(profiles == [p])
        // A corrupt profile file is reported and moved aside, never silently dropped.
        try Data("{not json".utf8).write(to: dir.appendingPathComponent("profiles/bad.json"))
        let again = store.loadProfiles()
        #expect(again.profiles.count == 1 && again.errors.count == 1)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("profiles/bad.json.unreadable").path))
        try store.delete(profile: p.id)
        #expect(store.loadProfiles().profiles.isEmpty)
        let attrs = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("settings.json").path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
    }

    @Test func pendingCalibrationResume() throws {
        let store = ConfigurationStore(root: Synth.tempDir())
        let id = UUID()
        try store.savePending(.init(profileID: id, session: CalibrationSession(grid: .twoByThree)))
        #expect(store.loadPending()?.profileID == id)
        #expect(store.loadPending()?.session.grid == .twoByThree)
        try store.savePending(nil)
        #expect(store.loadPending() == nil)
    }

    @Test func missingSettingsGiveDefaults() throws {
        let s = try ConfigurationStore(root: Synth.tempDir()).loadSettings()
        #expect(s == AppSettings())
        #expect(!s.hasCompletedOnboarding)
    }

    @Test func partialSettingsFileKeepsValuesAndDefaultsTheRest() throws {
        // A settings file from an older version: some keys missing, nested objects partial.
        let json = #"{"detectionEnabled": false, "hasCompletedOnboarding": true, "advanced": {"minConfidence": 0.75, "validator": {"maxSlowRotation": 3}}}"#
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(s.detectionEnabled == false && s.hasCompletedOnboarding)
        #expect(s.advanced.minConfidence == 0.75)
        #expect(s.advanced.validator.maxSlowRotation == 3)
        #expect(s.advanced.validator.minTorqueRatio == ValidatorConfig().minTorqueRatio)
        #expect(s.advanced.responsiveness == .fast && s.showTapFeedback && s.activeProfileID == nil)
    }

    @Test func calibrationModelSkipsLearnedTapsShorterThanTheLiveWindow() throws {
        let grid = ZoneGrid.leftRight
        func samples(post: Double) -> [TrainingSample] {
            (0..<12).map { i in
                let w = Synth.tapWindow(zone: i % 2, grid: grid, seed: UInt64(i + 1))
                return TrainingSample(zone: i % 2, window: w.truncated(post: post))
            }
        }
        var cal = Calibration(grid: grid, samples: samples(post: 0.17), windowFilter: DetectorConfig.lapTap.windowFilter, post: 0.17)
        cal.learned = samples(post: 0.08)
        var careful = DetectorConfig.lapTap; careful.post = 0.17
        var fast = DetectorConfig.lapTap; fast.post = 0.08
        #expect(cal.model(for: careful) != nil)
        #expect(cal.model(for: fast) != nil)
        // Fast-mode learned taps (80 ms) must not be mixed into a Careful (170 ms) model, but serve Fast.
        #expect(cal.learnedSamples(usableWith: careful).isEmpty)
        #expect(cal.learnedSamples(usableWith: fast).count == 12)
    }

    @Test func actionSpecsRoundTripAndDescribeThemselves() throws {
        let all: [ActionSpec] = ActionSpec.Kind.allCases.map(ActionSpec.make) + [
            .launchApp(bundleID: "com.apple.Music", name: "Music"), .shortcut(name: "Timer"),
            .keyboardShortcut(KeyCombo(keyCode: 4, modifiers: 0x100000, display: "⌘H")), .openURL("https://example.com"),
        ]
        let data = try JSONEncoder().encode(all)
        #expect(try JSONDecoder().decode([ActionSpec].self, from: data) == all)
        for a in all { #expect(!a.title.isEmpty && !a.symbol.isEmpty) }
        #expect(!ActionSpec.make(.launchApp).isComplete)
        #expect(ActionSpec.launchApp(bundleID: "x", name: "X").isComplete)
        #expect(!ActionSpec.openURL("not a url").isComplete)
        #expect(ActionSpec.volumeUp.needsAccessibility == false)
    }

    @Test func settingsMoveFromTheOldFolderOnce() throws {
        let base = Synth.tempDir()
        let old = base.appendingPathComponent(ConfigurationStore.legacyFolderName), new = base.appendingPathComponent("LapTap")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: old.appendingPathComponent("settings.json"))
        ConfigurationStore.migrate(from: old, to: new)
        #expect(FileManager.default.fileExists(atPath: new.appendingPathComponent("settings.json").path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
        // An existing new folder is never overwritten.
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: old.appendingPathComponent("settings.json"))
        ConfigurationStore.migrate(from: old, to: new)
        #expect(try String(contentsOf: new.appendingPathComponent("settings.json"), encoding: .utf8) == "{}")
    }
}
