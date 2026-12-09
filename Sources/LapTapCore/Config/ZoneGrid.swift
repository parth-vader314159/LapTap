import Foundation

/// A rows × cols division of the display edge into tap zones. Zone ids run row-major from top-left.
/// Any size from 1×2 up to 3×3 is allowed; the hardware can't support finer grids (see docs).
///
/// Optionally two *body* zones follow the lid zones: the palm rests left and right of the trackpad
/// (ids `lidCount` and `lidCount + 1`). They are detected differently (see TapEngine) and are experimental.
///
/// `ZoneGrid.regions` is the tap-region layout (1 × 3 lid edges + 3 body regions); its zone ids are the raw
/// values of `TapRegion`.
public struct ZoneGrid: Codable, Hashable, Sendable, Identifiable {
    public var rows: Int
    public var cols: Int
    /// Number of body zones: 0, 2 (left and right palm rest) or 3 (tap regions: palm rests + strip above the keys).
    public var body: Int

    public init(rows: Int, cols: Int, body: Int = 0) {
        self.rows = min(max(rows, 1), 3)
        self.cols = min(max(cols, 1), 3)
        self.body = body >= 3 ? 3 : body > 0 ? 2 : 0
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rows: try c.decode(Int.self, forKey: .rows), cols: try c.decode(Int.self, forKey: .cols),
                  body: try c.decodeIfPresent(Int.self, forKey: .body) ?? 0)
    }

    public var id: String { isRegions ? "regions" : body > 0 ? "\(rows)x\(cols)+body" : "\(rows)x\(cols)" }
    /// The tap-region layout: lid edges, palm rests and the strip above the keys.
    public var isRegions: Bool { body == 3 }
    public static let regions = ZoneGrid(rows: 1, cols: 3, body: 3)
    /// All zones, lid then body.
    public var count: Int { lidCount + body }
    public var zones: Range<Int> { 0..<count }
    public var lidCount: Int { rows * cols }
    public var lidZones: Range<Int> { 0..<lidCount }
    public var bodyZones: Range<Int> { lidCount..<count }
    public var hasBodyZones: Bool { body > 0 }
    public func isBody(_ zone: Int) -> Bool { zone >= lidCount && zone < count }
    public var title: String { isRegions ? "Tap regions" : "\(rows) × \(cols)" + (body > 0 ? " + palm rests" : "") }
    /// The same lid layout without body zones (for comparing layouts).
    public var lidOnly: ZoneGrid { ZoneGrid(rows: rows, cols: cols) }
    public func withBody(_ on: Bool) -> ZoneGrid { ZoneGrid(rows: rows, cols: cols, body: on ? 2 : 0) }

    public static let leftRight = ZoneGrid(rows: 1, cols: 2)
    public static let topBottom = ZoneGrid(rows: 2, cols: 1)
    public static let twoByTwo = ZoneGrid(rows: 2, cols: 2)
    public static let twoByThree = ZoneGrid(rows: 2, cols: 3)
    public static let threeByThree = ZoneGrid(rows: 3, cols: 3)
    public static let presets: [ZoneGrid] = [.twoByTwo, .twoByThree, .threeByThree]
    public static let all: [ZoneGrid] = [.leftRight, .topBottom, .twoByTwo, ZoneGrid(rows: 1, cols: 3), .twoByThree, .threeByThree]

    public func row(of zone: Int) -> Int { zone / cols }
    public func col(of zone: Int) -> Int { zone % cols }

    /// Plain-language zone name: "Top left", "Bottom centre", "Right"…
    public func name(of zone: Int) -> String {
        if isRegions, let r = TapRegion(rawValue: zone) { return r.title }
        if isBody(zone) { return zone == lidCount ? "Left palm rest" : "Right palm rest" }
        let r = row(of: zone), c = col(of: zone)
        let vertical: String? = switch rows {
        case 1: nil
        case 2: r == 0 ? "Top" : "Bottom"
        default: ["Top", "Middle", "Bottom"][r]
        }
        let horizontal: String? = switch cols {
        case 1: nil
        case 2: c == 0 ? "left" : "right"
        default: ["left", "centre", "right"][c]
        }
        switch (vertical, horizontal) {
        case let (v?, h?): return v == "Middle" && h == "centre" ? "Centre" : "\(v) \(h)"
        case let (v?, nil): return v
        case let (nil, h?): return h.prefix(1).uppercased() + h.dropFirst()
        default: return "Zone \(zone + 1)"
        }
    }

    /// Where to aim inside a zone, in unit display coordinates (0,0 = top-left). Points sit towards the
    /// stiff outer frame because taps near the hinge are weak and pressing the panel centre is unsafe.
    public func target(of zone: Int) -> (x: Double, y: Double) {
        if isRegions, let r = TapRegion(rawValue: zone) { return r.target }
        // Body zones: unit coordinates on the keyboard deck (0,0 = top-left of the deck, seen from above).
        if isBody(zone) { return (zone == lidCount ? 0.18 : 0.82, 0.8) }
        let r = row(of: zone), c = col(of: zone)
        func pos(_ i: Int, _ n: Int) -> Double {
            if n == 1 { return 0.5 }
            if n == 2 { return i == 0 ? 0.12 : 0.88 }
            return [0.1, 0.5, 0.9][i]
        }
        let y = rows == 1 ? 0.1 : pos(r, rows)
        return (pos(c, cols), y)
    }
}
