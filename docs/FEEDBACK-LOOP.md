# The feedback loop — read this before you change any UI in Perch

**If you are an AI working on this project: this file is the most important one in
the repo for you.** Not because the tooling is clever, but because of what it
replaces.

## Why this exists

Perch's correctness lives in pixels. For several days this project was rebuilt in
circles: three consecutive commits each called themselves "fix root cause" for the
same 40 lines of island geometry, and each shipped a new bug. The cause was not a
weak model or bad code. It was a missing sensor.

A compiler proves your types. A unit test proves your logic. **Nothing was proving
"it looks right"** — so the only sensor was the human, reporting things like "it
jumps to the middle of the screen". Against that signal, a wrong theory is
indistinguishable from a right one, so each round produced a fresh plausible
theory, a rewrite, and a new defect.

Every layout bug this project has had was **invisible in the source and obvious on
the screen**:

| Bug | What the code looked like |
|---|---|
| Island flickered expand/collapse at 4Hz | Correct. Expanded height was 80pt *shorter* than collapsed, so hovering moved the panel out from under the cursor. |
| Expanded island sat 224pt off-screen, clipped | Correct. `NSHostingView` was pushing its intrinsic size onto the window behind our back. |
| Expansion silently did nothing | Correct. `@Published` fires on `willSet`, so the sink read the *pre-change* value. |
| Island tilted and cut off | Correct. Rotating a bar about any point on its right edge swings the far corner off-screen, where the window clips it. |
| Right edge pulled off the bezel mid-animation | Correct. Resizing the panel moved SwiftUI's coordinate space, so it animated the island in local coordinates the opposite way. |
| 15Hz relayout storm | Correct. AppKit rounds window frames, so `frame == frame` was never true. |

So: **do not reason about layout. Measure it.**

## The two layers

### 1. `tools/perch-check` — analytic, fast, no screen required

Launches the app in frozen scenarios, drives the real cursor, and asserts on the
geometry the app reports about itself.

```bash
cd /path/to/perch   # repository root
tools/perch-check                          # all scenarios, ~90 checks
tools/perch-check --scenario needs_input,working,idle
tools/perch-check --keep                   # leave the app running to look at
tools/perch-check --verbose                # dump every probe record
```

Exit code is 0 only if everything passed, so `tools/perch-check && git commit`
works. **Run it before and after every UI change.** A failure prints the measured
number, not a guess:

```
FAIL no-clip     worst edge right=+6.5pt at lean=-4 deg (>0 means sliced)
FAIL grow-down   island grew 0pt taller (want >= 24, one real footer row)
```

What it asserts, and the bug each one remembers:

| Check | Fails when |
|---|---|
| `flush` / `flush-exp` | the island's right edge leaves the bezel |
| `onscreen` | the panel leaves the display |
| `no-clip` / `no-clip-exp` | a transform pushes drawn pixels outside the window |
| `want==got` | something else is resizing the window behind our back |
| `static-panel` | hover resizes the window (a moving coordinate space slides the island off the bezel) |
| `grow-only` | expanding shrinks the island in either axis |
| `grow-down` | hovering does not visibly extend the island downward |
| `top-pinned` | the island's top edge moves when it expands |
| `stable` | geometry oscillates with the cursor parked |
| `hover-in` / `hover-out` | hover does not expand, or leaving does not collapse |
| `collapse-settle` | the island stays expanded after the cursor leaves |
| `no-reexpand` | it re-expands on its own with the cursor away |

**Assert on the island, never on the panel.** The panel carries up to 236pt of
transparent slack; a check against it would pass while the visible island drifted.
The probe reports `islandRect` for exactly this reason.

### 2. `tools/perch-bezel` — optical, slower, needs an awake screen

`perch-check` samples endpoints and reads what the app *believes*. It cannot see
mid-animation drift, because during the transition the panel geometry is perfect
and the movement happens inside SwiftUI's own layout, unreported by anything.

So this one looks at actual pixels. It strobes a hover transition and measures one
narrow column at the screen's right edge: the island is near-black, the desktop
is not.

```bash
tools/perch-bezel
tools/perch-bezel --delays 0.02,0.05,0.08,0.11,0.14,0.18,0.25
```

```
calibration: island=23 desktop=199 -> threshold=111

  delay   luma  verdict
     20ms    13  flush
     50ms    82  flush
    ...
0 of 8 samples showed the island off the bezel
```

The animation is ~180ms and `screencapture` takes ~200ms per shot, so frames
cannot be sampled in a burst — each delay gets its own hover cycle. Calibration is
per-machine and automatic, so it works on any wallpaper.

**This is the layer that matters for a model that cannot see images.** It turns
the screen into numbers. When a human says "the border pulls off the bezel for a
second", this is what converts that into `6 of 8 samples showed the island off the
bezel` and then, after the fix, `0 of 8`.

If it reports `could not read the screen`, the displays are asleep or locked, or
Screen Recording permission is missing. Wake the screen and re-run.

## The knobs the app exposes for you

| Env var | Effect |
|---|---|
| `PERCH_SCENARIO=needs_input,working,idle` | Freeze exactly these slot states and change nothing. Position in the list = slot index. **Determinism is what makes a check repeatable** — the demo driver's random churn is not. |
| `PERCH_PROBE=/tmp/perch-probe.jsonl` | Append one JSON record per layout decision and hover flip: panel, `islandRect`, `edgeGap`, `hoverZone`, `overflow`, want-vs-got. |
| `PERCH_DEBUG=1` | Human-readable running commentary of the same thing. |
| `PERCH_MOTION=off` | Instant geometry, no hover animation. Also honours system Reduce Motion. |
| `PERCH_DEMO=1` | Synthetic sessions cycling through every state, hands-free. |
| `PERCH_FESTIVITY=off` | Kills the queue-clear celebration. |
| `PERCH_SCREEN=rightmost\|built-in\|mouse` | Which display hosts the island. |
| `PERCH_WELCOME=show` | Force the first-run greeting up, even inside a frozen scenario. Leaving it by any path still marks the greeting seen in prefs. |

## How to add a check

When you fix a UI bug, **add the assertion that would have caught it** — that is
how this suite got built, and why it is worth trusting.

1. Does the app already report the number you need? Look at `probe()` in
   `RailWindow.swift`. If not, add the field there.
2. Analytic check → `run_scenario()` in `tools/perch-check`, via
   `res.check(name, "short-name", condition, "measured detail")`. Always print the
   measurement, not just a verdict.
3. Optical check → follow `perch-bezel`: pick a region whose ink answers the
   question, calibrate against a reference on the same machine, never hard-code a
   colour.
4. Geometry is only comparable within one display. Use `same_screen(...)` — an
   external monitor waking mid-run legitimately re-pins the island, and comparing
   across the hop invents failures (it once reported a phantom 747pt drift).

## Working rules

- **Run both tools before and after.** "It builds" proves nothing about a UI.
- **Screenshot it too, if you can see images.** The tools verify geometry, not
  taste. They can prove nothing is clipped or flapping; they cannot tell you the
  eyes look creepy or the amber is wrong.
- **When a human reports something you cannot reproduce, build the measurement
  first.** The bezel tool exists because "it snaps back for a second" was
  unfalsifiable without it, and my first fix for it was wrong — the tool said 1 of
  8 still failing when I believed it was solved.
- **Never delete a check to make a change pass.** The check is the memory of a bug.
- Read `app/NOTES.md` → "Geometry invariants" before touching `RailWindow.swift`.
- `/usr/bin/python3`, always. A bare `python3` on this machine is a stub that exits
  0 while producing nothing, which will make you believe your tooling is broken.
