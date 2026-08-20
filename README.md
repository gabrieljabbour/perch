# Perch

> Continuing this project with another AI? Start with [`PROJECT.md`](PROJECT.md),
> the canonical current-state handoff covering decisions, architecture, invariants,
> runtime setup, verification, and the remaining roadmap.

Perch is a quiet macOS session switcher for Claude Code, Codex, and Amplifier.
It lives against the right bezel, shows one stable cube per coding session, and
answers four questions without making you search through terminal windows:

1. Which session is this?
2. Is it working, ready, done, blocked, or waiting for me?
3. What is it doing or asking?
4. How do I return to the exact terminal tab?

That is the product boundary. Perch organizes sessions; it does not answer agents,
make decisions, or continuously stream their output.

## Quick start

```bash
tools/perch-dev build
tools/perch-dev install
```

`install` builds the app, copies the small runtime adapters into `~/.agents/bin`,
updates Claude Code hooks, and loads both the app and Amplifier/Codex watcher as
user LaunchAgents. The running setup is independent of this repository's location.

Useful commands:

```bash
tools/perch-dev status      # installation and live-session summary
tools/perch-dev demo        # synthetic sessions for visual inspection
tools/perch-dev prototype   # local browser prototype for the next interaction model
tools/perch-dev check       # deterministic UI geometry checks
tools/perch-dev uninstall   # remove hooks and the watcher
```

Build output lives in `~/Library/Caches/Perch/build`, not inside this iCloud-synced
repository. This avoids syncing thousands of compiler-cache files and prevents old
absolute module-cache paths from breaking builds when the project moves.

The intentionally separate `prototype/` directory contains fake data and does
not connect to the live session registry. It is used to settle interaction ideas
before translating them into the native app.

## Interaction

- Hover the bezel island to inspect session summaries.
- Click a cube to open its session card.
- Calm, unpinned sessions leave the rail after 24 hours but remain searchable in
  **See all sessions**. Recently closed conversations appear in the overview.
- Pinning keeps one exact conversation at the top and draws a separate violet
  frame around its cube.
- The card separates project, agent, status, folder, current summary, and freshness,
  then offers **Open Session**. Missing fields use honest fallbacks instead of guesses.
- Open Session focuses the exact Terminal/iTerm tab when a handle is available.
- A genuine approval or question also gets Snooze and Dismiss controls.
- Closed Claude Code, Codex, and Amplifier conversations can be resumed from the
  history library when their local transcript still exists.
- Claude Desktop Cowork sessions are indexed from their local metadata/audit log.
  Native Codex/ChatGPT desktop conversations reopen at their exact app thread;
  Claude Desktop is raised with the saved conversation name because it exposes no
  exact local conversation link.
- **See all sessions** uses a taller attached browser and previews three sessions
  per date group before offering **See more**, so old weeks do not require one
  enormous scroll.

## Architecture

```text
Claude hooks ───────────────┐
Codex/Amplifier/Desktop data ├─> ~/.agents/sessions/*.json -> SessionStore ─┐
ase-wrap for other CLIs ────┘                                              ├─> bezel UI
local CLI transcripts ─────────────────────────────> history index ────────┘
                                                                                │
                                                                                v
                                                                    focus / resume engines
```

- `spec/ASE.md` — the small event contract shared by producers and the app.
- `adapters/claude-code/` — high-fidelity Claude lifecycle and input hooks.
- `adapters/universal/ase-watch` — Codex/Amplifier/Claude Desktop watcher plus
  conservative process-to-TTY matching.
- `app/Sources/Perch/` — AppKit/SwiftUI application.
- `tools/perch-check` and `tools/perch-bezel` — analytic and optical UI checks.
- `docs/PROTOTYPE-TO-NATIVE.md` — the current boundary and implementation order
  for moving approved prototype behavior into the macOS app.
- `PROJECT.md` — canonical project context and AI continuation handoff.
- The remaining design documents preserve historical rationale and implementation
  traps; use them when `PROJECT.md` routes you there.

## Core rules

- Truthful state is more important than showing a state.
- Only a real `needs_input` event may interrupt visually.
- Active cubes keep stable positions. Pinning is the one exception: a pinned
  conversation moves to the top of the rail and its overview row moves with it.
- Motion is brief and bounded; no sound or looping alarms by default.
- A navigation failure must say what happened instead of silently doing nothing.

## Current limitations

- Claude has the highest-fidelity state because its hook API exposes input events.
- Codex and Amplifier are inferred from transcripts; terminal handles are emitted
  only when a unique TTY match is found.
- Saved native Codex threads open exactly. Claude Desktop Cowork sessions can be
  found and the app opened, but Claude exposes no exact local per-session route.
- Ordinary Claude cloud chats are not indexed; only its local Cowork/agent sessions
  currently have stable on-disk session records.
- The app is not signed or packaged yet; it runs as a SwiftPM executable managed
  by a user LaunchAgent.
- There is not yet an in-app Quit menu; use `tools/perch-dev uninstall` to stop it.
- On this Mac, `~/Library/LaunchAgents` belongs to an older numeric user ID. Perch
  therefore loads plists from `~/.agents/launchagents`; rerun
  `tools/perch-dev install` once after logging in or restarting until that folder
  ownership is repaired.
