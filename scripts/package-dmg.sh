#!/usr/bin/env bash
# Build a Release Systom.app and package it into a drag-to-Applications DMG.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCHEME="Systom"
CONFIG="Release"
DERIVED="${ROOT}/build/DerivedData"
SWIFTC_OUT="${ROOT}/build/swiftc-app"
STAGING="${ROOT}/build/dmg-staging"
DIST="${ROOT}/dist"
APP_NAME="Systom.app"
VERSION="${MARKETING_VERSION:-1.1.0}"
BUNDLE_ID="com.systom.app"
APP_PATH=""

build_with_xcode() {
  echo "==> Building ${SCHEME} (${CONFIG}) via xcodebuild"
  rm -rf "$DERIVED"
  if ! xcodebuild \
    -project "${ROOT}/Systom.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIG" \
    -derivedDataPath "$DERIVED" \
    -destination "platform=macOS" \
    CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}" \
    CODE_SIGNING_ALLOWED=YES \
    build; then
    return 1
  fi
  APP_PATH="${DERIVED}/Build/Products/${CONFIG}/${APP_NAME}"
  [[ -d "$APP_PATH" ]]
}

build_with_swiftc() {
  echo "==> Building via swiftc"
  local sdk arch out_dir app macos_dir resources_dir
  sdk="$(xcrun --show-sdk-path)"
  arch="$(uname -m)"
  out_dir="${SWIFTC_OUT}"
  app="${out_dir}/${APP_NAME}"
  macos_dir="${app}/Contents/MacOS"
  resources_dir="${app}/Contents/Resources"

  rm -rf "$out_dir"
  mkdir -p "$macos_dir" "$resources_dir"

  swiftc -parse-as-library \
    -O \
    -whole-module-optimization \
    -target "${arch}-apple-macos14.0" \
    -sdk "$sdk" \
    -framework WebKit \
    -framework PDFKit \
    -framework QuickLookUI \
    -framework Quartz \
    -framework AppKit \
    -o "${macos_dir}/Systom" \
    "${ROOT}/Systom/SystomApp.swift" \
    "${ROOT}"/Systom/Models/*.swift \
    "${ROOT}"/Systom/Services/*.swift \
    "${ROOT}"/Systom/Views/*.swift

  cat > "${app}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>Systom</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIconName</key>
	<string>AppIcon</string>
	<key>CFBundleName</key>
	<string>Systom</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
EOF

  printf 'APPL????' > "${app}/Contents/PkgInfo"
  if [[ -f "${ROOT}/Systom/Resources/AppIcon.icns" ]]; then
    cp "${ROOT}/Systom/Resources/AppIcon.icns" "${resources_dir}/AppIcon.icns"
  fi
  APP_PATH="$app"
}

if build_with_xcode; then
  :
else
  echo "warning: xcodebuild failed; falling back to swiftc"
  build_with_swiftc
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "error: expected app missing at ${APP_PATH:-<unset>}" >&2
  exit 1
fi

if /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_PATH}/Contents/Info.plist" >/tmp/systom-ver.txt 2>/dev/null; then
  VERSION="$(cat /tmp/systom-ver.txt)"
fi
DMG_NAME="Systom-${VERSION}.dmg"
DMG_PATH="${DIST}/${DMG_NAME}"

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  echo "==> Codesigning with Developer ID: ${DEVELOPER_ID_APPLICATION}"
  codesign --force --deep --options runtime --sign "${DEVELOPER_ID_APPLICATION}" "$APP_PATH"
else
  echo "==> Ad-hoc codesign (set DEVELOPER_ID_APPLICATION for distribution)"
  codesign --force --deep --options runtime --sign "${CODE_SIGN_IDENTITY:--}" "$APP_PATH" || true
fi

echo "==> Staging DMG contents"
rm -rf "$STAGING"
mkdir -p "$STAGING" "$DIST"
cp -R "$APP_PATH" "$STAGING/"
ln -sf /Applications "$STAGING/Applications"

echo "==> Creating ${DMG_PATH}"
rm -f "$DMG_PATH"
hdiutil create \
  -volname "Systom" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "==> Done"
echo "    $DMG_PATH"
ls -lh "$DMG_PATH"
