#!/bin/bash
# uninstall.sh — stop and remove the ase-watch LaunchAgent.
#
# Leaves ~/.agents/sessions alone (Perch and the Claude Code hooks adapter may
# still be using it) and leaves every harness untouched, since installing never
# modified one.
set -euo pipefail

LABEL="com.perch.ase-watch"
PLISTS=(
  "$HOME/Library/LaunchAgents/$LABEL.plist"
  "$HOME/.agents/launchagents/$LABEL.plist"
)
UID_NUM="$(id -u)"

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null && echo "stopped $LABEL" \
  || echo "$LABEL was not running"

found=0
for PLIST in "${PLISTS[@]}"; do
  if [ -f "$PLIST" ]; then
    rm -f "$PLIST"
    echo "removed $PLIST"
    found=1
  fi
done
[ "$found" -eq 1 ] || echo "no watcher plist found"

echo ""
echo "Note: sessions this watcher created are still in ~/.agents/sessions."
echo "They will age out on their own, or clear them now with:"
echo "  grep -l '\"agent\": *\"\\(amplifier\\|codex\\)\"' ~/.agents/sessions/*.json | xargs rm -f"
