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
#   Notification      -> needs_input  (idle/question notification)
#   PermissionRequest -> needs_input  (an exact tool approval request)
#   PreToolUse        -> working      (a tool is entering permission evaluation)
#   PostToolUse       -> working      (an approved tool completed)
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

# M-ADP-4: the full hook payload (which can embed multi-MB prompts/tool_input) must
# not travel via an environment variable — execve fails silently past kern.argmax and
# the event vanishes. Carry it in a private tempfile instead; env only carries the
# small values. Intentionally fail-open at every step: a bad tempdir must never break
# the hook.
PAYLOAD_FILE="$(mktemp "${TMPDIR:-/tmp}/perch-ase-payload.XXXXXX" 2>/dev/null || true)"
if [ -n "$PAYLOAD_FILE" ]; then
  printf '%s' "$STDIN_JSON" > "$PAYLOAD_FILE" 2>/dev/null || PAYLOAD_FILE=""
fi

HOOK_EVENT="$HOOK_EVENT" \
ASE_PAYLOAD_FILE="$PAYLOAD_FILE" \
STDIN_JSON="" \
SOCK="$SOCK" \
SESSIONS_DIR="$SESSIONS_DIR" \
"$PY" - <<'PYEOF' 2>/dev/null || true
import json, os, re, socket, subprocess, sys, tempfile
import socket as socket_mod
from datetime import datetime, timezone

hook_event = os.environ.get("HOOK_EVENT", "")
sock_path = os.environ["SOCK"]
sessions_dir = os.environ["SESSIONS_DIR"]
raw = ""
_payload_file = os.environ.get("ASE_PAYLOAD_FILE", "")
if _payload_file:
    try:
        with open(_payload_file, errors="replace") as _fh:
            raw = _fh.read()
    except Exception:
        raw = ""
if not raw:
    raw = os.environ.get("STDIN_JSON", "")

try:
    payload = json.loads(raw) if raw.strip() else {}
except Exception:
    payload = {}

def s(v, default=""):
    return v if isinstance(v, str) else default

def oneline(text, limit=80):
    text = s(text)
    text = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", text)
    text = re.sub(r"!\[([^\]]*)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    text = text.replace("```", "").replace("`", "")
    text = " ".join(text.split())
    return text[: limit - 1] + "…" if len(text) > limit else text

EVENT_MAP = {
    "SessionStart":     "spawned",
    "UserPromptSubmit": "working",
    "PreToolUse":       "working",
    "PostToolUse":      "working",
    "Notification":     "needs_input",
    "PermissionRequest":"needs_input",
    "Stop":             "done",
    "SessionEnd":       "ended",
}
ase_event = EVENT_MAP.get(hook_event)
if ase_event is None:
    sys.exit(0)  # unknown hook event: nothing to say

session = s(payload.get("session_id")) or "unknown"
cwd = s(payload.get("cwd"))
project = os.path.basename(cwd.rstrip("/")) if cwd else ""

previous_summary = ""
previous_event = ""
previous_task = ""
try:
    with open(os.path.join(sessions_dir, session + ".json"), errors="replace") as f:
        previous = json.load(f)
    if previous.get("agent") == "claude-code":
        previous_summary = oneline(previous.get("summary"))
        previous_event = s(previous.get("event"))
        # The user's own last request, carried forward across events. The registry
        # only ever held `summary`, so "what is this session FOR" had to be guessed
        # from whatever the previous event happened to say — which is why the rail
        # read "Needs input for: Running TaskCreate" while a session waited on the
        # user. Consumers ignore unknown keys, so this is additive.
        previous_task = oneline(previous.get("task"))
except Exception:
    pass

generic = {
    "", "working", "working on prompt", "session started", "session ended",
    "turn complete, awaiting input", "needs your input",
    "claude is waiting for your input",
}

def meaningful(text):
    return oneline(text).lower().rstrip(".") not in generic


# Harness wrapper text is not the user talking, so it must not become the line a human
# reads on the rail. The consumer strips the same things for TITLES (TitleQuality); the
# summary needs it too, because the owner's rail showed
# "<local-command-caveat>Caveat: The messages below were…" as a session's summary.
SCAFFOLD_TAGS = ("local-command-caveat", "command-name", "command-message",
                 "command-args", "local-command-stdout", "system-reminder",
                 "user-prompt-submit-hook", "user-memory-input")


def strip_scaffolding(text):
    out = text or ""
    for tag in SCAFFOLD_TAGS:
        out = re.sub(r"<%s>.*?</%s>" % (tag, tag), " ", out, flags=re.S | re.I)
        out = re.sub(r"<%s>.*" % tag, " ", out, flags=re.S | re.I)
    out = re.sub(r"Caveat: The messages below were generated by the user[^.]*\.",
                 " ", out, flags=re.I)
    out = re.sub(r"^\s*\[(?:Request interrupted|Tool use was rejected)[^\]]*\]", " ", out)
    return oneline(out)


# What a tool is actually DOING, not merely which tool it is.
#
# "Running Bash" was on the owner's rail for two live sessions at once and told them
# nothing about either. Every one of these targets is already in the hook payload; not
# reading it was the whole defect. Verbs differ per tool because "Running Read" is not
# English.
TOOL_VERBS = {
    "Bash": ("Running", ("command", "description")),
    "BashOutput": ("Running", ("command",)),
    "Read": ("Reading", ("file_path", "notebook_path")),
    "Write": ("Writing", ("file_path",)),
    "Edit": ("Editing", ("file_path",)),
    "MultiEdit": ("Editing", ("file_path",)),
    "NotebookEdit": ("Editing", ("notebook_path",)),
    "Grep": ("Searching for", ("pattern",)),
    "Glob": ("Looking for", ("pattern",)),
    "Task": ("Delegating", ("description", "prompt")),
    "WebFetch": ("Fetching", ("url",)),
    "WebSearch": ("Searching the web for", ("query",)),
}

# Keys whose value IS a path, and may therefore be shortened to its leaf. A COMMAND is
# not one of them, however much it looks like one: `os.path.basename` on
# "/usr/bin/python3 -c 'open(\"~/.agents/sessions/x.json\")'" splits at the last slash
# ANYWHERE in the string, which put "Running .agen…" on the owner's rail describing a
# python one-liner. Found in production, an hour after shipping the feature.
PATH_KEYS = ("file_path", "notebook_path", "path")


def tool_activity(tool, tool_input):
    """One line describing the tool call, or just the tool name if it has no target."""
    tool = oneline(tool)
    if not tool:
        return ""
    verb, keys = TOOL_VERBS.get(tool, ("Running", ()))
    target = ""
    used_key = ""
    if isinstance(tool_input, dict):
        for key in keys:
            value = tool_input.get(key)
            if isinstance(value, str) and value.strip():
                target, used_key = oneline(value), key
                break
    if not target:
        return oneline("Running " + tool)
    # A path is only useful by its leaf: the rail has one line, and the folder is
    # already shown on the card. Only for keys that actually hold a path.
    if used_key in PATH_KEYS and (target.startswith("/") or target.startswith("~/")):
        target = os.path.basename(target.rstrip("/")) or target
    if len(target) > 58:
        target = target[:57].rstrip() + "\u2026"
    return oneline("%s %s" % (verb, target))

# Summary: the one line a human sees on the rail.
if hook_event == "UserPromptSubmit":
    summary = strip_scaffolding(payload.get("prompt", "")) or "working on prompt"
elif hook_event in ("PreToolUse", "PostToolUse"):
    tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
    summary = tool_activity(payload.get("tool_name", ""), tool_input) or "working"
    # A tool call says what is happening NOW, but the user's request says what the
    # session is FOR. Keep the request when the tool adds nothing to it.
    if summary == "working" and meaningful(previous_summary):
        summary = previous_summary
elif hook_event in ("Notification", "PermissionRequest"):
    summary = oneline(payload.get("message", "")) or "needs your input"
    if hook_event == "PermissionRequest" and not meaningful(summary):
        tool = oneline(payload.get("tool_name", ""))
        tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
        detail = oneline(tool_input.get("command") or tool_input.get("file_path") or "")
        summary = oneline("Approve %s%s" % (tool or "tool use", (": " + detail) if detail else ""))
    # Prefer the user's REQUEST over the last thing that happened. "Needs input for:
    # Running TaskCreate" tells you nothing about why a cube is amber; the sentence you
    # typed does. Falls back to the previous summary only when there is no task.
    context = previous_task if meaningful(previous_task) else previous_summary
    if not meaningful(summary) and meaningful(context):
        summary = oneline("Needs input for: " + context)
elif hook_event == "SessionStart":
    summary = "session started"
elif hook_event == "Stop":
    summary = strip_scaffolding(payload.get("last_assistant_message", ""))
    # A closing pleasantry is not a summary of the turn. When the model signed off, the
    # user's own last request describes the session far better than "Done! Let me know
    # if you need anything else."
    if re.match(r"(?i)^(done|all set|fixed|sure|of course|great|perfect|thanks)\b",
                summary or "") and len(summary) < 80:
        fallback = previous_task if meaningful(previous_task) else previous_summary
        if meaningful(fallback):
            summary = fallback
    if not meaningful(summary) and previous_event in ("spawned", "working"):
        summary = previous_summary if meaningful(previous_summary) else "turn complete, awaiting input"
    elif not meaningful(summary):
        summary = "turn complete, awaiting input"
else:
    summary = previous_summary if meaningful(previous_summary) else "session ended"

# Attention: needs_input is the only event allowed to ask for the user.
# Permission prompts are time-sensitive (they block real work) -> high.
if ase_event == "needs_input":
    msg = s(payload.get("message")).lower()
    is_permission = hook_event == "PermissionRequest" or any(
        word in msg for word in ("permission", "approve", "approval")
    )
    priority = "high" if is_permission else "med"
    kind = "confirm" if is_permission else "question"
else:
    priority = "low"
    kind = None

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
    # Additive field, ignored by consumers that do not know it. Set when the user
    # speaks, carried forward otherwise, so every later event can still answer
    # "what did they ask for".
    "task": (strip_scaffolding(payload.get("prompt", ""))
             if hook_event == "UserPromptSubmit" else previous_task),
    "artifact": None,
    "attention": {"priority": priority, "expires": None},
}
if kind:
    event["attention"]["kind"] = kind

# handle (ASE v1.1): where this session physically lives, so a supervisor can focus
# it — and so it can tell the session is over when the terminal closes.
#
# This works because the hook process is a DESCENDANT of the harness, which inherited
# the terminal's environment, so the terminal's own markers are readable right here.
# Re-derived on every event, so a tab drag or a reattach self-heals.
# Fail-open: any problem omits `handle` entirely. An absent handle is the normal
# case and inventing one is worse than having none.
def derive_handle():
    env = os.environ
    kind = ident = None
    if env.get("ITERM_SESSION_ID"):
        # w0t1p0:UUID — the part after the colon survives tab drags between windows,
        # unlike the window/tab indices before it.
        raw = env["ITERM_SESSION_ID"]
        kind, ident = "iterm2", (raw.split(":", 1)[1] if ":" in raw else raw)
    elif env.get("TMUX") and env.get("TMUX_PANE"):
        socket = env["TMUX"].split(",")[0]
        kind, ident = "tmux", "%s:%s" % (socket, env["TMUX_PANE"])
    elif env.get("WEZTERM_PANE"):
        kind, ident = "wezterm", env["WEZTERM_PANE"]
    elif env.get("KITTY_WINDOW_ID"):
        kind, ident = "kitty", env["KITTY_WINDOW_ID"]
    elif env.get("TERM_SESSION_ID"):
        kind, ident = "apple-terminal", env["TERM_SESSION_ID"]
    elif env.get("TERM_PROGRAM") in ("vscode", "Cursor"):
        # VS Code can be raised by workspace path but its terminal panel cannot be
        # addressed, so the id is the cwd and consumers report a degraded focus.
        kind, ident = "vscode", cwd

    # The tty-owning ancestor: the topmost parent still sharing a real tty. Also the
    # pid a consumer uses to notice the terminal has closed.
    tty = pid = None
    try:
        # os.getppid(), not $PPID: bash does not export PPID, so reading it from the
        # environment silently yielded 0 and no tty/pid was ever reported — which
        # would have quietly disabled the consumer's liveness check.
        cur = int(env.get("ASE_PPID") or os.getppid())
        for _ in range(24):
            if cur <= 1:
                break
            out = subprocess.run(["ps", "-o", "ppid=,tty=", "-p", str(cur)],
                                 capture_output=True, text=True, timeout=2).stdout.split()
            if len(out) < 2:
                break
            parent, dev = int(out[0]), out[1]
            if dev in ("??", "?", "-"):
                # KEEP WALKING. Claude Code spawns hooks detached, so the immediate
                # ancestors have no controlling tty while `claude` itself, two or three
                # levels up, does. Breaking here left 6 of 9 live sessions on this
                # machine with neither tty nor pid — which disables the consumer's
                # liveness check (kill(pid, 0)) and makes a focused-session highlight
                # impossible, since tty is the only key that joins to a terminal.
                cur = parent
                continue
            # macOS `ps -o tty=` prints "s004" for /dev/ttys004 (and sometimes
            # "ttys004"); normalise both, or the device path never resolves.
            if dev.startswith("/dev/"):
                dev_path = dev
            elif dev.startswith("tty") or dev.startswith("cu."):
                dev_path = "/dev/" + dev
            else:
                dev_path = "/dev/tty" + dev
            tty, pid = dev_path, cur
            cur = parent
    except Exception:
        pass

    if kind is None and tty is None:
        return None                      # a launchd/ssh/VS Code task: not focusable
    h = {"kind": kind or "tty", "host": socket_mod.gethostname(),
         "confidence": "reported"}
    if ident: h["id"] = ident
    if tty: h["tty"] = tty
    if pid: h["pid"] = pid
    return h

try:
    _handle = derive_handle()
except Exception:
    _handle = None
if _handle:
    event["handle"] = _handle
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
[ -n "$PAYLOAD_FILE" ] && rm -f "$PAYLOAD_FILE" 2>/dev/null || true

exit 0
