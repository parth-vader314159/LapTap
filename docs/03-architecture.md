# Architecture

```
┌──────────────────────── LidSense.app (SwiftUI + AppKit, main actor) ────────────────────────┐
│ MenuBarExtra · main window (NavigationSplitView) · onboarding · feedback HUD                 │
│                         AppModel (@Observable) — the only owner of state                     │
│   settings / profiles ──► ConfigurationStore (JSON, ~/Library/Application Support/LidSense)  │
│   outcomes ──► ActionExecuting (LidSenseActions)        calibration ──► CalibrationSession   │
└───────────────▲──────────────────────────────────────────────────────────────┬───────────────┘
                │ TapOutcome (rare, Task @MainActor)                         configure(…)
┌───────────────┴──────────────── SensorPipeline (sensor thread) ──────────────▼───────────────┐
│ MotionSensor (IOKit HID, 800 Hz) ─► OSAllocatedUnfairLock<TapEngine> ◄─ InputLog ◄─ InputMonitor│
└──────────────────────────────────────────────────────────────────────────────────────────────┘
```

## Modules (Swift package)

| target | depends on | contents | platform APIs |
|---|---|---|---|
| `LidSenseCore` | — | DSP, detector, validator, input gate, features, classifiers, zone model, calibration state machine, adaptive learning, profiles/settings, persistence, recordings, simulator, evaluation | Foundation only |
| `LidSenseSensors` | Core | `MotionSensor` (IMU + lid angle), `HardwareReport`, `InputMonitor`, `Permissions` | IOKit, CoreGraphics |
| `LidSenseActions` | Core | `ActionExecuting`, `SystemActionExecutor`, `RecordingExecutor` | AppKit, CoreAudio |
| `LidSenseApp` | all | app, UI | SwiftUI, AppKit, ServiceManagement |
| `lidrec` | Core, Sensors | records labelled `.lsrec` data on hardware | |
| `lidbench` | Core | benchmarks on identical data | |

Core has no AppKit or IOKit, so the exact code that runs live also runs in replay, the benchmark and tests.
Actions know nothing about detection: a zone stores an `ActionSpec` (pure data) and the executor runs it.

## Recognition pipeline (`TapEngine`, a value type)

1. **Trigger** — gyro through a 2nd-order 3–40 Hz band-pass; magnitude above `max(floor, k × noise)` where the
   noise floor is a clipped EMA of RMS (τ 2 s, impulses clipped so taps don't raise it). Re-arm after the signal
   has been quiet for 60 ms; 350 ms refractory.
2. **Window** — 30 ms before to 80 ms (Fast; clear taps are decided at 40 ms, see docs/02 §3c) / 170 ms (Careful) after the trigger, from a 3 Hz high-passed copy
   of gyro and accelerometer (ring buffers, no per-sample allocation).
3. **Physics validator** — rejects, with a plain-language reason: shake-heavy bumps (torque ratio < 40),
   impact-free rotation (> 450), vibration (effective frequency > 38 Hz), already-moving (pre-motion > 40 %),
   carried/tilted (slow rotation > 2.5 °/s), too soft (below 35 % of the calibration strength of the *weakest*
   lid zone; the trigger floor is likewise lowered to 40 % of it, min 0.45 °/s). Taps near the hinge rock the
   lid far less than top-edge taps, so the average would drop them; per-zone strength is stored in the
   calibration report (older reports fall back to the overall median).
   *Palm-rest zones (experimental)*: an extra accelerometer trigger (5–80 Hz band-pass, k 6, floor 0.012 g)
   catches jolts the gyro trigger misses; events the validator calls translational / high-frequency / too soft /
   not a tap are still classified, and acted on only if the model says palm rest with ≥ 85 % and novelty ≤ 2.0.
4. **Gates** — OS input within −300…+60 ms (key/click/scroll timestamps only, never content); lid angle
   changed ≥ 2°.
5. **Zone model** — 29 features → standardiser → shrinkage LDA. Act only if probability ≥ the confidence bar
   (default 60 %, shifted ±20 % by zone sensitivity) and the tap is familiar (Mahalanobis distance ≤ 2.5 × the
   calibration's 95th percentile). Disabled zones reject.
6. **Outcome** — `TapOutcome` with result, measures, probabilities and the window, used for actions, the
   history view, calibration feedback and learning.

**Tap regions** (what the app uses). Six places, `TapRegion`, whose raw values are the zone ids of
`ZoneGrid.regions` (a 1 × 3 lid row for the left, top and right edges plus 3 body zones: left palm rest, the
strip above the keys, right palm rest). The same trigger, window, validator and gates; then:
- the zone model is a region model trained on `GestureSettings.calibration` (4 taps per region, features from
  the first 40 ms after the trigger), restricted to the regions in use; base regions go through the body-zone
  path (validator bump verdicts tolerated, ≥ 85 % confidence, novelty ≤ 2.0) and switch on the accelerometer
  trigger;
- `FollowUpTrigger` (when a base region allows 2–3 taps) marks taps 0.1–0.6 s after the previous trigger —
  from the gyro or the accelerometer trigger — as follow-ups; they skip the validator but still pass the input
  and lid gates;
- `TapSequencer` (app side) makes a lid-edge tap final at once, and groups a base tap with follow-ups within
  0.6 s into `LidGesture.taps(region:count:)`; a follow-up with nothing under way (a lid tap's wobble, a bump
  after an ignored event) is dropped;
- `LidNudgeDetector`, fed the lid angle by the sensor thread, emits `.lidBack` / `.lidForward` (off by default).
Bindings are keyed `"<region><count>"`. Earlier left/right settings load with their bindings and 1 × 2
calibration dropped; zone settings in old profiles are kept but unused.

The detector resets itself if the clock jumps (sleep/wake) and the sensor has a watchdog that reopens the
device if reports stop.

## Calibration

`CalibrationSession` is a Codable state machine, saved after every tap (`pending-calibration.json`) so an
interrupted calibration resumes. One pass of 5 taps per zone in reading order (it used to be 4 + 3 in two
passes; fewer zone changes made it much less tiring). Each tap is screened — validator reason, too soft / too
hard, "that felt like another zone" (only once the zone has 3 taps and the model is ≥ 95 % sure), outlier vs.
this zone's taps (from 4 taps, 4.5 × MAD) — and scored for quality; the last tap can be undone. After the pass,
leave-one-out reliability is computed per zone; zones under 80 % get one round of 3 extra taps (max 10 per
zone). Single-zone recalibration keeps the other zones' taps. Practice mode (How to Tap) runs the same screen
with `TapCoach`, which also places each tap on a soft…hard gauge (ideal 2.5–20 °/s).

A `Calibration` stores the raw windows (not just a model) plus the window filter and length it was recorded
with, so models are re-trained when settings change and future feature improvements apply retroactively.
`version` guards incompatible formats.

**Adaptive learning** (on by default, can be switched off and cleared): only taps the model was ≥ 90 % sure of
and that look typical (novelty ≤ 1); at most one every 20 s; ≤ 6 per zone, oldest replaced; kept only if the
leave-one-out accuracy on the user's own calibration taps does not drop. Runs off the main thread.

## Threading

- Sensor thread (owned by `MotionSensor`): every report → `engine.process` under an uncontended unfair lock.
  O(1), allocation-free except when an event is decided (a few per minute).
- Main actor: UI, persistence, action dispatch. It touches the engine only to reconfigure it or read a status
  snapshot (waveform, diagnostics, 30 Hz only while visible).
- Actions run in `Task`s; failures surface as an alert with the reason (e.g. Accessibility missing).

## Persistence & privacy

`~/Library/Application Support/LidSense/`: `settings.json`, `profiles/<uuid>.json`,
`pending-calibration.json`. Atomic writes, files 0600, folders 0700. Unreadable profiles are moved aside
(`.unreadable`) and reported, never silently overwritten. Missing settings keys decode as defaults, so older
files keep working. No network code, no telemetry, no accounts.

## Permissions

| permission | needed for | without it |
|---|---|---|
| Input Monitoring | reading the motion sensor; exact typing timestamps | nothing works; onboarding explains and links to System Settings |
| Accessibility | actions that press keys: desktops, media keys, keyboard shortcuts, New Note | volume/mute fall back to CoreAudio; apps, Shortcuts, links work; other actions report why they can't run |

## Key decisions

| decision | why | evidence |
|---|---|---|
| band-pass trigger + physics validator | removes typing/click/knock triggers without training data | REAL everyday FP 6.33 → 0.33 /min |
| decide at 80 ms (Careful = 170 ms option) | zone accuracy is the same; half the latency | REAL LDA 94.7 % at both |
| shrinkage LDA | as accurate as kNN/ensembles, calibrated probabilities, instant training | REAL 5-fold |
| keep raw calibration windows | retrain on settings changes; retroactive improvements | — |
| 800 Hz | 400 Hz breaks the vibration check | REAL data decimated |
| AppKit-managed main window | works on macOS 14 with an `LSUIElement` app; Dock icon only while open | — |
