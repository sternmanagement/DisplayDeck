#!/bin/zsh
# Builds build/DisplayDeck-<version>.dmg: a drag-to-Applications installer.
#
#   Scripts/make-dmg.sh
#
# Optional, if you join the Apple Developer Program ($99/yr), set these to get a
# signed + notarized DMG that opens with no security warning at all:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE=displaydeck   # made once with: xcrun notarytool store-credentials displaydeck
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
APP=build/DisplayDeck.app
STAGE=build/dmg
MNT=build/dmg-mount
RW=build/DisplayDeck-rw.dmg
DMG=build/DisplayDeck-$VERSION.dmg

./build.sh --no-install

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  echo "Signing with $DEVELOPER_ID (hardened runtime)"
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
fi

# Stage: the app, a link to /Applications, and the hidden background picture.
rm -rf "$STAGE" "$MNT" "$RW" "$DMG"
mkdir -p "$STAGE/.background"
ditto "$APP" "$STAGE/DisplayDeck.app"
ln -s /Applications "$STAGE/Applications"
swift Scripts/MakeDMGBackground.swift "$STAGE/.background/background.png"
sips -s dpiWidth 144 -s dpiHeight 144 "$STAGE/.background/background.png" >/dev/null
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"

hdiutil create -quiet -volname "DisplayDeck" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 20m -ov "$RW"
mkdir -p "$MNT"
hdiutil attach -quiet -readwrite -noverify -noautoopen -mountpoint "$MNT" "$RW"
SetFile -a C "$MNT" 2>/dev/null || true   # use .VolumeIcon.icns as the disk icon

# Lay out the Finder window: background, big icons, app left, Applications right.
# Needs Finder automation; if macOS blocks it the DMG still works, just unstyled.
osascript <<EOF || echo "Note: skipped Finder window styling."
tell application "Finder"
  set d to (POSIX file "$PWD/$MNT" as alias)
  open d
  set w to container window of d
  set current view of w to icon view
  set toolbar visible of w to false
  set statusbar visible of w to false
  set bounds of w to {200, 120, 860, 562}
  set o to icon view options of w
  set arrangement of o to not arranged
  set icon size of o to 112
  set text size of o to 13
  set background picture of o to file ".background:background.png" of d
  set position of item "DisplayDeck.app" of d to {170, 210}
  set position of item "Applications" of d to {490, 210}
  update d without registering applications
  delay 1
  close w
end tell
EOF

sync
hdiutil detach -quiet "$MNT"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -rf "$RW" "$MNT" "$STAGE"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "Notarizing (takes a few minutes)..."
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
