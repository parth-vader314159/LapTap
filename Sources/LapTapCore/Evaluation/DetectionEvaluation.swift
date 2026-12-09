import Foundation

public struct DetectionReport: Sendable {
    public var config: String
    public var source: RecordingSource
    public var tapsLabelled = 0
    public var truePositives = 0
    public var falseNegatives = 0
    public var falsePositives: [EventCategory: Int] = [:]
    public var unlabelledFalsePositives = 0
    public var negativeMinutes: [EventCategory: Double] = [:]
    public var triggers = 0
    public var rejectedByValidator: [RejectionReason: Int] = [:]
    public var tapsRejected: [RejectionReason: Int] = [:]
    public var latencies: [Double] = []
    public var zoneCorrect = 0
    public var zoneEvaluated = 0
    public var nanosPerSample = 0.0
    public var detectorBytes = 0

    public var totalFalsePositives: Int { falsePositives.values.reduce(0, +) + unlabelledFalsePositives }
    public var precision: Double { Double(truePositives) / Double(max(truePositives + totalFalsePositives, 1)) }
    public var recall: Double { Double(truePositives) / Double(max(tapsLabelled, 1)) }
    public var f1: Double { precision + recall > 0 ? 2 * precision * recall / (precision + recall) : 0 }
    public var falseNegativeRate: Double { Double(falseNegatives) / Double(max(tapsLabelled, 1)) }
    public var negativeMinutesTotal: Double { negativeMinutes.values.reduce(0, +) }
    public var falsePositivesPerMinute: Double { Double(falsePositives.values.reduce(0, +)) / max(negativeMinutesTotal, 1e-9) }
    public func falsePositivesPerMinute(_ c: EventCategory) -> Double {
        Double(falsePositives[c] ?? 0) / max(negativeMinutes[c] ?? 0, 1e-9)
    }
    /// CPU share of one core to keep up with ~1610 samples/s (gyro + accel).
    public var cpuPercentOfCore: Double { nanosPerSample * 1610 / 1e9 * 100 }
}

public enum DetectionEvaluation {
    /// Replays a labelled recording through a detector (and optionally a zone model) exactly as the live app does.
    ///
    /// Scoring: an accepted event whose trigger falls in a tap interval is a TP (first one only; later ones FP);
    /// an accepted event elsewhere is an FP attributed to the interval's category; a tap interval with no accepted
    /// event is an FN. When a model is given, events the model rejects (low confidence / unfamiliar) count as not
    /// accepted — exactly like the app.
    public static func run(_ rec: Recording, config: DetectorConfig, model: ZoneModel? = nil, gate: InputGate? = nil,
                           minConfidence: Double = 0.6, maxNovelty: Double = 2.5) -> DetectionReport {
        let inputTimes = (rec.meta.inputEvents ?? []).filter { $0.kind != .pointer }.map(\.t).sorted()
        var det = StreamingDetector(config: config, sampleRate: rec.meta.gyroRate ?? 800)
        var events: [DetectedEvent] = []
        let t0 = DispatchTime.now().uptimeNanoseconds
        for s in rec.samples { if let e = det.process(s) { events.append(e) } }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - t0)

        var r = DetectionReport(config: config.name, source: rec.meta.source)
        r.nanosPerSample = elapsed / Double(max(rec.samples.count, 1))
        r.detectorBytes = MemoryLayout<StreamingDetector>.size + 3 * 2048 * (MemoryLayout<Double>.size + MemoryLayout<Vec3>.size)
        let labels = rec.meta.labels
        r.tapsLabelled = labels.filter { $0.category == .tap }.count
        for l in labels where l.category != .tap { r.negativeMinutes[l.category, default: 0] += (l.end - l.start) / 60 }
        var matched = Set<Int>()
        r.triggers = events.count
        for e in events {
            let li = labels.firstIndex { $0.contains(e.triggerTime) }
            var rejection = e.rejection
            if rejection == nil, let gate, gate.blocks(trigger: e.triggerTime, times: inputTimes) { rejection = .inputActivity }
            var predicted: ZonePrediction?
            if rejection == nil, let model {
                let p = model.predict(e.window)
                predicted = p
                if p.novelty > maxNovelty { rejection = .unfamiliar } else if p.confidence < minConfidence { rejection = .uncertain }
            }
            if let rej = rejection {
                if let li, labels[li].category == .tap { r.tapsRejected[rej, default: 0] += 1 } else { r.rejectedByValidator[rej, default: 0] += 1 }
                continue
            }
            guard let li else { r.unlabelledFalsePositives += 1; continue }
            let label = labels[li]
            if label.category == .tap, !matched.contains(li) {
                matched.insert(li)
                r.truePositives += 1
                r.latencies.append(e.latency)
                if let p = predicted, let z = label.zone {
                    r.zoneEvaluated += 1
                    if p.zone == z { r.zoneCorrect += 1 }
                }
            } else if label.category == .tap {
                r.falsePositives[.tap, default: 0] += 1   // double trigger on one tap
            } else {
                r.falsePositives[label.category, default: 0] += 1
            }
        }
        r.falseNegatives = r.tapsLabelled - r.truePositives
        return r
    }

    /// Every trigger's physics measures, grouped by the labelled category it fell in (validator disabled).
    public static func measures(_ rec: Recording, config: DetectorConfig) -> [(EventCategory?, ValidationMeasures)] {
        var c = config
        c.validator = nil
        c.referencePreMotionGate = false
        var det = StreamingDetector(config: c, sampleRate: rec.meta.gyroRate ?? 800)
        var out: [(EventCategory?, ValidationMeasures)] = []
        for s in rec.samples {
            guard let e = det.process(s) else { continue }
            out.append((rec.meta.labels.first { $0.contains(e.triggerTime) }?.category, e.measures))
        }
        return out
    }

    /// Extracts detector windows for labelled taps (used to build a calibration set through the real pipeline).
    public static func calibrationSamples(_ rec: Recording, config: DetectorConfig) -> [TrainingSample] {
        var det = StreamingDetector(config: config, sampleRate: rec.meta.gyroRate ?? 800)
        var out: [TrainingSample] = []
        var used = Set<Int>()
        for s in rec.samples {
            guard let e = det.process(s) else { continue }
            guard let li = rec.meta.labels.firstIndex(where: { $0.category == .tap && $0.contains(e.triggerTime) }),
                  !used.contains(li), let z = rec.meta.labels[li].zone else { continue }
            used.insert(li)
            out.append(TrainingSample(zone: z, window: e.window))
        }
        return out
    }
}
