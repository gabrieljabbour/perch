#!/bin/bash
# uninstall.sh — stop and remove the ase-watch LaunchAgent.
#
# Leaves ~/.agents/sessions alone (Perch and the Claude Code hooks adapter may
# still be using it) and leaves every harness untouched, since installing never
# modified one.
set -euo pipefail

LABEL="com.perch.ase-watch"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_NUM="$(id -u)"

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null && echo "stopped $LABEL" \
  || echo "$LABEL was not running"

if [ -f "$PLIST" ]; then
  rm -f "$PLIST"
  echo "removed $PLIST"
else
  echo "no plist at $PLIST"
fi

echo ""
echo "Note: sessions this watcher created are still in ~/.agents/sessions."
echo "They will age out on their own, or clear them now with:"
echo "  grep -l '\"agent\": *\"\\(amplifier\\|codex\\)\"' ~/.agents/sessions/*.json | xargs rm -f"
