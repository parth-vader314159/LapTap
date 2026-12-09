import Foundation

/// Local, file-based persistence. Layout under the root (default `~/Library/Application Support/LapTap`):
///
///     settings.json                 AppSettings
///     profiles/<uuid>.json          one Profile each (including its calibration taps)
///     pending-calibration.json      an unfinished CalibrationSession, for resume
///
/// Writes are atomic (temp file + rename) and files are created user-read/write only (0600).
/// Nothing ever leaves the Mac.
public struct ConfigurationStore: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static var defaultRoot: URL {
        // Override for testing: LAPTAP_DATA_DIR=/some/folder
        if let dir = ProcessInfo.processInfo.environment["LAPTAP_DATA_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let root = base.appendingPathComponent("LapTap", isDirectory: true)
        migrate(from: base.appendingPathComponent(legacyFolderName, isDirectory: true), to: root)
        return root
    }

    /// The folder used before the app was renamed to LapTap.
    static let legacyFolderName = "LidSense"

    /// Moves settings and calibrations from the pre-rename folder, once: only if the new folder doesn't exist yet.
    static func migrate(from old: URL, to new: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return }
        try? fm.moveItem(at: old, to: new)
    }

    public enum StoreError: Error, LocalizedError {
        case corrupt(String, Error)
        public var errorDescription: String? {
            switch self { case .corrupt(let f, let e): "Could not read \(f): \(e.localizedDescription)" }
        }
    }

    private var profilesDir: URL { root.appendingPathComponent("profiles", isDirectory: true) }
    private var settingsURL: URL { root.appendingPathComponent("settings.json") }
    private var pendingURL: URL { root.appendingPathComponent("pending-calibration.json") }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .deferredToDate   // exact round-trip (ISO-8601 drops sub-seconds)
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .deferredToDate
        return d
    }()

    private func ensureDirs() throws {
        try FileManager.default.createDirectory(at: profilesDir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try ensureDirs()
        let data = try Self.encoder.encode(value)
        try data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try Self.decoder.decode(T.self, from: Data(contentsOf: url)) } catch { throw StoreError.corrupt(url.lastPathComponent, error) }
    }

    // MARK: Settings

    public func loadSettings() throws -> AppSettings { try read(AppSettings.self, from: settingsURL) ?? AppSettings() }
    public func save(_ s: AppSettings) throws { try write(s, to: settingsURL) }

    // MARK: Profiles

    public func loadProfiles() -> (profiles: [Profile], errors: [Error]) {
        var out: [Profile] = [], errors: [Error] = []
        let files = (try? FileManager.default.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" {
            do { if let p = try read(Profile.self, from: f) { out.append(p) } } catch {
                errors.append(error)
                // Keep the unreadable file for inspection instead of silently overwriting it later.
                try? FileManager.default.moveItem(at: f, to: f.appendingPathExtension("unreadable"))
            }
        }
        return (out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, errors)
    }

    public func save(_ p: Profile) throws { try write(p, to: profilesDir.appendingPathComponent("\(p.id.uuidString).json")) }

    public func delete(profile id: UUID) throws {
        let url = profilesDir.appendingPathComponent("\(id.uuidString).json")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    // MARK: Pending calibration

    public struct PendingCalibration: Codable, Sendable {
        public var profileID: UUID
        public var session: CalibrationSession
        public init(profileID: UUID, session: CalibrationSession) { self.profileID = profileID; self.session = session }
    }

    public func savePending(_ p: PendingCalibration?) throws {
        if let p { try write(p, to: pendingURL) } else if FileManager.default.fileExists(atPath: pendingURL.path) {
            try FileManager.default.removeItem(at: pendingURL)
        }
    }

    public func loadPending() -> PendingCalibration? { try? read(PendingCalibration.self, from: pendingURL) }
}
