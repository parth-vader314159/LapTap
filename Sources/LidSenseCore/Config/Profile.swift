import Foundation

public struct ZoneSettings: Codable, Hashable, Sendable {
    public var action: ActionSpec
    public var enabled: Bool
    /// −1 (stricter: only very confident taps) … +1 (more permissive). 0 = profile default.
    public var sensitivity: Double

    public init(action: ActionSpec = .none, enabled: Bool = true, sensitivity: Double = 0) {
        self.action = action; self.enabled = enabled; self.sensitivity = sensitivity
    }
}

/// How good a calibration is, per zone, measured by leave-one-out on the calibration taps themselves.
public struct CalibrationReport: Codable, Equatable, Sendable {
    public var zoneReliability: [Int: Double]
    public var overall: Double
    public var sampleCount: Int
    public var medianStrength: Double
    /// Median peak twist (°/s) per zone. Taps near the hinge move the Mac less than taps at the top edge,
    /// so thresholds are set from the weakest zone rather than the overall median. Absent in old files.
    public var zoneStrength: [Int: Double]? = nil

    public init(zoneReliability: [Int: Double], overall: Double, sampleCount: Int, medianStrength: Double,
                zoneStrength: [Int: Double]? = nil) {
        self.zoneReliability = zoneReliability; self.overall = overall; self.sampleCount = sampleCount
        self.medianStrength = medianStrength; self.zoneStrength = zoneStrength
    }

    /// The typical strength of the weakest lid zone (falls back to the overall median).
    public func weakestLidStrength(grid: ZoneGrid) -> Double {
        let lid = (zoneStrength ?? [:]).filter { !grid.isBody($0.key) && $0.value > 0 }.values
        return lid.min() ?? medianStrength
    }

    public var weakZones: [Int] { zoneReliability.filter { $0.value < 0.8 }.map(\.key).sorted() }
}

/// A completed calibration. Raw windows are kept so feature/model improvements apply retroactively.
public struct Calibration: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version: Int
    public var grid: ZoneGrid
    public var samples: [TrainingSample]
    /// Live taps learned automatically (bounded; never replaces `samples`).
    public var learned: [TrainingSample]
    /// Knocks on the surface the Mac stands on, taught by the user (zone `ZoneModel.knockZone`). The region
    /// model learns them as a "not a tap" class, so a knock on the desk is ignored instead of read as a base tap.
    public var knocks: [TrainingSample] = []
    public var createdAt: Date
    public var updatedAt: Date
    /// The window filter/decision delay the samples were recorded with — a model is only valid for the same.
    public var windowFilter: FilterSpec
    public var post: Double
    public var report: CalibrationReport?

    public init(grid: ZoneGrid, samples: [TrainingSample], windowFilter: FilterSpec, post: Double, report: CalibrationReport? = nil) {
        version = Self.currentVersion
        self.grid = grid
        self.samples = samples
        learned = []
        createdAt = Date()
        updatedAt = Date()
        self.windowFilter = windowFilter
        self.post = post
        self.report = report
    }

    public func isCompatible(with detector: DetectorConfig) -> Bool {
        // Calibration windows must be at least as long as live ones (they are truncated to match).
        windowFilter == detector.windowFilter && post + 1e-9 >= detector.post && version == Self.currentVersion
    }

    public func samples(for zone: Int) -> [TrainingSample] { samples.filter { $0.zone == zone } }

    /// Taps per region needed before knocks are learned as their own class.
    public static let knocksNeeded = 6

    /// The tap-region model: calibration + learned taps of the regions in use, plus taught desk knocks, from the
    /// first `GestureSettings.featurePost` of each window, with the spread measured on held-out taps.
    public func regionModel(active: Set<Int>) -> ZoneModel? {
        var o = ModelOptions()
        o.post = GestureSettings.featurePost
        o.heldOutSpread = true
        let learnedOK = learned.filter { $0.window.covers(post: o.post) }
        let taps = (samples + learnedOK).filter { active.contains($0.zone) }
        return ZoneModel(samples: taps + (knocks.count >= Self.knocksNeeded ? knocks : []), options: o)
    }

    /// Learned taps that the knock-aware model reads as knocks: most likely knocks learned before the user taught
    /// them, so they are dropped.
    public func droppingKnockLikeLearned(active: Set<Int>) -> Calibration {
        guard knocks.count >= Self.knocksNeeded, !learned.isEmpty else { return self }
        var clean = self
        clean.learned = []
        guard let m = clean.regionModel(active: active) else { return self }
        clean.learned = learned.filter { m.predict($0.window).zone != ZoneModel.knockZone }
        return clean
    }

    /// The model for a live detector: trained on calibration + learned taps, truncated to its decision delay.
    public func model(for detector: DetectorConfig) -> ZoneModel? {
        guard isCompatible(with: detector) else { return nil }
        var o = ModelOptions()
        o.post = detector.featurePost
        return ZoneModel(samples: samples + learnedSamples(usableWith: detector), options: o)
    }

    /// Learned taps are recorded at the live decision delay; ones too short for `detector`'s features are
    /// skipped (e.g. taps learned in Fast mode are not used after switching to Careful).
    public func learnedSamples(usableWith detector: DetectorConfig) -> [TrainingSample] {
        learned.filter { $0.window.covers(post: detector.featurePost) }
    }
}

/// How a profile turns taps into actions.
public enum InputStyle: String, Codable, Sendable, CaseIterable {
    /// Tap counts (optionally left/right) and lid nudges: reliable, ~8 calibration taps or none.
    case gestures
    /// Position on the display (2 × 2, 3 × 3 …): more actions, needs careful taps and a full calibration.
    case zones
}

public struct Profile: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var grid: ZoneGrid
    public var zones: [ZoneSettings]
    /// 0…1, 0.5 = default trigger level.
    public var sensitivity: Double
    public var calibration: Calibration?
    public var style: InputStyle = .gestures
    public var gestures = GestureSettings()

    public init(id: UUID = UUID(), name: String, symbol: String, grid: ZoneGrid = .twoByTwo) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.grid = grid
        zones = Profile.defaultZones(for: grid)
        sensitivity = 0.5
        calibration = nil
    }

    public static func defaultZones(for grid: ZoneGrid) -> [ZoneSettings] {
        let defaults: [ActionSpec]
        switch (grid.rows, grid.cols) {
        case (2, 2): defaults = [.desktopLeft, .desktopRight, .playPause, .nextTrack]
        case (1, 2): defaults = [.desktopLeft, .desktopRight]
        case (2, 1): defaults = [.playPause, .mute]
        case (1, 3): defaults = [.desktopLeft, .playPause, .desktopRight]
        case (2, 3): defaults = [.desktopLeft, .missionControl, .desktopRight, .previousTrack, .playPause, .nextTrack]
        case (3, 3): defaults = [.desktopLeft, .missionControl, .desktopRight, .volumeDown, .mute, .volumeUp,
                                 .previousTrack, .playPause, .nextTrack]
        default: defaults = []
        }
        return grid.zones.map { ZoneSettings(action: $0 < defaults.count && !grid.isBody($0) ? defaults[$0] : .none) }
    }

    /// Change the grid: keeps actions where zone ids still exist and drops a calibration that no longer fits.
    public mutating func setGrid(_ newGrid: ZoneGrid) {
        let g = newGrid.withBody(grid.hasBodyZones)   // palm-rest zones are a separate switch
        guard g != grid else { return }
        let fresh = Profile.defaultZones(for: g)
        zones = fresh
        grid = g
        if calibration?.grid != g { calibration = nil }
    }

    /// Turn the palm-rest zones on or off without losing the lid calibration or actions.
    public mutating func setBodyZones(_ on: Bool) {
        let g = grid.withBody(on)
        guard g != grid else { return }
        if on {
            zones += [ZoneSettings(), ZoneSettings()]
        } else {
            zones = Array(zones.prefix(grid.lidCount))
        }
        grid = g
        if var cal = calibration {
            cal.samples.removeAll { $0.zone >= g.count }
            cal.learned.removeAll { $0.zone >= g.count }
            cal.grid = g
            calibration = cal
        }
    }

    /// Zones with too few calibration taps to be recognised (e.g. palm rests just switched on).
    public var uncalibratedZones: [Int] {
        guard let cal = calibration, cal.grid == grid else { return Array(grid.zones) }
        return grid.zones.filter { z in cal.samples.filter { $0.zone == z }.count < 3 }
    }

    public var isCalibrated: Bool { calibration?.grid == grid && !(calibration?.samples.isEmpty ?? true) }

    /// Ready to recognise taps in the current style.
    public var isReady: Bool { style == .gestures ? gestures.isReady : isCalibrated }

    /// The calibration report that sets tap-strength thresholds for the current style.
    public var activeReport: CalibrationReport? {
        style == .gestures ? (gestures.isReady ? gestures.calibration?.report : nil) : calibration?.report
    }

    /// What the MacBook drawings show: zones, or the tap regions labelled with their single-tap actions
    /// (regions not in use are shown switched off).
    public var displayGrid: ZoneGrid { style == .zones ? grid : .regions }
    public var displayZones: [ZoneSettings] {
        guard style == .gestures else { return zones }
        return TapRegion.allCases.map { r in
            var s = gestures.setting(for: .taps(region: r, count: 1))
            if !gestures.regions.contains(r) { s.enabled = false }
            return s
        }
    }

    public static func starter(_ kind: String) -> Profile {
        switch kind {
        case "lap": Profile(name: "Lap", symbol: "figure.seated.side")
        case "sofa": Profile(name: "Sofa", symbol: "sofa.fill")
        default: Profile(name: "Desk", symbol: "desktopcomputer")
        }
    }
}

/// Calibration always records the longest window so one calibration serves every responsiveness setting.
public let calibrationPost = 0.17

public enum Responsiveness: String, Codable, CaseIterable, Sendable {
    /// Decide 40 ms after a clear tap, 80 ms after a borderline one (two-stage decision, see `DetectorConfig.early`).
    case fast
    /// Wait 170 ms: better at ignoring a laptop being moved, slightly slower.
    case careful

    public var post: Double { self == .fast ? 0.08 : 0.17 }
    /// Provisional decision for clear taps (nil = always wait for `post`).
    public var early: Double? { self == .fast ? 0.04 : nil }
    public var title: String { self == .fast ? "Fast" : "Careful" }
}

public struct AdvancedSettings: Codable, Equatable, Sendable {
    public var responsiveness: Responsiveness = .fast
    /// Minimum zone probability to act.
    public var minConfidence: Double = 0.6
    /// Maximum distance from the calibration taps, in units of their usual spread.
    public var noveltyLimit: Double = 2.5
    public var ignoreWhileTyping: Bool = true
    public var ignoreWhileLidMoves: Bool = true
    public var validator: ValidatorConfig = ValidatorConfig()
    public var learnFromTaps: Bool = true
    public init() {}
}

public struct AppSettings: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public var schema: Int = AppSettings.schemaVersion
    public var detectionEnabled: Bool = true
    public var activeProfileID: UUID?
    public var soundFeedback: Bool = false
    public var showTapFeedback: Bool = true
    /// Sounds during calibration and practice, so you don't have to watch the screen while tapping.
    public var calibrationSounds: Bool = true
    public var hasCompletedOnboarding: Bool = false
    public var advanced: AdvancedSettings = AdvancedSettings()
    public init() {}

    /// The detector configuration these settings imply for a profile.
    public func detectorConfig(for profile: Profile?) -> DetectorConfig {
        var c = DetectorConfig.lidSense.withSensitivity(profile?.sensitivity ?? 0.5)
        c.post = advanced.responsiveness.post
        c.early = advanced.responsiveness.early
        var v = advanced.validator
        if let profile, let report = profile.activeReport, report.medianStrength > 0 {
            // Hinge-aware thresholds: zones near the hinge (bottom row) twist the Mac less for the same tap.
            // Use the weakest zone's typical tap, so those taps aren't dropped as "too soft" or never trigger.
            let weakest = report.weakestLidStrength(grid: profile.style == .zones ? profile.grid : .regions)
            c.floor = min(c.floor, max(0.45, 0.4 * weakest))
            if v.minPeak == 0 { v.minPeak = max(c.floor, 0.35 * weakest) }
        }
        if let profile {
            switch profile.style {
            case .zones: if profile.grid.hasBodyZones { c.accelTrigger = AccelTrigger() }
            case .gestures:
                // Base taps jolt rather than rock the lid: they need the accelerometer trigger.
                if profile.gestures.usesBody { c.accelTrigger = AccelTrigger() }
                if profile.gestures.usesMultiTap { c.followUp = FollowUpTrigger() }
            }
        }
        c.validator = v
        return c
    }
}

// MARK: - Forward-compatible decoding
// Missing keys fall back to defaults, so settings written by an older version (or edited by hand) still load
// instead of being reset when a field is added.

private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, or fallback: T) throws -> T { try decodeIfPresent(T.self, forKey: key) ?? fallback }
}

extension AppSettings {
    enum CodingKeys: String, CodingKey {
        case schema, detectionEnabled, activeProfileID, soundFeedback, showTapFeedback, calibrationSounds, hasCompletedOnboarding, advanced
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        self.init()
        schema = try c.value(.schema, or: d.schema)
        detectionEnabled = try c.value(.detectionEnabled, or: d.detectionEnabled)
        activeProfileID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        soundFeedback = try c.value(.soundFeedback, or: d.soundFeedback)
        showTapFeedback = try c.value(.showTapFeedback, or: d.showTapFeedback)
        calibrationSounds = try c.value(.calibrationSounds, or: d.calibrationSounds)
        hasCompletedOnboarding = try c.value(.hasCompletedOnboarding, or: d.hasCompletedOnboarding)
        advanced = try c.value(.advanced, or: d.advanced)
    }
}

extension Profile {
    enum CodingKeys: String, CodingKey {
        case id, name, symbol, grid, zones, sensitivity, calibration, style, gestures
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        let grid = try c.value(.grid, or: ZoneGrid.twoByTwo)
        self.init(id: id, name: try c.decode(String.self, forKey: .name), symbol: try c.value(.symbol, or: "desktopcomputer"), grid: grid)
        zones = try c.value(.zones, or: zones)
        sensitivity = try c.value(.sensitivity, or: sensitivity)
        calibration = try c.decodeIfPresent(Calibration.self, forKey: .calibration)
        // The app now only offers tap regions; zone settings and calibration are kept but unused.
        _ = try c.decodeIfPresent(InputStyle.self, forKey: .style)
        style = .gestures
        gestures = try c.value(.gestures, or: GestureSettings())
    }
}

extension GestureSettings {
    enum CodingKeys: String, CodingKey { case regions, multiTapRegions, maxTaps, lidNudge, bindings, calibration }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GestureSettings()
        self.init()
        regions = try c.value(.regions, or: d.regions)
        if regions.count < Self.minimumRegions { regions = d.regions }
        if let m = try c.decodeIfPresent(Set<TapRegion>.self, forKey: .multiTapRegions) {
            multiTapRegions = m.filter(\.allowsMultiTap)
        } else if let legacy = try c.decodeIfPresent(Int.self, forKey: .maxTaps) {
            // Before 2026-12-08 one setting covered every base region.
            multiTapRegions = legacy > 1 ? d.multiTapRegions : []
        }
        lidNudge = try c.value(.lidNudge, or: d.lidNudge)
        // Bindings from the earlier left/right gestures ("L1", "R2"…) don't match any region and are dropped.
        bindings = (try c.value(.bindings, or: d.bindings)).filter { !["L", "R", "A"].contains($0.key.prefix(1)) || $0.key.count > 2 }
        // An earlier left/right calibration (grid 1 × 2) isn't usable for regions and is dropped.
        calibration = (try c.decodeIfPresent(Calibration.self, forKey: .calibration)).flatMap { $0.grid == .regions ? $0 : nil }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(regions, forKey: .regions)
        try c.encode(multiTapRegions, forKey: .multiTapRegions)
        try c.encode(lidNudge, forKey: .lidNudge)
        try c.encode(bindings, forKey: .bindings)
        try c.encodeIfPresent(calibration, forKey: .calibration)
    }
}

extension Calibration {
    enum CodingKeys: String, CodingKey {
        case version, grid, samples, learned, knocks, createdAt, updatedAt, windowFilter, post, report
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(grid: try c.decode(ZoneGrid.self, forKey: .grid), samples: try c.decode([TrainingSample].self, forKey: .samples),
                  windowFilter: try c.decode(FilterSpec.self, forKey: .windowFilter), post: try c.decode(Double.self, forKey: .post),
                  report: try c.decodeIfPresent(CalibrationReport.self, forKey: .report))
        version = try c.decode(Int.self, forKey: .version)
        learned = try c.value(.learned, or: [])
        knocks = try c.value(.knocks, or: [])
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }
}

extension AdvancedSettings {
    enum CodingKeys: String, CodingKey {
        case responsiveness, minConfidence, noveltyLimit, ignoreWhileTyping, ignoreWhileLidMoves, validator, learnFromTaps
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AdvancedSettings()
        self.init()
        responsiveness = try c.value(.responsiveness, or: d.responsiveness)
        minConfidence = try c.value(.minConfidence, or: d.minConfidence)
        noveltyLimit = try c.value(.noveltyLimit, or: d.noveltyLimit)
        ignoreWhileTyping = try c.value(.ignoreWhileTyping, or: d.ignoreWhileTyping)
        ignoreWhileLidMoves = try c.value(.ignoreWhileLidMoves, or: d.ignoreWhileLidMoves)
        validator = try c.value(.validator, or: d.validator)
        learnFromTaps = try c.value(.learnFromTaps, or: d.learnFromTaps)
    }
}

extension ValidatorConfig {
    enum CodingKeys: String, CodingKey {
        case minTorqueRatio, maxTorqueRatio, maxEffectiveFrequency, maxPreMotionRatio, maxSlowRotation, minPeak
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ValidatorConfig()
        self.init()
        minTorqueRatio = try c.value(.minTorqueRatio, or: d.minTorqueRatio)
        maxTorqueRatio = try c.value(.maxTorqueRatio, or: d.maxTorqueRatio)
        maxEffectiveFrequency = try c.value(.maxEffectiveFrequency, or: d.maxEffectiveFrequency)
        maxPreMotionRatio = try c.value(.maxPreMotionRatio, or: d.maxPreMotionRatio)
        maxSlowRotation = try c.value(.maxSlowRotation, or: d.maxSlowRotation)
        minPeak = try c.value(.minPeak, or: d.minPeak)
    }
}
