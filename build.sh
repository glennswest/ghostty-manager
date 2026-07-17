#!/bin/zsh
# Build the release binary and assemble the app bundle in dist/.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="dist/Ghostty Manager.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/GhosttyManager "$APP/Contents/MacOS/GhosttyManager"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --identifier com.glennswest.GhosttyManager "$APP"

echo "Built: $APP"
