import Foundation

/// A 3-axis sample on the shared host clock (seconds, mach_absolute_time based).
public typealias Vec3 = SIMD3<Double>

/// Anything that filters a 3-axis stream one sample at a time without allocating.
public protocol Filter3 {
    mutating func process(_ x: Vec3) -> Vec3
    mutating func reset()
}

/// First-order RC high-pass (the reference implementation's filter). 6 dB/octave.
public struct OnePoleHighPass3: Filter3, Sendable {
    let a: Double
    var prevIn: Vec3? = nil
    var prevOut = Vec3.zero

    public init(cutoff: Double, sampleRate: Double) {
        let rc = 1 / (2 * Double.pi * cutoff)
        a = rc / (rc + 1 / sampleRate)
    }

    public mutating func process(_ x: Vec3) -> Vec3 {
        let p = prevIn ?? x
        let y = a * (prevOut + x - p)
        prevIn = x
        prevOut = y
        return y
    }

    public mutating func reset() { prevIn = nil; prevOut = .zero }
}

/// Second-order IIR section (RBJ cookbook coefficients), transposed direct form II, 3 axes in SIMD.
public struct Biquad3: Filter3, Sendable {
    public let b0, b1, b2, a1, a2: Double
    var z1 = Vec3.zero, z2 = Vec3.zero
    var primed = false

    public enum Kind { case lowPass, highPass }

    public init(_ kind: Kind, cutoff: Double, sampleRate: Double, q: Double = 1 / 2.squareRoot()) {
        let w0 = 2 * Double.pi * min(cutoff, sampleRate * 0.45) / sampleRate
        let alpha = sin(w0) / (2 * q), c = cos(w0)
        let a0 = 1 + alpha
        switch kind {
        case .lowPass:
            b0 = (1 - c) / 2 / a0; b1 = (1 - c) / a0; b2 = (1 - c) / 2 / a0
        case .highPass:
            b0 = (1 + c) / 2 / a0; b1 = -(1 + c) / a0; b2 = (1 + c) / 2 / a0
        }
        a1 = -2 * c / a0
        a2 = (1 - alpha) / a0
    }

    public mutating func process(_ x: Vec3) -> Vec3 {
        if !primed {
            // Start in steady state for a constant input so a sensor offset does not ring on start-up.
            primed = true
            let dcGain = (b0 + b1 + b2) / (1 + a1 + a2)
            let y = x * dcGain
            z1 = y - x * b0
            z2 = x * b2 - y * a2
        }
        let y = x * b0 + z1
        z1 = x * b1 - y * a1 + z2
        z2 = x * b2 - y * a2
        return y
    }

    public mutating func reset() { z1 = .zero; z2 = .zero; primed = false }
}

/// A cascade of biquads: e.g. 2nd-order Butterworth high-pass followed by 2nd-order low-pass.
public struct BandPass3: Filter3, Sendable {
    var hp: Biquad3
    var lp: Biquad3?

    public init(low: Double, high: Double?, sampleRate: Double) {
        hp = Biquad3(.highPass, cutoff: low, sampleRate: sampleRate)
        lp = high.map { Biquad3(.lowPass, cutoff: $0, sampleRate: sampleRate) }
    }

    public mutating func process(_ x: Vec3) -> Vec3 {
        let h = hp.process(x)
        if lp == nil { return h }
        return lp!.process(h)
    }

    public mutating func reset() { hp.reset(); lp?.reset() }
}

/// Type-erased filter choice so detector variants are configurable data, not code.
public enum FilterSpec: Codable, Equatable, Sendable, CustomStringConvertible {
    case onePoleHighPass(cutoff: Double)
    case bandPass(low: Double, high: Double?)

    public func make(sampleRate: Double) -> AnyFilter3 {
        switch self {
        case .onePoleHighPass(let c): .onePole(OnePoleHighPass3(cutoff: c, sampleRate: sampleRate))
        case .bandPass(let l, let h): .band(BandPass3(low: l, high: h, sampleRate: sampleRate))
        }
    }

    public var description: String {
        switch self {
        case .onePoleHighPass(let c): "HP1 \(fmt(c)) Hz"
        case .bandPass(let l, let h): h.map { "BP2 \(fmt(l))–\(fmt($0)) Hz" } ?? "HP2 \(fmt(l)) Hz"
        }
    }
}

/// Enum dispatch keeps the per-sample call monomorphic (no existential boxing in the hot path).
public enum AnyFilter3: Filter3, Sendable {
    case onePole(OnePoleHighPass3)
    case band(BandPass3)

    public mutating func process(_ x: Vec3) -> Vec3 {
        switch self {
        case .onePole(var f): let y = f.process(x); self = .onePole(f); return y
        case .band(var f): let y = f.process(x); self = .band(f); return y
        }
    }

    public mutating func reset() {
        switch self {
        case .onePole(var f): f.reset(); self = .onePole(f)
        case .band(var f): f.reset(); self = .band(f)
        }
    }
}

func fmt(_ x: Double) -> String {
    x == x.rounded() ? String(Int(x)) : String(format: "%.1f", x)
}
