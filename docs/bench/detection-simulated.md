## Detection — SIMULATED (synthetic background)

Seeds: 5. Each scenario: 30 real test taps + 40 s of each negative category. Calibration taps (30) are disjoint from test taps.

### Detector only (every accepted trigger counts)

| Variant | precision | recall | F1 | FNR | FP/min (all negatives) | median latency | CPU % core | ns/sample |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 24.2% | 100.0% | 0.39 | 0.0% | 17.41 | 170 ms | 0.005 | 32 |
| A: Ref + BP2 3–40 Hz trigger | 45.3% | 100.0% | 0.62 | 0.0% | 6.74 | 170 ms | 0.007 | 46 |
| B: A + Q80 robust noise floor (k=5) | 28.7% | 100.0% | 0.45 | 0.0% | 13.78 | 170 ms | 0.007 | 45 |
| C: B + physics validator (170 ms) | 86.8% | 100.0% | 0.93 | 0.0% | 0.85 | 170 ms | 0.007 | 45 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 84.4% | 100.0% | 0.91 | 0.0% | 1.04 | 80 ms | 0.007 | 46 |
| D: LidSense without validator | 37.4% | 100.0% | 0.54 | 0.0% | 9.33 | 80 ms | 0.007 | 45 |
| E: LidSense with Q80 noise floor (alternative) | 80.5% | 100.0% | 0.89 | 0.0% | 1.37 | 80 ms | 0.007 | 44 |

### False positives per minute by category (detector only)

| Variant | Typing | Trackpad clicks | Desk vibration / knocks | Laptop movement | Accidental contact / lid adjust | Environment (music, lap sway) | Idle |
|---|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 38.81 | 39.41 | 35.26 | 13.04 | 10.37 | 1.19 | 0.00 |
| A: Ref + BP2 3–40 Hz trigger | 0.00 | 2.07 | 34.67 | 7.41 | 7.41 | 1.19 | 0.00 |
| B: A + Q80 robust noise floor (k=5) | 0.00 | 16.30 | 36.74 | 26.37 | 27.26 | 1.78 | 0.00 |
| C: B + physics validator (170 ms) | 0.00 | 0.00 | 5.93 | 0.59 | 0.00 | 0.15 | 0.00 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 0.00 | 0.30 | 5.93 | 1.78 | 0.00 | 0.15 | 0.00 |
| D: LidSense without validator | 0.00 | 16.30 | 36.74 | 10.37 | 8.00 | 1.63 | 0.00 |
| E: LidSense with Q80 noise floor (alternative) | 0.00 | 0.30 | 5.93 | 4.44 | 0.00 | 0.15 | 0.00 |

### Detector + OS input gate (keys/clicks within −300 ms…+min(150 ms, post−20 ms))

| Variant | precision | recall | F1 | FP/min | Typing | Trackpad clicks | Desk vibration / knocks | Laptop movement | Accidental contact / lid adjust | Environment (music, lap sway) | Idle |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 42.4% | 100.0% | 0.59 | 7.63 | 0.00 | 0.00 | 35.26 | 13.04 | 10.37 | 1.19 | 0.00 |
| A: Ref + BP2 3–40 Hz trigger | 46.3% | 100.0% | 0.63 | 6.48 | 0.00 | 0.00 | 34.67 | 7.41 | 7.41 | 1.19 | 0.00 |
| B: A + Q80 robust noise floor (k=5) | 32.0% | 100.0% | 0.48 | 11.74 | 0.00 | 0.00 | 36.74 | 26.37 | 27.26 | 1.78 | 0.00 |
| C: B + physics validator (170 ms) | 86.8% | 100.0% | 0.93 | 0.85 | 0.00 | 0.00 | 5.93 | 0.59 | 0.00 | 0.15 | 0.00 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 84.9% | 100.0% | 0.92 | 1.00 | 0.00 | 0.00 | 5.93 | 1.78 | 0.00 | 0.15 | 0.00 |
| D: LidSense without validator | 43.3% | 100.0% | 0.60 | 7.30 | 0.00 | 0.00 | 36.74 | 10.37 | 8.00 | 1.63 | 0.00 |
| E: LidSense with Q80 noise floor (alternative) | 80.9% | 100.0% | 0.89 | 1.33 | 0.00 | 0.00 | 5.93 | 4.44 | 0.00 | 0.15 | 0.00 |

### Full pipeline (detector + input gate + zone model with confidence/novelty rejection)

| Variant | precision | recall | F1 | FP/min | zone accuracy (accepted taps) | taps lost to rejection |
|---|---:|---:|---:|---:|---:|---|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 100.0% | 96.7% | 0.98 | 0.00 | 98.6% | Unfamiliar tap 5 |
| A: Ref + BP2 3–40 Hz trigger | 100.0% | 96.7% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5 |
| B: A + Q80 robust noise floor (k=5) | 100.0% | 96.7% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5 |
| C: B + physics validator (170 ms) | 100.0% | 96.7% | 0.98 | 0.00 | 99.3% | Unfamiliar tap 5 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 100.0% | 96.7% | 0.98 | 0.00 | 98.6% | Unfamiliar tap 5 |
| D: LidSense without validator | 100.0% | 96.7% | 0.98 | 0.00 | 98.6% | Unfamiliar tap 5 |
| E: LidSense with Q80 noise floor (alternative) | 100.0% | 96.7% | 0.98 | 0.00 | 98.6% | Unfamiliar tap 5 |

### Validator measures per category (LidSense trigger, all triggers, pooled over seeds)

| category | n | torque ratio p5/p50 | eff. freq p50/p95 Hz | pre-motion p50/p95 | slow rotation p50/p95 °/s | peak p50 |
|---|---:|---:|---:|---:|---:|---:|
| Intentional tap | 150 | 57.44 / 101.34 | 14.76 / 24.48 | 0.07 / 0.17 | 0.55 / 1.03 | 6.68 |
| Trackpad clicks | 61 | 22.51 / 39.89 | 52.14 / 70.16 | 0.18 / 1.35 | 0.10 / 0.14 | 1.19 |
| Desk vibration / knocks | 124 | 6.12 / 18.25 | 19.19 / 31.01 | 0.07 / 0.19 | 0.21 / 0.47 | 3.01 |
| Laptop movement | 37 | 39.46 / 122.71 | 5.40 / 20.03 | 0.19 / 0.65 | 5.41 / 24.49 | 6.87 |
| Accidental contact / lid adjust | 27 | 1408.79 / 1861.88 | 6.06 / 9.99 | 0.27 / 0.53 | 4.31 / 9.75 | 10.96 |
| Environment (music, lap sway) | 13 | 210.43 / 502.85 | 33.50 / 37.51 | 0.13 / 0.88 | 2.16 / 4.01 | 3.18 |
