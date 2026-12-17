#!/usr/bin/env bash
# Build and launch the native macOS Ear app in Debug configuration.

set -euo pipefail

source "$(dirname "$0")/macos-lib.sh"
bash "$(dirname "$0")/macos-build.sh"

DERIVED_DATA="$(macos_derived_data_path)"
APP_BUNDLE="$DERIVED_DATA/Build/Products/Debug/Ear.app"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Built app not found at: $APP_BUNDLE" >&2
  exit 1
fi

open "$APP_BUNDLE"
