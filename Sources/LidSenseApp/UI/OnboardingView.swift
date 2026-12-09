import LidSenseCore
import LidSenseSensors
import SwiftUI

/// First-run setup: welcome → how it works → hardware → permission → sensor check → layout →
/// calibration → actions → try it → done. Every step is live; nothing is a mock-up.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step: Step

    init(initialStep: Step = .welcome) { _step = State(initialValue: initialStep) }

    enum Step: Int, CaseIterable {
        case welcome, howItWorks, hardware, permission, sensor, layout, tapGuide, calibrate, actions, test, done
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule().fill(s.rawValue <= step.rawValue ? Color.accentColor : Color.primary.opacity(0.12)).frame(height: 4)
                }
            }
            .padding(.horizontal, 28).padding(.top, 18)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")

            ScrollView {
                content
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity)
            }

            Divider()
            HStack {
                if step != .welcome && step != .done {
                    Button("Back") { go(-1) }.disabled(model.isCalibrating).glassButton()
                }
                Spacer()
                if let skip = skipTitle { Button(skip) { go(1) }.glassButton() }
                Button(nextTitle) { next() }
                    .glassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canContinue)
            }
            .padding(16)
        }
        .background(AppBackdrop())
        .onChange(of: step) { _, s in model.setTestMode(s == .test) }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: Welcome()
        case .howItWorks: HowItWorks()
        case .hardware: HardwareStep()
        case .permission: PermissionStep()
        case .sensor: SensorStep()
        case .layout: LayoutStep()
        case .tapGuide: TapGuideStep()
        case .calibrate: CalibrateStep()
        case .actions: ActionsStep()
        case .test: TestStep()
        case .done: DoneStep()
        }
    }

    private var canContinue: Bool {
        switch step {
        case .hardware: model.hardware.isSupported
        case .permission: model.hasInputMonitoring
        case .sensor: model.sensorState == .running
        case .calibrate: !model.isCalibrating && (model.activeProfile?.isReady ?? false)
        default: true
        }
    }

    private var nextTitle: String {
        switch step {
        case .welcome: "Get Started"
        case .done: "Start Using LapTap"
        default: "Continue"
        }
    }

    private var skipTitle: String? {
        step == .test || step == .tapGuide ? "Skip" : nil
    }

    private func next() {
        if step == .done {
            model.completeOnboarding()
            WindowRouter.shared.section = .overview
            return
        }
        if step == .calibrate { model.dismissCalibrationSummary() }
        go(1)
    }

    private func go(_ d: Int) {
        var target = step.rawValue + d
        // Skip the permission step when it's already granted.
        if Step(rawValue: target) == .permission && model.hasInputMonitoring { target += d }
        if let s = Step(rawValue: target) { step = s }
    }
}

private struct StepHeader: View {
    let symbol: String, title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(Color.accentColor)
            Text(title).font(.largeTitle.bold())
            Text(text).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 8)
    }
}

private struct Welcome: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            StepHeader(symbol: "hand.tap.fill", title: "Welcome to LapTap",
                       text: "Tap the edge of your MacBook's display to play music, switch desktops, open apps and more.")
            MacBookView(grid: .twoByTwo, zones: Profile.defaultZones(for: .twoByTwo)).frame(width: 420)
            Text("Everything runs on this Mac. No account, no internet connection, nothing is recorded or sent.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct HowItWorks: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(symbol: "gyroscope", title: "How it works",
                       text: "Recent MacBooks have a motion sensor inside. A light tap on the display makes the Mac rock very slightly on its hinge.")
            Label("LapTap notices that rocking and works out which part of the display you tapped.", systemImage: "1.circle.fill")
            Label("It ignores typing, clicks, bumps and moving the Mac — they move it differently.", systemImage: "2.circle.fill")
            Label("You teach it your taps once, in about a minute.", systemImage: "3.circle.fill")
            Label("Each zone runs the action you choose.", systemImage: "4.circle.fill")
        }
        .font(.title3)
    }
}

private struct HardwareStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let hw = model.hardware
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: hw.isSupported ? "checkmark.circle.fill" : "xmark.octagon.fill",
                       title: hw.isSupported ? "This Mac is supported" : "This Mac isn't supported", text: hw.explanation)
            LabeledContent("Model", value: hw.model)
            LabeledContent("Motion sensor", value: hw.isSupported ? "Found" : "Not found")
            LabeledContent("Lid angle sensor", value: hw.hasLidAngle ? "Found" : "Not found (lid-movement filtering is off)")
        }
    }
}

private struct PermissionStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "lock.shield", title: "One permission",
                       text: "macOS treats the motion sensor like a keyboard or mouse, so reading it needs Input Monitoring.")
            Card {
                Label("LapTap reads motion only. It uses the moment you press a key or click — never which key — to ignore typing.", systemImage: "eye.slash")
                Label("You can turn it off at any time in System Settings.", systemImage: "switch.2")
            }
            if model.hasInputMonitoring {
                Label("Input Monitoring is allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
            } else {
                HStack {
                    Button("Allow Input Monitoring…") { model.requestInputMonitoring() }.glassButton(prominent: true)
                    Button("Open System Settings") { model.openSettings(Permissions.inputMonitoringSettingsURL) }
                }
                Text("If nothing appears, open System Settings › Privacy & Security › Input Monitoring and switch on LapTap. macOS may ask you to reopen the app; this window continues automatically once it's allowed.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Some actions (switching desktops, media keys, keyboard shortcuts) will also need Accessibility. You'll be asked only if you choose one of them.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SensorStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "waveform.path.ecg", title: "Checking the sensor",
                       text: "Give the display edge a light tap — you should see a spike.")
            WaveformView(pipeline: model.pipeline, height: 120)
            switch model.sensorState {
            case .running:
                Label("The motion sensor is working", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.headline)
            case .permissionDenied:
                Label("Still blocked — check Input Monitoring in System Settings, then reopen LapTap if needed.", systemImage: "lock.fill").foregroundStyle(.orange)
                Button("Open System Settings") { model.openSettings(Permissions.inputMonitoringSettingsURL) }
            case .unsupported(let why):
                Label(why, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
            default:
                HStack { ProgressView().controlSize(.small); Text("Starting the sensor…") }
                Button("Retry") { model.pipeline.reopenSensor() }
            }
        }
    }
}

private struct LayoutStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "square.grid.2x2", title: "Where and how",
                       text: "Pick where you'll mostly use your Mac and where you want to tap. You can change this later.")
            Picker("Place", selection: Binding(get: { model.settings.activeProfileID ?? UUID() }, set: { model.activate($0) })) {
                ForEach(model.profiles) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
            }
            .pickerStyle(.radioGroup)
            if let p = model.activeProfile {
                Text("Where do you want to tap?").font(.headline)
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(TapRegion.displayOrder) { r in
                            Toggle(isOn: Binding(get: { p.gestures.regions.contains(r) }, set: { model.setRegion(r, on: $0) })) {
                                Text(r.title + (r.isLid ? " of the display" : "")).fixedSize()
                            }
                        }
                        Toggle("Double & triple taps on the base", isOn: Binding(get: { !p.gestures.multiTapRegions.isEmpty },
                                                                                 set: { v in model.updateGestures { $0.multiTapRegions = v ? GestureSettings().multiTapRegions : [] } }))
                            .toggleStyle(.switch).padding(.top, 6)
                        Text("Display edges take single taps. You can switch double and triple taps for each place on the base later.")
                            .font(.caption).foregroundStyle(.secondary).frame(width: 300, alignment: .leading)
                    }
                    MacBookView(grid: .regions, zones: p.displayZones, compact: true, showDeck: true).frame(width: 300)
                }
            }
        }
    }
}

private struct TapGuideStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "hand.tap", title: "The perfect tap",
                       text: "A quick flick on the edge of the display — not a press. Try a few below; LapTap tells you how each one went.")
            TapGuideContent(compact: true)
        }
    }
}

private struct CalibrateStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let report = model.calibrationSummary, let p = model.activeProfile {
                CalibrationSummary(report: report, profile: p, grid: model.calibrationSummaryGrid, onDone: {})
            } else if model.isCalibrating {
                CalibrationRunner()
            } else if let p = model.activeProfile, p.style == .gestures {
                GestureCalibrationIntro(profile: p)
            } else if let p = model.activeProfile {
                if p.isCalibrated {
                    Label("\(p.name) is calibrated", systemImage: "checkmark.seal.fill").font(.title2.bold()).foregroundStyle(.green)
                    Button("Calibrate Again") { model.startCalibration() }
                } else {
                    CalibrationIntro(profile: p)
                }
            }
        }
    }
}

private struct ActionsStep: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Int? = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "bolt.fill", title: model.activeProfile?.style == .gestures ? "Choose what each tap does" : "Choose what each zone does",
                       text: model.activeProfile?.style == .gestures ? "Click an action to change it. These are suggestions — change anything." : "Click a zone, then pick an action. These are suggestions — change anything.")
            if let p = model.activeProfile, p.style == .gestures {
                ScrollView { GesturesView(profile: p) }.frame(maxHeight: 420)
            } else if let p = model.activeProfile {
                HStack(alignment: .top, spacing: 18) {
                    MacBookView(grid: p.grid, zones: p.zones, selected: selected) { selected = $0 }.frame(width: 300)
                    if let z = selected, z < p.zones.count {
                        VStack(alignment: .leading) {
                            Text(p.grid.name(of: z)).font(.headline)
                            ActionEditor(action: Binding(get: { model.activeProfile?.zones[safe: z]?.action ?? .none },
                                                         set: { a in model.updateActiveProfile { if $0.zones.indices.contains(z) { $0.zones[z].action = a } } }))
                        }
                    }
                }
                if !model.zonesNeedingAccessibility.isEmpty {
                    Banner(symbol: "hand.raised.fill", color: .orange, title: "Accessibility needed for some of these",
                           text: "Desktop switching, media keys and keyboard shortcuts press keys for you, which needs Accessibility. Volume and mute work without it.") {
                        Button("Allow…") { model.requestAccessibility() }
                        Button("Open System Settings") { model.openSettings(Permissions.accessibilitySettingsURL) }
                    }
                }
            }
        }
    }
}

private struct TestStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "hand.tap", title: "Try it",
                       text: model.activeProfile?.style == .gestures ? "Try each place. LapTap names the tap it recognised. Actions are paused while you test." : "Tap each zone. It lights up green when recognised. Actions are paused while you test.")
            if let p = model.activeProfile, p.style == .gestures {
                MacBookView(grid: p.displayGrid, zones: p.displayZones, flash: model.flash, showDeck: false).frame(width: 380)
                GestureTestResult()
            } else if let p = model.activeProfile {
                MacBookView(grid: p.grid, zones: p.zones, flash: model.flash).frame(width: 380)
                TestResult(grid: p.grid)
            }
            Text("Try typing too — it should be ignored.").foregroundStyle(.secondary)
        }
    }
}

private struct DoneStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "checkmark.seal.fill", title: "You're all set",
                       text: "LapTap lives in the menu bar. Click its hand icon to pause, switch profile or open settings.")
            Label("Add a profile for your lap or sofa — taps feel different there.", systemImage: "person.2")
            Label("If two places get mixed up, teach them again or switch one off in Taps & Actions.", systemImage: "scope")
            Label("Open at Login is in General settings.", systemImage: "power")
        }
    }
}
