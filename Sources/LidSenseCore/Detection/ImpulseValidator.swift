import Foundation

/// Physics checks that separate a lid tap from other motion *without any training data*.
///
/// Measured on 60 real fingertip taps (M3 MacBook Air, reference fixture): a lid tap rocks the machine on
/// its hinge at ~5–10 Hz (>98 % of gyro energy below 20 Hz), with a gyro/accel ratio of 61–196 °/s per g.
/// Typing and trackpad clicks are short, high-frequency and accelerometer-heavy; desk knocks are
/// translational (accelerometer-heavy); carrying or tilting the laptop is a slow, sustained rotation.
public struct ValidatorConfig: Codable, Equatable, Sendable {
    /// Minimum peak gyro (°/s) / peak accel (g). Real taps: 61–196. Desk knocks are accel-heavy (modelled p50 ≈ 22).
    public var minTorqueRatio: Double = 40
    /// Maximum ratio: a rotation with no impact at all (adjusting the lid, lap sway) is not a tap.
    public var maxTorqueRatio: Double = 450
    /// Maximum effective frequency (Hz) of the gyro response. Real taps: max 34.6 Hz in an 80 ms window (p95 20). Real typing/clicks: 40–100 Hz.
    public var maxEffectiveFrequency: Double = 38
    /// Peak motion in the 200 ms before the onset, as a fraction of the tap's own peak.
    public var maxPreMotionRatio: Double = 0.4
    /// Sustained, bias-free rotation rate (°/s, < 1.5 Hz) above which the laptop is being moved.
    /// Simulated taps p95 ≈ 1.0; movement p50 ≈ 4.3. Needs confirmation on hardware (see docs).
    public var maxSlowRotation: Double = 2.5
    /// Minimum peak twist (°/s). Learned from calibration taps; 0 disables.
    public var minPeak: Double = 0

    public init() {}
}

public enum RejectionReason: String, Codable, Sendable, CaseIterable {
    case translational = "Bump, not a tap"          // accel-heavy: desk knock, click
    case highFrequency = "Vibration, not a tap"     // typing buzz, speaker, fan
    case alreadyMoving = "Laptop was already moving"
    case carried = "Laptop is being moved"
    case tooSoft = "Too soft"
    case inputActivity = "Typing or clicking"
    case lidMoving = "Lid is moving"
    case unfamiliar = "Unfamiliar tap"
    case uncertain = "Not sure which zone"
    case notATap = "Smooth motion, not a tap"
    case zoneOff = "Zone is turned off"
    case deskKnock = "Knock on the desk, not a tap"
}

public struct ValidationMeasures: Codable, Sendable, Equatable {
    public var peakGyro: Double
    public var peakAccel: Double
    public var torqueRatio: Double
    public var effectiveFrequency: Double
    public var preMotionRatio: Double
    public var slowRotation: Double
}

public enum ImpulseValidator {
    /// Effective frequency from the ratio of first-difference energy to signal energy:
    /// for a sinusoid at f, E[Δx²]/E[x²] = (2 sin(πf/fs))². Cheap, allocation-free spectral centroid proxy.
    public static func effectiveFrequency(_ x: ArraySlice<Vec3>, sampleRate: Double) -> Double {
        guard x.count > 2 else { return 0 }
        var e = 0.0, d = 0.0
        var prev = x[x.startIndex]
        for v in x {
            e += (v * v).sum()
            let dv = v - prev
            d += (dv * dv).sum()
            prev = v
        }
        guard e > 0 else { return 0 }
        let r = min(1, 0.5 * (d / e).squareRoot())
        return sampleRate / Double.pi * asin(r)
    }

    public static func measure(_ w: TapWindow, preMotion: Double, slowRotation: Double) -> ValidationMeasures {
        let pg = w.peakGyro, pa = w.peakAccel
        let start = max(0, w.onset() - 8)
        return ValidationMeasures(
            peakGyro: pg, peakAccel: pa,
            torqueRatio: pg / max(pa, 0.004),
            effectiveFrequency: effectiveFrequency(w.gyro[start...], sampleRate: w.sampleRate),
            preMotionRatio: preMotion / max(pg, 1e-6),
            slowRotation: slowRotation)
    }

    public static func check(_ m: ValidationMeasures, _ c: ValidatorConfig) -> RejectionReason? {
        if m.slowRotation > c.maxSlowRotation { return .carried }
        if m.preMotionRatio > c.maxPreMotionRatio { return .alreadyMoving }
        if m.torqueRatio < c.minTorqueRatio { return .translational }
        if m.torqueRatio > c.maxTorqueRatio { return .notATap }
        if m.effectiveFrequency > c.maxEffectiveFrequency { return .highFrequency }
        if c.minPeak > 0, m.peakGyro < c.minPeak { return .tooSoft }
        return nil
    }
}
