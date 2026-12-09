import LidSenseCore
import SwiftUI

/// A picture of the user's own MacBook — its real artwork and their wallpaper — with the tap zones on it.
///
/// Used everywhere the user needs to see *where*: zone configuration (click to select), calibration
/// (highlighted zone + pulsing target), testing and live feedback (zones light up when tapped). When palm-rest
/// zones are on, a top-down keyboard deck is drawn underneath for them.
struct MacBookView: View {
    var grid: ZoneGrid
    var zones: [ZoneSettings] = []
    var selected: Int? = nil
    /// Calibration: the zone to tap, with a pulsing dot where to aim.
    var target: Int? = nil
    var flash: ZoneFlash? = nil
    var showLabels = true
    var compact = false
    /// Show the keyboard deck even if the grid has no palm-rest zones (never, by default).
    var showDeck: Bool? = nil
    var onSelect: ((Int) -> Void)? = nil

    private var art: MacArtwork { MacArtwork.shared }

    var body: some View {
        if grid.isRegions, showDeck ?? true {
            inclined
        } else {
            flat
        }
    }

    /// The Mac as you see it when using it: display and keyboard together, with all six tap places.
    private var inclined: some View {
        InclinedMac { _ in
            ZoneScreen(grid: grid, zones: zones, selected: selected, target: target, flash: flash,
                       showLabels: showLabels, compact: compact, notch: art.isNotched, onSelect: onSelect)
        } overlay: { m in
            DeckRegions(layout: m, grid: grid, zones: zones, selected: selected, target: target, flash: flash,
                        showLabels: showLabels, compact: compact, onSelect: onSelect)
        }
        .shadow(color: .black.opacity(0.22), radius: compact ? 6 : 18, y: compact ? 4 : 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(art.modelName) with \(grid.count) tap places")
    }

    private var flat: some View {
        VStack(spacing: compact ? 6 : 14) {
            lid
            if showDeck ?? grid.hasBodyZones {
                DeckView(grid: grid, zones: zones, selected: selected, target: target, flash: flash,
                         showLabels: showLabels, compact: compact, onSelect: onSelect)
                    .frame(maxWidth: compact ? .infinity : 520)
            }
        }
        .onAppear { art.refreshWallpaper() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(art.modelName) with \(grid.count) tap zones")
    }

    @ViewBuilder private var lid: some View {
        if let img = art.machine, let sr = art.screenRect {
            Image(decorative: img, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay {
                    GeometryReader { geo in
                        let r = CGRect(x: sr.minX * geo.size.width, y: sr.minY * geo.size.height,
                                       width: sr.width * geo.size.width, height: sr.height * geo.size.height)
                        ZoneScreen(grid: grid, zones: zones, selected: selected, target: target, flash: flash,
                                   showLabels: showLabels, compact: compact, notch: art.isNotched, onSelect: onSelect)
                            .frame(width: r.width, height: r.height)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: r.width * 0.018, topTrailingRadius: r.width * 0.018))
                            .position(x: r.midX, y: r.midY)
                    }
                }
                .shadow(color: .black.opacity(0.18), radius: compact ? 6 : 16, y: compact ? 3 : 8)
        } else {
            DrawnMacBook(compact: compact) { size in
                ZoneScreen(grid: grid, zones: zones, selected: selected, target: target, flash: flash,
                           showLabels: showLabels, compact: compact, notch: true, onSelect: onSelect)
                    .frame(width: size.width, height: size.height)
            }
        }
    }
}

/// The display: the user's wallpaper with the lid zones over it.
private struct ZoneScreen: View {
    let grid: ZoneGrid, zones: [ZoneSettings], selected: Int?, target: Int?, flash: ZoneFlash?
    let showLabels: Bool, compact: Bool, notch: Bool
    let onSelect: ((Int) -> Void)?
    @State private var flashOpacity = 0.0
    @State private var pulse = false
    private var art: MacArtwork { MacArtwork.shared }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let cw = size.width / CGFloat(grid.cols), ch = size.height / CGFloat(grid.rows)
            ZStack(alignment: .topLeading) {
                Wallpaper()
                Rectangle().fill(.black.opacity(target != nil ? 0.28 : 0.12))
                if grid.isRegions {
                    ForEach(Array(grid.lidZones), id: \.self) { z in
                        let r = Self.band(z, in: size)
                        band(z, size: r.size).offset(x: r.minX, y: r.minY)
                    }
                    if showLabels, target == nil {
                        ForEach(Array(grid.lidZones), id: \.self) { z in
                            if z < zones.count {
                                let s = zones[z]
                                ZoneChip(symbol: s.enabled ? s.action.symbol : "nosign", title: s.enabled ? s.action.title : "Off",
                                         compact: compact, dimmed: !s.enabled)
                                    .frame(maxWidth: size.width * 0.42)
                                    .position(x: size.width * [0.25, 0.5, 0.75][z], y: size.height * (z == 1 ? 0.27 : 0.6))
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                } else {
                    ForEach(Array(grid.lidZones), id: \.self) { z in
                        cell(z, size: CGSize(width: cw, height: ch))
                            .offset(x: CGFloat(grid.col(of: z)) * cw, y: CGFloat(grid.row(of: z)) * ch)
                    }
                }
                if let t = target, grid.lidZones.contains(t) {
                    TargetDot(pulse: pulse)
                        .position(x: size.width * grid.target(of: t).x, y: size.height * grid.target(of: t).y)
                }
                if notch {
                    UnevenRoundedRectangle(bottomLeadingRadius: size.width * 0.012, bottomTrailingRadius: size.width * 0.012)
                        .fill(.black)
                        .frame(width: size.width * 0.11, height: size.height * 0.045)
                        .position(x: size.width / 2, y: size.height * 0.0225)
                }
            }
        }
        .onChange(of: flash) { _, new in
            guard new != nil else { return }
            flashOpacity = 1
            withAnimation(.easeOut(duration: 0.9)) { flashOpacity = 0 }
        }
        .onAppear { pulse = !Snapshotter.isRequested }   // offscreen rendering cannot capture repeating animations
    }

    /// Tap regions on the lid: bands along the left, top and right edges.
    static func band(_ z: Int, in size: CGSize) -> CGRect {
        let side = size.width * 0.075, top = size.height * 0.13
        switch z {
        case 0: return CGRect(x: 0, y: top, width: side, height: size.height - top)
        case 1: return CGRect(x: side, y: 0, width: size.width - 2 * side, height: top)
        default: return CGRect(x: size.width - side, y: top, width: side, height: size.height - top)
        }
    }

    @ViewBuilder
    private func band(_ z: Int, size: CGSize) -> some View {
        let enabled = z < zones.count ? zones[z].enabled : true
        let isTarget = target == z, isSelected = selected == z
        let tint: Color = isTarget ? Color.accentColor.opacity(0.55) : isSelected ? Color.accentColor.opacity(0.4) : .white.opacity(enabled ? 0.22 : 0.06)
        ZStack {
            Rectangle().fill(tint)
            if flash?.zone == z {
                Rectangle().fill((flash?.accepted ?? false) ? Color.green : Color.orange).opacity(0.8 * flashOpacity)
            }
            Rectangle()
                .strokeBorder(style: StrokeStyle(lineWidth: isSelected || isTarget ? 3 : 1, dash: isSelected || isTarget ? [] : [6, 5]))
                .foregroundStyle(isSelected || isTarget ? Color.accentColor : Color.white.opacity(enabled ? 0.7 : 0.3))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?(z) }
        .accessibilityElement()
        .accessibilityLabel("\(grid.name(of: z)): \(z < zones.count ? (zones[z].enabled ? zones[z].action.title : "off") : "")")
        .accessibilityAddTraits(onSelect != nil ? .isButton : [])
    }

    @ViewBuilder
    private func cell(_ z: Int, size: CGSize) -> some View {
        let settings = z < zones.count ? zones[z] : nil
        let isTarget = target == z, isSelected = selected == z
        let enabled = settings?.enabled ?? true
        ZStack {
            Rectangle().fill(isTarget ? Color.accentColor.opacity(0.35) : isSelected ? Color.accentColor.opacity(0.22) : .clear)
            if flash?.zone == z {
                Rectangle().fill((flash?.accepted ?? false) ? Color.green : Color.orange).opacity(0.5 * flashOpacity)
            }
            Rectangle()
                .strokeBorder(style: StrokeStyle(lineWidth: isSelected || isTarget ? 3 : 1, dash: isSelected || isTarget ? [] : [6, 5]))
                .foregroundStyle(isSelected || isTarget ? Color.accentColor : Color.white.opacity(0.45))
            if showLabels, let s = settings, target == nil {
                ZoneChip(symbol: enabled ? s.action.symbol : "nosign", title: enabled ? s.action.title : "Off",
                         compact: compact, dimmed: !enabled)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?(z) }
        .accessibilityElement()
        .accessibilityLabel("\(grid.name(of: z)): \(settings.map { $0.enabled ? $0.action.title : "off" } ?? "")")
        .accessibilityAddTraits(onSelect != nil ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The user's desktop picture, or a gradient when it can't be used.
struct Wallpaper: View {
    private var art: MacArtwork { MacArtwork.shared }
    var body: some View {
        GeometryReader { geo in
            if let wp = art.wallpaper {
                Image(decorative: wp, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
            } else {
                LinearGradient(colors: [Color(red: 0.25, green: 0.45, blue: 0.85), Color(red: 0.45, green: 0.25, blue: 0.7),
                                        Color(red: 0.95, green: 0.55, blue: 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

private struct ZoneChip: View {
    let symbol: String, title: String, compact: Bool, dimmed: Bool
    var small = false
    var body: some View {
        Group {
            if small, !compact {
                Label(title, systemImage: symbol).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 8).padding(.vertical, 4)
            } else if compact {
                Image(systemName: symbol).font(.caption).padding(6)
            } else {
                Label(title, systemImage: symbol).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 12).padding(.vertical, 7)
            }
        }
        .foregroundStyle(.white.opacity(dimmed ? 0.5 : 1))
        .glassChip(tint: .black.opacity(0.15))
        .padding(4)
    }
}

struct TargetDot: View {
    var pulse: Bool
    var body: some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.4)).frame(width: 46, height: 46)
                .scaleEffect(pulse ? 1.6 : 0.8).opacity(pulse ? 0 : 1)
                .animation(.easeOut(duration: 1.1).repeatForever(autoreverses: false), value: pulse)
            Circle().fill(Color.accentColor).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 4)
        }
        .accessibilityLabel("Tap here")
    }
}

/// The keyboard deck seen from above, with the palm-rest zones left and right of the trackpad.
struct DeckView: View {
    let grid: ZoneGrid, zones: [ZoneSettings], selected: Int?, target: Int?, flash: ZoneFlash?
    let showLabels: Bool, compact: Bool
    let onSelect: ((Int) -> Void)?
    @State private var flashOpacity = 0.0
    @State private var pulse = false
    private var art: MacArtwork { MacArtwork.shared }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: w * 0.03, style: .continuous)
                    .fill(LinearGradient(colors: [art.bodyColor.opacity(0.95), art.bodyColor], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: w * 0.03, style: .continuous).strokeBorder(.white.opacity(0.25)))
                // Keyboard
                Canvas { ctx, size in
                    let cols = 14, rows = 6
                    let kw = size.width / CGFloat(cols), kh = size.height / CGFloat(rows)
                    for r in 0..<rows { for c in 0..<cols {
                        let rect = CGRect(x: CGFloat(c) * kw + kw * 0.08, y: CGFloat(r) * kh + kh * 0.1, width: kw * 0.84, height: kh * 0.8)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: kw * 0.12), with: .color(Color(white: 0.12)))
                    } }
                }
                .frame(width: w * 0.86, height: grid.isRegions ? h * 0.38 : h * 0.46)
                .offset(x: w * 0.07, y: grid.isRegions ? h * 0.17 : h * 0.06)
                // Trackpad
                RoundedRectangle(cornerRadius: w * 0.015)
                    .fill(Color.black.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: w * 0.015).strokeBorder(.black.opacity(0.15)))
                    .frame(width: w * 0.36, height: h * 0.38)
                    .offset(x: w * 0.32, y: h * 0.58)
                if grid.isRegions {
                    // Strip between the hinge and the function keys.
                    palmRest(TapRegion.aboveKeys.rawValue, size: CGSize(width: w * 0.86, height: h * 0.12))
                        .offset(x: w * 0.07, y: h * 0.025)
                    ForEach([TapRegion.leftPalmRest, .rightPalmRest], id: \.self) { r in
                        palmRest(r.rawValue, size: CGSize(width: w * 0.28, height: h * 0.38))
                            .offset(x: r == .leftPalmRest ? w * 0.02 : w * 0.70, y: h * 0.58)
                    }
                    if let t = target, grid.isBody(t) {
                        TargetDot(pulse: pulse)
                            .position(x: w * grid.target(of: t).x, y: h * grid.target(of: t).y)
                    }
                } else if grid.hasBodyZones {
                    ForEach(Array(grid.bodyZones), id: \.self) { z in
                        let left = z == grid.lidCount
                        palmRest(z, size: CGSize(width: w * 0.28, height: h * 0.38))
                            .offset(x: left ? w * 0.02 : w * 0.70, y: h * 0.58)
                    }
                    if let t = target, grid.isBody(t) {
                        TargetDot(pulse: pulse)
                            .position(x: w * grid.target(of: t).x, y: h * grid.target(of: t).y)
                    }
                }
            }
        }
        .aspectRatio(2.2, contentMode: .fit)
        .shadow(color: .black.opacity(0.15), radius: 10, y: 5)
        .onChange(of: flash) { _, new in
            guard new != nil else { return }
            flashOpacity = 1
            withAnimation(.easeOut(duration: 0.9)) { flashOpacity = 0 }
        }
        .onAppear { pulse = !Snapshotter.isRequested }
        .accessibilityLabel(grid.isRegions ? "Keyboard deck with the palm rests and the strip above the keys" : "Keyboard deck with palm-rest zones")
    }

    @ViewBuilder
    private func palmRest(_ z: Int, size: CGSize) -> some View {
        let s = z < zones.count ? zones[z] : nil
        let isTarget = target == z, isSelected = selected == z
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(isTarget ? Color.accentColor.opacity(0.3) : isSelected ? Color.accentColor.opacity(0.2) : .white.opacity(0.08))
            if flash?.zone == z {
                RoundedRectangle(cornerRadius: 10).fill((flash?.accepted ?? false) ? Color.green : Color.orange).opacity(0.5 * flashOpacity)
            }
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: isSelected || isTarget ? 3 : 1.2, dash: isSelected || isTarget ? [] : [6, 5]))
                .foregroundStyle(isSelected || isTarget ? Color.accentColor : Color.black.opacity(0.35))
            if showLabels, target == nil, let s {
                ZoneChip(symbol: s.enabled ? s.action.symbol : "nosign", title: s.enabled ? s.action.title : "Off",
                         compact: compact, dimmed: !s.enabled)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?(z) }
        .accessibilityElement()
        .accessibilityLabel("\(grid.name(of: z)): \(s.map { $0.enabled ? $0.action.title : "off" } ?? "")")
        .accessibilityAddTraits(onSelect != nil ? .isButton : [])
    }
}

/// The palm rests and the strip above the keys, drawn in perspective on the inclined deck.
private struct DeckRegions: View {
    let layout: MacLayout
    let grid: ZoneGrid, zones: [ZoneSettings], selected: Int?, target: Int?, flash: ZoneFlash?
    let showLabels: Bool, compact: Bool
    let onSelect: ((Int) -> Void)?
    @State private var flashOpacity = 0.0
    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach([TapRegion.aboveKeys, .leftPalmRest, .rightPalmRest], id: \.self) { r in
                if let rect = DeckLayout.rect(r) { region(r.rawValue, path: layout.project(rect, corner: r == .aboveKeys ? 0.015 : 0.03)) }
            }
            if showLabels, target == nil {
                ForEach([TapRegion.aboveKeys, .leftPalmRest, .rightPalmRest], id: \.self) { r in
                    if r.rawValue < zones.count, let rect = DeckLayout.rect(r) {
                        let s = zones[r.rawValue]
                        let c = layout.center(of: rect)
                        ZoneChip(symbol: s.enabled ? s.action.symbol : "nosign", title: s.enabled ? s.action.title : "Off",
                                 compact: compact, dimmed: !s.enabled, small: true)
                            .frame(maxWidth: layout.lidWidth * (r == .aboveKeys ? 0.42 : 0.36))
                            .position(x: c.x, y: r == .aboveKeys ? c.y + layout.lidWidth * 0.012 : c.y)
                            .allowsHitTesting(false)
                    }
                }
            }
            if let t = target, let r = TapRegion(rawValue: t), !r.isLid, let rect = DeckLayout.rect(r) {
                let c = layout.center(of: rect)
                TargetDot(pulse: pulse).position(x: c.x, y: c.y)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .onChange(of: flash) { _, new in
            guard new != nil else { return }
            flashOpacity = 1
            withAnimation(.easeOut(duration: 0.9)) { flashOpacity = 0 }
        }
        .onAppear { pulse = !Snapshotter.isRequested }
    }

    @ViewBuilder
    private func region(_ z: Int, path: Path) -> some View {
        let s = z < zones.count ? zones[z] : nil
        let enabled = s?.enabled ?? true
        let isTarget = target == z, isSelected = selected == z
        let hot = isTarget || isSelected
        ZStack(alignment: .topLeading) {
            path.fill(isTarget ? Color.accentColor.opacity(0.45) : isSelected ? Color.accentColor.opacity(0.3) : Color.white.opacity(enabled ? 0.16 : 0.05))
            if flash?.zone == z {
                path.fill((flash?.accepted ?? false) ? Color.green : Color.orange).opacity(0.75 * flashOpacity)
            }
            path.stroke(hot ? Color.accentColor : Color.black.opacity(enabled ? 0.45 : 0.2),
                        style: StrokeStyle(lineWidth: hot ? 2.5 : 1.2, dash: hot ? [] : [5, 4]))
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .contentShape(path)
        .onTapGesture { onSelect?(z) }
        .accessibilityElement()
        .accessibilityLabel("\(grid.name(of: z)): \(s.map { $0.enabled ? $0.action.title : "off" } ?? "")")
        .accessibilityAddTraits(onSelect != nil ? .isButton : [])
    }
}

/// Fallback when this Mac's artwork can't be used: a drawn MacBook.
private struct DrawnMacBook<Screen: View>: View {
    let compact: Bool
    @ViewBuilder var screen: (CGSize) -> Screen
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let lidH = w * 0.64
            let bezel = w * (compact ? 0.03 : 0.022)
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: w * 0.035, style: .continuous).fill(Color(white: 0.1))
                        .overlay(RoundedRectangle(cornerRadius: w * 0.035, style: .continuous).strokeBorder(Color(white: 0.45), lineWidth: 1.5))
                    screen(CGSize(width: w - 2 * bezel, height: lidH - 2 * bezel))
                        .clipShape(RoundedRectangle(cornerRadius: w * 0.012, style: .continuous))
                        .padding(bezel)
                }
                .frame(width: w, height: lidH)
                UnevenRoundedRectangle(bottomLeadingRadius: w * 0.03, bottomTrailingRadius: w * 0.03)
                    .fill(LinearGradient(colors: [Color(white: 0.8), Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 1.08, height: w * 0.03)
            }
            .frame(width: w, height: geo.size.height, alignment: .top)
        }
        .aspectRatio(1 / 0.67, contentMode: .fit)
    }
}


/// The live gyro signal with the current trigger threshold — a secondary, "how it works" view.
struct WaveformView: View {
    let pipeline: SensorPipeline
    var height: CGFloat = 70

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let snap = pipeline.snapshot()
            Canvas { ctx, size in
                let values = snap.magnitudes
                guard values.count > 1 else { return }
                let top = max(snap.status.threshold * 2.2, values.max() ?? 1, 1)
                func y(_ v: Double) -> CGFloat { size.height - CGFloat(min(v / top, 1)) * (size.height - 4) - 2 }
                var path = Path()
                for (i, v) in values.enumerated() {
                    let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: y(v))
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(.accentColor), lineWidth: 1.5)
                let ty = y(snap.status.threshold)
                var t = Path(); t.move(to: CGPoint(x: 0, y: ty)); t.addLine(to: CGPoint(x: size.width, y: ty))
                ctx.stroke(t, with: .color(.orange.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .frame(height: height)
        .padding(6)
        .glassCard(cornerRadius: 12)
        .accessibilityLabel("Live motion signal")
    }
}

/// Small coloured status capsule.
struct StatusBadge: View {
    let text: String
    let ok: Bool
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(text).font(.callout)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A grouped card in the style of System Settings.
struct Card<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

/// A setting with a plain-language explanation beneath it.
struct Explained<Content: View>: View {
    let text: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension TapOutcome {
    var summary: String {
        switch result {
        case .accepted(_, let c): "Tap recognised (\(Int(c * 100))% sure)"
        case .rejected(let r, _): "Ignored: \(r.rawValue)"
        case .calibration: "Calibration tap"
        }
    }
}
