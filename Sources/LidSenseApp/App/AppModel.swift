import AppKit
import Foundation
import LidSenseActions
import LidSenseCore
import LidSenseSensors
import Observation
import ServiceManagement
import SwiftUI

/// One scored practice tap.
struct PracticeResult: Identifiable, Equatable {
    let id = UUID()
    let feedback: SampleFeedback
    let strength: Double
}


/// The last gesture recognised (shown in test mode and on the Overview).
struct GestureEvent: Equatable {
    var gesture: LidGesture
    var date = Date()
}

/// A short-lived highlight of a zone on the MacBook drawings.
struct ZoneFlash: Equatable {
    var zone: Int?
    var accepted: Bool
    var label: String
    var date = Date()
}

/// Everything the UI shows and every change it makes goes through here. Main actor only; the sensor
/// pipeline runs on its own thread and reports back via `handle(_:)`.
@MainActor @Observable
final class AppModel {
    let store: ConfigurationStore
    @ObservationIgnored let pipeline: SensorPipeline
    @ObservationIgnored private let executor: ActionExecuting
    @ObservationIgnored let hud = FeedbackHUD()
    let hardware: HardwareReport

    private(set) var settings: AppSettings
    private(set) var profiles: [Profile]
    private(set) var sensorState: SensorState = .stopped
    private(set) var recent: [TapOutcome] = []
    private(set) var flash: ZoneFlash?
    /// Problems worth telling the user about (unreadable files, failed saves, failed actions).
    var notice: String?

    // Permissions (polled; macOS sends no notification when they change).
    private(set) var hasInputMonitoring = Permissions.inputMonitoring
    private(set) var hasAccessibility = Permissions.accessibility
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    // Calibration
    private(set) var calibration: CalibrationSession?
    private(set) var calibrationProfileID: UUID?
    private(set) var lastGesture: GestureEvent?
    @ObservationIgnored private var sequencer = TapSequencer(settings: GestureSettings())
    @ObservationIgnored private var sequencerTimer: Timer?
    @ObservationIgnored private var cachedRegionModel: (key: String, model: ZoneModel?)?
    private(set) var calibrationFeedback: (feedback: SampleFeedback, id: UUID)?
    private(set) var calibrationSummary: CalibrationReport?
    /// The grid the summary is about (zones, or `.regions`).
    private(set) var calibrationSummaryGrid: ZoneGrid?
    private(set) var pendingResume: ConfigurationStore.PendingCalibration?

    /// Tap practice (the "perfect tap" guide): every candidate is scored, nothing is stored or run.
    private(set) var practicing = false
    private(set) var practice: [PracticeResult] = []

    /// While on, recognised taps are shown but no action runs (the zone tester and onboarding use it).
    private(set) var testMode = false
    private(set) var lastTest: TapOutcome?

    @ObservationIgnored private var cachedModel: (key: String, model: ZoneModel?)?
    @ObservationIgnored private var learning = false
    @ObservationIgnored private var nextLearnAllowed = Date.distantPast
    /// The last tap ignored as unfamiliar/uncertain: if the user retries at once and the retry is recognised as the
    /// zone this one was guessed as, both are learned (see `LearningPolicy.learnRetries`).
    @ObservationIgnored private var lastIgnored: (outcome: TapOutcome, reason: RejectionReason, guess: Int)?
    @ObservationIgnored private var timers: [Timer] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(store: ConfigurationStore = ConfigurationStore(root: ConfigurationStore.defaultRoot),
         executor: ActionExecuting = SystemActionExecutor(), startSensor: Bool = true) {
        self.store = store
        self.executor = executor
        hardware = HardwareReport.probe()
        var problems: [String] = []
        var settings: AppSettings
        do { settings = try store.loadSettings() } catch {
            settings = AppSettings()
            problems.append("Settings couldn't be read and were reset (\(error.localizedDescription)).")
        }
        let loaded = store.loadProfiles()
        var profiles = loaded.profiles
        problems += loaded.errors.map { "A profile couldn't be read and was set aside: \($0.localizedDescription)" }
        if profiles.isEmpty {
            profiles = [Profile.starter("desk"), Profile.starter("lap"), Profile.starter("sofa")]
            for p in profiles { try? store.save(p) }
        }
        if settings.activeProfileID == nil || !profiles.contains(where: { $0.id == settings.activeProfileID }) {
            settings.activeProfileID = profiles.first?.id
        }
        self.settings = settings
        self.profiles = profiles
        pipeline = SensorPipeline(config: settings.detectorConfig(for: nil))
        if !problems.isEmpty { notice = problems.joined(separator: "\n") }

        if let pending = store.loadPending(), let p = profiles.first(where: { $0.id == pending.profileID }),
           p.grid == pending.session.grid, pending.session.phase != .complete {
            pendingResume = pending
        } else {
            try? store.savePending(nil)
        }

        let log = ProcessInfo.processInfo.environment["LIDSENSE_LOG"] != nil   // developer logging to stderr
        pipeline.onOutcome = { [weak self] o in
            if log { FileHandle.standardError.write(Data("outcome: \(o.summary) peak=\(o.measures.peakGyro)\n".utf8)) }
            self?.handle(o)
        }
        pipeline.onLidGesture = { [weak self] g in
            if log { FileHandle.standardError.write(Data("gesture: \(g.title)\n".utf8)) }
            self?.perform(gesture: g)
        }
        pipeline.onState = { [weak self] s in
            if log { FileHandle.standardError.write(Data("sensor: \(s)\n".utf8)) }
            self?.sensorState = s
        }
        applyEngine()
        if !startSensor { sensorState = .running } else if hardware.isSupported { pipeline.start() } else { sensorState = .unsupported(hardware.explanation) }

        timers.append(Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pipeline.reopenSensor() }
        })
    }

    // MARK: Derived state

    var activeProfile: Profile? { profiles.first { $0.id == settings.activeProfileID } }
    var activeIndex: Int? { profiles.firstIndex { $0.id == settings.activeProfileID } }
    var isCalibrating: Bool { calibration != nil }

    /// Teaching desk knocks: every event is collected as a "not a tap" example for the active profile.
    struct KnockTeaching: Equatable { var profileID: UUID; var windows: [TapWindow] = []; var target = 8 }
    private(set) var knockTeaching: KnockTeaching?

    func startKnockTeaching() {
        guard let p = activeProfile, p.gestures.calibration != nil, !isCalibrating else { return }
        setTestMode(false)
        setPracticing(false)
        knockTeaching = KnockTeaching(profileID: p.id)
        applyEngine()
    }

    func cancelKnockTeaching() {
        knockTeaching = nil
        applyEngine()
    }

    func forgetKnocks() {
        updateActiveProfile { $0.gestures.calibration?.knocks = [] }
    }

    private func finishKnockTeaching() {
        guard let k = knockTeaching else { return }
        knockTeaching = nil
        let samples = k.windows.map { TrainingSample(zone: ZoneModel.knockZone, window: $0) }
        updateProfile(k.profileID) { p in
            guard var cal = p.gestures.calibration else { return }
            cal.knocks = Array((cal.knocks + samples).suffix(24))
            cal.updatedAt = Date()
            // Taps learned before the knocks were taught may have been knocks: drop those that look like them.
            p.gestures.calibration = cal.droppingKnockLikeLearned(active: Set(p.gestures.activeRegions.map(\.rawValue)))
        }
        applyEngine()
    }

    /// One line for the menu bar and overview.
    var statusLine: (text: String, ok: Bool) {
        switch sensorState {
        case .unsupported: return ("This Mac isn't supported", false)
        case .permissionDenied: return ("Needs Input Monitoring permission", false)
        case .stalled: return ("Sensor stopped responding — reconnecting", false)
        case .starting, .stopped: return ("Starting sensor…", false)
        case .running: break
        }
        if isCalibrating { return ("Calibrating", true) }
        guard let p = activeProfile else { return ("No profile", false) }
        if !p.isReady { return (p.style == .gestures ? "Teach your taps to start" : "Calibrate \(p.name) to start", false) }
        if testMode { return ("Testing — actions paused", true) }
        return settings.detectionEnabled ? ("Listening for taps", true) : ("Paused", false)
    }

    // MARK: Settings & profiles

    func binding<T>(_ kp: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: kp] }, set: { v in self.updateSettings { $0[keyPath: kp] = v } })
    }

    func profileBinding<T>(_ kp: WritableKeyPath<Profile, T>) -> Binding<T>? {
        guard let p = activeProfile else { return nil }
        return Binding(get: { (self.activeProfile ?? p)[keyPath: kp] }, set: { v in self.updateActiveProfile { $0[keyPath: kp] = v } })
    }

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        guard s != settings else { return }
        settings = s
        do { try store.save(s) } catch { notice = "Couldn't save settings: \(error.localizedDescription)" }
        applyEngine()
    }

    func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        var p = profiles[i]
        change(&p)
        guard p != profiles[i] else { return }
        profiles[i] = p
        do { try store.save(p) } catch { notice = "Couldn't save \(p.name): \(error.localizedDescription)" }
        if id == settings.activeProfileID { applyEngine() }
    }

    func updateActiveProfile(_ change: (inout Profile) -> Void) {
        if let id = settings.activeProfileID { updateProfile(id, change) }
    }

    func activate(_ id: UUID) {
        guard !isCalibrating else { return }
        updateSettings { $0.activeProfileID = id }
    }

    @discardableResult
    func addProfile(name: String, symbol: String, copying source: Profile? = nil) -> UUID {
        var p = source ?? Profile(name: name, symbol: symbol)
        p.id = UUID()
        p.name = uniqueName(name)
        p.symbol = symbol
        profiles.append(p)
        profiles.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        do { try store.save(p) } catch { notice = "Couldn't save \(p.name): \(error.localizedDescription)" }
        return p.id
    }

    func deleteProfile(_ id: UUID) {
        guard profiles.count > 1, calibrationProfileID != id else { return }
        do { try store.delete(profile: id) } catch { notice = "Couldn't delete the profile: \(error.localizedDescription)"; return }
        profiles.removeAll { $0.id == id }
        if settings.activeProfileID == id { updateSettings { $0.activeProfileID = profiles.first?.id } }
    }

    func uniqueName(_ base: String) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespaces).isEmpty ? "Profile" : base.trimmingCharacters(in: .whitespaces)
        var name = trimmed, n = 2
        while profiles.contains(where: { $0.name == name }) { name = "\(trimmed) \(n)"; n += 1 }
        return name
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            notice = "Couldn't change Open at Login: \(error.localizedDescription). This works when LapTap runs from its app bundle in Applications."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func forgetLearnedTaps() {
        updateActiveProfile {
            if $0.style == .gestures { $0.gestures.calibration?.learned = [] } else { $0.calibration?.learned = [] }
        }
    }

    /// Taps learned from everyday use for the active profile's current style.
    var learnedTapCount: Int {
        guard let p = activeProfile else { return 0 }
        return (p.style == .gestures ? p.gestures.calibration?.learned.count : p.calibration?.learned.count) ?? 0
    }

    // MARK: Engine

    /// Pushes the current settings, profile and calibration into the engine on the sensor thread.
    func applyEngine() {
        let profile = activeProfile
        var config = settings.detectorConfig(for: profile)
        let teachingKnocks = knockTeaching != nil
        if isCalibrating || teachingKnocks {
            // Calibration records the longest window (serves Fast and Careful) and must not reject soft taps
            // on a strength floor learned from the calibration it is replacing.
            config.post = calibrationPost
            config.early = nil
            config.validator?.minPeak = 0
        } else if practicing {
            config.early = nil
            config.validator?.minPeak = 0
        }
        if isCalibrating, calibration?.zonesToCollect.contains(where: { calibration?.grid.isBody($0) == true }) == true {
            config.accelTrigger = AccelTrigger()
        }
        if teachingKnocks { config.accelTrigger = AccelTrigger() }   // knocks jolt the base like base taps do
        let gestures = profile?.style == .gestures && !isCalibrating && !teachingKnocks
        if isCalibrating || practicing || teachingKnocks { config.followUp = nil }
        let model = isCalibrating || teachingKnocks ? nil : gestures ? regionModel(for: profile) : currentModel(for: profile, config: config)
        let zones = profile?.zones ?? []
        let enabled = Set(zones.indices.filter { zones[$0].enabled })
        var sensitivity: [Int: Double] = [:]
        for (i, z) in zones.enumerated() { sensitivity[i] = z.sensitivity }
        let ready = gestures ? (profile?.isReady ?? false) : model != nil
        let mode: EngineMode = isCalibrating || practicing || teachingKnocks ? .calibrating
            : (ready && (settings.detectionEnabled || testMode)) ? .live : .paused
        let nudges = gestures && (profile?.gestures.lidNudge ?? false)
        sequencer = TapSequencer(settings: profile?.gestures ?? GestureSettings())
        let body: Set<Int> = profile.map { Set($0.grid.bodyZones) } ?? []
        let adv = settings.advanced
        let cfg = config, sens = sensitivity
        pipeline.configure { e in
            e.update(config: cfg)
            e.model = model
            e.mode = mode
            e.enabledZones = enabled
            e.zoneSensitivity = sens
            e.minConfidence = adv.minConfidence
            e.noveltyLimit = adv.noveltyLimit
            e.inputGate = adv.ignoreWhileTyping ? InputGate() : nil
            e.lidGate = adv.ignoreWhileLidMoves
            e.bodyZones = body
            e.gestureMode = gestures
            e.lidNudges = nudges
            if gestures, let g = profile?.gestures {
                // Regions: only those in use; base regions go through the palm-rest (body) path.
                e.enabledZones = Set(g.activeRegions.map(\.rawValue))
                e.zoneSensitivity = [:]
                e.bodyZones = Set(g.activeRegions.filter { !$0.isLid }.map(\.rawValue))
            }
        }
    }

    private func currentModel(for profile: Profile?, config: DetectorConfig) -> ZoneModel? {
        guard let profile, profile.isCalibrated, let cal = profile.calibration else { return nil }
        let key = "\(profile.id)|\(cal.updatedAt.timeIntervalSince1970)|\(cal.samples.count)|\(cal.learned.count)|\(config.post)|\(config.windowFilter)"
        if let c = cachedModel, c.key == key { return c.model }
        let m = cal.model(for: config)
        cachedModel = (key, m)
        return m
    }

    /// Region model: the first 40 ms of the calibration taps (before the lid's wobble takes over), regions in
    /// use only.
    private func regionModel(for profile: Profile?) -> ZoneModel? {
        guard let profile, profile.gestures.isReady, let cal = profile.gestures.calibration else { return nil }
        let active = Set(profile.gestures.activeRegions.map(\.rawValue))
        let key = "\(profile.id)|\(cal.updatedAt.timeIntervalSince1970)|\(cal.samples.count)|\(cal.learned.count)|\(cal.knocks.count)|\(active.sorted())"
        if let c = cachedRegionModel, c.key == key { return c.model }
        let m = cal.regionModel(active: active)
        cachedRegionModel = (key, m)
        return m
    }

    func setTestMode(_ on: Bool) {
        guard testMode != on else { return }
        testMode = on
        lastTest = nil
        applyEngine()
    }

    // MARK: Outcomes

    private func handle(_ o: TapOutcome) {
        recent.insert(o, at: 0)
        if recent.count > 60 { recent.removeLast(recent.count - 60) }

        if var k = knockTeaching {
            // Anything the detector picked up while the user knocks is a knock — except typing or the lid moving.
            if case .rejected(let r, _) = o.result, [.inputActivity, .lidMoving].contains(r) { return }
            k.windows.append(o.window)
            knockTeaching = k
            playCue(k.windows.count >= k.target ? "Glass" : "Tink")
            if k.windows.count >= k.target { finishKnockTeaching() }
            return
        }

        if var session = calibration {
            let fb: SampleFeedback
            let before = session.currentZone
            switch o.result {
            case .calibration: fb = session.submit(window: o.window, measures: o.measures, rejection: nil)
            case .rejected(let r, _): fb = session.submit(window: o.window, measures: o.measures, rejection: r)
            case .accepted: return
            }
            calibration = session
            calibrationFeedback = (fb, UUID())
            if fb.kind == .good { flash = ZoneFlash(zone: session.samples.last?.zone, accepted: true, label: fb.title) }
            if session.phase == .complete {
                playCue("Glass")
                completeCalibration()
            } else {
                // Distinct sounds: tap counted, move to the next zone, try again — no need to watch the screen.
                playCue(fb.kind == .retry ? "Funk" : session.currentZone != before ? "Pop" : "Tink")
                savePending()
            }
            return
        }

        if practicing {
            let r: RejectionReason? = if case .rejected(let reason, _) = o.result { reason } else { nil }
            // Typing and lid movement aren't about the tap itself; don't score them.
            guard r != .inputActivity, r != .lidMoving else { return }
            let fb = TapCoach.assess(o.measures, rejection: r)
            practice.append(PracticeResult(feedback: fb, strength: o.measures.peakGyro))
            if practice.count > 20 { practice.removeFirst(practice.count - 20) }
            playCue(fb.kind == .good ? "Tink" : "Funk")
            return
        }

        guard let profile = activeProfile else { return }
        if profile.style == .gestures {
            guard case .accepted(let zone, let confidence) = o.result else {
                if case .rejected(let r, let guess) = o.result {
                    if let guess { lastIgnored = (o, r, guess) }
                    if testMode { lastTest = o; flash = ZoneFlash(zone: nil, accepted: false, label: r.rawValue) }
                }
                return
            }
            if !o.followUp, TapRegion(rawValue: zone) != nil { considerLearning(o, zone: zone, confidence: confidence, regions: true) }
            // A follow-up only counts towards a gesture already under way (not after an ignored bump, or
            // after a gesture that reached its tap limit).
            if o.followUp && sequencer.pending == nil { return }
            let region = o.followUp ? nil : TapRegion(rawValue: zone)
            if !o.followUp && region == nil { return }
            if testMode { lastTest = o }
            for g in sequencer.add(region: region, at: o.triggerTime) { perform(gesture: g) }
            scheduleSequencerFlush(after: o.triggerTime)
            return
        }
        switch o.result {
        case .accepted(let zone, let confidence):
            let action = zone < profile.zones.count ? profile.zones[zone].action : .none
            flash = ZoneFlash(zone: zone, accepted: true, label: profile.grid.name(of: zone))
            if testMode { lastTest = o; return }
            if settings.showTapFeedback { hud.show(symbol: action.symbol, title: action.title, detail: profile.grid.name(of: zone)) }
            if settings.soundFeedback { NSSound(named: "Tink")?.play() }
            if action != .none {
                Task { [executor] in
                    do { try await executor.perform(action) } catch {
                        await MainActor.run { self.notice = "\(action.title): \(error.localizedDescription)" }
                    }
                }
            }
            considerLearning(o, zone: zone, confidence: confidence, regions: false)
        case .rejected(let reason, let guess):
            if let guess { lastIgnored = (o, reason, guess) }
            if testMode {
                lastTest = o
                flash = ZoneFlash(zone: guess, accepted: false, label: reason.rawValue)
            }
        case .calibration:
            break
        }
    }

    /// Guarded incremental learning (see AdaptiveLearning): off the main thread, drift-checked. Learns confident,
    /// familiar taps, and a just-ignored tap when this accepted tap looks like the user's retry of it.
    private func considerLearning(_ o: TapOutcome, zone: Int, confidence: Double, regions: Bool) {
        let retry = lastIgnored.flatMap { li in
            AdaptiveLearning.isRetry(ignored: li.reason, guess: li.guess, at: li.outcome.triggerTime, acceptedZone: zone, at: o.triggerTime)
                ? li.outcome.window : nil
        }
        lastIgnored = nil
        guard settings.advanced.learnFromTaps, !testMode, !learning, Date() >= nextLearnAllowed,
              let profile = activeProfile else { return }
        var taps: [(window: TapWindow, zone: Int)] = []
        if let retry { taps.append((retry, zone)) }
        if AdaptiveLearning.shouldConsider(confidence: confidence, novelty: o.novelty, noveltyLimit: settings.advanced.noveltyLimit) {
            taps.append((o.window, zone))
        }
        guard !taps.isEmpty, let cal = regions ? profile.gestures.calibration : profile.calibration else { return }
        // A base tap can't be told from a knock on the desk until knocks are taught: learning one could teach
        // LapTap to accept knocks. Lid taps pass the physics checks, so they are learned either way.
        if regions, !(TapRegion(rawValue: zone)?.isLid ?? false), cal.knocks.count < Calibration.knocksNeeded { return }
        learning = true
        nextLearnAllowed = Date().addingTimeInterval(3)
        var options = ModelOptions()
        options.post = regions ? GestureSettings.featurePost : settings.detectorConfig(for: profile).featurePost
        let id = profile.id, stamp = cal.updatedAt
        Task.detached(priority: .utility) {
            let updated = AdaptiveLearning.learn(taps, into: cal, options: options)
            await MainActor.run {
                self.learning = false
                guard let updated, let p = self.profiles.first(where: { $0.id == id }),
                      (regions ? p.gestures.calibration : p.calibration)?.updatedAt == stamp else { return }
                self.updateProfile(id) { if regions { $0.gestures.calibration = updated } else { $0.calibration = updated } }
            }
        }
    }

    // MARK: Gestures

    private func scheduleSequencerFlush(after t: Double) {
        sequencerTimer?.invalidate()
        guard let deadline = sequencer.deadline else { return }
        let wait = max(0.05, deadline - t + 0.02)
        sequencerTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let g = self.sequencer.flush(now: deadline + 0.01) { self.perform(gesture: g) }
            }
        }
    }

    /// A recognised gesture: run its action (or just show it in test mode).
    func perform(gesture g: LidGesture) {
        guard let profile = activeProfile, profile.style == .gestures, profile.gestures.gestures.contains(g) else { return }
        let setting = profile.gestures.setting(for: g)
        lastGesture = GestureEvent(gesture: g)
        var zone: Int? = nil
        if case .taps(let region, _) = g { zone = region.rawValue }
        flash = ZoneFlash(zone: zone, accepted: setting.enabled, label: g.title)
        if testMode { return }
        guard setting.enabled, settings.detectionEnabled else { return }
        if settings.showTapFeedback { hud.show(symbol: setting.action.symbol, title: setting.action.title, detail: g.title) }
        if settings.soundFeedback { NSSound(named: "Tink")?.play() }
        if setting.action != .none { perform(setting.action) }
    }

    func setInputStyle(_ style: InputStyle) {
        guard !isCalibrating else { return }
        updateActiveProfile { $0.style = style }
    }

    func updateGestures(_ change: (inout GestureSettings) -> Void) {
        updateActiveProfile { change(&$0.gestures) }
    }

    /// Teach the tap regions: 4 taps on each region in use, or only on `regions` (keeping the others' taps).
    func startRegionCalibration(_ regions: [TapRegion]? = nil) {
        guard let p = activeProfile else { return }
        setTestMode(false)
        setPracticing(false)
        let only = regions ?? p.gestures.activeRegions
        let existing = regions == nil ? [] : (p.gestures.calibration?.samples ?? [])
        var s = CalibrationSession(grid: .regions, existing: existing, zones: only.map(\.rawValue),
                                   passes: [GestureSettings.calibrationTapsPerRegion], maxPerZone: 7,
                                   post: calibrationPost, seed: UInt64.random(in: 1...UInt64.max))
        s.featurePost = GestureSettings.featurePost
        calibration = s
        calibrationProfileID = p.id
        calibrationFeedback = nil
        calibrationSummary = nil
        pendingResume = nil
        savePending()
        applyEngine()
    }

    func setRegion(_ r: TapRegion, on: Bool) {
        updateGestures { g in
            if on { g.regions.insert(r) } else if g.regions.count > GestureSettings.minimumRegions { g.regions.remove(r) }
        }
    }

    // MARK: Practice

    func setPracticing(_ on: Bool) {
        guard practicing != on, !isCalibrating else { return }
        practicing = on
        if on { practice = [] }
        applyEngine()
    }

    /// Good taps in a row at the end of the practice list.
    var practiceStreak: Int { practice.reversed().prefix { $0.feedback.kind == .good }.count }

    private func playCue(_ name: String) {
        guard settings.calibrationSounds else { return }
        NSSound(named: name)?.play()
    }

    // MARK: Palm-rest zones

    func setBodyZones(_ on: Bool) {
        updateActiveProfile { $0.setBodyZones(on) }
    }

    // MARK: Calibration

    /// Start a full calibration, or recalibrate only `zones` (keeping the other zones' taps).
    func startCalibration(zones: [Int]? = nil) {
        guard let p = activeProfile else { return }
        setTestMode(false)
        setPracticing(false)
        let existing = zones == nil ? [] : (p.calibration?.grid == p.grid ? p.calibration?.samples ?? [] : [])
        calibration = CalibrationSession(grid: p.grid, existing: existing, zones: zones, post: calibrationPost,
                                         seed: UInt64.random(in: 1...UInt64.max))
        calibrationProfileID = p.id
        calibrationFeedback = nil
        calibrationSummary = nil
        pendingResume = nil
        savePending()
        applyEngine()
    }

    func resumePendingCalibration() {
        guard let pending = pendingResume else { return }
        updateSettings { $0.activeProfileID = pending.profileID }
        calibration = pending.session
        calibrationProfileID = pending.profileID
        calibrationFeedback = nil
        calibrationSummary = nil
        pendingResume = nil
        applyEngine()
    }

    func discardPendingCalibration() {
        pendingResume = nil
        try? store.savePending(nil)
    }

    func cancelCalibration() {
        calibration = nil
        calibrationProfileID = nil
        calibrationFeedback = nil
        try? store.savePending(nil)
        applyEngine()
    }

    /// Skip the extra taps calibration asked for and keep what it has.
    func finishCalibrationEarly() {
        guard var s = calibration else { return }
        s.finishEarly()
        calibration = s
        if s.phase == .complete { completeCalibration() }
    }

    func dismissCalibrationSummary() { calibrationSummary = nil }

    func undoCalibrationTap() {
        guard var s = calibration, s.canUndo else { return }
        s.undoLast()
        calibration = s
        calibrationFeedback = (SampleFeedback(kind: .retry, title: "Last tap removed", detail: "Tap the dot again.", quality: 0), UUID())
        savePending()
    }

    private func savePending() {
        guard let s = calibration, let id = calibrationProfileID else { return }
        do { try store.savePending(.init(profileID: id, session: s)) } catch {
            notice = "Couldn't save calibration progress: \(error.localizedDescription)"
        }
    }

    private func completeCalibration() {
        guard let s = calibration, let id = calibrationProfileID,
              let profile = profiles.first(where: { $0.id == id }) else { cancelCalibration(); return }
        let windowFilter = settings.detectorConfig(for: profile).windowFilter
        guard var cal = s.result(windowFilter: windowFilter, post: calibrationPost) else { return }
        if s.grid.isRegions {
            if let old = profile.gestures.calibration, old.grid == .regions {
                cal.createdAt = old.createdAt
                // Keep what was learned for the regions that weren't redone.
                cal.learned = old.learned.filter { !s.zonesToCollect.contains($0.zone) }
            }
            calibration = nil
            calibrationProfileID = nil
            try? store.savePending(nil)
            calibrationSummary = cal.report
            calibrationSummaryGrid = .regions
            updateProfile(id) { $0.gestures.calibration = cal }
            applyEngine()
            return
        }
        if let old = profile.calibration, old.grid == cal.grid, s.zonesToCollect.count < s.grid.count {
            // Single-zone recalibration: keep what was learned for the other zones.
            cal.learned = old.learned.filter { !s.zonesToCollect.contains($0.zone) }
            cal.createdAt = old.createdAt
        }
        calibration = nil
        calibrationProfileID = nil
        try? store.savePending(nil)
        calibrationSummary = cal.report
        calibrationSummaryGrid = cal.grid
        updateProfile(id) { $0.calibration = cal }
        applyEngine()
    }

    // MARK: Actions & permissions

    /// Runs a zone's action right now (the "Try it" button), regardless of detection.
    func perform(_ action: ActionSpec) {
        Task { [executor] in
            do { try await executor.perform(action) } catch {
                await MainActor.run { self.notice = "\(action.title): \(error.localizedDescription)" }
            }
        }
    }

    func refreshPermissions() {
        let im = Permissions.inputMonitoring, ax = Permissions.accessibility
        if im && !hasInputMonitoring {
            // Just granted: reopen the sensor and switch typing detection to exact timestamps.
            pipeline.reopenSensor()
            pipeline.restartInputMonitor()
        }
        if hasInputMonitoring != im { hasInputMonitoring = im }
        if hasAccessibility != ax { hasAccessibility = ax }
        if sensorState == .permissionDenied, im { pipeline.reopenSensor() }
    }

    func requestInputMonitoring() {
        Permissions.requestInputMonitoring()
        refreshPermissions()
    }

    func requestAccessibility() {
        Permissions.requestAccessibility()
        refreshPermissions()
    }

    func openSettings(_ url: URL) { NSWorkspace.shared.open(url) }

    /// Zones in the active profile whose action needs Accessibility while it isn't granted.
    var zonesNeedingAccessibility: [Int] {
        guard !hasAccessibility, let p = activeProfile else { return [] }
        if p.style == .gestures {
            let list = p.gestures.gestures.map { p.gestures.setting(for: $0) }
            return list.indices.filter { list[$0].enabled && list[$0].action.needsAccessibility }
        }
        return p.zones.indices.filter { p.zones[$0].enabled && p.zones[$0].action.needsAccessibility }
    }

    /// For UI snapshots only: show an outcome as if it had just happened (no action runs).
    func injectForPreview(_ o: TapOutcome) {
        recent.insert(o, at: 0)
        if let z = o.acceptedZone { flash = ZoneFlash(zone: z, accepted: true, label: "") }
    }

    func revealDataFolder() {
        try? FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([store.root])
    }

    func completeOnboarding() {
        setTestMode(false)
        updateSettings { $0.hasCompletedOnboarding = true; $0.detectionEnabled = true }
    }

    func restartOnboarding() { updateSettings { $0.hasCompletedOnboarding = false } }
}
