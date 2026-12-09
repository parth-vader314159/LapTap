import Foundation

// Tap regions: instead of guessing *where on the display* a tap landed (hard — the lid keeps wobbling for
// ~150 ms after a tap and that wobble looks much the same wherever you tapped), LapTap tells apart a few
// physically different places: the three outer edges of the lid, which rock the lid in different directions,
// and three places on the base, which jolt the whole Mac. See docs/02-detection-benchmark.md, "Tap regions".

/// A place to tap. Raw values are the zone ids of `ZoneGrid.regions` (lid edges first, then the base).
public enum TapRegion: Int, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case leftEdge = 0, topEdge = 1, rightEdge = 2
    case leftPalmRest = 3, aboveKeys = 4, rightPalmRest = 5

    public var id: Int { rawValue }
    /// Stable name for storage keys.
    public var key: String {
        switch self {
        case .leftEdge: "leftEdge"
        case .topEdge: "topEdge"
        case .rightEdge: "rightEdge"
        case .leftPalmRest: "leftPalmRest"
        case .aboveKeys: "aboveKeys"
        case .rightPalmRest: "rightPalmRest"
        }
    }
    /// The order regions are listed in.
    public static let displayOrder: [TapRegion] = [.topEdge, .leftEdge, .rightEdge, .aboveKeys, .leftPalmRest, .rightPalmRest]

    /// Lid edges are on the display; the rest are on the base (body taps).
    public var isLid: Bool { rawValue < 3 }

    /// Lid edges take single taps only: a second tap lands while the lid is still wobbling from the first.
    /// The base barely wobbles, so it takes double and triple taps too.
    public var allowsMultiTap: Bool { !isLid }

    public var title: String {
        switch self {
        case .topEdge: "Top edge"
        case .leftEdge: "Left edge"
        case .rightEdge: "Right edge"
        case .leftPalmRest: "Left palm rest"
        case .rightPalmRest: "Right palm rest"
        case .aboveKeys: "Above the keys"
        }
    }

    public var instruction: String {
        switch self {
        case .topEdge: "Tap the middle of the lid's top edge"
        case .leftEdge: "Tap the lid's left edge, halfway up"
        case .rightEdge: "Tap the lid's right edge, halfway up"
        case .leftPalmRest: "Tap the palm rest left of the trackpad"
        case .rightPalmRest: "Tap the palm rest right of the trackpad"
        case .aboveKeys: "Tap the strip above the function keys"
        }
    }

    public var symbol: String {
        switch self {
        case .topEdge: "arrow.up.to.line"
        case .leftEdge: "arrow.left.to.line"
        case .rightEdge: "arrow.right.to.line"
        case .leftPalmRest: "hand.raised.fill"
        case .rightPalmRest: "hand.raised.fill"
        case .aboveKeys: "keyboard"
        }
    }

    /// Where to aim: lid edges in unit display coordinates, base regions in unit keyboard-deck coordinates.
    public var target: (x: Double, y: Double) {
        switch self {
        case .topEdge: (0.5, 0.04)
        case .leftEdge: (0.035, 0.42)
        case .rightEdge: (0.965, 0.42)
        case .leftPalmRest: (0.17, 0.78)
        case .rightPalmRest: (0.83, 0.78)
        case .aboveKeys: (0.5, 0.08)
        }
    }
}

public enum LidGesture: Hashable, Codable, Sendable, Identifiable {
    /// `count` quick taps (1…3) on `region`.
    case taps(region: TapRegion, count: Int)
    /// Push the lid back a few degrees and bring it back.
    case lidBack
    /// Pull the lid towards you a few degrees and put it back.
    case lidForward

    /// Stable key for storage ("topEdge1", "leftPalmRest3", "lidBack", "lidForward").
    public var id: String {
        switch self {
        case .taps(let r, let n): "\(r.key)\(n)"
        case .lidBack: "lidBack"
        case .lidForward: "lidForward"
        }
    }

    public var countTitle: String {
        switch self {
        case .taps(_, let n): ["Single tap", "Double tap", "Triple tap"][min(max(n, 1), 3) - 1]
        case .lidBack: "Nudge back"
        case .lidForward: "Nudge forward"
        }
    }

    public var title: String {
        switch self {
        case .taps(let r, _): "\(countTitle) · \(r.title.lowercased())"
        case .lidBack: "Lid nudge back"
        case .lidForward: "Lid nudge forward"
        }
    }

    public var detail: String {
        switch self {
        case .taps(let r, let n):
            let times = n == 1 ? "once" : n == 2 ? "twice, about 0.3 s apart" : "three times, about 0.3 s apart"
            return "\(r.instruction) \(times)."
        case .lidBack: return "Push the top of the lid back a few degrees, then return it."
        case .lidForward: return "Pull the top of the lid towards you a few degrees, then return it."
        }
    }

    public var symbol: String {
        switch self {
        case .taps(_, let n): n == 1 ? "hand.tap" : n == 2 ? "hand.tap.fill" : "hand.point.up.braille"
        case .lidBack: "arrow.uturn.backward.circle"
        case .lidForward: "arrow.uturn.forward.circle"
        }
    }

    public var region: TapRegion? { if case .taps(let r, _) = self { r } else { nil } }
    public var isLid: Bool { self == .lidBack || self == .lidForward }
}

/// The tap-region setup of a profile.
public struct GestureSettings: Codable, Equatable, Sendable {
    /// Regions in use. At least two, so there is something to tell apart.
    public var regions: Set<TapRegion> = Set(TapRegion.allCases)
    /// Base regions that take double and triple taps (each region has its own switch). Lid edges always take
    /// single taps. LapTap waits `TapSequencer.gap` after a tap on one of these for another to follow.
    public var multiTapRegions: Set<TapRegion> = Set(TapRegion.allCases.filter(\.allowsMultiTap))
    public var lidNudge: Bool = false
    /// Action per gesture, keyed by `LidGesture.id`. Missing entries use `GestureSettings.defaultAction`.
    public var bindings: [String: ZoneSettings] = [:]
    /// Region calibration (grid `.regions`, zone ids = `TapRegion` raw values).
    public var calibration: Calibration?

    public init() {}

    public static let minimumRegions = 2

    public func taps(for r: TapRegion) -> Int { r.allowsMultiTap && multiTapRegions.contains(r) ? 3 : 1 }
    public func takesMultiTap(_ r: TapRegion) -> Bool { taps(for: r) > 1 }

    public var activeRegions: [TapRegion] { TapRegion.displayOrder.filter { regions.contains($0) } }

    public func gestures(for r: TapRegion) -> [LidGesture] { (1...taps(for: r)).map { .taps(region: r, count: $0) } }

    public var gestures: [LidGesture] {
        activeRegions.flatMap { gestures(for: $0) } + (lidNudge ? [.lidBack, .lidForward] : [])
    }

    public var usesBody: Bool { regions.contains { !$0.isLid } }
    /// The most taps LapTap waits for on `r`: the highest tap count that has an action and is switched on.
    /// With no double- or triple-tap action, a base tap acts at once instead of waiting `TapSequencer.gap`.
    public func listenedTaps(for r: TapRegion) -> Int {
        (1...taps(for: r)).last { n in
            let s = setting(for: .taps(region: r, count: n))
            return s.enabled && s.action != .none
        } ?? 1
    }

    /// Waiting for more taps is needed only when some region has a double- or triple-tap action.
    public var usesMultiTap: Bool { regions.contains { listenedTaps(for: $0) > 1 } }

    public func setting(for g: LidGesture) -> ZoneSettings { bindings[g.id] ?? ZoneSettings(action: Self.defaultAction(g)) }
    public mutating func set(_ s: ZoneSettings, for g: LidGesture) { bindings[g.id] = s }

    public static func defaultAction(_ g: LidGesture) -> ActionSpec {
        switch g {
        case .taps(.topEdge, 1): .playPause
        case .taps(.leftEdge, 1): .desktopLeft
        case .taps(.rightEdge, 1): .desktopRight
        case .taps(.aboveKeys, 1): .missionControl
        case .taps(.aboveKeys, 2): .screenshotSelection
        case .taps(.aboveKeys, 3): .captureToolbar
        case .taps(.leftPalmRest, 1): .volumeDown
        case .taps(.leftPalmRest, 2): .mute
        case .taps(.leftPalmRest, 3): .previousTrack
        case .taps(.rightPalmRest, 1): .volumeUp
        case .taps(.rightPalmRest, 2): .nextTrack
        case .taps(.rightPalmRest, 3): .lockScreen
        default: .none
        }
    }

    /// Regions that still need calibration taps (fewer than 3).
    public var uncalibratedRegions: [TapRegion] {
        activeRegions.filter { r in (calibration?.samples.filter { $0.zone == r.rawValue }.count ?? 0) < 3 }
    }

    public var isReady: Bool { calibration?.grid == .regions && uncalibratedRegions.isEmpty }

    /// Taps per region in calibration.
    public static let calibrationTapsPerRegion = 4
    /// Features use the first 40 ms after the trigger: the tap itself, before the lid's wobble dominates
    /// (REAL fixture, top corners left/right: 99.7 % with 4 taps per side at 40 ms vs 93.9 % at 80 ms).
    public static let featurePost = 0.04
}

/// Groups taps into gestures. A tap on a lid edge is final at once. A tap on the base waits up to `gap` for
/// follow-up taps (counted while still within reach of the first one); the gesture is final at that region's
/// tap limit or when `gap` passes. The region is that of the first tap — follow-ups land while the Mac is still
/// moving, so their position is unreliable.
public struct TapSequencer: Sendable {
    public var maxTaps: @Sendable (TapRegion) -> Int
    public var gap: Double
    public private(set) var pending: (region: TapRegion, count: Int, last: Double)?

    public init(gap: Double = 0.6, maxTaps: @escaping @Sendable (TapRegion) -> Int) {
        self.gap = gap
        self.maxTaps = maxTaps
    }

    public init(settings: GestureSettings, gap: Double = 0.6) {
        self.init(gap: gap) { settings.listenedTaps(for: $0) }
    }

    /// When the pending gesture becomes final if no tap arrives (nil if nothing is pending).
    public var deadline: Double? { pending.map { $0.last + gap } }

    /// Add a tap at sensor time `t`: `region` for a new tap, nil for a follow-up tap (which counts only towards a
    /// gesture already under way). Returns gestures that are now complete (an expired one first, if any).
    public mutating func add(region: TapRegion?, at t: Double) -> [LidGesture] {
        var out: [LidGesture] = []
        if let p = pending, t - p.last > gap || t < p.last {
            out.append(.taps(region: p.region, count: p.count))
            pending = nil
        }
        if var p = pending, region == nil || region == p.region {
            p.count += 1
            p.last = t
            pending = p
        } else if let region {
            if let p = pending { out.append(.taps(region: p.region, count: p.count)) }
            pending = (region, 1, t)
        } else {
            return out   // a follow-up with nothing under way
        }
        if let p = pending, p.count >= max(1, maxTaps(p.region)) {
            out.append(.taps(region: p.region, count: min(p.count, 3)))
            pending = nil
        }
        return out
    }

    /// The pending gesture if `now` is past its deadline.
    public mutating func flush(now: Double) -> LidGesture? {
        guard let p = pending, now - p.last > gap else { return nil }
        pending = nil
        return .taps(region: p.region, count: p.count)
    }

    public mutating func reset() { pending = nil }
}

/// Recognises a lid nudge from the lid-angle sensor (whole degrees, ~20 readings/s): the lid rests, moves
/// at least `minDegrees` one way, and comes back close to where it was within `maxDuration`.
/// Adjusting the lid (moving it and leaving it) is not a nudge, nor is opening or closing it.
public struct LidNudgeDetector: Sendable {
    public var minDegrees = 3
    public var maxDegrees = 25
    public var maxDuration = 1.5
    /// Back within this many degrees of the resting angle (or 35 % of the excursion, if larger).
    public var returnTolerance = 1.5

    private var history: [(t: Double, deg: Int)] = []
    private var excursion: (start: Double, rest: Double, dir: Int, peak: Int)?
    private var cooldownUntil = -Double.infinity

    public init() {}

    public mutating func reset() { history = []; excursion = nil }

    public mutating func add(_ deg: Int, at t: Double) -> LidGesture? {
        if let last = history.last, t < last.t - 0.05 || t > last.t + 2 { reset() }   // sleep, clock jump
        history.append((t, deg))
        history.removeAll { $0.t < t - 3 }

        if var e = excursion {
            let dev = Double(deg) - e.rest
            if Int(abs(dev).rounded()) > e.peak && (dev > 0 ? 1 : -1) == e.dir { e.peak = Int(abs(dev).rounded()) }
            excursion = e
            if t - e.start > maxDuration || e.peak > maxDegrees {
                excursion = nil   // a real adjustment: wait for the lid to settle again
                cooldownUntil = t + 0.5
                return nil
            }
            if e.peak >= minDegrees, abs(dev) <= max(returnTolerance, 0.35 * Double(e.peak)) {
                excursion = nil
                cooldownUntil = t + 0.8
                return e.dir > 0 ? .lidBack : .lidForward
            }
            return nil
        }

        guard t >= cooldownUntil else { return nil }
        // Resting angle: steady (within 1°) for the second before the latest reading.
        let before = history.filter { $0.t >= t - 1.1 && $0.t < t - 0.02 }
        guard before.count >= 5, let first = before.first, t - first.t >= 0.8,
              let lo = before.map(\.deg).min(), let hi = before.map(\.deg).max(), hi - lo <= 1 else { return nil }
        let rest = Double(lo + hi) / 2
        let dev = Double(deg) - rest
        if abs(dev) >= 1.5 {
            excursion = (start: before.last?.t ?? t, rest: rest, dir: dev > 0 ? 1 : -1, peak: Int(abs(dev).rounded()))
        }
        return nil
    }
}
