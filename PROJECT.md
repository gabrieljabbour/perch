# Perch — Historical Product and Architecture Handoff

> For current setup, commands, repository layout, and limitations, start with
> `README.md`. This document preserves the original product rationale and may
> describe an earlier implementation state.

> **Read this first if you're an AI continuing this project.** Everything you need: what it is, why, every decision made, what's built, what to build next, and the traps.

- **Repo root:** movable; currently stored under `Desktop/codeProjects/perch` in iCloud Drive.
- **Platform:** macOS (darwin arm64, macOS 26). Build machine has Swift 6.3.3 (`swift build` works; no Xcode project needed — SwiftPM executable).
- **Git:** active implementation history; see `git log --oneline` for current state.
- **Owner's GitHub-era identity:** Gabriel Jabbour. First beta users: Gabriel + his dad (runs dozens of parallel agents) + dad's colleagues.

---

## 1. What Perch is (in one paragraph)

People running many AI coding agents (Claude Code, Kimi, etc.) end up with 12+ terminal windows across 5+ projects and lose track of which agent is working, which finished, and which is quietly waiting for a decision. Manual re-checking costs a full context switch each time (~15–20 min of refocus). Perch is a **calm, ambient supervision layer for macOS**: a thin rail docked to the edge of the screen with one fixed-position tile per agent session, triage cards that appear only when an agent genuinely needs a human decision, and one-click jump back into the right terminal. **It is strictly an organizer: it never auto-decides, never auto-answers, never filters agent output. The human is the only brain in the loop.**

## 2. Origin & user constraints (requirements, not suggestions)

- Goal: reduce the human-supervision bottleneck as agent-count grows. Success = fewer context switches, not more screen furniture.
- **Scope lock (user's words, paraphrased):** "I don't want an auto-progressor, no AI deciding what matters. I want an organizer: see what needs attention, why, in a clean UI, while doing other work." Do NOT build agent-response filtering or auto-continue. Ever. (Optional far-future v5 idea user floated and shelved: agents auto-escalating only what needs human intent.)
- Feedback metric: **continued usage only.** Users won't give written feedback. If they keep using it past week 3, it's good; if it gets uninstalled, it failed.
- Resources: effectively unlimited build capacity (local AI). Constraint is user trust and attention, not engineering cost. Because building is cheap, the full prototype IS the validation experiment (user's explicit call).
- Users may run agents from many harnesses (Claude Code primarily). Design must not presume a single vendor.

## 3. Research findings that govern the design (already done — do not redo)

Synthesis from a dedicated research pass (cognitive science + human-swarm supervision):

1. **Attention residue** (Leroy): switching from an unfinished thread leaves part of working memory stuck. Resumption cost scales with how much context must be rebuilt.
2. **DARPA swarm studies:** ONE human supervised 100+ robots when (a) agents contact the human only on *exceptions*, (b) status is aggregated, not streamed. Both conditions are design requirements here.
3. **Most evidence-backed feature: auto-written resumption notes.** Surfacing "where you stopped + next action" when re-entering a thread measurably cuts resumption cost. (Perch: pin a 3-line "since you looked" note on click-to-front — planned, not built.)
4. **Raid-frame discipline** (MMO UI research): tiny fixed-position edge indicators let one human track 25 entities while doing something else. Color+icon carry state; **motion reserved exclusively for "needs you NOW".**
5. Stable spatial positions matter for ≤ ~7 active things; if agent #15 costs more attention than agent #3, the design failed.
6. Interruption economics: an agent asking a question costs the agent nothing and the human ~20 min of reload. 12 agents hitting "need you" every 20–90 min = an interruption machine. **Exception-only contacts; batch the rest for natural breakpoints.**
7. Trust: if a status indicator ever says "running" when the agent died, trust collapses within ~2 incidents. Truthful state is the religion (staleness must be *displayed as stale*, never silently trusted).

## 4. Competitive landscape (already researched)

- Category exploded 2025–26: Claude Squad, Conductor, Superset, Emdash, etc. All converged on **terminal multiplexers or kanban lists**. Everyone solved worktree isolation + list visibility.
- **Whitespace = ambient awareness layer** ("commander of attention"): which of my 12 agents needs me right now and why, readable at zero glance cost, across tools, WITHOUT opening anything. People are hand-rolling ntfy hook scripts to get this.
- Vibe Kanban (best-known) shut down April 2026; cited human-as-bottleneck pain. Cautionary, not fatal.
- Nobody has: cross-tool ambient rail, conflict pre-warning ("agents X and Y converging on same files"), long-thread memory, approval batching.
- Sherlocking risk is real (Anthropic/Cursor/Warp could build native). Moat = the neutral **ASE protocol** (below): tool-makers adopt a neutral substrate rather than build one for each other.

## 5. Skeptic findings (red team already ran — these shaped the design)

1. **Interruption-commons trap:** naive build becomes Slack-with-tenants → the disease, not the cure. Mitigations: exception-only interruption ("I'm done" ≠ exception; "I'm blocked" = exception), triage cards batch to max 3 visible, no sound, no badges, snooze.
2. **Week-3 failure modes:** stale indicators → trust collapse; notification extinction (users start ignoring pops). Mitigations: staleness must be *visible*; motion is one-shot only; batching defaults ON.
3. **Kill criteria (bake in from day 1):** local-only instrumentation must show: >60% unprompted reopen on day 4; indicator accuracy >99% at week 2; batching kept ON; ≥80% of "done" states reviewed <24h. If context switches go UP vs baseline, kill.
4. Cheapest validation (skipped per user decision — build directly): hand-maintained menu-bar file test. Mentioned here so you know it was considered and why it was skipped.

## 6. The design (locked decisions)

Codename "The Perch". Three layers:

- **L1 — The Rail (default, always on):** 36px-wide, full-height borderless panel docked to the **right screen edge**. One 24px tile per agent session, 6px spacing, top-pinned. Fixed positions forever: new sessions append at bottom; ended sessions fade and are removed after 10s, **leaving a gap that is NOT compacted**. State via color+icon, NO sound, NO looping animation, NO numeric badges, tiles never reorder.
- **L2 — Triage cards (on exception):** when a session enters `needs_input` with priority med/high, a card slides out left of the rail (≤150ms, no bounce): project, one-line summary, answer-buttons **Open session / Snooze 15m / Dismiss**. Max 3 visible; rest queue behind a "N more waiting" text footer. Clicking a non-needs-input tile shows a read-only info card. Clickto-front terminal integration (iTerm2) is v1-stubbed (prints cwd), real later.
- **L3 — The Office (zoom, on-demand only):** user's "Minecraft-dungeons map" idea DEMOTED from ambient layer to a hotkey zoom-out generated from real project topology, used at day-start/orientation, closes on selection. **Lobby, never a hangout.** A map you must go look AT costs a context switch — that's why it's not the default. Build L3 only after L1+L2 land and are used.

Hard invariants (non-negotiable): truthful state or no state · exception-only interrupts · fixed spatial positions · no sound/badges/loops · human is the only decision-maker · everything reachable without the map.

## 7. Architecture & what's BUILT (accurate as of this doc)

```
perch/
├── PROJECT.md               ← this file
├── spec/ASE.md              ← Agent Session Events protocol v1 (the moat)
├── adapters/claude-code/
│   ├── ase-emit.sh          ← hook stdin JSON -> ASE event translator
│   ├── install.sh           ← merges hooks into ~/.claude/settings.json (backup-first, idempotent)
│   └── uninstall.sh         ← restores backup
├── adapters/universal/
│   ├── ase-watch            ← tails ANY harness's transcripts -> ASE (amplifier, codex, …)
│   ├── install.sh           ← LaunchAgent com.perch.ase-watch (no harness config touched)
│   └── uninstall.sh
├── shim/ase-wrap            ← `ase-wrap --project NAME -- <any cmd>` wraps ANY CLI agent
└── app/                     ← the macOS app — v1+v2 BUILT (swift build clean, demo verified).
```

**Three sensing strategies, descending fidelity.** Perch is only as good as the
states it can see, and almost no harness has hooks:

| Strategy | Covers | Sees `needs_input`? |
|---|---|---|
| Hooks (`adapters/claude-code`) | Claude Code | **Yes** — the `Notification` hook |
| Transcript tail (`adapters/universal/ase-watch`) | amplifier, codex, (claude-code opt-in) | No — turn start/stop only, plus codex approval events if the install emits them |
| Wrap (`shim/ase-wrap`) | any command | No — start/exit only |

They compose safely: `ase-watch` never overwrites a registry file whose `agent`
differs from what it derived, and skips Claude Code by default so hooks stay
authoritative. Adding a harness = one `Harness` subclass + one `HARNESSES` entry.

Deliberately NOT used: Codex's `notify` config slot. It supports one command and
on this machine it is already held by Codex Computer Use; taking it would break
that. Transcript tailing needs no harness cooperation at all.

**ASE protocol (the shared contract — everything else hangs off this):**
- Stateless emitters send newline-delimited JSON to unix socket `~/.agents/events.sock` (best-effort) AND always atomically write latest state to registry file `~/.agents/sessions/<session-uuid>.json` (tmp+rename). **Registry files are the source of truth for consumers; rehydration = scan the directory.**
- Event schema (exact):
```json
{"v":1,"session":"<uuid>","agent":"claude-code","parent":"<uuid|null>","project":"<name>","cwd":"<path>","ts":"<iso8601>","event":"spawned|working|idle|needs_input|blocked|done|failed|ended","summary":"<one line>","artifact":"<pr-url|file|null>","attention":{"priority":"low|med|high","expires":"<iso8601|null>"}}
```
- `needs_input` is the crown-jewel event — the only interruptive one.
- Claude Code hook mapping (installer wires these into settings): `SessionStart→spawned`, `UserPromptSubmit→working` (summary=truncated prompt), `Notification→needs_input` (high priority if "permission" in message), `Stop→done`, `SessionEnd→ended`.
- Foundation was smoke-tested: shim emits spawned→done/failed→ended correctly, registry files validated, installers tested in sandbox HOME.

## 8. v1+v2 app — BUILT (Aug 6). Historical spec below, kept for reference.

v1 (section 8 spec below) and all six v2 features (DESIGN-V2.md build order) are implemented and the build is green. Original spec text:

- **Location:** `app/`. SwiftPM executable, `swift-tools-version:5.9`, `platforms: [.macOS(.v14)]`, target `Perch`, path `Sources/Perch`. NO Xcode project, NO storyboard. Build with `tools/perch-dev build`.
- **Files:** `main.swift`, `AppDelegate.swift`, `Models.swift`, `SessionStore.swift`, `RailWindow.swift`, `TileView.swift`, `CardPanel.swift`, plus `NOTES.md`.
- **main.swift:** `NSApplication.shared`, `setActivationPolicy(.accessory)` (menu-bar app, no Dock icon), retain AppDelegate, `app.run()`.
- **Models.swift:** `SessionFile` Codable struct matching the schema verbatim (`needs_input` via CodingKeys or raw-value enum case `needsInput = "needs_input"`); `Slot` runtime struct: id, file?, endedAt?, snoozedUntil?, dismissed, emphasisNeedsInput, emphasisFailed; ISO8601 parse helper (try with + without fractional seconds).
- **SessionStore.swift:** @MainActor ObservableObject; polls `~/.agents/sessions/*.json` every 1s (synchronous main-thread scan is fine); merges into first-seen-order slots; transition handling: into needs_input → set emphasis flag + fire onNeedsInput unless dismissed/snoozed/low-priority/expired-attention; into failed → flash flag; into ended → record endedAt, nil-out file after 10s (gap preserved); leaving needs_input → reset dismissed/snoozed (fresh episode). Expose `attentionQueue`, `snooze(id, 900)`, `dismiss(id)`, `consumeEmphasis(id)`; computed `isStaleWorking` (working with ts older than 90s → render dimmed). **PERCH_DEMO=1:** skip files, seed 5 fake sessions cycling working/idle/needs_input/blocked/done/failed/ended every ~2.5s with varied priorities so UI is testable hands-free.
- **RailWindow.swift:** NSPanel [.borderless, .nonactivatingPanel], level .statusBar, collectionBehavior [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary], transparent, shadowless, 36px wide × full screen height at right edge; re-dock on screen-parameter changes; NSHostingView hosting SwiftUI rail (VStack of TileView, top-pinned, empty-state dot when no sessions).
- **TileView.swift:** 24px tile; colors: working=blue(bolt.fill), idle=gray(moon.zzz.fill), needs_input=amber(questionmark)+amber border stroke, blocked=red(hand.raised.fill), done=green(checkmark)+green dot, failed=red(xmark), spawned=purple(sparkle), ended=50% opacity; nil slot = Color.clear gap. Needs-input emphasis = ONE-SHOT scale 1→1.15→1 (~300ms, consume flag so never repeats). Failed flash = one-shot red overlay. Tap → callback.
- **CardPanel.swift:** second nonactivating panel left of rail, ~292px wide, height fits content, orderOut when empty. Queue mode: up to 3 cards + "N more waiting". Spotlight mode on tile tap (decision buttons if needs_input, read-only otherwise, "All (N)" back button). Buttons: Open session (v1 stub: `print("[Perch] open-session cwd=...")`), Snooze 15m, Dismiss. Entry slide ≤150ms easeOut, nonactivating (must never steal focus).
- **AppDelegate.swift:** wires store→rail render, store.onNeedsInput→cards.notifyNeedsInput, rail tap→cards.showSpotlight. Print one startup line for headless verification.
- **Then:** `swift build` until clean → run demo smoke test → `git commit`.

## 9. After v1 app (roadmap, priority order)

1. iTerm2 click-to-front (screen coords or Python API — see iTerm2 docs; fall back AppleScript focusing by TTY).
2. 3-line "since you looked" resumption note pinned on click-to-front (most evidence-backed feature — don't skip).
3. Global hotkey triage (⌘1/⌘2/⌘3 clears cards without leaving current window; Guitar-Hero-style chord flow).
4. Staleness heartbeat for shim-wrapped agents (30s) + visible stale rendering everywhere.
5. Conflict radar: watch file paths in registries; pre-warn when two agents converge on same files (nobody on market has this).
6. Instrumentation (local-only): glance counts, dismiss/snooze rates, resumption latency, indicator-accuracy spot log. The kill-criteria dashboard.
7. The Office zoom-view (L3) — only after L1/L2 proven in daily use.
8. Packaging: signed/notarized DMG + brew, one-step onboarding that runs the Claude Code hook installer; launchd login item.

## 10. Environment pitfalls (learned the hard way on this machine)

- **`python3` on PATH is a 0-byte Homebrew stub that exits 0 doing nothing.** All foundation scripts probe `print(7)` and fall back to `/usr/bin/python3`; `ASE_PYTHON` env override exists. Reuse `ase_find_python` — never trust `command -v python3`.
- bash is 3.2 (no `wait -n`); zombie-poll gotcha: `kill -0` succeeds on zombies and `ps -o stat=` returns empty for them — shim handles it; keep that pattern.
- Claude Code hooks have **no periodic heartbeat** — state stays "last event" until contradicted; staleness display is the consumer's job.
- Two self-delegated builder agents died mid-turn producing plans instead of files. Lesson: **build code directly in small sequential steps; delegate only truly parallel independent work.**
- Todo/mode tools intermittently reject params with phantom whitespace — don't burn turns on them.

## 11. How to verify success (recap)

- Week-1: does Gabriel/dad keep the rail visible all day without disabling it?
- Week-2: indicators >99% truthful; no "it said running but it was dead" events.
- Week-4: still installed; context-switch feel is lower, not higher. Users describe it as "quiet", never "noisy".
- If it becomes an interruption generator: kill or redesign. That is the one unforgivable failure mode.

---

*Doc last updated: 2026-08-06. Status: foundation + v1 app + all six v2 features built and committed. Next actions: eyes-on-glass demo pass, iTerm2 click-to-front, 'since you looked' resumption note, then roadmap §9.*
