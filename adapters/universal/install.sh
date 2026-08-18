#!/bin/bash
# install.sh — run ase-watch in the background, at login, forever.
#
# Installs a user LaunchAgent (no root, no sudo) that keeps ase-watch alive:
#   ~/Library/LaunchAgents/com.perch.ase-watch.plist
#
# Guarantees:
#   - Idempotent: re-running replaces the agent cleanly (bootout then bootstrap).
#   - Writes the plist atomically.
#   - Touches nothing belonging to any AI harness. Unlike the Claude Code
#     adapter this installs NO hooks and edits NO harness config, because it
#     works by reading transcripts. In particular it does not take Codex's
#     `notify` slot, which on this machine is already held by Codex Computer Use.
#
# Uninstall: ./uninstall.sh
set -euo pipefail

ADAPTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_WATCHER="$ADAPTER_DIR/ase-watch"
LABEL="com.perch.ase-watch"
LOG_DIR="$HOME/.agents/logs"
RUNTIME_DIR="$HOME/.agents/bin"
WATCHER="$RUNTIME_DIR/ase-watch"
STANDARD_DIR="$HOME/Library/LaunchAgents"
FALLBACK_DIR="$HOME/.agents/launchagents"

# Some migrated macOS accounts have a ~/Library/LaunchAgents directory owned by
# the previous numeric uid. Do not ask for sudo or change its ownership just to run
# Perch: launchctl can bootstrap a plist from a private, user-owned directory too.
if [ -d "$STANDARD_DIR" ] && [ -w "$STANDARD_DIR" ]; then
  PLIST_DIR="$STANDARD_DIR"
  LOGIN_NOTE="loads automatically at login"
else
  PLIST_DIR="$FALLBACK_DIR"
  LOGIN_NOTE="loaded for this login session (rerun tools/perch-dev install after a restart)"
fi
PLIST="$PLIST_DIR/$LABEL.plist"

# Apple's python3 is always real; a `python3` on PATH may be a 0-byte stub that
# exits 0 while doing nothing (see the note in ase-watch's docstring).
PY="/usr/bin/python3"
if [ "$("$PY" -c 'print(7)' 2>/dev/null)" != "7" ]; then
  echo "error: $PY is not a working python3." >&2
  exit 1
fi

[ -f "$SOURCE_WATCHER" ] || { echo "error: missing $SOURCE_WATCHER" >&2; exit 1; }
mkdir -p "$RUNTIME_DIR"
cp "$SOURCE_WATCHER" "$WATCHER"
chmod +x "$WATCHER"
mkdir -p "$PLIST_DIR" "$LOG_DIR"

# --window: inspect the current workday; derived pid/tty handles make confirmed
# live sessions truthful, while SessionStore retires handle-less stale entries.
# --max: hard cap on tiles, so a day of accumulated sessions can't flood the rail.
TMP="$(mktemp "${PLIST}.XXXXXX")"
cat > "$TMP" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$PY</string>
        <string>$WATCHER</string>
        <string>--interval</string>
        <string>2</string>
        <string>--window</string>
        <string>21600</string>
        <string>--max</string>
        <string>12</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>10</integer>
    <key>ProcessType</key>
    <string>Background</string>
    <key>StandardOutPath</key>
    <string>$LOG_DIR/ase-watch.out.log</string>
    <key>StandardErrorPath</key>
    <string>$LOG_DIR/ase-watch.err.log</string>
</dict>
</plist>
PLIST_EOF
mv "$TMP" "$PLIST"
echo "wrote $PLIST"
echo "mode:  $LOGIN_NOTE"

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$PLIST"
launchctl kickstart -k "gui/$UID_NUM/$LABEL" 2>/dev/null || true

echo ""
echo "ase-watch is running. It now reports these to Perch:"
"$PY" "$WATCHER" --list | sed 's/^/  /'
echo ""
echo "Registry:  ~/.agents/sessions/*.json"
echo "Logs:      $LOG_DIR/ase-watch.{out,err}.log"
echo "Status:    launchctl print gui/$UID_NUM/$LABEL | head -20"
echo "Uninstall: $ADAPTER_DIR/uninstall.sh"
