#!/usr/bin/env bash
# Build the native macOS Ear app in Debug configuration.

set -euo pipefail

source "$(dirname "$0")/macos-lib.sh"
generate_macos_project

DERIVED_DATA="$(macos_derived_data_path)"

xcodebuild build \
  -project "$MACOS_PROJECT" \
  -scheme "$MACOS_SCHEME" \
  -configuration Debug \
  -destination "platform=macOS" \
  -derivedDataPath "$DERIVED_DATA" \
  COMPILER_INDEX_STORE_ENABLE=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO
