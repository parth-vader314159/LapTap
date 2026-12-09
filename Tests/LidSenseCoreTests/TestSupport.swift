import Foundation
@testable import LidSenseCore

/// Synthetic taps shaped like the real ones (see docs/02): a ~7 Hz pitch rocking about the hinge (x axis)
/// plus an early roll/yaw twist whose sign follows the column and whose pitch build-up follows the row.
/// Used only for hardware-independent unit tests; accuracy claims come from real data in lidbench.
enum Synth {
    static func tapWindow(zone: Int, grid: ZoneGrid, strength: Double = 7, seed: UInt64, sampleRate: Double = 800,
                          post: Double = 0.17) -> TapWindow {
        var rng = SplitMix64(seed: seed &* 7919 &+ UInt64(zone) &* 104_729)
        let row = Double(grid.row(of: zone)), col = Double(grid.col(of: zone))
        let lr = grid.cols == 1 ? 0 : (col / Double(grid.cols - 1)) * 2 - 1      // −1 left … +1 right
        let tb = grid.rows == 1 ? 0 : row / Double(grid.rows - 1)                // 0 top … 1 bottom
        let pre = 24, n = pre + Int(post * sampleRate) + 1
        let gain = strength * Double.random(in: 0.8...1.2, using: &rng)
        let jitter = Double.random(in: -0.002...0.002, using: &rng)
        var g = [Vec3](repeating: .zero, count: n), a = [Vec3](repeating: .zero, count: n)
        for i in 0..<n {
            let t = Double(i - pre) / sampleRate + jitter
            var v = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.08
            var acc = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008
            if t >= 0 {
                let delay = 0.01 * tb
                let pitch = -sin(2 * .pi * 7 * max(0, t - delay)) * exp(-t / 0.25) * (1 - 0.45 * tb)
                let early = exp(-pow((t - 0.025) / 0.012, 2))
                v += Vec3(pitch, 0.35 * lr * early, 0.2 * lr * early) * gain
                acc += Vec3(0, 0, 0.06 * (0.6 + 0.6 * tb) * exp(-t / 0.03) * sin(2 * .pi * 25 * t)) * (gain / 7)
            }
            g[i] = v
            a[i] = acc
        }
        return TapWindow(gyro: g, accel: a, trigger: pre, sampleRate: sampleRate)
    }

    /// A palm-rest tap as modelled for tests: the base is jolted (accelerometer-heavy, little twist), with
    /// the left/right side showing in the sign of the small roll. Not derived from real body-tap data.
    static func bodyWindow(left: Bool, seed: UInt64, strength: Double = 1, sampleRate: Double = 800, post: Double = 0.08) -> TapWindow {
        var rng = SplitMix64(seed: seed &* 31 &+ (left ? 1 : 2))
        let pre = 24, n = pre + Int(post * sampleRate) + 1
        let gain = strength * Double.random(in: 0.8...1.2, using: &rng)
        let side = left ? -1.0 : 1.0
        var g = [Vec3](repeating: .zero, count: n), a = [Vec3](repeating: .zero, count: n)
        for i in 0..<n {
            let t = Double(i - pre) / sampleRate
            var v = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.08
            var acc = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008
            if t >= 0 {
                let d = exp(-t / 0.02)
                v += Vec3(0.6 * sin(2 * .pi * 18 * t), side * 0.9 * sin(2 * .pi * 30 * t), side * 0.4 * sin(2 * .pi * 30 * t)) * d * gain
                acc += Vec3(side * 0.02, 0, -0.12) * exp(-t / 0.008) * cos(2 * .pi * 40 * t) * gain
            }
            g[i] = v
            a[i] = acc
        }
        return TapWindow(gyro: g, accel: a, trigger: pre, sampleRate: sampleRate)
    }

    static func samples(grid: ZoneGrid, perZone: Int, seed: UInt64 = 1) -> [TrainingSample] {
        grid.zones.flatMap { z in (0..<perZone).map { i in
            TrainingSample(zone: z, window: tapWindow(zone: z, grid: grid, seed: seed &* 1000 &+ UInt64(i)))
        } }
    }

    /// High-frequency, accelerometer-heavy buzz (typing-like).
    static func buzzWindow(seed: UInt64) -> TapWindow {
        var rng = SplitMix64(seed: seed)
        let n = 160
        var g = [Vec3](repeating: .zero, count: n), a = [Vec3](repeating: .zero, count: n)
        for i in 24..<n {
            let t = Double(i - 24) / 800
            g[i] = Vec3(1, 0.5, 0.3) * 2 * exp(-t / 0.01) * sin(2 * .pi * 160 * t) + Vec3(rng.gaussian(), 0, 0) * 0.05
            a[i] = Vec3(0, 0, 0.05 * exp(-t / 0.008) * sin(2 * .pi * 220 * t))
        }
        return TapWindow(gyro: g, accel: a, trigger: 24, sampleRate: 800)
    }

    /// Continuous raw sensor stream with gentle noise, optionally containing taps at the given times.
    static func stream(seconds: Double, taps: [(t: Double, zone: Int)] = [], grid: ZoneGrid = .twoByTwo, seed: UInt64 = 3) -> [MotionSample] {
        var rng = SplitMix64(seed: seed)
        var out: [MotionSample] = []
        let fs = 800.0
        let windows = taps.enumerated().map { (i, tap) in (tap.t, tapWindow(zone: tap.zone, grid: grid, seed: UInt64(100 + i))) }
        for i in 0..<Int(seconds * fs) {
            let t = 100 + Double(i) / fs
            var g = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.06 + Vec3(0.2, -0.1, 0)
            var a = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008 + Vec3(0, 0, -1)
            for (tt, w) in windows {
                let k = Int(((t - 100 - tt) * fs).rounded()) + w.trigger
                if k >= 0 && k < w.count { g += w.gyro[k]; a += w.accel[k] }
            }
            out.append(MotionSample(.gyro, t: t, v: g))
            out.append(MotionSample(.accel, t: t + 0.0004, v: a))
        }
        return out
    }

    static var fixturesURL: URL { Bundle.module.url(forResource: "Fixtures", withExtension: nil)! }

    static func tempDir() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("lidsense-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func measures(peak: Double, freq: Double = 10, ratio: Double = 100, pre: Double = 0.05, slow: Double = 0.2) -> ValidationMeasures {
        ValidationMeasures(peakGyro: peak, peakAccel: peak / ratio, torqueRatio: ratio, effectiveFrequency: freq, preMotionRatio: pre, slowRotation: slow)
    }
}
