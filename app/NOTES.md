# Perch v1+v2 — build & run

## Run it
```bash
cd app
swift build
PERCH_DEMO=1 ./.build/debug/Perch     # synthetic sessions, hands-free UI check
./.build/debug/Perch                  # real mode: watches ~/.agents/sessions/
```
No Dock icon (accessory app). A 36px rail docks to the right screen edge on every Space.

## Tile key
blue bolt = working · gray moon = idle · amber ? (pulses once) = needs you ·
red hand = blocked · green ✓ (+dot) = done · red ✗ (flashes once) = failed ·
purple sparkle = spawned · 50% dimmed = ended (fades to a gap after 10s) ·
45% dimmed working = stale (>90s without an event — don't fully trust it)

## Unified surface
- Hovering Perch shows the grouped session overview inside the notch.
- Click a cube or overview row to pin that session's detail; leaving the notch no
  longer collapses it while you move to an action.
- **Open session** focuses the real terminal via `Focus.swift` (see Phase 1 below).
- **Snooze 15m** / **Dismiss** act on a waiting session inside the same surface.
- **Rename** stores a one-word alias keyed by cwd/project/agent, never session id.
- Presentation fallbacks live in `SessionPresentation.swift`; they never invent
  state that ASE did not report. Inspecting a cube never changes applications.

## Hook up real agents
```bash
bash ../adapters/claude-code/install.sh     # Claude Code hooks -> ASE events
bash ../adapters/universal/install.sh       # amplifier + codex, via transcripts
../shim/ase-wrap --project demo -- sleep 3  # ANY CLI agent, registry-only
```
Three sensing strategies, in descending fidelity: **hooks** (Claude Code — the
only source of true `needs_input`), **transcript tailing** (`ase-watch`: any
harness that writes a session log; sees turns start/stop, not permission
prompts), **wrapping** (`ase-wrap`: any command at all; sees start/exit only).
They coexist — `ase-watch` never overwrites a registry file another emitter
owns, and skips Claude Code by default.

## Deterministic summaries

Perch does not use an LLM for session summaries. Emitters preserve the last
meaningful task instead of overwriting it with lifecycle noise such as “turn
complete,” and the native presentation layer removes Markdown paths, terminal
formatting, conversational acknowledgments, and trailing explanation. Generic
or empty input falls back to the truthful session state; it never invents work.

Adapter fixtures live beside each emitter:

```bash
/usr/bin/python3 -m unittest adapters/claude-code/test_ase_emit.py \
  adapters/universal/test_ase_watch.py
```

```bash
../adapters/universal/ase-watch --list                  # what's supported
../adapters/universal/ase-watch --once --dry-run -v     # what it WOULD report
```

## Reading order
`SessionStore.swift` (state engine + demo driver) → `RailWindow.swift` (rail chrome) →
`UnifiedOverviewView.swift` / `UnifiedDetailView.swift` (one surface) →
`TileView.swift` (24px tiles) → `AppDelegate.swift` (wiring).

## v2 (built Aug 6)
- Needs-type split: confirm (amber ✓-circle) vs question (deep-amber ?) via
  `attention.kind` (registry files without `kind` decode as confirm).
- blocked/failed are vermillion (~#E2603C); plain red is freed up; waiting
  escalation owns the warm ramp: tile arc fills 2→10min, island rim glows
  amber at 10min+, rim breathes 1×/60s at 30min+ (ceiling, never red).
- Eyes: blink (2.6–6.5s), idle saccades (never toward the wallpaper), pupil
  cursor-tracking within ~400px, dilation while anything is queued, sleep
  after 5min all-quiet, instant wake on any state change.
- Lean: SUPERSEDED — the capsule cannot rotate while welded to the bezel without
  clipping, so the head of the queue leans 2pt out of the wall instead.
- Hover expansion — SUPERSEDED by docs/DESIGN-EXPANDED.md (36→296pt, the tile
  column stays pinned, the quiet roster is gone, a 2-line keel replaces the
  footer). Cards still hide while expanded; 250ms collapse grace.
- Queue-clear celebration: happy-arc eyes + 1.08 vertical stretch, ≤900ms,
  once per drain, `PERCH_FESTIVITY=off` kills it.
- Island-wide motion budget: max one emphasis pulse per 2s (in SessionStore).

## Geometry invariants — READ BEFORE TOUCHING RailWindow

Three "root cause" rewrites of island sizing shipped three different bugs. The
reason wasn't the math; it was that layout can't be verified by reading code.
**Run it and look** (`PERCH_DEBUG=1` prints every hover flip and every
relayout's want-vs-got frame), and hold these invariants:

1. **The panel owns geometry; the view fills it.** `RailWindow.panelHeight` is
   the only sizing authority. RailView must NOT declare an intrinsic
   `.frame(width:height:)` — when it did, NSHostingView pushed that size onto
   the window anchored at the existing origin, so expanding grew the island
   224pt *rightward off the screen edge* and left it clipped there.
   `host.sizingOptions = []` enforces this.
2. **@Published fires on willSet.** A sink that reads the property back gets the
   PRE-change value. `relayout()` read `islandExpanded == false` while
   expanding, computed a collapsed frame, and no-oped. Both store subscriptions
   therefore `.receive(on: RunLoop.main)`. Removing that hop silently returns
   the island to a 36pt window drawing 260pt of content.
3. **Expansion never shrinks the island** (`panelHeight` clamps to
   `collapsedHeight`). Signal rows are denser than one tile per agent, so from
   3 agents up the raw expanded height is *shorter* than collapsed — and with
   the top edge pinned those pixels vanished from under the cursor that caused
   the expansion, un-hovering it: expand→collapse→expand at ~4Hz. That was
   "it jumps to the middle of the screen".
4. **The hover zone must not depend on the expansion state it controls.**
   `hoverZone` is the union of the collapsed rect and the live panel frame, so
   it only ever grows. Deriving it from `panel.frame` alone is the same
   feedback loop as (3).
5. **One coordinate space per calculation.** `visibleFrame` for both axes
   (mixing it with `frame.maxX` puts the island under a right-edge Dock), and
   remember `NSEvent.mouseLocation` is Cocoa (y-up) while `CGDisplayBounds` is
   y-down.

### Where each invariant is actually enforced

The five above are not all the same kind of claim, and treating them as one kind
is what made *all* geometry work feel expensive — `tools/perch-check` boots the
real app and enumerates real displays, so nothing could be checked on a locked
console, on a contributor's machine, or in CI.

- **1, 3, 4 are arithmetic.** They live in `IslandLayout` / `IslandMetrics`
  (`Geometry.swift`) and are asserted in `IslandLayoutTests` against synthetic
  screens — four display shapes x 0...40 slots, headless, in milliseconds. Both
  historical bugs are covered by mutation: delete the `minGrow` floor and
  `testExpansionNeverShrinksTheIsland` fails; derive the hover zone from the
  current state alone and `testHoverZoneOnlyEverGrows` fails.
- **2 and 5 are framework traps, not rules.** `@Published` firing on willSet and
  the Cocoa/CoreGraphics y-flip are facts about AppKit; a doc bullet is the
  weakest possible enforcement. They stay in `RailWindow`, at the subscription
  and the coordinate conversion, where the code has to touch them.
- **Only the optical tier genuinely needs pixels** — bezel adhesion, BUG-VIS-1,
  tilt. That is what still requires a human at an unlocked screen, and it is a
  much smaller surface than "all geometry".

`IslandLayoutTests.testMatchesPreRefactorGeometry` pins six configurations to
values computed from the original inline formulas (commit `fb853df`). It exists
so the extraction can be proven behaviour-preserving; do not "fix" those numbers
if they start failing, find out what changed.

Note the phrasing of 1 and 3 is about *mechanism* (top edge pinned, growth
downward) and both mechanisms are scheduled to change: BACKLOG 1.1 turns the top
pin into a centre pin, and placement presets kill the right-edge assumption. What
must survive both is the *content*: the island stays welded to its edge, the
hover zone never shrinks, and expansion never removes pixels from under the
cursor that caused it. `testTopRightCornerIsIdenticalInBothStates` is the test to
update deliberately when that day comes, rather than to discover broken.

## Click a tile, land in that terminal (Phase 1)

`handle` (ASE v1.1, optional) says where a session physically lives. The Claude Code
hook and `ase-wrap` derive it; `ase-watch` derives one only when it can match a
unique live process and TTY. `Focus.swift` is the only place Perch steals focus,
after the user presses **Open Session**:

    exact handle -> tty scan -> raise the owning app -> copy cwd to the clipboard

Never a silent no-op: every rung reports what it did in the keel for 4s, including
"I only copied the path". The first AppleScript triggers a macOS **Automation**
prompt; error -1743 is caught and rendered as the Settings path to fix it.

`handle.pid` also gives the only honest liveness signal. Sessions retire on a
schedule now, which is what stopped the rail accumulating 17 dead tiles for two open
terminals:

| trigger | delay |
|---|---|
| `kill(pid, 0)` says the process is gone | immediate |
| no events, `needs_input`/`blocked` | 6h (dropping a real ask is the worse error) |
| no events, anything else | 20min |
| after ending: dim | 10s |
| then a gap | 120s, then the slot is removed |
| the registry file itself | deleted at 10min (spec §6 allows the consumer to) |

**Retirement must be keyed to the event `ts`, not the session id.** Three separate
resurrection loops came from getting this wrong: nilling a tile while its registry
file still existed (the next scan repopulated it), re-synthesising an ending for a
dead-pid file every tick (which reset the fade timer forever), and the
disappeared-file branch re-ending an already-retired session under a different
summary. `endedAt` is also set once and never reset — the first ending owns the clock.

Two host/process gotchas that silently disabled the whole liveness path:
`$PPID` is not exported to a child process (use `os.getppid()`), macOS `ps -o tty=`
prints `s004` for `/dev/ttys004`, and `ProcessInfo.hostName` differs from `hostname`
in case and domain — so compare short names case-insensitively.

## Per-session icons (Phase 2)

Right-click (or ⌃-click) any tile or signal row → a real `NSMenu`: pick an SF Symbol
or an emoji, clear it, and triage a waiting session. That menu is the home for every
future per-session setting — there is no settings window and no Dock icon, and
right-click cannot fire by accident while hovering.

- **Keyed by `cwd`, then project, then agent — never the session id.** Session uuids
  are per-run, so an icon keyed to one would evaporate the next time you start that
  agent, which is the opposite of what an icon is for.
- **`Prefs.swift`** → `~/Library/Application Support/Perch/prefs.json`, tmp+rename,
  fail-open. `PERCH_PREFS` redirects it, so checks never touch real preferences.
- **A custom icon never overrides a state that needs you.** It replaces the glyph only
  for `working`/`idle`/`done`/`spawned`/`ended`; for `needs_input`/`blocked`/`failed`
  the state glyph wins and the icon demotes to an 8pt corner pip. Otherwise
  DESIGN-V2's "colour never carries meaning alone, glyph + hue pair" breaks at exactly
  the moment it matters.
- **Never auto-assign** an icon guessed from a project name: that is Perch deciding,
  and a wrong guess is worse than a blank tile.
- The menu must be an `NSMenu`, not SwiftUI's `.contextMenu`: an open menu swallows
  mouse-moved events while hover keeps polling at 15Hz, so the island would collapse
  out from under its own menu. `NSMenuDelegate` gives the open/close callbacks that
  drive `store.islandPinned`; SwiftUI's context menu gives no such signal.
  `perch-check`'s `no-pin` fails if a pin ever sticks.
- **The menu is presented by the PANEL, not by a view**, and its target is resolved
  with `slotUnderCursor` — the same geometry that drives hover. The first attempt put
  a transparent `NSView` over every tile, which had to return nil from `hitTest` so
  left-clicks and hover could still reach the SwiftUI content underneath. A view
  invisible to hit-testing never receives the right-click either, so nothing happened
  at all. If you ever need a click that SwiftUI does not handle, take it at the window
  (`IslandPanel.onEvent`): unconsumed mouse events bubble there.

## Known limits (next up, in order)
1. Focus is untested against iTerm2/tmux on this machine (Apple Terminal only so
   far), and the first attempt needs the macOS Automation permission.
2. Stale detection only for `working` (idle has no freshness window).
3. Emoji choice is a curated set, not free text: an accessory app cannot pop a
   focused text field without activating itself and stealing focus.
4. No quit affordance — kill the process (`pkill Perch`) for now.
