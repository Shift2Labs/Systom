# Systom

A simple, developer-oriented Finder alternative for macOS. Fast directory browsing, a browser-like path bar, tree navigation, hidden files visible by default, and customizable “Open Here” launchers.

<img width="1720" height="1042" alt="image" src="https://github.com/user-attachments/assets/714cab53-9dc8-4e96-bb85-4b214deb3dd6" />


## Requirements

- macOS 14+
- Xcode 15+ (for building)

## Run from Xcode

1. Open `Systom.xcodeproj`
2. Select the **Systom** scheme
3. Run (⌘R)

Or from the terminal:

```bash
./scripts/check.sh          # typecheck + workflow pin guard
./scripts/build.sh Debug    # build Systom.app (xcodebuild, swiftc fallback)
open "$(cat build/last-app-path.txt)"

./scripts/package-dmg.sh    # Release DMG → dist/
```

App Sandbox is **disabled** so Systom can browse the filesystem like a real Finder substitute.

> Systom is a native Swift app (no `package.json`). `scripts/check.sh` is the local/CI audit gate — not `npm audit`.

## Features

- Async directory listing with tree + detail list
- Location bar: edit path + Enter, double-click selects all, copy button
- New Folder (⌘⇧N)
- Hidden files shown by default; toolbar toggle to hide them
- Custom “Open Here” launchers (defaults: Terminal, VS Code) — edit under **Open Here → Edit Launchers…**
- Last path and preferences persist across launches

Launcher commands may include `{path}`, which is replaced with the target folder path.

## Package a DMG

```bash
./scripts/package-dmg.sh
# → dist/Systom-1.0.1.dmg
```

The script prefers `xcodebuild` Release, and falls back to `swiftc` if the Xcode CLI plugins are unavailable. The DMG contains `Systom.app` and an **Applications** symlink (drag to install).

For Developer ID distribution:

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
./scripts/package-dmg.sh
```

Notarization (`xcrun notarytool`) is a follow-on step after you have signing credentials configured.

## CI (GitHub Actions)

Workflow: [`.github/workflows/package.yml`](.github/workflows/package.yml)

| Trigger | Behavior |
| --- | --- |
| Push / PR to `main` | Build DMG, upload as artifact |
| Tag `v*` (e.g. `v1.0.1`) | Same, plus attach DMG to a GitHub Release |
| Manual | **Actions → Package DMG → Run workflow** |

Requires a GitHub remote with Actions enabled. On this machine, package with `./scripts/package-dmg.sh` anytime.
