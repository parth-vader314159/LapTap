import Foundation
import Testing
@testable import LidSenseCore

@Suite("Signal processing")
struct SignalTests {
    func rms(_ f: inout AnyFilter3, freq: Double, fs: Double = 800, seconds: Double = 3) -> Double {
        var s = 0.0, n = 0
        for i in 0..<Int(seconds * fs) {
            let t = Double(i) / fs
            let y = f.process(Vec3(sin(2 * .pi * freq * t), 0, 0))
            if t > 1 { s += y.x * y.x; n += 1 }
        }
        return (s / Double(n)).squareRoot() * 2.squareRoot()
    }

    @Test func bandPassKeepsTapBandAndRejectsBuzzAndSway() {
        var f = FilterSpec.bandPass(low: 3, high: 40).make(sampleRate: 800)
        #expect(rms(&f, freq: 8) > 0.85)       // lid rocking mode
        f.reset(); #expect(rms(&f, freq: 0.5) < 0.05)   // sway / tilt
        f.reset(); #expect(rms(&f, freq: 150) < 0.1)    // typing buzz
    }

    @Test func onePoleHighPassIsWeakerThanBiquad() {
        var one = FilterSpec.onePoleHighPass(cutoff: 5).make(sampleRate: 800)
        var two = FilterSpec.bandPass(low: 5, high: nil).make(sampleRate: 800)
        #expect(rms(&one, freq: 1) > rms(&two, freq: 1) * 2)
    }

    @Test func biquadStartsWithoutRingingOnSensorOffset() {
        var f = Biquad3(.highPass, cutoff: 3, sampleRate: 800)
        let y = f.process(Vec3(5, -3, 1))   // constant bias on the first sample
        #expect(abs(y.x) < 1e-9 && abs(y.y) < 1e-9)
    }

    @Test func noiseFloorsStayNearRestingLevelDespiteSparseImpulses() {
        var q = NoiseFloor(.quantile(q: 0.8, tau: 3), sampleRate: 800)
        var e = NoiseFloor(.emaRMS(tau: 2), sampleRate: 800)
        var rng = SplitMix64(seed: 9)
        for i in 0..<(800 * 20) {
            let base = abs(rng.gaussian()) * 0.2
            let m = i % 800 < 30 ? 8.0 : base     // a 37 ms, 8 °/s burst every second (~4 % duty)
            q.update(m); e.update(m)
        }
        // |N(0, 0.2)| has an 80th percentile of ~0.26 and an RMS of 0.2; bursts are 40× larger.
        #expect(q.level > 0.18 && q.level < 0.4)
        #expect(e.level < 0.6)   // the per-update clip keeps the EMA robust too
        #expect(q.isWarm && e.isWarm)
    }

    @Test func ringIndexingAndCopy() {
        var r = SampleRing(capacityPowerOfTwo: 8)
        for i in 0..<20 { r.append(Double(i), Vec3(Double(i), 0, 0)) }
        #expect(r.capacity == 8)
        #expect(r.contains(19) && r.contains(12) && !r.contains(11))
        #expect(r.index(atOrBefore: 15.5) == 15)
        #expect(r.index(atOrBefore: 3) == nil)
        #expect(r.copy(from: 10, to: 14).map(\.x) == [12, 13, 14])
        #expect(r.maxMagnitude(from: 12, to: 19) == 19)
    }

    @Test func effectiveFrequencyEstimatesSinusoids() {
        for f in [6.0, 20, 80] {
            let x = (0..<400).map { Vec3(sin(2 * .pi * f * Double($0) / 800), 0, 0) }
            let est = ImpulseValidator.effectiveFrequency(x[...], sampleRate: 800)
            #expect(abs(est - f) / f < 0.05)
        }
    }
}
