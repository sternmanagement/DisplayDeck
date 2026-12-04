#!/bin/bash
# DisplayDeck installer.
#
#   curl -fsSL https://raw.githubusercontent.com/sternmanagement/DisplayDeck/main/install.sh | bash
#
# Downloads the latest DisplayDeck DMG from GitHub Releases and copies the app
# into /Applications. Files fetched with curl aren't flagged as "downloaded from
# the internet", so macOS doesn't show the unidentified-developer warning.
# Only run installers like this from people you trust.
set -euo pipefail

REPO="sternmanagement/DisplayDeck"

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "DisplayDeck needs a Mac with Apple Silicon (M1 or newer)." >&2
  exit 1
fi

echo "Finding the latest DisplayDeck release..."
URL=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | grep -o '"browser_download_url": *"[^"]*\.dmg"' | head -1 | sed -E 's/.*"(https[^"]+)"/\1/')
if [ -z "$URL" ]; then
  echo "Couldn't find a DMG in the latest release of $REPO." >&2
  exit 1
fi

TMP=$(mktemp -d)
cleanup() { hdiutil detach -quiet "$TMP/mnt" 2>/dev/null || true; rm -rf "$TMP"; }
trap cleanup EXIT

echo "Downloading $(basename "$URL")..."
curl -fL --progress-bar "$URL" -o "$TMP/DisplayDeck.dmg"
mkdir -p "$TMP/mnt"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$TMP/mnt" "$TMP/DisplayDeck.dmg"

# DISPLAYDECK_DEST lets you install somewhere else (used for testing).
DEST="${DISPLAYDECK_DEST:-/Applications}"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; fi
mkdir -p "$DEST"

pkill -x DisplayDeck 2>/dev/null || true
rm -rf "$DEST/DisplayDeck.app"
ditto "$TMP/mnt/DisplayDeck.app" "$DEST/DisplayDeck.app"
xattr -dr com.apple.quarantine "$DEST/DisplayDeck.app" 2>/dev/null || true

echo "Installed $DEST/DisplayDeck.app"
if [ -z "${DISPLAYDECK_NO_OPEN:-}" ]; then
  open "$DEST/DisplayDeck.app"
fi
