import Foundation

/// Builds labelled test streams by adding events onto a background.
///
/// HONESTY NOTE — what is real and what is modelled:
/// * Background: a real idle recording from this Mac when provided (`.hybrid`), otherwise synthetic
///   white noise + quantisation matched to published idle figures (`.simulated`).
/// * Taps: the *real* recorded tap windows passed in (e.g. the reference fixture), randomly rescaled ±40 %.
/// * Typing, trackpad, desk, movement, accidental and environment disturbances are **parametric models**
///   whose amplitudes and spectra are educated assumptions, deliberately set to overlap the tap region so the
///   test is hard. They are not measurements. Replace them with `lidrec negative …` recordings when available.
public struct Simulator {
    public struct Event {
        public var start: Double
        public var length: Double
        public var category: EventCategory
        public var zone: Int?
        /// The OS input event this physical action produces (keystroke, click), if any.
        public var osInput: InputEventRecord.Kind? = nil
        /// Additive contribution at time τ after `start` for each sensor.
        public var signal: (SensorKind, Double) -> Vec3
    }

    public var rng: SplitMix64
    public let sampleRate = 800.0

    public init(seed: UInt64) { rng = SplitMix64(seed: seed) }

    // MARK: Background

    /// Synthetic idle stream: gyro σ 0.06 °/s per axis with 0.061 °/s quantisation and a small bias;
    /// accel σ 0.0008 g on gravity. Gyro and accel run at slightly different rates like the hardware.
    public mutating func syntheticBackground(duration: Double, start: Double = 1000) -> [MotionSample] {
        var out: [MotionSample] = []
        out.reserveCapacity(Int(duration * 1600) + 10)
        let bias = Vec3(0.3, -0.2, 0.1)
        let gyroRate = 805.6, accelRate = 804.1
        var tg = start, ta = start + 0.0003
        while tg < start + duration || ta < start + duration {
            if tg <= ta {
                let n = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.06 + bias
                out.append(MotionSample(.gyro, t: tg, v: (n / 0.061).rounded(.toNearestOrEven) * 0.061))
                tg += 1 / gyroRate
            } else {
                let n = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008 + Vec3(0, 0, -1)
                out.append(MotionSample(.accel, t: ta, v: n))
                ta += 1 / accelRate
            }
        }
        return out
    }

    /// Tiles a real background recording to the requested duration, re-timing it to start at `start`.
    public static func tile(_ rec: Recording, duration: Double, start: Double = 1000) -> [MotionSample] {
        guard let t0 = rec.samples.first?.t, rec.duration > 1 else { return [] }
        var out: [MotionSample] = []
        var offset = 0.0
        while offset < duration {
            for s in rec.samples {
                let t = s.t - t0 + offset
                if t >= duration { break }
                out.append(MotionSample(s.kind, t: start + t, v: s.v))
            }
            offset += rec.duration
        }
        return out
    }

    /// The `seconds`-long stretch of a real recording with the lowest peak gyro motion and no OS input —
    /// a clean real background for hybrid tests.
    public static func quietestSegment(_ rec: Recording, seconds: Double) -> Recording {
        let g = rec.samples.filter { $0.kind == .gyro }
        guard let first = g.first?.t, let last = g.last?.t, last - first > seconds else { return rec }
        let inputs = (rec.meta.inputEvents ?? []).map(\.t)
        var hp = BandPass3(low: 3, high: 40, sampleRate: 800)
        let mags = g.map { s -> Double in let y = hp.process(s.v); return (y * y).sum().squareRoot() }
        var best = (score: Double.infinity, start: first)
        var start = first + 1
        while start + seconds < last {
            let end = start + seconds
            if !inputs.contains(where: { $0 >= start - 0.5 && $0 <= end + 0.5 }) {
                var peak = 0.0
                for (i, s) in g.enumerated() where s.t >= start && s.t <= end { peak = max(peak, mags[i]) }
                if peak < best.score { best = (peak, start) }
            }
            start += 1
        }
        if !best.score.isFinite { best.start = first }
        var meta = rec.meta
        meta.name += "-quiet"
        meta.inputEvents = []
        return Recording(meta: meta, samples: rec.samples.filter { $0.t >= best.start && $0.t <= best.start + seconds })
    }

    // MARK: Events

    private mutating func u(_ r: ClosedRange<Double>) -> Double { Double.random(in: r, using: &rng) }
    private mutating func unitVector() -> Vec3 {
        let v = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian())
        return v / max((v * v).sum().squareRoot(), 1e-9)
    }

    /// A real recorded tap window injected with a random gain and a 50 ms cosine fade-out at its end.
    public mutating func tap(_ w: TapWindow, zone: Int, at start: Double) -> Event {
        let gain = u(0.6...1.4)
        let n = w.count, fade = 40, fs = w.sampleRate
        let g = w.gyro, a = w.accel
        func sample(_ x: [Vec3], _ tau: Double) -> Vec3 {
            let p = tau * fs
            let i = Int(p)
            guard i >= 0, i + 1 < x.count else { return .zero }
            let fr = p - Double(i)
            var v = x[i] * (1 - fr) + x[i + 1] * fr
            if i > n - fade { v *= 0.5 + 0.5 * cos(Double.pi * Double(i - (n - fade)) / Double(fade)) }
            return v * gain
        }
        return Event(start: start, length: Double(n) / fs, category: .tap, zone: zone) { kind, tau in
            kind == .gyro ? sample(g, tau) : sample(a, tau)
        }
    }

    /// One keystroke: a short high-frequency buzz, accelerometer-heavy, plus a faint low-frequency rock.
    public mutating func keystroke(at start: Double) -> Event {
        let ag = u(0.3...2.5), fh = u(90...250), al = u(0.1...0.8), fl = u(9...16), aa = u(0.005...0.04), fa = u(150...300)
        let dg = unitVector(), dl = unitVector(), da = unitVector()
        return Event(start: start, length: 0.12, category: .typing, osInput: .key) { kind, t in
            if kind == .gyro {
                return dg * (ag * exp(-t / 0.008) * sin(2 * .pi * fh * t)) + dl * (al * exp(-t / 0.05) * sin(2 * .pi * fl * t))
            }
            return da * (aa * exp(-t / 0.006) * sin(2 * .pi * fa * t))
        }
    }

    /// Trackpad click: pressing the front edge rocks the base; a hard negative for the torque test.
    public mutating func trackpadClick(at start: Double) -> Event {
        let aa = u(0.02...0.08), ag = u(0.5...3), al = u(0.3...2.0), fl = u(8...12)
        let da = unitVector(), dg = unitVector()
        let dl = Vec3(1, u(-0.2...0.2), u(-0.2...0.2))  // mostly pitch, like a tap
        return Event(start: start, length: 0.2, category: .trackpad, osInput: .click) { kind, t in
            if kind == .gyro {
                return dg * (ag * exp(-t / 0.006) * sin(2 * .pi * 140 * t)) + dl * (al * exp(-t / 0.06) * sin(2 * .pi * fl * t))
            }
            return da * (aa * exp(-t / 0.005) * sin(2 * .pi * 180 * t))
        }
    }

    /// Knock on the desk: translational shake with some induced twist.
    public mutating func deskKnock(at start: Double) -> Event {
        let aa = u(0.05...0.4), fa = u(25...60), ag = u(1...8), fg = u(8...20)
        let da = unitVector(), dg = unitVector()
        return Event(start: start, length: 0.3, category: .desk) { kind, t in
            if kind == .gyro { return dg * (ag * exp(-t / 0.08) * sin(2 * .pi * fg * t)) }
            return da * (aa * exp(-t / 0.03) * sin(2 * .pi * fa * t))
        }
    }

    /// Picking up, sliding or turning the laptop: a slow, large rotation.
    public mutating func movement(at start: Double) -> Event {
        let peak = u(10...60), length = u(0.3...1.2), axis = unitVector(), acc = u(0.05...0.3), accAxis = unitVector()
        let jitter = u(0.5...3)
        return Event(start: start, length: length + 0.2, category: .movement) { kind, t in
            guard t <= length else { return .zero }
            let env = 0.5 - 0.5 * cos(2 * .pi * t / length)
            if kind == .gyro { return axis * (peak * env) + Vec3(sin(97 * t), sin(131 * t), sin(71 * t)) * jitter * env }
            return accAxis * (acc * sin(2 * .pi * t / length))
        }
    }

    /// Adjusting the lid angle or brushing the lid: pitch rotation about the hinge plus a little buzz.
    public mutating func lidAdjust(at start: Double) -> Event {
        let peak = u(15...80), length = u(0.25...0.8), buzz = u(0.2...1.5)
        return Event(start: start, length: length + 0.2, category: .accidental) { kind, t in
            guard t <= length else { return .zero }
            let env = 0.5 - 0.5 * cos(2 * .pi * t / length)
            if kind == .gyro { return Vec3(peak * env, 0.1 * peak * env, 0) + Vec3(sin(400 * t), sin(310 * t), 0) * buzz }
            return Vec3(0, 0.02 * env, 0.01 * env)
        }
    }

    /// Continuous environment: music through the speakers or the gentle sway of a lap.
    public mutating func environment(at start: Double, length: Double, lap: Bool) -> Event {
        if lap {
            let a = (u(1...5), u(1...5), u(0.5...3)), f = (u(0.3...2.5), u(0.3...2.5), u(0.3...2.5))
            let shifts = (0..<Int(length / 4)).map { _ in (u(0...length), u(2...10), unitVector()) }
            return Event(start: start, length: length, category: .environment) { kind, t in
                guard kind == .gyro else { return Vec3(0.01 * sin(2 * .pi * f.0 * t), 0, 0) }
                var v = Vec3(a.0 * sin(2 * .pi * f.0 * t), a.1 * sin(2 * .pi * f.1 * t + 1), a.2 * sin(2 * .pi * f.2 * t + 2))
                for (ts, amp, ax) in shifts where t >= ts && t < ts + 0.4 {
                    v += ax * (amp * sin(.pi * (t - ts) / 0.4))  // shifting position on the lap
                }
                return v
            }
        }
        let freqs = (0..<3).map { _ in u(40...90) }, ag = u(0.05...0.4), aa = u(0.002...0.01), beat = u(1.5...2.5)
        return Event(start: start, length: length, category: .environment) { kind, t in
            let env = 0.6 + 0.4 * max(0, sin(2 * .pi * beat * t))
            let s = freqs.reduce(0) { $0 + sin(2 * .pi * $1 * t) } / 3 * env
            return kind == .gyro ? Vec3(s, 0.7 * s, 0.4 * s) * ag : Vec3(0, 0, s * aa)
        }
    }

    // MARK: Scenario

    /// A standard benchmark session: tap trials interleaved with every negative category.
    /// `taps` are (window, zone) pairs injected once each, in a shuffled order.
    public mutating func scenario(taps: [(TapWindow, Int)], background: Recording?, negativeSeconds: Double = 40) -> Recording {
        var events: [Event] = []
        var labels: [LabelInterval] = []
        var t = 1002.0
        func addNegative(_ cat: EventCategory, _ seconds: Double, _ make: (inout Simulator, Double) -> [Event]) {
            let start = t
            var local = self
            var produced: [Event] = []
            var tt = start
            while tt < start + seconds {
                let e = make(&local, tt)
                produced += e
                tt = (e.map { $0.start + $0.length }.max() ?? tt) + 0.05
            }
            self = local
            events += produced
            labels.append(LabelInterval(start: start, end: start + seconds + 0.5, category: cat))
            t = start + seconds + 1.0
        }
        var order = taps
        order.shuffle(using: &rng)
        let half = order.count / 2
        func addTaps(_ slice: ArraySlice<(TapWindow, Int)>) {
            for (w, z) in slice {
                let s = t + u(0.2...0.6)
                events.append(tap(w, zone: z, at: s))
                labels.append(LabelInterval(start: s, end: s + 0.4, category: .tap, zone: z))
                t += 2.0
            }
        }
        addTaps(order[..<half])
        addNegative(.typing, negativeSeconds) { sim, at in
            // Bursts of words: 4–9 keys at 8–14 keys/s, then a pause.
            var e: [Event] = []
            var k = at
            for _ in 0..<Int.random(in: 4...9, using: &sim.rng) { e.append(sim.keystroke(at: k)); k += Double.random(in: 0.07...0.13, using: &sim.rng) }
            e.append(Event(start: k, length: Double.random(in: 0.15...0.6, using: &sim.rng), category: .typing) { _, _ in .zero })
            return e
        }
        addNegative(.trackpad, negativeSeconds) { sim, at in [sim.trackpadClick(at: at + Double.random(in: 0.3...1.2, using: &sim.rng))] }
        addTaps(order[half...])
        addNegative(.desk, negativeSeconds) { sim, at in [sim.deskKnock(at: at + Double.random(in: 0.5...2, using: &sim.rng))] }
        addNegative(.movement, negativeSeconds) { sim, at in [sim.movement(at: at + Double.random(in: 0.5...2, using: &sim.rng))] }
        addNegative(.accidental, negativeSeconds) { sim, at in [sim.lidAdjust(at: at + Double.random(in: 0.5...2, using: &sim.rng))] }
        addNegative(.environment, negativeSeconds) { sim, at in [sim.environment(at: at, length: 10, lap: false)] }
        addNegative(.environment, negativeSeconds) { sim, at in [sim.environment(at: at, length: 10, lap: true)] }
        addNegative(.idle, negativeSeconds) { _, at in [Event(start: at, length: 5, category: .idle) { _, _ in .zero }] }

        let duration = t - 1000 + 1
        var samples = background.map { Simulator.tile($0, duration: duration) } ?? syntheticBackground(duration: duration)
        if samples.isEmpty { samples = syntheticBackground(duration: duration) }
        // Add every event to the samples it overlaps (events sorted by start for a single sweep).
        events.sort { $0.start < $1.start }
        var first = 0
        for i in samples.indices {
            let ts = samples[i].t
            while first < events.count && events[first].start + events[first].length + 2 < ts { first += 1 }
            var j = first
            while j < events.count && events[j].start <= ts {
                let tau = ts - events[j].start
                if tau <= events[j].length { samples[i].v += events[j].signal(samples[i].kind, tau) }
                j += 1
            }
        }
        // The OS reports the input within a few ms of the physical event (−5…+20 ms).
        var inputs: [InputEventRecord] = []
        for e in events { if let k = e.osInput { inputs.append(InputEventRecord(t: e.start + u(-0.005...0.02), kind: k)) } }
        var meta = RecordingMeta(name: "benchmark-scenario", source: background == nil ? .simulated : .hybrid,
                                 hardwareModel: background?.meta.hardwareModel, gyroRate: 805.6, accelRate: 804.1,
                                 notes: "Taps: real recorded windows. Negatives: parametric models (see Simulator.swift).",
                                 labels: labels)
        meta.inputEvents = inputs.sorted { $0.t < $1.t }
        return Recording(meta: meta, samples: samples)
    }
}
