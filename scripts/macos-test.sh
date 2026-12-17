#!/usr/bin/env bash
# Run Ear native macOS unit tests (EarTests).

set -euo pipefail

source "$(dirname "$0")/macos-lib.sh"
generate_macos_project

DERIVED_DATA="$(macos_derived_data_path)"

COMMON_XCODEBUILD_ARGS=(
  -project "$MACOS_PROJECT"
  -scheme "$MACOS_SCHEME"
  -configuration Debug
  -destination "platform=macOS"
  -derivedDataPath "$DERIVED_DATA"
  -parallel-testing-enabled NO
  -enableCodeCoverage NO
  COMPILER_INDEX_STORE_ENABLE=NO
  CODE_SIGNING_ALLOWED=NO
  CODE_SIGNING_REQUIRED=NO
)

has_aqua_testmanagerd() {
  [[ "$(launchctl managername 2>/dev/null || true)" == "Aqua" ]] &&
    launchctl print "gui/$(id -u)/com.apple.testmanagerd" >/dev/null 2>&1
}

run_with_xctest() {
  xcodebuild build-for-testing "${COMMON_XCODEBUILD_ARGS[@]}" ENABLE_DEBUG_DYLIB=YES

  local products_dir="$DERIVED_DATA/Build/Products/Debug"
  local app_dir="$products_dir/$MACOS_SCHEME.app"
  local test_bundle="$app_dir/Contents/PlugIns/${MACOS_SCHEME}Tests.xctest"
  local xctest_bin
  xctest_bin="$(xcrun --find xctest)"

  if [[ ! -d "$test_bundle" ]]; then
    echo "Test bundle not found: $test_bundle" >&2
    exit 1
  fi

  DYLD_LIBRARY_PATH="$app_dir/Contents/MacOS${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
  DYLD_FRAMEWORK_PATH="$app_dir/Contents/Frameworks:$products_dir${DYLD_FRAMEWORK_PATH:+:$DYLD_FRAMEWORK_PATH}" \
    "$xctest_bin" "$test_bundle"
}

RUNNER="${MACOS_TEST_RUNNER:-auto}"
if [[ "$RUNNER" == "xctest" ]] || { [[ "$RUNNER" == "auto" ]] && ! has_aqua_testmanagerd; }; then
  echo "Headless macOS session detected (no Aqua testmanagerd); running EarTests via xctest."
  run_with_xctest
else
  xcodebuild test "${COMMON_XCODEBUILD_ARGS[@]}"
fi
