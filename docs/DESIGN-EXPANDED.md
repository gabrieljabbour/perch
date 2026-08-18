# Expanded-state design (v3)

Designed 2026-08-07 and substantially implemented in `RailWindow.swift`,
`Focus.swift`, `Prefs.swift`, and `IconMenu.swift`. This remains the rationale
behind the current layout. Read `docs/FEEDBACK-LOOP.md` and `app/NOTES.md` → "Geometry
invariants" before starting.

## Decision 1 — pin the tile column; open rows to its left

Today expanding *hides* the tile stack and substitutes `QuietRosterView` chips.
That is the real violation of position discipline: `Slot` position is identity, and
the roster is a second, position-free representation of the same sessions — so
hovering actively teaches the user that position doesn't matter.

So: the 36pt eye+tile strip stays welded to the bezel in **both** states, and signal
rows open to its left. `expandedWidth` 260 → **296** (36 strip + 8 gutter). Rows
lose 6pt of text width; the two-line ask is unaffected.

Four consequences, all good:

1. **`QuietRosterView` is deleted**, and with it the `quietCount:` parameter of
   `panelHeight()`. The sizing authority gets simpler, not richer.
2. Eyes and tiles no longer differ between states, so they can be **hoisted out of
   both crossfaded subtrees** into the container as single instances. That is the
   preferred fix for the eye-snap bug (BACKLOG 1.2), obtained for free.
3. `grow-only` becomes structural: expanded height is `max(…, tileColumnHeight)` by
   construction rather than by clamp.
4. Cross-highlight becomes possible — a row can *point at* its tile, teaching
   position→identity instead of undermining it.

**The distinction to write into the code comments:** tiles are a **map** and never
reorder; signal rows are a **queue** and may be priority-ordered
(`SessionStore.attentionQueue` already sorts high-first). The map keeps the display
honest; the queue answers "what next". Hiding the map left only the sorted queue on
screen, which is why the current behaviour was the violation.

## The layout

### A — 1 waiting (n=1), island 296 × 132.5 (collapsed 66)

```
┌──────────────────────────────────╮
│                          ◉  ◉    │  eyes: ONE instance, top-trailing
│                                  │
│  ▣ tax-bot            8m    ▓▓   │  row 46pt; ▓▓ = the pinned tile,
│    Approve git push to main?      │  same session, same baseline
│                                  │
│  ────────────────────────────     │  hairline
│  claude-code · ~/dev/tax-bot      │  ← keel line 1   (32pt, always present)
│  waiting 8m · high · confirm ↗    │  ← keel line 2
╰──────────────────────────────────┘
```

### B — 3 waiting + 4 quiet (n=7), island 296 × 284 (collapsed 246)

```
┌──────────────────────────────────╮
│                          ◉  ◉    │
│  ▣ perch-app         22m    ▓▓ ◄─┼─ hovered row's tile: 2pt nudge + 1pt ring
│    Approve schema migration on…   │
│  ▣ tax-bot            8m    ▓▓   │
│    Permission: edit package.json  │
│  ▣ aunt-site         <1m    ▓▓   │
│    Which staging bucket?          │
│                             ▓▓   │  quiet sessions keep their slots:
│                             ▓▓   │  no row, still hoverable, keel shows detail
│                             ░░   │  ended: gap preserved, never compacted
│                             ▓▓   │
│  ────────────────────────────     │
│  claude-code · ~/dev/perch-app    │
│  waiting 22m · high · confirm     │
╰──────────────────────────────────┘
```

### C — 12 agents, 2 waiting, island 296 × 434 (collapsed 396)

Rows say what needs you (≤5, then `"N more waiting"`); the column says where
everyone is. Nothing averages, nothing compacts.

### D — nothing waiting (n=4), island 296 × 194 (collapsed 156)

```
│        nothing needs you    ▓▓   │
│  ────────────────────────────     │
│  4 agents · none waiting          │  keel default = today's footer text
```

## Decision 2 — hover a row → depth in the "keel"

The footer becomes a fixed 2-line **keel**: fleet summary by default, hovered
session's detail while a row *or* a tile is hovered. Same pixels, reinterpreted —
no popover, no tooltip, no growing row, no new panel. Its height is constant, so
**no geometry can depend on which row is hovered.**

Honest to show (ASE carries it): `agent`, `cwd`, `project`,
`attention.priority`, `attention.kind`, `attention.expires`, `artifact`, `parent`,
elapsed-since-`ts`.

- line 1 `agent · cwd` (tilde-abbreviated, head-truncated so the leaf survives)
- line 2 `waiting 8m · high · confirm` + `↗` if `artifact != nil` + `↳ <parent project>` if `parent` resolves to a live slot
- non-signal states: `working 40s · stale` / `done · ↗ PR #412` / `ended`

Deliberately **not** added: last tool call, tokens/cost, git branch — they turn the
organiser into a monitor and require emitters to stream detail. And "running 12m" is
a truthful-state trap: Perch only knows when it first saw the file. Show
`spawned 12m ago` only if the `spawned` event's `ts` was actually observed;
otherwise omit. Never approximate.

**Cross-highlight** (the load-bearing half): hovering a row nudges its tile 2pt out
of the wall (reusing the lean's existing 2pt vocabulary, which cannot clip) and
rings it; hovering a tile highlights its row at 6% white. Quiet sessions have no
row, so tile-hover is how they are inspected — that is what replaces the roster.

**Cards stay separate.** The card is the *unsolicited exception* surface carrying
destructive verbs; the expanded island is a *solicited browse* surface. Absorbing
Snooze/Dismiss into rows would put destructive buttons on a cursor-transient,
spring-animated surface at 46pt pitch, and cards must keep working while the island
is collapsed — their whole purpose.

> **expanded island = read. card = act. click = go.**

## Decision 3 — click a square → focus that real terminal

### ASE v1.1: an optional `handle`

Document version → v1.1; wire `v` stays `1`. Additive optional fields do not
warrant a bump — instead the spec now says **consumers MUST ignore unknown
fields**, so v1.1 is invisible to a v1.0 consumer.

```jsonc
"handle": {
  "kind": "iterm2|apple-terminal|tmux|vscode|wezterm|kitty|tty",
  "id":   "<opaque, kind-specific>",
  "tty":  "<device path|null>",
  "pid":  0,
  "host": "<hostname>",
  "confidence": "reported|derived"
}
```

- **iterm2** the session GUID from `$ITERM_SESSION_ID` (survives tab drags, unlike a
  window index) · **apple-terminal** `$TERM_SESSION_ID` · **tmux**
  `<socket>:<session>:<window>.<pane>` · **wezterm** `$WEZTERM_PANE` · **kitty**
  `$KITTY_WINDOW_ID` · **vscode** the workspace path — *raises the window, cannot
  select the terminal panel* · **tty** no id.
- `tty` is first-class because Apple Terminal exposes `tty` per tab but no session
  id, so it is the only key that works there — and the universal last rung.
- `host`: handles are machine-local. A consumer MUST NOT attempt focus when `host`
  differs — ssh/remote agents are not focusable.
- Omit the whole object when unknown. **An absent handle is the normal case, and
  inventing one is worse than having none.**

### Who can populate it

| Emitter | How | Confidence |
|---|---|---|
| `adapters/claude-code/ase-emit.sh` | the hook inherits the terminal's env, so `$ITERM_SESSION_ID`/`$TMUX_PANE`/etc. are readable *in the hook*; tty+pid by walking `ps -o ppid=,tty=` up from `$PPID`. Re-derived per event, so it self-heals. Omit if no tty and no env marker. | `reported` |
| `shim/ase-wrap` | best case — it *is* the terminal's child | `reported` |
| `adapters/universal/ase-watch` | **cannot know; emits nothing by default.** It is a LaunchAgent reading transcripts with no relationship to any terminal. Opt-in `--derive-handles` may match a process by cwd via `lsof` and emit `kind:"tty"` **only on a unique match**; ambiguity → omit. | `derived` |

Not knowable in any strategy: which tab for a bare tty; whether an iTerm GUID still
exists (must be probed); anything under a tmux server with no attached client;
anything on another machine.

### Focus ladder — never a silent no-op

New `app/Sources/Perch/Focus.swift`, `FocusEngine.focus(handle:cwd:) -> FocusResult`
(`focused` / `degraded` / `unavailable`). AppleScript via `NSAppleScript`, shell via
`Process`, no third-party deps.

1. exact handle (iTerm2 GUID match → select window/tab/session + activate; Terminal
   by `tty of tab`; tmux `switch-client` **then** recurse on the attached client's
   tty to raise its terminal; VS Code `open "vscode://file/<cwd>"` → reports
   `degraded`)
2. tty scan across known terminals
3. `NSRunningApplication` for `handle.pid`'s owning GUI app
4. **copy `cwd` to the pasteboard and say so**

Never `tmux attach`, never spawn — spawning is deciding (PROJECT.md §6). Results and
degradations surface in keel line 2 for 4s. Two consecutive failures mark the handle
stale (`Slot.focusFailures`) and later attempts start at rung 2. TCC: the first
AppleScript triggers an Automation prompt; error `-1743` must be caught and rendered
as `allow Perch to control iTerm2 → System Settings ▸ Privacy ▸ Automation`.

`FocusEngine` is the **one** place Perch may steal focus — because the user clicked.
`CardPanelController.openTapped` calls it too; the `print` stub dies.

## Decision 4 — per-session icons

- **Key: `cwd`, then `project`, then `agent`.** Never `session` — uuids are per-run,
  so icons would evaporate on restart.
- **Store:** new `Prefs.swift`, `~/Library/Application Support/Perch/prefs.json`,
  atomic tmp+rename (same discipline as the registry). SF Symbols and emoji;
  `symbol` wins.
- **The grammar rule (important):** a custom icon replaces the glyph only for
  `working`/`idle`/`done`/`spawned`/`ended`. For `needs_input`/`blocked`/`failed`
  the **state glyph always wins** and the custom icon demotes to an 8pt bottom-left
  pip — otherwise DESIGN-V2's "colour never carries meaning alone" breaks at exactly
  the moment it matters.
- **Picker: right-click / ⌃-click a tile or row → real `NSMenu`.** No settings
  window, no Dock icon, standard gesture, impossible to trigger by hovering. A
  6-wide grid of curated SF Symbols, `Emoji…`, `Clear icon`, plus `Snooze 15m` /
  `Dismiss` as a free win. This menu is the home for all future per-session settings.
- **Never auto-assign** an icon guessed from a project name — that is Perch deciding,
  and a wrong guess is worse than a blank tile. No prefs file → rendering is
  byte-identical to today.

## Interaction model

| Action | Island | Keel | Tiles | CardPanel |
|---|---|---|---|---|
| hover island | expands | fleet summary | do not move | suppressed |
| hover row | no geometry change | that session | its tile nudges + rings | suppressed |
| hover tile | no geometry change | that session | that tile rings | suppressed |
| click row or tile | 600ms `focusLatch`, then collapses | result, or degradation for 4s | — | unsuppressed on collapse |
| ⌃/right-click | **pinned** open while the menu is up | frozen on that session | that tile rings | suppressed |
| leave | 250ms grace → collapse | — | — | unsuppressed, queue restored |

`islandPinned` must be OR'd into `pollHover`'s expand condition: menus swallow
mouse-moved events, so the 15Hz poll would otherwise collapse the island out from
under its own menu.

Removed: tap-tile→read-only spotlight card. The keel does that better, and one
gesture must have one meaning. `showSpotlight` survives only for the card panel's
own "← All waiting (N)" navigation.

## Height arithmetic — still one authority

`panelHeight(slotCount:signalCount:expanded:)` — **`quietCount:` removed.** New
constants: `expandedWidth 296`, `railStripW 36`, `railGutter 8`, `keelH 32`,
`minGrow = sectionGap + keelH = 38`.

```
collapsed(n) = 36 + 30n

expanded = 42                                          padV*2 + eyeH + eyeGap
         + rows        (nSig ? nSig*46 + (nSig-1)*6 : 46)
         + extras      (nSig>5 ? 6 + 18 : 0)
         + 6 + 0.5 + 6 + 32                            hairline + keel, always
expanded = max(expanded, 42 + tileColumnH)             tiles live in here now
return     max(expanded, collapsed(n) + 38)            grow-down guarantee
```

Worked: **A** n=1,sig=1 → 132.5 (grows 66.5) · **B** n=7,sig=3 → 284 (grows 38) ·
**C** n=12,sig=2 → 434 (grows 38) · **D** n=4,sig=0 → 194 (grows 38).

**From ~6 agents up the collapsed floor governs and growth is exactly `minGrow`.**
Nothing in this function may read `hoveredSlotID` — asserted, not trusted.

## Implementation order

Chunked so each chunk is shippable and verifiable on its own.

**Chunk 1 — layout (steps 1-5).** 1) Hoist eyes + tile column into the container —
**do this first**: two simultaneous `TileView`s per slot both run
`.onChange(of: emphasisNeedsInput, initial: true)` and race on `consumeEmphasis`, so
the invisible copy can eat the pulse. 2) Widen to 296, re-sum `panelHeight`, drop
`quietCount` at all four call sites, delete `QuietRosterView`. 3) `KeelView`
(fleet + detail modes). 4) `hoveredSlotID` on `SessionStore` (UI-only, like
`islandExpanded`; **absent from `panelHeight`'s signature by construction**), written
by `.onHover` on rows and tiles, cleared by a `pollHover` watchdog because SwiftUI
tracking areas go stale. 5) Cross-highlight.

**Chunk 2 — navigation (steps 6-8).** `Handle` in `Models.swift` with a fail-open
decoder (a bad handle is no handle), the `spec/ASE.md` v1.1 diff, emitter derivation,
then `Focus.swift` + the ladder + TCC handling + `focusLatch`.

**Chunk 3 — identity (steps 9-10).** `Prefs.swift`, icon precedence, the `NSMenu`
picker, `islandPinned`.

## New checks

Two new scenarios: `many-waiting` (case B) and `quiet-fleet` (case D — `all-quiet`
has no `ended` gap).

| Check | Asserts | Remembers |
|---|---|---|
| `tiles-present-exp` | probe gains `tileColumn` rect; identical collapsed vs expanded | Decision 1's whole promise: the anchor cannot move |
| `hover-row-static` | warp across ≥3 row bands: `hoveredSlotID` changes ≥2×, island rect set size == 1 | detail must never resize the island (the 4Hz class) |
| `hover-clears` | after warping away, last record has `hoveredSlotID == null` | a latched highlight is a lie |
| `grow-down` | raise threshold 23.5 → 37.5 | expansion grows into real content |
| `no-pin` | `pinned == false` throughout a normal run | a stuck menu pin = permanently open island |
| `latch-expires` | `latchUntil` in the past by the final record | a stuck latch = island that never re-expands |
| `icon-noop` | with no prefs file, island rects match baseline | prefs must never influence layout |
| optical `strip-constant` | strobe the transition, sample the trailing 36pt column, ink variance ≈ 0 | the pinned column must not flicker or slide mid-animation |
| optical `eye-glide` | eye-row centroid moves monotonically across the transition | the eye-snap bug (BACKLOG 1.2) |

## Rejected

Keep tiles hidden / keep the roster (the current bug) · grow the island or row on
hover (violates `static-panel`; the 4Hz mechanism) · triage verbs in rows
(destructive buttons on a transient surface) · `NSPopover` for detail (a literal
second surface, and popovers activate the app) · sort tiles by urgency (forbidden) ·
reorder rows into slot order (*open question, leaning keep priority order*) · bump
ASE to `v:2` · key icons by session uuid · iTerm2's Python API · `tmux attach` when
no client is attached · auto-assigned icons · adding `last_tool_call` to ASE.

## Risks, ranked

1. **`hoveredSlotID` leaking into geometry.** Every bug in FEEDBACK-LOOP's table is
   a variant of "a value that shouldn't affect layout did". This is the most
   dangerous variable the design introduces. `hover-row-static` fails the build if it
   ever does.
2. **TCC turning click-to-focus into a silent no-op on first run.** The
   highest-value feature, failing in exactly §5's trust-collapse mode ("it said it
   would jump and nothing happened"). Twice and the feature is dead. Mitigated by
   catching `-1743`, naming the Settings path, and the clipboard rung.
3. **Duplicate tile subtrees racing on one-shot emphasis** if the hoist isn't done
   first — intermittent "the tile didn't pulse", invisible in source and nearly
   invisible on screen.
