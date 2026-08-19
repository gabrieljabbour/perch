#!/bin/bash
# install.sh — wire Perch's ASE adapter into Claude Code hooks.
#
# Merges hook entries into ~/.claude/settings.json for these events:
#   SessionStart, Stop, SessionEnd, UserPromptSubmit, Notification,
#   PermissionRequest, PreToolUse, PostToolUse
#
# Guarantees:
#   - Backs up settings.json to ~/.claude/settings.json.perch-backup first
#     (only if that backup doesn't already exist, so re-installs never
#     overwrite the pristine pre-Perch copy).
#   - NEVER removes or reorders existing hooks. Appends only.
#   - Idempotent: re-running detects our entries and skips them.
#   - Writes settings atomically (temp file + move).
set -euo pipefail

CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
BACKUP="$SETTINGS.perch-backup"
ADAPTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_EMITTER="$ADAPTER_DIR/ase-emit.sh"
RUNTIME_DIR="${ASE_HOME:-$HOME/.agents}/bin"
EMITTER="$RUNTIME_DIR/perch-claude-hook"
HOOK_EVENTS="SessionStart Stop SessionEnd UserPromptSubmit Notification PermissionRequest PreToolUse PostToolUse"

# Probe python3 by OUTPUT, not exit code: a broken PATH shim (e.g. a 0-byte
# homebrew stub) can "succeed" while doing nothing. ASE_PYTHON overrides.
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
if [ -z "$PY" ]; then
  echo "error: no working python3 found (tried PATH, /usr/bin, /usr/local, homebrew)." >&2
  echo "       Set ASE_PYTHON=/path/to/python3 and retry." >&2
  exit 1
fi

mkdir -p "$CLAUDE_DIR" "$RUNTIME_DIR"
if [ ! -f "$SETTINGS" ]; then
  echo '{}' > "$SETTINGS"
fi

if [ ! -f "$BACKUP" ]; then
  cp "$SETTINGS" "$BACKUP"
  echo "backup written: $BACKUP"
else
  echo "backup already exists (left untouched): $BACKUP"
fi

# Hooks should not execute out of a movable/iCloud repository. A stable runtime
# copy survives repo moves and avoids Files & Folders restrictions in background
# processes. Reinstalling refreshes it atomically enough for this single script.
cp "$SOURCE_EMITTER" "$EMITTER"
chmod +x "$EMITTER"

SETTINGS="$SETTINGS" EMITTER="$EMITTER" HOOK_EVENTS="$HOOK_EVENTS" \
"$PY" - <<'PYEOF'
import json, os, shlex, sys, tempfile

settings_path = os.environ["SETTINGS"]
emitter = os.environ["EMITTER"]
hook_events = os.environ["HOOK_EVENTS"].split()

try:
    with open(settings_path) as f:
        settings = json.load(f)
except json.JSONDecodeError as e:
    print(f"error: {settings_path} is not valid JSON ({e}).", file=sys.stderr)
    print("Fix it by hand, or restore the backup:", file=sys.stderr)
    print(f"  cp {settings_path}.perch-backup {settings_path}", file=sys.stderr)
    sys.exit(1)
if not isinstance(settings, dict):
    print(f"error: {settings_path} must contain a JSON object.", file=sys.stderr)
    sys.exit(1)

hooks = settings.setdefault("hooks", {})
if not isinstance(hooks, dict):
    print("error: settings.json 'hooks' key is not an object; refusing to touch it.", file=sys.stderr)
    sys.exit(1)

added, updated, skipped = [], [], []
for event_name in hook_events:
    # The repository may live in a path containing spaces (for example iCloud
    # Drive's "Mobile Documents"). Hook commands are shell strings, so the
    # executable path must be quoted rather than concatenated raw.
    command = f"{shlex.quote(emitter)} {shlex.quote(event_name)}"
    entries = hooks.setdefault(event_name, [])
    if not isinstance(entries, list):
        print(f"error: settings.json hooks.{event_name} is not a list; skipping.", file=sys.stderr)
        continue
    already = False
    migrated = False
    for group in entries:
        if not isinstance(group, dict):
            continue
        for hook in group.get("hooks", []):
            if not isinstance(hook, dict):
                continue
            old = str(hook.get("command", ""))
            if ("adapters/claude-code/ase-emit.sh" not in old
                    and "perch-claude-hook" not in old):
                continue
            # Repositories move. Rewrite an existing Perch hook in place instead
            # of leaving a dead absolute path and appending a duplicate hook.
            if old != command:
                hook["command"] = command
                migrated = True
            already = True
    if already:
        (updated if migrated else skipped).append(event_name)
        continue
    entries.append({"hooks": [{"type": "command", "command": command}]})
    added.append(event_name)

if not added and not updated:
    print("all hook entries already present; nothing to do.")
    sys.exit(0)

# Atomic write: temp file in same dir, then rename.
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(settings_path), prefix=".settings-")
try:
    with os.fdopen(fd, "w") as f:
        json.dump(settings, f, indent=2)
        f.write("\n")
    os.replace(tmp, settings_path)
except BaseException:
    try:
        os.unlink(tmp)
    except OSError:
        pass
    raise

if added:
    print("added hook entries for: " + ", ".join(added))
if updated:
    print("updated moved hook entries for: " + ", ".join(updated))
if skipped:
    print("already present, skipped: " + ", ".join(skipped))
PYEOF

echo ""
echo "Perch adapter installed. Claude Code will now emit ASE events to:"
echo "  ~/.agents/events.sock        (if a listener is up)"
echo "  ~/.agents/sessions/*.json    (always)"
echo ""
echo "Uninstall: run $ADAPTER_DIR/uninstall.sh"
