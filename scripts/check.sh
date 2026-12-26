#!/usr/bin/env bash
# Fast local/CI checks before packaging.
# Systom is a native Swift app (no package.json); this is the project "audit" gate.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> Source presence"
test -f Systom/SystomApp.swift
test -f Systom.xcodeproj/project.pbxproj
test -x scripts/package-dmg.sh
test -x scripts/build.sh
test -x scripts/resolve-systomsyntax.sh

echo "==> Resolve SystomSyntax (v1.0.0) for swiftc"
# shellcheck source=resolve-systomsyntax.sh
source "${ROOT}/scripts/resolve-systomsyntax.sh"

echo "==> Swift syntax / typecheck compile"
SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
OUT="${ROOT}/build/check-systom"
mkdir -p "${ROOT}/build"
swiftc -parse-as-library \
  -typecheck \
  -target "${ARCH}-apple-macos14.0" \
  -sdk "$SDK" \
  -framework WebKit \
  -framework PDFKit \
  -framework QuickLookUI \
  -framework Quartz \
  -framework AppKit \
  "${SYSTOM_SYNTAX_SOURCES[@]}" \
  Systom/SystomApp.swift \
  Systom/Models/*.swift \
  Systom/Services/*.swift \
  Systom/Views/*.swift
# typecheck produces no binary; touch a stamp for CI clarity
date > "${OUT}.stamp"

echo "==> Workflow action pins (Node 24+)"
# Fail if we regress to known Node-20-only majors.
if grep -E 'actions/checkout@v4|actions/upload-artifact@v4|softprops/action-gh-release@v2' \
  .github/workflows/*.yml; then
  echo "error: workflow still pins Node-20-era action majors" >&2
  exit 1
fi

echo "==> Logic tests"
./scripts/test.sh

echo "==> Checks passed"
