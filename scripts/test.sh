#!/usr/bin/env bash
# Compile and run lightweight logic tests (no XCTest / Xcode required).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# shellcheck source=resolve-systomsyntax.sh
source "${ROOT}/scripts/resolve-systomsyntax.sh"

SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
OUT="${ROOT}/build/systom-tests"
mkdir -p "${ROOT}/build"

echo "==> Compiling logic tests"
swiftc \
  -parse-as-library \
  -O \
  -target "${ARCH}-apple-macos14.0" \
  -sdk "$SDK" \
  -framework AppKit \
  -framework SwiftUI \
  -o "$OUT" \
  "${SYSTOM_SYNTAX_SOURCES[@]}" \
  Tests/SystomLogicTests.swift \
  Tests/HarnessLogicTests.swift \
  Tests/LocationsDiscoveryLogicTests.swift \
  Tests/SystomSyntaxLogicTests.swift \
  Tests/PaneZoomLogicTests.swift \
  Systom/Services/PaneZoom.swift \
  Systom/Services/LocationsDiscoveryLogic.swift \
  Systom/Models/FileNode.swift \
  Systom/Models/ContentFormatter.swift \
  Systom/Models/Launcher.swift \
  Systom/Models/ShellEscape.swift \
  Systom/Models/HarnessPreset.swift \
  Systom/Models/LaunchTarget.swift \
  Systom/Models/OpenWithHistoryEntry.swift \
  Systom/Services/PreviewFormatting.swift \
  Systom/Services/PreviewSyntaxHighlighting.swift \
  Systom/Services/FileOps.swift \
  Systom/Services/FileContextPolicy.swift \
  Systom/Services/FileUndoStack.swift \
  Systom/Services/FileSort.swift \
  Systom/Services/AccessError.swift \
  Systom/Services/PreviewFileRule.swift \
  Systom/Services/UpdateChecker.swift \
  Systom/Services/ArchiveOps.swift \
  Systom/Services/MarkdownHTML.swift \
  Systom/Services/Theme.swift \
  Systom/Services/AppPreferences.swift \
  Systom/Services/NavigationState.swift \
  Systom/Services/ClaudeCodeCommand.swift \
  Systom/Services/TerminalLaunchBuilder.swift \
  Systom/Services/VSCodeWorkspaceBuilder.swift \
  Systom/Services/HarnessLauncher.swift \
  Systom/Services/SelectionStore.swift \
  Systom/Services/OpenWithHistoryStore.swift

echo "==> Running logic tests"
"$OUT"
echo "==> Tests passed"
