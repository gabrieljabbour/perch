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
