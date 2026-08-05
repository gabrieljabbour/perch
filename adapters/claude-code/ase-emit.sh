#!/bin/bash
# ase-emit.sh <ClaudeHookEventName>
#
# Claude Code hooks adapter for ASE (spec/ASE.md).
# Reads the hook's JSON payload on stdin, translates it to an ASE v1 event,
# updates the ~/.agents/sessions registry atomically, and — if a listener is
# up — also sends the event to ~/.agents/events.sock.
#
# Contract notes:
#   - ALWAYS exits 0. A hooks adapter must never break Claude Code itself.
#   - Fail-open everywhere: no usable python3, missing socket, unparseable
#     payload — all silently degrade to "registry write only" or no-op.
#
# Mapping (Claude hook event -> ASE event):
#   SessionStart      -> spawned
#   UserPromptSubmit  -> working      (a turn just began)
#   Notification      -> needs_input  (the crown jewel: permission/idle prompt)
#   Stop              -> done         (turn complete, awaiting next instruction)
#   SessionEnd        -> ended

# Intentionally NOT `set -e`: every failure path must fail open.
set -uo pipefail

HOOK_EVENT="${1:-}"
AGENT_ROOT="${ASE_HOME:-$HOME/.agents}"
SOCK="$AGENT_ROOT/events.sock"
SESSIONS_DIR="$AGENT_ROOT/sessions"

mkdir -p "$SESSIONS_DIR" 2>/dev/null || true

# Hook payloads arrive on stdin. Guard against a missing/closed stdin.
STDIN_JSON="$(cat 2>/dev/null || true)"

# Probe python3 by OUTPUT, not exit code: a broken shim (e.g. empty homebrew
# stub) "succeeds" while doing nothing. ASE_PYTHON overrides detection.
ase_find_python() {
  local cand
  if [ -n "${ASE_PYTHON:-}" ]; then
    if [ "$("$ASE_PYTHON" -c 'print(7)' 2>/dev/null)" = "7" ]; then
      printf '%s' "$ASE_PYTHON"; return 0
    fi
  fi
  for cand in python3 /usr/bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
    command -v "$cand" >/dev/null 2>&1 || continue
    if [ "$("$cand" -c 'print(7)' 2>/dev/null)" = "7" ]; then
      printf '%s' "$cand"; return 0
    fi
  done
  return 1
}
PY="$(ase_find_python || true)"
[ -n "$PY" ] || exit 0

HOOK_EVENT="$HOOK_EVENT" \
STDIN_JSON="$STDIN_JSON" \
SOCK="$SOCK" \
SESSIONS_DIR="$SESSIONS_DIR" \
"$PY" - <<'PYEOF' 2>/dev/null || true
import json, os, socket, sys, tempfile
from datetime import datetime, timezone

hook_event = os.environ.get("HOOK_EVENT", "")
sock_path = os.environ["SOCK"]
sessions_dir = os.environ["SESSIONS_DIR"]
raw = os.environ.get("STDIN_JSON", "")

try:
    payload = json.loads(raw) if raw.strip() else {}
except Exception:
    payload = {}

def s(v, default=""):
    return v if isinstance(v, str) else default

def oneline(text, limit=80):
    text = " ".join(s(text).split())
    return text[: limit - 1] + "…" if len(text) > limit else text

EVENT_MAP = {
    "SessionStart":     "spawned",
    "UserPromptSubmit": "working",
    "Notification":     "needs_input",
    "Stop":             "done",
    "SessionEnd":       "ended",
}
ase_event = EVENT_MAP.get(hook_event)
if ase_event is None:
    sys.exit(0)  # unknown hook event: nothing to say

session = s(payload.get("session_id")) or "unknown"
cwd = s(payload.get("cwd"))
project = os.path.basename(cwd.rstrip("/")) if cwd else ""

# Summary: the one line a human sees on the rail.
if hook_event == "UserPromptSubmit":
    summary = oneline(payload.get("prompt", "")) or "working on prompt"
elif hook_event == "Notification":
    summary = oneline(payload.get("message", "")) or "needs your input"
elif hook_event == "SessionStart":
    summary = "session started"
elif hook_event == "Stop":
    summary = "turn complete, awaiting input"
else:
    summary = "session ended"

# Attention: needs_input is the only event allowed to ask for the user.
# Permission prompts are time-sensitive (they block real work) -> high.
if ase_event == "needs_input":
    msg = s(payload.get("message")).lower()
    priority = "high" if "permission" in msg else "med"
else:
    priority = "low"

now = datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
event = {
    "v": 1,
    "session": session,
    "agent": "claude-code",
    "parent": s(payload.get("parent_session_id")) or None,
    "project": project,
    "cwd": cwd,
    "ts": now,
    "event": ase_event,
    "summary": summary,
    "artifact": None,
    "attention": {"priority": priority, "expires": None},
}
line = json.dumps(event) + "\n"

# Channel (b): registry, atomic (tmp + rename in same dir). Always attempted.
try:
    os.makedirs(sessions_dir, exist_ok=True)
    # Sanitize: only uuid-ish session ids are used as filenames.
    safe = "".join(c for c in session if c.isalnum() or c in "-_")
    if safe:
        target = os.path.join(sessions_dir, f"{safe}.json")
        fd, tmp = tempfile.mkstemp(dir=sessions_dir, prefix=".tmp-")
        with os.fdopen(fd, "w") as f:
            f.write(line)
        os.replace(tmp, target)
except Exception:
    pass

# Channel (a): unix socket, best effort, <=1s timeout, only if it exists.
try:
    if os.path.exists(sock_path):
        conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        conn.settimeout(1.0)
        conn.connect(sock_path)
        conn.sendall(line.encode())
        conn.close()
except Exception:
    pass
PYEOF

exit 0
