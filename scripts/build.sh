#!/usr/bin/env bash
# Local Debug/Release build of Systom.IO.app (swiftc fallback if xcodebuild fails).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Resolve SystomSyntax for the swiftc fallback path (xcodebuild uses SPM).
# shellcheck source=resolve-systomsyntax.sh
source "${ROOT}/scripts/resolve-systomsyntax.sh"

CONFIG="${1:-Debug}"
DERIVED="${ROOT}/build/DerivedData"
SWIFTC_OUT="${ROOT}/build/swiftc-app"
APP_NAME="Systom.IO.app"

build_xcode() {
  if ! xcodebuild \
    -project "${ROOT}/Systom.xcodeproj" \
    -scheme Systom \
    -configuration "$CONFIG" \
    -derivedDataPath "$DERIVED" \
    -destination "platform=macOS" \
    CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}" \
    build; then
    return 1
  fi
  local app="${DERIVED}/Build/Products/${CONFIG}/${APP_NAME}"
  [[ -d "$app" ]] || return 1
  echo "$app"
}

build_swiftc() {
  local sdk arch app macos_dir
  sdk="$(xcrun --show-sdk-path)"
  arch="$(uname -m)"
  app="${SWIFTC_OUT}/${APP_NAME}"
  macos_dir="${app}/Contents/MacOS"
  mkdir -p "$macos_dir" "${app}/Contents/Resources"

  local flags=()
  if [[ "$CONFIG" == "Release" ]]; then
    flags+=(-O -whole-module-optimization)
  else
    flags+=(-Onone -g)
  fi

  swiftc -parse-as-library \
    "${flags[@]}" \
    -target "${arch}-apple-macos14.0" \
    -sdk "$sdk" \
    -framework WebKit \
    -framework PDFKit \
    -framework QuickLookUI \
    -framework Quartz \
    -framework AppKit \
    -o "${macos_dir}/Systom.IO" \
    "${SYSTOM_SYNTAX_SOURCES[@]}" \
    "${ROOT}/Systom/SystomApp.swift" \
    "${ROOT}"/Systom/Models/*.swift \
    "${ROOT}"/Systom/Services/*.swift \
    "${ROOT}"/Systom/Views/*.swift

  cat > "${app}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>Systom.IO</string>
	<key>CFBundleIdentifier</key><string>com.systom.app</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundleIconName</key><string>AppIcon</string>
	<key>CFBundleName</key><string>Systom.IO</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.6.0</string>
	<key>CFBundleVersion</key><string>5</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>NSPrincipalClass</key><string>NSApplication</string>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
  printf 'APPL????' > "${app}/Contents/PkgInfo"
  if [[ -f "${ROOT}/Systom/Resources/AppIcon.icns" ]]; then
    cp "${ROOT}/Systom/Resources/AppIcon.icns" "${app}/Contents/Resources/AppIcon.icns"
  fi

  codesign --force --deep --sign "${CODE_SIGN_IDENTITY:--}" "$app" >/dev/null 2>&1 || true
  echo "$app"
}

echo "==> Building Systom.IO (${CONFIG})"
if APP_PATH="$(build_xcode 2>/tmp/systom-build-xcode.log)"; then
  :
else
  echo "warning: xcodebuild failed; falling back to swiftc (see /tmp/systom-build-xcode.log)"
  APP_PATH="$(build_swiftc)"
fi

echo "==> App: ${APP_PATH}"
echo "${APP_PATH}" > "${ROOT}/build/last-app-path.txt"
