## Live engine, Fast — 80 ms only vs two-stage (40 ms when clear)

Taps: HYBRID — each of the 60 REAL reference taps placed in a synthetic quiet stream; tap gestures, no zone model (every valid tap counts).

| decision | taps recognised | decided at 40 ms | median latency | wrong extra events |
|---|---:|---:|---:|---:|
| 80 ms | 60/60 | 0 | 81.25 ms | 0 |
| two-stage | 60/60 | 58 | 40.00 ms | 0 |

## Early decision at 40 ms vs 80 ms — REAL everyday recordings (no intentional taps)

| recording | events | pass @80 (validator+input gate) | pass early | pass early but not @80 (new false triggers) | input arriving 40–80 ms after trigger |
|---|---:|---:|---:|---:|---:|

### Zone recognition by feature window — REAL taps, 5-fold CV × 10

| taps | window | accuracy | accepted | wrong actions |
|---|---:|---:|---:|---:|
| reference 2×2 (60) | 40 ms | 95.8% | 95.5% | 1.8% |
| reference 2×2 (60) | 50 ms | 94.8% | 96.5% | 1.7% |
| reference 2×2 (60) | 80 ms | 94.7% | 97.3% | 2.7% |
| Desk 2 × 2 + palm rests (34) | 40 ms | 77.6% | 85.3% | 13.2% |
| Desk 2 × 2 + palm rests (34) | 50 ms | 66.8% | 83.8% | 21.2% |
| Desk 2 × 2 + palm rests (34) | 80 ms | 67.4% | 87.1% | 22.9% |
