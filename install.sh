#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcode-select -p >/dev/null 2>&1 || { echo "Run: xcode-select --install"; exit 1; }
swift build -c release

LABEL="sh.reece.inlay"
DOMAIN="gui/$(id -u)"
APP="$HOME/Applications/Inlay.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STAGED=".build/Inlay.app"

# A real certificate keeps the app's identity stable, so macOS remembers permissions across rebuilds.
mkdir -p "$STAGED/Contents/MacOS"
cp .build/release/Inlay "$STAGED/Contents/MacOS/Inlay"
cp Resources/Info.plist "$STAGED/Contents/Info.plist"
codesign --force --sign "${SIGN_ID:-Apple Development}" "$STAGED"

# bootout returns before the job is gone, and bootstrap fails if it's still there.
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
for _ in $(seq 50); do
    launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1 || break
    sleep 0.1
done

mkdir -p "$(dirname "$APP")" "$(dirname "$PLIST")"
rm -rf "$APP"
cp -R "$STAGED" "$APP"
sed "s|__APP__|$APP|" "Resources/$LABEL.plist" > "$PLIST"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Inlay installed and running."
