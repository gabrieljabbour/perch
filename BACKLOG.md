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

---

# Owner request queue — 2026-08-20

Captured verbatim in intent from the owner, with implementation notes. Nothing here
is started unless a section says so.

## 1. Clicking a cube must open that session's card — FIXED 2026-08-20 (see QA-REPORT SECTION 12)

The row in the hover overview opens a card; the cube itself appears not to. The state
machine and the tap gesture both look correct (`TileView.onTapGesture` ->
`interaction.select`, and `.collapsed + .select` is a legal transition), so this is
most likely a hit-testing or event-routing defect, not a missing feature:
`IslandPanel.mouseDown` forwards to `super`, and `pollHover` flips
`panel.ignoresMouseEvents` off the drawn island rect at 15Hz — a stale rect there
would eat the click. NEEDS A REAL CLICK TO DIAGNOSE: synthetic `CGEventPost` clicks
are dropped without Accessibility trust (measured), so either the owner clicks once
while the app runs under `PERCH_DEBUG=1`, or Accessibility trust is granted to the
driving terminal and it becomes self-testable forever.

## 2. Toggle the eyes off

Needs the Preferences surface (roadmap §11 near-term item 4). `EyeModel` already
owns all face state; the toggle should stop the 15Hz publisher, not just hide the
view, and the strip's `eyeH + eyeGap` must leave the collapsed height when the eyes
are off (it is in `IslandMetrics.collapsedHeight`, so it is a geometry change with a
regression check).

## 3. Placement: top, bottom, right — never the Dock's edge — LANDED 2026-08-20 (see QA-REPORT SECTION 14; eyeball pass on top/bottom still queued)

- Read the Dock's screen edge from the system (`com.apple.dock` `orientation`, plus
  `visibleFrame` vs `frame` inference as the honest cross-check) and DISABLE that
  edge in the picker rather than letting the user pick a broken placement. This
  machine's Dock is on the left, so left is unavailable here.
- Top placement should read as the notch growing: the island merges with the notch
  and expands/contracts out of it, iPhone Dynamic Island style. Near-notch hover
  should expand more eagerly than elsewhere along the edge.
- Horizontal edges have far less room than a vertical one, so the cube strip needs
  an overflow affordance: show what fits, and on hover reveal the rest ("+N more").
- This is the geometry refactor PROJECT.md §11 already flags: `RailWindow`, the weld
  side, expansion direction, `IslandLayout` (currently right-edge and downward by
  construction), hover geometry, `perch-check` and `perch-bezel` all assume the right
  edge. Expect the layout to become edge-parameterised rather than patched.

## 4. Better automatic titles and summaries

Deterministic and zero-key must stay first-class (PROJECT.md §4). Directions worth
trying, in rough order of value per risk: use each harness's own richer local
metadata before falling back to the first prompt; prefer the last USER intent over
the last assistant sentence for "what is this session about"; recognise and strip
harness scaffolding per agent; keep a stable title once earned instead of letting a
later prompt rewrite it; and score candidate titles (specificity, verb presence,
project-name redundancy) rather than taking the first non-empty one.

## 5. A real Amplifier mark, not the letter "A"

Delegated to an agent: understand what Amplifier is, design a mark that reads at
24pt inside a cube, implement it as a vector in `AgentMarkView`, and keep it legible
against every state colour in the palette.

## 6. Frosted-glass appearance option

A settings toggle between the current near-black silhouette and a translucent
material (Apple's liquid-glass feel). `IslandShape` already owns the silhouette, so
this is a fill/material swap plus a legibility pass — white-on-glass at 11pt over a
bright wallpaper is the risk, and the state colours must stay distinguishable.

## 7. Hide-until-hovered mode

Option where Perch is invisible until the cursor enters its edge region: entering
reveals it (collapsed or overview — owner is happy for us to choose), and dwelling
longer expands it. Timings are ours to pick; they must be deterministic and testable,
and the reveal must not fight the 250ms collapse grace. On the top/notch placement
the same behaviour keys off proximity to the notch.

## 8. Make the click-through verification system genuinely useful

Delegated to an agent: audit `tools/perch-check` and `tools/perch-bezel` against what
the app actually does today, drop checks that no longer assert anything real, cut the
runtime (it currently boots the app once per scenario), and make failures point at
the surface that broke. It has grown by accretion and nobody has pruned it.

## 9. Highlight the session whose terminal is focused (RESEARCH)

When the owner clicks into a terminal window, the matching cube should highlight.
Needs research into what macOS will honestly tell an unsigned accessory app about the
frontmost window and which pane/tab is focused, and how to map that to a session:
`NSWorkspace.didActivateApplication` is free and gives the app, but pane/tab identity
needs the Accessibility API (a trust prompt) or per-terminal scripting. The ASE
`handle` (kind/tty/pid) is the mapping key that already exists.


---

## BUG-VIS-1: how to measure it, when someone has a screen (spec, 2026-08-21)

Deferred again tonight, deliberately, and this time with the design written down so the
next attempt does not start from scratch.

The claim: the island reads DETACHED from the bezel for ~140-180ms mid-expansion, seen
in 1-2 of 8 strobe samples across four runs. The reason it is still unresolved is that
`screencapture` has a ~150-200ms exposure floor, so "140ms" and "180ms" samples overlap
and the pattern may be the instrument rather than the app.

**Do not build it with screen capture.** ScreenCaptureKit needs a Screen Recording
grant (a prompt, from a passive widget, for a diagnostic) and CGDisplayStream is
deprecated. Both measure PIXELS, which is more than the question needs.

**Build it as self-report instead.** The question is only "where was the island's welded
edge, per frame, during the spring". SwiftUI can answer that at frame rate with no
permission at all: a `GeometryReader` on the island's own background, reporting
`frame(in: .global)` on every layout pass, gated behind `PERCH_STROBE=1` so it is inert
in normal use.

Two conversions are the whole difficulty, and both must be validated against a known-good
static frame BEFORE trusting any animated sample:

1. SwiftUI's `.global` is the WINDOW's coordinate space, y-down from the window's
   top-left. The probe's rects are screen coordinates, y-up from the main display's
   bottom-left. So `islandScreenMaxX = panel.minX + local.maxX` and
   `islandScreenTop = panel.maxY - local.minY`.
2. The panel is 532pt wide with the island inset inside it, so a conversion error looks
   exactly like the bug being investigated. Calibrate by comparing a COLLAPSED,
   settled sample against `relayout`'s own `islandRect` for the same moment: they must
   agree to a fraction of a point. If they do not, the instrument is wrong, and no
   animated sample from it means anything.

Then: hover 20 times, take the max `edgeGap` over all frames per expansion, and report
the distribution. If the max is under half a point, BUG-VIS-1 was the camera and the
note in QA-REPORT should say so. If it is not, the frames themselves say when in the
spring it happens, which is what a bisect needs.
