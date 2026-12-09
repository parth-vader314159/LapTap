import LidSenseCore
import SwiftUI

/// Tap regions and what each tap does: the main settings page ("Taps & Actions").
struct GesturesView: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        let g = profile.gestures
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 8) {
                    MacBookView(grid: .regions, zones: profile.displayZones, flash: model.flash, showDeck: true)
                        .frame(maxWidth: 400)
                    if model.testMode { GestureTestResult() }
                }
                GestureOptionsCard(profile: profile)
                    .frame(minWidth: 280, maxWidth: .infinity)
            }
            if !g.isReady {
                RegionCalibrationPrompt(missing: g.uncalibratedRegions, full: g.calibration == nil)
            }
            if g.calibration != nil { KnockCard(calibration: g.calibration!) }
            ForEach(TapRegion.displayOrder) { r in
                RegionCard(region: r, settings: g)
            }
            if g.lidNudge {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach([LidGesture.lidBack, .lidForward]) { gesture in
                        if gesture == .lidForward { Divider().padding(.leading, 52) }
                        GestureRow(gesture: gesture, setting: g.setting(for: gesture), label: gesture.title)
                    }
                }
                .padding(.vertical, 6)
                .glassCard()
            }
        }
    }
}

/// One region: on/off, and a row per tap count.
private struct RegionCard: View {
    @Environment(AppModel.self) private var model
    let region: TapRegion
    let settings: GestureSettings

    /// Base regions wait for more taps only when a double or triple tap has an action.
    private var baseSubtitle: String {
        let n = settings.taps(for: region), listened = settings.listenedTaps(for: region)
        if n == 1 { return "On the base · single taps · acts at once" }
        if listened == 1 { return "On the base · no double-tap action, so a tap acts at once" }
        return "On the base · up to \(listened) taps · waits a moment for more"
    }

    var body: some View {
        let on = settings.regions.contains(region)
        let canTurnOff = settings.regions.count > GestureSettings.minimumRegions
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: region.symbol).font(.title3).foregroundStyle(Color.accentColor).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(region.title).font(.headline)
                    Text(region.isLid ? "On the display's frame · single taps · acts at once" : baseSubtitle)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if on, settings.calibration != nil, settings.uncalibratedRegions.contains(region) {
                    Button("Teach") { model.startRegionCalibration([region]); WindowRouter.shared.show(.calibration) }
                        .glassButton()
                        .disabled(model.sensorState != .running || model.isCalibrating)
                }
                Toggle("Use", isOn: Binding(get: { on }, set: { model.setRegion(region, on: $0) }))
                    .toggleStyle(.switch).labelsHidden()
                    .disabled(on && !canTurnOff || model.isCalibrating)
                    .help(on && !canTurnOff ? "At least two places are needed, so LapTap has something to tell apart." : "")
                    .accessibilityLabel("Use \(region.title)")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if on, region.allowsMultiTap {
                Divider().padding(.leading, 52)
                Toggle(isOn: Binding(get: { settings.takesMultiTap(region) },
                                     set: { v in model.updateGestures { g in if v { g.multiTapRegions.insert(region) } else { g.multiTapRegions.remove(region) } } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Double & triple taps")
                        Text(settings.takesMultiTap(region) ? "Knock… knock, about 3 a second. A single tap waits a moment for more." : "Off: every tap here acts at once.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .padding(.leading, 52).padding(.trailing, 14).padding(.vertical, 8)
                .accessibilityLabel("Double and triple taps on \(region.title)")
            }
            if on {
                ForEach(settings.gestures(for: region)) { gesture in
                    Divider().padding(.leading, 52)
                    GestureRow(gesture: gesture, setting: settings.setting(for: gesture), label: gesture.countTitle)
                }
            }
        }
        .padding(.vertical, 4)
        .glassCard()
        .opacity(on ? 1 : 0.7)
    }
}

/// Teach LapTap what a knock on the desk feels like, so it isn't read as a tap.
private struct KnockCard: View {
    @Environment(AppModel.self) private var model
    let calibration: Calibration

    var body: some View {
        let taught = calibration.knocks.count >= Calibration.knocksNeeded
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.slash").font(.title3).foregroundStyle(Color.accentColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ignore knocks on the desk").font(.headline)
                if let k = model.knockTeaching {
                    Text("Knock or tap on the desk around your Mac — near each side and in front, some soft, some firm. Don't touch the Mac.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: Double(k.windows.count), total: Double(k.target)) {
                        Text("\(k.windows.count) of \(k.target) knocks").font(.caption).monospacedDigit()
                    }
                    .frame(maxWidth: 320)
                } else {
                    Text(taught
                         ? "LapTap knows \(calibration.knocks.count) knocks on this surface and ignores taps that feel like them. Teach more if knocks still get through."
                         : "Taps on a desk next to your Mac can feel like taps on its base. Knock on the desk \(AppModel.KnockTeaching(profileID: UUID()).target) times so LapTap learns the difference. Do this where you use this profile.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if model.knockTeaching != nil {
                Button("Cancel") { model.cancelKnockTeaching() }.glassButton()
            } else {
                if taught { Button("Forget") { model.forgetKnocks() }.glassButton() }
                Button(taught ? "Teach More" : "Teach Knocks") { model.startKnockTeaching() }
                    .glassButton()
                    .disabled(model.sensorState != .running || model.isCalibrating)
            }
        }
        .padding(14)
        .glassCard()
    }
}

private struct GestureOptionsCard: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        let g = profile.gestures
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Taps on the base").font(.headline)
                Text("Each palm rest and the strip above the keys has its own Double & triple taps switch below. With it on, LapTap waits 0.6 s after a tap there to see if another follows; with it off, a tap acts at once. The display edges always take single taps — the lid is still wobbling when a second tap would land.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle(isOn: Binding(get: { g.lidNudge }, set: { v in model.updateGestures { $0.lidNudge = v } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lid nudge").font(.headline)
                    Text("Tip the lid back or forward a few degrees and return it within a second\(model.hardware.hasLidAngle ? "." : " — no lid-angle sensor on this Mac.")")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .disabled(!model.hardware.hasLidAngle)
            HStack {
                TestToggle()
                if g.isReady {
                    Button("Teach Again") { model.startRegionCalibration(); WindowRouter.shared.show(.calibration) }
                        .disabled(model.sensorState != .running || model.isCalibrating)
                }
            }
            .glassButton()
        }
        .padding(16)
        .glassCard()
    }
}

struct RegionCalibrationPrompt: View {
    @Environment(AppModel.self) private var model
    let missing: [TapRegion]
    var full = true

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.tap").font(.system(size: 26)).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(full ? "Teach LapTap your taps" : "Teach the new places").font(.headline)
                Text("\(GestureSettings.calibrationTapsPerRegion) taps on each of \(missing.count == 1 ? "1 place" : "\(missing.count) places") — about \(max(10, missing.count * 8)) seconds.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Start") {
                model.startRegionCalibration(full ? nil : missing)
                WindowRouter.shared.show(.calibration)
            }
            .glassButton(prominent: true)
            .disabled(model.sensorState != .running || model.isCalibrating)
        }
        .padding(16)
        .glassCard(tint: Color.accentColor.opacity(0.1))
    }
}

struct GestureRow: View {
    @Environment(AppModel.self) private var model
    let gesture: LidGesture
    let setting: ZoneSettings
    var label: String? = nil
    @State private var editing = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: gesture.symbol).font(.body).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(label ?? gesture.title).font(.body.weight(.medium))
                Text(gesture.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                editing = true
            } label: {
                Label(setting.action.title, systemImage: setting.action.symbol).lineLimit(1)
            }
            .glassButton()
            .popover(isPresented: $editing, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(gesture.title).font(.headline)
                    ActionEditor(action: Binding(get: { setting.action }, set: { a in
                        model.updateGestures { var s = $0.setting(for: gesture); s.action = a; $0.set(s, for: gesture) }
                    }))
                    Button("Try It") { model.perform(setting.action) }.disabled(setting.action == .none || !setting.action.isComplete)
                }
                .padding(16)
                .frame(width: 360)
            }
            Toggle("On", isOn: Binding(get: { setting.enabled }, set: { on in
                model.updateGestures { var s = $0.setting(for: gesture); s.enabled = on; $0.set(s, for: gesture) }
            }))
            .toggleStyle(.switch).labelsHidden()
            .accessibilityLabel("\(gesture.title) on")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .opacity(setting.enabled ? 1 : 0.55)
    }
}

struct GestureTestResult: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Group {
            if let g = model.lastGesture {
                Label(g.gesture.title, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    .id(g.date)
            } else if let o = model.lastTest, case .rejected(let r, _) = o.result {
                Label("Ignored: \(r.rawValue)", systemImage: "minus.circle").foregroundStyle(.orange)
            } else {
                Text("Testing: try a tap. Actions are paused.").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}
