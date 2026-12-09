import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import CoreWLAN
import Foundation
import LidSenseCore

public enum ActionError: LocalizedError, Equatable {
    case needsAccessibility
    case incomplete
    case appNotFound(String)
    case shortcutFailed(String)
    case audio(String)
    case fileNotFound(String)
    case system(String)

    public var errorDescription: String? {
        switch self {
        case .needsAccessibility: "This action needs Accessibility access (System Settings › Privacy & Security › Accessibility)."
        case .incomplete: "This action isn't set up yet."
        case .appNotFound(let id): "Couldn't find the app \(id)."
        case .shortcutFailed(let m): "The shortcut didn't run: \(m)"
        case .audio(let m): "Couldn't change the volume: \(m)"
        case .fileNotFound(let p): "Couldn't find the file \(p)."
        case .system(let m): m
        }
    }
}

/// Executes actions. A protocol so the app (and tests) can inject a recorder instead of touching the system.
public protocol ActionExecuting: Sendable {
    func perform(_ action: ActionSpec) async throws
}

/// Records instead of executing — used by tests and by "Test action" previews without side effects.
public final class RecordingExecutor: ActionExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var _performed: [ActionSpec] = []
    public var failWith: ActionError?
    public init() {}
    public var performed: [ActionSpec] { lock.withLock { _performed } }
    public func perform(_ action: ActionSpec) async throws {
        if let e = failWith { throw e }
        lock.withLock { _performed.append(action) }
    }
}

/// Performs actions on this Mac using the least-privileged mechanism available for each.
public struct SystemActionExecutor: ActionExecuting {
    public init() {}

    public static var canPostEvents: Bool { AXIsProcessTrusted() }

    public func perform(_ action: ActionSpec) async throws {
        guard action.isComplete else { throw ActionError.incomplete }
        switch action {
        case .none: return
        case .playPause: try MediaKeys.press(.play)
        case .nextTrack: try MediaKeys.press(.next)
        case .previousTrack: try MediaKeys.press(.previous)
        case .volumeUp, .volumeDown, .mute:
            // With Accessibility, the media key shows the familiar on-screen HUD; without it, CoreAudio needs no permission.
            if Self.canPostEvents {
                try MediaKeys.press(action == .volumeUp ? .soundUp : action == .volumeDown ? .soundDown : .mute)
            } else {
                try SystemVolume.apply(action)
            }
        case .desktopLeft: try Keys.post(keyCode: 123, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .desktopRight: try Keys.post(keyCode: 124, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .missionControl:
            try await openApp(url: URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        case .launchApp(let bundleID, _):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { throw ActionError.appNotFound(bundleID) }
            try await openApp(url: url)
        case .newNote:
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes") else { throw ActionError.appNotFound("Notes") }
            guard Self.canPostEvents else { throw ActionError.needsAccessibility }
            try await openApp(url: url)
            // Wait (≤1.5 s) for Notes to be frontmost before sending ⌘N to it.
            for _ in 0..<30 {
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Notes" { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            try Keys.post(keyCode: 45, flags: .maskCommand)
        case .shortcut(let name):
            try await Shortcuts.run(name)
        case .keyboardShortcut(let combo):
            try Keys.post(keyCode: CGKeyCode(combo.keyCode), flags: CGEventFlags(rawValue: combo.modifiers))
        case .openURL(let s):
            guard let url = URL(string: s) else { throw ActionError.incomplete }
            NSWorkspace.shared.open(url)
        // Screenshots and recording go through the system's own capture shortcuts, so LapTap never needs
        // the Screen Recording permission and files land where the user's screenshot settings say.
        case .screenshotFull: try Keys.post(keyCode: 20, flags: [.maskCommand, .maskShift])        // ⇧⌘3
        case .screenshotSelection: try Keys.post(keyCode: 21, flags: [.maskCommand, .maskShift])   // ⇧⌘4
        case .captureToolbar: try Keys.post(keyCode: 23, flags: [.maskCommand, .maskShift])        // ⇧⌘5
        case .stopRecording: try Keys.post(keyCode: 53, flags: [.maskCommand, .maskControl])       // ⌃⌘Esc
        case .lockScreen: try Keys.post(keyCode: 12, flags: [.maskCommand, .maskControl])          // ⌃⌘Q
        case .sleep: try await Tool.run("/usr/bin/pmset", ["sleepnow"])
        case .sleepDisplay: try await Tool.run("/usr/bin/pmset", ["displaysleepnow"])
        case .brightnessUp: try MediaKeys.press(.brightnessUp)
        case .brightnessDown: try MediaKeys.press(.brightnessDown)
        case .openFile(let path, _):
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { throw ActionError.fileNotFound(url.lastPathComponent) }
            NSWorkspace.shared.open(url)
        case .toggleWiFi: try WiFi.toggle()
        case .toggleBluetooth: try BluetoothPower.toggle()
        case .toggleDarkMode: try await DarkMode.toggle()
        }
    }

    private func openApp(url: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }
}

enum Keys {
    static func post(keyCode: CGKeyCode, flags: CGEventFlags) throws {
        guard AXIsProcessTrusted() else { throw ActionError.needsAccessibility }
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }
}

enum MediaKeys {
    /// NX_KEYTYPE_* values from IOKit/hidsystem/ev_keymap.h.
    enum Key: Int { case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7, play = 16, next = 17, previous = 18 }

    static func press(_ key: Key) throws {
        guard AXIsProcessTrusted() else { throw ActionError.needsAccessibility }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (key.rawValue << 16) | ((down ? 0xA : 0xB) << 8)
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                                        windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// Volume through CoreAudio — no permission required.
enum SystemVolume {
    static func defaultOutput() throws -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        guard st == noErr else { throw ActionError.audio("no output device (\(st))") }
        return id
    }

    static func apply(_ action: ActionSpec) throws {
        let dev = try defaultOutput()
        if action == .mute {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &muted) == noErr else { throw ActionError.audio("this output can't be muted") }
            var new: UInt32 = muted == 0 ? 1 : 0
            guard AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &new) == noErr else { throw ActionError.audio("mute refused") }
            return
        }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr else { throw ActionError.audio("this output has no volume control") }
        var new = min(1, max(0, vol + (action == .volumeUp ? 1 : -1) / 16))
        guard AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &new) == noErr else { throw ActionError.audio("volume refused") }
    }
}

/// Apple Shortcuts via the `shortcuts` command-line tool (ships with macOS; no permission needed to run).
public enum Shortcuts {
    public static func list() async -> [String] {
        (try? await runTool(["list"]))?.split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted() ?? []
    }

    static func run(_ name: String) async throws {
        do { _ = try await runTool(["run", name]) } catch { throw ActionError.shortcutFailed(error.localizedDescription) }
    }

    private static func runTool(_ args: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            p.arguments = args
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            p.terminationHandler = { proc in
                let o = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if proc.terminationStatus == 0 { cont.resume(returning: o) } else {
                    cont.resume(throwing: NSError(domain: "Shortcuts", code: Int(proc.terminationStatus),
                                                  userInfo: [NSLocalizedDescriptionKey: e.isEmpty ? "exit \(proc.terminationStatus)" : e.trimmingCharacters(in: .whitespacesAndNewlines)]))
                }
            }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }
}

/// Runs a system command-line tool and waits for it.
enum Tool {
    static func run(_ path: String, _ args: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            let err = Pipe()
            p.standardError = err
            p.terminationHandler = { proc in
                if proc.terminationStatus == 0 { cont.resume() } else {
                    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    cont.resume(throwing: ActionError.system(e.isEmpty ? "\((path as NSString).lastPathComponent) failed (\(proc.terminationStatus))" : e))
                }
            }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }
}

/// Wi-Fi power through CoreWLAN (public API, no extra permission).
enum WiFi {
    static func toggle() throws {
        guard let iface = CWWiFiClient.shared().interface() else { throw ActionError.system("This Mac has no Wi-Fi interface.") }
        do { try iface.setPower(!iface.powerOn()) } catch { throw ActionError.system("Couldn't switch Wi-Fi: \(error.localizedDescription)") }
    }
    static var isOn: Bool? { CWWiFiClient.shared().interface()?.powerOn() }
}

/// Bluetooth power. macOS has no public API for it; this uses the IOBluetooth functions System Settings and
/// tools such as blueutil use, looked up at run time so a future macOS without them reports an error instead
/// of crashing.
public enum BluetoothPower {
    private typealias Get = @convention(c) () -> Int32
    private typealias Set = @convention(c) (Int32) -> Void
    nonisolated(unsafe) private static let lib = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)

    public static var isAvailable: Bool { lib.flatMap { dlsym($0, "IOBluetoothPreferenceSetControllerPowerState") } != nil }

    static func toggle() throws {
        guard let lib, let g = dlsym(lib, "IOBluetoothPreferenceGetControllerPowerState"),
              let s = dlsym(lib, "IOBluetoothPreferenceSetControllerPowerState") else {
            throw ActionError.system("Bluetooth can't be switched on this version of macOS. Try a Shortcut instead.")
        }
        let get = unsafeBitCast(g, to: Get.self), set = unsafeBitCast(s, to: Set.self)
        set(get() == 0 ? 1 : 0)
    }
}

/// Dark Mode through System Events (macOS asks the user once to allow it).
enum DarkMode {
    @MainActor static func toggle() throws {
        let script = NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        if let err {
            let msg = err[NSAppleScript.errorMessage] as? String ?? "unknown error"
            throw ActionError.system("Couldn't switch Dark Mode: \(msg). Allow LapTap to control System Events in System Settings › Privacy & Security › Automation.")
        }
    }
}
