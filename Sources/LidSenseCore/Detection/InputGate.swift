import Foundation

/// Suppresses candidate taps that coincide with keyboard, click or scroll input.
///
/// Typing and clicking shake the laptop; the OS knows exactly when they happened (listen-only event tap,
/// or the permission-free system counters). Times are host-clock seconds, the same clock as sensor reports.
public struct InputGate: Codable, Equatable, Sendable {
    /// Ignore a tap if input happened this long before the trigger…
    public var before: Double = 0.3
    /// …or this long after it (bounded by the decision delay: later events have not arrived yet).
    public var after: Double = 0.06
    public init(before: Double = 0.3, after: Double = 0.06) { self.before = before; self.after = after }

    /// `times` sorted ascending.
    public func blocks(trigger t: Double, times: [Double]) -> Bool {
        // Binary search for the first event ≥ t − before.
        var lo = 0, hi = times.count
        while lo < hi { let m = (lo + hi) / 2; if times[m] < t - before { lo = m + 1 } else { hi = m } }
        return lo < times.count && times[lo] <= t + after
    }
}

/// Thread-safe rolling log of recent input times, fed by the OS monitor and read by the engine.
public final class InputLog: @unchecked Sendable {
    private let lock = NSLock()
    private var times: [Double] = []

    public init() {}

    public func record(_ t: Double) {
        lock.lock()
        defer { lock.unlock() }
        if let last = times.last, t < last { times.append(t); times.sort() } else { times.append(t) }
        if times.count > 512 { times.removeFirst(times.count - 256) }
    }

    public func snapshot(since: Double) -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return times.filter { $0 >= since }
    }
}
