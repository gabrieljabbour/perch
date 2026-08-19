# Prototype-to-native workflow

This document keeps visual exploration from destabilizing the live Perch app.
The browser prototype decides the interaction; native work proceeds in parallel
only where the product decision is already durable.

## Two lanes

### Prototype lane

Use fake sessions to settle:

- collapsed, hover, pinned overview, and pinned detail behavior;
- what belongs in the expanded surface;
- grouping, density, labels, agent marks, and cube styling;
- the rename editor and the path back to the overview.

Prototype code is disposable. Do not copy its state directly into `SessionStore`.

### Native foundation lane

Safe to build before visual sign-off:

- truthful ASE event ingestion and stable slot identity;
- terminal focusing and explicit failure results;
- human-readable summaries and semantic display states;
- persisted short session titles, without choosing their final editor UI;
- the existing native eye behavior and geometry checks.

These pieces expose small interfaces that the eventual unified surface can use.

## Native implementation sequence

1. Add a dedicated interaction model with states for collapsed, transient overview,
   pinned overview, pinned detail, and rename. Keep this UI state separate from
   `SessionStore`'s agent truth.
2. Derive grouped presentation rows from stable slots and `SessionDisplayState`.
   Never reorder or compact the bezel cubes.
3. Render the approved grouped overview inside `RailView`, preserving the existing
   fixed panel, hover zone, and bezel geometry funnel.
4. Add pinned detail in that same surface. Route **Open session** through the
   existing `FocusEngine`; do not create another focus path.
5. Connect the approved rename editor to `Prefs.setAlias`. Keep the persisted alias
   keyed by cwd, then project, then agent—not by the per-run session id.
6. Add approved agent marks through an isolated identity renderer. Urgent states
   must remain understandable without color alone.
7. Retire the separate spotlight card only after the unified detail surface handles
   every focus, snooze, dismiss, and failure-result path. (Completed.)
8. Add the approved session-history layer: 24-hour calm-session cleanup, exact-chat
   pins, recently closed preview, searchable date-grouped library, and explicit
   Claude/Codex/Amplifier resume. (Completed.)

## Hold in the prototype

- final unified-notch geometry and transition timing;
- final overview grouping and information density;
- exact agent artwork and its relationship to urgent-state glyphs;
- color-only status experiments and looping working animation;
- any decorative face treatment beyond the approved native eyes.

## Approval gate

A visual feature moves into the native lane only after it works in the browser and
Gabriel explicitly likes the behavior. Native changes must then pass
`tools/perch-dev check`; geometry must not be reasoned about without that check.
