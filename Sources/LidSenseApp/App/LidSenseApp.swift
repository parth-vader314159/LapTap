import AppKit
import LidSenseActions
import LidSenseCore
import SwiftUI

@main
struct LidSenseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Developer stress runs stay out of the menu bar so they can't be mistaken for the real app.
        MenuBarExtra(isInserted: .constant(!LayoutStress.isRequested)) {
            MenuBarView()
                .environment(delegate.model)
        } label: {
            MenuBarIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    let model: AppModel
    var body: some View {
        let ok = model.statusLine.ok && model.settings.detectionEnabled
        Image(systemName: model.isCalibrating ? "scope" : ok ? "hand.tap.fill" : "hand.tap")
            .accessibilityLabel("LapTap: \(model.statusLine.text)")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel = Snapshotter.isRequested || LayoutStress.isRequested
        ? AppModel(store: ConfigurationStore(root: Snapshotter.storeRoot), executor: RecordingExecutor(), startSensor: false)
        : AppModel()
    private(set) var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Snapshotter.isRequested { Snapshotter.run(model: model); return }
        if LayoutStress.isRequested { LayoutStress.run(model: model, delegate: self); return }
        WindowRouter.shared.open = { [weak self] section in self?.showMainWindow(section: section) }
        if !model.settings.hasCompletedOnboarding || model.pendingResume != nil { showMainWindow(section: nil) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow(section: nil)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { model.pipeline.stop() }

    func showMainWindow(section: Pane?) {
        if let section { WindowRouter.shared.section = section }
        if window == nil {
            let host = NSHostingController(rootView: MainWindow().environment(model))
            // Crash fix: by default the hosting controller recomputes the window's min/max size from the SwiftUI
            // content on every constraints pass. Content whose height depends on its width (the Mac picture,
            // wrapping text) then re-invalidates the window in a loop until AppKit throws ("more Update Constraints
            // in Window passes than there are views"). The window gets a fixed minimum size instead.
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.title = "LapTap"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = false
            w.setContentSize(NSSize(width: 900, height: 640))
            w.contentMinSize = NSSize(width: 780, height: 560)
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("LidSenseMain")
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated {
                    // Back to a pure menu-bar app; stop any zone test so actions resume.
                    NSApp.setActivationPolicy(.accessory)
                    self.model.setTestMode(false)
                }
            }
            window = w
        }
        // Show in the Dock and app switcher while the window is open, like other menu-bar utilities.
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Lets any view open the main window at a given section.
@MainActor @Observable
final class WindowRouter {
    static let shared = WindowRouter()
    var section: Pane = .overview
    @ObservationIgnored var open: ((Pane?) -> Void)?
    func show(_ section: Pane? = nil) { open?(section) }
}

enum Pane: String, CaseIterable, Identifiable {
    case overview, tapGuide, zones, calibration, profiles, activity, settings, advanced, diagnostics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Overview"
        case .tapGuide: "How to Tap"
        case .zones: "Taps & Actions"
        case .calibration: "Calibration"
        case .profiles: "Profiles"
        case .activity: "Tap History"
        case .settings: "General"
        case .advanced: "Advanced"
        case .diagnostics: "Diagnostics"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "laptopcomputer"
        case .tapGuide: "hand.tap"
        case .zones: "hand.tap.fill"
        case .calibration: "scope"
        case .profiles: "person.2"
        case .activity: "list.bullet.rectangle"
        case .settings: "gearshape"
        case .advanced: "slider.horizontal.3"
        case .diagnostics: "waveform.path.ecg"
        }
    }
}
