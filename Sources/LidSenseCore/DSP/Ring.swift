import Foundation

/// Fixed-capacity history of timestamped 3-axis samples, addressed by absolute sample number.
/// Storage is allocated once; `append` never allocates.
public struct SampleRing: Sendable {
    public let capacity: Int
    private let mask: Int
    private var times: ContiguousArray<Double>
    private var values: ContiguousArray<Vec3>
    /// Number of samples ever appended; the newest has absolute index `count - 1`.
    public private(set) var count = 0

    public init(capacityPowerOfTwo: Int) {
        var c = 1
        while c < capacityPowerOfTwo { c <<= 1 }
        capacity = c
        mask = c - 1
        times = ContiguousArray(repeating: 0, count: c)
        values = ContiguousArray(repeating: .zero, count: c)
    }

    @inline(__always) public mutating func append(_ t: Double, _ v: Vec3) {
        times[count & mask] = t
        values[count & mask] = v
        count += 1
    }

    @inline(__always) public func contains(_ i: Int) -> Bool { i >= 0 && i < count && i >= count - capacity }
    @inline(__always) public func time(_ i: Int) -> Double { times[i & mask] }
    @inline(__always) public func value(_ i: Int) -> Vec3 { values[i & mask] }
    public var newestIndex: Int { count - 1 }

    /// Absolute index of the newest sample at or before `t` (binary search over the retained span).
    public func index(atOrBefore t: Double) -> Int? {
        guard count > 0 else { return nil }
        var lo = max(0, count - capacity), hi = count - 1
        if time(lo) > t { return nil }
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if time(mid) <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Largest magnitude over absolute indices [from, to].
    public func maxMagnitude(from: Int, to: Int) -> Double {
        var best = 0.0
        var i = max(from, count - capacity, 0)
        while i <= min(to, count - 1) {
            let v = value(i)
            best = max(best, (v * v).sum())
            i += 1
        }
        return best.squareRoot()
    }

    /// Copies values over [from, to] (clamped to what is retained).
    public func copy(from: Int, to: Int) -> [Vec3] {
        let lo = max(from, count - capacity, 0), hi = min(to, count - 1)
        guard hi >= lo else { return [] }
        return (lo...hi).map { value($0) }
    }
}
