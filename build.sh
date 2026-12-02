#!/bin/zsh
# Builds DisplayDeck.app and installs it to ~/Applications.
#   ./build.sh                build + install + relaunch
#   ./build.sh --no-install   just build into build/
set -euo pipefail
cd "$(dirname "$0")"

APP="build/DisplayDeck.app"
swift build -c release --arch arm64

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/arm64-apple-macosx/release/DisplayDeck "$APP/Contents/MacOS/DisplayDeck"
cp Resources/Info.plist "$APP/Contents/"

if [[ ! -f Resources/AppIcon.icns ]]; then
  swift Scripts/MakeIcon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
  rm -rf build/AppIcon.iconset
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" != "--no-install" ]]; then
  DEST="$HOME/Applications/DisplayDeck.app"
  mkdir -p "$HOME/Applications"
  pkill -x DisplayDeck 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  echo "Installed $DEST"
fi
