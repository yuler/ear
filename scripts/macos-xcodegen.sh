#!/usr/bin/env bash
# Generate macos/Ear.xcodeproj from macos/project.yml using the resolved version.

set -euo pipefail

source "$(dirname "$0")/macos-lib.sh"
generate_macos_project
