#!/usr/bin/env bash
# Shared helpers for Ear native iOS build and test scripts.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_PROJECT="$ROOT/ios/Ear.xcodeproj"
IOS_SCHEME="Ear"
IOS_DERIVED="$ROOT/.build/ios"

export ROOT IOS_PROJECT IOS_SCHEME IOS_DERIVED

load_app_version() {
  if [[ -z "${APP_VERSION:-}" ]]; then
    APP_VERSION="0.0.0"
  fi
  if [[ ! "$APP_VERSION" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+) ]]; then
    echo "Invalid resolved version: $APP_VERSION (expected X.Y.Z)" >&2
    return 1
  fi
  if [[ -z "${APP_BUILD:-}" ]]; then
    APP_BUILD=1
  fi
  export APP_VERSION APP_BUILD
}

generate_xcode_project() {
  load_app_version
  if [[ ! -f "$ROOT/ios/Signing.xcconfig" ]]; then
    cp "$ROOT/ios/Signing.xcconfig.example" "$ROOT/ios/Signing.xcconfig"
  fi
  xcodegen generate --spec "$ROOT/ios/project.yml" --project "$ROOT/ios/"
}
