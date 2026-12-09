import LidSenseCore
import SwiftUI

/// Geometry of the Mac seen the way you see it when using it: the display facing you, the keyboard deck
/// running towards you in perspective below it.
///
/// The lid is the real artwork of this Mac (cropped to the lid); the deck is drawn here, in the colour sampled
/// from that artwork, with a pinhole projection so the tap places on it can be drawn and hit-tested exactly.
/// All lengths are in units of the lid's width.
struct MacLayout {
    /// Deck depth (front to hinge) relative to its width — a 13–15" MacBook is about 0.70.
    static let deckDepth = 0.70
    /// How far above the deck the eye is, in degrees: ~25° is a person sitting at the Mac.
    static let elevation = 25.0 * .pi / 180
    /// Camera distance from the hinge.
    static let distance = 2.6
    static let frontFace = 0.026

    let size: CGSize
    let lidAspect: CGFloat

    static func frontScale() -> Double { distance / (distance - deckDepth * cos(elevation)) }
    static func deckHeight(at v: Double) -> Double {
        distance * v * deckDepth * sin(elevation) / (distance - v * deckDepth * cos(elevation))
    }
    /// Width ÷ height of the whole figure.
    static func aspect(lidAspect: CGFloat) -> CGFloat {
        let s = frontScale()
        return s / (1 / lidAspect + deckHeight(at: 1) + frontFace * s)
    }

    var lidWidth: CGFloat { size.width / Self.frontScale() }
    var lidHeight: CGFloat { lidWidth / lidAspect }
    var lidRect: CGRect { CGRect(x: (size.width - lidWidth) / 2, y: 0, width: lidWidth, height: lidHeight) }
    var hingeY: CGFloat { lidHeight }

    /// A point on the deck: u across (0 left … 1 right), v from the hinge (0) to the front edge (1).
    func point(_ u: Double, _ v: Double) -> CGPoint {
        let s = Self.distance / (Self.distance - v * Self.deckDepth * cos(Self.elevation))
        return CGPoint(x: size.width / 2 + (u - 0.5) * lidWidth * s, y: hingeY + lidWidth * Self.deckHeight(at: v))
    }

    /// Projects a shape drawn in deck units (0…1 × 0…1) onto the deck.
    func project(_ path: Path) -> Path {
        var out = Path()
        path.cgPath.flattened(threshold: 0.0015).applyWithBlock { el in
            let e = el.pointee
            switch e.type {
            case .moveToPoint: out.move(to: point(e.points[0].x, e.points[0].y))
            case .addLineToPoint: out.addLine(to: point(e.points[0].x, e.points[0].y))
            case .closeSubpath: out.closeSubpath()
            default: break
            }
        }
        return out
    }

    func project(_ r: CGRect, corner: Double = 0.02) -> Path {
        project(Path(roundedRect: r, cornerSize: CGSize(width: corner, height: corner * 1.4)))
    }

    func center(of r: CGRect) -> CGPoint { point(r.midX, r.midY) }

    /// The front edge of the base, seen from slightly above.
    var frontFace: Path {
        let a = point(0, 1), b = point(1, 1), h = lidWidth * Self.frontFace * Self.frontScale()
        var p = Path()
        p.move(to: a); p.addLine(to: b)
        p.addQuadCurve(to: CGPoint(x: b.x - h * 0.8, y: b.y + h), control: CGPoint(x: b.x, y: b.y + h))
        p.addLine(to: CGPoint(x: a.x + h * 0.8, y: a.y + h))
        p.addQuadCurve(to: a, control: CGPoint(x: a.x, y: a.y + h))
        p.closeSubpath()
        return p
    }
}

/// Where things are on the deck, in deck units (u across, v from hinge to front).
enum DeckLayout {
    static let aboveKeys = CGRect(x: 0.08, y: 0.008, width: 0.84, height: 0.072)
    static let leftPalm = CGRect(x: 0.03, y: 0.545, width: 0.26, height: 0.415)
    static let rightPalm = CGRect(x: 0.71, y: 0.545, width: 0.26, height: 0.415)
    static let trackpad = CGRect(x: 0.31, y: 0.545, width: 0.38, height: 0.415)
    static let keyboard = CGRect(x: 0.055, y: 0.09, width: 0.89, height: 0.41)

    static func rect(_ r: TapRegion) -> CGRect? {
        switch r {
        case .aboveKeys: aboveKeys
        case .leftPalmRest: leftPalm
        case .rightPalmRest: rightPalm
        default: nil
        }
    }

    /// Key caps: a function row and five rows, in key units that add up to 14.5 per row.
    static let keys: [CGRect] = {
        let rows: [[Double]] = [
            Array(repeating: 14.5 / 14, count: 14),
            Array(repeating: 1, count: 13) + [1.5],
            [1.5] + Array(repeating: 1, count: 13),
            [1.8] + Array(repeating: 1, count: 11) + [1.7],
            [2.35] + Array(repeating: 1, count: 10) + [2.15],
            [1, 1, 1, 1.25, 5.0, 1.25, 1, 1, 1, 1],
        ]
        let k = keyboard, unit = k.width / 14.5
        let fnH = k.height * 0.1, rowH = (k.height - fnH) / 5
        var out: [CGRect] = []
        var y = k.minY
        for (i, row) in rows.enumerated() {
            let h = i == 0 ? fnH : rowH
            var x = k.minX
            for (j, w) in row.enumerated() {
                let gap = unit * 0.1
                var r = CGRect(x: x + gap / 2, y: y + h * 0.08, width: w * unit - gap, height: h * 0.84)
                // Arrow keys: half height (up and down share a slot).
                if i == 5, j >= 7 {
                    r.size.height = h * 0.4; r.origin.y = y + h * 0.52
                    if j == 8 { out.append(CGRect(x: r.minX, y: y + h * 0.08, width: r.width, height: h * 0.4)) }
                }
                out.append(r)
                x += w * unit
            }
            y += h
        }
        return out
    }()
}

/// The deck itself: aluminium, keys, trackpad, front edge. Redrawn only when its size or colour changes.
struct DeckDrawing: View, Equatable {
    let size: CGSize
    let lidAspect: CGFloat
    let color: Color

    var body: some View {
        Canvas { ctx, _ in
            let m = MacLayout(size: size, lidAspect: lidAspect)
            let deck = m.project(CGRect(x: 0, y: 0, width: 1, height: 1), corner: 0.012)
            ctx.fill(m.frontFace, with: .color(color))
            ctx.fill(m.frontFace, with: .color(.black.opacity(0.32)))
            // Thumb scoop at the front edge.
            let a = m.point(0.43, 1), b = m.point(0.57, 1)
            ctx.fill(Path(ellipseIn: CGRect(x: a.x, y: a.y - 1, width: b.x - a.x, height: m.lidWidth * 0.018)), with: .color(.black.opacity(0.28)))
            ctx.fill(deck, with: .color(color))
            ctx.fill(deck, with: .linearGradient(Gradient(colors: [.black.opacity(0.2), .black.opacity(0.02), .white.opacity(0.08)]),
                                                 startPoint: m.point(0.5, 0), endPoint: m.point(0.5, 1)))
            // Hinge gap.
            ctx.fill(m.project(CGRect(x: 0, y: 0, width: 1, height: 0.006), corner: 0), with: .color(.black.opacity(0.5)))
            // Keyboard well and keys.
            let k = DeckLayout.keyboard.insetBy(dx: -0.006, dy: -0.006)
            ctx.fill(m.project(k, corner: 0.01), with: .color(.black.opacity(0.18)))
            for key in DeckLayout.keys {
                let p = m.project(key, corner: 0.006)
                ctx.fill(p, with: .color(Color(white: 0.09)))
                ctx.stroke(p, with: .color(.white.opacity(0.07)), lineWidth: 0.5)
            }
            // Trackpad.
            let tp = m.project(DeckLayout.trackpad, corner: 0.02)
            ctx.fill(tp, with: .color(.black.opacity(0.07)))
            ctx.stroke(tp, with: .color(.black.opacity(0.22)), lineWidth: 0.8)
            ctx.stroke(deck, with: .color(.white.opacity(0.35)), lineWidth: 0.8)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The lid: this Mac's own artwork when it can be used, a drawn one otherwise. `screen` fills the display area.
struct LidPicture<Screen: View>: View {
    let rect: CGRect
    @ViewBuilder var screen: (CGSize) -> Screen
    private var art: MacArtwork { MacArtwork.shared }

    static var aspect: CGFloat {
        if let l = MacArtwork.shared.lid, MacArtwork.shared.lidScreenRect != nil { return CGFloat(l.width) / CGFloat(l.height) }
        return 1.52
    }

    /// The display area inside the lid, in unit coordinates.
    static var screenUnit: CGRect {
        MacArtwork.shared.lidScreenRect ?? CGRect(x: 0.03, y: 0.045, width: 0.94, height: 0.91)
    }

    var body: some View {
        let su = Self.screenUnit
        let sr = CGRect(x: su.minX * rect.width, y: su.minY * rect.height, width: su.width * rect.width, height: su.height * rect.height)
        ZStack(alignment: .topLeading) {
            if let img = art.lid, art.lidScreenRect != nil {
                Image(decorative: img, scale: 1).resizable().frame(width: rect.width, height: rect.height)
            } else {
                UnevenRoundedRectangle(topLeadingRadius: rect.width * 0.035, topTrailingRadius: rect.width * 0.035, style: .continuous)
                    .fill(Color(white: 0.08))
                    .overlay(UnevenRoundedRectangle(topLeadingRadius: rect.width * 0.035, topTrailingRadius: rect.width * 0.035, style: .continuous)
                        .strokeBorder(Color(white: 0.4), lineWidth: 1))
            }
            screen(sr.size)
                .frame(width: sr.width, height: sr.height)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: sr.width * 0.018, topTrailingRadius: sr.width * 0.018))
                .offset(x: sr.minX, y: sr.minY)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
    }
}

/// The whole Mac, inclined: lid on top, deck below. `screen` draws the display; `overlay` draws on top of the
/// figure with the layout (for tap places, fingers, ripples).
struct InclinedMac<Screen: View, Overlay: View>: View {
    var lidTilt: Double = 0
    var lidTwist: Double = 0
    @ViewBuilder var screen: (CGSize) -> Screen
    @ViewBuilder var overlay: (MacLayout) -> Overlay
    private var art: MacArtwork { MacArtwork.shared }

    var body: some View {
        let lidAspect = LidPicture<Screen>.aspect
        GeometryReader { geo in
            let m = MacLayout(size: geo.size, lidAspect: lidAspect)
            ZStack(alignment: .topLeading) {
                DeckDrawing(size: geo.size, lidAspect: lidAspect, color: art.bodyColor).equatable()
                LidPicture(rect: m.lidRect, screen: screen)
                    // Rocking on the hinge, in 2D (3D effects don't render reliably offscreen): tipping back
                    // shortens the lid a little; a side tap also skews it a touch.
                    .scaleEffect(x: 1, y: 1 - lidTilt * 0.012, anchor: .bottom)
                    .rotationEffect(.degrees(lidTwist * 0.35), anchor: .bottom)
                    .offset(x: m.lidRect.minX)
                overlay(m)
            }
        }
        .aspectRatio(MacLayout.aspect(lidAspect: lidAspect), contentMode: .fit)
        .onAppear { art.refreshWallpaper() }
    }
}
