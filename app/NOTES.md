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

## Cards
- `needs_input` med/high → card slides out left of the rail (max 3, extras queued).
- **Open session**: v1 stub — prints the target cwd to the launching terminal.
- **Snooze 15m** / **Dismiss**: hides the card; the amber tile stays (that's the queue).
- Tap any rail tile → spotlight card (read-only if the session isn't waiting).
- Focus is never stolen: cards never move the cursor or switch apps.

## Hook up real agents
```bash
bash ../adapters/claude-code/install.sh     # Claude Code hooks -> ASE events
../shim/ase-wrap --project demo -- sleep 3  # ANY CLI agent, registry-only
```

## Reading order
`SessionStore.swift` (state engine + demo driver) → `RailWindow.swift` (rail chrome) →
`TileView.swift` (24px tiles) → `CardPanel.swift` (triage) → `AppDelegate.swift` (wiring).

## v2 (built Aug 6)
- Needs-type split: confirm (amber ✓-circle) vs question (deep-amber ?) via
  `attention.kind` (registry files without `kind` decode as confirm).
- blocked/failed are vermillion (~#E2603C); plain red is freed up; waiting
  escalation owns the warm ramp: tile arc fills 2→10min, island rim glows
  amber at 10min+, rim breathes 1×/60s at 30min+ (ceiling, never red).
- Eyes: blink (2.6–6.5s), idle saccades (never toward the wallpaper), pupil
  cursor-tracking within ~400px, dilation while anything is queued, sleep
  after 5min all-quiet, instant wake on any state change.
- Lean: island tips ±4° toward the top waiting tile (collapsed only).
- Hover expansion (36→260pt): up to 5 signal rows (project, verbatim ask,
  live wait time), "N more waiting", hairline, quiet roster chips. Cards hide
  while expanded (one information surface at a time); 250ms collapse grace.
- Queue-clear celebration: happy-arc eyes + 1.08 vertical stretch, ≤900ms,
  once per drain, `PERCH_FESTIVITY=off` kills it.
- Island-wide motion budget: max one emphasis pulse per 2s (in SessionStore).

## Known limits (next up, in order)
1. Open session = log stub, not real terminal focus (iTerm2 integration next).
2. Stale detection only for `working` (idle has no freshness window).
3. Spotlight cards capture keyboard Esc nowhere (no key handling yet).
4. No quit affordance — kill the process (`pkill Perch`) for now.
