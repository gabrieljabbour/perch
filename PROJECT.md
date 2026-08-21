# Perch — project context and AI handoff

> **Canonical continuation document.** Read this before changing Perch. It records
> the current product, implementation, decisions, invariants, local setup, and
> roadmap. `README.md` is the short operational guide. Older design documents are
> useful rationale, but when they disagree with this document or the current code,
> this document and the code win.

- **Last consolidated:** 2026-08-18
- **Known-good baseline before current working changes:** `3631506` (`document current project context`)
- **Repo:** `/Users/GabrielJabbour/Library/Mobile Documents/com~apple~CloudDocs/Desktop/codeProjects/perch`
- **Current branch at consolidation:** `feature/unified-native`
- **Platform:** native macOS app, AppKit window + SwiftUI content, SwiftPM
- **Supported agents:** Claude Code, Claude Desktop Cowork, Codex/ChatGPT desktop,
  and Amplifier

Before starting work, run `git status --short` and `git log -5 --oneline`. The
owner may have continued beyond the baseline above.

## 1. Product in one paragraph

Perch is a calm, bezel-integrated macOS session manager for people running many AI
coding sessions. One stable cube represents one conversation. At a glance the user
can tell which conversation is working, waiting for them, blocked, recently done,
or inactive; hover expands an aligned session overview; clicking opens detail in
the same surface; **Open Session** returns to the exact terminal; and **See all**
opens searchable recent and closed conversations that can be resumed. The long-term
vision is an AI-agent manager, but the current product is deliberately an organizer:
it observes, explains, and navigates without answering agents or making decisions.

The owner uses Claude Code, Codex, and Amplifier concurrently and wants Perch to
feel like a friendly part of the screen bezel, not another floating application.
The measure of success is that it stays visible and useful without becoming noisy.

## 2. Current interaction model

### Collapsed

- Perch is welded to the right screen edge.
- Each visible conversation has a 24 pt cube on a 30 pt pitch.
- Cubes retain stable spatial order while live and never sort by status. Pinning
  is the one thing that moves a cube: a pinned conversation floats to the top,
  the rest keep their relative order, and the aligned overview row follows the
  cube (owner decision 2026-08-19, reversing the M-APP-8 fix-round disposition).
- The agent mark identifies Claude Code, Codex, or Amplifier.
- The cube's color communicates state; urgent states also retain a glyph/label so
  color is never the only signal.
- Pinned conversations have a complete violet frame around the cube.
- The conversation whose terminal is FRONTMOST carries a 3 pt bar on the cube's
  inboard side — "you are here". Deliberately unlike hover (which strokes the
  cube's outline) and pinning (a frame around it). No marker means Perch cannot
  tell, never "no session": see §3.

### Expanded overview

- Hovering the island opens a transient overview. Clicking/pinning keeps it open.
- Rows are intentionally **one-to-one and vertically aligned with the cubes**.
  The row and its cube use the same session order and exact 30 pt pitch.
- Hovering either side highlights the matching row/cube pair.
- Header lenses show all, working, needs-you, or problems. A lens only dims
  unrelated sessions; it never filters, reorders, or removes them.
- Recently closed sessions may appear as compact rows when the active list is
  short. **See all** is always the full history entry point.
- Two surfaces are exceptions to hover ownership, both pinned so hover cannot
  dismiss them: the first-run greeting (`.welcome`, recallable from the rail's
  right-click menu via **How Perch works**) and **Settings** (`.settings`, opened
  from the same menu). Perch has no Dock icon and no menu bar item, so
  right-clicking the rail is the app's entire front door.

This replaced the earlier grouped overview. The grouped browser prototype remains
in the repository for comparison, but the owner approved the aligned model because
it makes cube identity obvious while preserving visible working status.

### Placement (2026-08-20)

Perch can be welded to the **right, left, top or bottom** edge — except the edge the
Dock is on. Sharing an edge with the Dock means both of them revealing on the same
cursor gesture and fighting for the same strip, so the Dock's edge is shown in the
picker but disabled, with the reason attached. `DockPresence` reads
`com.apple.dock orientation` (the only signal that works when the Dock auto-hides —
an auto-hidden Dock still takes the edge the moment the cursor arrives) and
cross-checks it against the `frame`/`visibleFrame` insets; if the two disagree, the
edge is treated as blocked. A hand-edited prefs file cannot bypass this:
`Prefs.setPlacement` refuses too, and `RailWindow` falls back silently if the Dock
moves onto Perch's edge later.

Two families, not four cases (`IslandEdge.isVertical`):

- **Vertical edges (right, left)** keep everything the right edge always had: the
  strip welded to the bezel, the surface revealed beside it, the leading corner
  pinned so growth is downward only.
- **Horizontal edges (top, bottom)** transpose it: the cubes run ALONG the edge and
  the surface hangs off it, cubes-on-the-edge with content underneath. The anchor is
  the CENTRE, not a corner, so the island grows symmetrically — a notch that grew out
  of one end would read as a bar sliding, not as a notch. On a notched display the
  top placement centres on the **notch** (`NotchGeometry`, derived from
  `safeAreaInsets` and the two auxiliary menu-bar areas — never a hard-coded width)
  so it reads as the notch itself expanding and contracting.

**Cube overflow.** A horizontal edge has a fraction of a vertical edge's room, so the
strip shows the cubes that fit and the rest become a `+N` pip that opens the roster.
Nothing is dropped — the expanded overview lists every session. The same mechanism
retires the old "collapsed rail clips past ~35 cubes" bug on vertical edges.

**Scoped invariant.** The one-to-one, same-pitch alignment between rows and cubes is
a VERTICAL-edge promise, and cannot be otherwise: a row of cubes and a column of rows
have no shared axis. On horizontal edges the ORDER is still identical and the
hover cross-highlight still pairs a row with its cube, but the pitch alignment does
not apply. Do not "fix" this by rotating the roster.

### Settings (2026-08-20)

Three preferences, each written through immediately with no Apply button — every
one of them changes something the user can see the instant they toggle it:

- **Where Perch lives.** The four edges, with the Dock's disabled (see Placement
  above).
- **Show the eyes.** Off hides the face, stops the eye model's three timers, and
  removes the face's row *and* its gap from the collapsed rail's height. A hidden
  view that still cost 15Hz and still reserved 22pt would be a worse bug than the
  feature.
- **Appearance: Solid or Glass.** Solid is the original near-black silhouette.
  Glass is a real `.ultraThinMaterial` plus a dark scrim — the material for the
  blur, the scrim so 10.5pt secondary text stays legible over a bright wallpaper.
  A translucent colour without the blur is unreadable over a photo.
- **Hide until I reach for it.** The island is invisible until the cursor reaches
  the edge; reveal is immediate, expansion waits `RailWindow.revealDwell` (0.35s)
  so brushing past the edge does not throw the roster open. **Attention overrides
  it**: a session waiting on the user, or any pinned surface, shows regardless.
  Hiding a debt is the one thing this app must never do.

Defaults are exactly the pre-v5 behaviour, and a pre-v5 prefs file migrates to
them, so nobody who never opens Settings sees any change.

### Detail and history

- Clicking a cube or row pins that session's detail inside the same bezel surface.
- Detail shows title, agent, path, truthful status, freshness, and summary.
- **Open Session** uses the existing `FocusEngine`; it always reports the outcome.
- Genuine approvals/questions also show Snooze and Dismiss.
- Titles can be renamed manually. They are session-specific, normalized, and may
  be up to 48 characters.
- Pinning applies to the exact conversation and keeps it at the top.
- **See all sessions** opens an attached searchable library, grouped by Pinned,
  Today, Yesterday, Previous 7 days, and Older.
- See All is deliberately taller than the hover overview. Each date section shows
  three recent rows first, then an explicit **See more / Show less** control; a
  search shows all matching results.
- Closed Claude Code, Codex, and Amplifier sessions can be resumed when their local
  transcript still exists.
- Codex sessions created by the native ChatGPT/Codex app reopen through its exact
  `codex://threads/<id>` route. Claude Desktop Cowork history is tracked from its
  local JSON/audit files; Claude exposes no exact local Cowork-session route, so
  Perch opens Claude Desktop and names the conversation the user should select.
- Ordinary Claude cloud chats are not scraped from Electron's private LevelDB.
  Add them only when Anthropic exposes a stable local/documented session interface.

### Friendly character

The approved native face is eyes only: subtle cursor tracking, idle saccades,
random blinks every roughly 2.6–6.5 seconds, sleep/wake, and a short happy-eye arc
when the attention queue clears. The owner rejected a mouth and noisier/misaligned
facial experiments. Preserve the current native `EyeModel`/`EyesView` as the visual
reference.

## 3. State semantics

`SessionPresentation.displayState(for:)` is the single product-facing translation
from ASE state to UI state. Do not reproduce this mapping in individual views.

| Appearance | Meaning | Current rule |
|---|---|---|
| vivid electric blue | working | fresh `working` event |
| dim blue | working, but stale | `working` without a recent heartbeat |
| yellow/amber | needs the user | approval or answer genuinely pending |
| vermillion | problem | blocked or failed |
| green | recently completed | `done` within the last 1 wall-clock hour |
| gray | ready/idle | idle, or completion older than 1 hour |
| purple | starting | spawned |
| dim gray | ended | closed/ended conversation |

Green is an acknowledgement, not a permanent identity. A new prompt returns the
session to blue. The one-hour window is intentionally simple wall-clock time for
v1; it can be tuned after real use. Do not switch to “screen-open time” without an
explicit product decision and a reliable activity source.

Input detection currently works as follows:

- **Claude Code:** official `PermissionRequest` plus pre/post-tool hooks.
- **Codex:** unmatched escalated-exec and `request_user_input` call IDs remain
  pending until their corresponding outputs arrive.
- **Amplifier:** question-tool state remains pending until a later steering/user
  answer signal, because auto mode can otherwise make yellow flash too briefly.
- Codex and Amplifier transcript activity emits 15-second working heartbeats so a
  genuinely active conversation does not immediately look stale.
- Amplifier keeps an incremental per-transcript lifecycle cache. Large tool/model
  records can exceed the 128 KiB tail window; they must retain the last truthful
  state rather than briefly returning no observation and being retired as ended.

When confidence is low, show a calm or stale state; never invent “needs you.”

Focused-terminal detection (2026-08-21) follows the same rule. `FocusPresence` asks
the frontmost terminal which tty its selected tab is showing — one Apple Event, only
for Apple Terminal and iTerm2, only when Automation is ALREADY granted
(`askUserIfNeeded: false`, so a passive marker can never raise a permission dialog),
refreshed on app activation and on hover-enter and never polled. The answer joins to
the `tty` in a session's handle. Two live sessions on one tty produce NO marker;
`cwd` is never a matching key; ended and non-local sessions are never marked. The
Accessibility API is deliberately not used — it returns a window title rather than an
identity, and its trust dies on every rebuild of an ad-hoc-signed binary.

## 4. Titles, summaries, and session age

Perch currently requires no API key and makes no network request for naming or
summarization.

Title priority is:

1. the user's manual session title;
2. the tool's own local metadata;
3. the best-scoring of the user's first six prompts (`TitleQuality`);
4. the project/folder fallback.

Step 3 was "the first non-empty prompt" until 2026-08-21, which put
`<local-command-caveat>Caveat: The messages below were…` and `GabrielJabbour` on the
owner's rail. It now scores candidates: harness scaffolding is removed (decided by
what SURVIVES stripping, so a message carrying both a `<system-reminder>` block and a
real sentence keeps the sentence); leading filler is TRIMMED rather than penalised;
mid-conversation replies ("yeah", "but", "actually") lose heavily because they
describe a correction rather than the session; the opening prompt carries a position
bonus so a later message must be clearly better to take the name; and pasted
machinery, bare paths/URLs, and titles that merely repeat the folder are rejected.
Changes here must be measured against real transcripts, not only unit tests — the
audit over the 60 most recent found three bugs the tests had missed. `$HOME` is
titled "Home folder", never the account name.

Local metadata sources:

- Claude: `sessions-index.json`, custom titles, summary/first prompt, then transcript.
- Codex: local `~/.codex/state_*.sqlite` thread name/title and preview metadata.
- Amplifier: local session name/description, then first prompt.
- Claude Desktop Cowork: `local-agent-mode-sessions` metadata and audit JSONL.

Summaries preserve the last meaningful task and remove lifecycle noise, Markdown,
terminal formatting, and conversational filler. They must not claim work the
transcript did not report. The deterministic approach was chosen specifically so
the future open-source app is useful without users supplying LLM credentials.

Visibility rules:

- Pinned sessions remain visible.
- Working, needs-you, blocked, and failed live sessions remain on the rail until
  their truthful state changes.
- Calm, unpinned live sessions age off the rail after 24 hours.
- Recently closed sessions remain discoverable in the expanded surface/library.
- The history library remembers local conversations independently of rail cleanup.
- Transcript-derived ASE timestamps use the transcript's activity time, never the
  time the watcher happened to restart. History scanning clamps old cached values
  back to transcript mtime to repair records written by older watcher versions.

## 5. Architecture and data flow

```text
Claude hooks ----------------------------+
Codex/Amplifier/Claude Desktop records --+--> ~/.agents/sessions/*.json --> SessionStore ---+
ase-wrap for other CLIs -------+                                           |       |
                                                                            |       v
local Claude/Codex/Amplifier/Desktop records --> SessionHistoryStore -------+--> UI
                                                                                    |
                                                                      Focus / Resume
```

The registry is the live source of truth. History enriches it and retains closed
conversation metadata, but must never override a newer live ASE record.

Key files:

- `spec/ASE.md` — wire contract for live Agent Session Events.
- `adapters/claude-code/ase-emit.sh` — high-fidelity Claude hook adapter.
- `adapters/universal/ase-watch` — Codex/Amplifier/Claude Desktop Cowork watcher.
- `shim/ase-wrap` — low-fidelity wrapper for another CLI.
- `app/Sources/Perch/AppDelegate.swift` — composes store, history, rail, focus,
  and resume behavior.
- `SessionStore.swift` — live ASE truth, stable slots, attention, retirement.
- `SessionHistoryStore.swift` — transcript scanning, remembered sessions, rail and
  overview eligibility, and resumability.
- `SessionPresentation.swift` — semantic status, title, path, and summary rules.
- `SessionOverviewPresentation.swift` — aligned rows and non-destructive lenses;
  it also retains older grouped-section helpers.
- `PerchInteractionCoordinator.swift` — collapsed, transient overview, pinned
  overview/detail/rename, library, and library-detail states.
- `RailWindow.swift` — AppKit panel geometry, hover polling, and top-level SwiftUI
  composition. This is the highest-risk UI file.
- `UnifiedOverviewView.swift`, `UnifiedDetailView.swift`, `SessionLibraryView.swift`
  — the attached native surfaces.
- `TileView.swift`, `AgentMarkView.swift` — cube state and agent identity.
- `Prefs.swift` — icons, manual aliases, and exact-session pins.
- `Focus.swift` — focus an existing terminal or exact native Codex app thread.
- `Resume.swift` — reopen saved CLI/native conversations with honest fallbacks.
- `prototype/` — disposable browser simulation with fake data only.

## 6. Geometry and performance invariants

Read `app/NOTES.md` and `docs/FEEDBACK-LOOP.md` before touching UI geometry.
The following rules came from real regressions:

1. The `NSPanel` owns geometry; SwiftUI fills it. Do not give the root hosted view
   an intrinsic frame that can resize the window.
2. The right edge stays flush with the bezel. The panel is static and the island
   animates inside its reserved slack; hover must never resize the panel itself.
3. The island is top-right anchored and currently expands left/down without clipping.
4. **Hover-owned height depends only on the fleet. Explicit surfaces are sized by
   their own measured content.** The hover overview's `panelHeight()` reads stable
   fleet/rail count and nothing else — not hover, status lens, queue count,
   selection, or a transient row — because the cursor holding that surface open is
   inside its own rect, and any other input closes a feedback loop (the 4Hz
   flicker). A surface the user CLICKED into — a session card, See All, the
   greeting — has no such loop, so its height comes from `SurfaceMeasure` rendering
   the real view at the real column width, and `IslandSurface.isExplicit` is the
   line between the two rules.

   This was one rule until 2026-08-20, and over-applying it is what shipped the
   sizing bugs: every explicit surface became a hand-tuned constant, and the
   session card borrowed `panelHeight(slotCount:)` — the OVERVIEW's height for the
   current fleet — so a 242pt card got 174pt of envelope next to one cube and lost
   its buttons. Do not re-generalise it to "height may never depend on content".

5. **No surface may exceed the screen; it scrolls instead.** `expandedHeight` is
   `min(preferredHeight, maxSurfaceHeight)`, and every surface is wrapped in
   `SurfaceScroll`. The island — not just the panel — must sit entirely inside
   `visibleFrame`. Clamping the window while letting the island hang out of it is
   what cropped 22-212pt off See All depending on the display.

6. **An explicit surface may rise above the collapsed anchor; hover may not.**
   `anchorTop` centres the collapsed rail, so downward-only growth can use barely
   half the screen — which is why 640pt of See All never fit on a laptop.
   `surfaceTop` lets a clicked surface rise by exactly its overflow, bounded by the
   top of the visible frame. The hover overview keeps the fixed anchor.
7. The hover zone is the union of collapsed geometry and the live panel frame, so
   expanding cannot move the surface out from under the cursor.
8. Use one coordinate space per calculation (`visibleFrame`; account for Cocoa's
   y-up coordinates).
9. Active slot identity and order remain stable. Gaps and cleanup must not cause
   live sessions to jump.
10. Overview rows and cubes share the exact order, and on VERTICAL edges the exact
    30 pt pitch. Horizontal edges keep the order and the cross-highlight only — a
    row of cubes and a column of rows share no axis.
11. Placement is a value, not a variant. Every rect comes from `IslandLayout` with an
    `edge`, and the silhouette is authored once for the right edge and transformed.
    A second hand-written path or a second layout formula per edge WILL drift, and
    the drift is invisible until somebody switches placement.
12. Hover is polled at 15 Hz. Do not replace it casually with SwiftUI `.onHover`.
13. Only `EyesView` observes `EyeModel`. Re-observing the 15 Hz eye model in
    `RailView` invalidates the whole scroll surface and makes scrolling rough.

Never “verify” a layout change only by reading the code. Run the geometry checks
and inspect the real app or demo.

## 7. Product invariants

- Truthful state is more important than a complete-looking state.
- Only genuine user input requests may interrupt visually.
- Stable spatial identity beats clever sorting.
- Urgent meaning is not conveyed by color alone.
- Motion is brief, bounded, reduced-motion aware, and quiet by default.
- No default sound, badges, or looping alarms.
- Opening/focusing/resuming never fails silently.
- Perch never rewrites tool transcripts or modifies conversation history.
- Session truth and UI navigation state stay separate.
- The current organizer mode never answers an agent or approves an action.

## 8. Build, install, and verify

Run commands from the repository root:

```bash
tools/perch-dev build       # Swift build in ~/Library/Caches/Perch/build
tools/perch-dev run         # build and restart only the native app
tools/perch-dev install     # build + reinstall hooks, watcher, and app
tools/perch-dev status      # installation and live registry summary
tools/perch-dev demo        # synthetic native UI
tools/perch-dev prototype   # browser prototype on 127.0.0.1:4173
tools/perch-dev check       # native build + deterministic geometry checks
```

After changing an adapter, use `tools/perch-dev install`, not only `run`, because
the running hook/watcher copies must be refreshed.

Focused checks:

```bash
swift test --package-path app --scratch-path "$HOME/Library/Caches/Perch/build"
/usr/bin/python3 -m unittest adapters/claude-code/test_ase_emit.py \
  adapters/universal/test_ase_watch.py
cd prototype && npm run build
git diff --check
```

At the last full verification (2026-08-21, checker rebuild):

- 66 native Swift tests passed;
- 21 adapter tests passed;
- 176 UI checks: 168 passed, 0 failed, 8 skipped, in 28s;
- all four surfaces were photographed on the real app (2026-08-20).

`perch-check`'s total is a CONSTANT — every check either reports a verdict or
reports an explicit SKIP with the reason it could not run. If the total moves,
the suite changed, not the weather. The 8 skips above are the click checks
(console locked) and `no-clip` on the three edges the app's own overflow maths
does not describe; a SKIP is a hole in coverage, never a pass. Use `--only
<substring>` to run one scenario while iterating, and remember a filtered
total is not comparable with a full one.

Use `tools/perch-bezel` when the visual edge weld, clipping, or animation path
changes. Add a regression check for every geometry bug fixed.

**Photographing an edge the Dock owns.** `PERCH_FORCE_EDGE=right|left|top|bottom`
bypasses the Dock rule for verification only. Without it, this machine's left-hand
Dock means the left placement can never be photographed here — and an edge nobody
looks at is an edge that rots. `perch-check` uses it for all four `edge-*` scenarios.

**Photographing a click-only surface.** `PERCH_SURFACE=card|seeall` (honoured only
alongside `PERCH_SCENARIO`) opens that surface at launch, the same way
`PERCH_WELCOME=show` does for the greeting. This exists because synthetic
`CGEventPost` clicks are silently dropped unless the driving process holds
Accessibility trust, while `CGWarpMouseCursorPosition` needs no trust — so hover
was always verifiable and the two click-only surfaces never were. Both of them
shipped mis-sized. If a surface cannot be reached by a script, add a knob rather
than trusting the arithmetic.

## 9. Runtime locations and machine-specific notes

- Build scratch: `~/Library/Caches/Perch/build`
- Live registry: `~/.agents/sessions/*.json`
- Adapter/app logs: `~/.agents/logs/`
- Installed runtime helpers: `~/.agents/bin/`
- Preferences: `~/Library/Application Support/Perch/prefs.json`
- History cache: `~/Library/Application Support/Perch/history.json`
- Claude hook configuration: `~/.claude/settings.json`
- On this Mac, migrated ownership makes `~/Library/LaunchAgents` unreliable.
  Installers therefore may use `~/.agents/launchagents`; after login/restart,
  rerun `tools/perch-dev install` until ownership is repaired.
- The repo is iCloud-synced. Do not put Swift build artifacts inside it.
- The app is currently unsigned/unpackaged and runs as an accessory app with no
  Dock icon or in-app Quit command.

## 10. Prototype versus native

The browser prototype is a decision tool, not production code. It contains fake
sessions and experiments that may not belong in the app. Current prototype-only
ideas include:

- right/left/top/bottom placement controls;
- optional urgency arm/flag, off by default;
- playful relocation animation using curved black arms and legs;
- grouped-versus-aligned comparison controls;
- decorative status animation experiments.

The native app is the real product and uses live ASE/history data. New visual
behavior should normally be approved in the prototype, then implemented through
native presentation seams without copying prototype state logic into `SessionStore`.

There is also an unmerged character-motion spike in a separate worktree:

- worktree: `/private/tmp/perch-character-motion`
- branch: `experiment/character-motion`
- commit: `6909abd` (`experiment with curved character motion`)

It explores descending the bezel, walking across the bottom, and climbing the
opposite side with curved, thick black limbs. It passed its prototype build, but
the owner explicitly considers this lower priority and it is **not approved for
native implementation**.

## 11. Remaining roadmap

### Near term

1. Live-test and tune the newly aligned overview/status lenses with real fleets.
   Also still open: the SUMMARY line (each row's second line) is still whatever the
   emitter reported, only cleaned. Improving it means changing what the adapters
   report — "the last thing the model said" is often not "what this session is
   doing" — which is an adapter change with its own verification story.
2. Tune the one-hour green completion window only after observing real use.
3. Improve terminal focus coverage for iTerm2/tmux and exact native-app chats.
   (The reverse direction — highlighting the cube whose terminal is frontmost —
   landed 2026-08-21 for Apple Terminal and iTerm2; see §3. tmux panes and WezTerm
   remain unmatched, and both are plain fork-based queries when wanted.)
4. Quit surface and notification-invasiveness controls. (Preferences landed
   2026-08-20: the in-rail `.settings` surface with eyes, appearance and
   hide-until-hovered. Quit is still missing — the app can only be stopped with
   `launchctl`/`pkill`.)
5. Package, sign, and notarize the app. (Onboarding landed 2026-08-20: README
   install flow plus the one-shot in-rail greeting, recallable via right-click →
   **How Perch works**.)

### Approved direction, not yet native

1. ~~Placement presets: right, left, top near the notch, and bottom.~~ **Landed
   2026-08-20** — see §2 Placement. Still owed: the eyeball pass on the top and
   bottom edges (queued on an unlock watcher; the analytic layer is green).
2. Multi-monitor placement persistence/follow-active-display policy.
3. Optional playful urgency gesture (arm/flag), disabled by default and bounded.

Placement is a geometry refactor, not a cosmetic switch: `RailWindow`, silhouette
weld side, expansion direction, hover geometry, and verification all assume the
right edge today.

### Later / exploratory

- Rich “since you looked” resumption notes.
- Conflict radar when multiple agents converge on the same files.
- Local-only usage/accuracy instrumentation.
- A fuller agent-manager mode that can coordinate work. This is a distinct,
  explicit future mode; organizer behavior remains the safe default.
- Character travel between screen edges after the basic placement system is solid.

Avoid adding an LLM dependency merely for names or summaries. An optional local or
user-configured enhancement can be explored later, but the zero-key deterministic
path must remain first-class for open-source users.

## 12. Continuation checklist

Before editing:

1. Read this file, `README.md`, and the files directly involved.
2. For UI work, read `docs/FEEDBACK-LOOP.md` and the geometry section of
   `app/NOTES.md` in full.
3. Check `git status`; preserve unrelated user/agent changes.
4. Decide whether the behavior is already approved natively or belongs in the
   prototype first.

Before handing off:

1. Run proportionate unit/adapter tests and `tools/perch-dev check` for native UI.
2. Run `git diff --check`.
3. If adapters changed, reinstall them; if native code changed, restart the app.
4. Update this document when a decision, architecture boundary, state rule,
   runtime location, or roadmap item materially changes.

## 13. Historical references

- `docs/PROTOTYPE-TO-NATIVE.md` — the workflow that produced the unified surface.
- `docs/DESIGN-EXPANDED.md` — older expanded-state reasoning and rejected options.
- `app/DESIGN-V2.md` — motion/personality rationale.
- `app/NOTES.md` — detailed implementation traps and geometry history.
- `BACKLOG.md` — older backlog; useful for provenance, but several items are now
  completed or superseded. Use §11 above for the current roadmap.
- `git log --oneline` — authoritative implementation sequence.

The strongest original rationale still applies: many parallel agents turn the
human into the bottleneck; a calm exception-oriented awareness layer reduces
context switching better than another terminal multiplexer or kanban board.
