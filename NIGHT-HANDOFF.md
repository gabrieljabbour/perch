# Night handoff — 2026-08-20 → 21

The owner is asleep and asked for the request queue in `BACKLOG.md` to be worked
through autonomously, without stopping for confirmation. Their session quota resets
around **03:45**, and their weekly quota resets around **06:00 on 2026-08-21**; they
want the time in between used rather than wasted. Wake-ups are scheduled inside the
Claude session for 03:47, 04:36 and 05:21.

**There is no out-of-session fallback.** A launchd job that would have re-launched
Claude headless was refused by the permission classifier, and working around that
refusal would have been the wrong move. So the wake-ups only fire while the REPL is
alive: if the terminal was closed, nothing continues on its own, and this file is what
the next session should read.

**Read this, then `BACKLOG.md`, then `PROJECT.md`. Work top-down through "Still to
do". Commit each item separately. Do not push. Do not stop to ask.**

## Where things stand

Branch `fix/adaptive-sizing`, tree should be clean. Done tonight, in order:

1. Adaptive sizing — surfaces measured at their real width, capped by the screen,
   scrolling behind the cap (QA §11).
2. The resting lean removed from the attention-queue head (QA, "Resting lean").
3. Legend swatches painted in the real cube colours (QA, "Legend swatches").
4. First-click fix — `acceptsFirstMouse`; the first click on ANY surface was being
   swallowed (QA §12).
5. Settings surface + eyes toggle + glass appearance + hide-until-hovered (QA §13).
6. Placement: four edges, Dock's edge refused, cube overflow pip, notch fusion
   (QA §14).
7. Amplifier mark — a growing wave, then purple two-ink (agents; QA §13 tail).

## Status at 04:20 — the queue is done except what needs a screen

Everything in `BACKLOG.md`'s owner queue is built, tested and committed:

| item | state |
|---|---|
| 1. cube click opens the card | done — it was `acceptsFirstMouse` (QA §12) |
| 2. eyes on/off | done (QA §13) |
| 3. placement + Dock rule + notch fusion | done (QA §14 + notch section) |
| 4. titles and summaries | done (QA §15 + two summary sections) |
| 5. Amplifier mark | done, twice — wave, then purple (agents) |
| 6. frosted glass | done (QA §13) |
| 7. hide-until-hovered | done (QA §13) |
| 8. verification system | done by agent — 120s → 27s, 214 drifting → 176 fixed (QA §17) |
| 9. focused-terminal highlight | done incl. tmux panes (QA §16 + tmux section) |

Extras that came out of it: Quit (the app could only be stopped with launchctl), the
`derive_handle` tty bug (6 of 9 sessions had no tty or pid), and the focus marker's
edge-awareness.

## Added after the queue was done (04:00-04:40)

- **Quit** — Settings and the rail menu; unloads the LaunchAgent first, or KeepAlive
  restarts the app within a second (QA "Quit").
- **tmux panes** — the focus marker follows the focused pane, not the client shell. A
  test written for the hazard caught tmux answering a bogus `-c` with its own current
  pane, which would have marked a cube whenever any terminal was frontmost (QA "tmux").
- **`RevealPolicy`** — hide-until-hovered was shipped untestable (wall clock inside the
  15Hz poll); extracted and pinned with nine tests (QA "Hide-until-hovered").
- **`GeometryCombinationSweep`** — every edge x surface x eyes x fleet x notch x display.
  Found a real bug on its first run: notch fusion made the top placement weld above the
  visible frame while the panel was still clamped to it, so with a large fleet the
  window clipped its own content (QA "A sweep").
- **Idle cost 6.40% -> 2.26% of a core**, measured with cumulative-CPU deltas and a
  sampling profiler: polls and the transcript scan were running with the screen off, and
  `allRecords` was rebuilding 275 records several times a second (QA "Idle cost").

## Late additions (04:20-04:40)

- **The waiting line** now names the user's own request: the emitter carries a `task`
  field forward, so an amber cube reads "Needs input for: Add the placement picker"
  instead of "Needs input for: Running TaskCreate" (QA "The line you read...").
- **Hook fuzzing** — 48 hostile payloads, all survived exit 0 with empty stderr; the
  path-traversal session id sanitises rather than escapes (QA "Fuzzing the hook").
- **A bug in my own summaries, caught in production**: "Running .agen…" for a python
  one-liner, because path-shortening ran basename on the whole command. Scoped to
  path-bearing keys (QA "Running .agen…").
- **The focus state is in the probe** (`focusedSlotID`, `focusedTTY`, `focusOutcome`) so
  the marker can be asserted, not only photographed.

Note for whoever reads this next: the morning watcher is a RUNNING process, so editing
`/tmp/perch-qa/morning/watch.py` does not change what it will do — it loaded its source
at start. It was restarted at 04:36 with the current version (sha bb3ad36f781b).

## Wake-up runs (04:44 onward)

The 03:47 and 04:36 wake-ups fired. Their listed items (titles/summaries, focus
highlight, checker overhaul) were already done and committed, so they were NOT redone;
the screen was still locked, so the queued visual work stayed queued. Instead:

- **The watcher had the same waiting-line defect** as the Claude hook — `activity or
  task` preferred the last tool over the user's request. Fixed with the question first.
- **Fuzzed the watcher: 4 of 32 hostile transcripts CRASHED it.** A line containing
  `null` or a bare array parses as JSON then explodes at the first `.get()`, and a raise
  there kills the process so every session goes stale. `jsonl()` now yields objects only.
- **Fuzzed the in-app scanner**, where a crash takes the island down. All survive — but
  the first version of that test was vacuous (invented paths, nothing parsed, four green
  tests in 27ms). A positive control caught it and is now permanent.
- Verified Quit's actual claim by hand: `bootout` kills the app and KeepAlive does NOT
  resurrect it; `bootstrap` brings it back.
- A non-finding worth not chasing: `~/.agents/logs/ase-watch.err.log` contains
  "Operation not permitted" errors from **13:47 yesterday**, when something ran the repo
  copy directly. The LaunchAgent correctly runs `~/.agents/bin/ase-watch` and is healthy.

## What is still owed, and it all needs an unlocked screen

`/tmp/perch-qa/morning/watch.py` is running and fires on unlock. It will:

1. run `tools/perch-check` with the click checks actually able to click (they SKIP
   behind a lock screen — 8 skips in the last run, all environmental);
2. run `tools/perch-bezel`, which refuses to run behind a lock screen at all;
3. photograph the focus marker on the TOP and RIGHT edges, against a synthetic
   registry pointed at the tty Terminal reports for its own front tab.

Results land in `/tmp/perch-qa/morning/` (`watch.log`, `perch-check.log`,
`perch-bezel.log`) and `~/Desktop/perch-shots/sizing-marker-*.png`. **Read watch.log
first thing** — if it reports failures, they are real, because everything analytic is
green.

Also owed, in value order:

1. **Photograph the marker on a horizontal edge** (the watcher does this, but look at
   it yourself — 3pt of bar next to a 24pt cube is a judgement call, not arithmetic).
2. WezTerm and kitty focus matching — neither is installed here, so neither could be
   verified; both are plain fork queries when wanted. Ghostty cannot be done at all.
3. BUG-VIS-1 (island reads detached ~140-180ms mid-expansion) still wants the
   sub-frame CGDisplayStream probe before anyone edits the animation path.
4. The click checks have never landed a real click — they were written and exercised
   with the gate forced open, but the lock screen means no run has proven them.
5. `perch-check` has not run since the Quit, sweep and idle-cost commits — the display
   went to sleep. All 127 Swift tests pass; the optical layer is owed.
6. The last 2.26% of idle CPU: the 1Hz registry scan and its fan-out. Throttling it
   while the screens sleep should roughly halve it, but verify freshness-on-wake with
   the screen ON before believing it.

## Rules for the night

- `/usr/bin/python3`, never bare `python3` (broken stub).
- Verify UI work on screen. `PERCH_FORCE_EDGE`, `PERCH_SURFACE=card|seeall|settings`,
  `PERCH_WELCOME=show` reach surfaces a script cannot click. Synthetic clicks need
  `kCGMouseEventClickState = 1` or AppKit ignores them.
- `launchctl bootout gui/$(id -u)/com.perch.app` before driving scenarios, and
  `bootstrap` it back afterwards — KeepAlive resurrects the live app and two islands
  fight over one cursor.
- Leave the live app running and on the owner's own settings (placement `right`) when
  finishing.
- Update `QA-REPORT.md` with a new section per item, honestly split into what was
  verified analytically and what was seen on screen.
- If quota runs out mid-item, leave the tree clean or the work committed, and update
  this file's "Still to do" so the next wake-up starts in the right place.
