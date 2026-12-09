# LapTap

*Formerly LidSense. On first launch LapTap moves settings and calibrations from the old `~/Library/Application Support/LidSense` folder to `~/Library/Application Support/LapTap`. The bundle identifier is now `app.laptap.LapTap`, so macOS asks for Input Monitoring permission once more.*

Tap your MacBook to take a screenshot, switch desktops, change volume, toggle Wi-Fi, open a file or website and
more. A native macOS menu-bar app that reads the MacBook's built-in motion sensor and recognises light fingertip
taps in six places: the top, left and right edges of the display's frame (single taps), and the two palm rests
and the strip above the function keys (single, double or triple taps).

*Based on LidTap by Yemcube* — an independent redesign; no LidTap code is included. See
[docs/01-reference-assessment.md](docs/01-reference-assessment.md) and [NOTICE.md](NOTICE.md).

![Overview](docs/screenshots/overview.webp)
![Taps & Actions](docs/screenshots/taps-and-actions.webp)
![How to Tap](docs/screenshots/how-to-tap.webp)

> Screenshots of the running app (Overview, Taps & Actions, How to Tap).

## Download

Get **LapTap-1.0.0-macOS.zip** from [Releases](https://github.com/parth-vader314159/LapTap/releases/latest), unzip it and
move LapTap.app to Applications. It needs a MacBook with Apple silicon and macOS 14 or later. The build isn't notarized:
on first launch, open **System Settings → Privacy & Security** and click **Open Anyway**.

## What's in it

- **Six tap places**: the display frame's top, left and right edges, the left and right palm rests, and the
  strip between the hinge and the function keys. Switch off any you don't want (at least two stay on).
  The lid keeps wobbling for ~150 ms after a tap, so the display edges take **single taps only** and act at
  once; the base barely moves, so the palm rests and the strip above the keys take **single, double and
  triple taps** (knock… knock, about 3 a second). Each place × tap count has its own action. Recognition uses
  only the first 40 ms of a tap, before the wobble takes over. Calibration: 4 taps per place (~50 s for all
  six), with a dot showing where; places can be taught again one at a time.
- **Lid nudge** (optional): tip the lid back or forward a few degrees and return it.
- **Detection that ignores ordinary use**: a physics check rejects typing, trackpad clicks, desk knocks, a
  moving laptop and lid adjustments without any training; key/click timing and lid angle add two more gates.
- **Your Mac, your wallpaper**: tap places are drawn on this Mac's own artwork (the image macOS uses in About This
  Mac, so the right model and colour) with your current desktop picture on its screen. Both are read locally
  when shown and never stored; a drawn MacBook and a gradient are the fallback.
- **Guided calibration** (4 taps per place, one place at a time) with a target dot, a sound for each
  counted tap / next zone / retry so you needn't watch the screen, per-tap feedback ("A little firmer",
  "That felt like the left edge"), Undo (⌘Z), at most one round of extra taps for inconsistent places,
  per-place reliability, teaching one place again, and resume after interruption.
- **How to Tap**: an animated guide to the perfect tap and a practice mode that rates every tap (good / too
  soft / too hard / too slow / not a tap) on a strength gauge, before you calibrate.
- **Hinge-aware thresholds**: the trigger floor and "too soft" limit follow the *weakest* calibrated display
  edge, so lower taps on the side edges aren't dropped.
- **Base taps (experimental)**: taps on the palm rests and above the keys jolt the Mac rather than rock the lid.
  They're caught with an extra accelerometer trigger and accepted only when the classifier is very sure
  (≥ 85 %) the jolt matches a tap you taught there, and never while you type. Not yet validated on real data.
- **Liquid Glass** interface on macOS 26 (material fallback on macOS 14–15), with a "next step" card on the
  Overview so it's always clear what to do.
- **Profiles** (Desk, Lap, Sofa, your own) each with their own calibration, places, actions and sensitivity.
- **Actions**, each with a *Try It* button:
  - media: play/pause, next/previous track, volume up/down, mute;
  - screen: screenshot of the whole screen (⇧⌘3) or a selection (⇧⌘4), the screen-recording/capture toolbar
    (⇧⌘5), stop screen recording (⌃⌘Esc), brightness up/down;
  - system: Wi-Fi on/off, Bluetooth on/off, Dark Mode on/off, lock screen, turn the display off, sleep;
  - desktops: previous/next desktop, Mission Control;
  - open: an app, a file or folder, a website, a new note;
  - custom: run a Shortcut (e.g. a Focus / Do Not Disturb toggle), any keyboard shortcut.
- Screen display taps ("tap zones" on the glass) have been retired from the app: telling neighbouring spots
  on the display apart was the unreliable part. The zone code stays in the engine and the benchmarks.
- **Test mode** to see recognition without running actions; **tap history** that says why anything was ignored.
- **Settings** in plain language (Basic and Advanced), diagnostics with a live signal view, open at login.
- **Careful learning** from confident everyday taps, drift-checked, capped, and clearable.
- **Private**: no network, no account, no telemetry; nothing about what you type is read or stored.

## Requirements

- macOS 14 Sonoma or later.
- A MacBook with the built-in IMU: MacBook Air / MacBook Pro with M2 or later, or the 14″/16″ MacBook Pro
  with M1 Pro / M1 Max. **Not** the M1 MacBook Air, the 13″ M1 MacBook Pro, Intel Macs or desktop Macs.
  The app checks this on first launch (Diagnostics shows the result).
- To build: Xcode 16 or the Command Line Tools with Swift 6.

## Build & install

```bash
./scripts/build-app.sh
```

Builds `build/LapTap.app` (release, ad-hoc signed). To also copy it to /Applications:

```bash
./scripts/build-app.sh --install
```

Then open LapTap from Applications. Setup walks you through the rest. Because the build is ad-hoc
signed (not notarised), macOS may ask you to confirm opening it the first time (right-click › Open).
Open at Login (General settings) works when the app runs from /Applications.

Run without building a bundle (developer use):

```bash
swift run -c release LapTap
```

Useful environment variables: `LAPTAP_DATA_DIR=/path` uses another data folder; `LAPTAP_LOG=1` prints
sensor state and every tap decision to stderr.

## Permissions

| | why | when asked |
|---|---|---|
| **Input Monitoring** | macOS classes the motion sensor as an input device. Also gives exact key/click *timestamps* so taps right after typing are ignored. Key contents are never read. | during setup |
| **Accessibility** | only for actions that press keys for you: desktops, media keys, screenshots and the capture toolbar, lock screen, brightness, keyboard shortcuts, New Note | only if a tap uses one |
| **Bluetooth** | only for the *Bluetooth On / Off* action | the first time that action runs |
| **Automation (System Events)** | only for the *Dark Mode On / Off* action | the first time that action runs |

Volume and mute work without Accessibility (CoreAudio). Opening apps, files, websites and Shortcuts, Wi-Fi
on/off (CoreWLAN), sleep and display off (`pmset`) need no permission. Screenshots and recordings go through
macOS's own capture shortcuts, so LapTap never needs Screen Recording access; files land where your
screenshot settings say. Bluetooth has no public API: the toggle uses the IOBluetooth function System Settings
uses, looked up at run time, and reports an error if a macOS update removes it.
For desktop switching, *Move left/right a space* must be enabled in System Settings › Keyboard › Keyboard
Shortcuts › Mission Control.

## Using it

1. On the display: flick the frame's top edge, or a side edge halfway up — quick and light, no pressing.
   On the base: a firm fingertip tap on the aluminium of a palm rest or the strip above the function keys,
   never on a key. *How to Tap* lets you practise with live feedback.
2. On the base, a double tap is a relaxed knock… knock, about 3 taps a second. After the last base tap
   LapTap waits 0.6 s for another before acting (choose "1 tap" to make base taps act immediately).
   Display-edge taps always act at once.
3. *Taps & Actions* lists every place and tap count with its action; *Test taps* names each tap without acting.
4. The menu-bar hand icon pauses detection, switches profiles and shows the last tap.
5. If two places get mixed up: *Teach Again* on the weaker one (in the calibration summary), or switch off a
   place you don't need.
6. *Tap History* lists every candidate and the reason it was ignored.

## Hardware compatibility

| | status |
|---|---|
| MacBook Air M2 (Mac14,2), macOS 27 | **tested**: sensor, lid angle, app running live, everyday recordings, CPU/memory |
| MacBook Air M3 | REAL tap data from the reference fixture used for classification benchmarks (not run on by me) |
| other supported models | expected to work (same `AppleSPUHIDDevice` sensor); not tested |
| unsupported models | detected at launch with an explanation |

The sensor is undocumented. A macOS update could change or remove it; the app then reports the sensor as
unavailable rather than failing silently.

## Known limitations

- **Side edges and base taps are untested on real data.** The only real tap recordings available are top-edge
  and display-corner taps (M3 Air). Whether the left/right *edges* are told apart from the top edge, and the
  three base places from each other and from desk knocks, is unmeasured: 4 taps per place and the calibration
  summary on your Mac will be the first measurement. Base double taps are tested on SIMULATED taps only.
- **The new actions haven't been run on this Mac by me**: Wi-Fi, Bluetooth, sleep and display-off would have
  cut off or paused the machine this was built on, and the key-based ones (screenshots, capture toolbar, lock,
  brightness) need Accessibility for LapTap. They build and use documented mechanisms (except Bluetooth,
  see Permissions); use *Try It* to check each one.
- **Fast double taps are missed**: taps under ~0.2 s apart land while the lid is still wobbling and are mostly
  counted as one (REAL taps combined in time: 3/24 found at 150 ms, 8/24 at 200 ms). Real double-tap recordings
  don't exist yet — the double-tap numbers come from pairs of real single taps placed in one stream, and are
  optimistic from 200 ms up (see Results summary).
- **Lid nudge hasn't been tried by hand yet**: it's built from the lid-angle sensor's whole-degree readings
  (~20/s) and tested on modelled angle traces only (rest ≥ 1 s, 3–25° out and back within 1.5 s).

- **CPU**: receiving the sensor's 1 600 reports/s costs ~4–5 % of one core on an M2 Air; the app in total
  ~6 % and 15 MB. That's inherent to the undocumented driver at 800 Hz; 400 Hz was evaluated and rejected
  (it weakens vibration rejection). Pause detection from the menu bar to stop recognition (the sensor stays open
  so the noise floor is ready when resumed); quitting stops it entirely.
- **Untaught spots aren't reliably rejected**: if you tap somewhere you never taught, LapTap may map it to
  the nearest place (~50 % rejected in tests).
- **Laptop movement**: picking up or tilting the Mac can occasionally register in Fast mode; Careful mode
  (170 ms) is better at this.
- **Desk knocks** close to the Mac remain the most common false trigger in modelled data (7 /min while knocking
  continuously, in the HYBRID benchmark).
- **Base taps and desk knocks**: on the real everyday recordings the extra accelerometer trigger raised
  candidates from 20 to 21 (everyday) and 29 to 32 (idle desk) with no change in false actions, but whether
  real base taps are told apart from desk knocks is unknown — keep base actions harmless at first.
- Not validated on hardware yet: lap and sofa use, speaker vibration at high volume, carrying the laptop,
  the slow-rotation threshold (2.5 °/s, from modelled data).

## Results summary

Labelled REAL / HYBRID / SIMULATED; details in [docs/02-detection-benchmark.md](docs/02-detection-benchmark.md).

- REAL left vs right top corner, 4 calibration taps per side, 40 ms features: **99.7 %** (80 ms
  features, which include the wobble: 93.9 %).
- REAL wobble after a single tap counted as another tap: **0 / 60**. REAL taps paired in one stream counted as a
  double tap: 21/24 at 250 ms apart, 24/24 at 300 ms (the zone detector alone: 0/24 at any spacing).
- REAL zone accuracy (60 taps, 2 × 2): **94.7 %** at an 80 ms decision; 2.0 % wrong actions. With 40 ms
  features: 95.8 %.
- Decision time (Fast): clear taps **40 ms** after the trigger, borderline ones 80 ms. HYBRID: 58/60 REAL taps
  decided at 40 ms, 60/60 recognised; REAL everyday recordings: 0 false triggers either way.
- Learning from use, REAL taps replayed: held-out taps acted on correctly **79.0 % → 87.4 %** after 6 everyday
  taps per zone, wrong actions unchanged (0.1–0.2 %).
- REAL false positives during 3 min of typing/clicking: **0.33 /min** (reference-style detector 6.33).
- REAL false positives on a desk: **0.67 /min** (reference-style 21.3).
- HYBRID full pipeline: 0 false actions, 96 % of taps acted on, 99.3 % correct zone.
- Side edges, palm rests and the strip above the keys: **no real measurements yet** (see limitations).
- REAL lid-tap wobble with the base (accelerometer) trigger on: 0 / 60 taps started a second, new tap.

## Data still to collect

The most valuable next measurements (record with `lidrec`, evaluate with `lidbench replay`):

```bash
swift run -c release lidrec taps --grid 2x2 --per-zone 15 --out taps-desk.lsrec --surface desk
```

```bash
swift run -c release lidrec negative --category movement --seconds 60 --out movement.lsrec
```

1. **Real taps on all six places** — side edges, palm rests, above the keys — on a desk and on a lap:
   `swift run -c release lidrec taps --grid regions --per-zone 15 --out regions-desk.lsrec --surface desk`.
   Then real double and triple taps on the base, and desk knocks next to the Mac.
2. Intentional taps on more machines (M2/M3/M4 Air and Pro, 13″/15″/14″/16″) — 2 × 2 and 3 × 3.
3. Taps on a lap and a sofa; walking with the laptop; speakers at high volume.
4. Several people, to measure how well one calibration generalises.

## Development

```bash
./scripts/test.sh
```

Runs the 53 unit/integration tests (Swift Testing; works with Xcode or Command Line Tools only).
Includes a regression test on a real 60 s everyday recording and, when the reference fixture is present, a
real-tap classification test.

```bash
./scripts/fetch-reference-data.sh
```

```bash
swift run -c release lidbench classify
```

```bash
swift run -c release lidbench everyday data/recordings/*.lsrec
```

```bash
swift run -c release LapTap --snapshot <folder>   # renders every screen offscreen, for checking layouts
```

Docs: [assessment of the reference](docs/01-reference-assessment.md) ·
[benchmarks & decisions](docs/02-detection-benchmark.md) · [architecture](docs/03-architecture.md) ·
[raw benchmark tables](docs/bench).
