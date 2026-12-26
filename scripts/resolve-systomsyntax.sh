#!/usr/bin/env bash
# Fetch SystomSyntax v1.0.0 into .deps/ for swiftc paths (Xcode uses SPM).
# Safe to source or execute. Sets SYSTOM_SYNTAX_ROOT and SYSTOM_SYNTAX_SOURCES
# (bash array of .swift paths) when sourced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPS_DIR="${ROOT}/.deps"
REPO_DIR="${DEPS_DIR}/SystomSyntax"
TAG="v1.0.0"
REPO_URL="https://github.com/Shift2Labs/SystomSyntax.git"

mkdir -p "$DEPS_DIR"

if [[ ! -d "${REPO_DIR}/.git" ]]; then
  rm -rf "$REPO_DIR"
  echo "==> Cloning SystomSyntax ${TAG}"
  git clone --depth 1 --branch "$TAG" "$REPO_URL" "$REPO_DIR"
else
  current="$(git -C "$REPO_DIR" describe --tags --exact-match 2>/dev/null || true)"
  if [[ "$current" != "$TAG" ]]; then
    echo "==> Refreshing SystomSyntax cache → ${TAG}"
    rm -rf "$REPO_DIR"
    git clone --depth 1 --branch "$TAG" "$REPO_URL" "$REPO_DIR"
  fi
fi

if ! grep -q 'name: "SystomSyntax"' "${REPO_DIR}/Package.swift"; then
  echo "error: SystomSyntax checkout at ${REPO_DIR} looks invalid" >&2
  exit 1
fi

SYSTOM_SYNTAX_SOURCES=()
while IFS= read -r line; do
  SYSTOM_SYNTAX_SOURCES+=("$line")
done < <(find "${REPO_DIR}/Sources/SystomSyntax" -name '*.swift' | sort)

if [[ ${#SYSTOM_SYNTAX_SOURCES[@]} -eq 0 ]]; then
  echo "error: no SystomSyntax sources under ${REPO_DIR}" >&2
  exit 1
fi

SYSTOM_SYNTAX_ROOT="$REPO_DIR"

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "SystomSyntax ${TAG} ready at ${REPO_DIR} (${#SYSTOM_SYNTAX_SOURCES[@]} sources)"
  echo "Source this script from build/test/check to get SYSTOM_SYNTAX_SOURCES."
fi
