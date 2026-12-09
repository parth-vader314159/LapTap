import Foundation

/// Loader for the reference project's recorded tap fixture (`dataset_2x2.json`: 60 fingertip taps,
/// 15 per zone, M3 MacBook Air, 2×2 grid). Each window is 160 samples at 800 Hz of 1st-order 5 Hz
/// high-passed gyro (°/s) and accel (g), with the trigger at index 24.
///
/// This is real, third-party recorded data. It is not redistributed with LidSense; fetch it with
/// `scripts/fetch-reference-data.sh`.
public enum ReferenceDataset {
    struct File: Decodable {
        struct Grid: Decodable { let rows: Int; let cols: Int }
        struct Sample: Decodable { let id: Int; let label: String; let lid: Int?; let g: [[Double]]; let a: [[Double]] }
        let grid: Grid
        let samples: [Sample]
    }

    public static func load(_ url: URL) throws -> (grid: ZoneGrid, samples: [TrainingSample], ids: [Int]) {
        let f = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        var out: [TrainingSample] = []
        var ids: [Int] = []
        for s in f.samples {
            guard s.label.hasPrefix("z"), let zone = Int(s.label.dropFirst()) else { continue }
            let w = TapWindow(gyro: s.g.map { Vec3($0[0], $0[1], $0[2]) }, accel: s.a.map { Vec3($0[0], $0[1], $0[2]) },
                              trigger: 24, sampleRate: 800)
            out.append(TrainingSample(zone: zone, window: w))
            ids.append(s.id)
        }
        return (ZoneGrid(rows: f.grid.rows, cols: f.grid.cols), out, ids)
    }

    /// Default search locations (repo `data/reference/`, then the working directory).
    public static func locate() -> URL? {
        let candidates = ["data/reference/dataset_2x2.json", "dataset_2x2.json"]
        return candidates.map { URL(fileURLWithPath: $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
