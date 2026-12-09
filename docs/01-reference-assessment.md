# Milestone 1 — Assessment of the reference implementation (yemcube/lidtap)

Inspected: the full repository at `github.com/yemcube/lidtap` (default branch, shallow clone taken 2026‑12‑04):
the Swift app (`LidTapApp/Sources`, ~6.3k lines), its tests, the Python prototype (`lidtap/`), the
technical write‑up (`LidTap.md`), and the research report plus five research notes.

No code from the reference is copied into LapTap. LapTap is a clean‑room design; the reference's
*published findings* (sensor address, report layout, physics) are used with attribution. The reference
is distributed under the "LidTap License" (MIT + credit + commercial‑approval clauses), so anything
built on it and shared publicly should credit "Based on LidTap by Yemcube". Its 60‑tap recorded fixture
is used **locally** as a third‑party benchmark set and is not redistributed in this repository
(`scripts/fetch-reference-data.sh` downloads it).

## 1. Architecture of the reference

```
IOKit HID thread (IMUReader) ──onSample──► TapDetector (NSLock, 1st‑order 5 Hz HP, EMA noise)
                                                │ trigger + fixed 170 ms wait + resample 200 ms window
                                                ▼
                          AppModel (@MainActor, 749 lines): input gating, "still moving" gate,
                          calibration state machine, strength floor, ZoneModel predict, actions
                                                │
                           Features (70‑D) → Standardizer → {logreg | kNN | centroid}, CV‑selected
                                                │
                              novelty radius check (95th pct NN distance × 2) → zone / reject
```

* **Sensor acquisition** — undocumented `AppleSPUHIDDevice` services (usage page 0xFF00; usage 3 =
  accelerometer, 9 = gyroscope; 22‑byte reports; int32 Q16.16 X/Y/Z at byte offsets 6/10/14). The
  sensor hub is woken first by setting `SensorPropertyReportingState`, `SensorPropertyPowerState` and
  `ReportInterval` on the `AppleSPUHIDDriver` services. ~794 Hz per sensor. Requires the Input
  Monitoring TCC grant, not root. Lid angle (page 0x20 usage 0x8A, feature report) polled at 20 Hz.
  A watchdog reopens the devices after 2.5 s without data (sleep/wake).
* **Signal processing** — first‑order RC high‑pass at 5 Hz on gyro and accel. Noise floor = EMA of
  squared gyro magnitude (2 s time constant), updates clipped at 4× RMS and frozen for 0.5 s after a
  trigger.
* **Event detection** — trigger when |gyro_hp| > max(1 °/s, 6 × noise RMS); re‑arm after 0.5 s dead
  time and 80 ms below threshold. Then **always** waits 170 ms and cuts a 200 ms window (30 ms pre).
* **Rejection** — (a) lid moved ≥ 2°; (b) any key/click/scroll from 0.3 s before to 0.15 s after
  (listen‑only CGEventTap, falling back to `secondsSinceLastEventType`); (c) "still moving": peak
  motion in the 300 ms before the tap; (d) a learned "too soft" strength floor; (e) an explicit
  `noise` class trained from 20 s of user‑generated bumps; (f) novelty: distance to nearest training
  example of the predicted class > 2 × that class's 95th‑percentile NN spacing; (g) a confidence floor.
* **Features (70‑D)** — gyro direction at peak, net early rotation, per‑axis energy split (gyro and
  accel), accel direction at peak, log(gyro/accel), log strength, decay time, 4 log band energies
  (naive O(N²) DFT), and a 16×3 down‑sampled waveform template weighted 0.35.
* **Classification** — logistic regression (Adam, 300 iters), distance‑weighted 3‑NN, nearest
  centroid; picked by stratified 5‑fold CV each time the model is trained; 4 augmented copies per tap
  (gain ±40 %, ±6‑sample jitter, additive noise).
* **Calibration** — shuffled zone sequence, N taps per zone, strength feedback ("a little crisper"),
  then a 20 s noise recording. Per‑profile datasets (Desk / Lap / Sofa).
* **Reported accuracy** — one session, one M3 Air, 2×2, 60 taps: 95 % CV. 3×3 never measured.

## 2. What it does well (retain)

1. **The physics insight**: the IMU is in the *base*; a lid tap is a torque about the hinge, so the
   **gyroscope** is the right trigger and carries the location signal, while desk knocks are mostly
   translational (accelerometer). This is the foundation of LapTap too.
2. **Sensor path without root** (Input Monitoring only), non‑seizing open, timestamped callbacks,
   watchdog reopen after sleep/wake.
3. **Strength normalisation** of features so soft/firm taps in one zone look alike.
4. **Per‑machine, per‑user calibration** and treating localisation as fingerprint matching rather
   than geometry (TDOA is impossible with one beam‑formed mic and a single IMU).
5. **OS input gating** with precise CGEventTap timestamps on the mach clock (same clock as HID
   reports), including key/button *releases*.
6. **Open‑set rejection** — refusing taps it has not seen rather than guessing.
7. **Profiles per surface**, since mounting conditions change the response.

## 3. Limitations and weaknesses

| # | Area | Weakness | Consequence |
|---|---|---|---|
| W1 | Filtering | 1st‑order 5 Hz HP: only 6 dB/oct; no low‑pass at all | Lap/sofa sway and hand‑held motion leak into the trigger; broadband sensor noise inflates the floor |
| W2 | Noise floor | EMA of energy; mean‑based, so a burst of typing drags the floor up for seconds and lets the next real tap through less reliably | Sensitivity varies with recent history |
| W3 | Segmentation | Fixed 170 ms wait after every trigger | Detection latency is ≥ 170 ms by construction even though a fingertip tap's twist is mostly over after ~60–80 ms |
| W4 | Tap‑vs‑not | No shape test in the detector: any gyro excursion that passes OS gates becomes a candidate; non‑taps rely on OS event gating + a user‑recorded noise class | Without Input Monitoring or without a noise recording, false positives rise; lap movement, lifting the lid, and bumps are only rejected if they look like the 20 s the user happened to record |
| W5 | Accelerometer | Used only as a feature, never as a physical gate; yamete's torque ratio test is documented in the report but not implemented | Desk knocks that twist a little get classified |
| W6 | Hot path | `[[Double]]` windows, resampling and arrays allocated per event; one `NSLock` around the whole detector; scope buffer updated under the same lock | Unnecessary allocations and lock contention with the UI |
| W7 | Features | Naive DFT (≈160×81 complex MACs per call); 48 template dims dominate a 70‑D space trained on ~15 samples/zone | Curse of dimensionality: standardisation estimated from 60 samples, kNN distances dominated by the template |
| W8 | Model selection | CV over 3 models on every retrain; picks the max of noisy CV estimates from 60 samples | Selection noise of several points; non‑deterministic choice across retrains |
| W9 | Confidence | `max(p)` from three very differently calibrated models; logreg probabilities are over‑confident, kNN votes are coarse | A single confidence floor means different things per model |
| W10 | Calibration quality | Only a strength check per sample; no consistency check (is this tap like the others in its zone? like a *different* zone?) | Mislabelled or sloppy calibration taps silently poison the model |
| W11 | Validation | No continuous‑stream recordings; detection was never benchmarked, only classification on pre‑cut windows | Detection precision/recall and false‑positive rate per hour are unknown |
| W12 | Architecture | `AppModel` mixes gating, calibration, training, persistence and actions | Detection cannot be tested without the app; calibration is not independently testable |
| W13 | Network | Self‑updater calls GitHub daily | Violates a strict "no network" privacy stance |
| W14 | Accessibility | Volume and media keys need Accessibility because everything is a synthetic key event | More permissions than strictly needed |

## 4. Keep vs redesign

| Component | Decision |
|---|---|
| IOKit HID acquisition, hub wake sequence, report parsing, watchdog | **Keep the approach**, re‑implement with pre‑allocated SoA ring buffers and a lock‑free hand‑off |
| Gyro‑first trigger | **Keep**, but on a properly band‑limited signal (benchmarked) |
| 1st‑order HP + EMA noise floor | **Redesign** → biquad band‑pass + robust (median/MAD‑like, asymmetric) noise tracker — validated in benchmark |
| Fixed 170 ms window | **Redesign** → onset‑anchored window that closes as soon as the impulse has decayed (adaptive end, hard cap) |
| Tap‑vs‑not | **Redesign** → explicit physics‑based impulse validator (rise time, duration, crest factor, pre‑quiet, torque ratio) *before* classification, plus optional learned negatives |
| 70‑D features | **Redesign** → compact, physically motivated feature set (≈20‑D), FFT via vDSP only where it pays off; template matching evaluated separately |
| Classifier zoo + CV selection | **Replace** with a single, benchmark‑selected model whose confidence is calibrated and comparable across zones |
| Novelty radius | **Keep the idea**, compute it in the same metric as classification, combine with margin into one confidence |
| Calibration | **Redesign** → per‑sample quality scoring (strength, cleanliness, consistency with its zone, separation from others), adaptive sample count per zone, per‑zone recalibration, resumable sessions |
| AppModel monolith | **Split** into SensorService / DetectionEngine / Classifier / CalibrationSession / ProfileStore / ActionRunner |
| Updater | **Drop** (no network at all) |
| Actions | **Redesign** — media/volume through the least‑privileged path; registry so new actions are one type |

## 5. Alternative approaches worth investigating (→ Milestone 2)

1. **Band‑pass (≈8–200 Hz) biquad vs 1st‑order HP**: steeper rejection of sway, removes sensor hiss.
2. **Robust noise floor**: asymmetric tracker (fast down, slow up) or running median of |x| windows vs EMA.
3. **Adaptive window end** (impulse decayed for N ms) vs fixed wait — latency vs feature stability.
4. **Impulse validator** using crest factor, time‑over‑threshold, rise time, pre‑event quiet and
   gyro/accel ratio — cheap, needs no training data, and generalises across machines because it
   encodes physics, not a user's habits.
5. **Template matching** (normalised cross‑correlation of the 3‑axis gyro waveform against per‑zone
   mean templates, lag‑tolerant) — the direct analogue of acoustic Location Template Matching.
6. **Shrinkage LDA / nearest‑centroid in a whitened space** — far fewer parameters than kNN on 70‑D,
   good small‑sample behaviour, naturally gives a Mahalanobis novelty distance.
7. **Ensembles** of template + feature classifiers — only if they beat the best single model.
8. Lid angle as a context feature/profile key (integer degrees → coarse only).
9. Not pursued: microphone fusion (privacy indicator, CPU, ambient fragility), camera (green light),
   ultrasound (hinge decoupling) — the reference research already argues these well and they conflict
   with a privacy‑first, permission‑minimal product.

## 6. Recommended architecture (hypothesis to validate)

```
SensorService (HID thread) → SampleRing (SoA, preallocated)
  → BandPass(biquad) → NoiseTracker(robust) → Trigger(hysteresis)
  → Segmenter(onset‑anchored, adaptive end) → ImpulseValidator(physics)
  → FeatureExtractor(compact) → ZoneClassifier(benchmark‑selected) → Confidence(margin × novelty)
  → OS input gate / lid‑motion gate → TapEvent → ActionRunner (independent)
```

Each stage is a pure value type driven by `process(sample)` so the identical code runs live, in
replay, in the benchmark and in unit tests.
