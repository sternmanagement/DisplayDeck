# DisplayDeck

A native macOS app (SwiftUI, Apple Silicon) for taking full control of your displays, including **true stretched resolution for games** on a MacBook, with no black bars.

## Features

- **Stretched resolution.** Run at 1440×1080, 1280×960, 1024×768, 1280×1024, or any custom size, stretched to fill the whole panel edge to edge at up to 120 Hz.
- **Every resolution.** Pick any mode your displays support, including hidden low-resolution (1×) and non-default modes.
- **Refresh rate.** Switch between 120, 60, 50 and 48 Hz on ProMotion panels.
- **Brightness** slider for built-in and Apple displays.
- **Main display and mirroring** controls, plus a live map of how your displays are arranged.
- **Safe changes.** Every resolution change rolls back after 15 seconds unless you press Keep.
- **Menu bar** quick switcher, and global hotkeys that work mid-game:
  - `⌃⌥⌘S`: turn stretched mode on or off
  - `⌃⌥⌘R`: panic button, restores everything to normal

## How stretched mode works

macOS mirroring always keeps a picture's shape, so a 4:3 resolution on a 16:10 MacBook gets black bars on the sides. DisplayDeck works around that:

1. It creates a virtual display at your gaming resolution (for example 1440×1080) and makes it the main screen. Games open there and see exactly that resolution.
2. It captures that display with ScreenCaptureKit and draws it in a click-through window covering your real panel, scaled to fill every pixel. That is the stretch.
3. It keeps the mouse pointer on the gaming display.

All of this is temporary. Press Stop, press `⌃⌥⌘R`, or quit DisplayDeck, and macOS restores your normal desktop.

**In your game:** choose the same resolution (for example 1440×1080) and Fullscreen.

The first time, macOS asks for **Screen Recording** permission (System Settings › Privacy & Security › Screen & System Audio Recording). The app needs it to draw the stretched picture. Local builds are ad-hoc signed, so macOS may ask again after a rebuild.

## Install

Needs a Mac with Apple Silicon (M1 or newer) on macOS 14 or later.

### Easiest: one line in Terminal (no security pop-up)

Open **Terminal** (press ⌘Space, type Terminal, press Return), paste this, and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/sternmanagement/DisplayDeck/main/install.sh | bash
```

It downloads the latest release, puts DisplayDeck in your Applications folder and opens it. Downloads made from Terminal aren't flagged by macOS, so there's no "Apple could not verify" warning. You can read [install.sh](install.sh) first; it's short.

### Or: download the DMG

1. Download **DisplayDeck-x.y.z.dmg** from the [latest release](https://github.com/sternmanagement/DisplayDeck/releases/latest).
2. Open it and drag **DisplayDeck** onto **Applications**.
3. Open DisplayDeck. macOS will say it can't verify the app, because it isn't notarized by Apple (that needs a paid Apple Developer account). Click **Done**, not Move to Trash.
4. Open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to DisplayDeck. Confirm with your password. You only do this once.

## Build

Requires macOS 14+ on Apple Silicon and the Xcode Command Line Tools. The full Xcode app is not needed.

```bash
./build.sh            # builds and installs ~/Applications/DisplayDeck.app
./build.sh --no-install
Scripts/make-dmg.sh   # builds build/DisplayDeck-<version>.dmg (drag-to-Applications installer)
```

**Releasing a new version:** bump `CFBundleShortVersionString` in `Resources/Info.plist`, run `Scripts/make-dmg.sh`, then:

```bash
gh release create v1.2.0 build/DisplayDeck-1.2.0.dmg --title "DisplayDeck 1.2" --notes "What changed"
```

The Terminal installer always grabs the newest release's DMG.

**No-warning DMG (optional):** with an Apple Developer Program membership ($99/yr), set `DEVELOPER_ID` and `NOTARY_PROFILE` (see the top of `Scripts/make-dmg.sh`) and the script signs and notarizes the DMG, so it opens with no warning at all.

Self-test: turns stretched mode on for 4 seconds, logs the result, then restores everything.

```bash
~/Applications/DisplayDeck.app/Contents/MacOS/DisplayDeck --selftest
```

## Project layout

| Path | What it does |
| --- | --- |
| `Sources/DisplayDeck/DisplayManager.swift` | Reads and changes display modes, main display, mirroring, brightness, keep-or-revert |
| `Sources/DisplayDeck/StretchController.swift` | Stretched mode: virtual display, arrangement, presets, global hotkeys |
| `Sources/DisplayDeck/StretchRenderer.swift` | Captures the virtual display and draws it stretched; keeps the cursor on it |
| `Sources/DisplayDeck/Views.swift` | All the SwiftUI screens and the menu bar menu |
| `Sources/VirtualDisplayBridge` | Headers for macOS's `CGVirtualDisplay` (private API, also used by Chromium and BetterDisplay) |

## Notes

- This uses private macOS APIs (`CGVirtualDisplay`, `DisplayServices`), so it can't go on the Mac App Store, and a future macOS update could break it.
- Stretching adds about one frame of latency, since frames go through ScreenCaptureKit.

MIT licensed.
