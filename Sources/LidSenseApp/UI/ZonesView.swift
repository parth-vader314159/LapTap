import AppKit
import LidSenseActions
import LidSenseCore
import LidSenseSensors
import SwiftUI

struct ZonesView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Int? = 0
    @State private var pendingGrid: ZoneGrid?

    var body: some View {
        if let p = model.activeProfile {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !model.zonesNeedingAccessibility.isEmpty { PermissionBanners() }
                    GesturesView(profile: p)
                }
                .padding(24)
            }
            .background(AppBackdrop())
            .onChange(of: p.grid) { _, g in if let s = selected, s >= g.count { selected = 0 } }
            .onDisappear { model.setTestMode(false) }
            .confirmationDialog("Change the layout to \(pendingGrid.map(gridTitle) ?? "")?", isPresented: Binding(get: { pendingGrid != nil }, set: { if !$0 { pendingGrid = nil } })) {
                Button("Change Layout and Recalibrate") {
                    if let g = pendingGrid { model.updateActiveProfile { $0.setGrid(g) } }
                    pendingGrid = nil
                    WindowRouter.shared.show(.calibration)
                }
                Button("Cancel", role: .cancel) { pendingGrid = nil }
            } message: {
                Text("The \(p.name) calibration was made for \(p.grid.title) zones and will be removed. Zone actions are reset to defaults.")
            }
        } else {
            ContentUnavailableView("No profile", systemImage: "person.crop.circle.badge.questionmark")
        }
    }

    private func requestGrid(_ g: ZoneGrid, profile: Profile) {
        guard g != profile.grid.lidOnly else { return }
        if profile.isCalibrated { pendingGrid = g } else { model.updateActiveProfile { $0.setGrid(g) } }
    }

    private func gridTitle(_ g: ZoneGrid) -> String {
        switch (g.rows, g.cols) {
        case (1, 2): "Left / Right"
        case (2, 1): "Top / Bottom"
        case (2, 2): "Corners (2 × 2)"
        case (1, 3): "Left / Centre / Right"
        case (2, 3): "2 × 3"
        case (3, 3): "3 × 3"
        default: g.title
        }
    }
}

/// Optional taps on the palm rests, either side of the trackpad.
struct PalmRestCard: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { profile.grid.hasBodyZones }, set: { model.setBodyZones($0) })) {
                HStack(spacing: 6) {
                    Label("Palm-rest taps", systemImage: "hand.raised.fingers.spread")
                        .font(.headline)
                    Text("Experimental").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .glassChip(tint: .orange.opacity(0.35))
                }
            }
            .toggleStyle(.switch)
            .disabled(model.isCalibrating)
            Text("Adds two zones on the palm rests, left and right of the trackpad. A palm-rest tap jolts the whole Mac rather than rocking the lid, so it's recognised from what you teach in calibration. It hasn't been tested on many Macs yet, and a knock on the desk can be mistaken for one — keep their actions harmless at first.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if profile.grid.hasBodyZones, !profile.uncalibratedZones.isEmpty {
                HStack {
                    Label("The palm rests need calibrating (10 taps).", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
                    Spacer()
                    Button("Calibrate Palm Rests") {
                        model.startCalibration(zones: profile.uncalibratedZones)
                        WindowRouter.shared.show(.calibration)
                    }
                    .glassButton(prominent: true)
                    .disabled(model.sensorState != .running || model.isCalibrating)
                }
            }
        }
        .padding(16)
        .glassCard()
    }
}

struct TestToggle: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Toggle(isOn: Binding(get: { model.testMode }, set: { model.setTestMode($0) })) {
            Label("Test taps", systemImage: "hand.tap")
        }
        .toggleStyle(.button)
        .disabled(!(model.activeProfile?.isReady ?? false) || model.isCalibrating)
        .help("Try tapping: LapTap names each tap it recognises but runs no actions")
    }
}

struct TestResult: View {
    @Environment(AppModel.self) private var model
    let grid: ZoneGrid
    var body: some View {
        Group {
            if let o = model.lastTest {
                switch o.result {
                case .accepted(let z, let c):
                    Label("\(grid.name(of: z)) — \(Int(c * 100))% sure", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .rejected(let r, _):
                    Label(r.rawValue, systemImage: "minus.circle").foregroundStyle(.orange)
                case .calibration: EmptyView()
                }
            } else {
                Text("Testing: tap a zone. Actions are paused.").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}

struct ZoneInspector: View {
    @Environment(AppModel.self) private var model
    let zone: Int
    let profile: Profile

    private var settings: Binding<ZoneSettings> {
        Binding(get: { (model.activeProfile ?? profile).zones[safe: zone] ?? ZoneSettings() },
                set: { new in model.updateActiveProfile { if $0.zones.indices.contains(zone) { $0.zones[zone] = new } } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(profile.grid.name(of: zone)).font(.title2.bold())
                Spacer()
                Toggle("On", isOn: settings.enabled).toggleStyle(.switch)
            }
            if let rel = profile.calibration?.report?.zoneReliability[zone], profile.isCalibrated {
                Label(rel >= 0.8 ? "Calibration: \(Int(rel * 100))% consistent" : "Calibration: only \(Int(rel * 100))% consistent — recalibrating this zone may help",
                      systemImage: rel >= 0.8 ? "checkmark.seal" : "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(rel >= 0.8 ? Color.secondary : Color.orange)
            }
            Card(title: "Action") {
                ActionEditor(action: settings.action)
                HStack {
                    Button("Try It") { model.perform(settings.wrappedValue.action) }
                        .disabled(!settings.wrappedValue.action.isComplete || settings.wrappedValue.action == .none)
                        .help("Run this action now")
                    if settings.wrappedValue.action.needsAccessibility && !model.hasAccessibility {
                        Label("Needs Accessibility", systemImage: "lock").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            Card(title: "Zone sensitivity") {
                Explained(text: "Move towards Permissive if taps on this zone are sometimes missed; towards Strict if it triggers when it shouldn't. Applies on top of the profile sensitivity.") {
                    HStack {
                        Text("Strict").font(.caption)
                        Slider(value: settings.sensitivity, in: -1...1)
                        Text("Permissive").font(.caption)
                    }
                }
            }
            Button("Recalibrate This Zone…") {
                model.startCalibration(zones: [zone])
                WindowRouter.shared.show(.calibration)
            }
            .disabled(!profile.isCalibrated || model.isCalibrating || model.sensorState != .running)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Choose and configure what a zone does.
struct ActionEditor: View {
    @Binding var action: ActionSpec
    @State private var shortcuts: [String]?

    private static let groups = ActionSpec.Kind.groups

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Action", selection: Binding(get: { action.kind }, set: { if $0 != action.kind { action = .make($0) } })) {
                Label("No action", systemImage: "circle.dashed").tag(ActionSpec.Kind.none)
                ForEach(Self.groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { k in Label(ActionSpec.make(k).title, systemImage: ActionSpec.make(k).symbol).tag(k) }
                    }
                }
            }
            parameters
            if let note = action.note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var parameters: some View {
        switch action {
        case .launchApp(let id, let name):
            HStack {
                Text(id.isEmpty ? "No app chosen" : name).foregroundStyle(id.isEmpty ? .secondary : .primary)
                Spacer()
                Button("Choose App…") { chooseApp() }
            }
        case .shortcut(let name):
            HStack {
                if let shortcuts, !shortcuts.isEmpty {
                    Picker("Shortcut", selection: Binding(get: { name }, set: { action = .shortcut(name: $0) })) {
                        Text("Choose…").tag("")
                        ForEach(shortcuts, id: \.self) { Text($0).tag($0) }
                    }
                } else {
                    TextField("Shortcut name", text: Binding(get: { name }, set: { action = .shortcut(name: $0) }))
                }
            }
            .task { shortcuts = await Shortcuts.list() }
            if shortcuts?.isEmpty == true {
                Text("No shortcuts found. Create one in the Shortcuts app, or type its exact name.").font(.caption).foregroundStyle(.secondary)
            }
        case .keyboardShortcut(let combo):
            HStack {
                Text("Keys")
                Spacer()
                KeyRecorder(combo: Binding(get: { combo }, set: { action = .keyboardShortcut($0) }))
            }
            Text("Sent to the app in front when you tap.").font(.caption).foregroundStyle(.secondary)
        case .openFile(let path, let name):
            HStack {
                Text(path.isEmpty ? "No file chosen" : name).foregroundStyle(path.isEmpty ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle).help(path)
                Spacer()
                Button("Choose File…") { chooseFile() }
            }
            Text("Opens in its usual app. Folders open in Finder.").font(.caption).foregroundStyle(.secondary)
        case .openURL(let s):
            TextField("Website, e.g. https://news.ycombinator.com", text: Binding(get: { s }, set: { action = .openURL(Self.normalised($0)) }))
            if !s.isEmpty && !action.isComplete { Text("That doesn't look like a link.").font(.caption).foregroundStyle(.orange) }
        case .desktopLeft, .desktopRight:
            Text("Same as Control-← / Control-→. Needs those shortcuts on in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .newNote:
            Text("Opens Notes and starts a new note.").font(.caption).foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    /// "example.com" → "https://example.com"; anything with a scheme is left alone.
    static func normalised(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !t.contains("://"), !t.hasPrefix("mailto:"), t.contains("."), !t.contains(" ") else { return t }
        return "https://" + t
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        action = .openFile(path: url.path, name: FileManager.default.displayName(atPath: url.path))
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        action = .launchApp(bundleID: id, name: name)
    }
}

/// Click, then press a key combination.
struct KeyRecorder: View {
    @Binding var combo: KeyCombo
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? "Press keys…" : (combo.display.isEmpty ? "Record Shortcut" : combo.display)) {
            recording ? stop() : start()
        }
        .monospaced(!combo.display.isEmpty && !recording)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53, e.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty { stop(); return nil } // Esc cancels
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            // NSEvent and CGEvent use the same bit values for these four modifiers.
            combo = KeyCombo(keyCode: e.keyCode, modifiers: UInt64(mods.rawValue), display: Self.display(e, mods))
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func display(_ e: NSEvent, _ m: NSEvent.ModifierFlags) -> String {
        var s = ""
        if m.contains(.control) { s += "⌃" }
        if m.contains(.option) { s += "⌥" }
        if m.contains(.shift) { s += "⇧" }
        if m.contains(.command) { s += "⌘" }
        let named: [UInt16: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                       115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 122: "F1", 120: "F2", 99: "F3", 118: "F4",
                                       96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        return s + (named[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "?").uppercased())
    }
}
