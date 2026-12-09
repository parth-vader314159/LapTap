import Foundation

/// A key + modifiers, stored as virtual key code and CGEventFlags raw value.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: UInt64
    public var display: String
    public init(keyCode: UInt16, modifiers: UInt64, display: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.display = display
    }
}

/// What a zone does. Pure data: execution lives in LidSenseActions and knows nothing about detection.
public enum ActionSpec: Codable, Hashable, Sendable {
    case none
    case playPause, nextTrack, previousTrack
    case volumeUp, volumeDown, mute
    case desktopLeft, desktopRight, missionControl
    case launchApp(bundleID: String, name: String)
    case newNote
    case shortcut(name: String)
    case keyboardShortcut(KeyCombo)
    case openURL(String)
    // Added with tap regions.
    case screenshotFull, screenshotSelection, captureToolbar, stopRecording
    case sleep, sleepDisplay, lockScreen
    case openFile(path: String, name: String)
    case toggleWiFi, toggleBluetooth, toggleDarkMode
    case brightnessUp, brightnessDown

    public enum Kind: String, CaseIterable, Codable, Sendable, Identifiable {
        case none, playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
        case desktopLeft, desktopRight, missionControl, launchApp, newNote, shortcut, keyboardShortcut, openURL
        case screenshotFull, screenshotSelection, captureToolbar, stopRecording
        case sleep, sleepDisplay, lockScreen, openFile, toggleWiFi, toggleBluetooth, toggleDarkMode, brightnessUp, brightnessDown
        public var id: String { rawValue }

        /// Groups for the action menu.
        public static let groups: [(String, [Kind])] = [
            ("Media", [.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute]),
            ("Screen", [.screenshotFull, .screenshotSelection, .captureToolbar, .stopRecording, .brightnessUp, .brightnessDown]),
            ("Windows & desktops", [.desktopLeft, .desktopRight, .missionControl]),
            ("System", [.toggleWiFi, .toggleBluetooth, .toggleDarkMode, .lockScreen, .sleepDisplay, .sleep]),
            ("Open", [.launchApp, .openFile, .openURL, .newNote]),
            ("Custom", [.shortcut, .keyboardShortcut]),
        ]
    }

    public var kind: Kind {
        switch self {
        case .none: .none
        case .playPause: .playPause
        case .nextTrack: .nextTrack
        case .previousTrack: .previousTrack
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .mute: .mute
        case .desktopLeft: .desktopLeft
        case .desktopRight: .desktopRight
        case .missionControl: .missionControl
        case .launchApp: .launchApp
        case .newNote: .newNote
        case .shortcut: .shortcut
        case .keyboardShortcut: .keyboardShortcut
        case .openURL: .openURL
        case .screenshotFull: .screenshotFull
        case .screenshotSelection: .screenshotSelection
        case .captureToolbar: .captureToolbar
        case .stopRecording: .stopRecording
        case .sleep: .sleep
        case .sleepDisplay: .sleepDisplay
        case .lockScreen: .lockScreen
        case .openFile: .openFile
        case .toggleWiFi: .toggleWiFi
        case .toggleBluetooth: .toggleBluetooth
        case .toggleDarkMode: .toggleDarkMode
        case .brightnessUp: .brightnessUp
        case .brightnessDown: .brightnessDown
        }
    }

    public var title: String {
        switch self {
        case .none: "No action"
        case .playPause: "Play / Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .mute: "Mute"
        case .desktopLeft: "Previous Desktop"
        case .desktopRight: "Next Desktop"
        case .missionControl: "Mission Control"
        case .launchApp(_, let name): name.isEmpty ? "Open App" : "Open \(name)"
        case .newNote: "New Note"
        case .shortcut(let name): name.isEmpty ? "Run Shortcut" : name
        case .keyboardShortcut(let k): k.display.isEmpty ? "Keyboard Shortcut" : k.display
        case .openURL(let u): u.isEmpty ? "Open Website" : u.replacingOccurrences(of: "https://", with: "")
        case .screenshotFull: "Screenshot (whole screen)"
        case .screenshotSelection: "Screenshot (selection)"
        case .captureToolbar: "Screen Recording / Capture Toolbar"
        case .stopRecording: "Stop Screen Recording"
        case .sleep: "Sleep"
        case .sleepDisplay: "Turn Display Off"
        case .lockScreen: "Lock Screen"
        case .openFile(_, let name): name.isEmpty ? "Open File" : "Open \(name)"
        case .toggleWiFi: "Wi-Fi On / Off"
        case .toggleBluetooth: "Bluetooth On / Off"
        case .toggleDarkMode: "Dark Mode On / Off"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch kind {
        case .none: "circle.dashed"
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        case .desktopLeft: "rectangle.lefthalf.inset.filled.arrow.left"
        case .desktopRight: "rectangle.righthalf.inset.filled.arrow.right"
        case .missionControl: "rectangle.3.group"
        case .launchApp: "app.badge"
        case .newNote: "note.text.badge.plus"
        case .shortcut: "square.2.layers.3d"
        case .keyboardShortcut: "command"
        case .openURL: "globe"
        case .screenshotFull: "camera.viewfinder"
        case .screenshotSelection: "crop"
        case .captureToolbar: "record.circle"
        case .stopRecording: "stop.circle"
        case .sleep: "moon.zzz.fill"
        case .sleepDisplay: "display"
        case .lockScreen: "lock.fill"
        case .openFile: "doc.fill"
        case .toggleWiFi: "wifi"
        case .toggleBluetooth: "dot.radiowaves.left.and.right"
        case .toggleDarkMode: "circle.lefthalf.filled"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        }
    }

    /// What this action needs beyond Accessibility, in plain words (shown in the editor), if anything.
    public var note: String? {
        switch kind {
        case .captureToolbar: "Opens the macOS capture toolbar (⇧⌘5): choose Record Entire Screen or Record Selected Portion there. Map “Stop Screen Recording” to another tap to stop."
        case .stopRecording: "Stops a recording started from the capture toolbar (⌃⌘Esc)."
        case .screenshotFull, .screenshotSelection: "Saved where macOS saves screenshots (Desktop by default)."
        case .toggleDarkMode: "macOS asks once to let LapTap control System Events."
        case .toggleBluetooth: "Turning Bluetooth off disconnects Bluetooth keyboards, mice and headphones. macOS asks once for Bluetooth access."
        case .toggleWiFi: "Turning Wi-Fi off disconnects you from the network."
        case .sleep: "Puts the Mac to sleep straight away."
        default: nil
        }
    }

    /// Whether posting synthetic input is needed (requires the Accessibility permission).
    public var needsAccessibility: Bool {
        switch kind {
        case .desktopLeft, .desktopRight, .keyboardShortcut, .newNote, .missionControl: true
        case .playPause, .nextTrack, .previousTrack: true
        case .screenshotFull, .screenshotSelection, .captureToolbar, .stopRecording, .lockScreen, .brightnessUp, .brightnessDown: true
        default: false
        }
    }

    /// Default spec for a kind (parameters empty, filled in by the editor).
    public static func make(_ kind: Kind) -> ActionSpec {
        switch kind {
        case .none: .none
        case .playPause: .playPause
        case .nextTrack: .nextTrack
        case .previousTrack: .previousTrack
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .mute: .mute
        case .desktopLeft: .desktopLeft
        case .desktopRight: .desktopRight
        case .missionControl: .missionControl
        case .launchApp: .launchApp(bundleID: "", name: "")
        case .newNote: .newNote
        case .shortcut: .shortcut(name: "")
        case .keyboardShortcut: .keyboardShortcut(KeyCombo(keyCode: 0, modifiers: 0, display: ""))
        case .openURL: .openURL("")
        case .screenshotFull: .screenshotFull
        case .screenshotSelection: .screenshotSelection
        case .captureToolbar: .captureToolbar
        case .stopRecording: .stopRecording
        case .sleep: .sleep
        case .sleepDisplay: .sleepDisplay
        case .lockScreen: .lockScreen
        case .openFile: .openFile(path: "", name: "")
        case .toggleWiFi: .toggleWiFi
        case .toggleBluetooth: .toggleBluetooth
        case .toggleDarkMode: .toggleDarkMode
        case .brightnessUp: .brightnessUp
        case .brightnessDown: .brightnessDown
        }
    }

    /// True when the action has everything it needs to run.
    public var isComplete: Bool {
        switch self {
        case .launchApp(let id, _): !id.isEmpty
        case .shortcut(let n): !n.isEmpty
        case .keyboardShortcut(let k): !k.display.isEmpty
        case .openURL(let u): URL(string: u)?.scheme != nil
        case .openFile(let p, _): !p.isEmpty
        default: true
        }
    }
}
