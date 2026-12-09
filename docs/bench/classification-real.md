## Zone classification — REAL recorded taps (reference fixture: 60 taps, 2 × 2, M3 MacBook Air)

Stratified 5-fold CV × 10 repeats. Window = samples up to `post` after the trigger (decision latency).
Accepted = confidence ≥ 0.6 and novelty ≤ 2.0.

Wrong actions = accepted taps assigned to the wrong zone (the costly error for users). Score = accepted-correct − 3 × wrong.

| Classifier | post | aug | accuracy (± sd) | macro-F1 | accepted | acc. of accepted | wrong actions | train ms | predict µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Nearest centroid | 50 ms | 0 | 93.2% ± 1.2% | 0.93 | 51.5% | 99.4% | 0.3% | 0.09 | 1.76 |
| Nearest centroid | 50 ms | 4 | 94.5% ± 1.1% | 0.94 | 51.0% | 100.0% | 0.0% | 1.21 | 1.83 |
| Nearest centroid | 60 ms | 0 | 93.5% ± 1.2% | 0.93 | 89.0% | 100.0% | 0.0% | 0.10 | 1.99 |
| Nearest centroid | 60 ms | 4 | 92.7% ± 1.4% | 0.93 | 87.8% | 100.0% | 0.0% | 1.39 | 1.97 |
| Nearest centroid | 70 ms | 0 | 93.7% ± 1.7% | 0.94 | 92.3% | 98.9% | 1.0% | 0.11 | 2.09 |
| Nearest centroid | 70 ms | 4 | 93.3% ± 1.4% | 0.93 | 92.2% | 99.3% | 0.7% | 1.51 | 2.24 |
| Nearest centroid | 80 ms | 0 | 93.5% ± 0.9% | 0.93 | 91.8% | 98.5% | 1.3% | 0.11 | 2.34 |
| Nearest centroid | 80 ms | 4 | 93.8% ± 0.8% | 0.94 | 92.0% | 98.6% | 1.3% | 1.61 | 2.23 |
| Nearest centroid | 90 ms | 0 | 93.8% ± 0.8% | 0.94 | 91.3% | 99.3% | 0.7% | 0.11 | 2.29 |
| Nearest centroid | 90 ms | 4 | 94.5% ± 0.8% | 0.94 | 91.5% | 99.6% | 0.3% | 1.73 | 2.41 |
| Nearest centroid | 120 ms | 0 | 92.7% ± 1.2% | 0.93 | 90.3% | 99.3% | 0.7% | 0.13 | 2.70 |
| Nearest centroid | 120 ms | 4 | 93.5% ± 1.2% | 0.93 | 90.2% | 99.6% | 0.3% | 2.15 | 2.85 |
| Nearest centroid | 170 ms | 0 | 93.0% ± 1.1% | 0.93 | 90.2% | 99.3% | 0.7% | 0.15 | 3.05 |
| Nearest centroid | 170 ms | 4 | 93.2% ± 1.2% | 0.93 | 89.7% | 99.6% | 0.3% | 5.13 | 3.75 |
| k-NN (k=3, distance-weighted) | 50 ms | 0 | 96.3% ± 0.7% | 0.96 | 96.3% | 98.1% | 1.8% | 0.09 | 3.21 |
| k-NN (k=3, distance-weighted) | 50 ms | 4 | 96.8% ± 0.5% | 0.97 | 46.7% | 100.0% | 0.0% | 1.27 | 12.11 |
| k-NN (k=3, distance-weighted) | 60 ms | 0 | 93.5% ± 1.5% | 0.93 | 95.3% | 97.6% | 2.3% | 0.11 | 3.54 |
| k-NN (k=3, distance-weighted) | 60 ms | 4 | 92.3% ± 1.4% | 0.92 | 37.2% | 100.0% | 0.0% | 1.42 | 12.12 |
| k-NN (k=3, distance-weighted) | 70 ms | 0 | 95.3% ± 1.3% | 0.95 | 97.3% | 97.3% | 2.7% | 0.11 | 3.71 |
| k-NN (k=3, distance-weighted) | 70 ms | 4 | 95.8% ± 1.2% | 0.96 | 32.8% | 100.0% | 0.0% | 1.61 | 12.75 |
| k-NN (k=3, distance-weighted) | 80 ms | 0 | 94.5% ± 0.8% | 0.94 | 98.3% | 96.1% | 3.8% | 0.12 | 3.78 |
| k-NN (k=3, distance-weighted) | 80 ms | 4 | 94.8% ± 0.5% | 0.95 | 38.7% | 100.0% | 0.0% | 1.71 | 12.69 |
| k-NN (k=3, distance-weighted) | 90 ms | 0 | 93.2% ± 0.9% | 0.93 | 98.3% | 94.7% | 5.2% | 0.12 | 3.86 |
| k-NN (k=3, distance-weighted) | 90 ms | 4 | 93.5% ± 0.5% | 0.93 | 40.2% | 100.0% | 0.0% | 1.81 | 12.71 |
| k-NN (k=3, distance-weighted) | 120 ms | 0 | 91.8% ± 0.5% | 0.92 | 95.2% | 96.5% | 3.3% | 0.14 | 4.29 |
| k-NN (k=3, distance-weighted) | 120 ms | 4 | 95.5% ± 1.1% | 0.95 | 29.0% | 100.0% | 0.0% | 2.22 | 13.07 |
| k-NN (k=3, distance-weighted) | 170 ms | 0 | 91.8% ± 0.5% | 0.92 | 95.2% | 96.5% | 3.3% | 0.15 | 4.63 |
| k-NN (k=3, distance-weighted) | 170 ms | 4 | 94.8% ± 0.5% | 0.95 | 34.7% | 100.0% | 0.0% | 2.88 | 13.16 |
| Shrinkage LDA | 50 ms | 0 | 94.8% ± 0.5% | 0.95 | 94.8% | 100.0% | 0.0% | 0.20 | 4.04 |
| Shrinkage LDA | 50 ms | 4 | 94.8% ± 0.5% | 0.95 | 96.0% | 98.8% | 1.2% | 1.67 | 4.17 |
| Shrinkage LDA | 60 ms | 0 | 93.8% ± 1.9% | 0.94 | 94.8% | 98.9% | 1.0% | 0.21 | 4.18 |
| Shrinkage LDA | 60 ms | 4 | 93.8% ± 1.9% | 0.94 | 95.3% | 98.4% | 1.5% | 1.79 | 4.31 |
| Shrinkage LDA | 70 ms | 0 | 93.2% ± 1.5% | 0.93 | 95.0% | 98.1% | 1.8% | 0.22 | 4.30 |
| Shrinkage LDA | 70 ms | 4 | 93.2% ± 1.5% | 0.93 | 95.0% | 98.1% | 1.8% | 1.95 | 4.50 |
| Shrinkage LDA | 80 ms | 0 | 94.7% ± 1.3% | 0.95 | 96.5% | 97.9% | 2.0% | 0.23 | 4.52 |
| Shrinkage LDA | 80 ms | 4 | 94.7% ± 1.3% | 0.95 | 96.7% | 97.9% | 2.0% | 2.10 | 4.68 |
| Shrinkage LDA | 90 ms | 0 | 94.8% ± 1.2% | 0.95 | 96.3% | 98.1% | 1.8% | 0.23 | 4.60 |
| Shrinkage LDA | 90 ms | 4 | 94.8% ± 1.2% | 0.95 | 96.7% | 98.1% | 1.8% | 2.25 | 4.95 |
| Shrinkage LDA | 120 ms | 0 | 94.8% ± 1.2% | 0.95 | 95.5% | 98.1% | 1.8% | 0.25 | 5.04 |
| Shrinkage LDA | 120 ms | 4 | 95.0% ± 1.4% | 0.95 | 95.5% | 98.3% | 1.7% | 2.62 | 5.24 |
| Shrinkage LDA | 170 ms | 0 | 94.7% ± 1.1% | 0.95 | 95.7% | 98.1% | 1.8% | 0.27 | 5.38 |
| Shrinkage LDA | 170 ms | 4 | 94.8% ± 1.2% | 0.95 | 95.8% | 98.1% | 1.8% | 3.25 | 5.34 |
| Logistic regression (L2) | 50 ms | 0 | 95.0% ± 0.0% | 0.95 | 95.8% | 98.3% | 1.7% | 8.29 | 2.24 |
| Logistic regression (L2) | 50 ms | 4 | 95.3% ± 0.7% | 0.95 | 95.7% | 98.3% | 1.7% | 39.61 | 2.37 |
| Logistic regression (L2) | 60 ms | 0 | 94.3% ± 0.9% | 0.94 | 94.0% | 98.0% | 1.8% | 8.01 | 2.22 |
| Logistic regression (L2) | 60 ms | 4 | 94.7% ± 1.3% | 0.95 | 94.0% | 98.0% | 1.8% | 38.42 | 2.42 |
| Logistic regression (L2) | 70 ms | 0 | 94.5% ± 0.8% | 0.94 | 96.2% | 97.6% | 2.3% | 8.09 | 2.29 |
| Logistic regression (L2) | 70 ms | 4 | 94.5% ± 0.8% | 0.94 | 95.0% | 97.9% | 2.0% | 38.59 | 2.55 |
| Logistic regression (L2) | 80 ms | 0 | 94.7% ± 1.1% | 0.95 | 96.0% | 98.3% | 1.7% | 8.10 | 2.38 |
| Logistic regression (L2) | 80 ms | 4 | 94.5% ± 0.8% | 0.94 | 95.5% | 98.4% | 1.5% | 38.39 | 2.62 |
| Logistic regression (L2) | 90 ms | 0 | 95.2% ± 0.5% | 0.95 | 95.7% | 98.8% | 1.2% | 8.55 | 2.81 |
| Logistic regression (L2) | 90 ms | 4 | 95.2% ± 0.5% | 0.95 | 95.5% | 99.0% | 1.0% | 38.51 | 2.78 |
| Logistic regression (L2) | 120 ms | 0 | 95.5% ± 0.8% | 0.95 | 95.3% | 99.1% | 0.8% | 8.68 | 3.22 |
| Logistic regression (L2) | 120 ms | 4 | 95.7% ± 0.9% | 0.96 | 95.0% | 99.5% | 0.5% | 42.64 | 3.59 |
| Logistic regression (L2) | 170 ms | 0 | 95.3% ± 0.7% | 0.95 | 95.8% | 98.6% | 1.3% | 8.00 | 3.10 |
| Logistic regression (L2) | 170 ms | 4 | 95.3% ± 0.7% | 0.95 | 94.8% | 99.3% | 0.7% | 39.47 | 3.23 |
| Template matching (NCC) | 50 ms | 0 | 92.3% ± 1.2% | 0.92 | 94.2% | 97.3% | 2.5% | 0.13 | 5.52 |
| Template matching (NCC) | 60 ms | 0 | 94.2% ± 1.2% | 0.94 | 93.0% | 99.1% | 0.8% | 0.13 | 5.69 |
| Template matching (NCC) | 70 ms | 0 | 94.0% ± 1.2% | 0.94 | 92.3% | 99.5% | 0.5% | 0.14 | 5.96 |
| Template matching (NCC) | 80 ms | 0 | 94.0% ± 1.2% | 0.94 | 92.2% | 99.3% | 0.7% | 0.15 | 6.07 |
| Template matching (NCC) | 90 ms | 0 | 94.0% ± 1.2% | 0.94 | 92.0% | 98.9% | 1.0% | 0.16 | 6.29 |
| Template matching (NCC) | 120 ms | 0 | 93.7% ± 0.7% | 0.93 | 92.2% | 98.6% | 1.3% | 0.19 | 6.84 |
| Template matching (NCC) | 170 ms | 0 | 93.7% ± 0.7% | 0.93 | 92.2% | 98.6% | 1.3% | 0.22 | 7.63 |
| Ensemble (LDA + template) | 50 ms | 0 | 94.8% ± 0.5% | 0.95 | 94.8% | 100.0% | 0.0% | 0.25 | 8.37 |
| Ensemble (LDA + template) | 50 ms | 4 | 94.8% ± 0.5% | 0.95 | 96.0% | 98.8% | 1.2% | 1.90 | 8.28 |
| Ensemble (LDA + template) | 60 ms | 0 | 93.8% ± 1.9% | 0.94 | 94.8% | 98.9% | 1.0% | 0.26 | 8.80 |
| Ensemble (LDA + template) | 60 ms | 4 | 94.0% ± 1.6% | 0.94 | 95.3% | 98.4% | 1.5% | 2.02 | 8.37 |
| Ensemble (LDA + template) | 70 ms | 0 | 93.2% ± 1.5% | 0.93 | 94.7% | 98.4% | 1.5% | 0.26 | 8.56 |
| Ensemble (LDA + template) | 70 ms | 4 | 93.3% ± 1.4% | 0.93 | 94.7% | 98.4% | 1.5% | 2.15 | 8.70 |
| Ensemble (LDA + template) | 80 ms | 0 | 94.8% ± 1.2% | 0.95 | 96.2% | 98.3% | 1.7% | 0.28 | 9.01 |
| Ensemble (LDA + template) | 80 ms | 4 | 94.8% ± 1.2% | 0.95 | 96.5% | 98.1% | 1.8% | 2.34 | 9.09 |
| Ensemble (LDA + template) | 90 ms | 0 | 94.8% ± 1.2% | 0.95 | 96.5% | 98.1% | 1.8% | 0.29 | 9.32 |
| Ensemble (LDA + template) | 90 ms | 4 | 94.8% ± 1.2% | 0.95 | 96.7% | 98.1% | 1.8% | 2.48 | 9.28 |
| Ensemble (LDA + template) | 120 ms | 0 | 94.8% ± 1.2% | 0.95 | 95.5% | 98.1% | 1.8% | 0.30 | 9.47 |
| Ensemble (LDA + template) | 120 ms | 4 | 95.0% ± 1.4% | 0.95 | 95.5% | 98.3% | 1.7% | 2.87 | 9.66 |
| Ensemble (LDA + template) | 170 ms | 0 | 94.8% ± 1.2% | 0.95 | 95.7% | 98.1% | 1.8% | 0.33 | 9.99 |
| Ensemble (LDA + template) | 170 ms | 4 | 94.8% ± 1.2% | 0.95 | 95.8% | 98.1% | 1.8% | 3.69 | 10.45 |

**Selected:** Shrinkage LDA, post 50 ms, aug 0 — 94.8%

Confusion matrix (all repeats pooled):

| truth \ predicted | Top left | Top right | Bottom left | Bottom right |
|---|---:|---:|---:|---:|
| Top left | 150 | 0 | 0 | 0 |
| Top right | 0 | 150 | 0 | 0 |
| Bottom left | 1 | 0 | 149 | 0 |
| Bottom right | 10 | 10 | 10 | 120 |


Learning curve (taps per zone → accuracy on the rest, 20 random draws):

| taps/zone | accuracy |
|---:|---:|
| 2 | 89.1% |
| 3 | 91.4% |
| 5 | 92.4% |
| 8 | 93.9% |
| 10 | 93.7% |
| 12 | 94.6% |

Open-set rejection (train without one zone; is that zone rejected? are known zones kept?):

| novelty limit | unknown zone rejected | known zone kept |
|---:|---:|---:|
| 1.00 | 100.0% | 63.1% |
| 1.25 | 96.7% | 76.2% |
| 1.50 | 76.7% | 85.7% |
| 2.00 | 53.3% | 94.0% |
| 3.00 | 40.0% | 95.2% |

Merged layouts with the selected model: left/right 96.7%, top/bottom 97.8%

### Physics measures on the real taps (validator margins)

- peak gyro °/s: min 3.74, p5 5.07, median 7.31, p95 12.62, max 13.26
- peak accel g: min 0.03, p5 0.05, median 0.08, p95 0.13, max 0.16
- torque ratio °/s/g: min 61.19, p5 63.76, median 96.66, p95 149.99, max 195.79
- effective freq Hz (window): min 7.63, p5 8.86, median 10.49, p95 15.13, max 25.60
- effective freq Hz (90 ms window): min 9.02, median 11.68, max 31.26
- Real taps passing the default validator (full window): 60/60
- 80 ms window: real taps passing 60/60; eff. freq p95 20.33 max 34.63; failures: []
- 170 ms window: real taps passing 60/60; eff. freq p95 15.13 max 25.60; failures: []
