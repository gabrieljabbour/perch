#!/bin/bash
# Stop the Perch app LaunchAgent. Does not remove builds, preferences, or sessions.
set -euo pipefail

LABEL="com.perch.app"
UID_NUM="$(id -u)"
PLISTS=(
  "$HOME/Library/LaunchAgents/$LABEL.plist"
  "$HOME/.agents/launchagents/$LABEL.plist"
)

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null && echo "stopped $LABEL" \
  || echo "$LABEL was not running"
pkill -x Perch 2>/dev/null || true

found=0
for PLIST in "${PLISTS[@]}"; do
  if [ -f "$PLIST" ]; then
    rm -f "$PLIST"
    echo "removed $PLIST"
    found=1
  fi
done
[ "$found" -eq 1 ] || echo "no app plist found"

