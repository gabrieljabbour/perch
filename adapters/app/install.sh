#!/bin/bash
# Build output -> always-running Perch app in the current Aqua login session.
set -euo pipefail

LABEL="com.perch.app"
BUILD_DIR="${PERCH_BUILD_DIR:-$HOME/Library/Caches/Perch/build}"
BINARY="$BUILD_DIR/debug/Perch"
LOG_DIR="$HOME/.agents/logs"
STANDARD_DIR="$HOME/Library/LaunchAgents"
FALLBACK_DIR="$HOME/.agents/launchagents"

[ -x "$BINARY" ] || {
  echo "error: Perch is not built at $BINARY" >&2
  echo "run tools/perch-dev build first" >&2
  exit 1
}

if [ -d "$STANDARD_DIR" ] && [ -w "$STANDARD_DIR" ]; then
  PLIST_DIR="$STANDARD_DIR"
  LOGIN_NOTE="loads automatically at login"
else
  PLIST_DIR="$FALLBACK_DIR"
  LOGIN_NOTE="loaded for this login session (rerun tools/perch-dev install after a restart)"
fi
PLIST="$PLIST_DIR/$LABEL.plist"

mkdir -p "$PLIST_DIR" "$LOG_DIR"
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
        <string>$BINARY</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>StandardOutPath</key>
    <string>$LOG_DIR/perch-app.out.log</string>
    <key>StandardErrorPath</key>
    <string>$LOG_DIR/perch-app.err.log</string>
</dict>
</plist>
PLIST_EOF
mv "$TMP" "$PLIST"

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
pkill -x Perch 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$PLIST"
launchctl kickstart -k "gui/$UID_NUM/$LABEL" 2>/dev/null || true

echo "Perch app started from $BINARY"
echo "mode: $LOGIN_NOTE"

