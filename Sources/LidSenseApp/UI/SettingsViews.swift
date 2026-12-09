import LidSenseCore
import LidSenseSensors
import SwiftUI

struct GeneralSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                Toggle("Tap detection", isOn: model.binding(\.detectionEnabled))
                Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            }
            if let sens = model.profileBinding(\.sensitivity), let p = model.activeProfile {
                Section("Sensitivity — \(p.name)") {
                    Explained(text: "How light a tap can be. Higher catches gentler taps but may react to a bump now and then; lower needs firmer taps. Each profile has its own.") {
                        HStack {
                            Text("Firm taps").font(.caption)
                            Slider(value: sens, in: 0...1)
                            Text("Light taps").font(.caption)
                        }
                    }
                }
            }
            Section("Responsiveness") {
                Explained(text: "Fast acts 40 ms after a clear tap and takes up to 80 ms to double-check a borderline one. Careful always waits 170 ms, which is better at ignoring the Mac being picked up or moved.") {
                    Picker("Decide", selection: model.binding(\.advanced.responsiveness)) {
                        ForEach(Responsiveness.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section("Ignore taps") {
                Explained(text: "Typing and clicking shake the Mac too. Events within a moment of a key press or click are ignored.") {
                    Toggle("While typing or clicking", isOn: model.binding(\.advanced.ignoreWhileTyping))
                }
                Explained(text: "Opening or closing the lid isn't a tap.") {
                    Toggle("While the lid is moving", isOn: model.binding(\.advanced.ignoreWhileLidMoves))
                }
            }
            Section("Feedback") {
                Toggle("Show a confirmation on screen", isOn: model.binding(\.showTapFeedback))
                Toggle("Play a sound", isOn: model.binding(\.soundFeedback))
            }
            Section("Learning") {
                Explained(text: "LapTap keeps learning how you tap: taps it was sure about, and a tap it missed when you tap the same place again straight away, are added to your calibration (up to \(AdaptiveLearning.perZoneCap) per place, newest kept). A tap is only kept if your own calibration taps stay at least as recognisable. Everything stays on this Mac.") {
                    Toggle("Improve from everyday taps", isOn: model.binding(\.advanced.learnFromTaps))
                }
                HStack {
                    Text("\(model.learnedTapCount) taps learned for this profile").foregroundStyle(.secondary)
                    Spacer()
                    Button("Forget Learned Taps") { model.forgetLearnedTaps() }
                        .disabled(model.learnedTapCount == 0)
                }
            }
            Section("Setup") {
                Button("Run Setup Again…") { model.restartOnboarding() }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppBackdrop())
    }
}

struct AdvancedSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                Text("These control how LapTap decides. The defaults come from measurements on real taps and real typing; change them only if something specific goes wrong.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Zone decision") {
                slider("Minimum certainty", \.advanced.minConfidence, 0.4...0.95, format: { "\(Int($0 * 100))%" },
                       "How sure LapTap must be about the zone before acting. Higher means fewer wrong actions and more ignored taps.")
                slider("Familiarity limit", \.advanced.noveltyLimit, 1.0...5.0, format: { String(format: "%.1f×", $0) },
                       "How different from your calibration taps a tap may be. Lower ignores more unusual motion.")
            }
            Section("What counts as a tap") {
                slider("Minimum twist-to-bump ratio", \.advanced.validator.minTorqueRatio, 10...120, format: { String(format: "%.0f", $0) },
                       "A tap rocks the lid on its hinge (twist). Knocks on the desk or the case mostly shake it (bump). Real taps measured 61–196.")
                slider("Maximum twist-to-bump ratio", \.advanced.validator.maxTorqueRatio, 200...1000, format: { String(format: "%.0f", $0) },
                       "Rotation with almost no impact — adjusting the lid, lap sway — isn't a tap.")
                slider("Maximum vibration frequency", \.advanced.validator.maxEffectiveFrequency, 20...80, format: { String(format: "%.0f Hz", $0) },
                       "Taps rock the Mac slowly (under ~35 Hz). Typing and clicks buzz at 40–100 Hz.")
                slider("Stillness before a tap", \.advanced.validator.maxPreMotionRatio, 0.1...1.0, format: { "\(Int($0 * 100))%" },
                       "How much motion is allowed just before a tap. Lower ignores taps while the Mac is already moving.")
                slider("Moving-Mac limit", \.advanced.validator.maxSlowRotation, 0.5...10, format: { String(format: "%.1f°/s", $0) },
                       "Slow, sustained turning above this means the Mac is being carried or tilted.")
            }
            Section {
                Button("Restore Defaults") {
                    model.updateSettings { s in
                        let keep = (s.advanced.responsiveness, s.advanced.ignoreWhileTyping, s.advanced.ignoreWhileLidMoves, s.advanced.learnFromTaps)
                        s.advanced = AdvancedSettings()
                        (s.advanced.responsiveness, s.advanced.ignoreWhileTyping, s.advanced.ignoreWhileLidMoves, s.advanced.learnFromTaps) = keep
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppBackdrop())
    }

    private func slider(_ title: String, _ kp: WritableKeyPath<AppSettings, Double>, _ range: ClosedRange<Double>,
                        format: @escaping (Double) -> String, _ help: String) -> some View {
        Explained(text: help) {
            LabeledContent(title) {
                HStack {
                    Slider(value: model.binding(kp), in: range).frame(minWidth: 160)
                    Text(format(model.settings[keyPath: kp])).monospacedDigit().frame(width: 64, alignment: .trailing)
                }
            }
        }
    }
}

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("This Mac") {
                LabeledContent("Model", value: model.hardware.model)
                LabeledContent("Motion sensor", value: model.hardware.isSupported ? "Found (accelerometer + gyroscope)" : "Not found")
                LabeledContent("Lid angle sensor", value: model.hardware.hasLidAngle ? "Found" : "Not found")
                if !model.hardware.isSupported { Text(model.hardware.explanation).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Live") {
                LabeledContent("Sensor", value: stateText)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    let snap = model.pipeline.snapshot(points: 2)
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Samples (gyro / accel)", value: "\(snap.status.gyroSamples) / \(snap.status.accelSamples)")
                        LabeledContent("Background motion", value: String(format: "%.2f °/s", snap.status.noiseLevel))
                        LabeledContent("Trigger level", value: String(format: "%.2f °/s", snap.status.threshold))
                        LabeledContent("Lid angle", value: model.pipeline.lidAngle.map { "\($0)°" } ?? "—")
                    }
                    .monospacedDigit()
                }
                WaveformView(pipeline: model.pipeline, height: 90)
                LabeledContent("Typing detection", value: model.pipeline.inputMonitorIsPrecise ? "Exact (event timestamps)" : "Approximate (20 ms polling)")
                Button("Reconnect Sensor") { model.pipeline.reopenSensor() }
            }
            Section("Permissions") {
                LabeledContent("Input Monitoring", value: model.hasInputMonitoring ? "Allowed" : "Not allowed")
                LabeledContent("Accessibility", value: model.hasAccessibility ? "Allowed" : "Not allowed (only needed for key-pressing actions)")
            }
            Section("Data") {
                Text("Settings, profiles and calibration taps are stored only on this Mac. Nothing is sent anywhere — LapTap makes no network connections.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Show Data Folder in Finder") { model.revealDataFolder() }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppBackdrop())
    }

    private var stateText: String {
        switch model.sensorState {
        case .running: "Running"
        case .starting: "Starting"
        case .stopped: "Stopped"
        case .permissionDenied: "Blocked — needs Input Monitoring"
        case .stalled: "Not responding — reconnecting"
        case .unsupported: "Unsupported"
        }
    }
}
