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

## Final status — 05:30, everything but the screen-gated work is done

**37 commits, 137 Swift tests, 50 adapter tests, 176 checks, all green, tree clean.**
The live app is running under launchd on the owner's own settings (placement right, eyes
on, solid, hide-until-hover off). `ase-watch` is healthy. Full account in QA-REPORT
SECTION 18, which is the thing to read first.

Every item in the owner's queue is built, tested, documented and committed — see the
table in §18. The README now documents Settings, the four placements, the Dock rule, the
notch merge, the overflow pip, the focused-session bar and Quit.

### The only work left needs an unlocked screen

`/tmp/perch-qa/morning/watch.py` is ARMED (restarted 04:36, sha bb3ad36f781b) and fires
on unlock. It runs, in order: `tools/perch-check` with the click checks live,
`tools/perch-bezel`, photographs of the focus marker on the top and right edges, and a
live-registry focus check. Output: `/tmp/perch-qa/morning/watch.log` (read this first),
`perch-check.log`, `perch-bezel.log`, and `~/Desktop/perch-shots/sizing-marker-*.png`.

Remember: that watcher is a running process. Editing the file does nothing until it is
restarted.

### If anything it reports looks wrong

Everything analytic is green, so a failure there is real. Two known-honest skips: click
checks and `perch-bezel` both refuse behind a lock screen and say so.

### After that, in value order

1. Look at the focus marker on a horizontal edge yourself.
2. WezTerm and kitty focus matching — neither installed here, so neither verifiable;
   both are plain fork queries. Ghostty cannot be done at all.
3. BUG-VIS-1 — the measurement design is spec'd at the end of `BACKLOG.md`. Do not
   measure it with screen capture; the exposure floor is the same order as the effect.
4. The last ~2% of idle CPU is the cost of keeping a live window with a 1Hz publisher.
   Going below it means ordering the panel out while the screen is off — a behavioural
   decision, with numbers recorded in QA-REPORT to make it on.
5. Package, sign and notarize (PROJECT.md §11). A persistent self-signed cert instead of
   SwiftPM's ad-hoc signature would also make any future TCC grant survive rebuilds.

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
