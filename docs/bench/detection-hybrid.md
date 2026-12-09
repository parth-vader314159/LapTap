## Detection — HYBRID (real idle background from Mac14,2, real taps, modelled disturbances)

Seeds: 5. Each scenario: 30 real test taps + 40 s of each negative category. Calibration taps (30) are disjoint from test taps.

### Detector only (every accepted trigger counts)

| Variant | precision | recall | F1 | FNR | FP/min (all negatives) | median latency | CPU % core | ns/sample |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 23.8% | 99.3% | 0.38 | 0.7% | 17.48 | 170 ms | 0.005 | 30 |
| A: Ref + BP2 3–40 Hz trigger | 45.7% | 100.0% | 0.63 | 0.0% | 6.56 | 170 ms | 0.007 | 45 |
| B: A + Q80 robust noise floor (k=5) | 29.5% | 100.0% | 0.46 | 0.0% | 13.07 | 170 ms | 0.008 | 47 |
| C: B + physics validator (170 ms) | 85.2% | 100.0% | 0.92 | 0.0% | 1.00 | 170 ms | 0.008 | 47 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 82.4% | 100.0% | 0.90 | 0.0% | 1.22 | 80 ms | 0.008 | 49 |
| D: LidSense without validator | 39.3% | 100.0% | 0.56 | 0.0% | 8.44 | 80 ms | 0.008 | 47 |
| E: LidSense with Q80 noise floor (alternative) | 78.7% | 100.0% | 0.88 | 0.0% | 1.56 | 80 ms | 0.007 | 46 |

### False positives per minute by category (detector only)

| Variant | Typing | Trackpad clicks | Desk vibration / knocks | Laptop movement | Accidental contact / lid adjust | Environment (music, lap sway) | Idle |
|---|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 47.11 | 40.30 | 35.56 | 5.93 | 8.59 | 1.19 | 0.00 |
| A: Ref + BP2 3–40 Hz trigger | 0.00 | 2.07 | 35.56 | 5.04 | 6.81 | 1.48 | 0.00 |
| B: A + Q80 robust noise floor (k=5) | 0.00 | 13.93 | 36.74 | 24.89 | 26.07 | 1.48 | 0.00 |
| C: B + physics validator (170 ms) | 0.00 | 0.00 | 7.41 | 0.59 | 0.00 | 0.00 | 0.00 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 0.00 | 0.59 | 7.41 | 1.78 | 0.00 | 0.00 | 0.00 |
| D: LidSense without validator | 0.00 | 14.52 | 36.74 | 7.11 | 6.22 | 1.48 | 0.00 |
| E: LidSense with Q80 noise floor (alternative) | 0.00 | 0.59 | 7.41 | 4.15 | 0.30 | 0.00 | 0.00 |

### Detector + OS input gate (keys/clicks within −300 ms…+min(150 ms, post−20 ms))

| Variant | precision | recall | F1 | FP/min | Typing | Trackpad clicks | Desk vibration / knocks | Laptop movement | Accidental contact / lid adjust | Environment (music, lap sway) | Idle |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 45.5% | 99.3% | 0.62 | 6.56 | 0.00 | 0.00 | 35.56 | 5.93 | 8.59 | 1.19 | 0.00 |
| A: Ref + BP2 3–40 Hz trigger | 46.6% | 100.0% | 0.64 | 6.30 | 0.00 | 0.00 | 35.56 | 5.04 | 6.81 | 1.48 | 0.00 |
| B: A + Q80 robust noise floor (k=5) | 32.6% | 100.0% | 0.49 | 11.33 | 0.00 | 0.00 | 36.74 | 24.89 | 26.07 | 1.48 | 0.00 |
| C: B + physics validator (170 ms) | 85.2% | 100.0% | 0.92 | 1.00 | 0.00 | 0.00 | 7.41 | 0.59 | 0.00 | 0.00 | 0.00 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 83.2% | 100.0% | 0.91 | 1.15 | 0.00 | 0.00 | 7.41 | 1.78 | 0.00 | 0.00 | 0.00 |
| D: LidSense without validator | 45.1% | 100.0% | 0.62 | 6.63 | 0.00 | 0.00 | 36.74 | 7.11 | 6.22 | 1.48 | 0.00 |
| E: LidSense with Q80 noise floor (alternative) | 79.4% | 100.0% | 0.88 | 1.48 | 0.00 | 0.00 | 7.41 | 4.15 | 0.30 | 0.00 | 0.00 |

### Full pipeline (detector + input gate + zone model with confidence/novelty rejection)

| Variant | precision | recall | F1 | FP/min | zone accuracy (accepted taps) | taps lost to rejection |
|---|---:|---:|---:|---:|---:|---|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 100.0% | 94.0% | 0.97 | 0.00 | 100.0% | Unfamiliar tap 6, Not sure which zone 2 |
| A: Ref + BP2 3–40 Hz trigger | 100.0% | 96.7% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5 |
| B: A + Q80 robust noise floor (k=5) | 100.0% | 96.0% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5, Not sure which zone 1 |
| C: B + physics validator (170 ms) | 100.0% | 96.0% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5, Not sure which zone 1 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 100.0% | 96.0% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5, Not sure which zone 1 |
| D: LidSense without validator | 100.0% | 96.0% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5, Not sure which zone 1 |
| E: LidSense with Q80 noise floor (alternative) | 100.0% | 96.0% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5, Not sure which zone 1 |

### Validator measures per category (LidSense trigger, all triggers, pooled over seeds)

| category | n | torque ratio p5/p50 | eff. freq p50/p95 Hz | pre-motion p50/p95 | slow rotation p50/p95 °/s | peak p50 |
|---|---:|---:|---:|---:|---:|---:|
| Intentional tap | 150 | 58.23 / 102.49 | 14.83 / 24.79 | 0.07 / 0.18 | 0.55 / 0.96 | 6.81 |
| Trackpad clicks | 58 | 19.64 / 42.38 | 48.54 / 68.74 | 0.24 / 2.05 | 0.10 / 0.13 | 1.15 |
| Desk vibration / knocks | 128 | 5.47 / 17.11 | 18.47 / 35.45 | 0.09 / 0.27 | 0.23 / 0.46 | 3.20 |
| Laptop movement | 26 | 53.34 / 153.03 | 7.50 / 21.33 | 0.37 / 0.75 | 4.89 / 31.40 | 7.31 |
| Accidental contact / lid adjust | 21 | 1078.20 / 2595.26 | 5.98 / 9.66 | 0.28 / 0.65 | 4.63 / 13.21 | 13.87 |
| Environment (music, lap sway) | 10 | 521.45 / 773.76 | 34.73 / 36.28 | 0.10 / 0.20 | 0.95 / 4.97 | 3.56 |
