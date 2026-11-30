# PrismLauncher

![Release v2.2.7](https://img.shields.io/badge/Release-v2.2.7-6554C0)
![macOS 14+ · Apple Silicon](https://img.shields.io/badge/macOS-14%2B%20%7C%20Apple%20Silicon-32343A)
![MIT licensed](https://img.shields.io/badge/License-MIT-288358)

PrismLauncher is a free, open-source macOS app launcher. Open it from the Dock,
menu bar, or a global shortcut. Browse a grid of your apps, organize them into
folders, and search using either an app's original or custom name.

## Install

1. Download `PrismLauncher.zip` or `PrismLauncher.dmg` from this repository's
   **Releases** page.
2. Open the archive and drag **PrismLauncher.app** into **Applications**. To
   upgrade, quit PrismLauncher before replacing its application bundle.
3. Open it from Applications. To keep it pinned, right-click its Dock icon
   and choose **Options → Keep in Dock**.

Requires an **Apple Silicon Mac** and **macOS 14 Sonoma or later**. The release
build uses an ad-hoc signature. Developer ID signing and notarization are
separate release steps. Run `shasum -a 256 PrismLauncher.zip` (or the downloaded DMG name) and
compare the result with the matching line in `SHA256SUMS.txt`.

The current stable version is **v2.2.7** (build 8).

## Features

- Open edge-to-edge over app windows, the menu bar, and the system Dock
  on the active display. The live glass background blurs the layers underneath.
- Switch between a paged grid and a continuous scroll layout. Hold and drag
  an icon to reposition it. Drop on an app's center to create a folder, or
  hold at the screen edge to turn a page. Reordering a sorted grid switches
  to Custom order from the layout you see.
- Search app names and bundle identifiers, including visible members of folders.
- Customize icon size, label size, grid spacing, transition speed, and
  live glass blur and tint. Choose one of four app icons under General.
- Command-click or Shift-click to select multiple apps. Move, hide, or reveal
  your selection in Finder. Review eligible apps before moving them to Trash.

### Shortcuts and gestures

| Input | Action |
| --- | --- |
| Dock icon or menu-bar icon | Toggle the launcher |
| Option–Space | Toggle with the default global shortcut |
| Type or Command–F | Search |
| Left / Right | Turn a page when no tile is focused |
| Command–Left / Command–Right | Turn a page while navigating tiles |
| Arrow keys and Return | Move tile focus and open the focused item |
| Escape or click empty space | Clear the current folder, selection, or search, then dismiss |
| Horizontal trackpad or Magic Mouse swipe | Move through pages with live tracking |
| Vertical or horizontal mouse wheel | Turn a page in Paged mode |
| Click and drag empty space horizontally | Pan the grid and release to snap to a page |
| Command–Comma | Open Settings |

The menu-bar icon is optional under **Settings → General**. The app also supports
a configurable hot corner and optional F4. Local spread gestures can close
the launcher. The optional modified global pinch listens for public AppKit
gesture events delivered by macOS. Apple reserves the system Launchpad gesture.

## Screenshots

![PrismLauncher showing the paged grid of built-in macOS apps](docs/screenshots/Launcher.png)

[See the folder, search, and settings screenshots](docs/screenshots/README.md).

## Demo

Open PrismLauncher from its Dock icon. Type an app name and press **Return**.
Open it again, swipe to the next page, then drag one app onto the center of
another. The folder highlight appears as you hover. Release to group the apps. Open **Settings →
Interface** to try a spacing preset or a different glass tint.

## Build and test

Open `PrismLauncher.xcodeproj` in **Xcode 16 or later**. Run the **PrismLauncher**
scheme on a Mac. Xcode 26 or later enables Liquid Glass for search on macOS 26.
Earlier releases use a translucent search capsule.

```sh
swift test
Scripts/build-release.sh
```

Release artifacts are written to `dist/`. The tagged GitHub Actions build
packages the Apple Silicon app. The runtime update check uses the repository
configured at build time or in **Settings → Advanced** and looks for the latest
stable release. Updates are installed manually.

## Privacy and contributions

PrismLauncher scans standard application directories and any extra folders you
select. It stores layouts and preferences locally in Application Support.
It has no account, telemetry, or cloud sync. **Check for Update** contacts
GitHub when invoked. Removing an app requires an explicit confirmation and
uses the system Trash.

See [Contributing](CONTRIBUTING.md), the [Changelog](CHANGELOG.md), and the
[MIT License](LICENSE).
