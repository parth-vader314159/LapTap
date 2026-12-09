import LidSenseCore
import SwiftUI

struct CalibrationView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PermissionBanners()
                if let report = model.calibrationSummary, let p = model.activeProfile {
                    CalibrationSummary(report: report, profile: p, grid: model.calibrationSummaryGrid).padding(20).glassCard(cornerRadius: 24)
                } else if model.isCalibrating {
                    CalibrationRunner()
                } else if let p = model.activeProfile {
                    if p.style == .gestures { GestureCalibrationIntro(profile: p) } else { CalibrationIntro(profile: p) }
                }
            }
            .padding(24)
        }
        .background(AppBackdrop())
    }
}

/// Teaching the tap regions: 4 taps on each place in use, one place at a time.
struct GestureCalibrationIntro: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    var compact = false
    @State private var showGuide = false

    var body: some View {
        let g = profile.gestures
        let n = g.activeRegions.count
        VStack(alignment: .leading, spacing: 18) {
            if !compact {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Teach LapTap your taps").font(.largeTitle.bold())
                    Text("\(GestureSettings.calibrationTapsPerRegion) taps on each of the \(n) places you use, one place at a time — about \(n * 8) seconds. A blue dot shows where; you'll hear a sound for each tap that counts.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            MacBookView(grid: .regions, zones: profile.displayZones, compact: compact, showDeck: true)
                .frame(maxWidth: compact ? 340 : 480)
                .frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                Button {
                    model.startRegionCalibration()
                } label: {
                    Label(g.isReady ? "Teach Again" : "Start", systemImage: "play.fill")
                        .padding(.horizontal, 8).padding(.vertical, 3)
                }
                .controlSize(.large)
                .glassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(model.sensorState != .running)
                Button { showGuide = true } label: { Label("What's a good tap?", systemImage: "questionmark.circle") }
                    .controlSize(.large).glassButton()
                if g.isReady {
                    Label("Taught", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
                if model.sensorState != .running {
                    Text("The motion sensor isn't running yet.").font(.callout).foregroundStyle(.orange)
                }
            }
            if !compact {
                Text("Choose which places to use in Taps & Actions. Fewer places are easier to tell apart.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showGuide) { TapGuideSheet() }
    }
}

struct CalibrationIntro: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    var compact = false
    @State private var showGuide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !compact {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Teach LapTap your taps").font(.largeTitle.bold())
                    Text("Tap each zone 5 times — about \(profile.grid.count * 5) taps, roughly a minute. LapTap learns how your taps feel on this \(MacArtwork.shared.modelName).")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Tap each zone 5 times — about \(profile.grid.count * 5) taps, roughly a minute.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            MacBookView(grid: profile.grid, zones: profile.zones, target: profile.grid.zones.first, showLabels: false, compact: compact)
                .frame(maxWidth: compact ? 340 : 520)
                .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                Tip(symbol: "hand.tap", text: "Flick the edge by the dot")
                Tip(symbol: "laptopcomputer", text: "Set up the Mac as you'll use it")
                Tip(symbol: "keyboard", text: "Other hand off the keyboard")
                Tip(symbol: "speaker.wave.2", text: "A sound confirms each tap")
            }
            .glassGroup()
            HStack(spacing: 12) {
                Button {
                    model.startCalibration()
                } label: {
                    Label(profile.isCalibrated ? "Recalibrate All Zones" : "Start Calibration", systemImage: "play.fill")
                        .padding(.horizontal, 8).padding(.vertical, 3)
                }
                .controlSize(.large)
                .glassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(model.sensorState != .running)
                Button { showGuide = true } label: { Label("What's a good tap?", systemImage: "questionmark.circle") }
                    .controlSize(.large)
                    .glassButton()
                if model.sensorState != .running {
                    Text("The motion sensor isn't running yet.").font(.callout).foregroundStyle(.orange)
                }
            }
            if !compact, profile.isCalibrated, let cal = profile.calibration, let r = cal.report {
                Card(title: "Current calibration") {
                    Text("Made \(cal.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(r.sampleCount) taps · \(cal.learned.count) learned since")
                        .font(.callout).foregroundStyle(.secondary)
                    ZoneReliabilityList(report: r, grid: profile.grid, recalibrate: true)
                }
            }
        }
        .sheet(isPresented: $showGuide) { TapGuideSheet() }
    }
}

private struct Tip: View {
    let symbol: String, text: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor)
            Text(text).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74)
        .glassCard(cornerRadius: 16)
    }
}

struct CalibrationRunner: View {
    @Environment(AppModel.self) private var model
    @State private var showSignal = false
    @State private var showGuide = false

    var body: some View {
        if let s = model.calibration {
            let grid = s.grid
            VStack(alignment: .leading, spacing: 16) {
                // Instruction bar
                HStack(alignment: .center, spacing: 16) {
                    ProgressRing(value: s.progress)
                        .frame(width: 52, height: 52)
                        .overlay(Text("\(s.samples.count)").font(.callout.bold().monospacedDigit()))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.phase == .refining ? "A few more taps" : "Tap \(s.samples.count + 1) of \(s.totalRequired)")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        if let z = s.currentZone {
                            Text(instruction(grid, z)).font(.title.bold())
                                .contentTransition(.opacity)
                                .animation(.snappy, value: z)
                            if s.isNearHinge(z) {
                                Text("Near the hinge — flick a little firmer").font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                    if let z = s.currentZone, s.remainingInVisit > 0 {
                        VStack(spacing: 0) {
                            Text("\(s.remainingInVisit)").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                                .contentTransition(.numericText())
                            Text("more here").font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("\(s.remainingInVisit) more taps on \(grid.name(of: z))")
                    }
                }
                .padding(16)
                .glassCard(cornerRadius: 22)

                if s.phase == .refining {
                    Text("Some zones' taps didn't agree with each other yet — a few more there will make them reliable.")
                        .font(.callout).foregroundStyle(.secondary)
                }

                if grid.isRegions {
                    // The whole Mac, inclined: the target dot sits on the display's frame or on the deck.
                    MacBookView(grid: grid, target: s.currentZone, flash: model.flash, showLabels: false)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                } else if let z = s.currentZone, grid.isBody(z) {
                    // Palm rests: the keyboard deck from above is what matters; the lid would only push it off screen.
                    DeckView(grid: grid, zones: [], selected: nil, target: z, flash: model.flash, showLabels: false, compact: false, onSelect: nil)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                } else {
                    MacBookView(grid: grid, target: s.currentZone, flash: model.flash, showLabels: false, showDeck: false)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }

                FeedbackLine(feedback: model.calibrationFeedback?.feedback, palmRest: s.currentZone.map(grid.isBody) ?? false)
                    .id(model.calibrationFeedback?.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.95).combined(with: .opacity), removal: .opacity))
                    .animation(.snappy, value: model.calibrationFeedback?.id)

                HStack(spacing: 8) {
                    ForEach(Array(grid.zones), id: \.self) { z in
                        let n = s.count(for: z), needed = s.zonesToCollect.contains(z)
                        HStack(spacing: 5) {
                            Image(systemName: !needed || n >= 5 ? "checkmark.circle.fill" : s.currentZone == z ? "smallcircle.filled.circle" : "circle")
                                .foregroundStyle(!needed || n >= 5 ? Color.green : s.currentZone == z ? Color.accentColor : .secondary)
                            Text(grid.name(of: z)).lineLimit(1)
                        }
                        .font(.caption)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glassChip(tint: s.currentZone == z ? Color.accentColor.opacity(0.25) : nil)
                    }
                }
                .glassGroup(spacing: 8)
                .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    Button { model.undoCalibrationTap() } label: { Label("Undo Last Tap", systemImage: "arrow.uturn.backward") }
                        .disabled(!s.canUndo)
                        .keyboardShortcut("z", modifiers: .command)
                    Button { showGuide = true } label: { Label("How to Tap", systemImage: "questionmark.circle") }
                    Toggle(isOn: model.binding(\.calibrationSounds)) { Label("Sounds", systemImage: "speaker.wave.2") }
                        .toggleStyle(.button)
                    Spacer()
                    if s.phase == .refining { Button("Finish Now") { model.finishCalibrationEarly() } }
                    Button("Cancel", role: .cancel) { model.cancelCalibration() }
                }
                .glassButton()

                DisclosureGroup("Show motion signal", isExpanded: $showSignal) {
                    WaveformView(pipeline: model.pipeline)
                    Text("Each tap is a spike above the dashed line. Typing or bumps make smaller, faster wiggles.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if model.sensorState != .running {
                    Label("The motion sensor isn't running — taps can't be measured.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            .sheet(isPresented: $showGuide) { TapGuideSheet() }
        }
    }

    private func instruction(_ grid: ZoneGrid, _ z: Int) -> String {
        if grid.isRegions, let r = TapRegion(rawValue: z) { return r.instruction }
        return grid.isBody(z) ? "Tap the \(grid.name(of: z).lowercased())" : "Tap the \(grid.name(of: z).lowercased()) edge"
    }
}

private struct ProgressRing: View {
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 6)
            Circle().trim(from: 0, to: max(0.02, min(1, value)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy, value: value)
        }
        .accessibilityLabel("Calibration \(Int(value * 100)) percent done")
    }
}

private struct FeedbackLine: View {
    let feedback: SampleFeedback?
    var palmRest = false
    var body: some View {
        HStack(spacing: 12) {
            if let f = feedback {
                Image(systemName: f.kind == .good ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                    .foregroundStyle(f.kind == .good ? .green : .orange).font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.title).font(.headline)
                    if !f.detail.isEmpty { Text(f.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer()
                if f.kind == .good {
                    QualityMeter(value: f.quality).frame(width: 80)
                }
            } else {
                Image(systemName: "hand.tap").font(.title).foregroundStyle(Color.accentColor)
                Text(palmRest ? "Tap the aluminium on the blue dot with a fingertip when you're ready." : "Flick the edge next to the blue dot when you're ready.").font(.headline)
                Spacer()
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 18, tint: feedback.map { $0.kind == .good ? Color.green.opacity(0.12) : Color.orange.opacity(0.15) })
        .accessibilityElement(children: .combine)
    }
}

struct QualityMeter: View {
    let value: Double
    var tint: Color? = nil
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(tint ?? (value > 0.75 ? Color.green : value > 0.45 ? Color.yellow : Color.orange))
                    .frame(width: g.size.width * max(0.05, min(1, value)))
            }
        }
        .frame(height: 6)
        .accessibilityLabel("Quality \(Int(value * 100)) percent")
    }
}

struct ZoneReliabilityList: View {
    @Environment(AppModel.self) private var model
    let report: CalibrationReport
    let grid: ZoneGrid
    var recalibrate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(grid.zones).filter { !grid.isRegions || report.zoneReliability[$0] != nil }, id: \.self) { z in
                let r = report.zoneReliability[z] ?? 0
                HStack {
                    Text(grid.name(of: z)).frame(width: 110, alignment: .leading)
                    QualityMeter(value: r).frame(width: 140)
                    Text("\(Int((r * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    if r < 0.8 { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    Spacer()
                    if recalibrate {
                        Button(grid.isRegions ? "Teach Again" : "Recalibrate") {
                            if let region = TapRegion(rawValue: z), grid.isRegions { model.startRegionCalibration([region]) } else { model.startCalibration(zones: [z]) }
                        }
                            .controlSize(.small)
                            .disabled(model.sensorState != .running)
                    }
                }
            }
        }
    }
}

struct CalibrationSummary: View {
    @Environment(AppModel.self) private var model
    let report: CalibrationReport
    let profile: Profile
    var grid: ZoneGrid? = nil
    var onDone: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(grid?.isRegions == true ? "Taps learned" : report.weakZones.isEmpty ? "Calibration complete" : "Calibration saved",
                  systemImage: report.weakZones.isEmpty ? "checkmark.seal.fill" : "checkmark.seal")
                .font(.title2.bold()).foregroundStyle(report.weakZones.isEmpty ? .green : .primary)
            Text("When each calibration tap is held back and the rest are used to recognise it, LapTap gets \(Int((report.overall * 100).rounded()))% right. That's a good estimate of everyday accuracy for taps like these.")
                .fixedSize(horizontal: false, vertical: true)
            ZoneReliabilityList(report: report, grid: grid ?? profile.grid, recalibrate: !report.weakZones.isEmpty)
            if !report.weakZones.isEmpty {
                Text(grid?.isRegions == true
                     ? "Places under 80% get confused with another place. Teaching them again with taps right on the dot usually helps; switching off a place you don't need helps most."
                     : "Zones under 80% are often confused with a neighbour. Recalibrating them with taps closer to the dot usually helps; choosing fewer zones helps most.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Done") { model.dismissCalibrationSummary(); onDone?() }.glassButton(prominent: true)
                if onDone == nil {
                    Button("Test Taps") { model.dismissCalibrationSummary(); model.setTestMode(true); WindowRouter.shared.show(.zones) }.glassButton()
                }
            }
        }
    }
}
