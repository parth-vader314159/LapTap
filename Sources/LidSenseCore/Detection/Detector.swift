import Foundation

/// Everything that defines a detector variant. Variants are data so the benchmark can compare them
/// on identical recordings and the app can ship the winner as its default.
public struct DetectorConfig: Codable, Equatable, Sendable {
    public var name: String
    /// Filter on the gyro stream that drives the trigger and the noise floor.
    public var triggerFilter: FilterSpec
    /// Filter on gyro and accel used for the event window (features, validation).
    public var windowFilter: FilterSpec
    public var noiseFloor: NoiseFloorSpec
    /// Trigger = max(floor, k × noise level).
    public var k: Double
    public var floor: Double
    /// Re-arm only after the signal stays below `release × trigger` for `rearmQuiet` seconds.
    public var release: Double
    public var rearmQuiet: Double
    /// Minimum time between triggers.
    public var refractory: Double
    /// Seconds kept before the trigger and waited after it before the event is decided.
    public var pre: Double
    public var post: Double
    /// Physics validation; nil = accept every trigger (reference behaviour).
    public var validator: ValidatorConfig?
    /// Reference-style "still moving" gate: reject if motion in the 300 ms before exceeded
    /// max(0.6 × trigger, 5 × noise, 0.6). Only used when `validator` is nil.
    public var referencePreMotionGate: Bool
    /// Second trigger on the accelerometer, for palm-rest (body) taps: they jolt the base more than they
    /// twist it, so the gyro trigger alone can miss them. nil = gyro trigger only (lid zones).
    public var accelTrigger: AccelTrigger? = nil
    /// Multi-tap gestures: catch the next tap of a double/triple tap while the lid is still wobbling from the
    /// previous one (the normal trigger waits for quiet, which takes longer than a double tap). nil = off.
    public var followUp: FollowUpTrigger? = nil
    /// Two-stage decision: offer a provisional event this long after the trigger. If the engine accepts it, the
    /// tap is final then; if not (a borderline physics check, an uncertain zone…), the detector waits for `post`
    /// and decides on the full window as before. nil = decide at `post` only.
    /// REAL data (lidbench early/latency): at 40 ms ~90 % of real lid taps pass every check; on 5.5 min of
    /// everyday recordings no event passed at 40 ms that the 80 ms decision rejects.
    public var early: Double? = nil

    /// The window the zone classifier may use: everything up to the earliest decision.
    public var featurePost: Double { early.map { min($0, post) } ?? post }

    public init(name: String, triggerFilter: FilterSpec, windowFilter: FilterSpec, noiseFloor: NoiseFloorSpec,
                k: Double, floor: Double, release: Double, rearmQuiet: Double, refractory: Double,
                pre: Double, post: Double, validator: ValidatorConfig?, referencePreMotionGate: Bool = false) {
        self.name = name
        self.triggerFilter = triggerFilter
        self.windowFilter = windowFilter
        self.noiseFloor = noiseFloor
        self.k = k
        self.floor = floor
        self.release = release
        self.rearmQuiet = rearmQuiet
        self.refractory = refractory
        self.pre = pre
        self.post = post
        self.validator = validator
        self.referencePreMotionGate = referencePreMotionGate
    }

    /// Re-implementation of the reference's documented behaviour, for comparison only.
    public static let reference = DetectorConfig(
        name: "Reference (HP1 5 Hz, EMA, fixed 170 ms)",
        triggerFilter: .onePoleHighPass(cutoff: 5), windowFilter: .onePoleHighPass(cutoff: 5),
        noiseFloor: .emaRMS(tau: 2), k: 6, floor: 1, release: 1, rearmQuiet: 0.08, refractory: 0.5,
        pre: 0.03, post: 0.17, validator: nil, referencePreMotionGate: true)

    /// LidSense default — chosen by the benchmark (docs/02-detection-benchmark.md).
    public static let lidSense = DetectorConfig(
        name: "LidSense (BP2 3–40 Hz, EMA, validated, 80 ms)",
        triggerFilter: .bandPass(low: 3, high: 40), windowFilter: .bandPass(low: 3, high: nil),
        noiseFloor: .emaRMS(tau: 2), k: 5, floor: 0.8, release: 0.5, rearmQuiet: 0.06,
        refractory: 0.35, pre: 0.03, post: 0.08, validator: ValidatorConfig())

    /// Sensitivity 0…1 (UI slider) mapped onto the trigger factor and floor. 0.5 = defaults.
    public func withSensitivity(_ s: Double) -> DetectorConfig {
        var c = self
        let s = min(max(s, 0), 1)
        // Each step of 0.25 changes the trigger by ~1.5×.
        let scale = pow(2.25, (0.5 - s) * 2)
        c.k = k * scale
        c.floor = floor * scale
        return c
    }
}

/// Accelerometer trigger settings (body taps). Threshold = max(floor, k × accel noise level).
public struct AccelTrigger: Codable, Equatable, Sendable {
    public var filter: FilterSpec = .bandPass(low: 5, high: 80)
    public var k: Double = 6
    /// g. Resting band-passed accel noise is a few thousandths of a g.
    public var floor: Double = 0.012
    public init() {}
}

/// A follow-up tap adds energy; the previous tap's wobble only loses it. Short-time energy of the trigger
/// band (`energyWindow`) must exceed `ratio` × the largest energy seen in the `lookback` before that window.
/// Tuned on REAL taps (`lidbench multitap`): none of 60 single taps' wobble counted as a second tap; taps
/// ≥ 0.25 s apart are counted, faster ones mostly not (their wobble is still too strong).
public struct FollowUpTrigger: Codable, Equatable, Sendable {
    public var minGap: Double = 0.1
    /// Only within this long after the previous trigger (longer gaps re-arm normally).
    public var window: Double = 0.6
    public var energyWindow: Double = 0.01
    public var lookback: Double = 0.06
    public var ratio: Double = 3.0
    /// Normal re-arm delay while multi-tap gestures are on (a relaxed double tap is ~0.3 s apart).
    public var refractory: Double = 0.22
    /// …and the quiet needed before re-arming (60 ms normally; a tap's own swing lasts ~230 ms).
    public var rearmQuiet: Double = 0.03
    public init() {}
}

public enum TriggerSource: String, Codable, Sendable { case gyro, accel }

/// A candidate tap as decided by the detector (before any zone classification).
public struct DetectedEvent: Sendable {
    public var triggerTime: Double
    public var decisionTime: Double
    public var window: TapWindow
    public var threshold: Double
    public var noiseLevel: Double
    public var measures: ValidationMeasures
    public var rejection: RejectionReason?
    public var source: TriggerSource = .gyro
    /// The second/third tap of a multi-tap, caught during the previous tap's wobble. Not physics-validated
    /// (its window is dominated by that wobble); only counted as part of a gesture already under way.
    public var followUp = false
    /// Offered at `DetectorConfig.early`: the detector still holds the trigger and decides again at `post`
    /// unless `StreamingDetector.confirmProvisional()` is called.
    public var provisional = false
    public var latency: Double { decisionTime - triggerTime }
}

/// Live diagnostics, cheap to copy.
public struct DetectorStatus: Sendable, Equatable {
    public var noiseLevel: Double = 0
    public var threshold: Double = 0
    public var lastMagnitude: Double = 0
    public var gyroSamples: Int = 0
    public var accelSamples: Int = 0
    public var isWarm = false
    public var accelNoiseLevel: Double = 0
}

/// Streaming tap detector. Drive it with `process(_:)` in timestamp order; it returns an event when one
/// is decided. Per-sample work is O(1) and allocation-free; allocation only happens once per event.
public struct StreamingDetector: Sendable {
    public private(set) var config: DetectorConfig
    public let sampleRate: Double

    private var triggerFilter: AnyFilter3
    private var gyroWide: AnyFilter3
    private var accelWide: AnyFilter3
    private var slowA: Biquad3, slowB: Biquad3  // bias-free slow rotation = LP1.5(raw) − LP0.1(raw)
    private var noise: NoiseFloor
    private var gyro: SampleRing, accel: SampleRing, trig: SampleRing
    private var slowRotation = 0.0
    private var accelTrig: AnyFilter3?
    private var accelNoise: NoiseFloor
    private var pendingSource: TriggerSource = .gyro
    private var lastGyroT = -Double.infinity
    private var energyRing = [Double](repeating: 0, count: 128)   // m² per sample
    private var energySum = 0.0
    private var energyHistory = [Double](repeating: 0, count: 128)  // short-time energy per sample
    private var energyIndex = 0
    private var pendingFollowUp = false
    private var pendingOffered = false

    private var pendingTrigger: Int? = nil       // absolute gyro index of the trigger
    private var pendingTime = 0.0
    private var pendingThreshold = 0.0
    private var lastTriggerTime = -Double.infinity
    private var lastAboveRelease = -Double.infinity
    private var armed = true
    private var lastGyroTime: Double? = nil
    public private(set) var status = DetectorStatus()
    /// Number of times the stream restarted (clock went backwards or a gap > 1 s, e.g. sleep/wake).
    public private(set) var restarts = 0

    public init(config: DetectorConfig, sampleRate: Double = 800) {
        self.config = config
        self.sampleRate = sampleRate
        triggerFilter = config.triggerFilter.make(sampleRate: sampleRate)
        gyroWide = config.windowFilter.make(sampleRate: sampleRate)
        accelWide = config.windowFilter.make(sampleRate: sampleRate)
        slowA = Biquad3(.lowPass, cutoff: 1.5, sampleRate: sampleRate)
        slowB = Biquad3(.lowPass, cutoff: 0.1, sampleRate: sampleRate)
        noise = NoiseFloor(config.noiseFloor, sampleRate: sampleRate)
        accelTrig = config.accelTrigger?.filter.make(sampleRate: sampleRate)
        accelNoise = NoiseFloor(config.noiseFloor, sampleRate: sampleRate)
        gyro = SampleRing(capacityPowerOfTwo: 2048)
        accel = SampleRing(capacityPowerOfTwo: 2048)
        trig = SampleRing(capacityPowerOfTwo: 2048)
    }

    /// Change thresholds without losing the noise estimate (sensitivity slider, profile switch).
    public mutating func update(config new: DetectorConfig) {
        let filtersChanged = new.triggerFilter != config.triggerFilter || new.windowFilter != config.windowFilter
            || new.noiseFloor != config.noiseFloor || new.accelTrigger?.filter != config.accelTrigger?.filter
        if filtersChanged { self = StreamingDetector(config: new, sampleRate: sampleRate) } else { config = new }
    }

    public var threshold: Double { max(config.floor, config.k * noise.level) }

    public mutating func process(_ s: MotionSample) -> DetectedEvent? {
        switch s.kind {
        case .accel:
            accel.append(s.t, accelWide.process(s.v))
            status.accelSamples &+= 1
            if let at = config.accelTrigger, accelTrig != nil { processAccelTrigger(t: s.t, raw: s.v, at) }
            return nil
        case .gyro:
            return processGyro(t: s.t, raw: s.v)
        }
    }

    private mutating func processGyro(t: Double, raw: Vec3) -> DetectedEvent? {
        if let last = lastGyroTime, t < last - 0.05 || t > last + 1.0 {
            // Discontinuity: filters would ring on the step and timers would be meaningless. Start over.
            let n = restarts + 1
            self = StreamingDetector(config: config, sampleRate: sampleRate)
            restarts = n
        }
        lastGyroTime = t
        lastGyroT = t
        status.gyroSamples &+= 1
        let f = triggerFilter.process(raw)
        let m = (f * f).sum().squareRoot()
        gyro.append(t, gyroWide.process(raw))
        trig.append(t, f)
        let slow = slowA.process(raw) - slowB.process(raw)
        slowRotation = (slow * slow).sum().squareRoot()

        let thr = threshold
        // Short-time energy and its recent maximum (follow-up taps of a multi-tap gesture).
        var energyNow = 0.0, energyBefore = Double.infinity
        if let fu = config.followUp {
            let n = energyRing.count
            let w = min(n / 2, max(2, Int((fu.energyWindow * sampleRate).rounded())))
            energyIndex = (energyIndex + 1) % n
            energySum += m * m - energyRing[(energyIndex - w + n) % n]
            energyRing[energyIndex] = m * m
            energyNow = max(0, energySum)
            energyHistory[energyIndex] = energyNow
            if pendingTrigger == nil, t - lastTriggerTime >= fu.minGap, t - lastTriggerTime <= fu.window {
                let lb = min(n - w - 1, max(1, Int((fu.lookback * sampleRate).rounded())))
                var mx = 0.0
                for k in w...(w + lb) { mx = max(mx, energyHistory[(energyIndex - k + n) % n]) }
                energyBefore = mx
            }
        }
        let refractory = config.followUp?.refractory ?? config.refractory
        let inEvent = pendingTrigger != nil || t - lastTriggerTime < refractory
        if !inEvent { noise.update(m) }
        status.noiseLevel = noise.level
        status.threshold = thr
        status.lastMagnitude = m
        status.isWarm = noise.isWarm

        if m > config.release * thr { lastAboveRelease = t }
        if !armed, t - lastTriggerTime >= refractory, t - lastAboveRelease >= (config.followUp?.rearmQuiet ?? config.rearmQuiet) { armed = true }

        if pendingTrigger == nil, armed, noise.isWarm, m > thr {
            pendingTrigger = gyro.newestIndex
            pendingTime = t
            pendingThreshold = thr
            pendingSource = .gyro
            pendingOffered = false
            // Re-armed soon after the previous trigger: the lid is still moving from that tap, so this is a
            // follow-up tap too (the validator's pre-motion check would wrongly reject it).
            if let fu = config.followUp { pendingFollowUp = t - lastTriggerTime >= fu.minGap && t - lastTriggerTime <= fu.window }
            else { pendingFollowUp = false }
            lastTriggerTime = t
            armed = false
        } else if pendingTrigger == nil, !armed, let fu = config.followUp, noise.isWarm,
                  t - lastTriggerTime >= fu.minGap, t - lastTriggerTime <= fu.window,
                  m > thr, energyNow > fu.ratio * energyBefore {
            pendingTrigger = gyro.newestIndex
            pendingTime = t
            pendingThreshold = thr
            pendingSource = .gyro
            pendingOffered = false
            pendingFollowUp = true
            lastTriggerTime = t
        }

        guard let trigIndex = pendingTrigger else { return nil }
        if let early = config.early, early < config.post, !pendingOffered, t - pendingTime >= early {
            pendingOffered = true
            var e = finish(trigIndex: trigIndex, now: t)
            e.provisional = true
            return e
        }
        guard t - pendingTime >= config.post else { return nil }
        pendingTrigger = nil
        return finish(trigIndex: trigIndex, now: t)
    }

    /// The provisional event was acted on: drop the pending trigger so it isn't decided again at `post`.
    public mutating func confirmProvisional() {
        if pendingOffered { pendingTrigger = nil }
    }

    /// Body-tap trigger. Shares arming/refractory with the gyro trigger so one physical tap is one event;
    /// the event itself is still built from the gyro-indexed window and decided by `processGyro`.
    private mutating func processAccelTrigger(t: Double, raw: Vec3, _ at: AccelTrigger) {
        let f = accelTrig!.process(raw)
        let m = (f * f).sum().squareRoot()
        let inEvent = pendingTrigger != nil || t - lastTriggerTime < (config.followUp?.refractory ?? config.refractory)
        if !inEvent { accelNoise.update(m) }
        status.accelNoiseLevel = accelNoise.level
        let thr = max(at.floor, at.k * accelNoise.level)
        guard pendingTrigger == nil, armed, accelNoise.isWarm, noise.isWarm, m > thr, gyro.count > 0,
              abs(t - lastGyroT) < 0.05 else { return }
        pendingTrigger = gyro.newestIndex
        pendingTime = lastGyroT
        pendingThreshold = threshold
        pendingSource = .accel
        pendingOffered = false
        // A second tap on the base soon after the first: a follow-up (see the gyro trigger).
        if let fu = config.followUp {
            pendingFollowUp = lastGyroT - lastTriggerTime >= fu.minGap && lastGyroT - lastTriggerTime <= fu.window
        } else { pendingFollowUp = false }
        lastTriggerTime = lastGyroT
        armed = false
    }

    private mutating func finish(trigIndex: Int, now: Double) -> DetectedEvent {
        let preN = Int((config.pre * sampleRate).rounded())
        let from = trigIndex - preN, to = gyro.newestIndex
        let g = gyro.copy(from: from, to: to)
        // Align accelerometer samples to gyro timestamps (nearest preceding report).
        var a: [Vec3] = []
        a.reserveCapacity(g.count)
        for i in max(from, 0)...to {
            let ti = gyro.time(i)
            if let j = accel.index(atOrBefore: ti) { a.append(accel.value(j)) } else { a.append(.zero) }
        }
        let window = TapWindow(gyro: g, accel: a, trigger: min(preN, trigIndex), sampleRate: sampleRate)
        // Motion before the tap: 200 ms ending 10 ms before the trigger (wide band).
        let onsetAbs = from + window.onset()
        let pre = gyro.maxMagnitude(from: onsetAbs - Int(0.2 * sampleRate), to: onsetAbs - Int(0.01 * sampleRate))
        let measures = ImpulseValidator.measure(window, preMotion: pre, slowRotation: slowRotation)

        var rejection: RejectionReason? = nil
        if pendingFollowUp {
            // Measured during the previous tap's wobble: the physics checks don't apply.
        } else if let v = config.validator {
            rejection = ImpulseValidator.check(measures, v)
        } else if config.referencePreMotionGate {
            let trigPre = trig.maxMagnitude(from: trigIndex - Int(0.33 * sampleRate), to: trigIndex - preN)
            if trigPre > max(0.6 * pendingThreshold, 5 * noise.level, 0.6) { rejection = .alreadyMoving }
        }
        return DetectedEvent(triggerTime: pendingTime, decisionTime: now, window: window,
                             threshold: pendingThreshold, noiseLevel: noise.level, measures: measures, rejection: rejection,
                             source: pendingSource, followUp: pendingFollowUp)
    }

    /// Recent trigger-band magnitude for live visualisation (newest last), decimated by `step`.
    public func recentMagnitudes(count n: Int, step: Int = 4) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(n)
        var i = trig.newestIndex - (n - 1) * step
        while i <= trig.newestIndex {
            if trig.contains(i) { let v = trig.value(i); out.append((v * v).sum().squareRoot()) } else { out.append(0) }
            i += step
        }
        return out
    }
}
