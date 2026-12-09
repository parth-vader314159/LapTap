import Foundation

/// Just enough dense linear algebra for d ≤ ~50 (feature covariance). No dependencies.
enum LinearAlgebra {
    /// Lower-triangular L with L Lᵀ = A for symmetric positive-definite A. Non-PD pivots are clamped.
    static func cholesky(_ A: [[Double]]) -> [[Double]] {
        let n = A.count
        var L = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n {
            for j in 0...i {
                var s = A[i][j]
                for k in 0..<j { s -= L[i][k] * L[j][k] }
                if i == j { L[i][j] = max(s, 1e-9).squareRoot() } else { L[i][j] = s / L[j][j] }
            }
        }
        return L
    }

    /// Solves L w = b for lower-triangular L.
    static func forwardSubstitute(_ L: [[Double]], _ b: [Double]) -> [Double] {
        var w = b
        for i in 0..<b.count {
            var s = b[i]
            for k in 0..<i { s -= L[i][k] * w[k] }
            w[i] = s / L[i][i]
        }
        return w
    }
}
