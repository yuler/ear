#!/usr/bin/env bash
# Run Ear native macOS unit tests (EarTests).

set -euo pipefail

source "$(dirname "$0")/macos-lib.sh"
generate_macos_project

DERIVED_DATA="$(macos_derived_data_path)"

xcodebuild test \
  -project "$MACOS_PROJECT" \
  -scheme "$MACOS_SCHEME" \
  -configuration Debug \
  -destination "platform=macOS" \
  -derivedDataPath "$DERIVED_DATA" \
  -parallel-testing-enabled NO \
  -enableCodeCoverage NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO
