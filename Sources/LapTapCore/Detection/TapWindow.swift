import Foundation

public enum SensorKind: UInt8, Codable, Sendable { case accel = 0, gyro = 1 }

/// One sensor report as delivered by the hardware (or a recording).
public struct MotionSample: Sendable, Equatable {
    public var kind: SensorKind
    public var t: Double
    public var v: Vec3
    public init(_ kind: SensorKind, t: Double, v: Vec3) { self.kind = kind; self.t = t; self.v = v }
}

/// The signal around one candidate tap, in the "wide" band (high-passed only) used for features.
/// `gyro` and `accel` are sample-aligned; index `trigger` is where the detector fired.
public struct TapWindow: Codable, Sendable, Equatable {
    public var gyro: [Vec3]     // °/s
    public var accel: [Vec3]    // g
    public var trigger: Int
    public var sampleRate: Double

    public init(gyro: [Vec3], accel: [Vec3], trigger: Int, sampleRate: Double) {
        self.gyro = gyro
        self.accel = accel
        self.trigger = trigger
        self.sampleRate = sampleRate
    }

    public var count: Int { gyro.count }

    /// Truncate to `post` seconds after the trigger (used to measure accuracy versus decision latency).
    public func truncated(post: Double) -> TapWindow {
        let end = min(gyro.count, trigger + Int((post * sampleRate).rounded()) + 1)
        return TapWindow(gyro: Array(gyro[..<end]), accel: Array(accel[..<min(end, accel.count)]),
                         trigger: trigger, sampleRate: sampleRate)
    }

    /// Whether the window reaches `post` seconds after the trigger (half a sample of slack).
    public func covers(post: Double) -> Bool {
        Double(gyro.count - 1 - trigger) / sampleRate + 0.5 / sampleRate >= post
    }

    public var gyroMagnitude: [Double] { gyro.map { ($0 * $0).sum().squareRoot() } }
    public var accelMagnitude: [Double] { accel.map { ($0 * $0).sum().squareRoot() } }
    public var peakGyro: Double { gyroMagnitude.max() ?? 0 }
    public var peakAccel: Double { accelMagnitude.max() ?? 0 }

    /// Where the tap starts: first sample at `fraction` of the window's peak twist, searching from
    /// `pre` samples before the trigger. Independent of the trigger level, so of the noise floor.
    public func onset(fraction: Double = 0.25) -> Int {
        let m = gyroMagnitude
        guard let peak = m.max(), peak > 0 else { return trigger }
        return m.firstIndex { $0 >= fraction * peak } ?? trigger
    }
}
