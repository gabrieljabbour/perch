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
WATCHER="$ADAPTER_DIR/ase-watch"
LABEL="com.perch.ase-watch"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/.agents/logs"

# Apple's python3 is always real; a `python3` on PATH may be a 0-byte stub that
# exits 0 while doing nothing (see the note in ase-watch's docstring).
PY="/usr/bin/python3"
if [ "$("$PY" -c 'print(7)' 2>/dev/null)" != "7" ]; then
  echo "error: $PY is not a working python3." >&2
  exit 1
fi

[ -f "$WATCHER" ] || { echo "error: missing $WATCHER" >&2; exit 1; }
chmod +x "$WATCHER"
mkdir -p "$HOME/Library/LaunchAgents" "$LOG_DIR"

# --window: a transcript untouched for 15min is treated as a dead session.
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
        <string>900</string>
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
