import AppKit
import LidSenseCore
import SwiftUI

/// `swift run LidSense --snapshot <dir>` renders every screen to PNG for visual review and the docs, using a
/// throw-away data folder and no sensor. If the reference tap dataset is present (scripts/fetch-reference-data.sh)
/// the demo profile is calibrated with those real taps so the calibrated screens can be shown.
@MainActor
enum Snapshotter {
    static var isRequested: Bool { CommandLine.arguments.contains("--snapshot") }
    static let storeRoot = FileManager.default.temporaryDirectory.appendingPathComponent("lidsense-snapshot-\(ProcessInfo.processInfo.processIdentifier)")

    static func run(model: AppModel) {
        let args = CommandLine.arguments
        let dir = URL(fileURLWithPath: args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? "snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Images for the docs must not contain the user's desktop picture; `--real-wallpaper` is for local checks only.
        MacArtwork.shared.useNeutralWallpaper = !args.contains("--real-wallpaper")
        MacArtwork.shared.refreshWallpaper()

        // Onboarding screens first (uncalibrated state).
        for step in [OnboardingView.Step.welcome, .permission, .layout, .tapGuide, .calibrate, .actions] {
            render(OnboardingView(initialStep: step), model: model, size: CGSize(width: 900, height: 640),
                   to: dir.appendingPathComponent("onboarding-\(step).png"))
        }

        model.updateSettings { $0.hasCompletedOnboarding = true }
        // No real recordings of side-edge or base taps exist, so the profile is shown untaught (no made-up
        // accuracy). The history shows RECORDED top-edge taps from the reference data set.
        if let url = ReferenceDataset.locate(), let data = try? ReferenceDataset.load(url) {
            let top = data.samples.filter { $0.zone < 2 }   // fixture top-left/top-right = taps on the top edge
            for (i, s) in top.prefix(4).enumerated() {
                let r: TapOutcome.Result = i == 1 ? .rejected(.inputActivity, guess: nil) : .accepted(zone: TapRegion.topEdge.rawValue, confidence: 0.97)
                var outcome = TapOutcome(date: Date().addingTimeInterval(Double(-40 * (4 - i))), triggerTime: 0, latency: 0.081,
                                         result: r, measures: ImpulseValidator.measure(s.window, preMotion: 0.05, slowRotation: 0.2),
                                         probabilities: [:], novelty: nil, window: s.window)
                outcome.followUp = false
                model.injectForPreview(outcome)
            }
        }

        for pane in Pane.allCases {
            WindowRouter.shared.section = pane
            render(MainWindow(), model: model, size: CGSize(width: 900, height: 640), to: dir.appendingPathComponent("window-\(pane.rawValue).png"))
        }
        WindowRouter.shared.section = .zones
        render(MainWindow(), model: model, size: CGSize(width: 980, height: 1500), to: dir.appendingPathComponent("window-taps-full.png"))
        // Calibration: a lid edge, then a base region.
        model.startRegionCalibration()
        WindowRouter.shared.section = .calibration
        render(MainWindow(), model: model, size: CGSize(width: 900, height: 760), to: dir.appendingPathComponent("calibration-running.png"))
        model.cancelCalibration()
        model.startRegionCalibration([.aboveKeys])
        render(MainWindow(), model: model, size: CGSize(width: 900, height: 760), to: dir.appendingPathComponent("calibration-base.png"))
        model.cancelCalibration()
        render(MenuBarView(), model: model, size: CGSize(width: 300, height: 420), to: dir.appendingPathComponent("menubar.png"))

        try? FileManager.default.removeItem(at: storeRoot)
        print("Snapshots written to \(dir.path)")
        exit(0)
    }

    private static func render<V: View>(_ view: V, model: AppModel, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view.environment(model).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSAppearance(named: .aqua)
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
