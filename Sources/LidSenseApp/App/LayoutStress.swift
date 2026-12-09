import AppKit
import LidSenseCore
import SwiftUI

/// `LidSense --stress-layout`: a developer check for the window-layout crash. Opens the real main window with a
/// throw-away data folder and no sensor, then for ~40 s switches panes, resizes the window through many sizes
/// or (`--hud`) shows the tap confirmation pop-up 400 times in quick succession. Exits 0 if the app survived; the layout bug kills it with SIGTRAP.
@MainActor
enum LayoutStress {
    static var isRequested: Bool { CommandLine.arguments.contains("--stress-layout") }

    static func run(model: AppModel, delegate: AppDelegate) {
        model.updateSettings { $0.hasCompletedOnboarding = true }
        if CommandLine.arguments.contains("--hud") {
            // The confirmation pop-up, shown as fast as taps can arrive, with every action title.
            Task { @MainActor in
                let kinds = ActionSpec.Kind.allCases
                for i in 0..<400 {
                    let a = ActionSpec.make(kinds[i % kinds.count])
                    model.hud.show(symbol: a.symbol, title: a.title, detail: TapRegion.allCases[i % 6].title + (i % 2 == 0 ? "" : " · double tap"))
                    try? await Task.sleep(for: .milliseconds(i % 5 == 0 ? 900 : 120))
                }
                FileHandle.standardError.write(Data("HUD stress: survived 400 pop-ups\n".utf8))
                exit(0)
            }
            return
        }
        delegate.showMainWindow(section: .overview)
        let panes: [Pane] = [.overview, .tapGuide, .zones, .calibration, .overview, .profiles, .activity, .settings]
        Task { @MainActor in
            let start = Date()
            var step = 0
            while Date().timeIntervalSince(start) < 40 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let w = delegate.window else { continue }
                step += 1
                if step % 20 == 0 { WindowRouter.shared.section = panes[(step / 20) % panes.count] }
                // Sweep sizes, including fractional ones and the minimum.
                let wv = 780 + Double((step * 37) % 900) + (step % 3 == 0 ? 0.5 : 0)
                let hv = 560 + Double((step * 53) % 500)
                var f = w.frame
                f.size = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: wv, height: hv)).size
                w.setFrame(f, display: true, animate: false)
            }
            try? FileManager.default.removeItem(at: Snapshotter.storeRoot)
            FileHandle.standardError.write(Data("Layout stress: survived \(step) resizes\n".utf8))
            exit(0)
        }
    }
}
