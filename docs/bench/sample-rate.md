# Sensor rate: 800 Hz vs 400 Hz

Question: the IMU driver accepts ReportInterval=2500 µs (measured 402.6 Hz on this M2 MacBook Air), which
cuts the CPU cost of receiving reports. Does a lower rate cost accuracy?

## CPU (REAL, this Mac, lidrec idle recording, `top` 5 s samples)

| Report interval | Rate | CPU (one core) |
|---|---:|---:|
| 1000 µs (default) | ~805 Hz | 4.0–4.5% |
| 2500 µs | ~403 Hz | 2.7–2.9% |

## Accuracy (REAL data, 400 Hz SIMULATED by 2-sample block averaging of 800 Hz recordings)

The hardware's own 400 Hz output filter may differ from block averaging; this is an approximation.

### Zone classification, reference fixture (60 real taps), Shrinkage LDA, no augmentation

| Window | 800 Hz | 400 Hz (simulated) |
|---|---:|---:|
| 50 ms | 94.8% ± 0.5% | 96.3% ± 0.7% |
| 80 ms | 94.7% ± 1.3% | 95.5% ± 1.1% |
| 170 ms | 94.7% ± 1.1% | 95.0% ± 1.4% |

Real taps passing the validator: 60/60 at both rates.

### False positives in everyday use (REAL recordings, no intentional taps), LidSense detector, final FP/min

| Recording | 800 Hz | 400 Hz (simulated) |
|---|---:|---:|
| everyday-m2 | 0.33 | 0.33 |
| idle-desk-m2 | 0.67 | 5.99 |

## Decision

Keep 800 Hz. Zone accuracy is unchanged at 400 Hz, but the vibration (effective-frequency) check loses
most of its power: averaging attenuates the 40–100 Hz content that distinguishes typing and desk
vibration from a tap, and false positives on the idle-desk recording rose ~9×. A ~1.5% CPU saving is not
worth that. Re-evaluate with genuine 400 Hz recordings if CPU becomes a concern.

Reproduce: `lidbench classify --decimate 2`, `lidbench everyday data/recordings/*.lsrec --decimate 2`.
