# Systom

A simple, developer-oriented Finder alternative for macOS. Fast directory browsing, a browser-like path bar, tree navigation, hidden files visible by default, and customizable “Open Here” launchers.

<img width="1720" height="1042" alt="image" src="https://github.com/user-attachments/assets/714cab53-9dc8-4e96-bb85-4b214deb3dd6" />


## Install (run the app)

You do **not** need Xcode to use Systom.

1. Download the latest **DMG** from [Releases](https://github.com/kbrowns/Systom/releases)
2. Open the DMG and drag **Systom** into **Applications**
3. Launch from Applications (or Spotlight)

**Requirements:** macOS 14 or later.

### Gatekeeper note

Current release builds are typically **ad-hoc signed** (not Developer ID + notarized yet — tracked in [#5](https://github.com/kbrowns/Systom/issues/5)). The first launch may show *“Apple cannot check it for malicious software.”*

To open anyway:

1. Right-click (or Control-click) **Systom.app**
2. Choose **Open**
3. Confirm **Open** in the dialog

After that, normal double-clicks work. Proper Developer ID signing and notarization will remove this step.

### Full Disk Access

Some protected folders (Mail, Messages, other users’ homes, certain TCC paths) require **System Settings → Privacy & Security → Full Disk Access**. Add **Systom**, toggle it on, then relaunch. Systom shows a direct link to that pane when a folder read is denied.

## Build from source

For contributing or packaging your own builds:

- macOS 14+
- Xcode 15+ (or Command Line Tools with a working `swiftc` / `xcodebuild`)

```bash
./scripts/check.sh          # typecheck + workflow pin guard
./scripts/build.sh Debug    # build Systom.app (xcodebuild, swiftc fallback)
open "$(cat build/last-app-path.txt)"

./scripts/package-dmg.sh    # Release DMG → dist/
```

Or open `Systom.xcodeproj` and run the **Systom** scheme (⌘R).

App Sandbox is **disabled** so Systom can browse the filesystem like a real Finder substitute.

> Systom is a native Swift app (no `package.json`). `scripts/check.sh` is the local/CI audit gate — not `npm audit`.

## Features

- Async directory listing with tree + detail list + live folder watching
- Location bar: breadcrumbs, editable path + Enter, double-click selects all, copy
- Go Back / Forward (⌘[ / ⌘]), enclosing folder (⌘↑)
- Preview panel with formatters, edit + Save (⌘S), images/PDF
- Move / trash with optional confirm; Undo / Redo (⌘Z / ⌘⇧Z) for trash, moves, and preview saves
- New Folder (⌘⇧N), inline rename
- Hidden files shown by default; toolbar toggle to hide them
- Custom “Open Here” launchers (defaults: Terminal, VS Code) — edit under **Open Here → Edit Launchers…**
- Sidebar **Favorites** (add / reorder / remove) and **Locations** (iCloud, CloudStorage providers, `/Volumes` with eject)
- Directory tree re-roots under `/` when you leave Home so Applications / Root stay expandable
- Symlinks show a distinct icon; status bar and Get Info show the resolved target (opening still follows the link like Finder)
- Compress / Extract Here for zip, tar, tar.gz, gzip
- Last path and preferences persist across launches

Launcher commands may include `{path}`, which is replaced with the target folder path.

**Locations limits:** Third-party sync clients (Google Drive, OneDrive, Dropbox) are discovered via `~/Library/CloudStorage/*` and a few legacy home-folder paths. Clients that only use proprietary virtual mounts may not appear until they expose a normal folder.

## Package a DMG

```bash
./scripts/package-dmg.sh
# → dist/Systom-1.2.0.dmg
```

The script prefers `xcodebuild` Release, and falls back to `swiftc` if the Xcode CLI plugins are unavailable. The DMG contains `Systom.app` and an **Applications** symlink (drag to install).

For Developer ID distribution (when you have a certificate):

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
./scripts/package-dmg.sh
```

Notarization (`xcrun notarytool`) and CI stapling are follow-ons — see [#5](https://github.com/kbrowns/Systom/issues/5).

## CI (GitHub Actions)

Workflow: [`.github/workflows/package.yml`](.github/workflows/package.yml)

| Trigger | Behavior |
| --- | --- |
| Push / PR to `main` | Build DMG, upload as artifact |
| Tag `v*` (e.g. `v1.2.0`) | Same, plus attach DMG to a GitHub Release |
| Manual | **Actions → Package DMG → Run workflow** |

Requires a GitHub remote with Actions enabled. On this machine, package with `./scripts/package-dmg.sh` anytime.
