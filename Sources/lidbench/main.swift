import Foundation
import LidSenseCore

// lidbench — compares detection and classification approaches on identical data.
//
//   lidbench classify [--fixture data/reference/dataset_2x2.json]
//   lidbench idle data/recordings/idle-desk-m2.lsrec
//   lidbench detect [--background idle.lsrec] [--seeds 5]
//   lidbench replay <recording.lsrec>... [--calibration taps.lsrec]
//
//   --decimate N  average every N samples first (e.g. 2 → ~400 Hz) to evaluate a lower sensor rate.
//
// Every table states its data source: REAL (recorded), HYBRID (real background + modelled events) or SIMULATED.

func arg(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: "--\(name)"), i + 1 < a.count else { return nil }
    return a[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write((m + "\n").data(using: .utf8)!); exit(1) }
func pct(_ x: Double) -> String { x.isNaN ? "–" : String(format: "%.1f%%", x * 100) }
func f2(_ x: Double) -> String { x.isNaN ? "–" : String(format: "%.2f", x) }

let decimation = max(1, Int(arg("decimate") ?? "1") ?? 1)

/// Block-average decimation (a simple anti-alias + downsample), applied identically to every method.
func decimated(_ w: TapWindow) -> TapWindow {
    guard decimation > 1 else { return w }
    func avg(_ x: [Vec3]) -> [Vec3] {
        stride(from: 0, to: x.count - decimation + 1, by: decimation).map { i in x[i..<i + decimation].reduce(Vec3(), +) / Double(decimation) }
    }
    return TapWindow(gyro: avg(w.gyro), accel: avg(w.accel), trigger: w.trigger / decimation, sampleRate: w.sampleRate / Double(decimation))
}

func decimated(_ r: Recording) -> Recording {
    guard decimation > 1 else { return r }
    var out: [MotionSample] = []
    var acc: [SensorKind: (sum: Vec3, n: Int)] = [:]
    for s in r.samples {
        var a = acc[s.kind] ?? (Vec3(), 0)
        a.sum += s.v; a.n += 1
        if a.n == decimation { out.append(MotionSample(s.kind, t: s.t, v: a.sum / Double(decimation))); a = (Vec3(), 0) }
        acc[s.kind] = a
    }
    var meta = r.meta
    meta.gyroRate = meta.gyroRate.map { $0 / Double(decimation) }
    meta.accelRate = meta.accelRate.map { $0 / Double(decimation) }
    return Recording(meta: meta, samples: out)
}

func readRecording(_ path: String) -> Recording? { (try? Recording.read(from: URL(fileURLWithPath: path))).map(decimated) }

func loadFixture() -> (ZoneGrid, [TrainingSample], [Int]) {
    let url = arg("fixture").map { URL(fileURLWithPath: $0) } ?? ReferenceDataset.locate()
    guard let url else { fail("Reference fixture not found. Run scripts/fetch-reference-data.sh first.") }
    do {
        let (g, s, ids) = try ReferenceDataset.load(url)
        return (g, s.map { var x = $0; x.window = decimated(x.window); return x }, ids)
    } catch { fail("Could not read fixture: \(error)") }
}

let variants: [DetectorConfig] = {
    var v: [DetectorConfig] = [.reference]
    var a = DetectorConfig.reference
    a.name = "A: Ref + BP2 3–40 Hz trigger"
    a.triggerFilter = .bandPass(low: 3, high: 40); a.windowFilter = .bandPass(low: 3, high: nil)
    v.append(a)
    var b = a
    b.name = "B: A + Q80 robust noise floor (k=5)"
    b.noiseFloor = .quantile(q: 0.8, tau: 3); b.k = 5; b.floor = 0.8; b.release = 0.5; b.rearmQuiet = 0.06; b.refractory = 0.35
    v.append(b)
    var c = b
    c.name = "C: B + physics validator (170 ms)"
    c.validator = ValidatorConfig(); c.referencePreMotionGate = false
    v.append(c)
    v.append(.lidSense)
    var d = DetectorConfig.lidSense
    d.name = "D: LidSense without validator"
    d.validator = nil; d.referencePreMotionGate = true
    v.append(d)
    var e = DetectorConfig.lidSense
    e.name = "E: LidSense with Q80 noise floor (alternative)"
    e.noiseFloor = .quantile(q: 0.8, tau: 3)
    v.append(e)
    var f = DetectorConfig.lidSense
    f.name = "F: LidSense + accelerometer trigger (palm-rest zones on)"
    f.accelTrigger = AccelTrigger()
    v.append(f)
    return v
}()

let mode = CommandLine.arguments.dropFirst().first ?? "help"
func wrong(_ s: ClassifierScore) -> Double { s.acceptRate * (1 - (s.acceptedAccuracy.isNaN ? 1 : s.acceptedAccuracy)) }
func score(_ s: ClassifierScore) -> Double { s.acceptRate - wrong(s) - 3 * wrong(s) }

/// Quiet stream with high-passed tap windows added at times `t` (for multi-tap tests on real taps).
func tapStream(seconds: Double, taps: [(t: Double, window: TapWindow)], seed: UInt64) -> [MotionSample] {
    var rng = SplitMix64(seed: seed)
    var out: [MotionSample] = []
    for i in 0..<Int(seconds * 800) {
        let t = 100 + Double(i) / 800
        var g = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.06 + Vec3(0.2, -0.1, 0)
        var a = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()) * 0.0008 + Vec3(0, 0, -1)
        for (tt, w) in taps {
            let k = Int(((t - 100 - tt) * 800).rounded()) + w.trigger
            if k >= 0 && k < w.count {
                // Fade out the last 40 ms: the recordings stop abruptly, and a hard edge makes the filters ring.
                let fade = min(1, Double(w.count - 1 - k) / 32)
                let gain = 0.5 - 0.5 * cos(.pi * fade)
                g += w.gyro[k] * gain; a += w.accel[min(k, w.accel.count - 1)] * gain
            }
        }
        out.append(MotionSample(.gyro, t: t, v: g))
        out.append(MotionSample(.accel, t: t + 0.0004, v: a))
    }
    return out
}

switch mode {
case "multitap":
    // Follow-up trigger tuning on REAL taps: single taps must give one event (their wobble must not count),
    // pairs of real taps 150–300 ms apart must give two.
    let (_, samples, _) = loadFixture()
    func count(_ c: DetectorConfig, _ s: [MotionSample]) -> Int { var d = StreamingDetector(config: c); return s.compactMap { d.process($0) }.count }
    let singles = samples.enumerated().map { tapStream(seconds: 5, taps: [(4, $0.element.window)], seed: UInt64($0.offset)) }
    var pairs: [[MotionSample]] = []
    for gap in [0.15, 0.2, 0.25, 0.3] {
        for i in stride(from: 0, to: samples.count - 1, by: 2) where samples[i].zone == samples[i + 1].zone {
            pairs.append(tapStream(seconds: 5, taps: [(4, samples[i].window), (4 + gap, samples[i + 1].window)], seed: UInt64(i)))
        }
    }
    print("## Multi-tap follow-up trigger — REAL taps (\(samples.count) singles, \(pairs.count) pairs 150–300 ms apart)\n")
    print("| energy window | lookback | ratio | wobble counted as a tap | double taps counted (150 / 200 / 250 / 300 ms) |\n|---:|---:|---:|---:|---:|")
    let perGap = pairs.count / 4
    for ew in [0.01] { for (rf, rq) in [(0.22, 0.03), (0.25, 0.02), (0.25, 0.03), (0.28, 0.02), (0.3, 0.02)] { for ratio in [2.6, 3.0, 4.0, 1e9] {
        let lb = 0.06
        var c = DetectorConfig.lidSense
        var f = FollowUpTrigger(); f.energyWindow = ew; f.lookback = lb; f.ratio = ratio; f.refractory = rf; f.rearmQuiet = rq
        c.followUp = f
        let extra = singles.map { max(0, count(c, $0) - 1) }.reduce(0, +)
        let found = (0..<4).map { g in pairs[(g * perGap)..<((g + 1) * perGap)].filter { count(c, $0) == 2 }.count }
        print("| \(Int(ew * 1000)) ms | \(Int(lb * 1000)) ms | \(ratio) re-arm \(rf)/\(rq) | \(extra)/\(singles.count) | " + found.map { "\($0)/\(perGap)" }.joined(separator: " · ") + " |")
    } } }
    var off = DetectorConfig.lidSense
    print("\nWithout the follow-up trigger (current detector): " + (0..<4).map { g in "\(pairs[(g * perGap)..<((g + 1) * perGap)].filter { count(off, $0) == 2 }.count)/\(perGap)" }.joined(separator: " · "))
    off.refractory = 0.22; off.rearmQuiet = 0.02
    print("Normal trigger only, 220 ms re-arm after 20 ms quiet: " + (0..<4).map { g in "\(pairs[(g * perGap)..<((g + 1) * perGap)].filter { count(off, $0) == 2 }.count)/\(perGap)" }.joined(separator: " · "))
    print("\nCaveat: the fixture windows end 170 ms after each tap, so in pairs ≥ 200 ms apart the first tap's late wobble is missing — those columns are optimistic.")
case "sides":
    // Left/right only (tap gestures): the 2 × 2 fixture's columns become the two sides.
    let (grid, all, _) = loadFixture()
    let samples = all.map { s -> TrainingSample in var x = s; x.zone = grid.col(of: s.zone); return x }
    print("## Left / right from REAL taps (reference fixture, \(samples.count) taps; columns of the 2 × 2 grid)\n")
    print("Accuracy on held-out taps when calibrated with n taps per side (100 random draws).\n")
    print("| features up to | 2/side | 3/side | 4/side | 5/side | 8/side |\n|---:|---:|---:|---:|---:|---:|")
    for post in [0.02, 0.03, 0.04, 0.05, 0.08] {
        var o = ModelOptions(); o.post = post
        let curve = ClassifierEvaluation.learningCurve(samples, options: o, sizes: [2, 3, 4, 5, 8], repeats: 100)
        print("| \(Int(post * 1000)) ms | " + curve.map { pct($0.1) }.joined(separator: " | ") + " |")
    }
    let top = samples.enumerated().filter { grid.row(of: all[$0.offset].zone) == 0 }.map(\.element)
    print("\nTop corners only (\(top.count) taps) — where the gesture guide tells people to tap:\n")
    print("| features up to | 2/side | 3/side | 4/side | 5/side | 8/side |\n|---:|---:|---:|---:|---:|---:|")
    for post in [0.02, 0.03, 0.04, 0.05, 0.08] {
        var o = ModelOptions(); o.post = post
        let curve = ClassifierEvaluation.learningCurve(top, options: o, sizes: [2, 3, 4, 5, 8], repeats: 100)
        print("| \(Int(post * 1000)) ms | " + curve.map { pct($0.1) }.joined(separator: " | ") + " |")
    }
case "classify":
    let (grid, samples, _) = loadFixture()
    print("## Zone classification — REAL recorded taps (reference fixture: \(samples.count) taps, \(grid.title), M3 MacBook Air)\n")
    print("Stratified 5-fold CV × 10 repeats. Window = samples up to `post` after the trigger (decision latency).")
    print("Accepted = confidence ≥ 0.6 and novelty ≤ 2.0.\n")
    print("Wrong actions = accepted taps assigned to the wrong zone (the costly error for users). Score = accepted-correct − 3 × wrong.\n")
    print("| Classifier | post | aug | accuracy (± sd) | macro-F1 | accepted | acc. of accepted | wrong actions | train ms | predict µs |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
    var best: (ClassifierScore, Double)? = nil
    for kind in ClassifierKind.allCases {
        for post in [0.05, 0.06, 0.07, 0.08, 0.09, 0.12, 0.17] {
            for aug in [0, 4] where !(aug == 4 && kind == .template) {
                var o = ModelOptions(); o.kind = kind; o.post = post; o.augmentCopies = aug
                let s = ClassifierEvaluation.crossValidate(samples, options: o)
                print("| \(kind.title) | \(Int(post * 1000)) ms | \(aug) | \(pct(s.accuracyMean)) ± \(pct(s.accuracyStd)) | \(f2(s.macroF1)) | \(pct(s.acceptRate)) | \(pct(s.acceptedAccuracy)) | \(pct(wrong(s))) | \(f2(s.trainMillis)) | \(f2(s.predictMicros)) |")
                // Simplest model wins ties: candidates are visited simplest-first, so require a strict 1-pt gain.
                if best == nil || score(s) > score(best!.0) + 0.01 { best = (s, post) }
            }
        }
    }
    if let (b, _) = best {
        print("\n**Selected:** \(b.options.kind.title), post \(Int(b.options.post * 1000)) ms, aug \(b.options.augmentCopies) — \(pct(b.accuracyMean))\n")
        print("Confusion matrix (all repeats pooled):\n")
        print(b.confusion.render { grid.name(of: $0) })
        print("\nLearning curve (taps per zone → accuracy on the rest, 20 random draws):\n")
        print("| taps/zone | accuracy |\n|---:|---:|")
        for (n, a) in ClassifierEvaluation.learningCurve(samples, options: b.options, sizes: [2, 3, 5, 8, 10, 12]) { print("| \(n) | \(pct(a)) |") }
        print("\nOpen-set rejection (train without one zone; is that zone rejected? are known zones kept?):\n")
        print("| novelty limit | unknown zone rejected | known zone kept |\n|---:|---:|---:|")
        for (f, rej, kept) in ClassifierEvaluation.openSet(samples, options: b.options, factors: [1.0, 1.25, 1.5, 2.0, 3.0]) {
            print("| \(f2(f)) | \(pct(rej)) | \(pct(kept)) |")
        }
        // Coarser layouts derived from the same taps.
        let lr = samples.map { TrainingSample(zone: grid.col(of: $0.zone), window: $0.window) }
        let tb = samples.map { TrainingSample(zone: grid.row(of: $0.zone), window: $0.window) }
        print("\nMerged layouts with the selected model: left/right \(pct(ClassifierEvaluation.crossValidate(lr, options: b.options).accuracyMean)), top/bottom \(pct(ClassifierEvaluation.crossValidate(tb, options: b.options).accuracyMean))")
    }
    // Validator margins on real taps.
    print("\n### Physics measures on the real taps (validator margins)\n")
    let m = samples.map { ImpulseValidator.measure($0.window, preMotion: 0, slowRotation: 0) }
    for (name, v) in [("peak gyro °/s", m.map(\.peakGyro)), ("peak accel g", m.map(\.peakAccel)), ("torque ratio °/s/g", m.map(\.torqueRatio)), ("effective freq Hz (window)", m.map(\.effectiveFrequency))] {
        print("- \(name): min \(f2(v.min()!)), p5 \(f2(Stats.percentile(v, 5))), median \(f2(Stats.median(v))), p95 \(f2(Stats.percentile(v, 95))), max \(f2(v.max()!))")
    }
    let v90 = samples.map { ImpulseValidator.measure($0.window.truncated(post: 0.09), preMotion: 0, slowRotation: 0).effectiveFrequency }
    print("- effective freq Hz (90 ms window): min \(f2(v90.min()!)), median \(f2(Stats.median(v90))), max \(f2(v90.max()!))")
    let pass = m.filter { ImpulseValidator.check($0, ValidatorConfig()) == nil }.count
    print("- Real taps passing the default validator (full window): \(pass)/\(m.count)")
    for post in [0.08, 0.17] {
        let mm = samples.map { s -> ValidationMeasures in
            let w = s.window.truncated(post: post)
            // Pre-motion from the real pre-trigger samples in the window (first 30 ms).
            let pre = w.gyroMagnitude.prefix(max(0, w.onset() - 8)).max() ?? 0
            return ImpulseValidator.measure(w, preMotion: pre, slowRotation: 0)
        }
        let fails = mm.compactMap { ImpulseValidator.check($0, ValidatorConfig()) }
        let ef = mm.map(\.effectiveFrequency)
        print("- \(Int(post * 1000)) ms window: real taps passing \(mm.count - fails.count)/\(mm.count); eff. freq p95 \(f2(Stats.percentile(ef, 95))) max \(f2(ef.max()!)); failures: \(fails.map(\.rawValue))")
    }

case "idle":
    guard CommandLine.arguments.count > 2 else { fail("lidbench idle <recording.lsrec>") }
    let rec: Recording
    do { rec = decimated(try Recording.read(from: URL(fileURLWithPath: CommandLine.arguments[2]))) } catch { fail("\(error)") }
    print("## Idle noise — REAL recording `\(rec.meta.name)` (\(rec.meta.hardwareModel ?? "?"), \(String(format: "%.0f", rec.duration)) s, gyro \(f2(rec.meta.gyroRate ?? 0)) Hz)\n")
    let raw = rec.samples.filter { $0.kind == .gyro }.map(\.v)
    let mean = raw.reduce(Vec3.zero, +) / Double(raw.count)
    let sd = (raw.map { ($0 - mean) * ($0 - mean) }.reduce(Vec3.zero, +) / Double(raw.count))
    print("Raw gyro bias (°/s): \(f2(mean.x)), \(f2(mean.y)), \(f2(mean.z)); std: \(f2(sd.x.squareRoot())), \(f2(sd.y.squareRoot())), \(f2(sd.z.squareRoot()))\n")
    print("| trigger filter | RMS °/s | p99 °/s | p99.9 °/s | max °/s | idle false triggers (per variant) |")
    print("|---|---:|---:|---:|---:|---|")
    for spec: FilterSpec in [.onePoleHighPass(cutoff: 5), .bandPass(low: 3, high: 40), .bandPass(low: 3, high: 20), .bandPass(low: 8, high: 200)] {
        var f = spec.make(sampleRate: rec.meta.gyroRate ?? 800)
        var mags: [Double] = []
        for (i, v) in raw.enumerated() { let y = f.process(v); if i > 800 { mags.append((y * y).sum().squareRoot()) } }
        let rms = (mags.map { $0 * $0 }.reduce(0, +) / Double(mags.count)).squareRoot()
        let fps = variants.filter { $0.triggerFilter == spec }.map { v in
            let r = DetectionEvaluation.run(rec, config: v)
            return "\(v.name.prefix(2)): \(r.triggers - r.rejectedByValidator.values.reduce(0, +))"
        }.joined(separator: ", ")
        print("| \(spec) | \(f2(rms)) | \(f2(Stats.percentile(mags, 99))) | \(f2(Stats.percentile(mags, 99.9))) | \(f2(mags.max() ?? 0)) | \(fps) |")
    }

case "everyday":
    // Real recordings of ordinary use with no intentional taps: every accepted trigger is a false positive.
    let paths = CommandLine.arguments.dropFirst(2).filter { $0.hasSuffix(".lsrec") }
    for p in paths {
        guard let rec = readRecording(p) else { print("Could not read \(p)"); continue }
        let inputs = rec.meta.inputEvents ?? []
        let minutes = rec.duration / 60
        let counts = Dictionary(grouping: inputs, by: \.kind).mapValues(\.count)
        print("## Everyday use — REAL recording `\(rec.meta.name)` (\(rec.meta.hardwareModel ?? "?"), \(f2(minutes)) min, no intentional taps)\n")
        print("OS input during recording: " + counts.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ") + "\n")
        print("| Variant | triggers | after validator | after validator + input gate | FP/min (final) | triggers near keys/clicks/scroll |")
        print("|---|---:|---:|---:|---:|---:|")
        let near = inputs.filter { $0.kind != .pointer }.map(\.t).sorted()
        for v in variants {
            var det = StreamingDetector(config: v, sampleRate: rec.meta.gyroRate ?? 800)
            var trig = 0, valid = 0, final = 0, nearInput = 0
            let gate = InputGate(before: 0.3, after: min(0.15, v.post - 0.02))
            for s in rec.samples {
                guard let e = det.process(s) else { continue }
                trig += 1
                if InputGate(before: 0.5, after: 0.5).blocks(trigger: e.triggerTime, times: near) { nearInput += 1 }
                if v == .lidSense, CommandLine.arguments.contains("--verbose") {
                    let m = e.measures
                    print(String(format: "    t=%.2f peak %.2f °/s accel %.4f g ratio %.0f f %.1f Hz pre %.2f slow %.2f thr %.2f → %@",
                                 e.triggerTime - rec.samples[0].t, m.peakGyro, m.peakAccel, m.torqueRatio, m.effectiveFrequency, m.preMotionRatio, m.slowRotation, e.threshold, e.rejection?.rawValue ?? "ACCEPTED"))
                }
                guard e.rejection == nil else { continue }
                valid += 1
                if !gate.blocks(trigger: e.triggerTime, times: near) { final += 1 }
            }
            print("| \(v.name) | \(trig) | \(valid) | \(final) | \(f2(Double(final) / minutes)) | \(nearInput) |")
        }
        print("")
    }

case "detect":
    let (_, samples, ids) = loadFixture()
    let background = arg("background").flatMap(readRecording)
        .map { Simulator.quietestSegment($0, seconds: 20) }
    let seeds = Int(arg("seeds") ?? "5") ?? 5
    // No leakage: odd-id taps calibrate the model, even-id taps are only ever used as test events.
    let calib = zip(samples, ids).filter { $0.1 % 2 == 1 }.map(\.0)
    let test = zip(samples, ids).filter { $0.1 % 2 == 0 }.map(\.0)
    let sourceName = background == nil ? "SIMULATED (synthetic background)" : "HYBRID (real idle background from \(background!.meta.hardwareModel ?? "?"), real taps, modelled disturbances)"
    print("## Detection — \(sourceName)\n")
    print("Seeds: \(seeds). Each scenario: \(test.count) real test taps + 40 s of each negative category. Calibration taps (\(calib.count)) are disjoint from test taps.\n")
    var rows: [(DetectorConfig, [DetectionReport], [DetectionReport], [DetectionReport])] = []
    var allMeasures: [(EventCategory?, ValidationMeasures)] = []
    for v in variants {
        var plain: [DetectionReport] = [], withModel: [DetectionReport] = [], gated: [DetectionReport] = []
        for seed in 0..<seeds {
            var sim = Simulator(seed: UInt64(seed) &+ 7)
            let calRec = sim.scenario(taps: calib.map { ($0.window, $0.zone) }, background: background, negativeSeconds: 2)
            let calSamples = DetectionEvaluation.calibrationSamples(calRec, config: v)
            var opts = ModelOptions(); opts.post = v.post
            let model = ZoneModel(samples: calSamples, options: opts)
            let rec = sim.scenario(taps: test.map { ($0.window, $0.zone) }, background: background)
            plain.append(DetectionEvaluation.run(rec, config: v))
            gated.append(DetectionEvaluation.run(rec, config: v, gate: InputGate(before: 0.3, after: min(0.15, v.post - 0.02))))
            withModel.append(DetectionEvaluation.run(rec, config: v, model: model, gate: InputGate(before: 0.3, after: min(0.15, v.post - 0.02))))
            if v == .lidSense { allMeasures += DetectionEvaluation.measures(rec, config: v) }
        }
        rows.append((v, plain, withModel, gated))
    }
    func agg(_ rs: [DetectionReport], _ f: (DetectionReport) -> Double) -> Double { Stats.mean(rs.map(f)) }
    print("### Detector only (every accepted trigger counts)\n")
    print("| Variant | precision | recall | F1 | FNR | FP/min (all negatives) | median latency | CPU % core | ns/sample |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
    for (v, p, _, _) in rows {
        let lat = Stats.median(p.flatMap(\.latencies)) * 1000
        print("| \(v.name) | \(pct(agg(p) { $0.precision })) | \(pct(agg(p) { $0.recall })) | \(f2(agg(p) { $0.f1 })) | \(pct(agg(p) { $0.falseNegativeRate })) | \(f2(agg(p) { $0.falsePositivesPerMinute })) | \(Int(lat)) ms | \(String(format: "%.3f", agg(p) { $0.cpuPercentOfCore })) | \(Int(agg(p) { $0.nanosPerSample })) |")
    }
    print("\n### False positives per minute by category (detector only)\n")
    let cats: [EventCategory] = [.typing, .trackpad, .desk, .movement, .accidental, .environment, .idle]
    print("| Variant | " + cats.map(\.title).joined(separator: " | ") + " |")
    print("|---|" + cats.map { _ in "---:" }.joined(separator: "|") + "|")
    for (v, p, _, _) in rows { print("| \(v.name) | " + cats.map { c in f2(agg(p) { $0.falsePositivesPerMinute(c) }) }.joined(separator: " | ") + " |") }
    print("\n### Detector + OS input gate (keys/clicks within −300 ms…+min(150 ms, post−20 ms))\n")
    print("| Variant | precision | recall | F1 | FP/min | " + cats.map(\.title).joined(separator: " | ") + " |")
    print("|---|---:|---:|---:|---:|" + cats.map { _ in "---:" }.joined(separator: "|") + "|")
    for (v, _, _, g) in rows {
        print("| \(v.name) | \(pct(agg(g) { $0.precision })) | \(pct(agg(g) { $0.recall })) | \(f2(agg(g) { $0.f1 })) | \(f2(agg(g) { $0.falsePositivesPerMinute })) | " + cats.map { c in f2(agg(g) { $0.falsePositivesPerMinute(c) }) }.joined(separator: " | ") + " |")
    }
    print("\n### Full pipeline (detector + input gate + zone model with confidence/novelty rejection)\n")
    print("| Variant | precision | recall | F1 | FP/min | zone accuracy (accepted taps) | taps lost to rejection |")
    print("|---|---:|---:|---:|---:|---:|---|")
    for (v, _, m, _) in rows {
        let zc = m.map(\.zoneCorrect).reduce(0, +), ze = m.map(\.zoneEvaluated).reduce(0, +)
        var lost: [RejectionReason: Int] = [:]
        for r in m { for (k, n) in r.tapsRejected { lost[k, default: 0] += n } }
        let lostText = lost.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")
        print("| \(v.name) | \(pct(agg(m) { $0.precision })) | \(pct(agg(m) { $0.recall })) | \(f2(agg(m) { $0.f1 })) | \(f2(agg(m) { $0.falsePositivesPerMinute })) | \(pct(Double(zc) / Double(max(ze, 1)))) | \(lostText.isEmpty ? "–" : lostText) |")
    }

    print("\n### Validator measures per category (LidSense trigger, all triggers, pooled over seeds)\n")
    print("| category | n | torque ratio p5/p50 | eff. freq p50/p95 Hz | pre-motion p50/p95 | slow rotation p50/p95 °/s | peak p50 |")
    print("|---|---:|---:|---:|---:|---:|---:|")
    for c in [EventCategory.tap] + cats {
        let m = allMeasures.filter { $0.0 == c }.map(\.1)
        guard !m.isEmpty else { continue }
        func p(_ v: [Double], _ q: Double) -> String { f2(Stats.percentile(v, q)) }
        print("| \(c.title) | \(m.count) | \(p(m.map(\.torqueRatio), 5)) / \(p(m.map(\.torqueRatio), 50)) | \(p(m.map(\.effectiveFrequency), 50)) / \(p(m.map(\.effectiveFrequency), 95)) | \(p(m.map(\.preMotionRatio), 50)) / \(p(m.map(\.preMotionRatio), 95)) | \(p(m.map(\.slowRotation), 50)) / \(p(m.map(\.slowRotation), 95)) | \(p(m.map(\.peakGyro), 50)) |")
    }

case "replay":
    let paths = CommandLine.arguments.dropFirst(2).filter { $0.hasSuffix(".lsrec") && !$0.hasPrefix("--") }
    let calibration = arg("calibration").flatMap(readRecording)
    for p in paths {
        guard let rec = readRecording(p) else { print("Could not read \(p)"); continue }
        print("## Replay `\(rec.meta.name)` — \(rec.meta.source.rawValue.uppercased()) (\(rec.meta.hardwareModel ?? "?"), \(Int(rec.duration)) s)\n")
        print("| Variant | taps | TP | FN | FP | FP/min | zone acc |\n|---|---:|---:|---:|---:|---:|---:|")
        for v in variants {
            var opts = ModelOptions(); opts.post = v.post
            let model = calibration.flatMap { ZoneModel(samples: DetectionEvaluation.calibrationSamples($0, config: v), options: opts) }
            let r = DetectionEvaluation.run(rec, config: v, model: model)
            print("| \(v.name) | \(r.tapsLabelled) | \(r.truePositives) | \(r.falseNegatives) | \(r.totalFalsePositives) | \(f2(r.falsePositivesPerMinute)) | \(r.zoneEvaluated > 0 ? pct(Double(r.zoneCorrect) / Double(r.zoneEvaluated)) : "–") |")
        }
        print("")
    }

case "latency":
    // How soon can a tap be decided? REAL taps (reference fixture + this Mac's calibration taps) and REAL
    // everyday recordings, decided at different delays after the trigger.
    let (_, fixture, _) = loadFixture()
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    let profiles = ConfigurationStore(root: root).loadProfiles().profiles
    let regionSets: [(String, [TrainingSample])] = profiles.compactMap { p in
        guard let c = p.gestures.calibration, c.grid == .regions, Set(c.samples.map(\.zone)).count >= 2 else { return nil }
        return (p.name, c.samples)
    }
    var lidTaps: [(String, TapWindow)] = fixture.map { ("reference", $0.window) }
    for (n, s) in regionSets { lidTaps += s.filter { $0.zone < 3 }.map { (n, $0.window) } }
    for p in profiles { if let c = p.calibration, !c.grid.isRegions { lidTaps += c.samples.filter { !c.grid.isBody($0.zone) }.map { ("\(p.name) zones", $0.window) } } }
    let posts = (arg("posts") ?? "0.03,0.04,0.05,0.06,0.08").split(separator: ",").compactMap { Double($0) }
    func measures(_ w0: TapWindow, _ post: Double) -> ValidationMeasures {
        let w = w0.truncated(post: post)
        let pre = w.gyroMagnitude.prefix(max(0, w.onset() - 8)).max() ?? 0
        return ImpulseValidator.measure(w, preMotion: pre, slowRotation: 0)
    }
    let vcfg = ValidatorConfig()
    print("## Decision delay — REAL taps (\(lidTaps.count) lid taps: reference fixture + this Mac's calibrations)\n")
    print("| decide at | lid taps passing validator | eff. freq p95 / max | failures |\n|---:|---:|---:|---|")
    for post in posts {
        let m = lidTaps.map { measures($0.1, post) }
        let fails = m.compactMap { ImpulseValidator.check($0, vcfg) }
        let ef = m.map(\.effectiveFrequency)
        let fc = Dictionary(grouping: fails, by: { $0 }).map { "\($0.key.rawValue) \($0.value.count)" }.sorted().joined(separator: ", ")
        print("| \(Int(post * 1000)) ms | \(m.count - fails.count)/\(m.count) | \(f2(Stats.percentile(ef, 95))) / \(f2(ef.max() ?? 0)) | \(fc) |")
    }
    // Region recognition (gesture profiles): leave-one-out with the live decision rules.
    print("\n### Region recognition — REAL calibration taps, leave-one-out, live accept rules\n")
    print("| profile | taps | decide at | correct & accepted | wrong action | not accepted |\n|---|---:|---:|---:|---:|---:|")
    for (name, s) in regionSets {
        for post in posts {
            var o = ModelOptions(); o.post = min(post, GestureSettings.featurePost)
            var ok = 0, bad = 0, none = 0
            for i in s.indices {
                var rest = s; let t = rest.remove(at: i)
                guard let m = ZoneModel(samples: rest, options: o) else { continue }
                let body = t.zone >= 3
                let v = ImpulseValidator.check(measures(t.window, post), vcfg)
                if let v, !(body && TapEngine.bodyTolerated.contains(v)) { if CommandLine.arguments.contains("--verbose"), post == posts.last { print("    \(name) tap \(i) zone \(t.zone) validator \(v.rawValue)") }; none += 1; continue }
                let p = m.predict(t.window)
                let pBody = p.zone >= 3
                let conf = pBody ? TapEngine.bodyMinConfidence : 0.6, nov = pBody ? TapEngine.bodyMaxNovelty : 2.5
                if CommandLine.arguments.contains("--verbose"), post == posts.last { print("    \(name) tap \(i) zone \(t.zone) → \(p.zone) conf \(f2(p.confidence)) nov \(f2(p.novelty)) validator \(v?.rawValue ?? "ok") rate \(t.window.sampleRate) n \(t.window.count)") }
                if (v != nil && !pBody) || p.confidence < conf || p.novelty > nov { none += 1 } else if p.zone == t.zone { ok += 1 } else { bad += 1 }
            }
            print("| \(name) | \(s.count) | \(Int(post * 1000)) ms | \(ok) | \(bad) | \(none) |")
        }
    }
    // False triggers in everyday use (no intentional taps) — full engine with each gesture profile's model.
    let recs = CommandLine.arguments.dropFirst(2).filter { $0.hasSuffix(".lsrec") }.compactMap(readRecording)
    if !recs.isEmpty {
        print("\n### Everyday use — REAL recordings, no intentional taps (every accepted event is a false trigger)\n")
        print("| recording | min | decide at | triggers | accepted (validator only) | accepted (gesture engine, all regions) |\n|---|---:|---:|---:|---:|---:|")
        let model: ZoneModel? = regionSets.first.flatMap { var o = ModelOptions(); o.post = GestureSettings.featurePost; return ZoneModel(samples: $0.1, options: o) }
        for rec in recs {
            let inputs = (rec.meta.inputEvents ?? []).filter { $0.kind != .pointer }.map(\.t).sorted()
            for post in posts {
                var c = DetectorConfig.lidSense; c.post = post; c.accelTrigger = AccelTrigger(); c.followUp = FollowUpTrigger()
                var det = StreamingDetector(config: c, sampleRate: rec.meta.gyroRate ?? 800)
                var e = TapEngine(config: c, sampleRate: rec.meta.gyroRate ?? 800)
                e.model = model; e.mode = .live; e.gestureMode = true; e.lidGate = false
                e.bodyZones = [3, 4, 5]
                var trig = 0, valid = 0, acc = 0
                for smp in rec.samples {
                    if let ev = det.process(smp) {
                        trig += 1
                        if ev.rejection == nil, !InputGate().blocks(trigger: ev.triggerTime, times: inputs.filter { $0 <= ev.decisionTime }) { valid += 1 }
                    }
                    if let o = e.process(smp, inputTimes: { inputs.filter { $0 <= smp.t } }), o.acceptedZone != nil, !o.followUp { acc += 1 }
                }
                print("| \(rec.meta.name) | \(f2(rec.duration / 60)) | \(Int(post * 1000)) ms | \(trig) | \(valid) | \(acc) |")
            }
        }
    }

case "early":
    // Two-stage decision: decide at `early` when the physics checks pass there, else wait for the normal
    // 80 ms decision. Risk = events that pass early but would have been rejected at 80 ms.
    let early = Double(arg("at") ?? "0.04") ?? 0.04
    let recs = CommandLine.arguments.dropFirst(2).filter { $0.hasSuffix(".lsrec") }.compactMap(readRecording)
    print("## Early decision at \(Int(early * 1000)) ms vs 80 ms — REAL everyday recordings (no intentional taps)\n")
    print("| recording | events | pass @80 (validator+input gate) | pass early | pass early but not @80 (new false triggers) | input arriving \(Int(early * 1000))–80 ms after trigger |\n|---|---:|---:|---:|---:|---:|")
    for rec in recs {
        let inputs = (rec.meta.inputEvents ?? []).filter { $0.kind != .pointer }.map(\.t).sorted()
        var c = DetectorConfig.lidSense; c.accelTrigger = AccelTrigger()
        var det = StreamingDetector(config: c, sampleRate: rec.meta.gyroRate ?? 800)
        var n = 0, late = 0, ear = 0, newFP = 0, lateInput = 0
        for smp in rec.samples {
            guard let e = det.process(smp) else { continue }
            n += 1
            let w = e.window.truncated(post: early)
            var m = ImpulseValidator.measure(w, preMotion: 0, slowRotation: e.measures.slowRotation)
            m.preMotionRatio = e.measures.preMotionRatio * e.measures.peakGyro / max(m.peakGyro, 1e-6)
            let okLate = e.rejection == nil && !InputGate().blocks(trigger: e.triggerTime, times: inputs)
            let okEarly = ImpulseValidator.check(m, ValidatorConfig()) == nil
                && !InputGate(before: 0.3, after: early).blocks(trigger: e.triggerTime, times: inputs)
            if inputs.contains(where: { $0 > e.triggerTime + early && $0 <= e.triggerTime + 0.08 }) { lateInput += 1 }
            if okLate { late += 1 }
            if okEarly { ear += 1; if !okLate { newFP += 1
                if CommandLine.arguments.contains("--verbose") { print("    t=\(f2(e.triggerTime - rec.samples[0].t)) early \(m) late \(e.measures) \(e.rejection?.rawValue ?? "gate")") } } }
        }
        print("| \(rec.meta.name) | \(n) | \(late) | \(ear) | \(newFP) | \(lateInput) |")
    }
    // Classic zone models: does a 40 ms feature window recognise zones as well as 80 ms?
    let (_, fixture, _) = loadFixture()
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    var sets: [(String, [TrainingSample])] = [("reference 2×2", fixture)]
    for p in ConfigurationStore(root: root).loadProfiles().profiles { if let c = p.calibration, !c.grid.isRegions { sets.append(("\(p.name) \(c.grid.title)", c.samples)) } }
    print("\n### Zone recognition by feature window — REAL taps, 5-fold CV × 10\n")
    print("| taps | window | accuracy | accepted | wrong actions |\n|---|---:|---:|---:|---:|")
    for (name, s) in sets { for post in [early, 0.05, 0.08] {
        var o = ModelOptions(); o.post = post
        let r = ClassifierEvaluation.crossValidate(s, options: o, maxNovelty: 2.5)
        print("| \(name) (\(s.count)) | \(Int(post * 1000)) ms | \(pct(r.accuracyMean)) | \(pct(r.acceptRate)) | \(pct(wrong(r))) |")
    } }

case "learning":
    // Learning from everyday taps, on REAL taps replayed in a random order: calibrate with `--calib` taps per
    // zone, use `--live` more per zone as everyday taps (ignored taps are retried at once, as people do), then
    // score held-out taps the model never saw (5 per zone) with the live accept rules.
    let (grid, fixture, _) = loadFixture()
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    var sets: [(String, ZoneGrid, [TrainingSample])] = [("reference 2×2 (M3 Air)", grid, fixture)]
    for p in ConfigurationStore(root: root).loadProfiles().profiles {
        if let c = p.calibration, !c.grid.isRegions { sets.append(("\(p.name) \(c.grid.title)", c.grid, c.samples)) }
    }
    let repeats = Int(arg("repeats") ?? "40") ?? 40
    let nCal = Int(arg("calib") ?? "4") ?? 4, nTest = 5
    var o = ModelOptions(); o.post = 0.04
    var noRetry = LearningPolicy.standard; noRetry.learnRetries = false
    var anyNovelty = LearningPolicy.standard; anyNovelty.maxNovelty = nil
    let policies: [(String, LearningPolicy?)] = [("no learning", nil), ("previous rule (very familiar taps, 6/zone)", .previous),
                                                 ("new rule without retries", noRetry), ("new rule, no novelty limit", anyNovelty),
                                                 ("**new rule** (confident familiar taps + retries, 15/zone)", .standard)]
        + (CommandLine.arguments.contains("--sweep") ? [2.0].map { n -> (String, LearningPolicy?) in var p = LearningPolicy.standard; p.maxNovelty = n; return ("sweep: novelty ≤ \(n)", p) }
           + [0.98].map { c -> (String, LearningPolicy?) in var p = LearningPolicy.standard; p.minConfidence = c; return ("sweep: confidence ≥ \(c)", p) } : [])
    func decide(_ m: ZoneModel, _ w: TapWindow) -> (zone: Int?, guess: Int, reason: RejectionReason?, conf: Double, nov: Double) {
        let p = m.predict(w)
        if p.novelty > 2.5 { return (nil, p.zone, .unfamiliar, p.confidence, p.novelty) }
        if p.confidence < 0.6 { return (nil, p.zone, .uncertain, p.confidence, p.novelty) }
        return (p.zone, p.zone, nil, p.confidence, p.novelty)
    }
    for (setName, g, all) in sets {
        let zones = Array(Set(all.map(\.zone))).sorted()
        let perZone = zones.map { z in all.filter { $0.zone == z }.count }.min() ?? 0
        let nLive = min(Int(arg("live") ?? "6") ?? 6, perZone - nCal - nTest)
        guard nLive > 0 else { print("\(setName): too few taps per zone (\(perZone)) for \(nCal) + live + \(nTest)\n"); continue }
        print("## Learning from use — REAL taps replayed: \(setName), \(all.count) taps\n")
        print("Calibrate with \(nCal)/zone, then \(nLive)/zone everyday taps, then \(nTest)/zone held-out taps scored with the live rules. \(repeats) random draws.\n")
        print("| learning | correct & acted on | wrong action | ignored | learned taps kept |\n|---|---:|---:|---:|---:|")
        for (pname, policy) in policies {
            var ok = 0, bad = 0, none = 0, kept = 0, total = 0
            for r in 0..<repeats {
                var rng = SplitMix64(seed: UInt64(r) &+ 77)
                var calib: [TrainingSample] = [], test: [TrainingSample] = [], live: [TrainingSample] = []
                for z in zones {
                    let s = all.filter { $0.zone == z }.shuffled(using: &rng)
                    calib += s.prefix(nCal); test += s.suffix(nTest); live += s.dropFirst(nCal).prefix(nLive)
                }
                var cal = Calibration(grid: g, samples: calib, windowFilter: .bandPass(low: 3, high: nil), post: 0.17)
                if let policy {
                    var queue = live.shuffled(using: &rng)
                    var t = 0.0
                    var lastIgnored: (reason: RejectionReason, guess: Int, t: Double, w: TapWindow)? = nil
                    while !queue.isEmpty {
                        let tap = queue.removeFirst()
                        t += 1
                        guard let m = ZoneModel(samples: cal.samples + cal.learned, options: o) else { break }
                        let d = decide(m, tap.window)
                        if let z = d.zone {
                            var taps: [(window: TapWindow, zone: Int)] = []
                            if let li = lastIgnored, AdaptiveLearning.isRetry(ignored: li.reason, guess: li.guess, at: li.t, acceptedZone: z, at: t, policy: policy) {
                                taps.append((li.w, z))
                            }
                            if AdaptiveLearning.shouldConsider(confidence: d.conf, novelty: d.nov, noveltyLimit: 2.5, policy: policy) { taps.append((tap.window, z)) }
                            lastIgnored = nil
                            if let u = AdaptiveLearning.learn(taps, into: cal, options: o, policy: policy) { cal = u }
                        } else {
                            lastIgnored = (d.reason!, d.guess, t, tap.window)
                            // The user taps the same place again.
                            if let i = queue.firstIndex(where: { $0.zone == tap.zone }) { queue.insert(queue.remove(at: i), at: 0) }
                        }
                    }
                }
                kept += cal.learned.count
                guard let m = ZoneModel(samples: cal.samples + cal.learned, options: o) else { continue }
                for s in test {
                    total += 1
                    let d = decide(m, s.window)
                    if let z = d.zone { if z == s.zone { ok += 1 } else { bad += 1 } } else { none += 1 }
                }
            }
            let n = Double(max(total, 1))
            print("| \(pname) | \(pct(Double(ok) / n)) | \(pct(Double(bad) / n)) | \(pct(Double(none) / n)) | \(f2(Double(kept) / Double(repeats))) |")
        }
        print("")
    }

case "e2e":
    // The live engine, Fast with and without the two-stage decision.
    let (_, fixture, _) = loadFixture()
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    let regionProfile = ConfigurationStore(root: root).loadProfiles().profiles.first { $0.gestures.calibration.map { Set($0.samples.map(\.zone)).count == 6 } ?? false }
    let model: ZoneModel? = regionProfile.flatMap { p in var o = ModelOptions(); o.post = GestureSettings.featurePost; return ZoneModel(samples: p.gestures.calibration!.samples, options: o) }
    func config(_ early: Double?) -> DetectorConfig {
        var c = DetectorConfig.lidSense; c.early = early; c.accelTrigger = AccelTrigger(); c.followUp = FollowUpTrigger(); return c
    }
    func engine(_ c: DetectorConfig, model: ZoneModel?) -> TapEngine {
        var e = TapEngine(config: c); e.mode = .live; e.gestureMode = true; e.lidGate = false; e.model = model; e.bodyZones = [3, 4, 5]; return e
    }
    print("## Live engine, Fast — 80 ms only vs two-stage (40 ms when clear)\n")
    print("Taps: HYBRID — each of the \(fixture.count) REAL reference taps placed in a synthetic quiet stream; tap gestures, no zone model (every valid tap counts).\n")
    print("| decision | taps recognised | decided at 40 ms | median latency | wrong extra events |\n|---|---:|---:|---:|---:|")
    for early in [nil, 0.04] as [Double?] {
        var got = 0, fast = 0, extra = 0
        var lat: [Double] = []
        for (i, s) in fixture.enumerated() {
            var e = engine(config(early), model: nil)
            let outs = tapStream(seconds: 6, taps: [(4, s.window)], seed: UInt64(i)).compactMap { e.process($0) }.filter { $0.acceptedZone != nil && !$0.followUp }
            if !outs.isEmpty { got += 1; lat.append(outs[0].latency * 1000); if outs[0].latency < 0.06 { fast += 1 } }
            extra += max(0, outs.count - 1)
        }
        print("| \(early == nil ? "80 ms" : "two-stage") | \(got)/\(fixture.count) | \(fast) | \(f2(Stats.median(lat))) ms | \(extra) |")
    }
    let recs = CommandLine.arguments.dropFirst(2).filter { $0.hasSuffix(".lsrec") }.compactMap(readRecording)
    if !recs.isEmpty {
        print("\nEveryday use: REAL recordings with no intentional taps, live engine with \(regionProfile.map { "the \($0.name) profile's 6-region model" } ?? "no model"); every accepted tap is a false trigger.\n")
        print("| recording | min | false triggers, 80 ms | false triggers, two-stage |\n|---|---:|---:|---:|")
        for rec in recs {
            let inputs = (rec.meta.inputEvents ?? []).filter { $0.kind != .pointer }.map(\.t).sorted()
            var counts: [Int] = []
            for early in [nil, 0.04] as [Double?] {
                var e = engine(config(early), model: model)
                counts.append(rec.samples.compactMap { smp in e.process(smp, inputTimes: { inputs.filter { $0 <= smp.t } }) }.filter { $0.acceptedZone != nil && !$0.followUp }.count)
            }
            print("| \(rec.meta.name) | \(f2(rec.duration / 60)) | \(counts[0]) | \(counts[1]) |")
        }
    }

case "inspect":
    // Physics of each stored tap (calibration and learned) per profile and region.
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    for p in ConfigurationStore(root: root).loadProfiles().profiles {
        guard let c = p.gestures.calibration else { continue }
        print("## \(p.name): \(c.samples.count) calibration, \(c.learned.count) learned\n")
        print("| kind | region | n | peak °/s | peak g | torque °/s/g | freq Hz | accel dir z | early roll/yaw | window ms |\n|---|---|---:|---|---|---|---|---|---|---:|")
        for (kind, set) in [("cal", c.samples), ("learned", c.learned)] {
            for z in Set(set.map(\.zone)).sorted() {
                let s = set.filter { $0.zone == z }
                let m = s.map { ImpulseValidator.measure($0.window.truncated(post: 0.04), preMotion: 0, slowRotation: 0) }
                func r(_ v: [Double]) -> String { "\(f2(v.min() ?? 0))–\(f2(Stats.median(v)))–\(f2(v.max() ?? 0))" }
                let f = s.map { FeatureExtractor.extract($0.window.truncated(post: 0.04)) }
                let az = f.map { $0[11] }
                let ry = f.map { abs($0[4]) + abs($0[5]) }
                let ms = s.map { Double($0.window.count - 1 - $0.window.trigger) / $0.window.sampleRate * 1000 }
                print("| \(kind) | \(TapRegion(rawValue: z)?.title ?? "\(z)") | \(s.count) | \(r(m.map(\.peakGyro))) | \(r(m.map(\.peakAccel))) | \(r(m.map(\.torqueRatio))) | \(r(m.map(\.effectiveFrequency))) | \(r(az)) | \(r(ry)) | \(f2(Stats.median(ms))) |")
            }
        }
        print("")
    }

case "regions":
    // Region recognition on this Mac's REAL calibration taps: leave-one-out with the live accept rules.
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    let withLearned = CommandLine.arguments.contains("--learned")
    for p in ConfigurationStore(root: root).loadProfiles().profiles {
        guard let c = p.gestures.calibration, Set(c.samples.map(\.zone)).count >= 2 else { continue }
        let s = c.samples
        print("## \(p.name) — \(s.count) REAL calibration taps\(withLearned ? " (+\(c.learned.count) learned in training)" : ""), leave-one-out\n")
        print("| classifier | features | spread | correct & acted on | wrong action | ignored | lid ok/wrong/ign | base ok/wrong/ign |\n|---|---:|---|---:|---:|---:|---|---|")
        for kind in [ClassifierKind.shrinkageLDA, .nearestCentroid, .knn, .logistic] { for post in [0.04, 0.06] { for held in [false, true] where !(held && (kind == .knn || kind == .logistic)) {
            var o = ModelOptions(); o.kind = kind; o.post = post; o.heldOutSpread = held
            var t = [0, 0, 0], lid = [0, 0, 0], base = [0, 0, 0]
            for i in s.indices {
                var rest = s; let x = rest.remove(at: i)
                guard let m = ZoneModel(samples: rest + (withLearned ? c.learned : []), options: o) else { continue }
                let pr = m.predict(x.window)
                let body = pr.zone >= 3
                let acted = pr.novelty <= (body ? TapEngine.bodyMaxNovelty : 2.5) && pr.confidence >= (body ? TapEngine.bodyMinConfidence : 0.6)
                let k = !acted ? 2 : pr.zone == x.zone ? 0 : 1
                t[k] += 1
                if x.zone < 3 { lid[k] += 1 } else { base[k] += 1 }
            }
            let n = Double(s.count)
            print("| \(kind.title) | \(Int(post * 1000)) ms | \(held ? "held-out" : "training") | \(pct(Double(t[0]) / n)) | \(pct(Double(t[1]) / n)) | \(pct(Double(t[2]) / n)) | \(lid.map(String.init).joined(separator: "/")) | \(base.map(String.init).joined(separator: "/")) |")
        } } }
        print("")
    }

case "limits":
    let root = arg("profiles").map { URL(fileURLWithPath: $0) } ?? ConfigurationStore.defaultRoot
    for p in ConfigurationStore(root: root).loadProfiles().profiles {
        guard let c = p.gestures.calibration, Set(c.samples.map(\.zone)).count >= 2 else { continue }
        let s = c.samples
        var o = ModelOptions(); o.post = 0.04; o.heldOutSpread = true
        var preds: [(ZonePrediction, Int)] = []
        for i in s.indices { var rest = s; let x = rest.remove(at: i); if let m = ZoneModel(samples: rest, options: o) { preds.append((m.predict(x.window), x.zone)) } }
        print("## \(p.name) (\(s.count) REAL taps, LDA 40 ms, held-out spread) — ok/wrong/ignored\n")
        print("| lid novelty ≤ | lid conf ≥ | base novelty ≤ | base conf ≥ | ok | wrong | ignored |\n|---:|---:|---:|---:|---:|---:|---:|")
        for (ln, lc, bn, bc) in [(2.5, 0.6, 2.0, 0.85), (2.0, 0.6, 1.5, 0.85), (2.0, 0.8, 1.5, 0.9), (1.5, 0.8, 1.2, 0.95), (2.0, 0.9, 2.0, 0.95), (2.5, 0.95, 2.0, 0.98), (2.5, 0.99, 2.0, 0.99)] {
            var t = [0, 0, 0]
            for (pr, z) in preds {
                let b = pr.zone >= 3
                let acted = pr.novelty <= (b ? bn : ln) && pr.confidence >= (b ? bc : lc)
                t[!acted ? 2 : pr.zone == z ? 0 : 1] += 1
            }
            print("| \(ln) | \(lc) | \(bn) | \(bc) | \(t[0]) | \(t[1]) | \(t[2]) |")
        }
        print("\nWrong ones: " + preds.filter { $0.0.zone != $0.1 }.map { "\(TapRegion(rawValue: $0.1)!.title)→\(TapRegion(rawValue: $0.0.zone)!.title) conf \(f2($0.0.confidence)) nov \(f2($0.0.novelty))" }.joined(separator: "; ") + "\n")
    }

default:
    print("lidbench classify | idle <rec> | detect [--background rec] | replay <rec>... [--calibration rec]")
}
