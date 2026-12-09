## Everyday use — REAL recording `everyday-m2` (Mac14,2, 3.00 min, no intentional taps)

OS input during recording: click 24, key 50, pointer 77, scroll 29

| Variant | triggers | after validator | after validator + input gate | FP/min (final) | triggers near keys/clicks/scroll |
|---|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 35 | 31 | 19 | 6.33 | 28 |
| A: Ref + BP2 3–40 Hz trigger | 14 | 12 | 8 | 2.67 | 9 |
| B: A + Q80 robust noise floor (k=5) | 18 | 17 | 12 | 4.00 | 12 |
| C: B + physics validator (170 ms) | 18 | 2 | 2 | 0.67 | 12 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 20 | 1 | 1 | 0.33 | 14 |
| D: LidSense without validator | 20 | 19 | 15 | 5.00 | 14 |
| E: LidSense with Q80 noise floor (alternative) | 18 | 1 | 1 | 0.33 | 12 |
| F: LidSense + accelerometer trigger (palm-rest zones on) | 21 | 1 | 1 | 0.33 | 14 |

## Everyday use — REAL recording `idle-desk-m2` (Mac14,2, 1.50 min, no intentional taps)

OS input during recording: 

| Variant | triggers | after validator | after validator + input gate | FP/min (final) | triggers near keys/clicks/scroll |
|---|---:|---:|---:|---:|---:|
| Reference (HP1 5 Hz, EMA, fixed 170 ms) | 39 | 32 | 32 | 21.30 | 0 |
| A: Ref + BP2 3–40 Hz trigger | 20 | 18 | 18 | 11.98 | 0 |
| B: A + Q80 robust noise floor (k=5) | 27 | 26 | 26 | 17.31 | 0 |
| C: B + physics validator (170 ms) | 27 | 1 | 1 | 0.67 | 0 |
| LidSense (BP2 3–40 Hz, EMA, validated, 80 ms) | 29 | 1 | 1 | 0.67 | 0 |
| D: LidSense without validator | 29 | 26 | 26 | 17.31 | 0 |
| E: LidSense with Q80 noise floor (alternative) | 27 | 1 | 1 | 0.67 | 0 |
| F: LidSense + accelerometer trigger (palm-rest zones on) | 32 | 1 | 1 | 0.67 | 0 |

