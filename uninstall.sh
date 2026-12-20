#!/bin/bash
set -euo pipefail
LABEL="sh.reece.inlay"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Inlay.app"
defaults delete "$LABEL" 2>/dev/null || true
echo "Inlay removed."
