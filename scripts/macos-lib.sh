#!/usr/bin/env bash
# Shared helpers for Ear native macOS build and test scripts.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_PROJECT="$ROOT/macos/Ear.xcodeproj"
MACOS_SCHEME="Ear"
MACOS_DERIVED="$ROOT/.build/macos"

export ROOT MACOS_PROJECT MACOS_SCHEME MACOS_DERIVED

load_app_version() {
  if [[ -z "${APP_VERSION:-}" ]]; then
    APP_VERSION="$(bash "$ROOT/scripts/resolve-version.sh")"
  fi
  if [[ ! "$APP_VERSION" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+) ]]; then
    echo "Invalid resolved version: $APP_VERSION (expected X.Y.Z)" >&2
    return 1
  fi
  if [[ -z "${APP_BUILD:-}" ]]; then
    local major="${BASH_REMATCH[1]}"
    local minor="${BASH_REMATCH[2]}"
    local patch="${BASH_REMATCH[3]}"
    APP_BUILD=$(( 10#$major * 10000 + 10#$minor * 100 + 10#$patch ))
    [[ "$APP_BUILD" -lt 1 ]] && APP_BUILD=1
  fi
  export APP_VERSION APP_BUILD
}

generate_macos_project() {
  load_app_version
  export SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
  if [[ ! -f "$ROOT/macos/Signing.xcconfig" ]]; then
    cp "$ROOT/macos/Signing.xcconfig.example" "$ROOT/macos/Signing.xcconfig"
  fi
  xcodegen generate --spec "$ROOT/macos/project.yml" --project "$ROOT/macos/"
}

macos_derived_data_path() {
  if [[ -n "${MACOS_DERIVED_DATA_PATH:-}" ]]; then
    echo "$MACOS_DERIVED_DATA_PATH"
    return
  fi
  if [[ "${RUNNER_ENVIRONMENT:-}" == "self-hosted" && -n "${RUNNER_WORKSPACE:-}" ]]; then
    echo "$RUNNER_WORKSPACE/_derivedData_macos"
    return
  fi
  echo "$MACOS_DERIVED"
}
