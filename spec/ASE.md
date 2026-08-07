 # ASE — Agent Session Events, v1

A minimal protocol for AI-agent harnesses to report session lifecycle state to a
local supervisor UI. Think of it as a tiny OpenTelemetry, scoped to one question:
**"what are my agents doing right now, and which ones need me?"**

Design constraints:

- **Stateless emitters.** An emitter holds no connection, no daemon, no retry
:  queue. It fires an event and exits. If no one is listening, nothing breaks.
- **Fail-open.** Every transport is best-effort. The file registry is the
  fallback that always works.
- **Zero dependencies.** Emitters use bash + python3 stdlib (or less). No
  package installs, no services to babysit.

---

## 1. Transports

Events are delivered over two channels. Emitters MUST do (b); they SHOULD do (a).

### (a) Unix socket — live events

Newline-delimited JSON (one event per line) written to a local unix socket:

```
~/.agents/events.sock
```

If the socket file does not exist or the connection fails, the emitter MUST
silently skip this channel. Recommended connect timeout: ≤ 1 second.

### (b) File registry — source of truth for rehydration

Every emitter also maintains a file per session:

```
~/.agents/sessions/<session-id>.json
```

This file contains the **latest event only** (same schema as the wire event).
It MUST be written atomically: write to a temp file in the same directory, then
`mv` over the target.

Consumers treat the registry as the source of truth for reconstructing state
after a restart: scan the directory, read each file, sort by `ts`. The socket is
an optimization for live updates; the registry is the ground truth.

Staleness rule for consumers: if an event claims a long-lived state (`working`,
`needs_input`, `blocked`) but its `ts` is older than the emitter's expected
heartbeat interval (default assumption: 60s for `working`, none required for
others), the consumer should display the state as **stale**, never silently
trust it.

Abandonment rule for consumers: emitters die without warning (a killed harness
never sends `ended`), so an entry in ANY non-terminal state whose `ts` is older
than the consumer's abandonment window MUST be treated as `ended`. Without this
a single crash leaves a permanent `needs_input` in the registry, and a
supervisor that cries wolf forever is worse than no supervisor. Perch uses 6h
(`SessionStore.abandonedAfter`) and never writes the correction back to disk —
the registry belongs to the emitter.

### Derived emitters

An emitter that *infers* state by reading a harness's own transcript (rather
than being called by it) is still a conforming emitter, and must additionally:

- **Respect ownership.** Never write a registry file whose existing `agent`
  differs from its own — that file belongs to a better-informed emitter.
- **Be honest about fidelity.** A transcript reveals that a turn ended; it does
  not reveal that the agent is blocked on a permission prompt. Do not synthesize
  `needs_input` from the absence of activity: `idle` is the correct, non-alarming
  state for "waiting at a prompt", and mislabeling it burns the one event a user
  is allowed to be interrupted for.
- **Bound its own footprint.** Cap concurrently reported sessions and say what
  was dropped; a rail with forty tiles is not a rail.

`adapters/universal/ase-watch` is the reference implementation.

---

## 2. Event schema (v1)

Every event is a single JSON object:

```json
{
  "v": 1,
  "session": "<uuid>",
  "agent": "<e.g. claude-code>",
  "parent": "<uuid|null>",
  "project": "<path|name>",
  "cwd": "<path>",
  "ts": "<iso8601>",
  "event": "spawned|working|idle|needs_input|blocked|done|failed|ended",
  "summary": "<one-line human-readable status>",
  "artifact": "<pr-url|file-path|null>",
  "attention": {
    "priority": "low|med|high",
    "expires": "<iso8601|null>"
  }
}
```

Field rules:

| Field | Rule |
|---|---|
| `v` | Protocol version. Integer. `1` for this spec. |
| `session` | UUID identifying one agent session. Stable for the session's lifetime; all events in a session carry the same value. This is the correlation key. |
| `agent` | Emitter identity, lowercase, hyphenated: `claude-code`, `amplifier`, `codex`, `ase-wrap`, etc. Consumers and derived emitters use it for ownership: never overwrite a registry file whose `agent` is not yours. |
| `parent` | Session UUID of the spawning session, or `null` for top-level sessions. |
| `project` | Human-meaningful project name or path. Whatever groups well in a UI. |
| `cwd` | Working directory of the agent, if known; empty string otherwise. |
| `ts` | ISO 8601 timestamp with timezone, UTC preferred (`2026-08-04T22:30:16Z`). |
| `event` | One of the eight lifecycle events (below). |
| `summary` | One line, present-tense, for a human glancing at a status rail. ≤ ~80 chars. No newlines. |
| `artifact` | Optional pointer to output: a PR URL, a diff path, a log file. `null` if none. |
| `attention.priority` | How loudly a consumer may surface this event. See §4. |
| `attention.expires` | After this time the event should no longer interrupt the user. `null` = no expiry. |

Emitters MUST NOT add fields to the wire schema. Carry extras inside `summary`
or out-of-band.

---

## 3. Lifecycle events

```
spawned ──> working <──> idle ──> done ──> ended
    │           │                 ▲
    │           ├──> needs_input ─┤  (returns to working/idle after answer)
    │           ├──> blocked ─────┤  (waiting on something external)
    │           └──> failed ──────┤
    └────────────────────────────────> ended
```

| Event | Meaning |
|---|---|
| `spawned` | Session exists. First event of a session; emitted once. |
| `working` | Agent is actively doing something. Long-running emitters send this periodically (heartbeat, recommended ≤ 30–60s). |
| `idle` | Agent is alive but waiting for its next instruction (e.g. at a prompt, turn complete). Not an alarm state. |
| `needs_input` | **The crown jewel.** The agent cannot proceed without a human judgment call: a permission request, an ambiguous instruction, an approval gate. This is the only state whose default consumer behavior may be interruptive. |
| `blocked` | Stuck on something external that does not require a decision from *this* user right now (network, another session, a lock). Surface quietly. |
| `done` | The assigned task completed successfully. Informational; NOT an interruption. |
| `failed` | The task ended in error. Include the reason in `summary`. |
| `ended` | Session is over. Terminal state; consumers may archive or dim the session. |

Rules:

- Every session starts with exactly one `spawned` and ends with at most one `ended`.
- `done`/`failed` describe the *task*; `ended` describes the *session*. A
  completed harness typically emits `done` (or `failed`) followed by `ended`.
- `needs_input` should always carry `attention.priority` ≥ `med`.
- `summary` must be rewritten on every event — consumers show the newest one.

---

## 4. Attention semantics

`attention` tells the consumer how much it may violate the user's focus:

| Priority | Consumer behavior |
|---|---|
| `low` | Update state silently. Never animate, badge, or notify. (`working`, `idle`, `done`, `ended`) |
| `med` | Passive badge / gentle indicator. Notification only if the user has asked for it. (`needs_input` default, `blocked`) |
| `high` | Allowed to interrupt (notification, motion). Reserve for time-sensitive `needs_input` (e.g. a permission prompt that blocks expensive work) and expensive `failed` states. |

`attention.expires` lets an emitter say "if the user hasn't responded by then,
stop nagging" (e.g. a prompt whose answer is no longer relevant).

---

## 5. Adoption guide

Adopting ASE is one print statement plus one file write. Minimal emitter:

```bash
SESSION="$(uuidgen | tr 'A-Z' 'a-z')"
TS="$(python3 -c 'from datetime import datetime,timezone;print(datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00","Z"))')"
mkdir -p ~/.agents/sessions
printf '{"v":1,"session":"%s","agent":"my-agent","parent":null,"project":"demo","cwd":"%s","ts":"%s","event":"spawned","summary":"started","artifact":null,"attention":{"priority":"low","expires":null}}\n' \
  "$SESSION" "$PWD" "$TS" \
  | tee ~/.agents/sessions/"$SESSION".json \
  | python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.settimeout(1); s.connect(__import__("os").path.expanduser("~/.agents/events.sock")); s.sendall(sys.stdin.buffer.read())' 2>/dev/null || true
```

(Real emitters should JSON-escape properly — use the bundled
`adapters/claude-code/ase-emit.sh` or the emission helper in `shim/ase-wrap` as
reference implementations.)

A supervisor (consumer) needs only:

1. `ls ~/.agents/sessions/` + parse each file → current world state.
2. Listen on `~/.agents/events.sock` for live updates → merge by `session`.

That's the whole protocol.

---

## 6. Directory layout

```
~/.agents/
├── events.sock          # live event stream (NDJSON over AF_UNIX); may not exist
└── sessions/
    ├── <uuid>.json      # latest event for that session (atomic writes only)
    └── ...
```

Consumers may delete registry files for sessions whose last event is `ended`
and whose `ts` is older than their retention window. Emitters never delete
other sessions' files.
 