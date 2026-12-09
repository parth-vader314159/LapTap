import AppKit
import SwiftUI

/// A small, non-activating, click-through confirmation shown near the top of the screen after a tap.
///
/// Crash fix: this used to build a new SwiftUI hosting view for every tap and resize the panel to fit it. With
/// taps arriving while the previous confirmation was still fading, AppKit's layout pass looped on the panel
/// ("more Update Constraints in Window passes than there are views in the window") and the app was killed —
/// reproduced with a stress run of rapid pop-ups; `--stress-layout --hud` checks it stays fixed. Now one panel of a fixed size is made once, its
/// hosting view never drives the panel's size, and each tap only changes the text it shows.
@MainActor
final class FeedbackHUD {
    @MainActor @Observable final class Content {
        var symbol = "hand.tap"
        var title = ""
        var detail = ""
    }

    private static let size = NSSize(width: 460, height: 84)
    private let content = Content()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, title: String, detail: String) {
        content.symbol = symbol; content.title = title; content.detail = detail
        let p = panel ?? makePanel()
        panel = p
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: (f.midX - Self.size.width / 2).rounded(), y: (f.maxY - Self.size.height - 16).rounded()))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        scheduleHide()
    }

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                self?.panel?.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    // A newer tap may have brought it back while it was fading.
                    if let p = self?.panel, p.alphaValue == 0 { p.orderOut(nil) }
                }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: true)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: LiveHUDView(content: content)
            .frame(width: Self.size.width, height: Self.size.height))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.size)
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        return p
    }
}

private struct LiveHUDView: View {
    let content: FeedbackHUD.Content
    var body: some View {
        HUDView(symbol: content.symbol, title: content.title, detail: content.detail)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HUDView: View {
    let symbol: String, title: String, detail: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
        .padding(8)
        .accessibilityElement(children: .combine)
    }
}
