import LidSenseCore
import LidSenseSensors
import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @State private var router = WindowRouter.shared

    var body: some View {
        Group {
            if !model.settings.hasCompletedOnboarding {
                OnboardingView()
            } else {
                NavigationSplitView {
                    List(selection: $router.section) {
                        Section("LapTap") {
                            ForEach([Pane.overview, .tapGuide, .calibration, .zones, .profiles, .activity]) { s in
                                Label(s.title, systemImage: s.symbol).tag(s)
                            }
                        }
                        Section("Settings") {
                            ForEach([Pane.settings, .advanced, .diagnostics]) { s in
                                Label(s.title, systemImage: s.symbol).tag(s)
                            }
                        }
                    }
                    .navigationSplitViewColumnWidth(min: 190, ideal: 200)
                } detail: {
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .navigationTitle(router.section.title)
                }
            }
        }
        .alert("LapTap", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
    }

    @ViewBuilder private var detail: some View {
        switch router.section {
        case .overview: OverviewView()
        case .tapGuide: TapGuideView()
        case .zones: ZonesView()
        case .calibration: CalibrationView()
        case .profiles: ProfilesView()
        case .activity: ActivityView()
        case .settings: GeneralSettingsView()
        case .advanced: AdvancedSettingsView()
        case .diagnostics: DiagnosticsView()
        }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PermissionBanners()
                if let p = model.activeProfile {
                    HStack(alignment: .center, spacing: 12) {
                        StatusPill(text: model.statusLine.text, ok: model.statusLine.ok)
                        Spacer()
                        Picker("Profile", selection: Binding(get: { model.settings.activeProfileID ?? p.id }, set: { model.activate($0) })) {
                            ForEach(model.profiles) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                        }
                        .labelsHidden().fixedSize()
                        Toggle("Tap detection", isOn: model.binding(\.detectionEnabled))
                            .toggleStyle(.switch)
                            .disabled(!p.isReady || model.isCalibrating)
                    }
                    MacBookView(grid: p.displayGrid, zones: p.displayZones, flash: model.flash) { _ in WindowRouter.shared.show(.zones) }
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity)
                    NextStepCard(profile: p)
                    HStack(alignment: .top, spacing: 12) {
                        if p.style == .gestures {
                            Tile(symbol: "hand.tap.fill", title: "Taps",
                                 value: "\(p.gestures.activeRegions.count) places · \(p.gestures.activeRegions.filter { p.gestures.takesMultiTap($0) }.count) with double & triple taps",
                                 detail: "\(p.gestures.gestures.filter { p.gestures.setting(for: $0).enabled }.count) active\(p.gestures.lidNudge ? " · lid nudge" : "")") {
                                WindowRouter.shared.show(.zones)
                            }
                            Tile(symbol: "scope", title: "Calibration",
                                 value: p.gestures.isReady ? "\(Int(((p.gestures.calibration?.report?.overall ?? 0) * 100).rounded()))% consistent" : "Not yet",
                                 detail: p.gestures.isReady ? "\(p.gestures.calibration?.samples.count ?? 0) taps" : "\(GestureSettings.calibrationTapsPerRegion) taps per place") {
                                WindowRouter.shared.show(.calibration)
                            }
                        } else {
                            Tile(symbol: "square.grid.2x2", title: "Zones", value: "\(p.grid.lidOnly.title)\(p.grid.hasBodyZones ? " + palm rests" : "")",
                                 detail: "\(p.zones.filter(\.enabled).count) active") { WindowRouter.shared.show(.zones) }
                            Tile(symbol: "scope", title: "Calibration",
                                 value: p.isCalibrated ? "\(Int(((p.calibration?.report?.overall ?? 0) * 100).rounded()))% consistent" : "Not yet",
                                 detail: p.isCalibrated ? "\(p.calibration?.report?.sampleCount ?? 0) taps · \(p.calibration?.learned.count ?? 0) learned" : "About a minute") {
                                WindowRouter.shared.show(.calibration)
                            }
                        }
                        Tile(symbol: "hand.tap", title: p.style == .gestures ? "Last tap" : "Last tap",
                             value: p.style == .gestures ? (model.lastGesture?.gesture.title ?? "None yet") : (model.recent.first.map { lastTitle($0, grid: p.grid) } ?? "None yet"),
                             detail: model.recent.first?.date.formatted(date: .omitted, time: .shortened) ?? "Flick the display edge") {
                            WindowRouter.shared.show(.activity)
                        }
                    }
                    .glassGroup()
                }
            }
            .padding(24)
        }
        .background(AppBackdrop())
    }

    private func lastTitle(_ o: TapOutcome, grid: ZoneGrid) -> String {
        switch o.result {
        case .accepted(let z, _): grid.name(of: z)
        case .rejected: "Ignored"
        case .calibration: "Calibration"
        }
    }
}

/// The one thing to do next, so a new user always knows where they are.
private struct NextStepCard: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        let step = next
        HStack(spacing: 14) {
            Image(systemName: step.symbol).font(.system(size: 28)).foregroundStyle(step.done ? Color.green : Color.accentColor)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(.headline)
                Text(step.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let button = step.button {
                Button(button) { step.action() }.glassButton(prominent: !step.done).controlSize(.large)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22, tint: step.done ? Color.green.opacity(0.08) : Color.accentColor.opacity(0.1))
    }

    private struct Step {
        var symbol: String, title: String, text: String, button: String?, done = false
        var action: () -> Void = {}
    }

    private var next: Step {
        if !model.hasInputMonitoring && model.hardware.isSupported {
            return Step(symbol: "lock", title: "Allow access to the motion sensor",
                        text: "macOS asks for Input Monitoring before an app can read the motion sensor.", button: "Allow…") { model.requestInputMonitoring() }
        }
        if profile.style == .gestures {
            if !profile.gestures.isReady {
                return Step(symbol: "hand.tap", title: "Teach LapTap your taps",
                            text: "\(GestureSettings.calibrationTapsPerRegion) taps on each place you use — about \(profile.gestures.activeRegions.count * 8) seconds.",
                            button: "Start") { model.startRegionCalibration(); WindowRouter.shared.show(.calibration) }
            }
            if !model.settings.detectionEnabled {
                return Step(symbol: "pause.circle", title: "Tap detection is off", text: "Turn it on to use your taps.", button: "Turn On") {
                    model.updateSettings { $0.detectionEnabled = true }
                }
            }
            let g = profile.gestures
            return Step(symbol: "checkmark.seal.fill", title: "Ready",
                        text: "Tap an edge of the display once" + (g.usesBody ? ", or the base\(g.activeRegions.contains { g.takesMultiTap($0) } ? " — once, or knock… knock for more" : "")" : "") + (g.lidNudge ? ". Or nudge the lid." : "."),
                        button: "Test Taps", done: true) { model.setTestMode(true); WindowRouter.shared.show(.zones) }
        }
        if !profile.isCalibrated {
            return Step(symbol: "scope", title: "Calibrate your taps",
                        text: "Five taps on each zone — about a minute. New to it? Start with How to Tap.", button: "Calibrate") { WindowRouter.shared.show(.calibration) }
        }
        if !profile.uncalibratedZones.isEmpty {
            return Step(symbol: "hand.raised.fingers.spread", title: "Calibrate the palm rests",
                        text: "The palm-rest zones are on but haven't been taught yet.", button: "Calibrate") {
                model.startCalibration(zones: profile.uncalibratedZones); WindowRouter.shared.show(.calibration)
            }
        }
        if let r = profile.calibration?.report, !r.weakZones.isEmpty {
            return Step(symbol: "exclamationmark.triangle", title: "Some zones are unreliable",
                        text: "\(r.weakZones.map { profile.grid.name(of: $0) }.joined(separator: ", ")) are often confused. A quick recalibration of those zones usually fixes it.",
                        button: "Review") { WindowRouter.shared.show(.calibration) }
        }
        if !model.settings.detectionEnabled {
            return Step(symbol: "pause.circle", title: "Tap detection is off", text: "Turn it on to use your taps.", button: "Turn On") {
                model.updateSettings { $0.detectionEnabled = true }
            }
        }
        return Step(symbol: "checkmark.seal.fill", title: "Ready", text: "Flick the edge of the display by a zone to run its action. Try Test Taps to check zones without running actions.",
                    button: "Test Taps", done: true) { model.setTestMode(true); WindowRouter.shared.show(.zones) }
    }
}

private struct Tile: View {
    let symbol: String, title: String, value: String, detail: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 18, interactive: true)
    }
}

struct StatusPill: View {
    let text: String, ok: Bool
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 9, height: 9)
            Text(text).font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassChip()
        .accessibilityElement(children: .combine)
    }
}

struct PermissionBanners: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 10) {
            if case .unsupported(let why) = model.sensorState {
                Banner(symbol: "xmark.octagon.fill", color: .red, title: "This Mac can't be used with LapTap", text: why)
            }
            if model.sensorState == .permissionDenied || (!model.hasInputMonitoring && model.hardware.isSupported) {
                Banner(symbol: "lock.fill", color: .orange, title: "Input Monitoring is needed",
                       text: "macOS treats the motion sensor like an input device, so reading it needs this permission. LapTap only measures motion; it never records what you type.") {
                    Button("Allow…") { model.requestInputMonitoring() }
                    Button("Open System Settings") { model.openSettings(Permissions.inputMonitoringSettingsURL) }
                }
            }
            if !model.zonesNeedingAccessibility.isEmpty {
                Banner(symbol: "hand.raised.fill", color: .orange, title: "Some actions need Accessibility",
                       text: "Switching desktops, media keys and keyboard shortcuts work by pressing keys for you, which macOS only allows with Accessibility access. Volume and mute work without it.") {
                    Button("Allow…") { model.requestAccessibility() }
                    Button("Open System Settings") { model.openSettings(Permissions.accessibilitySettingsURL) }
                }
            }
            if model.pendingResume != nil && !model.isCalibrating {
                Banner(symbol: "arrow.clockwise", color: .blue, title: "Calibration was interrupted",
                       text: "Pick up where you left off, or discard it.") {
                    Button("Resume") { model.resumePendingCalibration(); WindowRouter.shared.show(.calibration) }
                    Button("Discard") { model.discardPendingCalibration() }
                }
            }
            if case .stalled = model.sensorState {
                Banner(symbol: "exclamationmark.triangle.fill", color: .orange, title: "The motion sensor stopped responding",
                       text: "LapTap is reconnecting automatically. This can happen briefly after waking from sleep.") {
                    Button("Reconnect Now") { model.pipeline.reopenSensor() }
                }
            }
        }
    }
}

struct Banner<Buttons: View>: View {
    let symbol: String, color: Color, title: String, text: String
    @ViewBuilder var buttons: Buttons
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(color).font(.title2)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack { buttons }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glassCard(cornerRadius: 18, tint: color.opacity(0.12))
    }
}

extension Banner where Buttons == EmptyView {
    init(symbol: String, color: Color, title: String, text: String) {
        self.init(symbol: symbol, color: color, title: title, text: text) { EmptyView() }
    }
}

// MARK: - Activity

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Everything LapTap noticed recently and what it decided. Ignored events are normal — this is how typing, bumps and moving the Mac are kept from triggering actions.")
                .font(.callout).foregroundStyle(.secondary).padding(20)
            if model.recent.isEmpty {
                ContentUnavailableView("No taps yet", systemImage: "hand.tap", description: Text("Tap the edge of the display."))
            } else {
                List(model.recent) { o in OutcomeRow(outcome: o, grid: model.activeProfile?.displayGrid ?? .twoByTwo, detailed: true) }
            }
        }
    }
}

struct OutcomeRow: View {
    let outcome: TapOutcome
    let grid: ZoneGrid
    var detailed = false
    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if detailed {
                    Text(String(format: "Strength %.1f°/s · twist/bump ratio %.0f · %.0f Hz · decided in %.0f ms",
                                outcome.measures.peakGyro, outcome.measures.torqueRatio, outcome.measures.effectiveFrequency,
                                outcome.latency * 1000))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
            Text(outcome.date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }
    private var title: String {
        switch outcome.result {
        case .accepted(let z, let c):
            outcome.followUp ? "Follow-up tap (counted towards a double or triple tap)"
                : grid.count <= 1 ? "Tap" : "\(grid.name(of: z)) — \(Int(c * 100))% sure"
        case .rejected(let r, let g): g.map { "Ignored: \(r.rawValue) (looked like \(grid.name(of: $0).lowercased()))" } ?? "Ignored: \(r.rawValue)"
        case .calibration: "Calibration tap"
        }
    }
    private var icon: String {
        switch outcome.result {
        case .accepted: "checkmark.circle.fill"
        case .rejected: "minus.circle"
        case .calibration: "scope"
        }
    }
    private var color: Color {
        switch outcome.result {
        case .accepted: .green
        case .rejected: .secondary
        case .calibration: .accentColor
        }
    }
}
