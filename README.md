<p align="center">
  <img src="Systom/Resources/AppIcon-1024.png" width="128" height="128" alt="Systom.IO icon" />
</p>

<h1 align="center">Systom.IO</h1>

A simple, developer-oriented Finder alternative for macOS. Fast directory browsing, a browser-like path bar, tree navigation, hidden files visible by default, and customizable “Open Here” launchers.

<img width="1720" height="1042" alt="image" src="https://github.com/user-attachments/assets/714cab53-9dc8-4e96-bb85-4b214deb3dd6" />


## Install (run the app)

You do **not** need Xcode to use Systom.IO.

1. Download the latest **DMG** from [Releases](https://github.com/Shift2Labs/Systom.IO/releases)
2. Open the DMG and drag **Systom.IO** into **Applications**
3. Launch from Applications (or Spotlight)

**Requirements:** macOS 14 or later.

### Gatekeeper note

**Signed + notarized** release tags open without Gatekeeper warnings once CI secrets are configured (see below). Older or ad-hoc builds may still show *“Apple cannot check it for malicious software.”*

To open an ad-hoc build anyway:

1. Right-click (or Control-click) **Systom.IO.app**
2. Choose **Open**
3. Confirm **Open** in the dialog

After that, normal double-clicks work.

### Full Disk Access

Some protected folders (Mail, Messages, other users’ homes, certain TCC paths) require **System Settings → Privacy & Security → Full Disk Access**. Add **Systom.IO**, toggle it on, then relaunch. Systom.IO shows a direct link to that pane when a folder read is denied.

## Build from source

For contributing or packaging your own builds:

- macOS 14+
- Xcode 15+ (or Command Line Tools with a working `swiftc` / `xcodebuild`)

```bash
./scripts/check.sh          # typecheck + workflow pin guard
./scripts/build.sh Debug    # build Systom.IO.app (xcodebuild, swiftc fallback)
open "$(cat build/last-app-path.txt)"

./scripts/package-dmg.sh    # Release DMG → dist/
```

Or open `Systom.xcodeproj` and run the **Systom** scheme (⌘R).

App Sandbox is **disabled** so Systom.IO can browse the filesystem like a real Finder substitute.

> Systom.IO is a native Swift app (no `package.json`). `scripts/check.sh` is the local/CI audit gate — not `npm audit`.

## Features

### Browsing
- Async directory listing with tree + **list / icon** views + **live folder watching** (external changes refresh automatically)
- Location bar: breadcrumbs, editable path + Enter, double-click selects all, copy path
- Go Back / Forward (⌘[ / ⌘]), enclosing folder (⌘↑)
- **New Tab** (⌘T) / **New Window** (⌘N); each tab keeps its own path and selection (preferences/launchers are shared)
- In-folder name filter; sort by name / size / modified
- Hidden files shown by default; toggle with ⌘⇧.
- Directory tree re-roots under `/` when you leave Home so Applications / Root stay expandable
- Symlinks show a distinct icon; status bar and Get Info show the resolved target
- iCloud / ubiquity items show a download badge when not local; open / preview starts the download
- VoiceOver: file rows announce name, kind, size, and modified; tree folders expose selection

### Preview & editing
- Preview panel (⌘⇧P): text, Markdown (rendered or source), images, PDF
- Built-in JSON / YAML / XML formatters plus custom shell formatters (`{path}` supported)
- Syntax coloring with Light/Dark palettes — customize colors under **Settings → Syntax colors**
- Preview file rules (regex → treatment / formatter)
- Edit text previews and Save (⌘S); unsaved-change prompts when switching files

### File operations
- Cut / Copy / Paste / Delete (⌘X / ⌘C / ⌘V / ⌘⌫) with optional confirm dialogs
- Drag-and-drop move (optional confirm); multi-level Undo / Redo (⌘Z / ⌘⇧Z) for trash, moves, and preview saves
- New Folder (⌘⇧N), New File, inline rename (Return), Duplicate (⌘D), Get Info (⌘I)
- Spacebar Quick Look for the current selection
- Compress / Extract Here for zip, tar, tar.gz, gzip

### Sidebar & launchers
- **Favorites**: add / reorder / remove (persisted)
- **Locations**: iCloud Drive, active `~/Library/CloudStorage` providers, mounted volumes with eject (hidden/system volumes skipped); Hide from Sidebar
- Custom “Open Here” launchers (defaults: Terminal, VS Code) — **Settings → Open With** (or **Open Here → Edit Launchers…**)
- Launcher commands may include `{path}`, replaced with the target folder path
- AI harness presets (Claude Code in Terminal / VS Code) and Open With history live under **Settings → Open With**

### Zoom
- Per-pane zoom for **Tree**, **List / Icons**, and **Preview** (persisted)
- Zoom In (⌘= / ⌘+), Zoom Out (⌘-), Actual Size (⌘0), Reset All Zoom (⌘⌥0)
- Trackpad pinch and ⌘-scroll zoom the pane under the pointer
- Image / PDF previews keep native pinch; keyboard and ⌘-scroll drive their scale

### Appearance & updates
- Appearance: System / Light / Dark
- **Check for Updates…** (app menu): checks GitHub Releases on launch and about every 3 hours; Download opens the latest DMG
- Last path and preferences persist across launches

**Locations limits:** Third-party sync clients (Google Drive, OneDrive, Dropbox) appear when they expose an active File Provider mount under `~/Library/CloudStorage/*` (stale leftover folders are ignored). Legacy home-folder paths are used only when no active CloudStorage mount for that provider exists. Clients that only use proprietary virtual mounts may not appear until they expose a normal folder.

### Updates

Systom.IO checks [GitHub Releases](https://github.com/Shift2Labs/Systom.IO/releases) for a newer version on launch and periodically while running. Choose **Systom.IO → Check for Updates…** anytime. Today the updater opens the release DMG for a manual drag-to-Applications install (silent in-place replace wants Developer ID + notarization — [#5](https://github.com/Shift2Labs/Systom/issues/5)).

## Package a DMG

```bash
./scripts/package-dmg.sh
# → dist/Systom.IO-1.6.0.dmg
```

The script prefers `xcodebuild` Release, and falls back to `swiftc` if the Xcode CLI plugins are unavailable. The DMG contains `Systom.IO.app` and an **Applications** symlink (drag to install).

For Developer ID distribution (when you have a certificate):

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
./scripts/package-dmg.sh
```

To notarize and staple locally as well:

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
export NOTARIZE=1
export APPLE_API_KEY_PATH="$HOME/AuthKey_XXXXXXXX.p8"
export APPLE_API_KEY_ID="XXXXXXXX"
export APPLE_API_ISSUER="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
./scripts/package-dmg.sh
```

`v*` tag builds publish a GitHub Release with an ad-hoc DMG by default. If Developer ID + notarization secrets are present, CI signs and notarizes automatically.

## CI (GitHub Actions)

Workflow: [`.github/workflows/package.yml`](.github/workflows/package.yml)

| Trigger | Behavior |
| --- | --- |
| Push / PR to `main` | Build DMG (Developer ID when secrets present, else ad-hoc), upload artifact |
| Tag `v*` (e.g. `v1.6.0`) | Attach DMG to a GitHub Release (sign + notarize only when Apple secrets are set) |
| Manual | **Actions → Package DMG → Run workflow** |

### Optional secrets (for signed / notarized releases)

| Secret | Value |
| --- | --- |
| `APPLE_CERTIFICATE_BASE64` | base64 of Developer ID Application `.p12` (cert + private key) |
| `APPLE_CERTIFICATE_PASSWORD` | `.p12` export password |
| `DEVELOPER_ID_APPLICATION` | `Developer ID Application: Name (TEAMID)` (optional if detectable from the `.p12`) |
| `APPLE_API_KEY_BASE64` | base64 of App Store Connect API `.p8` |
| `APPLE_API_KEY_ID` | API Key ID |
| `APPLE_API_ISSUER` | Issuer ID |

```bash
# Example: set from a local machine that has the exported materials
base64 -i DeveloperID.p12 | gh secret set APPLE_CERTIFICATE_BASE64
gh secret set APPLE_CERTIFICATE_PASSWORD   # paste when prompted
gh secret set DEVELOPER_ID_APPLICATION --body "Developer ID Application: Your Name (TEAMID)"
base64 -i AuthKey_XXXXXXXX.p8 | gh secret set APPLE_API_KEY_BASE64
gh secret set APPLE_API_KEY_ID --body "XXXXXXXX"
gh secret set APPLE_API_ISSUER --body "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

Requires a GitHub remote with Actions enabled. On this machine, package with `./scripts/package-dmg.sh` anytime.
