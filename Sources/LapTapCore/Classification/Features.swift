import Foundation

/// Compact, physically motivated tap features. Every feature is invariant to tap strength except the
/// explicit log-strength, so soft and firm taps in one zone land together.
///
/// Physics (from the 60 real reference taps): the hinge axis is the gyro x axis. Every tap pitches the
/// lid about it; *where* the tap lands shows up as (a) the sign and size of the early roll/yaw (y/z) twist —
/// left vs right — and (b) how quickly and strongly the pitch builds relative to the linear shake —
/// top vs bottom. Those cues live in the first ~40 ms after onset; the long ~6 Hz rocking that follows is
/// common to every zone and carries little location information.
public enum FeatureExtractor {
    public static let version = 2
    /// Early snapshot latencies after onset (ms).
    static let snapshotsMS: [Double] = [10, 20, 30, 40, 55, 70]

    public static var dimension: Int { 3 + 3 + 3 + 3 + 3 + 1 + 1 + snapshotsMS.count * 3 }

    public static func names() -> [String] {
        var n = ["dir.x", "dir.y", "dir.z", "early.x", "early.y", "early.z", "eG.x", "eG.y", "eG.z",
                 "adir.x", "adir.y", "adir.z", "eA.x", "eA.y", "eA.z", "log.torque", "log.strength"]
        for ms in snapshotsMS { for ax in ["x", "y", "z"] { n.append("g\(Int(ms))ms.\(ax)") } }
        return n
    }

    public static func extract(_ w: TapWindow) -> [Double] {
        let gm = w.gyroMagnitude, am = w.accelMagnitude
        let n = w.count
        let onset = w.onset()
        let start = max(0, onset - 8)
        // Peak twist after onset.
        var k = onset
        for i in onset..<n where gm[i] > gm[k] { k = i }
        let gp = max(gm[k], 1e-6)
        var ka = start
        for i in start..<min(n, am.count) where am[i] > am[ka] { ka = i }
        let ap = max(am.isEmpty ? 0 : am[ka], 1e-4)

        var f: [Double] = []
        f.reserveCapacity(dimension)
        let dir = w.gyro[k] / gp
        f += [dir.x, dir.y, dir.z]

        // Net early rotation per axis (first ~40 ms), normalised by total absolute rotation.
        var net = Vec3.zero, absSum = 1e-9
        let earlyEnd = min(n, onset + Int(0.04 * w.sampleRate))
        for i in start..<earlyEnd {
            net += w.gyro[i]
            let a = Vec3(abs(w.gyro[i].x), abs(w.gyro[i].y), abs(w.gyro[i].z))
            absSum += a.sum()
        }
        f += [net.x / absSum, net.y / absSum, net.z / absSum]

        var eg = Vec3(repeating: 1e-12), ea = Vec3(repeating: 1e-12)
        for i in start..<n {
            eg += w.gyro[i] * w.gyro[i]
            if i < w.accel.count { ea += w.accel[i] * w.accel[i] }
        }
        let egn = eg / eg.sum(), ean = ea / ea.sum()
        f += [egn.x, egn.y, egn.z]
        let adir = w.accel.isEmpty ? Vec3.zero : w.accel[ka] / ap
        f += [adir.x, adir.y, adir.z]
        f += [ean.x, ean.y, ean.z]
        f.append(log(gp / ap))
        f.append(log(gp))

        // Signed early waveform snapshots, normalised by peak (a very short template).
        for ms in snapshotsMS {
            let i = onset + Int(ms / 1000 * w.sampleRate)
            if i < n {
                // Average 3 samples to suppress sensor noise.
                let lo = max(0, i - 1), hi = min(n - 1, i + 1)
                var s = Vec3.zero
                for j in lo...hi { s += w.gyro[j] }
                s /= Double(hi - lo + 1)
                f += [s.x / gp, s.y / gp, s.z / gp]
            } else {
                f += [0, 0, 0]
            }
        }
        return f
    }

    /// Peak-normalised gyro waveform from 10 ms before onset, `length` samples, for template matching.
    public static func template(_ w: TapWindow, length: Int) -> [Vec3] {
        let onset = w.onset()
        let gp = max(w.peakGyro, 1e-6)
        let start = max(0, onset - 8)
        return (0..<length).map { j in
            let i = start + j
            return i < w.count ? w.gyro[i] / gp : .zero
        }
    }
}
