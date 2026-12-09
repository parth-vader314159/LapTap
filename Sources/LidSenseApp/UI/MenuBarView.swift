import LidSenseCore
import SwiftUI

struct MenuBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("LapTap").font(.headline)
                Spacer()
                Toggle("Detection", isOn: model.binding(\.detectionEnabled))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .disabled(model.isCalibrating || !(model.activeProfile?.isReady ?? false))
                    .help("Turn tap detection on or off")
            }
            StatusPill(text: model.statusLine.text, ok: model.statusLine.ok)

            if let p = model.activeProfile {
                MacBookView(grid: p.displayGrid, zones: p.displayZones, flash: model.flash, compact: true, showDeck: p.style == .zones ? nil : false)
                    .frame(width: 260)
                    .frame(maxWidth: .infinity)
            }

            if model.profiles.count > 1 {
                Picker("Profile", selection: Binding(get: { model.settings.activeProfileID ?? UUID() },
                                                     set: { model.activate($0) })) {
                    ForEach(model.profiles) { p in Label(p.name, systemImage: p.symbol).tag(p.id) }
                }
                .disabled(model.isCalibrating)
            }

            if let last = model.recent.first {
                Text("Last: \(last.summary) · \(last.date.formatted(.relative(presentation: .numeric)))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }

            if let problem = attention {
                Button { WindowRouter.shared.show(problem.section) } label: {
                    Label(problem.text, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.callout)
                }
                .buttonStyle(.plain)
            }

            Divider()
            HStack {
                Button("Open LapTap…") { WindowRouter.shared.show() }
                Spacer()
                if model.activeProfile?.isReady == false {
                    Button(model.activeProfile?.style == .gestures ? "Teach Taps" : "Calibrate") {
                        if model.activeProfile?.style == .gestures { model.startRegionCalibration() }
                        WindowRouter.shared.show(.calibration)
                    }
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .glassButton()
            .glassGroup()
        }
        .padding(14)
        .frame(width: 300)
    }

    private var attention: (text: String, section: Pane)? {
        if model.sensorState == .permissionDenied { return ("Allow Input Monitoring", .overview) }
        if !model.zonesNeedingAccessibility.isEmpty { return ("Some actions need Accessibility", .zones) }
        if model.pendingResume != nil { return ("Unfinished calibration", .calibration) }
        return nil
    }
}
