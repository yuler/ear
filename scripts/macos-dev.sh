#!/usr/bin/env bash
# Build and launch the native macOS Ear Dev app in Debug configuration under .build/macos/.
# Sparkle is disabled (empty SUPublicEDKey) so the Canary app never updates itself to production Ear.

set -euo pipefail

# shellcheck source=scripts/macos-lib.sh
source "$(dirname "$0")/macos-lib.sh"
# shellcheck source=scripts/lib/ui.sh
source "$ROOT/scripts/lib/ui.sh"

generate_macos_project

DERIVED_DATA="$(macos_derived_data_path)"

ui_step "Building Ear Dev.app (Debug)..."
xcodebuild build \
  -quiet \
  -project "$MACOS_PROJECT" \
  -scheme "$MACOS_SCHEME" \
  -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$DERIVED_DATA" \
  ONLY_ACTIVE_ARCH=YES \
  COMPILER_INDEX_STORE_ENABLE=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  PRODUCT_BUNDLE_IDENTIFIER="dev.yuler.ear.dev" \
  EAR_DISPLAY_NAME="Ear Dev" \
  EAR_URL_SCHEME="ear-dev" \
  ASSETCATALOG_COMPILER_APPICON_NAME="AppIconDev" \
  SPARKLE_PUBLIC_ED_KEY=""

BUILT_APP="$DERIVED_DATA/Build/Products/Debug/Ear.app"
DEV_APP="$DERIVED_DATA/Ear Dev.app"

if [[ ! -d "$BUILT_APP" ]]; then
  ui_err "Built app not found at: $BUILT_APP"
  exit 1
fi

rm -rf "$DEV_APP"
ditto "$BUILT_APP" "$DEV_APP"

if [[ "${EAR_NO_LAUNCH:-0}" != "1" ]]; then
  ui_step "Launching $DEV_APP..."
  open "$DEV_APP"
fi

ui_ok "Built Ear Dev (Debug) at $DEV_APP"
