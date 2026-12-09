import LidSenseCore
import SwiftUI

struct ProfilesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Profile?
    @State private var confirmDelete: Profile?

    static let symbols = ["desktopcomputer", "figure.seated.side", "sofa.fill", "bed.double.fill", "airplane", "tram.fill",
                          "cup.and.saucer.fill", "building.2.fill", "house.fill", "books.vertical.fill", "music.note", "gamecontroller.fill"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Each profile has its own calibration, zones, actions and sensitivity — taps feel different on a desk than on your lap or a sofa cushion. Switch from the menu bar.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(model.profiles) { p in row(p) }
                HStack {
                    Button("New Profile…") { editing = Profile(name: model.uniqueName("New Profile"), symbol: "house.fill") }
                    Spacer()
                }
            }
            .padding(24)
        }
        .background(AppBackdrop())
        .sheet(item: $editing) { p in ProfileEditor(profile: p) }
        .confirmationDialog("Delete \(confirmDelete?.name ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let p = confirmDelete { model.deleteProfile(p.id) }; confirmDelete = nil }
        } message: { Text("Its calibration and zone settings will be removed. This can't be undone.") }
    }

    private func row(_ p: Profile) -> some View {
        let active = p.id == model.settings.activeProfileID
        return HStack(spacing: 14) {
            Image(systemName: p.symbol).font(.title2).frame(width: 36).foregroundStyle(active ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(p.name).font(.headline)
                    if active { Text("Active").font(.caption).padding(.horizontal, 6).padding(.vertical, 1).glassChip(tint: Color.accentColor.opacity(0.3)) }
                }
                Text(detail(p)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !active { Button("Use") { model.activate(p.id) }.disabled(model.isCalibrating) }
            Menu {
                Button("Edit…") { editing = p }
                Button("Duplicate") { model.addProfile(name: "\(p.name) Copy", symbol: p.symbol, copying: p) }
                Divider()
                Button("Delete…", role: .destructive) { confirmDelete = p }.disabled(model.profiles.count < 2)
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
        }
        .padding(14)
        .glassCard(tint: active ? Color.accentColor.opacity(0.12) : nil)
    }

    private func detail(_ p: Profile) -> String {
        var parts = p.style == .gestures ? [] : [p.grid.title + " zones"]
        if p.style == .gestures {
            parts.append("\(p.gestures.activeRegions.count) tap places, " + (p.gestures.isReady ? "taught" : "not taught yet"))
        } else if p.isCalibrated, let r = p.calibration?.report { parts.append("calibrated, \(Int((r.overall * 100).rounded()))% consistent") } else { parts.append("not calibrated") }
        parts.append("sensitivity \(Int((p.sensitivity * 100).rounded()))%")
        return parts.joined(separator: " · ")
    }
}

/// Create or edit a profile's name and symbol. New profiles can start from a copy of another.
struct ProfileEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    @State private var copyFrom: UUID?

    private var isNew: Bool { !model.profiles.contains { $0.id == profile.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Profile" : "Edit Profile").font(.title3.bold())
            TextField("Name", text: $profile.name)
            Text("Symbol").font(.subheadline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36)), count: 6)) {
                ForEach(ProfilesView.symbols, id: \.self) { s in
                    Button { profile.symbol = s } label: {
                        Image(systemName: s).frame(width: 30, height: 30)
                            .background(profile.symbol == s ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s)
                }
            }
            if isNew {
                Picker("Start from", selection: $copyFrom) {
                    Text("Empty (calibrate from scratch)").tag(UUID?.none)
                    ForEach(model.profiles) { Text("Copy of \($0.name)").tag(UUID?.some($0.id)) }
                }
                Text("Copying keeps the calibration and actions — handy when the new place is similar.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Create" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func save() {
        if isNew {
            let source = copyFrom.flatMap { id in model.profiles.first { $0.id == id } }
            model.addProfile(name: profile.name, symbol: profile.symbol, copying: source)
        } else {
            let name = profile.name.trimmingCharacters(in: .whitespaces), symbol = profile.symbol
            let original = model.profiles.first { $0.id == profile.id }?.name
            let finalName = name == original ? name : model.uniqueName(name)
            model.updateProfile(profile.id) { $0.name = finalName; $0.symbol = symbol }
        }
        dismiss()
    }
}
