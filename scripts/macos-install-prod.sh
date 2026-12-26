#!/usr/bin/env bash
# Download the latest signed & notarized native macOS Ear.app from GitHub
# Releases (macos-v*) and install it to /Applications/Ear.app.
#
# Usage:
#   scripts/macos-install-prod.sh [macos-vX.Y.Z]
#
# Env overrides:
#   EAR_GITHUB_REPO  (default: yuler/ear)
#   EAR_VERSION      (optional macos-v* tag)
#   INSTALL_DEST     (default: /Applications/Ear.app)
#   EAR_NO_LAUNCH    (set to 1 to skip launching)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

REPO="${EAR_GITHUB_REPO:-yuler/ear}"
INSTALL_DEST="${INSTALL_DEST:-/Applications/Ear.app}"
TAG="${1:-${EAR_VERSION:-}}"

die() {
  ui_err "$*"
  exit 1
}

resolve_latest_macos_tag() {
  local json
  if command -v gh >/dev/null 2>&1; then
    json="$(gh api --paginate "repos/${REPO}/releases?per_page=100" | jq -s 'add // []')"
  else
    json="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases?per_page=100")"
  fi
  jq -r '
    map(
      select(.draft | not)
      | select(.prerelease | not)
      | select(.tag_name | test("^macos-v[0-9]+\\.[0-9]+\\.[0-9]+$"))
    )
    | sort_by(.published_at)
    | last
    | .tag_name // empty
  ' <<<"$json"
}

download_asset() {
  local tag="$1"
  local asset="$2"
  local dir="$3"
  if command -v gh >/dev/null 2>&1; then
    gh release download "$tag" --repo "$REPO" --pattern "$asset" --dir "$dir" --clobber
  else
    curl -fsSL "https://github.com/${REPO}/releases/download/${tag}/${asset}" -o "${dir}/${asset}"
  fi
}

running_app_pids() {
  ps -U "$USER" -o pid=,comm= | awk -v app="$INSTALL_DEST/Contents/MacOS/Ear" '
    { pid = $1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0 == app) print pid }
  '
}

stop_running_app() {
  local pids pid
  pids="$(running_app_pids)"
  [[ -n "$pids" ]] || return 0

  ui_step "Stopping running Ear..."
  while IFS= read -r pid; do
    [[ -n "$pid" ]] && kill -TERM "$pid" 2>/dev/null || true
  done <<<"$pids"

  for _ in {1..30}; do
    [[ -n "$(running_app_pids)" ]] || return 0
    sleep 0.1
  done

  pids="$(running_app_pids)"
  if [[ -n "$pids" ]]; then
    while IFS= read -r pid; do
      [[ -n "$pid" ]] && kill -KILL "$pid" 2>/dev/null || true
    done <<<"$pids"
    sleep 0.2
  fi
}

WORK=""
INSTALL_STAGE=""
cleanup() {
  if [[ -n "$INSTALL_STAGE" && -d "$INSTALL_STAGE/previous.app" && ! -e "$INSTALL_DEST" ]]; then
    mv "$INSTALL_STAGE/previous.app" "$INSTALL_DEST" || true
  fi
  [[ -n "$INSTALL_STAGE" ]] && rm -rf "$INSTALL_STAGE"
  [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

main() {
  [[ "$(uname -s)" == "Darwin" ]] || die "macos:install:prod is only supported on macOS"
  [[ "$(uname -m)" == "arm64" ]] || die "macos:install:prod currently ships Apple Silicon (arm64) builds only"
  command -v jq >/dev/null 2>&1 || die "jq is required to resolve macos-v* releases"

  if [[ -n "$TAG" && "$TAG" != macos-* ]]; then
    TAG="macos-v${TAG#v}"
  fi
  if [[ -z "$TAG" ]]; then
    TAG="$(resolve_latest_macos_tag)"
  fi
  [[ -n "$TAG" ]] || die "Could not resolve latest macos-v* release for ${REPO}"

  local asset="Ear-macos-arm64.zip"
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/ear-macos-prod.XXXXXX")"

  ui_step "Downloading production Ear.app (${TAG})..."
  download_asset "$TAG" "$asset" "$WORK"
  download_asset "$TAG" "checksums.txt" "$WORK"

  (cd "$WORK" && shasum -a 256 -c <(grep -F "$asset" checksums.txt) >/dev/null)

  mkdir -p "$WORK/extracted"
  ditto -x -k "${WORK}/${asset}" "$WORK/extracted"

  local app_src="$WORK/extracted/Ear.app"
  [[ -d "$app_src" ]] || die "Expected Ear.app inside ${asset}"

  stop_running_app

  ui_step "Installing to ${INSTALL_DEST}..."
  local install_parent
  install_parent="$(dirname "$INSTALL_DEST")"
  mkdir -p "$install_parent"
  INSTALL_STAGE="$(mktemp -d "$install_parent/.ear-prod-install.XXXXXX")"
  if [[ -d "$INSTALL_DEST" ]]; then
    mv "$INSTALL_DEST" "$INSTALL_STAGE/previous.app"
  fi
  ditto "$app_src" "$INSTALL_DEST"
  xattr -dr com.apple.quarantine "$INSTALL_DEST" 2>/dev/null || true
  rm -rf "$INSTALL_STAGE"
  INSTALL_STAGE=""

  if [[ "${EAR_NO_LAUNCH:-0}" != "1" ]]; then
    ui_step "Launching ${INSTALL_DEST}..."
    open "$INSTALL_DEST"
  fi

  ui_ok "Installed production Ear (${TAG}) to ${INSTALL_DEST}"
}

main "$@"
