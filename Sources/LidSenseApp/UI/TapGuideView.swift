import LidSenseCore
import SwiftUI

/// "How to Tap": what a good tap is, shown and then practised with live feedback on each tap.
struct TapGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PermissionBanners()
                TapGuideContent()
            }
            .padding(24)
        }
        .background(AppBackdrop())
    }
}

/// The guide as a sheet, opened from calibration.
struct TapGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { TapGuideContent().padding(24) }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).glassButton(prominent: true)
            }
            .padding(14)
        }
        .frame(width: 700, height: 680)
        .background(AppBackdrop())
    }
}

struct TapGuideContent: View {
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !compact {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The perfect tap").font(.largeTitle.bold())
                    Text("A quick, light flick. On the display's frame the lid rocks a tiny bit on its hinge; on the base the whole Mac jolts. The first few hundredths of a second of that motion tell LapTap where you tapped.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                TapDemo(kind: .edge).glassCard(cornerRadius: 22)
                TapDemo(kind: .base).glassCard(cornerRadius: 22)
            }
            .frame(height: compact ? 230 : 300)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Rule(symbol: "rectangle.dashed", title: "Tap the edge, not the glass",
                         text: "On the display: the frame along the top or a side edge. On the base: the palm rests or the strip above the keys.")
                    Rule(symbol: "hand.point.up.left", title: "Flick and let go",
                         text: "Like flicking a crumb off: fast in, fast out. Don't press or push the lid.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 10) {
                    Rule(symbol: "equal.circle", title: "Light, and the same every time",
                         text: "Consistency matters more than strength. Two fingertips' worth is plenty.")
                    Rule(symbol: "keyboard", title: "On the base, a firm fingertip",
                         text: "The base hardly moves, so tap the palm rests and the strip above the keys a little firmer — on the aluminium, never on a key or the trackpad.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .top, spacing: 10) {
                Dont(text: "Pressing or holding the lid")
                Dont(text: "Tapping the screen itself")
                Dont(text: "Typing with the other hand at the same time")
                Dont(text: "Moving the lid while tapping")
            }
            GestureRhythmCard()
            TapPracticePanel()
        }
    }
}

/// Double/triple taps and the lid nudge.
private struct GestureRhythmCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Double and triple taps (on the base)", systemImage: "hand.tap.fill").font(.headline)
                HStack(spacing: 6) {
                    ForEach(0..<3) { i in
                        Circle().fill(Color.accentColor.opacity(i < 2 ? 1 : 0.35)).frame(width: 14, height: 14)
                        if i < 2 { Capsule().fill(.secondary.opacity(0.4)).frame(width: 34, height: 2) }
                    }
                    Text("≈ 0.3 s apart").font(.caption).foregroundStyle(.secondary)
                }
                Text("Knock… knock — a relaxed rhythm, about 3 taps a second, on the same spot. Very fast taps (under 0.2 s apart) blur into one. The display edges take single taps only: the lid is still wobbling when a second tap would land.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Label("Lid nudge", systemImage: "arrow.uturn.backward.circle").font(.headline)
                Text("No tap at all: tip the top of the lid back (or towards you) by a few degrees and return it, all within about a second. Opening, closing or adjusting the lid and leaving it there doesn't count.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .glassCard(cornerRadius: 22)
    }
}

private struct Rule: View {
    let symbol: String, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Dont: View {
    let text: String
    var body: some View {
        Label { Text(text).font(.caption).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red.opacity(0.8))
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .glassCard(cornerRadius: 14)
    }
}

/// A looping demonstration on a picture of this Mac: a fingertip flicking the display's edges (the lid rocks),
/// or knocking on the base (the whole Mac jolts) once, twice or three times.
struct TapDemo: View {
    enum Kind { case edge, base }
    let kind: Kind

    private var period: Double { kind == .edge ? 2.0 : 2.6 }

    var body: some View {
        if Snapshotter.isRequested {
            frame(t: kind == .edge ? 0.5 * period : 0.27 * period)
        } else {
            TimelineView(.animation) { tl in frame(t: tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3 * period)) }
        }
    }

    private struct Step { let region: TapRegion; let taps: [Double] }

    private func step(_ n: Int) -> Step {
        switch kind {
        case .edge: return Step(region: [TapRegion.topEdge, .leftEdge, .rightEdge][n], taps: [0.45])
        case .base:
            let gap = 0.31 / period   // knock… knock: about 0.3 s apart
            return [Step(region: .rightPalmRest, taps: [0.25, 0.25 + gap]),
                    Step(region: .aboveKeys, taps: [0.25, 0.25 + gap, 0.25 + 2 * gap]),
                    Step(region: .leftPalmRest, taps: [0.25])][n]
        }
    }

    private func frame(t: Double) -> some View {
        let n = min(2, Int(t / period)), p = (t - Double(n) * period) / period
        let st = step(n)
        let first = st.taps.first!, last = st.taps.last!
        // How far the fingertip is lifted (0 = touching).
        let near = st.taps.map { abs(p - $0) }.min()!
        let lift: Double = p < first ? min(1, (first - p) / 0.2) : p > last ? min(1, (p - last) / 0.2) : 0.3 * min(1, near / 0.07)
        let eased = lift * lift * (3 - 2 * lift)
        // Motion after each tap: the lid rocks on its hinge; the base jolts.
        var rock = 0.0
        for ti in st.taps where p > ti { let h = (p - ti) * period; rock += exp(-h * 9) * sin(h * 55) }
        let done = st.taps.filter { p >= $0 - 0.01 }.count
        let r = st.region
        return VStack(spacing: 6) {
            InclinedMac(lidTilt: kind == .edge ? (r == .topEdge ? 2.2 : 0.9) * rock : 0,
                        lidTwist: kind == .edge && r != .topEdge ? (r == .leftEdge ? 1.6 : -1.6) * rock : 0) { _ in
                Wallpaper()
            } overlay: { m in
                overlay(m, region: r, eased: eased, p: p, taps: st.taps)
            }
            .offset(y: kind == .base ? 1.6 * rock : 0)
            .padding(.horizontal, 18).padding(.top, kind == .edge ? 40 : 14)
            HStack(spacing: 8) {
                Text(caption(r, taps: st.taps.count)).font(.callout.weight(.semibold))
                if kind == .base {
                    HStack(spacing: 4) {
                        ForEach(0..<st.taps.count, id: \.self) { i in
                            Circle().fill(i < done ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 8, height: 8)
                        }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .accessibilityElement()
        .accessibilityLabel(kind == .edge ? "Animation: a fingertip flicks the top, left and right edges of the display once each; the lid rocks slightly"
                                          : "Animation: a fingertip knocks on the right palm rest twice, the strip above the keys three times and the left palm rest once")
    }

    private func caption(_ r: TapRegion, taps: Int) -> String {
        kind == .edge ? "\(r.title) · one flick" : "\(r.title) · \(["", "single tap", "double tap", "triple tap"][taps])"
    }

    @ViewBuilder
    private func overlay(_ m: MacLayout, region r: TapRegion, eased: Double, p: Double, taps: [Double]) -> some View {
        let lid = m.lidRect
        let size = m.lidWidth * 0.17
        // Contact point and the direction the finger points.
        let (contact, dir): (CGPoint, CGVector) = {
            switch r {
            case .topEdge: return (CGPoint(x: lid.midX + lid.width * 0.12, y: lid.minY + 2), CGVector(dx: 0, dy: 1))
            case .leftEdge: return (CGPoint(x: lid.minX + 2, y: lid.minY + lid.height * 0.45), CGVector(dx: 1, dy: 0))
            case .rightEdge: return (CGPoint(x: lid.maxX - 2, y: lid.minY + lid.height * 0.45), CGVector(dx: -1, dy: 0))
            default: return (m.center(of: DeckLayout.rect(r)!), CGVector(dx: 0, dy: 1))
            }
        }()
        let back = size * 0.5 + size * 1.1 * eased
        let angle: Double = dir.dy > 0 ? 180 : dir.dx > 0 ? 90 : -90
        ZStack(alignment: .topLeading) {
            if let rect = DeckLayout.rect(r) {
                let path = m.project(rect, corner: r == .aboveKeys ? 0.015 : 0.03)
                path.fill(Color.accentColor.opacity(0.25))
                path.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            } else {
                let band = edgeBand(r, lid: lid)
                Rectangle().fill(Color.accentColor.opacity(0.3)).frame(width: band.width, height: band.height).offset(x: band.minX, y: band.minY)
            }
            ForEach(Array(taps.enumerated()), id: \.offset) { _, ti in
                let h = (p - ti) / 0.22
                if h > 0, h < 1 {
                    let rad = 6 + h * m.lidWidth * 0.09
                    Ellipse().stroke(Color.accentColor.opacity(0.8 * (1 - h)), lineWidth: 2)
                        .frame(width: 2 * rad, height: (kind == .base ? 0.45 : 1) * 2 * rad)
                        .position(contact)
                }
            }
            Image(systemName: "hand.point.up.fill")
                .font(.system(size: size))
                .foregroundStyle(.white, .white)
                .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
                .rotationEffect(.degrees(angle))
                .position(x: contact.x - dir.dx * back, y: contact.y - dir.dy * back)
                .opacity(eased > 0.97 ? 1 - (eased - 0.97) / 0.03 : 1)
        }
        .frame(width: m.size.width, height: m.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func edgeBand(_ r: TapRegion, lid: CGRect) -> CGRect {
        let t = lid.width * 0.03
        switch r {
        case .topEdge: return CGRect(x: lid.minX + t * 2, y: lid.minY, width: lid.width - 4 * t, height: t)
        case .leftEdge: return CGRect(x: lid.minX, y: lid.minY + t * 2, width: t, height: lid.height - 3 * t)
        default: return CGRect(x: lid.maxX - t, y: lid.minY + t * 2, width: t, height: lid.height - 3 * t)
        }
    }
}

/// Live practice: every tap gets a verdict and a strength reading. No zones, no calibration needed.
struct TapPracticePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Practice", systemImage: "target").font(.title3.bold())
                Spacer()
                Toggle("Sounds", isOn: model.binding(\.calibrationSounds)).toggleStyle(.switch).controlSize(.small)
                Button(model.practicing ? "Stop" : "Start practising") { model.setPracticing(!model.practicing) }
                    .glassButton(prominent: !model.practicing)
                    .disabled(model.sensorState != .running || model.isCalibrating)
            }
            if model.practicing {
                let last = model.practice.last
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: last == nil ? "hand.tap" : last!.feedback.kind == .good ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(last == nil ? Color.accentColor : last!.feedback.kind == .good ? .green : .orange)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(last?.feedback.title ?? "Tap the top edge of the display").font(.headline)
                        Text(last?.feedback.detail ?? "Any spot along the top edge works for practice.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .id(last?.id)
                    Spacer()
                }
                StrengthGauge(value: last.map { TapCoach.gaugePosition(peakGyro: $0.strength) })
                HStack(spacing: 6) {
                    ForEach(model.practice.suffix(12)) { r in
                        Circle().fill(r.feedback.kind == .good ? Color.green : Color.orange).frame(width: 10, height: 10)
                    }
                    Spacer()
                    if model.practiceStreak >= 3 {
                        Label("You've got it — \(model.practiceStreak) good taps in a row", systemImage: "star.fill")
                            .font(.callout.bold()).foregroundStyle(.green)
                    } else {
                        Text("Aim for 3 good taps in a row").font(.callout).foregroundStyle(.secondary)
                    }
                }
            } else if model.sensorState != .running {
                Text("Practice needs the motion sensor (see the banner above).").font(.callout).foregroundStyle(.orange)
            } else {
                Text("Try a few taps and LapTap tells you after each one whether it was a good tap, and if it was too soft, too hard or too slow.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .glassCard(cornerRadius: 22)
        .onDisappear { model.setPracticing(false) }
        .animation(.snappy, value: model.practice.last?.id)
    }
}

/// Soft … ideal … too hard, with a marker for the last tap.
struct StrengthGauge: View {
    let value: Double?
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                let ideal = TapCoach.idealGauge
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [.orange.opacity(0.5), .green.opacity(0.6), .green.opacity(0.6), .red.opacity(0.5)],
                                                  startPoint: .leading, endPoint: .trailing))
                    Capsule().strokeBorder(.green, lineWidth: 2)
                        .frame(width: g.size.width * (ideal.upperBound - ideal.lowerBound))
                        .offset(x: g.size.width * ideal.lowerBound)
                    if let v = value {
                        Circle().fill(.white).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.6), lineWidth: 2))
                            .shadow(radius: 2)
                            .offset(x: g.size.width * v - 8)
                    }
                }
            }
            .frame(height: 14)
            HStack {
                Text("Too soft"); Spacer(); Text("Just right"); Spacer(); Text("Too hard")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel(value.map { v in TapCoach.idealGauge.contains(v) ? "Last tap strength just right" : v < TapCoach.idealGauge.lowerBound ? "Last tap too soft" : "Last tap too hard" } ?? "No tap yet")
    }
}
