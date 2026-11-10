#!/usr/bin/env bash
# Import a Developer ID Application .p12 into a temporary CI keychain.
# Expects:
#   APPLE_CERTIFICATE_BASE64  — base64-encoded .p12
#   APPLE_CERTIFICATE_PASSWORD
# Writes DEVELOPER_ID_APPLICATION to $GITHUB_ENV when running in Actions
# (or prints it) if that env var is unset and an identity can be detected.
set -euo pipefail

if [[ -z "${APPLE_CERTIFICATE_BASE64:-}" ]]; then
  echo "import-apple-cert: APPLE_CERTIFICATE_BASE64 unset; skipping"
  exit 0
fi

if [[ -z "${APPLE_CERTIFICATE_PASSWORD:-}" ]]; then
  echo "error: APPLE_CERTIFICATE_PASSWORD is required when APPLE_CERTIFICATE_BASE64 is set" >&2
  exit 1
fi

KEYCHAIN="${RUNNER_TEMP:-/tmp}/systom-signing.keychain-db"
KEYCHAIN_PW="$(uuidgen)"
P12_PATH="${RUNNER_TEMP:-/tmp}/systom-cert.p12"

cleanup() {
  rm -f "$P12_PATH"
}
trap cleanup EXIT

echo "==> Decoding Developer ID certificate"
printf '%s' "$APPLE_CERTIFICATE_BASE64" | tr -d '[:space:]' | base64 --decode > "$P12_PATH"
if [[ ! -s "$P12_PATH" ]]; then
  echo "error: APPLE_CERTIFICATE_BASE64 decoded to an empty file" >&2
  exit 1
fi

echo "==> Creating temporary keychain"
security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
security create-keychain -p "$KEYCHAIN_PW" "$KEYCHAIN"
# Keep unlocked for the whole job (codesign happens after the build).
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PW" "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
security default-keychain -s "$KEYCHAIN"

security import "$P12_PATH" \
  -k "$KEYCHAIN" \
  -P "$APPLE_CERTIFICATE_PASSWORD" \
  -T /usr/bin/codesign \
  -T /usr/bin/security

security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "$KEYCHAIN_PW" \
  "$KEYCHAIN"

if [[ -z "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  DETECTED="$(security find-identity -v -p codesigning "$KEYCHAIN" \
    | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' \
    | head -1)"
  if [[ -z "$DETECTED" ]]; then
    echo "error: no Developer ID Application identity found after import" >&2
    security find-identity -v -p codesigning "$KEYCHAIN" || true
    exit 1
  fi
  DEVELOPER_ID_APPLICATION="$DETECTED"
  echo "==> Detected identity: ${DEVELOPER_ID_APPLICATION}"
fi

# Always export so later steps inherit the identity even when the secret was empty
# and we detected it from the imported .p12.
if [[ -n "${GITHUB_ENV:-}" ]]; then
  {
    echo "DEVELOPER_ID_APPLICATION=${DEVELOPER_ID_APPLICATION}"
    echo "KEYCHAIN_PATH=${KEYCHAIN}"
    echo "KEYCHAIN_PASSWORD=${KEYCHAIN_PW}"
  } >> "$GITHUB_ENV"
fi

echo "==> Signing identity ready: ${DEVELOPER_ID_APPLICATION}"
