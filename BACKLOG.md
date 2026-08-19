# Perch backlog — future work

> **Historical backlog.** Several entries below are completed or superseded. Use
> `PROJECT.md` §11 for the current roadmap and this file only for provenance and
> older implementation notes.

Everything the user has asked for beyond what is built, captured 2026-08-06/07 in
their own framing, ordered roughly by how much each unlocks. Items struck through are
done; see the build order in the session notes and `docs/DESIGN-EXPANDED.md`.

Before picking anything up:

- `docs/FEEDBACK-LOOP.md` — required for any UI item. Explains `tools/perch-check`
  and `tools/perch-bezel`, and why "reason about the layout" is the failure mode
  that cost this project several days.
- `app/NOTES.md` → "Geometry invariants" — required before touching
  `RailWindow.swift`. Five rules, each one a bug that shipped.
- `PROJECT.md` §6 — the locked design decisions. §6 in particular is what item 6
  below deliberately contradicts, so read it before starting that one.

Working rule for every item: run `tools/perch-check` before and after, and add the
check that would have caught whatever you break.

## 0. Planning runs to kick off first

Two of these items were explicitly requested as *agent planning* tasks rather than
direct implementation. Neither has been run yet:

- **Expanded-state UI plan** (feeds item 2): hover-to-detail, click-to-open,
  per-session icons. Needs to arrive as a concrete ordered plan naming files and
  functions, with the `perch-check` invariants each step risks.
- **Ideas agent** (feeds item 4 and 6): animation, UX, personality, "make it
  cuter", plus the fun/practical direction for the long-term talking agent. Should
  be a ranked list with honest feasibility notes, not a brainstorm dump.

A prior planning run for the hover animation (2026-08-06) is worth imitating: it
was briefed with the invariants and the checker, and it correctly rejected an
approach I favoured. It also got one thing wrong, which is the point — the plan is
input, not authority.

## 1. Finish the hover animation

### 1.1 Expand upward as well as down
Today the island's top edge is pinned and growth goes leftward + downward. The ask
is for it to also grow up.

The top edge is currently the one fixed point in the entire layout, and three
separate bugs were fixed by making it so (`top-pinned` in `perch-check` guards it).
So this is not a one-line change: growing up means the anchor becomes the island's
*vertical centre*, and every consumer of `anchorTop` moves with it —
`onLayout` (cards anchor to it), `eyes.islandCenterProvider`, `collapsedRect`,
`hoverZone`. The panel already has slack below but only 4pt above (`slackTop`),
deliberately, so it needs symmetric slack, which re-opens the question the
asymmetric slack was introduced to close. Expect to update `top-pinned` to a
`centre-pinned` check rather than delete it.

Recommendation: grow up and down **symmetrically from the vertical centre**, so the
face stays put in the middle of the display rather than the top edge staying put.

### 1.2 ~~The eyes snap during the animation~~ FIXED 2026-08-07
Fixed as a side effect of pinning the tile column: eyes and tiles no longer differ
between states, so they were hoisted out of the crossfade into single instances —
candidate fix 1 below, which also removed a latent bug where two TileViews per slot
both ran the one-shot emphasis and the invisible copy could eat the pulse. The
original diagnosis, which was correct:

Cause is almost certainly this: the collapsed and expanded subtrees are rendered
*simultaneously* and crossfaded (`body(expanded:)` in `RailView`), and `EyesView`
positions itself differently in each — `alignment: .center` at 36pt wide vs
`.trailing` plus `padding(.trailing, 14)` at 260pt. So two eye rows exist at
different x positions and the crossfade reads as a jump rather than a glide.
Nothing animates the *position*, only the opacities.

Two candidate fixes, in preference order:
1. **Hoist the eyes out of both subtrees** into a single instance in the container,
   positioned top-trailing, so exactly one face exists and its position is a single
   animatable value. Cleanest, and it also halves the eye-model work per frame.
2. Keep two, but animate the alignment via an explicit `.offset(x:)` driven by the
   same `expanded` value so both rows share the container's spring.

Add an optical check for it: the strobe in `perch-bezel` already knows how to
sample a region across the animation — sample the eye row's own rect and assert its
centroid moves monotonically (no reversal, no discontinuity).

## 2. Expanded-state UI — **core implemented; polish remains**

The pinned tile column, keel detail, ASE handles, terminal focus engine, preferences,
and icon picker are implemented. The remaining work is product testing and polish;
`docs/DESIGN-EXPANDED.md` preserves the design rationale.

- **Hover a session row → show that session in more depth.** Progressive
  disclosure inside the expanded state, without becoming a second information
  surface (DESIGN-V2: one surface at a time).
- ~~**Click an agent's square → open that actual terminal tab/window.**~~ DONE
  2026-08-07 (ASE v1.1 `handle` + `Focus.swift`). Original notes: Currently
  "open session" is a stub that prints the cwd. Real focus-switching is
  per-terminal work: iTerm2 has a scripting API, Apple Terminal has AppleScript,
  VS Code/Cursor have URL schemes, tmux needs `switch-client`. The ASE registry
  already carries `cwd` and `agent`; it probably needs a `handle` field
  (tty/pane/window id) added to `spec/ASE.md` v1.1, and emitters need to report it.
  **This is the highest-value item in the whole backlog** — it turns Perch from a
  status display into a navigation tool.
- ~~**Customisable per-session icons.**~~ DONE 2026-08-07: `Prefs.swift` +
  right-click `NSMenu`, keyed by cwd. See NOTES "Per-session icons (Phase 2)".

## 3. Placement and multi-monitor

- Position presets: right edge (today), left edge, bottom-middle, left-middle.
  `RailWindow` assumes trailing/right in several places (`slackLeft`, the
  `IslandShape` silhouette's weld side, expansion direction, card side). Expect the
  shape to need mirroring and the expansion axis to become a parameter.
- Real multi-monitor support beyond `PERCH_SCREEN`: remember which display, follow
  the active display, or one island per display.
- The island already re-pins on display arrangement changes; that behaviour is
  correct and `perch-check` notes it rather than failing.

## 4. Make it cuter — animation and UX ideas

Explicitly requested: "come up with new animation ideas and user experience ideas",
"make it cuter". Ideas run queued in item 0.

The constraint that must survive whatever comes back: DESIGN-V2's motion budget and
escalation ceiling exist so the thing never becomes a nag. Cute must not become
noisy. Specifically — one emphasis pulse per 2s island-wide, the waiting escalation
stops at a breathing rim and never goes red or faster, `PERCH_FESTIVITY=off` stays a
real kill switch, and hover motion stays exempt from that switch because it is a
direct response to the user's own cursor rather than an interruption.

Character already implemented and worth building on rather than replacing: blink
(2.6–6.5s), idle saccades that never glance at the wallpaper, pupils tracking the
cursor within ~400px, dilation while anything is queued, sleep after 5min quiet
with instant wake, and a ≤900ms happy-arc celebration when the queue drains.

## 5. Notification invasiveness settings

A user-facing scale for how much Perch may interrupt: silent / badge only / sound /
notification. The ASE spec already models this properly (`attention.priority` low /
med / high, and `attention.expires`), and `maybeNotify()` already refuses to
interrupt for `low`. So this is mostly a settings UI plus a policy layer mapping
user preference onto the existing priorities — the protocol does not need to
change.

## 6. Far future: the talking desktop agent

The user's stated end state: Perch talks, you talk back, and it manages terminal
sessions for you — deciding when you actually need to intervene versus when it can
handle something itself.

Note this **inverts the current locked scope**, which is deliberately "organiser,
never decider: the human is the only brain" (PROJECT.md §6, and the red-team
findings in §5 that produced it). That constraint exists because a supervisor that
guesses wrong about when to interrupt is worse than none. So this is not an
extension of the current design, it is a different product built on the same
sensing layer — and it should be gated behind an explicit mode, with the organiser
behaviour remaining the default. Voice comes last; the judgment layer ("does this
need a human?") is the hard part and is worth prototyping in text first, where its
decisions can be logged and reviewed.

## 7. Feedback loop v2

`docs/FEEDBACK-LOOP.md` documents what exists (`perch-check`, `perch-bezel`).
Wanted improvements:

- **Optical coverage beyond the bezel column**: ink bounding box, corner-radius
  presence, tilt estimate, symmetry — plus an ASCII/braille thumbnail so a
  text-only model can *see* the island in a terminal.
- **Golden-image regression**: store a reduced fingerprint per scenario and diff
  it, so unintended visual change fails loudly.
- **Sub-frame sampling** without `screencapture`'s ~200ms floor (a small
  screen-recording helper, or `CGDisplayStream`), which would let the strobe become
  a real trace.
- **One command** (`tools/perch-verify`) running analytic + optical + build, for
  use as a pre-commit gate.
- Package it so it is usable outside Perch — the pattern (freeze state, probe
  geometry, drive the real cursor, assert, then verify optically) generalises to any
  desktop UI, and it is arguably more valuable than Perch itself.

---

## Done already, for context

So nobody re-does these, and so the baseline this backlog builds on is clear:

- **Instructions for other coders/AIs on the feedback loop** → `docs/FEEDBACK-LOOP.md`.
  This was on the same request list; it is written.
- **Sensing every harness, not just Claude Code** → `adapters/universal/ase-watch`
  tails amplifier and codex transcripts; hooks still own Claude Code because they
  are the only reliable source of `needs_input`. See the fidelity table in
  `PROJECT.md` §7.
- **Animated hover expansion + downward growth** → spring container, staggered
  content crossfade, static panel (a resizing panel moved SwiftUI's coordinate
  space and slid the island off the bezel), always-present footer row so expansion
  has real content to grow into.
- **The two verification tools** → 90 analytic checks, plus optical bezel-adhesion
  strobing that went 6/8 failing → 0/8 across the fix.
