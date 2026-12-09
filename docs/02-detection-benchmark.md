# Detection & classification: what was compared, and why LapTap works the way it does

Every number below is labelled with its data source:

- **REAL** — recorded on hardware. Two sets: the third-party LidTap reference fixture (60 fingertip taps,
  2 × 2 zones, M3 MacBook Air — *not redistributed*, fetch with `scripts/fetch-reference-data.sh`) and my own
  recordings on an M2 MacBook Air (Mac14,2) of ordinary use with **no intentional taps** (3 min of typing,
  clicking, scrolling with OS input logged; 1.5 min of the Mac on a desk).
- **HYBRID** — real background + real taps from the fixture, with *modelled* disturbances (typing, clicks,
  desk knocks, laptop movement, lid adjustment, music, lap sway) injected.
- **SIMULATED** — fully synthetic. Used only for development; no conclusion below rests on it alone.

**Not measured on hardware:** intentional taps on the M2 Air used for the everyday recordings, lap and sofa
use, speaker vibration at high volume, carrying the laptop. These are listed in the README under
"Data still to collect".

Full tables: [`bench/`](bench). Reproduce with `lidbench` (see README).

## 1. What a tap physically is (REAL, 60 taps)

A fingertip tap on the display edge rocks the whole machine on its hinge at ~5–10 Hz:

| measure | real taps | why it matters |
|---|---|---|
| gyro energy below 20 Hz | > 98 % | trigger and window filters can be low-pass-ish |
| torque ratio (peak twist °/s ÷ peak shake g) | 61–196 | desk knocks are shake-heavy (HYBRID p50 ≈ 17) |
| effective frequency, 80 ms window | p95 20 Hz, max 34.6 Hz | REAL typing/clicks on the M2: 40–100 Hz |
| peak twist | 3.7–13.3 °/s | sets the floor; calibration learns the user's own |

Which zone was tapped is visible in the first ~40 ms (direction of the early twist about y and z).

## 2. Detection (finding taps in the stream)

Variants (same data, same code path, only the configuration differs):

| variant | what changes |
|---|---|
| Reference | re-implementation of the reference design: 1st-order 5 Hz high-pass, EMA noise floor, fixed 170 ms window |
| A | 3–40 Hz 2nd-order band-pass trigger |
| B | A + 80th-percentile ("robust") noise floor |
| C | B + physics validator, 170 ms |
| **LapTap** | band-pass trigger, EMA floor (τ 2 s, clipped), physics validator, decide at 80 ms |
| D | LapTap without the validator |
| E | LapTap with the quantile floor |

### REAL everyday use (no intentional taps → every acceptance is a false positive)

| variant | everyday (3 min) FP/min | idle on desk (1.5 min) FP/min |
|---|---:|---:|
| Reference | 6.33 | 21.3 |
| A | 2.67 | 12.0 |
| B | 4.00 | 17.3 |
| C | 0.67 | 0.67 |
| **LapTap** | **0.33** | **0.67** |
| D (no validator) | 5.00 | 17.3 |

(After validator + OS-input gate. Caveat: the reference re-implementation does not include the reference
app's trained noise class or model gating, so its real-world numbers would be better than shown here.)

### HYBRID (5 seeds, 30 real taps + 40 s of each disturbance per seed)

| variant | detector-only FP/min | recall | decision latency | full pipeline FP/min | full pipeline recall | zone accuracy |
|---|---:|---:|---:|---:|---:|---:|
| Reference | 17.5 | 99.3 % | 170 ms | 0.00 | 94.0 % | 100 % |
| C | 1.00 | 100 % | 170 ms | 0.00 | 96.0 % | 99.3 % |
| **LapTap** | **1.22** | **100 %** | **80 ms** | **0.00** | **96.0 %** | **99.3 %** |

The physics validator is the single largest gain (D → LapTap: 8.4 → 1.2 FP/min HYBRID, 5.0 → 0.33 REAL).
The quantile noise floor (B, E) did **not** help on any data set and was dropped.

**Trade-off kept as a user option:** deciding at 80 ms admits more "laptop being moved" false positives than
170 ms (HYBRID 1.78 vs 0.59 /min in that category). Settings › Responsiveness offers *Fast* (80 ms, default) and
*Careful* (170 ms). Calibration always records 170 ms windows so one calibration serves both.

## 3. Classification (which zone)

REAL fixture, stratified 5-fold × repeats, same 29-feature extractor for all:

| classifier | accuracy @ 80 ms | accepted | wrong actions |
|---|---:|---:|---:|
| Nearest centroid | 93.5 % | 91.8 % | 1.3 % |
| k-NN (k = 3) | 94.5 % | 98.3 % | 3.8 % |
| **Shrinkage LDA** | **94.7 %** | **96.5 %** | **2.0 %** |
| logistic regression, template matching, ensemble | 93–96 % | — | no consistent gain over LDA |

Window length barely matters (LDA 94.8 % at 50 ms, 94.7 % at 170 ms), which is what makes the 80 ms
decision possible. Learning curve: 2 taps/zone → 89 %, 5 → 92 %, 12 → 95 %; the calibration (7 taps/zone,
more for inconsistent zones) is sized from this. Merged layouts: left/right 96.7 %, top/bottom 97.8 %.

**Chosen:** shrinkage LDA — as accurate as anything tested, gives calibrated probabilities for the
confidence threshold, trains in milliseconds (so calibration feedback and adaptive learning are instant),
and its Mahalanobis distance doubles as the "unfamiliar tap" check.

**Weakness, stated plainly:** open-set rejection is weak. With the default novelty limit, a tap in a zone the
model never saw is rejected only about half the time (limit 2.0: 53 % rejected, 94 % of known taps kept).
The defences against non-taps are therefore the detector, validator and input gate — not the classifier.

## 3b. Tap gestures: left/right and multi-tap (REAL taps; `lidbench sides`, `lidbench multitap`)

**Why.** After a tap the lid keeps rocking for ~150 ms (REAL fixture, 60 taps, 5 Hz high-passed gyro: lid
motion at 50 ms is a median 0.61 × the peak, 0.57 at 100 ms, 0.28 at 150 ms). That wobble looks much the same
wherever the tap landed, which is why zone classification is the fragile part. Tap gestures ask only *that* a
tap happened and which side.

**Left / right.** Accuracy on held-out REAL taps, calibrated with n taps per side (100 random draws):

| features up to | 2/side | 3/side | 4/side | 5/side | 8/side |
|---:|---:|---:|---:|---:|---:|
| top corners, 40 ms | 92.8 % | 98.2 % | **99.7 %** | 99.8 % | 99.9 % |
| top corners, 80 ms | 91.1 % | 91.8 % | 93.9 % | 95.2 % | 97.1 % |
| all four corners, 40 ms | 75.5 % | 84.3 % | 90.3 % | 92.3 % | 95.2 % |

Chosen: 40 ms features, 4 taps per top corner. The guide tells people to tap near a top corner.

**Multi-tap.** The zone detector re-arms only after 60 ms of quiet and holds off for 350 ms, so it never sees a
second tap (0/24 at any spacing below). A follow-up trigger looks, during the 0.1–0.6 s after a tap, for a jump
in 10 ms signal energy to more than 3 × the most recent 60 ms; in gesture mode the normal trigger also re-arms
sooner (220 ms refractory, 30 ms quiet), and any trigger in that window counts as a follow-up (it skips the
validator's pre-motion check, which a still-wobbling lid would always fail). Streams were built from REAL
single taps placed in quiet noise:

| | wobble counted as a 2nd tap | pairs counted as 2 taps: 150 / 200 / 250 / 300 ms apart |
|---|---:|---:|
| zone detector | 0 / 60 | 0 / 0 / 0 / 0 of 24 |
| follow-up trigger (ratio 2.6) | 0 / 60 | 4 / 10 / 22 / 24 |
| **follow-up trigger (ratio 3.0, chosen)** | **0 / 60** | **3 / 8 / 21 / 24** |
| follow-up trigger (ratio 4.0) | 0 / 60 | 1 / 2 / 19 / 24 |

Caveat: the fixture windows end 170 ms after each tap, so for pairs ≥ 200 ms apart the first tap's late wobble
is missing (the window ends are faded to avoid filter ringing); those columns are optimistic. No real double-tap
recordings exist yet. Ratio 3.0 keeps a margin over 2.6; the guide teaches ~0.3 s between taps.

**Tap regions (side edges, palm rests, above the keys): not measured.** The reference data has display taps
only. What *is* checked on REAL taps: with the accelerometer (base) trigger switched on, none of the 60 lid taps'
wobble started a second, new tap (follow-ups after a lid-edge tap are dropped by design). Base double taps were
checked on SIMULATED taps only (`GestureTests`). Record with `lidrec taps --grid regions`.

**Lid nudge** is recognised from the lid-angle sensor (whole degrees, ~20 readings/s) and tested on modelled
traces only: back or forward, adjustments, slow closing, ±1° jitter and too-slow movements (see `GestureTests`).

## 3c. Two-stage decision and learning from use (2026-12-07; `lidbench e2e`, `early`, `latency`, `learning`)

**Two-stage decision (Fast).** The detector offers each tap to the engine 40 ms after the trigger. If every
check passes then (physics validator, typing/lid gates, a confident, familiar zone), the tap is final at 40 ms.
Otherwise nothing is decided yet and the tap is decided on the 80 ms window exactly as before.

| | 80 ms only | two-stage |
|---|---:|---:|
| HYBRID: 60 REAL reference taps in a quiet stream, recognised | 60/60 | 60/60 |
| …decided at 40 ms | 0 | 58 |
| …median latency | 81 ms | 40 ms |
| REAL everyday recordings (5.5 min: typing, clicking, idle desk), false triggers, live engine + 6-region model | 0 | 0 |
| REAL everyday events that pass at 40 ms but would be rejected at 80 ms | – | 0 |
| key/click events arriving 40–80 ms after a trigger (missed by the earlier input gate) | – | 0 |

The validator's frequency check is what needs time: at 40 ms 93/103 REAL lid taps pass it (80 ms: 101/103). The
other ~10 % simply wait for 80 ms. Zone features now use the first 40 ms in Fast mode. REAL 5-fold CV: reference 2 × 2
95.8 % at 40 ms vs 94.7 % at 80 ms; a 2 × 2 + palm-rest calibration from this Mac 77.6 % vs 67.4 %. Careful mode is
unchanged (170 ms). Full tables: [bench/latency-real.md](bench/latency-real.md).

**Learning from use.** REAL reference taps replayed in random orders through the learning code: calibrate with
4 taps per zone, use 6 more per zone as everyday taps (an ignored tap is retried at once, as people do), then
score 5 held-out taps per zone with the live rules (80 draws).

| learning | correct & acted on | wrong action | ignored |
|---|---:|---:|---:|
| none | 79.0 % | 0.1 % | 20.9 % |
| previous rule (novelty ≤ 1, 6 per zone, zone layouts only) | 82.0 % | 0.2 % | 17.8 % |
| **new rule** (confidence ≥ 0.9 and novelty ≤ 1.5, plus confirmed retries, 15 per zone) | **87.4 %** | 0.2 % | 12.4 % |
| new rule with no novelty limit | 89.1 % | 0.6 % | 10.4 % |

With only 3 calibration taps per zone: 56.7 % → 79.6 % (wrong 0.3 % → 0.2 %). Retries are most of that gain
(65.1 % without them). The novelty limit of 1.5 is the one that keeps wrong actions at the no-learning level.
Learning now also runs for tap-gesture regions (before, only zone layouts learned). Every learned set still passes
the leave-one-out drift check on the user's own calibration taps. Tables: [bench/learning-real.md](bench/learning-real.md).

**Bug found while measuring.** `ZonePrediction.confidence` read the probability at index *zone id*, not class
index. A gesture profile using a subset of regions (e.g. 1, 3, 4, 5) therefore got confidence 0 for most taps and
ignored them. REAL leave-one-out on such a profile from this Mac: 0/25 → 19/25 accepted at 80 ms (3 wrong).

## 3d. Regions on this Mac, desk knocks, per-region multi-tap (2026-12-08; `lidbench regions`, `inspect`)

**Unfamiliar-tap rejection was too strict.** The region model judged "unfamiliar" against the spread of its own
training taps, which always sit closer to their zone than new taps do. With 4–7 taps per region, real taps were
often ignored. The spread is now measured on held-out taps. REAL leave-one-out on this Mac's calibrations, live
accept rules:

| profile | spread from training taps | spread from held-out taps |
|---|---|---|
| Lap, 30 taps | 73.3 % acted on correctly, 0 wrong, 26.7 % ignored | 96.7 % correct, 1 wrong (3.3 %), 0 ignored |
| Lap + its 26 learned taps | 90.0 % / 0 / 10.0 % | **100 %** / 0 / 0 |
| Desk, 25 taps | 88.0 % / 1 wrong / 8.0 % | 92.0 % / 2 wrong / 0 |

Desk's wrong ones are left↔right palm-rest swaps, made with confidence 1.0, so no accept limit removes them
(swept: novelty 1.5–2.5, confidence 0.6–0.99). On a desk the base barely rolls (REAL early roll/yaw 0.01–0.03 vs
0.08–0.20 on a lap), so left and right look alike.

**Desk knocks.** Base taps are bump-like by nature, so the "bump, not a tap" check is waived for them, and a knock
on the desk could pass as a base tap if the region model was confident. There are no real knock recordings yet,
so instead of a guessed threshold, each profile can now be taught knocks on its own surface (8 knocks). They become
a "not a tap" class in the region model, and an event read as a knock is ignored ("Knock on the desk, not a tap").
Teaching knocks also drops learned taps that the new model reads as knocks. Until knocks are taught, base taps are
no longer learned from use (lid taps still are), because a learned knock would make knocks easier to accept. REAL
hint of that risk: Lap's learned "above the keys" taps are sharper than its calibration taps (median 76 vs 45 Hz).
The knock class is tested on SIMULATED knocks only; real accuracy needs the user's taught knocks.

**Double and triple taps per region.** Each base region has its own switch. Old settings migrate: "up to 2/3"
turns it on for every base region, "1 tap" turns it off.

## 4. Sensor rate (REAL CPU, REAL data decimated)

The driver accepts 400 Hz and that saves ~1.5 % of a core, but in simulation it weakens the vibration
check (idle-desk FP 0.67 → 6.0 /min). Kept 800 Hz. Details: [`bench/sample-rate.md`](bench/sample-rate.md).

## 5. Cost (REAL, this M2 Air, release build)

| | CPU (one core) | memory |
|---|---:|---:|
| receiving the 800 Hz gyro + accel reports alone (`lidrec`) | 4.0–4.5 % | 6 MB |
| LapTap app, menu bar only, sensor running | 5.8–5.9 % | 15 MB |
| detection + classification per sample (benchmark) | ~45–50 ns | — |

Almost all CPU goes to receiving 1 600 HID reports per second from the undocumented driver; the recognition
pipeline itself adds under 1 %. This is the main known cost of the approach (see README › Limitations).
