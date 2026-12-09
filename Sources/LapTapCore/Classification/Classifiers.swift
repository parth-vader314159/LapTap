import Foundation

/// Deterministic RNG so evaluation and augmentation are reproducible.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    public mutating func gaussian() -> Double {
        let u1 = max(Double.random(in: 0..<1, using: &self), 1e-12), u2 = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

/// Per-feature z-scoring fitted on training data only.
public struct Standardizer: Codable, Sendable {
    public var mean: [Double], scale: [Double]

    public init(fit X: [[Double]]) {
        let d = X.first?.count ?? 0, n = Double(max(X.count, 1))
        var mu = [Double](repeating: 0, count: d)
        for x in X { for j in 0..<d { mu[j] += x[j] } }
        for j in 0..<d { mu[j] /= n }
        var v = [Double](repeating: 0, count: d)
        for x in X { for j in 0..<d { let e = x[j] - mu[j]; v[j] += e * e } }
        mean = mu
        scale = v.map { let s = ($0 / n).squareRoot(); return s > 1e-9 ? s : 1 }
    }

    public func transform(_ x: [Double]) -> [Double] {
        var out = x
        for j in 0..<x.count { out[j] = (x[j] - mean[j]) / scale[j] }
        return out
    }
}

@inline(__always) func sqDist(_ a: [Double], _ b: [Double]) -> Double {
    var s = 0.0
    for i in 0..<a.count { let d = a[i] - b[i]; s += d * d }
    return s
}

func softmax(_ s: [Double]) -> [Double] {
    let m = s.max() ?? 0
    let e = s.map { exp($0 - m) }
    let t = e.reduce(0, +)
    return e.map { $0 / t }
}

/// A trained classifier over standardised feature vectors.
public protocol ProbabilisticClassifier: Sendable {
    /// Class probabilities (sum to 1).
    func probabilities(_ z: [Double]) -> [Double]
    /// Distance of `z` from class `c` in the classifier's own metric (for open-set rejection).
    func distance(_ z: [Double], to c: Int) -> Double
}

public enum ClassifierKind: String, Codable, CaseIterable, Sendable {
    case nearestCentroid, knn, shrinkageLDA, logistic, template, ensemble

    public var title: String {
        switch self {
        case .nearestCentroid: "Nearest centroid"
        case .knn: "k-NN (k=3, distance-weighted)"
        case .shrinkageLDA: "Shrinkage LDA"
        case .logistic: "Logistic regression (L2)"
        case .template: "Template matching (NCC)"
        case .ensemble: "Ensemble (LDA + template)"
        }
    }
}

// MARK: - Nearest centroid

public struct NearestCentroid: ProbabilisticClassifier {
    public let centroids: [[Double]]
    let temperature: Double

    public init(Z: [[Double]], y: [Int], classes: Int) {
        let d = Z.first?.count ?? 0
        var c = [[Double]](repeating: [Double](repeating: 0, count: d), count: classes)
        var n = [Double](repeating: 0, count: classes)
        for (z, l) in zip(Z, y) { for j in 0..<d { c[l][j] += z[j] }; n[l] += 1 }
        centroids = c.indices.map { i in c[i].map { $0 / max(n[i], 1) } }
        // Scale logits by the typical within-class spread so probabilities are not degenerate.
        var within = 0.0
        for (z, l) in zip(Z, y) { within += sqDist(z, centroids[l]) }
        temperature = max(within / Double(max(Z.count, 1)), 1e-6)
    }

    public func probabilities(_ z: [Double]) -> [Double] { softmax(centroids.map { -sqDist(z, $0) / temperature }) }
    public func distance(_ z: [Double], to c: Int) -> Double { sqDist(z, centroids[c]).squareRoot() }
}

// MARK: - k nearest neighbours

public struct KNearest: ProbabilisticClassifier {
    let Z: [[Double]], y: [Int], classes: Int, k: Int

    public init(Z: [[Double]], y: [Int], classes: Int, k: Int = 3) {
        self.Z = Z; self.y = y; self.classes = classes; self.k = k
    }

    public func probabilities(_ z: [Double]) -> [Double] {
        let nearest = Z.indices.map { (sqDist(Z[$0], z).squareRoot(), y[$0]) }.sorted { $0.0 < $1.0 }.prefix(k)
        var votes = [Double](repeating: 1e-3, count: classes)  // small prior avoids hard 0/1
        for (d, c) in nearest { votes[c] += 1 / max(d, 1e-6) }
        let t = votes.reduce(0, +)
        return votes.map { $0 / t }
    }

    public func distance(_ z: [Double], to c: Int) -> Double {
        var best = Double.infinity
        for i in Z.indices where y[i] == c { best = min(best, sqDist(Z[i], z)) }
        return best.squareRoot()
    }

    /// Distance of each training point to its nearest *other* same-class point (its own distance is 0).
    public func leaveOneOutDistances(count: Int) -> [Double] {
        (0..<min(count, Z.count)).map { i in
            var best = Double.infinity
            for j in Z.indices where j != i && y[j] == y[i] { best = min(best, sqDist(Z[i], Z[j])) }
            return best.squareRoot()
        }
    }
}

// MARK: - Shrinkage LDA

/// Linear discriminant analysis with a pooled covariance shrunk towards its diagonal. With ~10–20 taps
/// per zone the full covariance is singular; shrinkage gives a well-conditioned Mahalanobis metric, which
/// also serves as a principled open-set distance.
public struct ShrinkageLDA: ProbabilisticClassifier {
    public let means: [[Double]]
    let chol: [[Double]]   // lower-triangular Cholesky factor of the shrunk covariance

    public init(Z: [[Double]], y: [Int], classes: Int, shrinkage: Double = 0.35) {
        let d = Z.first?.count ?? 0
        let nc = NearestCentroid(Z: Z, y: y, classes: classes)
        means = nc.centroids
        var S = [[Double]](repeating: [Double](repeating: 0, count: d), count: d)
        for (z, l) in zip(Z, y) {
            let m = means[l]
            for i in 0..<d {
                let ei = z[i] - m[i]
                for j in 0...i { S[i][j] += ei * (z[j] - m[j]) }
            }
        }
        let denom = Double(max(Z.count - classes, 1))
        for i in 0..<d { for j in 0...i { S[i][j] /= denom; S[j][i] = S[i][j] } }
        // Shrink towards the diagonal, plus a small ridge for numerical safety.
        for i in 0..<d {
            for j in 0..<d where i != j { S[i][j] *= (1 - shrinkage) }
            S[i][i] += 1e-3
        }
        chol = LinearAlgebra.cholesky(S)
    }

    public func mahalanobis2(_ z: [Double], _ m: [Double]) -> Double {
        let diff = zip(z, m).map { $0 - $1 }
        let w = LinearAlgebra.forwardSubstitute(chol, diff)
        return w.reduce(0) { $0 + $1 * $1 }
    }

    public func probabilities(_ z: [Double]) -> [Double] { softmax(means.map { -0.5 * mahalanobis2(z, $0) }) }
    public func distance(_ z: [Double], to c: Int) -> Double { mahalanobis2(z, means[c]).squareRoot() }
}

// MARK: - Logistic regression

/// Multinomial logistic regression, L2-regularised, full-batch gradient descent with Adam.
public struct LogisticRegression: ProbabilisticClassifier {
    var W: [[Double]], b: [Double]
    let fallback: NearestCentroid

    public init(Z: [[Double]], y: [Int], classes: Int, lambda: Double = 0.05, iterations: Int = 400) {
        let n = Z.count, d = Z.first?.count ?? 0
        W = [[Double]](repeating: [Double](repeating: 0, count: d), count: classes)
        b = [Double](repeating: 0, count: classes)
        fallback = NearestCentroid(Z: Z, y: y, classes: classes)
        var mW = W, vW = W, mb = b, vb = b
        let lr = 0.05, b1 = 0.9, b2 = 0.999
        var logits = [Double](repeating: 0, count: classes)
        for step in 1...iterations {
            var gW = [[Double]](repeating: [Double](repeating: 0, count: d), count: classes)
            var gb = [Double](repeating: 0, count: classes)
            for i in 0..<n {
                for c in 0..<classes {
                    var s = b[c]
                    for j in 0..<d { s += W[c][j] * Z[i][j] }
                    logits[c] = s
                }
                let p = softmax(logits)
                for c in 0..<classes {
                    let err = p[c] - (y[i] == c ? 1 : 0)
                    gb[c] += err
                    for j in 0..<d { gW[c][j] += err * Z[i][j] }
                }
            }
            let c1 = 1 - pow(b1, Double(step)), c2 = 1 - pow(b2, Double(step))
            for c in 0..<classes {
                for j in 0..<d {
                    let g = gW[c][j] / Double(n) + lambda * W[c][j]
                    mW[c][j] = b1 * mW[c][j] + (1 - b1) * g
                    vW[c][j] = b2 * vW[c][j] + (1 - b2) * g * g
                    W[c][j] -= lr * (mW[c][j] / c1) / ((vW[c][j] / c2).squareRoot() + 1e-8)
                }
                let g = gb[c] / Double(n)
                mb[c] = b1 * mb[c] + (1 - b1) * g
                vb[c] = b2 * vb[c] + (1 - b2) * g * g
                b[c] -= lr * (mb[c] / c1) / ((vb[c] / c2).squareRoot() + 1e-8)
            }
        }
    }

    public func probabilities(_ z: [Double]) -> [Double] {
        softmax((0..<W.count).map { c in zip(W[c], z).reduce(b[c]) { $0 + $1.0 * $1.1 } })
    }
    public func distance(_ z: [Double], to c: Int) -> Double { fallback.distance(z, to: c) }
}

// MARK: - Template matching

/// Location-template matching: each zone's mean peak-normalised gyro waveform; a tap scores the best
/// normalised cross-correlation within ±`maxLag` samples. Works on raw waveforms, not feature vectors.
public struct TemplateMatcher: Sendable {
    public let templates: [[Vec3]]
    let maxLag: Int
    let sharpness: Double

    public init(windows: [[Vec3]], y: [Int], classes: Int, maxLag: Int = 4, sharpness: Double = 12) {
        let len = windows.first?.count ?? 0
        var t = [[Vec3]](repeating: [Vec3](repeating: .zero, count: len), count: classes)
        var n = [Double](repeating: 0, count: classes)
        for (w, c) in zip(windows, y) { for i in 0..<len { t[c][i] += w[i] }; n[c] += 1 }
        templates = t.indices.map { c in t[c].map { $0 / max(n[c], 1) } }
        self.maxLag = maxLag
        self.sharpness = sharpness
    }

    public static func ncc(_ a: [Vec3], _ b: [Vec3], lag: Int) -> Double {
        var ab = 0.0, aa = 0.0, bb = 0.0
        for i in 0..<a.count {
            let j = i + lag
            guard j >= 0, j < b.count else { continue }
            ab += (a[i] * b[j]).sum(); aa += (a[i] * a[i]).sum(); bb += (b[j] * b[j]).sum()
        }
        return ab / max((aa * bb).squareRoot(), 1e-12)
    }

    public func similarities(_ w: [Vec3]) -> [Double] {
        templates.map { t in (-maxLag...maxLag).map { TemplateMatcher.ncc(w, t, lag: $0) }.max() ?? 0 }
    }

    public func probabilities(_ w: [Vec3]) -> [Double] { softmax(similarities(w).map { $0 * sharpness }) }
}
