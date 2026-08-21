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

## Still to do, in this order

### A. Titles and summaries — DONE (QA §15 + "Summaries" section)

Committed. Titles are scored across the first six prompts, scaffolding stripped, the
`$HOME` case fixed; summaries now name what a tool is doing. Verified on the live rail.

**One step outstanding:** the emitter change needs `tools/perch-dev install` to refresh
the installed hook at `~/.agents/bin/perch-claude-hook` — it could not be run while an
agent owned the app. Run it, then confirm a new event carries a real command
(`Running <cmd>`) rather than `Running Bash`.

### B. Focused-terminal highlight — DONE (QA §16)

Committed. Tier A+ only, as recommended: NSWorkspace activation plus one Apple Event
for Apple Terminal / iTerm2, no polling, no Accessibility, never prompts, refuses to
guess. The `derive_handle()` prerequisite bug is fixed too. Verified live against a
sandboxed registry.

### C. Make the verification system useful — DELEGATED, IN FLIGHT

An agent is working on `tools/perch-check` / `tools/perch-bezel` right now: it owns the
app. Do not launch Perch, run perch-check, or run `tools/perch-dev` until it reports.
If it never reported, check `git log` for its commit and `git status` for a dirty tree,
then finish the job from its brief: deterministic check count, no flakes, shorter
runtime, dead checks removed, failures that name the surface, and real click coverage
gated on `AXIsProcessTrusted()`.

### D. Known bug, found by review after committing — FIX THIS FIRST

The focused-terminal marker in `TileView` is `.overlay(alignment: .leading)` with
`offset(x: -5)`, i.e. always to the LEFT of the cube. That is correct on the right
edge and wrong everywhere else: on the left edge it points into the bezel, and on the
top/bottom edges the cubes are in a ROW, so a left-hand bar sits between two cubes and
reads as belonging to the wrong one. It needs the same treatment as
`RailView.leanOffset(edge)` — the marker belongs on the cube's INBOARD side, which is
a function of the placement. `TileView` does not currently know the edge, so pass it
in. Then photograph it on the top edge, which is where it is most obviously wrong.

### E. If time remains, in value order

1. Run `tools/perch-dev install` (step A above) and confirm the live rail shows real
   commands in summaries.
2. Codex and Amplifier summaries: the watcher reads transcripts rather than hook
   payloads, so the "say what it is doing" improvement has not reached them. Different
   evidence, same idea.
3. tmux and WezTerm focus matching — both are plain fork-based queries
   (`wezterm cli list-clients`, `tmux list-clients`), no TCC, and tmux handles already
   carry a pane id.
4. BUG-VIS-1 (island reads detached ~140-180ms mid-expansion) still wants the
   sub-frame CGDisplayStream probe before anyone edits the animation path.
5. A Quit surface — the app can still only be stopped with launchctl/pkill
   (PROJECT.md §11 near-term item 4).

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
