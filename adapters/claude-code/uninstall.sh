#!/bin/bash
# uninstall.sh — remove Perch's ASE adapter from Claude Code.
#
# Two-step safety:
#   1. Stash the CURRENT settings.json at settings.json.pre-uninstall
#      (so the uninstall itself is reversible).
#   2. Surgically remove only entries whose command references this adapter's
#      emitter, leaving everything else intact. We never wholesale-restore
#      settings.json.perch-backup: it froze at install time, and restoring it
#      would destroy unrelated user edits made since (the H-ADP-1 data-loss bug).
set -euo pipefail

CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
BACKUP="$SETTINGS.perch-backup"
PRE_UNINSTALL="$SETTINGS.pre-uninstall"
EMITTER_PATH_FRAGMENTS="perch/adapters/claude-code/ase-emit.sh|perch-claude-hook"

if [ ! -f "$SETTINGS" ]; then
  echo "no settings.json found; nothing to do."
  exit 0
fi

cp "$SETTINGS" "$PRE_UNINSTALL"
echo "current settings stashed: $PRE_UNINSTALL"

# H-ADP-1: NEVER restore $BACKUP over the current settings. The pre-Perch snapshot is
# frozen at install time; anything the user changed since (other hooks, model config,
# permissions) would be silently destroyed by a wholesale restore. Always remove
# Perch's entries surgically. $BACKUP is kept on disk as install provenance.
echo "removing Perch hook entries surgically (your other settings stay verbatim)..."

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
  echo "error: no working python3 found; settings unchanged (stash at $PRE_UNINSTALL)." >&2
  exit 1
fi

SETTINGS="$SETTINGS" FRAGMENTS="$EMITTER_PATH_FRAGMENTS" \
"$PY" - <<'PYEOF'
import json, os, tempfile

settings_path = os.environ["SETTINGS"]
fragments = os.environ["FRAGMENTS"].split("|")

with open(settings_path) as f:
    settings = json.load(f)

hooks = settings.get("hooks")
if isinstance(hooks, dict):
    for event_name, entries in list(hooks.items()):
        if not isinstance(entries, list):
            continue
        kept = [
            group for group in entries
            if not (
                isinstance(group, dict)
                and any(any(fragment in str(h.get("command", "")) for fragment in fragments)
                        for h in group.get("hooks", []) if isinstance(h, dict))
            )
        ]
        if kept:
            hooks[event_name] = kept
        else:
            del hooks[event_name]

fd, tmp = tempfile.mkstemp(dir=os.path.dirname(settings_path), prefix=".settings-")
with os.fdopen(fd, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
os.replace(tmp, settings_path)
print("Perch hook entries removed; all other settings untouched.")
PYEOF
