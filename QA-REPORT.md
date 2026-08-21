# Perch QA / Bug Test Report

> Comprehensive pre-release testing for open-source publication.
> Date: 2026-08-18. Branch under test: `feature/unified-native` @ `4211217`.
> Machine: macOS 26.5.1 arm64. **WORK IN PROGRESS — being updated through the night.**

## Status tracker
- [ ] Baseline builds (native app, prototype)
- [ ] Existing test suites (Swift unit, adapter python, geometry checks)
- [ ] Deep code review: Swift app
- [ ] Deep code review: adapters, shim, tools
- [ ] ASE registry / store live tests
- [ ] Watchers (claude-code hooks, universal ase-watch) live tests
- [ ] ase-wrap shim live tests
- [ ] Native app functional test (rail, hover, detail, library, eyes)
- [ ] Focus engine tests vs installed terminals/apps
- [ ] Resume engine tests for closed sessions
- [ ] Edge case / adversarial registry + prefs + history tests
- [ ] Open-source readiness audit (secrets, user paths, portability)

## Findings

_(accumulating — findings are appended as discovered with severity)_


---

# SECTION 1 — Baseline verification (2026-08-18 23:10)

| Suite | Result | Notes |
|---|---|---|
| Swift unit tests | 26/26 PASS, 7 suites, 0 failures | `swift test --package-path app --scratch-path ~/Library/Caches/Perch/build` |
| Adapter python tests | 19/19 PASS | `test_ase_emit.py` (4) + `test_ase_watch.py` (15) |
| Geometry checks | 153/153 PASS | `tools/perch-dev check` |
| Prototype build | **FAIL first attempt** | `npm ci` cannot work: **no `package-lock.json` is committed** in `prototype/`. See OPEN-SOURCE READINESS #1. |
| git status | clean at 4211217 on feature/unified-native | |

# SECTION 2 — Static code review findings (Swift app)

## High
- **H-APP-1 (SessionStore.swift:178-184, 229-238):** Unreadable/malformed registry file is indistinguishable from a deleted one. A single decode failure tick marks a LIVE session `ended` ("registry entry removed"); when the file parses again it resurrects and can re-fire needs_input emphasis/notification. Needs runtime reproduction → queued.
- **H-APP-2 (Focus.swift:281-310, Resume.swift:63-81, called from RailWindow.swift:1062-1073):** Open Session / Resume run AppleScript + subprocesses synchronously on the main thread. A consent dialog (-1743), busy Terminal, or slow `.zprofile` (Resume spawns `/bin/zsh -lc` per executableExists check!) freezes the whole island incl. the 15Hz hover poll. Needs runtime reproduction → queued.
- **H-APP-3 (Focus.swift:298-310):** stderr pipe never drained while reading stdout to EOF — a chatty child (>64KB stderr) deadlocks the main thread forever.

## Medium
- **M-APP-4 (SessionStore.swift:248-271):** No event-ordering guard — an older-ts event silently overwrites newer state (no `f.ts >= old.ts` check). Violates "consumers show the newest one".
- **M-APP-5 (SessionStore.swift:185):** Missing/malformed `ts` parses as age 0 (maximally FRESH) — escapes all abandonment tiers (6h/20min/24h). A dead emitter's `needs_input` with bad `ts` stays on the rail forever. Fallback should be maximally old.
- **M-APP-6 (SessionHistoryStore.swift:308-309):** `Dictionary(uniqueKeysWithValues:)` over `transcriptPath` fatal-errors on duplicate keys → full app crash on 60s refresh if two cache records ever share a path. Fix: `init(_:uniquingKeysWith:)`.
- **M-APP-7 (RailWindow.swift:1045-1054 + UnifiedOverviewView.swift:22-47):** `panelHeight` caps at 420pt "so the overview scrolls" — but there is NO ScrollView in the overview. ≥7 rail records → bottom rows clipped AND unreachable; hover still maps to clipped sessions (ghost hover targeting).
- **M-APP-8 (SessionHistoryStore.swift:164-168 vs Models.swift:153, SessionStore.swift:274):** Pinning floats sessions to top and re-sorts the pinned group by lastUsed — contradicts documented "slots NEVER reorder/compact" invariant. Needs product decision (document rule or fix).
- **M-APP-9 (SessionHistoryStore.swift:95-98,198-254):** `mergeLive` re-encodes and atomically rewrites ALL of history.json on every slots emission (up to ~1Hz steady state) — uncoalesced disk churn.

## Low
- **L-APP-10** (RailWindow.swift:697-706): screen-parameters observer token discarded — never removable.
- **L-APP-11** (SessionStore.swift:164-175): `retired` dict grows unboundedly forever.
- **L-APP-12** (IconMenu.swift:105-113): untracked 150ms menu-close Task — second right-click within window: stale close-task unpins island under the new menu.
- **L-APP-13** (RailWindow.swift:857-881): `slotUnderCursor` assumes rail pitch in library mode → wrong hover row targets/cross-highlight in library.
- **L-APP-14** (RailWindow.swift:548-549): `PERCH_SCREEN=built-in` identifies main display (menu-bar screen), not necessarily built-in panel.
- **L-APP-15** (SessionStore.swift:54,290,288): `onNeedsInput` hook never wired; and `maybeNotify` fires on med+high — spec says med = "only if user asked". Gate needed if ever wired.
- **L-APP-16** (Focus.swift:262-266, Resume.swift:35-36): async `NSWorkspace.openApplication` result ignored but success reported optimistically — violates "never fails silently / always reports outcome".
- **L-APP-17** (Focus.swift:69): `vscode://file/\(handle.id ?? cwd)` built without percent-encoding — paths with `?`, `#`, `%`, unicode misparse.
- **L-APP-18** (Focus.swift:212): tmux `<socket>:<pane>` split on first `:` breaks for socket paths containing colons.
- **L-APP-19** (SessionStore.swift:285-291): snooze expiry rejoins attention queue silently (no re-pulse) — deliberate? needs product note.
- **L-APP-20** (Models.swift:170-172): stale-working threshold is 90s, spec default is 60s — undocumented divergence.
- **L-APP-21** (SessionHistoryStore.swift:689-701): transcript first-line >8MB → session silently dropped from history; Focus.swift:195 apple-terminal bridge only scans processes whose comm contains "claude" (Codex/Amplifier old-format handles never resolve a tty).
- **L-APP-22** misc: SessionStore silent mkdir failure (blank app, no log); orphaned .tmp on repeated replaceItemAt failure; NOTES.md alias-key doc drift; overview recently-closed computed prefix(3) rendered prefix(2); native (non-manual) titles bypass 48-char clamp (capped at 180 only).

## Swift test coverage gaps (no tests at all)
- SessionStore abandonment tiers, kill(pid,0) liveness, retirement/resurrection, pruneEnded, malformed-file path.
- Prefs icon/alias priority + pin round-trips + v1→v3 migration.
- RailWindow geometry functions (collapsedHeight/panelHeight/slotUnderCursor) rely solely on external perch-check.
- Focus escape()/tmux split/-1743 handling; Resume AppleScript quoting edge cases.
- Handle.isLocal / processAlive EPERM semantics; ISODate parsing; malformed SessionFile decode.

# SECTION 3 — Static code review findings (adapters, shim, tools)

## High
- **H-ADP-1 (adapters/claude-code/uninstall.sh:27-31):** uninstall RESTORES `settings.json.perch-backup` over live settings → silently reverts ALL user changes made to ~/.claude/settings.json since install. Surgical removal path only runs when no backup exists (i.e. almost never). DATA LOSS for user config.
- **H-ADP-2 (tools/perch-check:191,387, tools/perch-bezel:137):** `pkill -f ".build/debug/Perch"` matches the installed LaunchAgent path too (`.` matches `/`). Running checks/bezel kills the real app; launchd KeepAlive respawns it mid-test > 1 instance visible/pixel probing polluted; user's app flaps whenever QA runs. → runtime-verify queued (count pgrep during a check run).
- **H-ADP-3 (adapters/universal/ase-watch:971-975 vs 1020-1027):** session cap (--max 12) boundary flap: 13th live session alternates capped→spurious `ended` + uncapped→re-`spawned`. Rail flickers exactly when fleet is busiest. → runtime reproduction queued.

## Medium
- **M-ADP-4 (adapters/claude-code/ase-emit.sh:57-61):** whole hook payload exported as env var `STDIN_JSON` to python child — macOS kern.argmax (~1MB shared) overflow → exec fails → `|| true` swallows → ALL events silently dropped for that session turn, no log.
- **M-ADP-5 (ase-emit.sh:144):** Stop-hook summary prefers `last_assistant_message` — not present in real Claude Code Stop payloads; test passes only because the test injects the fictional field. Also Stop maps to `done` where spec's own example says turn-complete is `idle`.
- **M-ADP-6 (install.sh:24):** `PermissionRequest` hook registration not verified against shipped Claude Code — if unsupported, high-priority path silently degrades to Notification-based med.
- **M-ADP-7 (ase-emit.sh:212-249):** liveness `handle.pid` = TOPMOST tty ancestor (often the shell) — dead claude with open terminal still alive → a `needs_input` can linger 6h for a dead agent. shim/ase-wrap instead uses its own pid (honest). Document or fix.
- **M-ADP-8 (ase-watch:840-846 + 914):** `owns()` returns True on corrupt/unparseable file → derived watcher clobbers hook-owned files; and `timestamp_needs_correction` uses raw unsanitized session id → path traversal read primitive (`..`) fed by harness data.
- **M-ADP-9:** `owns()` check→write TOCTOU window (852 vs 894); watcher-emitted `ended` gets `ts=now` (fresh) although real last event long ago (documented; acceptable but noted).
- **M-ADP-10:** stale compiled `__pycache__/ase-watch.cpython-311.pyc` in repo dir — import caching hazard.

## Low
- **L-ADP-1:** ase-emit read path doesn't sanitize session id, write path does — previous-summary memory breaks for non-uuid ids; read-side `..` traversal (read-only).
- **L-ADP-2:** unparseable hook payloads all land in shared `unknown.json` churned by every session.
- **L-ADP-3:** Codex `_recover` I/O amplification on watcher restart (up to ~127MB reads per restart; KeepAlive crash loops replay it). No sqlite fallback at all for Codex state.
- **L-ADP-4:** Claude Desktop discovery assumes `root/*/*/local_*.json` depth — silent zero-sessions on layout change; whole-file json.load per 2s per session.
- **L-ADP-5:** opt-in ClaudeCode harness counts agent-*.jsonl subagent transcripts as sessions.
- **L-ADP-6:** perch-check writes fixed world-readable /tmp files — multi-user disclosure + concurrent-run collisions.
- **L-ADP-7:** plist heredocs don't XML-escape $HOME paths (username with `&` or `<` → malformed plist; fails loudly).
- **L-ADP-8:** uninstall paths leave orphan runtime copies in ~/.agents/bin; universal uninstall hint misses claude-desktop/ase-wrap.
- **L-ADP-9:** ase-wrap summary cap 120 chars vs spec ~80.
- **L-ADP-10:** ase-wrap has no TERM trap → `kill <wrapper>` skips `ended` (consumed via abandonment; enhancement).
- **L-ADP-11:** Cursor detection relies on TERM_PROGRAM values that forks vary.
- **L-ADP-12:** `perch-dev install` requires a full swift build before adapters can be installed — fresh-clone adapter-only install blocked if no CLT.

## Adapter test gaps
- ZERO tests for shim/ase-wrap (args, heartbeat, zombie reap, exit codes, failed-on-nonzero).
- ZERO tests for install/uninstall scripts (idempotency, H-ADP-1 regression, idempotent reinstall, repo-move migration).
- ase-emit: no malformed/empty/oversized-stdin, unknown hook names, unicode/emoji prompts, socket path, unknown.json, sanitizer mismatch, handle derivation, no-python path tests.
- ase-watch: no ownership-refusal (M5), cap-flap (H3), ProcessIndex parsing, ClaudeCode/ClaudeDesktop harness paths, state round-trip, rotation/truncation, >64MB recover-cap tests.
- No event-schema conformance test (required fields, no extra fields per spec §2).

# SECTION 4 — Live-reproduced bugs (this machine, tonight)

## BUG-LIVE-1 (HIGH, reproduced): watcher falsely ends ACTIVE Amplifier sessions — then fake-respawns them
- Observed live at 03:18:02Z: the registry flipped THIS actively-running conversation (bf16155e) to `ended` with "session idle, closed by watcher", then back to `working` at 03:20:20Z with a fresh synthetic `spawned`. Tile flapped while the session was working.
- Root cause (adapters/universal/ase-watch): `TAIL_BYTES = 128*1024` (line ~64); `Amplifier.observe()` returns None when the 128KB tail contains no mapped lifecycle event (line ~480). MAP covers only 11 Amplifier event types; big `tool:post`/`llm:response` records (observed single records up to 285KB) mean real transcripts have 145KB–348KB "dead zones" (11 in this session's transcript alone). 
- `cycle()` (lines ~1019-1027) treats unobservable == dead and emits synthetic `ended` with wall-clock ts (mtime=0 → now_iso()), pops state. Next cycle with a mapped event re-emits fake `spawned` → noisy `ended`/`spawned` spam on the rail.
- The only safety net (ProcessIndex.command_mentions) can't fire: the running amplifier process argv contains NO session UUID; and the process check is only consulted on the mtime-stale path, never on the obs-is-None path.
- Silent: nothing in ase-watch logs around the event (no non-verbose logging of synthetic retirements).
- Edge: if re-observation lands when tail's last mapped event is `session:end`, session is silently suppressed forever (first-sighting on `ended` is skipped).
- Fixes suggested: cache last-known state per path (Codex harness already does this via _stream_cache); don't retire when mtime is fresh but observe()==None; adaptive tail expansion (mirroring Codex._recover); log synthetic retirements with reason.

## BUG-LIVE-2 (informational): 4-day-old needs_input still in registry (ee6d4295, claude-code, 2026-08-14)
- Exceeds the 6h abandonedAfterAsk tier — need to verify whether the live app shows it (pid-liveness may keep it, or the app shows dim-ended). Verify against screenshots: if displayed as needing attention, app violates its own abandonment rule; if hidden, OK.

## BUG-LIVE-3 (low, observability): ase-watch.err.log contains old TCC "Operation not permitted" errors from an earlier install that ran from the iCloud repo path — install.from-repo run produces TCC denials; install flow should always run runtime copies from ~/.agents/bin.

## Correction to Section 1 finding
- prototype/ has ZERO npm dependencies; `npm run build` is `node --check app.js && node verify.mjs` and works WITHOUT npm install. The earlier npm-ci failure only reflects the absence of a package-lock.json. Severity: trivial (doc-level; optionally commit a lockfile for reproducibility).

# SECTION 5 — Headless live-test results (console LOCKED all night so far; pixel-verified UI tests deferred to auto-run-on-unlock battery)

## Adapter/shim live tests (ASE_HOME-sandboxed, never touched the real registry)

| # | Test | Result |
|---|---|---|
| T1 | ase-emit: SessionStart/UserPromptSubmit/PermissionRequest/Stop with hostile chars (emoji, unicode, quotes, $vars) | PASS — valid v1.1 events, handles/timestamps correct |
| T2 | ase-emit: 1.8MB payload | **FAIL — event silently lost (exit 0, no registry write, no log). M-ADP-4 CONFIRMED** (env-var exceeds kern.argmax → exec fails → `|| true` swallows). Real-world trigger: very large prompts/tool_input in a Claude hook payload |
| T3a | ase-emit: malformed JSON stdin | PASS (falls into unknown.json bucket, exit 0) |
| T3b | ase-emit: session_id `../../../tmp/evil` | PASS on write side (sanitized to `tmpevil`); note L-ADP-1 read-side remains unsanitized (read-only traversal) |
| T4a | ase-wrap success path | PASS — exit passthrough, valid schema. (Note: this Mac lacks /bin/true — initial 127 was machine quirk, honestly reported) |
| T4b | ase-wrap exit-42 passthrough → `failed` then `ended` | PASS |
| T4c | ase-wrap kill -9 mid-run → no `ended` | PASS (documented L-ADP-10: abandonment rescues) |
| T5a | ase-watch vs CORRUPT registry file for a real session id | **FAIL — watcher CLOBBERED the file with its own amplifier event. M-ADP-8 CONFIRMED** (owns() returns True on unparseable file, violating spec's leave-it-alone rule) |
| T5b | ase-watch vs valid file claiming agent=claude-code | PASS — ownership respected, not overwritten |
| T6 | claude-code install → user edits settings.json → uninstall | **FAIL — post-install edits DESTROYED (settings.json reverted to perch-backup). H-ADP-1 CONFIRMED** |
| T7 | `pgrep -f ".build/debug/Perch"` (the pattern perch-check/perch-bezel pkill) | **matches installed LaunchAgent pid; AND the live app's launchtime (23:10:31) proves the check run pkilled & respawned the user's app. H-ADP-2 CONFIRMED both statically and historically** |

## Open-source readiness quick scan
- **NO LICENSE file** — must add before GitHub publication (blocking-ish).
- Hardcoded full-name paths `/Users/GabrielJabbour/dev/...` in SessionStore.swift:469 & SessionHistoryStore.swift:279 — demo/scenario-only data, but scrub or parameterize before publishing.
- PROJECT.md/repo-path mentions the user's home path (docs-only, harmless but noisy).
- No secrets/API keys/tokens found in tracked files. `.gitignore` covers .DS_Store, app/.build, __pycache__ — GOOD.
- Prototype: no package-lock.json (harmless: zero deps; `npm run build` works without install).
- Documentation hygiene: BACKLOG.md / NOTES.md contain internal provenance notes (fine to keep; consider cleaning the tone). QA-REPORT.md (this file) should be excluded or kept deliberately.

## Environment note
- The PyObjC/Quartz modules are NOT available on the system python; the machine's on-PATH `python3` is the known broken 0-byte homebrew stub — Perch's adapters correctly probe python by output. This machine masking is why `ase_find_python` exists; test that path explicitly for other users.

# SECTION 5 — Headless live-test results (runtime reproductions)

## Emitter: ase-emit.sh (Claude Code hook adapter) — sandboxed via ASE_HOME
| Test | Result |
|---|---|
| SessionStart/UserPromptSubmit/PermissionRequest/Stop normal flows | PASS — schema-valid atomic registry writes, correct event mapping |
| Hostile payload (emoji, unicode, quotes, $vars) | PASS — correctly JSON-escaped |
| 1.8MB hook payload | **FAIL — M-ADP-4 CONFIRMED**: exit 0, event silently LOST (env-var transport exceeds kern.argmax, `|| true` swallows). Real-world: giant prompts/tool_input drop ALL events for that hook fire. Fix: pass payload via stdin/temp file. |
| Malformed JSON payload | PASS (lands in unknown.json) |
| Path traversal session_id `../../../tmp/evil` | PASS on write side (sanitized to `tmpevil.json`) |

## Emitter: shim/ase-wrap — sandboxed via ASE_HOME
| Test | Result |
|---|---|
| Success path (`sleep 1`) | PASS — exit 0, schema-valid, honest handle w/ pid |
| Failure path (`exit 42`) | PASS — exit 42 passthrough, `failed`+`ended` emitted |
| Wrapper killed -9 mid-run | PASS — no `ended` (documented; consumers use abandonment) |
| NOTE: this Mac is MISSING /bin/true (!) — first success test failed with honest 127 passthrough. Perch scripts don't use it. Machine quirk worth noting for CI. |

## Watcher: ase-watch — sandboxed via ASE_HOME (reads real transcripts)
| Test | Result |
|---|---|
| Ownership: VALID file claiming agent=claude-code | PASS — watcher refused to overwrite |
| Ownership: CORRUPT/unparseable hook-owned file | **FAIL — M-ADP-8 CONFIRMED**: watcher treated corruption as "mine" and clobbered it with its own amplifier event |
| Session cap (--max 4 with 22 live) | cap announced correctly ("capping 22 live sessions to 4"); inter-cycle state flap (H-ADP-3) requires a long-running process to reproduce — static analysis stands, partial evidence only |
| **BUG-LIVE-1 amplified**: this session (bf16155e) ended@03:18 then fake-respawned@03:20 while actively working. Root cause: 128KB tail window vs Amplifier records up to 285KB → `observe()`==None → retire-with-wall-clock-ts. HIGH severity: recurring tile flapping during the busiest turns. Fixes listed in BUG-LIVE-1. |

## App: SessionStore end-to-end via sandboxed instance (ASE_HOME + winlist bounds telemetry)
| Test | Result |
|---|---|
| Fresh working session injection | PASS — panel H 222→267pt within ~3s (1s poll) |
| **H-APP-1 runtime confirm**: corrupt a tracked session's registry file | **FAIL — CONFIRMED**: panel shrank to 222 within 3s: **a single malformed JSON frame instantly removes the live session (marked ended/"registry entry removed")**. Restoring the file resurrects it at t≤3s — so at scale this produces ended/spawned tile flapping + spurious re-pulse/re-notification per needs_input resurrection |
| Slot-count scaling: 30 concurrent live sessions | PASS geometry — panel H=1014pt (screen 1117) |
| 45 concurrent live sessions | **PARTIAL FAIL — rail caps at H≈1053pt; 45 tiles × 30pt = 1350 > 1053 → bottom tiles CLIPPED/LIKELY UNREACHABLE in collapsed rail** (same class as M-APP-7: overview caps at 420pt with NO ScrollView — rows beyond cap invisible AND unclickable, but hover still targets them) |
| PERCH_PREFS corrupt file | PASS — app survives, uses in-memory defaults (no crash) |
| PERCH_PREFS malformed-shape JSON | PASS — survives |
| Real app RSS | ~216MB resident (baseline; leak check pending a second sample) |
| Hardcoded full-name paths | Only in demo/scenario data paths (SessionStore.swift:469, SessionHistoryStore.swift:279) — cosmetic, scrub before release |

## Focus engine primitives
| Test | Result |
|---|---|
| Apple Terminal tty enumeration (Focus's exact AppleScript) | PASS on this machine — 0.46s, ttys003 class answers. H-APP-2's main-thread hang vector remains real ONLY for first-run machines without granted Automation consent (consent dialog → synchronous main-thread NSAppleScript) and for Resume's per-check `/bin/zsh -lc` login-shell spawning |
| tmux | no tmux server running; Focus tmux path statically reviewed (L-ADP-18 colon-split bug stands) |
| Ghostty | installed but NOT in ASE kinds — sessions under Ghostty degrade to `tty` kind (no scriptable bridge) → focus falls to "copied path to clipboard". Expected/known, note in docs for open-source users. |
| iTerm2 | not installed here — iTerm focus path untestable on this box tonight |

## Install/uninstall (sandboxed HOME)
- **H-ADP-1 CONFIRMED live**: install → user edits settings.json → uninstall ⇒ user edits DESTROYED (restored from .perch-backup). Data-loss class for user config.
- **H-ADP-2 CONFIRMED live**: perch-check's `pkill -f ".build/debug/Perch"` matches the installed LaunchAgent binary (pgrep matched running pid). The live app was killed & respawned by tonight's `perch-dev check` run (pid 7121 lstart = same minute as the check run) — plus KeepAlive can respawn it mid-scenario, polluting optical probing.

## Open-source readiness
- **NO LICENSE file** — blocker for "open-source project" publication. Pick one (MIT typical) before pushing.
- No secrets/tokens found in tracked files.
- PROJECT.md embeds the user's home path (docs-only; acceptable but scrub-friendly).
- Fresh-clone build+test validation: RUNNING (see Section 6 when complete).

## Fresh-clone validation
- `git clone file://...` to /tmp + `git checkout feature/unified-native` + `tools/perch-dev build` + full `swift test` from the clone: **PASS — 26/26 tests, exit 0. The project IS relocatable; nothing depends on the iCloud path.**

## New finding (LOW): perch-check display enumeration while console is locked
- `tools/perch-check` (and `perch-bezel`'s cursor warp) call `displays()` which returns [] while the console is locked → raw `ValueError: min() arg is an empty sequence` traceback instead of a friendly error. Exit-code contract is ambiguous in pipelines (traceback to stderr; nonzero only if python exits uncaught — it does, but scripts chaining `| tail` see tail's status). Cosmetic/ergonomic — but add a guard for CI use on headless agents. The fresh-clone relocation check itself (apk side) must be re-run post-unlock to fully confirm relocation of scenario tooling; that rerun is queued in the unlock battery.

## Runtime environment facts
- Console became locked at ~23:2x (display asleep, UserIsActive=0). Screenshots while locked capture only the lock-screen wallpaper (no menu bar, no app windows, incl. Perch's statusBar-level panel).
- An "unlock watcher" (pid-file /tmp/perch-qa/) polls IOConsoleLocked every 60s for up to 11h; on unlock it automatically runs: baseline/hover/collapse/click screenshots + dark-band pixel probes + perch-bezel optical run + fresh-clone check rerun. Artifacts land in ~/Desktop/perch-shots/ and /tmp/perch-qa/visual/.
- This Mac has NO /bin/true (unusual); no Perch script depends on it. System python3 on PATH is the known 0-byte homebrew stub; Perch's adapters correctly probe by output — that defensive design WORKS and should be kept/documented for open-source users with similar setups.

---

# SECTION 6 — Interim midnight snapshot (00:22, auto-updated at dawn)

## What ran while console was briefly unlocked (00:14)
- Visual battery v1 executed (hover warps at two y-positions, captures). Coarse pixel-probe was inconclusive for expansion (locked-adjacent noise); battery v2 with region pixel-diff armed for next unlock.
- Click test did NOT execute (swift helper compile bug in battery v1 — fixed; precompiled for v2).
- perch-bezel run: exit 1 — **1 of 8 strobe samples showed the island briefly off the bezel at the 180ms mark (luma 19→50)**. Ambiguous: console re-locked mid-run; needs verification while console stays unlocked (battery v2 re-runs bezel).
- Fresh-clone `perch-dev check` rerun post-unlock: **153/153 PASS** — relocation of the verification tooling confirmed.
- Live registry: this session stays correctly `working`; earlier false `ended` residue eliminated for now (will recur during big-output turns until BUG-LIVE-1 is fixed).

## Pending verification (auto-runs on next unlock, else manual)
| Item | Tool | Status |
|---|---|---|
| Hover → island expands (pixel-diff verification) | warp + diff.py | armed (battery v2) |
| Collapse after cursor leaves | warp + diff.py | armed |
| Click cube → pin/detail (AX event ingestion) | click binary | armed |
| perch-bezel 1/8 detached sample re-check | perch-bezel | armed |
| Open Session end-to-end click (Focus) | manual only | needs a human click on the Open Session button; primitives verified instead |
| iTerm2 focus path | n/a | iTerm2 not installed on this machine |
| Rename/pin/library UI flows | unit-tested; live needs clicks | partial |

## App health snapshots
- Real app RSS: 216MB (23:41) — but note the process was pkilled/respawned by tool runs (H-ADP-2); current instance 32.9MB fresh. A same-process 2h delta wasn't measurable due to the self-inflicted kill. Conduct on a day without QA runs.

## Visual battery v2 results (04:38, console briefly unlocked)

- Panel located live (bounds x=1196..1728pt flush-right, y=508..826pt — rail active with live fleet).
- **FINDING BUG-VIS-1 (HIGH, visual regression, reproducible):** perch-bezel strobe shows the island **leaves the bezel mid-expansion**: run v1 had 1/8 samples DETACHED (180ms, luma 19→50), run v2 had 2/8 DETACHED (140ms luma 35, 180ms luma 43). BACKLOG documented this exact failure class previously fixed to 0/8 — the fix has REGRESSED on the current build. The island gaps off the screen edge for ~40-130ms during halfway expansion. Needs investigation in RailWindow expansion animation (container vs island spring mismatch class).
- Hover-synthetic-warp (single warp + mouseMoved) did NOT visibly expand the island (0.00% region diff over 111k sampled pixels). Yet bezel's continuous cursor drive DOES trigger expansion (the DETACHED samples prove the island animates). Hypothesis: hover detection is edge-triggered on motion events rather than position-poll, or requires sustained movement. Battery v3 (continuous-motion sweep) distinguishes. If v3 shows expansion only with continuous motion, file as a UX bug: "island ignores a parked cursor hovering over it".
- Click DID produce a tiny UI change (77 changed px at pt (1489..1494, 583..599) — inside the expanded-surface region) — the click path executes, but without hover expansion the target was likely the collapsed surface; inconclusive for detail-pinning flow. v3 re-tests after sweep-hover.
- Side-effect from H-ADP-2 observed again: bezel run pkilled the app; launchd respawned it (pid 32957→23899) mid-flow.

## Memory stability (resolved)
- RSS tracked every 2min: 189→272→306MB climb in first ~40min post-respawn, then PLATEAU and slight decline (295-306MB range at 04:35). Conclusion: NOT a leak — plateau reached. No action needed; monitor across long real-world sessions >12h.

# SECTION 7 — Visual/interaction verification (from unlock-window batteries)

Setup: console locked most of the night; an "unlock watcher" auto-ran scripted batteries the two times the console unlocked (04:38 and 06:45). Cursor warps via CGWarpMouseCursorPosition + CGEvents; verification by full-screen capture region pixel-diffing (sips→BMP parser), window-bounds telemetry via CGWindowList, and perch-bezel optical strobing.

## Verified working
- **Panel geometry**: window bounds X=1196, W=532 → flush right edge (1201+532-…=1728). Layer statusBar, onscreen, one instance. Panel frame is static while content animates (invariant #2 honored in all observed runs).
- **Hover-expand + collapse**: pixel-verified — between expanded and collapsed captures, 10.37% of the overview region changed, with the changed bbox (px (2832,1038)-(3298,1558)) exactly inside the expansion zone; collapsed captures differ 0.00% pairwise. Expand-on-hover and collapse-on-leave functional.
- **Click**: a click on the island produced a stable state change (77px patch in the detail zone, pt ~(1489,583)) and the surface STAYED pinned across the 2h between batteries (baseline of v3 at 06:45 was still expanded from v2's 04:38 click) — pin-on-click holds state as designed. Rename/detail content not pixel-verifiable headlessly (text in screenshots: shots available for human review at ~/Desktop/perch-shots/).
- **Slot injection responsiveness**: fake session visible in ≤3s (1s store poll), matches design.
- **Stress geometry**: 30 live slots → panel H=1014; 45 slots → H=1053 caps; note collapsed-rail clipping below.

## Visual findings
- **BUG-VIS-1 confirmed 3× (bezel runs 23:59, 04:38, 06:45): island briefly off the bezel mid-expansion at t≈140-180ms (luma 19→35-50).** Third reproduction makes this solid, not a fluke of one locked-adjacent run. The bezel tool also emitted "island and desktop too similar" — suggesting the midnight wallpaper reduces probe confidence; recommend re-running `tools/perch-bezel` daytime with a contrasting wallpaper to lock severity. Interim severity: HIGH-conditional (real regression vs the documented 0/8 fix).
- Single cursor warp jump onto the island did not expand (v2, 0.00%), while continuous-motion sweep did keep it expanded (v3). Combined with pinned-state carry-over, hover semantics need one human pass to enumerate exact cases (parked cursor vs jump). LOW-mid UX risk.

# SECTION 8 — FINAL VERDICT & SHIP CHECKLIST

## Summary counts
- Builds: native app ✅, prototype ✅, fresh-clone relocation ✅ (build+26/26 tests+153/153 geometry from a clean clone at a different path).
- Existing suites: 26/26 Swift, 19/19 python adapters, 153/153 geometry — all green (twice, incl. post-unlock rerun).
- Runtime-verified bugs: 7 (BUG-LIVE-1, H-APP-1, M-ADP-4, M-ADP-8, H-ADP-1, H-ADP-2 + bezel regression BUG-VIS-1).
- Static-review bugs: ~35 across app/adapters/tools (see Sections 2-3), with severities and file:line.

## Must-fix before public release (blockers)
1. **NO LICENSE file** — repo cannot be meaningfully open-source without one.
2. **H-ADP-1 data loss**: uninstall clobbers user's ~/.claude/settings.json edits made after install (restore-backup design flaw). Fix: always surgical removal; backup only for the installed hooks block.
3. **BUG-LIVE-1 (the one users will FEEL)**: watcher false-`ends`/fake-`respawns` Amplifier sessions during large-output turns (128KB tail window vs 285KB records). Tile flapping during the busiest work. Fix: cache last state per path (Codex harness already does exactly this) + never retire when mtime is fresh + log synthetic retirements.
4. **H-APP-2 main-thread blocking on Open Session/Resume**: fresh machines without Automation consent (or slow `.zprofile`) freeze the island. Move to background queue + async completion.
5. **M-ADP-4 silent event loss on >~1MB hook payloads** (env-var transport). Pass payload via stdin/tempfile, keep fail-open.

## Should-fix before release (high-value)
- H-APP-1 resurrect-after-corrupt-frame flapping (distinguish unreadable vs gone).
- M-APP-7 / collapsed-rail clipping at 45 slots (no overview ScrollView despite the comment claiming one; ≥420pt cap).
- H-ADP-2 perch-check/perch-bezel pkill pattern kills the user's real app (impolite for OSS users running tests).
- M-APP-6 history.json duplicate-transcriptPath fatal crash; M-APP-5 bad-`ts`-means-FRESH inversion; M-APP-4 missing ts-ordering guard.
- Scrub hardcoded full-name paths in demo data (SessionStore.swift:469, SessionHistoryStore.swift:279); .gitignore is otherwise good; no secrets found.
- perch-check: friendly error when displays() is empty (locked/headless CI).

## Product decisions flagged (not necessarily bugs)
- M-APP-8 pin-floats-to-top contradicts documented "slots NEVER reorder".
- L-APP-15 maybeNotify fires for med-priority needs_input although spec says med = opt-in only (currently dead since onNeedsInput is unwired — decide before wiring).
- L-APP-19 snooze expiry rejoins silently; L-APP-20 90s vs spec 60s stale threshold.

## Memory
- RSS: 216MB→306MB over ~2h with ~19-session fleet, then plateau and mild decline (295MB at 04:07). No leak evidence over ~4h observation; sample again over a real day.

## What was NOT verifiable tonight (needs a human / different machine)
- iTerm2 focus path (not installed here); Apple Terminal + tmux paths verified at the primitive level only (Visual Studio Code window-raise semantics untested); Ghostty sessions lack a handle kind entirely (docs gap for OSS users).
- Text-level UI correctness (rename flow, 48-char clamp UX, See-all library browsing, eye animations, reduced-motion) — needs interactive human QA with the app; the harness cannot read SwiftUI text off-screen reliably tonight.
- perch-bezel under a contrasting daytime wallpaper (recommended re-run).

## Artifacts
- Screenshots: ~/Desktop/perch-shots/ (w*/v*/x* series + bezel imagery)
- Logs/probers: /tmp/perch-qa/ (visual batteries, RSS curve, test harnesses)
- All sandboxed emitter/app tests used ASE_HOME/PERCH_PREFS redirection; the user's live registry, prefs, and harness transcripts were never mutated (fake entries were removed).
---

# SECTION 9 — Fix round 1 (2026-08-19 evening, branch fix/qa-round-1)

The builder session's transcript (codex 01a015e3) was mined for intent before
fixing anything, settling the open product questions:

- **BUG-LIVE-1 (Amplifier watcher false-end):** already fixed by the builder
  session's `f29efa4` (stream cache) — verified present at the fix branch base.
- **M-APP-8 pin ordering:** transcript intent recovered — live rail order must be
  STABLE (pins affect visibility, not position). The float-to-top in railRecords
  was implementation drift. NOW FIXED (liveOrder-only sort).
  **REVERSED 2026-08-19 by owner report:** the control is labelled "Pin to top" and
  is expected to move the cube to the top, with the aligned overview row following
  it. Pins now sort first in `railOrder`; unpinned cubes still keep their stable
  appended order relative to each other. The transcript intent was wrong about what
  the owner wanted, not about what the code did. Guarded by
  `RailEligibilityTests.testPinnedRecordsSortToTheTop` and
  `testUnpinnedCubesKeepTheirRelativeOrder`, so this cannot silently drift back.
- **M-APP-7 overview scroll:** intent (a) — internal scrolling — per transcript; the
  ScrollView was lost in the aligned-overview refactor. NOW RE-ADDED, with
  scroll-offset-aware hover targeting (right-click/hover stay correct when the
  roster is scrolled).
- **Stale 90s vs spec 60s (L-APP-20):** deliberate tolerance — left as-is, noted.
- **Snooze silent rejoin (L-APP-19):** deliberate calm — left as-is.
- **maybeNotify med/high gate (L-APP-15):** onNeedsInput remains unwired (CardPanel
  from an older design); left unwired deliberately. Not wired to notifications.
- **Fixed and verified with repro replay:**
  - H-APP-1 present-but-unparseable registry frames no longer end live sessions
    (seen is keyed by filename). Regression test added.
  - M-APP-4 older-ts events can no longer overwrite newer slot state. Test added.
  - M-APP-5 malformed ts is maximally old (falls into abandonment) instead of
    maximally fresh. Test added.
  - M-APP-6 history-cache duplicate transcriptPath can no longer crash the app
    (uniquingKeysWith).
  - H-APP-2/H-APP-3/L-APP-16 Open Session + Resume now run off-main with honest
    async outcomes (immediate ack + real result); Focus shell() drains stderr
    (no more silent main-thread deadlock); openApplication reports real failures.
  - M-ADP-4 hook payloads >1MB survive (payload via mktemp file, env fallback).
  - M-ADP-8 watcher refuses to clobber present-but-corrupt registry files; the
    timestamp-correction path is sanitized (no id-based path traversal).
  - H-ADP-1 uninstall never restores the stale install-time backup over current
    settings; surgical removal only; post-install user edits survive (verified).
  - H-ADP-2 perch-check/perch-bezel unload the LaunchAgent for the run instead of
    pkilling the live app (KeepAlive fight ended); locked/headless consoles get a
    clear error instead of a traceback. Verified live: agent restored after runs.
- **Scrub:** demo/sample data no longer embeds the builder's home path.
- **Test totals after the round:** 29/29 Swift (3 new), 21 adapter (17 watch + 4
  emit), 153 geometry checks, builds clean from a fresh clone.

## BUG-VIS-1 disposition (deliberately not guess-fixed)
Reproduces on this machine: DETACHED at 140-180ms mid-expansion (4 strobe runs,
1-2/8 samples each). Mid-course of the 0.28s expansion spring. BUT two confounds
make a code-blind change worse than the bug:
1. screencapture has a documented ~150-200ms capture floor, so "140ms" and "180ms"
   samples overlap in exposure; the pattern may be a measurement artifact (BACKLOG
   item 7 calls for sub-frame sampling for exactly this reason).
2. The weld guarantee is a 3-way interaction (static panel, top-trailing pin, no
   rotation) — every comment in that file is a scar from a regression caused by
   reasoning about it without the strobe.
Decision: leave geometry untouched tonight; build a real CGDisplayStream/sub-frame
sampling probe first (spec'd in BACKLOG item 7), then bisect if real.
If it reproduces on plain-colour wallpaper (kill the "island and desktop too
similar" warning), treat as HIGH.

## Remaining open items (owner awareness, not yet fixed)
- Resume's per-executable `zsh -lc` probe sources full login rc files; now off-main
  so it cannot freeze the island, but a hanging rc still delays resume outcome by
  seconds. Consider a non-login probe (`zsh -c`+which, or PATH scan).
- perch-check/perch-bezel create fixed-name /tmp files (L-ADP-6). Low severity;
  moved below the fold for this round.
- LICENSE file: owner DEFERRED 2026-08-19 — no license chosen yet, so the repo
  stays all-rights-reserved and cannot be made public until one is picked.
- Collapsed rail beyond ~35 live slots clips (screen-height cap). Overview now
  scrolls; the rail cube column itself does not. Rare in practice (emitter caps at
  12), but worth a product decision: cap rail N and push overflow into See all.
- iTerm2 focus path could not be runtime-verified tonight (not installed);
  Ghostty sessions remain clipboard-fallback (docs note needed for OSS users).
- Lockfile for prototype/ — decide commit-or-ignore (zero deps, so cosmetic).

## Changelog (fix/qa-round-1, in commit order)
- a7ac2f6 store guards: malformed frame, stale ts, bad ts, pin ordering, dup paths
- 384a4d8 adapters: payload tempfile transport; watcher ownership + traversal
- 76ded33 uninstall surgical-only; check tools stop killing the live app; headless guards
- d7cd8ff overview ScrollView + scroll-aware hover targeting
- e6360c5 async Open Session/Resume; stderr drain; honest app-launch results
- e757169 regression tests + demo path scrub
## Post-publication finding — closed (2026-08-19 22:2x)
**"Every new chat is titled 'Perch'"** — live diagnosis: a manual rename had been
stored at `cwd:/Users/GabrielJabbour` (folder-level alias), so every new session
opened from the home directory inherited it. There was also no UI affordance to
clear an alias, making it permanent. Fix: the stale alias was removed from
prefs.json (backup saved), and `Prefs.setAlias` now refuses to persist a rename
without a session identity — folder/project-level title aliases can never be
written by the rename flow again. Regression test added (30/30 pass).
## Product change (2026-08-19 22:35, night session)
**Alive-terminal sessions stay on the rail (owner decision).** Calm idle/done
sessions whose terminal is still open (honest handle.pid liveness) no longer age
off the rail at 24h — they persist as gray (idle/ready). Handle-less calm sessions
still age off (no proof of life). Verified live: a synthetic 26h-old idle session
with an alive pid stayed; killing the pid started the normal dim→gap fade.
Added the declutter verbs to the tile right-click menu: "Remove from rail" (calm,
non-pinned tiles only — hiding a needs_input tile would hide a debt) and
"Restore hidden sessions (n)". Hidden sessions remain searchable in See all.
---

# SECTION 10 — First-run onboarding (2026-08-20, night build)

Owner request: a full onboarding path — install from GitHub documentation plus a
first-launch in-app greeting that teaches the controls.

Shipped (commit follows this section): one new coordinator state `.welcome`
(pinned; hover cannot dismiss it; 'Got it'/close/Esc/cube-click/eyes-tap all exit
calmly), a two-page greeting rendered inside the existing expanded overview
envelope (253pt column, 132pt content budget at empty fleet — measured with a real
offscreen render at 131pt, NOT eyeballed), palette-accurate state legend, recall
via right-click the rail → "How Perch works" (new RailMenu with rail-level restore
of hidden sessions), Prefs v4 `hasSeenWelcome` with the migration rule "any
pre-existing prefs file = existing install" (so no current user sees it), and a
README restructure (Requirements incl. the 0-byte-homebrew-python trap + ASE_PYTHON
escape hatch, Install from GitHub, Your first session, Troubleshooting, Uninstall).
The tour is hard-suppressed under PERCH_SCENARIO/PERCH_DEMO so the geometry suite
is unchanged; `PERCH_WELCOME=show` forces it (documented knob; note: it marks seen
on exit by design).

Test status: 57/57 Swift tests (10 new: 4 coordinator transitions + 6 onboarding
prefs/copy-budget — the latter caught a real migration persistence miss during
build). 21/21 adapter tests unchanged. perch-check gained a `welcome` scenario
(flush/pinned/stable/no-clip) — rides one 3-line per-scenario env override;
existing 8 scenarios untouched.

**Console-locked caveat:** the builder ran under a locked console — pixel-level
verification runs (`perch-check` incl. the welcome scenario, `perch-bezel` smoke, a
real-capture of the greeting) are queued on an unlock watcher and land in
`/tmp/perch-qa/visual/` the moment the display wakes. Geometry was verified via the
app's own probe (edgeGap=0, 312×152, expanded-and-stable with cursor away), which
is the analytic layer — but the eyeball layer is pending, distinctive risk class,
flagged honestly.
## Onboarding copy revision (2026-08-20 morning, owner feedback)
Owner feedback: the greeting copy was over-compressed into fragments ("Open takes
you back."), not proper English — caused by a copy budget forcing single-line
strings. Resolution, owner-directed: the greeting gains its own 212pt envelope
(IslandMetrics.welcomeHeight — an explicit pinned surface like the library, not a
hover-overview growth), and the copy was rewritten as full sentences with context.
The element fit test (rendered fittingSize ≤ envelope) is the real gate; char caps
are advisory. perch-check: 158/158 including the welcome scenario (flush,
welcome-pinned, stable, no-clip). Battery v4 also landed overnight green:
bezel 0/8 detached, greeting flush and stable with cursor away.
## Greeting, grown for real copy (2026-08-20, owner directive "any size you need")
The greeting now teaches in three typed-out pages: what Perch is and the six
colors; every verb (hover, click, card, Open session, pin, replay, right-click,
See all); tidying (remove from rail, restore hidden, icons, rename, recall tour).
Larger type (16pt title / 11pt body), zero truncation, and the envelope follows
the copy — IslandMetrics.welcomeHeight = 228, sized by measuring the pages, not
the old empty-fleet budget. Rendered-fit test asserts every page stays within it
forever. 58/58 tests, 158/158 checks, live screenshot at
~/Desktop/perch-shots/onboarding-page1-new.png.
## Greeting sizing, final (2026-08-20, owner: expand to whatever size needed)
welcomeHeight now 320 with body 12.5pt / title 17pt. Pixel-measured on the live
surface: text renders within a ~310pt island with clear space at the bottom —
no more truncation (was ~218pt content in a 228pt shell). 58/58 tests; the
greeting sizing commits are 443a512 + f952e75. Console re-locked mid-verification;
perch-check rerun queued for next unlock.

---

# SECTION 11 — Adaptive sizing (2026-08-20, branch fix/adaptive-sizing)

Owner report: "on my friend's computer things were getting clipped and not fitting
properly", plus the right question — is the sizing model itself wrong, or does it
need small changes? Diagnosis first, then a scoped redesign. Three findings, all
reproduced on this machine before a line was changed.

## Finding 1 — a session card was sized by the FLEET, not by its content (shipped bug)

`UnifiedDetailView`'s envelope was `panelHeight(slotCount:)` — the height of the
OVERVIEW for the current rail. Measured with the real view:

| live cubes | envelope | card needs | result |
|---|---|---|---|
| 1 | 174pt | 222-252pt | clipped 48-78pt |
| 2 | 216pt | 222-252pt | clipped 6-36pt |
| 3+ | 258pt+ | 222-252pt | fits |

So a new user with one or two sessions opened a card and lost the bottom rows,
including **Open session**. It reproduced here too — the developer's rail simply
always had enough cubes to hide it. This is the friend's report.

## Finding 2 — the fit gate measured the copy UNWRAPPED

`testWelcomeViewFitsTheWelcomeEnvelope` called `NSHostingView.fittingSize` with no
width constraint, so SwiftUI laid the greeting out at its ideal single-line width:
804pt wide, 242pt tall. The island gives it 258pt, where the pages need
362/354/379pt. The gate under-reported by ~50% and therefore agreed with
`welcomeHeight` = 212, 228, 320 and 460 in turn — every one of which truncated on
screen. That is the whole "grow the constant by eye" loop from the morning of
2026-08-20, with a green test signing off each round.

## Finding 3 — every surface was confined to the bottom half of the screen

`anchorTop` centres the COLLAPSED rail and all growth went downward, while the
panel was clamped to the screen and the island inside it was not. Room below the
anchor is ~`visibleHeight/2`, so (visibleFrame with menu bar and bottom Dock
removed):

```
                          welcome (460)   See all (640)
16in MBP, dock                 ok         clips  59pt
14in MBP, dock             clips  8pt     clips 127pt
13in MBA, dock             clips 21pt     clips 140pt
13in MBA scaled 1280x800   clips 32pt     clips 212pt
1080p external (the rail)  clips  0pt     clips  35-72pt
3440x1440 ultrawide            ok            ok
```

See All was broken on every laptop, including this one. `IslandLayoutTests` already
contained `testKnownGap_tallSurfacesOverhangShortScreens`, which ASSERTED the bug.

## Verdict on the owner's question

The engine is sound; one rule at its centre was wrong. Keep: the static panel and
its single coordinate space, the top-right corner as the layout's fixed point, the
monotonic hover zone, one relayout funnel, arithmetic isolated in `Geometry.swift`.
Those are scar tissue and they hold.

The defect was over-applying invariant 4 ("height depends only on the fleet, never
on selection or content"). Correct for the HOVER overview — the cursor holding it
open is inside its own rect, and any other input closes the 4Hz flicker loop.
Wrong everywhere else: it forced every clicked surface to be a hand-tuned constant
and left the card sized by an unrelated variable.

## What changed

- `IslandSurface` (overview | detail | library | welcome) with `isExplicit`, so the
  two sizing rules are named and separated instead of implied.
- `SurfaceMeasure`: renders the real view at the real column width (258pt) and
  returns an island height. The greeting is measured as the TALLEST page so paging
  cannot resize it mid-read; cards are measured per card and cached by everything
  they render (not by the clock).
- `IslandLayout` gained `preferredHeight` (content, screen-independent),
  `roomBelowAnchor`, `surfaceTop`, `maxSurfaceHeight`, `isHeightLimitedByScreen`;
  `expandedHeight = min(preferred, maxSurface)`. The island is now capped and the
  PANEL follows it — the reverse of before, where the window cropped real content.
- Explicit surfaces may RISE above the collapsed anchor by exactly their overflow,
  bounded by the top of the visible frame. Hover keeps the fixed anchor, so the
  flicker loop stays dead and `hoverZone` stays monotonic (it unions the collapsed
  rect).
- `SurfaceScroll` wraps the card and the greeting (the overview and library already
  scrolled), so a screen too short to hold a surface costs a scroll, never a button.
- `IslandGeometryModel`: one resolved height, written by `relayout()`, read by
  `RailView`. The view used to recompute it from the same constants — harmless while
  height was pure fleet arithmetic, a guaranteed disagreement once content drives it.
- The queue-clear 1.08 stretch no longer applies to explicit surfaces: on a 640pt
  See All it bulged 51pt past the panel edge and was sliced (caught by the new
  optical check, not by reasoning). It is also the wrong gesture on a list somebody
  is reading. The probe's overflow metric follows the same rule.
- `welcomeHeight` / new `detailHeight` are documented as FALLBACKS ONLY, with the
  212->460 history recorded next to them.
- Greeting copy: page 1 rendered a drawn bullet AND a literal "•" on all five colour
  lines. Visible in the first screenshot of the run; literals removed.
- `PERCH_SURFACE=card|seeall` opens a click-only surface at launch (scenario mode
  only) so the checker can photograph it — see below.

## Why these two surfaces were the ones that broke

Synthetic clicks (`CGEventPost`) are dropped unless the driving process holds
Accessibility trust — measured during this session: 0 panel events reached the app.
`CGWarpMouseCursorPosition` needs no trust. So hover was always machine-verifiable
and the card and See All never were, which is exactly where the bugs lived. The new
env knob removes that blind spot permanently.

## Verification

- 66/66 Swift tests (was 58). New: `SurfaceFitTests` (cards never clipped at any
  fleet size on five real displays, the old envelope would still have clipped, a
  card grows when it gains an action message, See All capped honestly),
  `IslandLayoutTests` containment across 11 displays x 21 fleet sizes x 7
  surface/content combinations, explicit-surfaces-may-rise, See-All-fits-everywhere,
  and the rewritten greeting gate (measured at 258pt, asserted against a 13in MBA
  rather than against a constant). `testKnownGap_...` deleted — it can no longer be
  true.
- 21/21 adapter tests unchanged.
- 177/177 `perch-check` (was 158). New scenarios: `seeall`, `card-1`, `card-5`, and
  `card-fleet`, asserting flush, no-clip, island-inside-visibleFrame,
  panel-contains-island, settled stability, and card height identical at 1 and 5
  cubes.
- Photographed on the real app (`~/Desktop/perch-shots/sizing-*.png`), cursor parked
  away, 1728x1117 laptop with a left Dock (visibleFrame 1691x1084):
  - `sizing-card-1session.png` / `sizing-card-3sessions.png`: 312x242 in BOTH cases —
    content-sized, and the full card visible (back, title, path, status, Open
    session, Snooze, Dismiss). The old code gave this card 174pt at one cube.
  - `sizing-seeall.png`: 520x640 at y=8..648 inside a 0..1084 screen — fits whole,
    where it used to hang below the bottom edge.
  - `sizing-welcome-fixed.png`: 312x399 (measured, down from the guessed 460 — 61pt
    of dead space removed), all copy and the Next button inside the silhouette,
    single bullets.

## Still open after this round

- The COLLAPSED rail is still uncapped: a fleet taller than the screen clips the
  cube column (~35+ slots; the emitter caps at 12). Unchanged by this work and still
  wants the product decision from Section 8 — cap rail N and push overflow into See
  all.
- The card and See All were photographed on one display only. The arithmetic is
  asserted headlessly across 11 synthetic displays, but nobody has yet seen a 13in
  MacBook Air with a Dock, which is where the friend's report came from.
- BUG-VIS-1 (island reads detached ~140-180ms mid-expansion) untouched: it still
  wants the sub-frame sampling probe before anyone edits the animation path.

## Resting lean removed (2026-08-20, owner report)

Owner: "the cube that is orange right now is not aligned fully and a little shifted
to the left." Not a layout bug — `RailWindow.swift` offset the head of the attention
queue 2pt out of the wall permanently, and the amber cube was the queue head. At
rest a single cube sitting 2pt left of the column reads as a misaligned cube, not as
"this one wants you"; colour and the glyph already carry that. The lean is now purely
a hover response, where 2pt is legible as motion. 178/178 checks, 66/66 tests, and
photographed at rest with an amber cube in the fleet
(`~/Desktop/perch-shots/lean-amber-after.png`): all four cube edges flush.

## Legend swatches carry their own colour (2026-08-20, owner request)

The greeting's five colour lines had neutral gray bullets, so the reader had to match
a colour word to a colour they were being asked to remember. Each dot is now the
state's actual cube colour, read from `Palette.legend(for:)` — the same constants
`TileView.color(for:)` paints cubes with, so the tour cannot drift from the product.
Swatches are 7pt (the neutral bullet on the other pages stays 5pt). Also lifted the
remaining literal colours out of `TileView` into `Palette` (done/calm/ended/spawned).
Guarded by `testLegendSwatchesMatchTheCubeColours`, which compares each swatch to the
colour `TileView` returns for that event and fails if two lines share a swatch. 67/67
tests, 177/177 checks, greeting re-photographed (`sizing-welcome-legend.png`);
envelope unchanged at 399pt.

---

# SECTION 12 — The first click was always swallowed (2026-08-20)

Owner report: "when you click the cube itself it should also bring up that session's
info". Investigated as a possible missing feature; it is a shipped bug, and it was
never about cubes.

**Root cause: `acceptsFirstMouse` defaults to false.** AppKit spends a click on an
inactive window activating that window, and never delivers it to the view. Perch's
panel is a `.nonactivatingPanel` that deliberately never becomes active, so the first
click was spent on nothing at all. Every click-driven surface — cubes, overview rows,
See all, card buttons — needed two clicks, and the first one vanished silently.

Measured on a freshly launched app, one cube, cursor hovering:

```
click 1 -> no tap gesture, island stays 236pt (overview)
click 2 -> tap fires,      island becomes 242pt (the card)
click 3 -> no-op (same session already selected)
```

Fix: `FirstMouseHostingView`, an `NSHostingView` subclass overriding
`acceptsFirstMouse(for:)`. After it, click 1 opens the card (236 -> 242pt,
`~/Desktop/perch-shots/sizing-firstclick-card.png`).

## Why nobody caught it

Because nothing could click. Synthetic `CGEventPost` clicks were being dropped, and
the two reasons compounded:

1. No Accessibility trust for the driving process (granted by the owner this session).
2. **`kCGMouseEventClickState` was 0.** `CGEventCreateMouseEvent` leaves it 0 and
   AppKit treats clickCount 0 as "not a click" — the event is delivered and then
   ignored. Indistinguishable from a permissions failure, and it cost an hour: the
   event arrives, nothing logs, nothing happens.

Both are now documented in `tools/perch-check`'s `click()` helper so the next person
does not pay for it again.

## Regression coverage added

- `perch-check` gains a `first-click` scenario: hover, ONE click on the first cube,
  assert the island height changes and the surface holds itself open. It SKIPS with a
  clear note (not a failure) when the driving process lacks Accessibility trust, so it
  stays honest on a machine that has not granted it.
- `FirstMouseTests` asserts the override is present without needing trust, and also
  asserts plain `NSHostingView` still returns false — so if AppKit's default ever
  changes, the note says to re-verify rather than blindly delete the fix.
- 68/68 Swift tests, 180/180 checks.

Flakiness worth knowing: check counts vary run to run (177-182) because several
checks are conditional, and a leftover scenario instance from a manual run will fail
`hover-out`/`collapse-settle` in every scenario — two islands fighting over one
cursor. Kill stray instances before believing a failure.

---

# SECTION 13 — Settings, and the three toggles on it (2026-08-20)

Owner asked for an eyes on/off toggle, a frosted-glass option, and a hide-until-
hovered mode. All three need a place to live, so Preferences came first — it was
already roadmap §11.4.

## The surface

`.settings`, a pinned explicit surface exactly like the greeting: reached by
right-clicking the rail (Perch has no Dock icon and no menu bar item, so that menu is
the whole front door), sized by `SurfaceMeasure.settingsIslandHeight()` — measured at
the real 258pt column, 344pt on this machine — and scrolled by `SurfaceScroll` if a
short screen ever caps it. No Apply button: every control changes something visible
the moment it is toggled, so a pending state would be a state the user cannot judge.

Settings is measured on every relayout rather than cached, because its height depends
on the values being changed (the appearance row is taller than a toggle row, and the
detail text rewraps). ~1ms, on a surface opened rarely.

## Prefs v5

`showEyes: true`, `appearance: .solid`, `hideUntilHover: false` — every default is the
behaviour that shipped, and a pre-v5 file decodes to them. `SettingsTests` asserts a
literal v4 JSON file loads, keeps its face, stays solid, stays visible, and is not
re-greeted.

## Eyes off is a geometry change, not a hidden view

Three things happen: `EyesView` is not built, `EyeModel.stop()` cancels the blink
task, the saccade task and the 15Hz cursor poll (a hidden face that still published
pupil offsets would be the worst of both), and `IslandMetrics.collapsedHeight` drops
`eyeH + eyeGap` so the rail has no dead band at the top. Verified: 126pt -> 104pt with
three cubes, still welded, anchor unmoved (`sizing-eyes-off.png`).

## Glass

`.ultraThinMaterial` + a `white 0.06 / 0.55` scrim. The material is what blurs the
wallpaper; the scrim is what keeps 10.5pt secondary text readable over a bright one.
Verified expanded over real windows (`sizing-glass-expanded.png`): text legible, the
silhouette still reads as one object.

## Hide until hovered — the timings, and why

- Reveal: **immediate** (0.12s fade). The user is already looking at that spot; any
  delay reads as broken.
- Expand: **0.35s dwell** (`RailWindow.revealDwell`). Shorter and a cursor crossing
  the edge toward a scrollbar throws the roster open; longer and it stops feeling like
  a response. Deliberately longer than the 0.25s collapse grace so a wobbling cursor
  cannot drive a reveal/expand/collapse loop.
- **Attention overrides the setting entirely**, and so does any pinned surface.
- `relayout()` no longer forces `alphaValue = 1` when ordering the panel front, which
  would have flashed a hidden island onto the screen on every registry tick.

Verified as three captures at one hover: `sizing-hide-away.png` (bare wallpaper —
nothing drawn), `sizing-hide-revealed-fast.png` (collapsed rail at 0.2s, correctly NOT
expanded), and the expanded overview after the dwell.

## Verification

80/80 Swift tests (12 new in `SettingsTests`), 186/186 `perch-check` including a new
`settings` surface scenario, and every state photographed. `OnboardingPrefsTests`'
on-disk version assertion moved 4 -> 5 deliberately.

**Flakiness, unresolved:** one full run in three reported a single failure that did not
reproduce on two consecutive clean runs, and check counts still vary run to run. Two
scenarios' timing is marginal. This is exactly what the queued "make the verification
system genuinely useful" work should fix; do not treat a lone failure as a regression
without a second run.

## Amplifier mark, delegated (2026-08-20)

Two rounds, both by agents, verified on the live rail here:

1. The placeholder letter "A" became a growing wave — three half-cycles crossing a
   centreline, each swing larger, reading as gain rather than a loudspeaker.
2. Purple, per owner request, done as a two-ink mark: a near-black violet casing at
   1.85x weight under a purple-to-white gradient core. Measured WCAG contrast on every
   state colour, worst case 4.75:1 on the spawned violet; the ink is deliberately kept
   out of the 0.24-0.31 luminance band so an Amplifier cube can never read as a
   "starting" cube or echo the pinned violet frame. Worth recording: the previous
   all-white mark measured **1.47:1 on confirm amber** — it was dissolving on exactly
   the cube that is asking you for something. Ink coverage 10.8% -> 18.6%, in family
   with Clawd's 26%.

Still owed on the mark: how it looks at 0.5/0.58 opacity (ended and stale-working
tiles) and beside the pinned frame live.

---

# SECTION 14 — Placement: four edges, minus the Dock's (2026-08-20)

Owner asked for top/bottom/left placement, the top one merging with the notch, an
overflow affordance where the edge is short, and a hard rule that Perch may never sit
on the Dock's edge.

## What the refactor actually was

`IslandLayout` was right-edge-and-downward *by construction* — `visible.maxX - w` and
`top - h` were written directly into every rect, and "grows downward" was assumed by
`surfaceTop`, `panelFrame` and `hoverZone` alike. Placement is now a value
(`IslandEdge`) and the arithmetic is expressed as **extent** (along the edge) and
**depth** (out from it), which is the vocabulary in which left and right are one rule
with a mirrored sign.

- Vertical edges: unchanged behaviour, unchanged golden values. All 80 pre-existing
  tests passed with no edits, which was the gate for believing the transposition.
- Horizontal edges: cubes run along the edge, the surface hangs off it, and the anchor
  is the CENTRE so the island grows symmetrically. A notch that grew out of one end
  would read as a bar sliding.
- The silhouette is authored once for the right edge and transformed by an affine map
  per edge. Every curve in `IslandShape` is a scar; a second hand-written path would
  drift the first time either was touched, invisibly, until someone switched edge.

## The Dock rule

`DockPresence` blocks the Dock's edge, from two signals: `com.apple.dock orientation`
(the only one that works when the Dock auto-hides — and an auto-hidden Dock still
takes the edge the instant the cursor arrives, so "hidden" must not read as "free")
cross-checked against the `frame` vs `visibleFrame` insets. Disagreement resolves to
blocked: guessing toward "blocked" costs a placement, guessing toward "free" costs a
broken app. The picker shows the blocked edge greyed WITH the reason, because silently
dropping it looks like a bug in Perch rather than a consequence of the Dock's position.
`Prefs.setPlacement` refuses it too (a hand-edited file must not bypass it), and
`RailWindow.resolvedEdge` falls back silently if the Dock moves onto Perch's edge later.

On this machine the Dock is on the left, so **left is genuinely unavailable** — the
first live test of the left placement correctly came back welded to the right edge.
That is also why `PERCH_FORCE_EDGE` exists: verification only, documented as such, or
the left edge could never be photographed here at all.

## Cube overflow

`visibleCubeCount` / `hiddenCubeCount`, with a `+N` pip that opens the roster. The
horizontal cap is `min(420pt, screen width - margins)`; the vertical cap is the screen
height less margins, which retires the long-standing "collapsed rail clips past ~35
cubes" backlog item as a side effect. Nothing is ever dropped: the expanded overview
lists hidden sessions.

## Scoped invariant, stated rather than broken

Rows-aligned-to-cubes at the same 30pt pitch is a VERTICAL-edge promise and cannot be
otherwise — a row of cubes and a column of rows share no axis. On horizontal edges the
order and the hover cross-highlight survive; the pitch alignment does not. Recorded in
PROJECT.md as invariant 10 so nobody "fixes" it by rotating the roster.

## Verification status — HONEST SPLIT

**Green, analytic (90/90 Swift tests, 10 new in `PlacementTests`):** welded to the
correct edge for 4 edges x 4 screens x 21 fleet sizes x both states; nothing leaves the
visible frame for 6 surface/content combinations; the panel contains its island; the
hover trigger is monotonic on every edge; vertical edges never move their top edge on
hover while horizontal ones stay centred and grow; overflow accounts for every cube and
never outgrows its edge; the notch centres the pill and can never push the island off
either end; the Dock's edge is refused by both the policy and the prefs store.

**Live, seen with my own eyes:** the top and bottom edges booted, welded, and expanded
correctly (top: 126x36 pill at the top edge growing to 312x314 downward; bottom: the
mirror of it), and the left placement correctly refused in favour of the right.

**NOT yet seen — the console locked mid-run.** The eyeball pass on all four edges
(collapsed + expanded), the crowded-top-edge overflow pip, and `perch-check`'s new
`edge-*` scenarios are queued on an unlock watcher
(`/tmp/perch-qa/placement/watch.py`, results in `/tmp/perch-qa/placement/`). The
analytic layer is green and the shapes were checked live, but the notch merge in
particular is a "does it FEEL like the notch" judgement that only a human looking at it
can settle. Flagged rather than claimed.

Also fixed while in here: the roster reserved 44pt of width for the cube strip on
every edge, which on a horizontal edge shoved the rows to one side with dead space
against the far wall — the gutter now follows the strip.

## Placement, second pass: the pixels disagreed with the probe (2026-08-21, night)

The analytic layer was green and `perch-check` reported 214/214 — and the horizontal
edges were still visibly wrong. Four bugs, every one of them invisible to a check that
asserts on the COMPUTED rect, which is the whole argument for the eyeball pass:

1. **The island was pinned to the panel's top-trailing corner regardless of edge.**
   The bottom placement's pill was computed at the screen's bottom edge and DRAWN
   ~300pt above it, at the top of a 354pt panel; the top placement's pill was drawn
   ~97pt right of its own centre. `RailView.slackEdge` / `islandAlignment` now follow
   the placement.
2. **The face's extent was its height, not its width.** Sideways the eyes are 29pt
   across (two 12pt eyes and the 5pt between them), not 14pt tall, so the pill was
   sized 15pt short and the last cube was pushed past the silhouette.
   `IslandMetrics.railExtent(horizontal:)` now allocates the right one, and the view
   pins the face to the same number instead of letting it grow greedily.
3. **The `Spacer` cost a stack gap sideways.** It exists to push cubes to the top of a
   vertical rail, which has slack to give. On a horizontal pill, where content equals
   the pill exactly, its `eyeGap` of spacing was 8pt the arithmetic had not allocated,
   and SwiftUI recovered them by squeezing the face — half the first eye left the
   screen. It is now vertical-rail only.
4. **The overflow pip was drawn but not measured.** It takes a cube's slot in the
   strip, so the strip ran exactly one 30pt pitch longer than the silhouette sized
   from it — same squeeze, same clipped eye.

## Notch fusion (owner requirement)

Owner: *"if it's by the notch on the top, I want it to really be part of the notch —
right now it's below the notch. If it's not possible then don't make the top an
option."*

It is possible, and it is now done. Measured on this Mac: `frame` is 1728x1117,
`visibleFrame` is 1690x1084, `safeAreaInsets.top` is 32, and the notch is **185x32 at
x 771-956** (derived from the two auxiliary menu-bar areas, never hard-coded).

The top placement previously welded to `visibleFrame.maxY`, which is 33pt BELOW the
physical top — hence "below the notch". It now welds to `full.maxY` (the display's real
frame, menu-bar row included) via `IslandLayout.weldLine`, and:

- the collapsed pill is never narrower than the notch (`max(strip, notch.width)`) — a
  narrower pill shows the cutout's shoulders sticking out either side and the illusion
  dies;
- its depth carries a `notchInset` equal to the notch's height, and the silhouette
  covers that band while the CONTENT is pushed below it, because pixels behind a
  physical cutout do not exist;
- the panel reaches `full.maxY` too, or the window would clip the very rows that make
  it fuse.

Verified on screen (`~/Desktop/perch-shots/notch-fused.png`): island 185x68 at
(771, 1049), i.e. top edge exactly on 1117, width exactly the notch's, cubes sitting
below the cutout line. Black pill against black cutout, flush — it reads as the notch
extended downward. So `top` stays an option.

90/90 tests still green (the vertical-edge golden values never moved).

---

# SECTION 15 — Titles that name the session (2026-08-21, night)

Owner asked for better automatic titles. Two defects were visible on their own rail
and both are now fixed, verified live (`~/Desktop/perch-shots/titles-live.png`):

| was | now |
|---|---|
| `<local-command-caveat>Caveat: The messages below were…` | `Do you know what we are working on` |
| `GabrielJabbour` | `Home folder` |

The first is Claude Code's own wrapper text, injected into the user's turn and taken
verbatim as the name of the conversation — reproducible in two of the last sixty
transcripts on this machine. The second is the folder fallback firing for `$HOME`,
which put the owner's account name on the rail (and into every screenshot).

## The change

Both came from one rule: "the first non-empty prompt IS the title".
`TitleQuality` replaces it with scoring over the first six prompts, still fully
deterministic and zero-key (PROJECT.md §4 forbids an LLM in this path):

- **Scaffolding is not the user talking.** `<local-command-caveat>`,
  `<command-name>`, `<system-reminder>`, `<user-prompt-submit-hook>`, bare
  `Caveat:` sentences, and bracketed harness notes like `[Request interrupted by user
  for tool use]` are removed. Crucially, scaffolding is decided by what SURVIVES
  stripping — an early version answered "scaffolding" for a message that carried a
  `<system-reminder>` block AND a real sentence, and threw the sentence away with it.
- **Leading filler is trimmed, not punished.** "hi please go into my computer
  settings…" is a fine title once "hi" is gone. Penalising the whole prompt for it
  handed the session to a later, vaguer message — measured, not theorised.
- **Mid-conversation replies lose heavily.** A prompt starting "yeah", "but",
  "actually", "wait" describes a correction, not a session. Without this, one session
  went from "hi do you see the jabbour agency site" to "Yeah, but I'm talking about
  the website right…", which is worse in every way.
- **The opening prompt is the default.** A position bonus means a later message must
  be clearly better, not fractionally better, to take the title. The title should say
  what the session is FOR, and that is established at the start.
- Pasted machinery (tracebacks, paths, URLs, diffs) scores down; a leading bare URL is
  dropped so "https://…  can you look at this" titles as the question.
- A title that only repeats the folder shown beside it is rejected — it spends the
  row's one line saying nothing.

## What the audit found, and why it mattered

The change was measured against the owner's real transcripts (60 most recent) rather
than only unit tests, and that audit is what caught the last three bugs: the
`[Request interrupted…]` title, the reply-displacement cases, and a length band that
punished a 20-word opening prompt hard enough for a seven-word aside to beat it. Two
of those were invisible to the tests I had written first.

Also fixed by my own tests before it shipped: scoring ran on the 48-character
TRUNCATED title, which hid the very evidence the score looks for — a Python traceback
beat a plain sentence because everything identifying it as a traceback had been
chopped off the end. Scoring now runs on the full cleaned text and truncation only on
the winner.

104/104 Swift tests (14 new in `TitleQualityTests`, every case drawn from a real
transcript or a title that really appeared on the island).

## Not done here

The SUMMARY line (the second line of each row) still comes from the emitter and is
only cleaned, not reconsidered. Improving it means changing what the adapters report —
"the last thing the model said" is often not "what this session is doing" — and that
is an adapter change with its own verification story. Left for a separate pass rather
than half-done.

---

# SECTION 16 — "You are here": the focused terminal's cube (2026-08-21, night)

Owner asked whether Perch could detect which terminal session they had clicked into
and highlight that cube. A research agent answered first, measuring on this machine;
the build follows its recommendation exactly.

## What was built — and what was deliberately not

**Built (Tier A+):** `NSWorkspace.didActivateApplicationNotification` (free, no
prompt) plus ONE Apple Event per terminal kind Perch can already focus — Apple
Terminal's `tty of selected tab of front window` and iTerm2's `tty`/`id of current
session of current window`. The answer joins to the `tty` an emitter already recorded
in the session's handle.

**Not built, on evidence:**

- **The Accessibility tier.** It yields a window TITLE, not an identity (Apple
  Terminal's title contains no tty unless the user enables it), and TCC keys trust to a
  code signature that changes on every rebuild of an ad-hoc-signed binary — the grant
  would die daily, silently, with a stale row still showing in System Settings.
- **Polling.** Nothing polls. The marker is refreshed on app activation and on the
  hover-enter edge, because the only moment it has to be true is when the user looks at
  the rail. Idle cost: zero new timers.
- **Ghostty and VS Code.** Neither exposes a tty or pid per pane; every Apple Event
  sent to Ghostty during research timed out, twice for the full two minutes. Sessions
  in those terminals simply get no marker.

## The honesty rules, enforced in code and tests

- **Ambiguity is not a tie-break.** Two live sessions on one tty (tmux panes, an agent
  launched from a shell that ran another) resolve to NO marker.
- **Never match on cwd.** It is the only key Ghostty offers and a coin flip here — this
  fleet runs many agents in one repository.
- **Never prompt.** `FocusPresence.canAutomate` calls
  `AEDeterminePermissionToAutomateTarget` with `askUserIfNeeded: false`, so a passive
  marker can never be the thing that raises an Automation dialog. A test asserts the
  check returns fast, because a check that hangs is a check that is asking.
- **Machine-local only**, ended sessions never marked, and absence of a marker means
  "cannot tell" — never "no session".
- The marker itself is a 3pt bar hugging the cube's inboard side: deliberately unlike
  hover (which strokes the cube's outline) and unlike pinning (a violet frame around
  it), so it cannot be read as either.

## Prerequisite bug, fixed: 6 of 9 sessions had no tty at all

`derive_handle()` in `adapters/claude-code/ase-emit.sh` walked up the process tree for
the tty-owning ancestor and **stopped at the first process with no controlling tty**.
Claude Code spawns hooks detached, so the immediate ancestors have no tty while
`claude` itself, two or three levels up, does — which is why the live registry held six
sessions with neither `tty` nor `pid`. That also disabled the consumer's `kill(pid, 0)`
liveness check for those sessions, so this fix pays for itself twice.

Verified: emitting through the real hook from a detached shell now yields
`{"kind":"apple-terminal","tty":"/dev/ttys009","pid":75727,…}` where it previously
yielded no tty. 21/21 adapter tests still pass. Existing registry entries keep their
old shape until each session next emits.

## Verification

- 111/111 Swift tests (7 new in `FocusPresenceTests`, all on the pure mapping).
- Live, end-to-end, against a sandboxed registry (`ASE_HOME`) whose sessions were given
  the tty Terminal reported for its own front tab at that moment
  (`~/Desktop/perch-shots/focus-marker.png`): the matching cube carries the bar; a cube
  with a different tty does not; a cube with no handle does not. That is the feature and
  its two honest-absence cases in one frame.

## Known limits

The Automation grant is load-bearing: Perch already holds it for Open Session, and the
marker reuses it, but a user who has never opened a session will get no marker until
they do — by design, since the alternative is prompting from a hover. And the highlight
follows the FRONT window only; a terminal visible on another display but not frontmost
is not "where you are".

## Summaries: what a session is doing, not which tool it called (2026-08-21, night)

The second half of the titles request. Three defects, all visible on the owner's own
rail earlier tonight:

- **"Running Bash" on two live sessions at once**, describing neither. The tool's
  target was in the hook payload the whole time; not reading it was the entire defect.
  Now: `Running swift test --package-path app`, `Editing RailWindow.swift`,
  `Searching for islandRect`, `Delegating Overhaul perch-check`. Verbs differ per tool
  because "Running Read" is not English, paths reduce to their leaf (the folder is
  already on the card), and long commands truncate rather than dump.
- **Harness wrapper text as a summary.** `<local-command-caveat>Caveat: The messages
  below were…` reached the summary line as well as the title. The emitter now strips
  the same blocks the consumer strips for titles — and keeps a real sentence that
  happened to arrive wrapped in one.
- **A sign-off replacing the work.** "Done! Let me know if you need anything else."
  told the rail nothing, so a short closing pleasantry now yields to the user's own
  last request, which describes the session. A substantive final message is still
  used.

30 adapter tests (9 new), all green. One pre-existing test asserted `"Running Bash"`
and was updated deliberately — that string was the bug.

Not attempted: rewriting what Codex and Amplifier report. Their watcher reads
transcripts rather than receiving hook payloads, so the same improvement there is a
different piece of work with its own evidence to gather.

---

# SECTION 17 — the checker itself was the thing that needed checking (2026-08-21, night)

Owner: *"the checking and verifying system that we have, where you click through all
the things — that should be a little bit better. Make that more efficient, get rid of
the unnecessary thing, because I don't know if it's been updated recently, and make it
actually useful."*

It had not been updated recently in the places that mattered. `tools/perch-check` grew
by accretion through adaptive sizing, four-edge placement, notch fusion, Settings and
first-click, and by tonight it was slow (120s), unstable in its own totals, and — worse
than either — reporting three failures that were not bugs and hiding checks that could
not fail.

## Before and after

| | before | after |
|---|---|---|
| runtime, full suite | 120s | **27s** |
| app launches | 20 | 18 (16 when the console is locked) |
| checks reported | 214 | **176** (168 pass, 0 fail, 8 skip) |
| totals across 3 runs | 214/214/214, but historically 177–214 | 176/176/176, output byte-identical bar the temp-dir name |
| failures across 3 runs | 4, 4, 4 — none of them bugs | 0 |
| checks that could not fail | at least 15 | 0 known |

## The three "failures" were the checker being stale

1. **`edge-top` welded / inside / expanded-inside** reported a 33pt gap and an island
   outside the screen. Both were the notch fusion working exactly as designed: the top
   placement welds to the display's FULL frame (menu-bar row included, 1117 here), and
   the check measured against `visibleFrame` (1084). The probe published only
   `visibleFrame`, so the check could not have been right. It now measures the top edge
   against the full frame and says which frame it used in the detail string.
2. **`one-click-opens-card`** reported "the click was swallowed". The console was
   **locked** — `CGSSessionScreenIsLocked` — and the window server drops synthetic
   clicks behind a lock screen. Everything else passed because a locked console still
   reports displays, still moves the cursor and still lets the app lay out; only clicks
   die. That is the single worst failure mode a suite can have, so lock state is now
   detected by name and the click checks SKIP with "unlock the screen and re-run".
   The old check also inferred "the card opened" from an island-height delta, and the
   card and the overview are the same height at two cubes, so it could not have
   distinguished the two outcomes even with the screen unlocked.

## What was deleted, and why it was dead

- **Five of the eight fleet scenarios** (`need-top`, `need-centre`, `need-bottom`,
  `all-quiet`, `quiet-fleet`). They varied WHERE the waiting cube sat, because the
  island used to lean ±4° toward it and an off-centre need was the only thing that
  clipped. The lean was removed weeks ago; the file's own header still described it.
  Nothing in the layout reads a cube's position now — the arithmetic reads slot count
  and signal count — so the four survivors vary those instead (`solo` 1, `mixed` 5 with
  an off-centre need kept as a witness, `crowded` 6 signals, `swarm` 12 with the
  overflow pip). This is the whole runtime saving that is not sleep removal, and it is
  the one place isolation was traded: five fleet shapes are no longer photographed
  individually. What is kept is that every surviving launch is still one fleet, one
  placement, one probe file, so a failure names exactly one thing.
- **`no-pin`** — "0 records with the island pinned open" in a scenario that never
  clicks anything, so `islandPinned` could not become true. Vacuous by construction,
  eight times per run.
- **`stable` as "≤2 distinct panel frames in a window"**. In its surface form it
  printed `0 distinct frames after the surface settled` on every run: no records in the
  window meant no distinct frames meant stable, so all four surface scenarios carried a
  check that would have passed on a completely broken surface. Stability is now
  measured with the opposite polarity — how many NEW layouts arrive in 0.6s while
  nothing is being asked of the app, which can only pass by the app genuinely being at
  rest. The 4Hz flap that motivated the original check would put two or three records
  in that window.
- **`no-clip` on the left, top and bottom edges** is now an explicit SKIP with its
  reason: `RailWindow.overflow` composes the celebration stretch over an island pinned
  to the panel's TRAILING corner, which is only where the island is on the right edge.
  On the other three it measured a rectangle that is not drawn. Containment there is
  asserted properly by the new `in-panel` / `expanded-in-panel` checks, computed in
  screen coordinates from `islandRect` and the window frame, and the transient stretch
  remains `perch-bezel`'s job.
- The shared `/tmp/perch-probe.jsonl` and `/tmp/perch-prefs-check.json`.

## The flakes, and the actual cause of each

Every one of these is a mechanism, not a guess — the failures "that did not reproduce"
reproduced fine, just not on the run anybody looked at.

1. **One probe file for twenty apps.** The previous scenario was killed with `pkill`
   and given a fixed 0.8s to die. If it outlived that, it appended its own layouts to
   the next scenario's log, and the checker compared frames from two different fleets.
   Fixed twice over: one private probe (and prefs) file per launch, and `kill` now
   WAITS for the process to be gone, escalating to `-9`, and reports failure if it
   cannot get there. Two islands polling one cursor is the phantom-failure engine.
2. **Fixed sleeps racing the 15Hz hover poll.** Every state change was a `sleep(2.0)`
   and a hope. All of them are now polls of the probe for the condition the check
   actually needs, with a ceiling (4s for a hover flip, 6s for a surface, 8s for a cold
   start) and an explicit named failure on timeout, followed by a 0.3s quiet window.
   This is where most of the 93 seconds went.
3. **`static-panel` counted the app's pre-fleet launch layout.** The first layout
   happens before `PERCH_SCENARIO`'s fleet arrives, at a different slot count and
   therefore a different panel height. The old code only escaped this by slicing the
   log from the hover mark; the moment it looked at the whole log it read a hover-time
   window resize that was really the fleet showing up. The window now starts,
   deliberately and in a comment, at the settled collapsed layout.
4. **`hover-row-static` measured from the wrong mark.** It computed `mark2` for exactly
   this purpose and then used `mark`, so its island-size set spanned the
   collapse→expand transition.
5. **`hover-clears` read whichever record the sleep happened to end on.** It now polls
   for the field to clear, with a 1s ceiling.

`top-pinned` was also tightened from a 12.5pt tolerance to 0.5pt, which is what it
actually holds to on every fleet — a 12pt allowance would have hidden a real drift.

## What was added

- **A declared shape.** Each scenario names every check it can produce before it runs;
  anything not reached is printed as a SKIP carrying the reason, and a check that is
  reported without being declared (or twice) is itself a failure called
  `check-registry`. The total is now a property of the source: 4×21 + 8 + 4×11 + 4×8 +
  1 + 2 + 5 = 176, every run. "N checks, 0 failed" finally means something.
- **`surface-is` and `edge-honoured`.** `PERCH_SURFACE` and `PERCH_FORCE_EDGE` were
  trusted. If either had silently stopped working, every assertion underneath would
  have measured the collapsed overview and passed. Four surfaces and four edges now
  prove the knob took effect before asserting anything about it. This needed two new
  probe fields, `surface` and `edge` (below).
- **`eyes-off`**: turning the eyes off must make the collapsed island exactly 22pt
  shorter (eyeH 14 + eyeGap 8). The only Settings toggle whose effect this suite can
  measure without clicking anything, and the counterpart to `icon-noop`.
- **A click scenario** (`cube-opens-card`, `card-holds-open`, `see-all-opens`), gated on
  Accessibility trust AND on the console being unlocked, with a different SKIP message
  for each — one says "grant a permission", the other says "unlock the screen".
- **Failures that name the surface.** Every scenario header carries
  `edge=… surface=… slots=…`, every detail says what the number means and what breaks
  when it is wrong, and the run ends with a digest of failures plus the path to the
  probe logs, which are kept on disk only when something failed.

## Three probe fields added to RailWindow (the only app change)

`surface`, `edge` and `full`. Each one existed to make a check possible rather than to
make one prettier: `surface` is what lets a click check say "the card opened" instead of
guessing from a height; `edge` is what lets a placement check know the placement was
honoured; `full` is the frame the top placement actually welds to. The probe's
`overflow` was left alone — see the `no-clip` skip above — because fixing it properly
means composing the stretch per edge, and a wrong number is better replaced by an
honest gap than by a second guess.

## What remains unverifiable

- **The three click checks have never landed a click.** The console is locked, so they
  SKIP. Their code paths were exercised by temporarily forcing the gate open: both
  clicks execute, and both report the drop correctly — but no click has actually
  arrived, so they are UNVERIFIED, and the See all target (padV above the island's
  bottom edge, half a 30pt button up) has never been confirmed against a real hit. The
  cube target is on firmer ground: it is the same point `hover-row-static` validates
  every run by getting `hoveredSlotID` back from it.
- **`tools/perch-bezel` cannot run at all behind a lock screen.** `screencapture`
  photographs the lock screen, so calibration reads one uniform grey as both "island"
  and "desktop" and every sample becomes a coin flip wearing a verdict. It now refuses
  with that explanation instead of printing numbers. Its kill path also waits for the
  process to die now, for the same reason perch-check's does.
- **Interaction that needs hit rects nothing publishes**: rename, the card's buttons,
  the right-click menus, and the Settings toggles themselves. The Accessibility API was
  tried first and is a dead end here — the panel exposes no AX subtree at all
  (`AXWindows[0]` answers as the application and has no children), so finding a button
  by its title is not available. Doing this properly means publishing button rects from
  the views into the probe, which is a real change to view code with its own
  verification story, and it was deliberately not started at 1am on top of a checker
  rewrite.
- The mid-animation weld, which is `perch-bezel`'s job and always was.

111 Swift tests still green after the probe change.

## Focus marker: on the cube's inboard side, whichever edge that is (2026-08-21)

Found by reviewing my own commit from an hour earlier, not by a test. The marker was
`.overlay(alignment: .leading)` with `offset(x: -5)` — correct on the right edge, wrong
on the other three. On the left edge it pointed into the bezel; on a horizontal strip,
where cubes run in a ROW, a left-hand bar sits between two cubes and reads as
belonging to the wrong one — precisely the "which cube does this mean" ambiguity the
marker exists to remove.

It now takes the edge and hugs the inboard side: leading on the right edge, trailing on
the left, bottom on the top edge, top on the bottom edge — and it becomes a horizontal
bar on horizontal edges rather than a vertical one. Same reasoning as
`RailView.leanOffset(edge)`.

Verified: 111/111 Swift tests, 176/176 checks (28s, 0 failed, 8 skipped for the lock
screen). **Not yet photographed on a horizontal edge** — the console locked before I
could, and a marker is exactly the kind of 3pt detail that needs an eye. Queued in
`/tmp/perch-qa/morning/` to run on unlock.

## Codex and Amplifier summaries: the task, not the answer (2026-08-21)

The Claude emitter learned this earlier tonight; the universal watcher now knows it
too. Evidence, from the owner's live rail — three Amplifier sessions in a row, each
summarised by an answer to a question the user can no longer see:

```
Nothing — after install it's already running. There's no app to double-click an…
Not quite — it's split. Here's the honest breakdown: I can still do (agent-side…
Fixed — that was my fault. In the recent dead-CSS cleanup, the rule that *hides…
```

None of those says which piece of work the session is. The user's own last request
does, so a short conversational opener now yields to it.

**The rule is narrow on purpose, and a test caught me widening it too far.** The tell
is the PUNCTUATION after the opener, never a following space: "Fixed — that was my
fault" is a reply, "Fixed live status tracking" is a description of the work. My first
cut treated a following space as evidence and discarded a good summary — an existing
watcher test failed on exactly that string, which is the only reason it did not ship.

Verified: 33 adapter tests (3 new, both directions — every "reply" case is a real
string from the rail). Installed and confirmed live: one Amplifier session's summary
became the user's own words. The other two kept their previous line, correctly — the
watcher's per-transcript cache only re-derives a summary when the session next shows
activity, and both were already `done`.

## Quit (2026-08-21)

PROJECT.md §11 has carried "no Quit surface" as an open item: the app could only be
stopped with `launchctl` or `pkill` from a terminal. It is now in Settings and on the
rail's right-click menu.

`NSApp.terminate` alone would not have worked — the LaunchAgent runs with
`KeepAlive: true`, so the process comes back within a second. `Quit.perform` unloads
`gui/<uid>/com.perch.app` first, then terminates, and ignores a launchctl failure on
purpose: a Quit button that refuses to quit because launchctl said something odd is
worse than one that leaves a service entry behind.

The consequence is stated on screen rather than left to be discovered — "Stops Perch
until you start it again from the terminal (tools/perch-dev run). It will not come back
on its own." — because the app is not packaged yet and there is no icon to bring it
back. A test asserts that sentence still names `perch-dev run`, so the copy cannot
quietly drift away from the truth.

Placed on the RAIL menu, not the per-cube menu: quitting is an app verb and a cube's
menu is about that session. (My first attempt put it in the cube menu; the compiler
caught it, since the two menus have different delegates.)

Verified: 114/114 Swift tests (3 new, including one asserting the Settings surface
still fits a 13" Air now that it has another row), 33/33 adapter tests.
**`perch-check` could not run** — the display went to sleep entirely, and the suite
needs a display to enumerate. Queued in `/tmp/perch-qa/morning/` along with the focus
marker photographs.

## tmux panes: the pane you are looking at, not the shell around it (2026-08-21)

A session inside tmux runs in a PANE, and the emulator reports the tty of the client —
so without another step the marker lands on whichever session owns the outer shell, or
on nothing. tmux 3.6a is installed here, so this one could be both built and verified
without a screen: `tmux display-message -c <client-tty> -p '#{pane_tty}'` is scoped to
the client, one fork, no permission of any kind.

**A test written for this exact hazard caught a serious bug before it shipped.**
`display-message -c` does NOT fail on a tty that no client is attached to — it silently
answers with the server's own current pane. Measured:

```
tmux display-message -c /dev/ttys999 -p '#{pane_tty}'   ->  /dev/ttys010   (exit 0)
tmux display-message -c /dev/ttys012 -p '#{pane_tty}'   ->  /dev/ttys010   (exit 0)
```

`/dev/ttys999` has no client. Trusting that answer would have marked a cube inside a
tmux pane whenever ANY terminal was frontmost — a confident, wrong marker, which is
worse than none and is precisely what "never invent a state" forbids. `FocusPresence`
now confirms the tty appears in `list-clients` before it will believe a pane, rejects
an unexpanded format string, and bounds each fork at 1s.

Verified: 117/117 Swift tests, including three that run against the real tmux server
and skip cleanly on a machine without one — a tmux test that passes where tmux is
absent is not evidence.

Not built: WezTerm and kitty (neither installed here, so neither could be verified —
both are plain fork-based queries when wanted), and Ghostty, which exposes no tty or
pid per surface at all.

## Hide-until-hovered, now testable (2026-08-21)

Shipped earlier tonight with no tests, for a structural reason: the logic sat inside the
15Hz polling method, next to `NSAnimationContext` calls, reading the wall clock. That is
untestable by construction, and it is the one setting whose whole behaviour is timing.

`RevealPolicy.decide` is now a pure function taking `now`, and `RailWindow` only applies
what it returns. Nine tests pin the behaviour the owner will actually feel:

- with the setting OFF nothing changes, for anyone who never asked for it;
- entering reveals immediately but does NOT expand — brushing the edge on the way to a
  scrollbar must not throw the roster open;
- it expands at the dwell and the clock does not restart on every poll;
- leaving hides and forgets the clock, or a later re-entry would expand instantly;
- the dwell is asserted to stay longer than the 0.25s collapse grace, because a shorter
  one lets a cursor wobbling on the boundary drive reveal → expand → collapse in a loop;
- attention and pinned surfaces override the setting entirely, and may expand with no
  dwell at all — waiting a third of a second to show a debt would be the setting quietly
  costing the user information;
- and the decision is stable across 15 consecutive polls, or the panel would animate on
  every tick.

126/126 Swift tests.

## A sweep, and the bug it found immediately (2026-08-21)

Written as a throwaway self-review of the night's geometry — every edge x every surface
x eyes on/off x fleet sizes 0/1/3/12/40 x notch/no-notch x four displays, asserting only
universal truths: the island stays on the display, the panel contains it, nothing is
degenerate or NaN, no cube is silently lost.

It found a real bug in the first run, 126 instances of one mistake: **on the top edge the
panel was clamped to the VISIBLE frame while the island legitimately starts above it**, in
the menu bar row, because that is what notch fusion required. With a large fleet or a tall
card the window came out up to 25pt shorter than its own content, so it clipped the bottom
of the island — the same class of bug as the original See All clipping, reintroduced by the
notch work and caught the same night.

Every scenario-shaped test missed it because each one picks plausible inputs; the sweep
picks all of them. So it is now a permanent test (`GeometryCombinationSweep`, ~60ms)
rather than a throwaway.

127/127 Swift tests. `perch-check` could not run again — the display is asleep, so the
morning watcher carries it.

## Idle cost: 6.40% of a core, measured, then 2.26% (2026-08-21)

I claimed "no new timers, zero idle cost" when building the focus marker. Then I
measured the whole app instead of just my change, and the claim was true of my change
and irrelevant to the app: **Perch was burning 6.40% of one core with the display
asleep and the cursor parked away.** For a widget whose entire pitch is being calm on a
laptop bezel, that is a bug even though nothing looks wrong.

Measured properly — `ps %cpu` is a lifetime average and reads ~2%, which is how this
hid; the honest number comes from sampling cumulative CPU time over a 90-120s window.
Then a sampling profiler said where it went, rather than me guessing.

| change | idle CPU (screen asleep) |
|---|---|
| before | **6.40%** |
| pause the 15Hz hover poll and the eye model while the screens sleep | 4.20% |
| memoise `allRecords` | 3.53% |
| skip the 60s transcript scan while the screens sleep | **2.26%** |

Three findings, each from the profiler rather than intuition:

1. **The polls ran with the screen off.** A 15Hz hover poll looking for a cursor nobody
   can move, and the eye model's three timers animating a face nobody can see. Now
   paused on `screensDidSleep` and restarted on wake — plus a direct
   `CGDisplayIsAsleep` check at startup, because the notification only fires on a
   TRANSITION and a Perch launched while the display was already asleep would poll
   anyway. (That last detail cost a measurement: the first re-test only showed 6.40 →
   5.43% because of it.)
2. **`allRecords` was the busiest frame in an idle process.** It rebuilds a record per
   remembered session — 275 here, with ISO date parsing — and is called from the rail,
   the roster, the library, the card, the surface measurement and twice inside its own
   file, several times a second, for inputs that change once a second at most. Now
   memoised on a key covering entries, live slot state, and the pin set. The pin is in
   the key deliberately: a cache that ignored it would leave the violet frame on the
   wrong cube.
3. **The 60s transcript scan ran with the screen off**, and it walks every transcript on
   the machine. Now skipped while asleep, with an immediate `refresh()` on wake so the
   rail is truthful the instant it is visible. Live session STATE is unaffected — that
   comes from the registry, not from the scan.

**Still 2.26%, and not chased further tonight.** The remaining cost is the 1Hz registry
scan and its Combine fan-out. Throttling that while asleep would likely halve it again,
but it is the path that keeps session state current, and I could not verify a
freshness-on-wake regression with the screen off. Left as a measured, named target
rather than an unverified optimisation.

Nothing here changes behaviour while the screen is on. 127/127 Swift tests.

## Fuzzing the hook (2026-08-21)

The emitter is the one component that runs inside the user's own session, on every
prompt and every tool call, so its failure mode is not a crash report — it is an error
message in the middle of their conversation. The contract is "fail open, silently,
always", and until now nothing tested it against input designed to break it.

48 cases: empty input, non-JSON, `null`, a bare array, wrong types throughout, a
900KB prompt, 5,000 emoji, ANSI escapes and a terminal title sequence inside the session
id, `../../etc/passwd` as a session id, and a tool payload with a null command — each
against four hook events.

**All 48 survived: exit 0, empty stderr.** The traversal attempt was sanitised to
`etcpasswd.json` rather than escaping the registry directory, and the ANSI escape in the
session id was stripped to `fz31m.json`. That is the earlier QA round's hardening
(M-ADP-4's tempfile transport, the filename sanitiser) doing its job — now with a test
that will notice if it ever stops.

Kept as three permanent adapter tests: no payload can make the hook fail, a session id
can never escape the registry directory, and filenames stay printable. 36 adapter tests
total.

## The line you read when a cube turns amber (2026-08-21)

Three real examples from the owner's rail, each a session actively waiting on them:

```
Needs input for: Running TaskCreate
Needs input for: Yes — everything for this batch is done and waiting on you. | …
Claude needs your permission
```

The first names a tool call. The second answers a question the user can no longer see.
None of them says why the cube is amber. The cause: the registry only ever carried
`summary`, so "what is this session FOR" had to be inferred from whatever the previous
event happened to say — a tool activity, or the model's last chatty line.

The emitter now carries the user's own request forward in an additive `task` field (set
on a prompt, carried otherwise; consumers ignore keys they do not know). The waiting
line prefers it, so an amber cube reads **"Needs input for: Add the placement picker to
settings"** — the sentence the user typed. It falls back to the previous summary only
when there is no request to name, and an explicit approval still wins outright, because
"Approve Bash: git push" already says exactly what is being asked.

Six tests, each from the failure it prevents: the request beats the last tool call, it
survives many intervening events, a new request replaces the old one, harness wrapper
text never becomes the remembered request, an explicit permission prompt is not
displaced, and a sign-off falls back to the request. 42 adapter tests, 127 Swift tests.

## "Running .agen…" — the summary feature's own bug, caught in production

An hour after shipping the tool-target summaries, this session's own rail record read:

```
summary: 'Running .agen…'
```

for a python one-liner. Cause: the path-shortening shortcut ("a path is only useful by
its leaf") ran `os.path.basename` on the whole COMMAND, and basename splits at the last
slash *anywhere* in the string — so a command that mentions a path in its middle got
truncated to fragments of that path. It only triggers when the command STARTS with `/`
or `~/`, which is why the tests written for the feature missed it entirely.

Shortening is now scoped to keys that actually hold a path (`file_path`,
`notebook_path`, `path`); a command keeps its shape. Three tests, including the exact
production string, and the assertion is on the bug's signature — the summary starting
mid-path — rather than on the path never appearing, since a command legitimately
contains one.

Found the honest way: by reading this session's own registry record after installing the
change, rather than by trusting that the tests covered it. 45 adapter tests.

## The focus marker, made checkable (2026-08-21)

A 3pt bar is easy to look at and hard to assert on, so the probe now publishes
`focusedSlotID`, `focusedTTY` and `focusOutcome` — the interesting part of this feature
is a string, not a pixel, and `focusOutcome` is what distinguishes "nothing is focused"
from "cannot tell", which is the honest-absence rule the whole feature turns on.

First run against the LIVE registry, with the console locked:

```
Terminal's front tab: /dev/ttys009
focusOutcome        : notATerminal
focusedSlotID       : None
```

Correct, and worth recording as evidence rather than as a failure: behind a lock screen
the frontmost application is `loginwindow`, not Terminal, so the marker clears itself.
That is the free "clear the highlight" signal the research pass identified, observed
working in the wild. The resolve path was verified separately against a synthetic
registry (QA §16); confirming it against the live one needs an unlocked screen with a
terminal in front, which is queued in the morning watcher.

## Where the last 2% of idle CPU actually is — a negative result

Tried and REVERTED: throttling the 1Hz registry scan to 0.2Hz while the display sleeps,
with an immediate catch-up on wake. Measured 2.26% -> 2.12% of a core: 0.14 points for
two new moving parts (a tick counter, a wake-path refresh) and up to 5s of staleness in
a path whose whole job is being truthful. Not worth it, and not the kind of change to
keep on an unverified wake path, so it is gone.

The profiler then explained why. After the three real fixes, Perch's own code barely
appears in an idle sample: the busiest Perch frame is `RailView.body` at 51 of ~7,500
samples (0.7%), and everything above it is `NSRunLoop` and the main-loop scaffolding.
The remaining ~2% is the cost of having a live window with a 1Hz publisher at all, not
of anything Perch computes.

Getting materially below it would mean not having a live SwiftUI window while the screen
is off — ordering the panel out entirely and rebuilding on wake. That is a real option
and a real behavioural change (first-frame latency on wake, and the hover zone stops
existing while it is gone), so it belongs to a decision rather than to a night of
tuning. Recorded here with the numbers so the decision can be made on evidence.

Verified after reverting: 127/127 Swift tests, live app running.

## The same waiting-line defect, in the watcher (2026-08-21)

Fixed in the Claude hook a few minutes earlier; the universal watcher had it too, in the
Amplifier harness: `summary = activity or task or "needs your input"`. `activity` is
whatever tool ran most recently, so an Amplifier session waiting on the user could read
"Working in RailWindow.swift" — which says nothing about why the cube is amber.

Now: the QUESTION if one was captured (it is the whole point of the amber cube, and the
question harness already records its text), otherwise the user's own request prefixed
with "Needs input for:", and the stale tool line only as a last resort.

Three tests, including one asserting the negative directly — whatever this build maps to
needs_input, the line must never be the last tool's file. 48 adapter tests.

## Fuzzing the watcher, and a crash it found (2026-08-21)

Same treatment as the hook, and this time it found a live bug rather than confirming
hardening. The watcher is a long-lived LaunchAgent reading files written by three other
programs, so its contract is "a bad transcript yields no observation, never an
exception" — a raise out of `observe()` kills the process, and although launchd restarts
it, every session's state goes stale in the meantime, silently.

32 hostile transcripts x 2 harnesses. **Four crashed it:** a line containing `null`, and
a line containing a bare JSON array, in both the Amplifier and Codex harnesses. Both
parse as valid JSON and then explode at the first `.get()`:

```
AttributeError: 'NoneType' object has no attribute 'get'
AttributeError: 'list' object has no attribute 'get'
```

`jsonl()` now yields only JSON OBJECTS, skipping anything else the way it already
skipped a torn last line. That is the same lesson as M-ADP-8 from the earlier QA round
(a present-but-corrupt registry frame must not be treated as a valid one), applied one
layer up.

All 32 now survive. Kept as two permanent tests: no transcript can crash a harness, and
`jsonl` skips non-object records. 50 adapter tests.

## Fuzzing the in-app scanner — and a test that proved nothing (2026-08-21)

Same treatment applied to `SessionHistoryScanner`, where the stakes are higher than the
watcher: a crash there takes the island down with it, rather than being restarted by
launchd.

**The first version of this test was worthless, and the positive control is what said
so.** It wrote hostile transcripts to invented paths — `session-3.jsonl`,
`proj3/events.jsonl` — and the scanner skipped every one of them, because Claude
requires `projects/<encoded-cwd>/<UUID>.jsonl`, Codex requires a `rollout-*.jsonl` whose
FIRST record is a `session_meta`, and Amplifier requires a `<UUID>/metadata.json` beside
its `events.jsonl`. Four green tests in 27ms, all vacuous. I only caught it because I
added a control asserting the scanner reads a VALID synthetic transcript, and that
control failed.

That is now permanent, and so is a non-empty assertion inside the fuzz itself: if the
layouts ever drift, the test fails loudly instead of passing on an empty scan.

With the real layouts (runtime 27ms → 232ms, which is itself the evidence it is now
doing the work): 12 hostile shapes across three harnesses, plus a valid Codex head with
a hostile body and a valid Amplifier `metadata.json` with a hostile `events.jsonl`, plus
a corrupt SQLite database, an absent home, and a symlink loop. **All survive**, and
everything returned is well-formed: no empty ids, no NUL bytes in ids or titles, bounded
title and summary lengths.

A confirmation rather than a bug find — but a real one this time. 132 Swift tests.

## Fuzzing the preference store (2026-08-21)

`Prefs` is read at launch, before anything is on screen, and the file is hand-edited
(the owner's own alias bug was fixed that way), synced by iCloud, and written during
crashes. A trap here means Perch does not start, with the least visible cause of any
failure it has.

16 hostile stores: empty, whitespace, non-JSON, truncated mid-object, a bare array,
`null`, a bare number, wrong types for every field at once, null for every field,
unknown enum values, NUL bytes in an alias, a 300KB alias, deep nesting, duplicate keys,
a future `v: 99`, invalid UTF-8 bytes — plus a DIRECTORY where the file should be, which
is what an iCloud sync conflict leaves behind.

Nothing traps, and an unreadable store loads as the DEFAULTS rather than Swift's zero
values — which matters more than it sounds: zero values would silently turn the face off
and hide the rail.

**One real gap found and fixed.** Enums decoded directly, so `appearance: "hologram"`
threw and took the WHOLE file with it — `showEyes: false` and `hideUntilHover: true`
were both lost. A future version's placement value, or a hand-edited typo, would have
silently reverted every other preference the user had set. Both enums now decode via
their raw string, so an unknown value costs one setting instead of all of them.

**One test of mine was wrong and the code was right.** I asserted that any existing file
means "greeting already seen"; `Prefs.load` documents the opposite for an UNREADABLE
file ("fail open, treat as fresh"), which is defensible — a stray empty file must not rob
a genuinely new user of the tour, and the cost of the other reading is only seeing it
twice. The test now pins the documented behaviour, so it stays a decision rather than an
accident.

137 Swift tests.

---

# SECTION 18 — The night in summary (2026-08-20 20:00 → 2026-08-21 05:30)

Owner asked for a nine-item queue to be worked autonomously overnight. It is done, plus
what fell out of doing it. **37 commits on `fix/adaptive-sizing`, 137 Swift tests, 50
adapter tests, 176 deterministic checks, all green, tree clean.**

## The queue

| ask | outcome |
|---|---|
| clicking a cube opens its card | a BUG: `acceptsFirstMouse` — the first click on every surface was being swallowed (§12) |
| eyes on/off | done, with the rail's height and the face's timers following it (§13) |
| top / bottom / left placement, never the Dock's edge | done; placement is a value, not a shape baked into the rects (§14) |
| the top edge must BE the notch | done — welds to the display's physical top, notch-width, cutout band left empty |
| better titles and summaries | two visible defects fixed, measured against 60 real transcripts (§15) |
| a real Amplifier mark | a growing wave, then purple two-ink, contrast measured on all 8 cube colours |
| frosted glass | done, material plus a scrim so text survives a bright wallpaper (§13) |
| hide-until-hovered | done, and later made testable (§13 + "Hide-until-hovered") |
| a genuinely useful checker | 120s → 27s, 214 drifting → 176 fixed, 15 dead checks removed (§17) |
| highlight the focused terminal | done for Apple Terminal, iTerm2 and tmux panes; no polling, no prompting (§16) |

## What the queue turned up that nobody asked for

- **The first click on every surface was being swallowed** — the headline finding.
- **6.40% of a core burned with the display asleep**, now ~2.1%, with the remainder
  profiled and named rather than guessed.
- **`derive_handle` stopped its ancestor walk at the first tty-less process**, so 6 of 9
  sessions had no `tty` or `pid` — which also disabled their liveness check.
- **A `null` line in a transcript crashed the watcher**, taking every session's freshness
  with it until launchd restarted it.
- **One unknown preference value discarded the whole prefs file.**
- Three bugs in my OWN work from earlier the same night: a summary reading
  "Running .agen…", tmux answering for the wrong pane, and the panel clipping its own
  island on the top edge.
- Quit exists now, because the app could only be stopped from a terminal.

## What actually found the bugs

Not the unit tests, mostly. Worth recording because it should shape the next session:

1. **Install it, then read what it produces.** The `.agen…` summary and the tmux
   mis-answer came from reading the live registry after shipping, not from tests.
2. **Sweep all the combinations, not the plausible ones.** `GeometryCombinationSweep`
   found the panel-clipping bug on its first run, after every scenario test had passed.
3. **Fuzz anything that parses someone else's output.** Four watcher crashes.
4. **Always write the positive control.** My first scanner fuzz was green in 27ms having
   parsed nothing at all; only a control asserting a VALID file is read caught it.
5. **Measure, do not assert.** "No idle cost" was true of my change and irrelevant to
   the app; `ps %cpu` hid it because it is a lifetime average.

## Owed, and every item needs an unlocked screen

The console locked around 03:00 and never came back, so:

1. `perch-check`'s click checks have never landed a real click (they skip behind a lock
   screen, and did so honestly).
2. `perch-bezel` has not run — it refuses behind a lock screen rather than calibrating
   against the lock wallpaper.
3. The focus marker has not been photographed on a horizontal edge since being made
   edge-aware, and 3pt of bar beside a 24pt cube is a judgement call.
4. The live-registry focus check has only been seen returning `notATerminal`, which is
   correct behind a lock screen but is not the resolve path.

`/tmp/perch-qa/morning/watch.py` is armed and runs all four on unlock, writing to
`/tmp/perch-qa/morning/`. Read `watch.log` first: everything analytic is green, so
anything it reports is real.

---

# SECTION 19 — Three bugs the owner found in ten minutes of use (2026-08-21 morning)

All three were things no test could have caught, because all three are about what
happens when a person moves a mouse.

## 1. A line above the notch pill — it was not touching the bezel

`slackEdge(.top)` returned `.top`, so 4pt of rounding-headroom padding sat on the
WELDED side and pushed the island four points down from the physical top of the display.
On a vertical edge that padding is harmless — it acts across the weld axis and cancels
against the panel's own `slackTop` — but on a horizontal edge it acts along it. The
notch illusion needs zero gap, and 4pt was enough to break it.

Horizontal edges now reserve nothing on the welded side. Verified by capturing the top
26pt of the screen: solid black to the edge, no line
(`~/Desktop/perch-shots/gap-check.png`).

## 2. Hovering the top pill highlighted a session "an inch below"

`slotUnderCursor` was vertical-only: it derived the cube index from the cursor's Y
distance and tested for the strip with `mouse.x >= maxX - stripW`. On the top edge the
cubes are a ROW, so the Y math returned whatever row index the vertical distance happened
to produce. The right-click menu used the same function, so it targeted the wrong cube
too.

Hit-testing now follows the edge, using the same constants the strip lays out with. One
subtlety found while fixing it: the strip is CENTRED in the island (its frame takes its
natural width and the enclosing stack centres it), which is also why the cubes do not
jump when the pill widens on hover — pill and strip are both centred on the notch, so
the offsets cancel. The first version of the fix assumed leading alignment and would have
been off by 18-81pt.

Verified by hovering each cube and reading back what the app thought was under the
cursor: top edge 3/3 correct, right edge 3/3 (regression).

## 3. The marker lagged behind a tab switch

It refreshed on app ACTIVATION and on the hover-enter edge. Switching tabs inside an
already-frontmost terminal fires no activation, so with the cursor already on the island
nothing re-asked until it left and came back. It now re-asks while hovering, with a 0.7s
freshness — one Apple Event per 700ms, only while somebody is looking.

**Measured end to end at 0.6s** by opening a throwaway Terminal tab (which changes the
front tty without any activation), watching the marker follow with the cursor parked on
the island, then closing the tab.

## And a measurement that lied to me first

My first attempt at that test reported "NOT within 6s" and I nearly went hunting for a
second bug. The probe is written by `relayout()`, and a focus change moves no geometry —
so no record was emitted and I was reading a frozen value. Tracing the app directly
showed the query re-running every 0.7s exactly as designed.

Fixed properly rather than worked around: `focusedSlotID` now emits its own
`focus-target` probe record, the same way `hoveredSlotID` has always emitted
`hover-target`. The marker is observable from outside the app again — which is the
difference between diagnosing this in two minutes and two hours.

139 Swift tests, 176 checks.

## The marker only moved when you hovered — and the poll was not the cause (2026-08-21)

Owner: *"the underline only moves when i hover over perch after i have done a switch."*

I assumed the cause was cadence — nothing re-asked the terminal unless you hovered — and
built adaptive polling for it. The polling was necessary but it was **not** the bug, and
tracing found the real one:

**The tty→session mapping had two inputs and only one of them retriggered it.**
`syncFocusedSlot()` ran from the `focusedTTY` sink and from hover-enter. So when the
focused tty resolved BEFORE the matching session appeared in the registry — which is the
normal case for a session whose handle was just written, or any session Perch learned
about a moment later — the join returned nothing, and since the tty never changed again,
nothing ever recomputed it. Hovering was the only other trigger, which is exactly what
the owner observed.

It now also recomputes when `slots` change. Two tests pin it: a session that appears on
an already-focused tty, and a handle filled in after the fact.

**Measured: the marker follows a real tab switch in 0.2s with the cursor nowhere near
the island** (previously: never, until you hovered).

### The polling, and what it costs

No notification exists for a tab switch inside an already-frontmost terminal, so noticing
one requires asking. Asking costs ~18.5ms warm (42ms cold — the compiled script is now
cached and reused on a serial queue, since `NSAppleScript` is not thread-safe).

A fixed 1s poll would have cost ~1.9% of a core all day. Instead the cadence follows what
the user is doing: **1s for fifteen seconds after any change, then 5s** — and nothing at
all when the frontmost app is not a terminal Perch can ask, or the display is asleep. By
arithmetic that is ~1.9% during a burst of tab switching and ~0.4% at rest.

I tried to A/B that resting cost on the live app (Finder frontmost = poll off vs Terminal
= poll on) and got −3%, i.e. **noise larger than the signal** — this repo lives in iCloud
and sync churn dominates a 35s window. So the 0.4% is arithmetic from a measured
per-query cost, not a measured delta, and it is stated that way rather than dressed up.

### Also fixed: a diagnosis that took three attempts because the app was opaque

The first test said "not within 6s" (probe only written on relayout — a focus change moves
no geometry). The second said polling worked but the marker still lagged. Only tracing the
app's own answers showed the query was right and the mapping was stale. `focusedSlotID`
now emits its own `focus-target` probe record, so the next person sees this in one step.

141 Swift tests, 176 checks.
