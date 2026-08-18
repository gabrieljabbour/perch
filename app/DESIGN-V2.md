# Perch v2 — Historical Signal Grammar and Character Design

> Implemented and later refined by `docs/DESIGN-EXPANDED.md`. Keep this document
> for rationale; use `README.md` and `app/NOTES.md` for the current product.

Three lenses: calm-tech / info-design (architect), character & game-feel (creative),
skeptic & ranking engine (critic). Merged chart below; scores are usefulness (U),
delight (D), annoyance risk (A), wear-off risk (W), each 1-10. Priority ≈ (U×D)/A.

Iron rules (unchanged): attention is a queue not an interruption; silent when
nothing needs you; one-shot emphasis never loops; glanceable at 3m; focus stays
in the terminal. New invariant added: **character state = pure function of agent
state. Perch has no needs, no idle performances, no guilt loops.**

## The merged chart (sorted by priority)

| # | Feature | U | D | A | W | Verdict |
|---|---------|---|---|---|---|---------|
| 1 | Needs-type split: ✓? quick confirm (amber) vs ? open question (deep amber) | 10 | 7 | 1 | 1 | BUILD NOW |
| 2 | Hover expansion: signal rows w/ verbatim question + wait time + triage verbs, quiet roster, 3 telemetry numbers | 9 | 7 | 3 | 2 | BUILD NOW |
| 3 | Eyes: blink (2.6–6.5s random), tile-scan saccades, pupil cursor-track <400px, sleep after 5min all-idle, instant wake | 6 | 10 | 4 | 4 | BUILD NOW |
| 4 | Lean: island tips 4° toward the tile that needs you, pupils dilate 25%, eyes lock | 9 | 9 | 2 | 1 | BUILD NOW |
| 5 | Waiting-time escalation: 0–2m plain; 2–10m arc fills around tile; 10m+ island rim glows amber; 30m+ rim breathes 1×/60s. Ceiling = rim. Never red. Never repeats | 9 | 6 | 3 | 2 | BUILD NOW |
| 6 | Queue-clear stretch: scaleY 1.08 lean-back, happy closed-arc eyes, 900ms, then island leaves you alone | 7 | 9 | 4 | 4 | BUILD NOW |
| 7 | Aggregation: 1–8 full tiles; 9–16 quiet-mass compression (signal tiles never compress); 17+ "N/M" chip (worst condition wins) | 9 | 8 | 2 | 1 | LATER (needed at scale) |
| 8 | Snooze/Dismiss as priority training: snoozing same question-class 3× auto-demotes it; per-workspace profile; dumb counters not ML | 9 | 2 | 0 | 1 | LATER (critic's #1 ask) |
| 9 | Vermillion (not pure red) for blocked/failed; amber never escalates to red | 7 | 4 | 1 | 1 | BUILD NOW (trivial) |
| 10 | Telemetry trio (hover footer only): avg wait I impose (7-day), % of agent-hours blocked on me, intervention quality | 7 | 5 | 2 | 1 | LATER |
| 11 | Fast-response sparkle on check if resolved <60s | 8 | 6 | 2 | 4 | LATER |
| 12 | End-of-day recap card ("you unblocked 9 agents / 6.2 agent-hours") | 7 | 6 | 2 | 1 | LATER |
| 13 | Agent-type glyphs + tiny CLI corner pip (hover) | 7 | 6 | 2 | 2 | LATER |
| 14 | Flinch-on-blocked, droop-on-failure (self-resolving 2.5s) | 6 | 5 | 3 | 3 | LATER |
| 15 | Tooltip voice prefixes ("Hmm —", "Stuck —", "Done —") 5 fixed phrases | 5 | 5 | 3 | 3 | LATER |
| 16 | Pointing nub on hover (8px bump at tile height) | 6 | 7 | 4 | 5 | LATER — only if it ever points at REAL screen content (which terminal), then U=7 |
| 17 | Sounds: pip on needs_input + queue-clear chime. DEFAULT OFF, opt-in, honor DND | 8 | 3 | 8 | 4 | LATER, opt-in only |
| 18 | Drag file onto island to spawn agent with context | 8 | 6 | 2 | 1 | LATER (v3 candidate) |
| 19 | Naming the character | 1 | 7 | 3 | 5 | LATER (cheap easter egg) |
| 20 | "Perch interrupted you 0× this hour" honesty counter | 7 | 6 | 1 | 2 | LATER |

### Killed (with prejudice)
- Streaks / XP / levels — gamify the human, invert the relationship, spawn-farming.
- Confetti/particles on routine completions — slot-machine spam by day 3.
- Milestone dances — arbitrary thresholds.
- Per-tile activity/pace animation — turns a 100ms glance into compulsive 3s scans.
- Peek-a-boo hide-and-seek games — character must never hide the information surface.
- Independent "urgency" dimension — Perch can't know urgency; wrong urgency poisons trust.
- Sad/guilt moods about YOUR behavior — manipulation. Concern (brief, informational) only about agents.

## Guardrails (hard numbers, in code)
1. Motion budget: max one emphasis animation per 2s island-wide; same-type events
   within 1s coalesce. Every animation traces to a state transition or doesn't play.
2. One pulse per transition, ever. Rim glow at 10m+ is the escalation ceiling.
3. Color never carries meaning alone — glyph + hue pairs; vermillion/amber chosen
   colorblind-safe; brightness gradients forbidden at tile scale.
4. Signal never averages: quiet states compress, signal states always enumerate.
5. Character = f(agent states). No agents → no island → bird flew away. Ignoring
   Perch is always safe; it never degrades from neglect.
6. Celebrations only for ENDINGS (queue clear, day end), each ≤ once, ≤900ms,
   PERCH_FESTIVITY=off env kill switch.
7. Sound opt-in default-off, disabled under Focus/DND.

## Resolved disagreement: how to encode needs-type
Architect: two warm hues (amber confirm / deep-amber open question) + distinct glyphs.
Critic: amber/blue/purple hue categories. DECISION: architect's version — keeps
warm=needs-you, red=broken hue grammar intact; 24px tiles + 3m + colorblindness
punish hue-heavy vocabularies. Permission-style asks map to "confirm" (they're y/n).

## v2 build order — ALL SIX BUILT (Aug 6) ✅
1. ~~Needs-type split (✓? / ?) + vermillion swap.~~ DONE (Models/TileView; kind defaults to confirm)
2. ~~Hover expansion (signal rows w/ question preview, quiet roster).~~ DONE (RailWindow; 5 rows + more-waiting + roster)
3. ~~Eyes (blink, saccade, cursor-track, sleep/wake).~~ DONE (EyeModel)
4. ~~Lean-toward-needs-you.~~ DONE (±4°, collapsed only)
5. ~~Waiting arc + island rim escalation.~~ DONE (arc 2→10m, rim 10m+, breathe 30m+)
6. ~~Queue-clear stretch + leave-you-alone.~~ DONE (festy gated by PERCH_FESTIVITY=off)

Then later: 7→8→10→11→12, opt-in sounds, drag-to-spawn.
