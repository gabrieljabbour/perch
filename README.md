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

## Requirements

- macOS 14 or later, Apple silicon or Intel.
- Apple's command line tools: `xcode-select --install` (provides the Swift
  toolchain the installers call).
- A working `python3`. The installer probes candidates by *output*, because a
  broken PATH shim (e.g. a 0-byte Homebrew stub) can "succeed" while doing
  nothing. If your `python3` is such a stub, point the installer at a real one:
  `ASE_PYTHON=/usr/bin/python3 tools/perch-dev install`.
- No API keys, no accounts. Nothing leaves the machine: Perch reads local
  session metadata and transcripts only.

## Install from GitHub

```bash
git clone https://github.com/tushy123/perch.git
cd perch
git checkout fix/adaptive-sizing
tools/perch-dev install
```

`install` builds the native app, copies the small runtime adapters into
`~/.agents/bin`, updates the Claude Code hooks, and loads the app plus the
Codex/Amplifier watcher as user LaunchAgents. Prove it worked:

```bash
tools/perch-dev status      # installation and live-session summary
```

The running setup is independent of this repository's location, and build output
lives in `~/Library/Caches/Perch/build`, not inside the cloned repository.

## Updating

```bash
cd perch
git pull
tools/perch-dev install
```

`install` is the update command as well as the install one: it rebuilds the app,
refreshes the copies of the hook and watcher in `~/.agents/bin`, and restarts both
LaunchAgents. **Use it rather than `run`** after pulling — `run` restarts only the
app, so a changed adapter would keep running the old copy until the next login.

Nothing needs uninstalling first, and your preferences, session history and manual
titles all live outside the repository, so they survive an update untouched.

## Your first session

The first time Perch launches it shows a short two-page introduction inside the
rail itself — what the cubes mean and the three gestures. It appears exactly
once; recall it any time by right-clicking empty rail space and choosing
**How Perch works**.

Then just open Claude Code as usual. Its cube appears on the right edge within
seconds. From there:

1. **Hover the edge** — the island widens into a session list aligned one-to-one
   with the cubes.
2. **Click a cube** — a card with status, summary, and **Open Session**.
3. **Open Session** — returns to the exact terminal tab. The first use triggers
   a one-time macOS Automation consent dialog ("Perch wants to control
   Terminal"); choose **OK/Allow** or navigation cannot work.

The colour key, as the tour teaches it:

| Cube | Meaning |
|---|---|
| blue | working — amber would mean it needs you |
| vermillion | stuck — green flashes when work just completed |
| gray | open and calm — dimmer means the session ended |

## Troubleshooting

- **Open Session asks for permission every time or fails.** macOS Settings →
  Privacy & Security → Automation → Perch must be allowed to control your
  terminal app. Re-allow there, then retry.
- **Is it alive?** `tools/perch-dev status` shows the install and every live
  session record.
- **Logs:** `~/.agents/logs/` (app and adapters). **Registry:**
  `~/.agents/sessions/` — one small JSON per session; deleting a file here is
  the hard reset for that session's cube.
- **The app did not return after a login or restart:** rerun
  `tools/perch-dev install`. On this Mac, migrated ownership makes
  `~/Library/LaunchAgents` unreliable, so Perch loads plists from
  `~/.agents/launchagents` until that folder's ownership is repaired.

## Uninstall

```bash
tools/perch-dev uninstall   # remove hooks, the watcher, and the app agent
```

## Interaction

- Hover the bezel island to inspect session summaries; click a cube for its card.
- Calm, unpinned sessions leave the rail after 24 hours but remain searchable in
  **See all sessions**; a calm session whose terminal is still open simply turns
  gray and stays, and **Remove from rail** (right-click) hides it by hand.
- Pinning keeps one exact conversation at the top and draws a violet frame
  around its cube.
- **Open Session** focuses the exact Terminal/iTerm tab when a handle exists;
  closed conversations can be resumed from the library when their local
  transcript still exists. A genuine approval or question also gets Snooze and
  Dismiss controls.
- The conversation whose terminal is **frontmost** carries a small bar on the
  inboard side of its cube — "you are here". It appears for Apple Terminal and
  iTerm2 (and follows the focused pane inside tmux), reuses the Automation
  permission **Open Session** already needs, and never prompts for one. No bar
  means Perch cannot tell, which is not the same as "no session".

## Settings

Right-click the rail (any non-cube area). Perch has no Dock icon and no menu bar
item, so that menu is the way in.

- **Where Perch lives** — right, left, top or bottom edge. The edge your Dock is
  on is shown but disabled: both would reveal on the same gesture and fight for
  the same strip of screen. On a Mac with a notch, the top placement merges with
  it — the pill is notch-width and reaches the physical top of the display, so it
  reads as the notch expanding.
- **Show the eyes** — off also shortens the rail by that row, and stops the work
  behind it rather than just hiding the face.
- **Appearance** — solid (near-black) or glass (translucent, frosted).
- **Hide until I reach for it** — Perch stays invisible until your cursor reaches
  its edge; it reveals at once and expands after a short dwell. A session waiting
  on you overrides this and shows anyway.
- **Quit Perch** — also on the rail menu. It unloads the LaunchAgent first,
  because otherwise `KeepAlive` restarts the app within a second; Perch then
  stays closed until `tools/perch-dev run`.

When the rail is short (the top and bottom edges, or a big fleet), the cubes that
fit are shown and the rest become a `+N` pip that opens the roster. Nothing is
dropped — **See all sessions** lists everything.

## Architecture

```text
Claude hooks ──────────────┐
Codex/Amplifier/Desktop data ├> ~/.agents/sessions/*.json -> SessionStore ─┐
ase-wrap for other CLIs ─────┘                                             ├> bezel UI
local CLI transcripts ──────────────────────────────────> history index ───┘
                                                                           │
                                                                           v
                                                              focus / resume engines
```

- `spec/ASE.md` — the small event contract shared by producers and the app.
- `adapters/claude-code/` — high-fidelity Claude lifecycle and input hooks.
- `adapters/universal/ase-watch` — Codex/Amplifier/Claude Desktop watcher.
- `app/Sources/Perch/` — AppKit/SwiftUI application.
- `tools/perch-check` and `tools/perch-bezel` — analytic and optical UI checks.
- `PROJECT.md` — canonical project context and AI continuation handoff.

## Core rules

- Truthful state is more important than showing a state.
- Only a real `needs_input` event may interrupt visually.
- Active cubes keep stable positions. Pinning is the one exception: a pinned
  conversation moves to the top of the rail and its overview row moves with it.
- Motion is brief and bounded; no sound or looping alarms by default.
- A navigation failure must say what happened instead of silently doing nothing.

## Current limitations

- Claude has the highest-fidelity state because its hook API exposes input
  events; Codex and Amplifier are inferred from transcripts.
- Saved native Codex threads open exactly; Claude Desktop Cowork sessions can be
  found and the app opened, but Claude exposes no exact per-session route.
- The app is not signed or notarized yet; it runs as a SwiftPM executable
  managed by a user LaunchAgent, with no Dock icon. **Quit Perch** (Settings or
  the rail menu) stops it until you start it again from the terminal; use
  `tools/perch-dev uninstall` to remove it entirely.
- The focused-session bar covers Apple Terminal, iTerm2 and tmux panes. Ghostty
  and VS Code expose no per-pane tty, so sessions in those terminals get no bar.
- Idle cost is roughly 2% of one core with the display asleep — the polling, the
  face and the transcript scan all pause with the screen. Most of what remains is
  the cost of keeping a window alive at all.
