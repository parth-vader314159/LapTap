import Foundation

/// Estimates the resting level of the filtered gyro magnitude so the trigger can sit a fixed factor above it.
public enum NoiseFloorSpec: Codable, Equatable, Sendable, CustomStringConvertible {
    /// RMS from an exponential average of energy (reference behaviour). `tau` seconds.
    case emaRMS(tau: Double)
    /// Running estimate of the `quantile` of |x| by stochastic approximation. Robust to sparse impulses:
    /// a tap occupying 5 % of the time cannot move a 0.8-quantile estimate, while typing that is
    /// *continuous* does raise it — which is exactly when the trigger should get stricter.
    case quantile(q: Double, tau: Double)

    public var description: String {
        switch self {
        case .emaRMS(let t): "EMA-RMS τ=\(fmt(t))s"
        case .quantile(let q, let t): "Q\(Int(q * 100)) τ=\(fmt(t))s"
        }
    }
}

public struct NoiseFloor: Sendable {
    public let spec: NoiseFloorSpec
    let sampleRate: Double
    private(set) public var level: Double = 0
    private var meanSquare: Double = 0
    private var warmCount = 0
    private let warmSamples: Int

    public init(_ spec: NoiseFloorSpec, sampleRate: Double) {
        self.spec = spec
        self.sampleRate = sampleRate
        warmSamples = Int(sampleRate * 0.5)
    }

    public var isWarm: Bool { warmCount >= warmSamples }

    /// Feed one magnitude. Callers skip updates while an event is in progress.
    public mutating func update(_ m: Double) {
        switch spec {
        case .emaRMS(let tau):
            if warmCount < warmSamples {
                warmCount += 1
                meanSquare += (m * m - meanSquare) / Double(warmCount)
            } else {
                // Clip a single update at 16x energy (4x amplitude) so one spike cannot inflate the floor.
                let clipped = min(m * m, 16 * max(meanSquare, 1e-9))
                meanSquare += (clipped - meanSquare) / (tau * sampleRate)
            }
            level = meanSquare.squareRoot()
        case .quantile(let q, let tau):
            if warmCount < warmSamples {
                // Warm-up: track the running mean magnitude as a starting point.
                warmCount += 1
                level += (m - level) / Double(warmCount)
                if warmCount == warmSamples { level = max(level * 1.2, 1e-4) }
                return
            }
            // Multiplicative step makes convergence speed independent of the absolute scale.
            let eta = 1 / (tau * sampleRate)
            if m > level { level *= 1 + eta * q / (1 - q) * 0.5 } else { level *= 1 - eta * 0.5 }
            level = max(level, 1e-4)
        }
    }
}
