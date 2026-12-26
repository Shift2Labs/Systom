#!/usr/bin/env bash
# Build a Release Systom.IO.app and package it into a drag-to-Applications DMG.
#
# Signing / notarization env:
#   DEVELOPER_ID_APPLICATION   — "Developer ID Application: Name (TEAMID)"
#   RELEASE_REQUIRE_SIGNING=1  — fail if Developer ID signing is unavailable
#   NOTARIZE=1                 — submit DMG to notarytool and staple
#   APPLE_API_KEY_PATH         — path to AuthKey_*.p8 (or APPLE_API_KEY_BASE64)
#   APPLE_API_KEY_ID           — App Store Connect API Key ID
#   APPLE_API_ISSUER           — App Store Connect Issuer ID
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Resolve SystomSyntax for the swiftc fallback path (xcodebuild uses SPM).
# shellcheck source=resolve-systomsyntax.sh
source "${ROOT}/scripts/resolve-systomsyntax.sh"

SCHEME="Systom"
CONFIG="Release"
DERIVED="${ROOT}/build/DerivedData"
SWIFTC_OUT="${ROOT}/build/swiftc-app"
STAGING="${ROOT}/build/dmg-staging"
DIST="${ROOT}/dist"
APP_NAME="Systom.IO.app"
VERSION="${MARKETING_VERSION:-1.6.0}"
BUNDLE_ID="com.systom.app"
ENTITLEMENTS="${ROOT}/Systom/Systom.entitlements"
APP_PATH=""
SIGNED_WITH_DEVELOPER_ID=0

build_with_xcode() {
  echo "==> Building ${SCHEME} (${CONFIG}) via xcodebuild"
  rm -rf "$DERIVED"
  local sign_args=()
  if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    sign_args=(
      CODE_SIGN_IDENTITY="${DEVELOPER_ID_APPLICATION}"
      CODE_SIGNING_ALLOWED=YES
      CODE_SIGNING_REQUIRED=YES
      OTHER_CODE_SIGN_FLAGS="--timestamp"
    )
  else
    sign_args=(
      CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}"
      CODE_SIGNING_ALLOWED=YES
    )
  fi
  if ! xcodebuild \
    -project "${ROOT}/Systom.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIG" \
    -derivedDataPath "$DERIVED" \
    -destination "platform=macOS" \
    "${sign_args[@]}" \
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
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>Systom.IO</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIconName</key>
	<string>AppIcon</string>
	<key>CFBundleName</key>
	<string>Systom.IO</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>5</string>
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

sign_app() {
  local identity="$1"
  local extra=()
  if [[ -f "$ENTITLEMENTS" ]]; then
    extra+=(--entitlements "$ENTITLEMENTS")
  fi
  # Timestamp only for real Developer ID identities (ad-hoc rejects --timestamp).
  if [[ "$identity" != "-" ]]; then
    extra+=(--timestamp)
  fi
  codesign --force --deep --options runtime \
    "${extra[@]}" \
    --sign "$identity" \
    "$APP_PATH"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
}

prepare_notary_key() {
  if [[ -n "${APPLE_API_KEY_PATH:-}" && -f "${APPLE_API_KEY_PATH}" ]]; then
    return 0
  fi
  if [[ -z "${APPLE_API_KEY_BASE64:-}" ]]; then
    echo "error: NOTARIZE=1 requires APPLE_API_KEY_PATH or APPLE_API_KEY_BASE64" >&2
    exit 1
  fi
  APPLE_API_KEY_PATH="${RUNNER_TEMP:-/tmp}/systom-AuthKey.p8"
  printf '%s' "$APPLE_API_KEY_BASE64" | tr -d '[:space:]' | base64 --decode > "$APPLE_API_KEY_PATH"
  chmod 600 "$APPLE_API_KEY_PATH"
}

notarize_and_staple() {
  local dmg="$1"
  if [[ -z "${APPLE_API_KEY_ID:-}" || -z "${APPLE_API_ISSUER:-}" ]]; then
    echo "error: NOTARIZE=1 requires APPLE_API_KEY_ID and APPLE_API_ISSUER" >&2
    exit 1
  fi
  prepare_notary_key

  echo "==> Submitting ${dmg} to Apple notary service"
  local submit_out submission_id
  submit_out="$(mktemp)"
  if ! xcrun notarytool submit "$dmg" \
    --key "$APPLE_API_KEY_PATH" \
    --key-id "$APPLE_API_KEY_ID" \
    --issuer "$APPLE_API_ISSUER" \
    --wait \
    --timeout 30m \
    2>&1 | tee "$submit_out"; then
    echo "error: notarytool submit failed" >&2
    if submission_id="$(sed -n 's/.*id:[[:space:]]*\([0-9a-f-][0-9a-f-]*\).*/\1/p' "$submit_out" | head -1)"; then
      xcrun notarytool log "$submission_id" \
        --key "$APPLE_API_KEY_PATH" \
        --key-id "$APPLE_API_KEY_ID" \
        --issuer "$APPLE_API_ISSUER" || true
    fi
    rm -f "$submit_out"
    exit 1
  fi
  rm -f "$submit_out"

  echo "==> Stapling notarization ticket"
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  spctl --assess --type open --context context:primary-signature -v "$dmg" || true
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
DMG_NAME="Systom.IO-${VERSION}.dmg"
DMG_PATH="${DIST}/${DMG_NAME}"

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  echo "==> Codesigning with Developer ID: ${DEVELOPER_ID_APPLICATION}"
  sign_app "${DEVELOPER_ID_APPLICATION}"
  SIGNED_WITH_DEVELOPER_ID=1
else
  if [[ "${RELEASE_REQUIRE_SIGNING:-0}" == "1" ]]; then
    echo "error: release builds require Developer ID signing, but DEVELOPER_ID_APPLICATION is unset." >&2
    echo "       Set GitHub secrets (APPLE_CERTIFICATE_BASE64, APPLE_CERTIFICATE_PASSWORD," >&2
    echo "       DEVELOPER_ID_APPLICATION) before pushing a v* tag. See README." >&2
    exit 1
  fi
  echo "==> Ad-hoc codesign (set DEVELOPER_ID_APPLICATION for distribution)"
  sign_app "${CODE_SIGN_IDENTITY:--}" || true
fi

echo "==> Staging DMG contents"
rm -rf "$STAGING"
mkdir -p "$STAGING" "$DIST"
cp -R "$APP_PATH" "$STAGING/"
ln -sf /Applications "$STAGING/Applications"

echo "==> Creating ${DMG_PATH}"
rm -f "$DMG_PATH"
hdiutil create \
  -volname "Systom.IO" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

if [[ "$SIGNED_WITH_DEVELOPER_ID" == "1" ]]; then
  echo "==> Codesigning DMG with Developer ID"
  codesign --force --timestamp --sign "${DEVELOPER_ID_APPLICATION}" "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
fi

if [[ "${NOTARIZE:-0}" == "1" ]]; then
  if [[ "$SIGNED_WITH_DEVELOPER_ID" != "1" ]]; then
    echo "error: NOTARIZE=1 requires Developer ID signing" >&2
    exit 1
  fi
  notarize_and_staple "$DMG_PATH"
fi

echo "==> Done"
echo "    $DMG_PATH"
ls -lh "$DMG_PATH"
if [[ "$SIGNED_WITH_DEVELOPER_ID" == "1" ]]; then
  echo "    Signed with: ${DEVELOPER_ID_APPLICATION}"
  if [[ "${NOTARIZE:-0}" == "1" ]]; then
    echo "    Notarized + stapled"
  fi
else
  echo "    Ad-hoc signed (not for Gatekeeper-clean distribution)"
fi
