## Desk — 25 REAL calibration taps, leave-one-out

| classifier | features | spread | correct & acted on | wrong action | ignored | lid ok/wrong/ign | base ok/wrong/ign |
|---|---:|---|---:|---:|---:|---|---|
| Shrinkage LDA | 40 ms | training | 88.0% | 4.0% | 8.0% | 7/0/0 | 15/1/2 |
| Shrinkage LDA | 40 ms | held-out | 92.0% | 8.0% | 0.0% | 7/0/0 | 16/2/0 |
| Shrinkage LDA | 60 ms | training | 76.0% | 4.0% | 20.0% | 6/0/1 | 13/1/4 |
| Shrinkage LDA | 60 ms | held-out | 88.0% | 12.0% | 0.0% | 6/1/0 | 16/2/0 |
| Nearest centroid | 40 ms | training | 8.0% | 0.0% | 92.0% | 2/0/5 | 0/0/18 |
| Nearest centroid | 40 ms | held-out | 8.0% | 0.0% | 92.0% | 2/0/5 | 0/0/18 |
| Nearest centroid | 60 ms | training | 20.0% | 0.0% | 80.0% | 5/0/2 | 0/0/18 |
| Nearest centroid | 60 ms | held-out | 20.0% | 4.0% | 76.0% | 5/0/2 | 0/1/17 |
| k-NN (k=3, distance-weighted) | 40 ms | training | 56.0% | 12.0% | 32.0% | 5/0/2 | 9/3/6 |
| k-NN (k=3, distance-weighted) | 60 ms | training | 64.0% | 8.0% | 28.0% | 7/0/0 | 9/2/7 |
| Logistic regression (L2) | 40 ms | training | 40.0% | 4.0% | 56.0% | 5/0/2 | 5/1/12 |
| Logistic regression (L2) | 60 ms | training | 52.0% | 4.0% | 44.0% | 6/0/1 | 7/1/10 |

## Lap — 30 REAL calibration taps, leave-one-out

| classifier | features | spread | correct & acted on | wrong action | ignored | lid ok/wrong/ign | base ok/wrong/ign |
|---|---:|---|---:|---:|---:|---|---|
| Shrinkage LDA | 40 ms | training | 73.3% | 0.0% | 26.7% | 9/0/6 | 13/0/2 |
| Shrinkage LDA | 40 ms | held-out | 96.7% | 3.3% | 0.0% | 14/1/0 | 15/0/0 |
| Shrinkage LDA | 60 ms | training | 83.3% | 0.0% | 16.7% | 11/0/4 | 14/0/1 |
| Shrinkage LDA | 60 ms | held-out | 96.7% | 3.3% | 0.0% | 14/1/0 | 15/0/0 |
| Nearest centroid | 40 ms | training | 40.0% | 0.0% | 60.0% | 12/0/3 | 0/0/15 |
| Nearest centroid | 40 ms | held-out | 40.0% | 0.0% | 60.0% | 12/0/3 | 0/0/15 |
| Nearest centroid | 60 ms | training | 43.3% | 0.0% | 56.7% | 13/0/2 | 0/0/15 |
| Nearest centroid | 60 ms | held-out | 43.3% | 0.0% | 56.7% | 13/0/2 | 0/0/15 |
| k-NN (k=3, distance-weighted) | 40 ms | training | 93.3% | 3.3% | 3.3% | 14/1/0 | 14/0/1 |
| k-NN (k=3, distance-weighted) | 60 ms | training | 90.0% | 3.3% | 6.7% | 14/1/0 | 13/0/2 |
| Logistic regression (L2) | 40 ms | training | 66.7% | 3.3% | 30.0% | 13/1/1 | 7/0/8 |
| Logistic regression (L2) | 60 ms | training | 76.7% | 0.0% | 23.3% | 13/0/2 | 10/0/5 |

## Desk — 25 REAL calibration taps (+6 learned in training), leave-one-out

| classifier | features | spread | correct & acted on | wrong action | ignored | lid ok/wrong/ign | base ok/wrong/ign |
|---|---:|---|---:|---:|---:|---|---|
| Shrinkage LDA | 40 ms | training | 88.0% | 4.0% | 8.0% | 7/0/0 | 15/1/2 |
| Shrinkage LDA | 40 ms | held-out | 88.0% | 8.0% | 4.0% | 7/0/0 | 15/2/1 |
| Shrinkage LDA | 60 ms | training | 80.0% | 4.0% | 16.0% | 6/0/1 | 14/1/3 |
| Shrinkage LDA | 60 ms | held-out | 88.0% | 12.0% | 0.0% | 6/1/0 | 16/2/0 |
| Nearest centroid | 40 ms | training | 12.0% | 0.0% | 88.0% | 3/0/4 | 0/0/18 |
| Nearest centroid | 40 ms | held-out | 12.0% | 0.0% | 88.0% | 3/0/4 | 0/0/18 |
| Nearest centroid | 60 ms | training | 24.0% | 0.0% | 76.0% | 6/0/1 | 0/0/18 |
| Nearest centroid | 60 ms | held-out | 24.0% | 0.0% | 76.0% | 6/0/1 | 0/0/18 |
| k-NN (k=3, distance-weighted) | 40 ms | training | 60.0% | 4.0% | 36.0% | 5/0/2 | 10/1/7 |
| k-NN (k=3, distance-weighted) | 60 ms | training | 68.0% | 4.0% | 28.0% | 6/0/1 | 11/1/6 |
| Logistic regression (L2) | 40 ms | training | 52.0% | 4.0% | 44.0% | 5/0/2 | 8/1/9 |
| Logistic regression (L2) | 60 ms | training | 56.0% | 8.0% | 36.0% | 6/1/0 | 8/1/9 |

## Lap — 30 REAL calibration taps (+26 learned in training), leave-one-out

| classifier | features | spread | correct & acted on | wrong action | ignored | lid ok/wrong/ign | base ok/wrong/ign |
|---|---:|---|---:|---:|---:|---|---|
| Shrinkage LDA | 40 ms | training | 90.0% | 0.0% | 10.0% | 12/0/3 | 15/0/0 |
| Shrinkage LDA | 40 ms | held-out | 100.0% | 0.0% | 0.0% | 15/0/0 | 15/0/0 |
| Shrinkage LDA | 60 ms | training | 90.0% | 3.3% | 6.7% | 12/1/2 | 15/0/0 |
| Shrinkage LDA | 60 ms | held-out | 96.7% | 3.3% | 0.0% | 14/1/0 | 15/0/0 |
| Nearest centroid | 40 ms | training | 36.7% | 0.0% | 63.3% | 11/0/4 | 0/0/15 |
| Nearest centroid | 40 ms | held-out | 36.7% | 0.0% | 63.3% | 11/0/4 | 0/0/15 |
| Nearest centroid | 60 ms | training | 36.7% | 0.0% | 63.3% | 11/0/4 | 0/0/15 |
| Nearest centroid | 60 ms | held-out | 36.7% | 0.0% | 63.3% | 11/0/4 | 0/0/15 |
| k-NN (k=3, distance-weighted) | 40 ms | training | 96.7% | 0.0% | 3.3% | 14/0/1 | 15/0/0 |
| k-NN (k=3, distance-weighted) | 60 ms | training | 93.3% | 0.0% | 6.7% | 14/0/1 | 14/0/1 |
| Logistic regression (L2) | 40 ms | training | 73.3% | 0.0% | 26.7% | 11/0/4 | 11/0/4 |
| Logistic regression (L2) | 60 ms | training | 86.7% | 0.0% | 13.3% | 13/0/2 | 13/0/2 |

## Desk: 25 calibration, 6 learned

| kind | region | n | peak °/s | peak g | torque °/s/g | freq Hz | accel dir z | early roll/yaw | window ms |
|---|---|---:|---|---|---|---|---|---|---:|
| cal | Top edge | 7 | 1.95–2.53–4.63 | 0.01–0.01–0.03 | 153.70–241.83–415.80 | 18.79–22.46–27.48 | -1.00–0.95–1.00 | 0.02–0.06–0.08 | 171.25 |
| cal | Left palm rest | 7 | 0.60–6.34–11.73 | 0.02–0.05–0.08 | 32.79–121.37–142.37 | 63.06–69.41–77.32 | -1.00–-1.00–-0.99 | 0.01–0.01–0.11 | 171.25 |
| cal | Above the keys | 4 | 8.78–9.20–11.77 | 0.11–0.13–0.15 | 72.52–77.28–82.22 | 64.96–66.73–70.59 | -1.00–-1.00–-1.00 | 0.01–0.01–0.02 | 171.25 |
| cal | Right palm rest | 7 | 1.75–2.87–10.29 | 0.02–0.03–0.08 | 91.90–105.61–136.56 | 44.76–75.28–90.72 | -1.00–-1.00–1.00 | 0.01–0.03–0.08 | 171.25 |
| learned | Left palm rest | 4 | 1.71–2.88–5.16 | 0.01–0.02–0.04 | 114.44–123.21–138.55 | 42.46–45.70–60.95 | -1.00–-0.99–-0.99 | 0.01–0.01–0.01 | 106.25 |
| learned | Right palm rest | 2 | 2.84–4.12–5.40 | 0.02–0.03–0.04 | 124.02–138.27–152.53 | 74.87–85.55–96.23 | -1.00–-1.00–-1.00 | 0.01–0.02–0.03 | 41.25 |

## Lap: 30 calibration, 26 learned

| kind | region | n | peak °/s | peak g | torque °/s/g | freq Hz | accel dir z | early roll/yaw | window ms |
|---|---|---:|---|---|---|---|---|---|---:|
| cal | Left edge | 4 | 1.89–2.50–2.72 | 0.04–0.05–0.06 | 46.16–47.90–49.96 | 23.98–31.18–38.04 | -0.17–0.04–0.18 | 0.12–0.16–0.18 | 171.25 |
| cal | Top edge | 7 | 2.55–3.36–11.47 | 0.04–0.05–0.08 | 50.94–63.47–276.42 | 9.91–39.83–63.83 | -0.89–-0.45–0.82 | 0.03–0.11–0.39 | 171.25 |
| cal | Right edge | 4 | 1.93–2.85–3.89 | 0.03–0.05–0.06 | 50.32–58.98–75.53 | 31.28–33.05–40.38 | -0.08–-0.03–0.04 | 0.07–0.18–0.30 | 171.25 |
| cal | Left palm rest | 7 | 7.12–8.58–11.78 | 0.03–0.04–0.05 | 164.16–240.93–322.67 | 26.71–37.42–40.23 | -0.60–-0.57–0.57 | 0.05–0.20–0.28 | 171.25 |
| cal | Above the keys | 4 | 3.64–5.06–7.40 | 0.04–0.07–0.09 | 59.46–83.40–99.07 | 31.78–45.29–50.91 | -0.95–-0.95–0.99 | 0.04–0.08–0.31 | 171.25 |
| cal | Right palm rest | 4 | 5.31–6.46–12.11 | 0.05–0.06–0.08 | 91.94–104.19–152.90 | 24.94–32.37–37.33 | -0.88–-0.86–-0.84 | 0.04–0.08–0.10 | 171.25 |
| learned | Top edge | 2 | 1.01–1.83–2.65 | 0.01–0.03–0.04 | 61.12–93.17–125.23 | 16.87–25.79–34.71 | -0.54–0.14–0.81 | 0.30–0.37–0.44 | 81.25 |
| learned | Left palm rest | 10 | 2.32–8.42–17.92 | 0.01–0.03–0.06 | 202.61–239.35–343.65 | 13.09–37.84–52.45 | -0.63–-0.30–0.75 | 0.02–0.09–0.40 | 41.25 |
| learned | Above the keys | 12 | 2.32–11.17–23.47 | 0.01–0.13–0.22 | 58.17–108.84–241.75 | 36.36–76.36–108.44 | -1.00–-0.96–-0.95 | 0.00–0.12–0.25 | 41.25 |
| learned | Right palm rest | 2 | 3.87–4.62–5.37 | 0.02–0.02–0.02 | 242.47–256.39–270.32 | 30.49–31.96–33.43 | -0.83–-0.80–-0.77 | 0.03–0.10–0.16 | 41.25 |

