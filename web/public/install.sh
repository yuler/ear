#!/bin/sh
set -eu

# Ear installer (macOS aarch64 & Linux x86_64)
# Usage:
#   curl -fsSL https://ear.yuler.dev/install.sh | sh
#   curl -fsSL https://ear.yuler.dev/install.sh | sh -s -- --desktop-only
#
# Options:
#   --desktop-only    Install the desktop app only (skip linking the CLI)
#
# Environment variables:
#   EAR_VERSION       Version to install, with or without leading "v" (default: latest)
#   EAR_INSTALL_DIR   Directory for the `ear` CLI link (default: ~/.local/bin)
#   EAR_APP_DIR       macOS Applications directory (default: /Applications)

REPO="yuler/ear"
RELEASES_URL="https://github.com/${REPO}/releases"
APP_DIR="${EAR_APP_DIR:-/Applications}"
DESKTOP_ONLY=0
TMPDIR_EAR=""

info() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
err() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || err "required command not found: $1"
}

cleanup() {
  [ -n "$TMPDIR_EAR" ] && rm -rf "$TMPDIR_EAR"
  return 0
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --desktop-only) DESKTOP_ONLY=1 ;;
      *) err "unknown option: $1" ;;
    esac
    shift
  done
}

# Prints the version without leading "v".
resolve_version() {
  if [ -n "${EAR_VERSION:-}" ]; then
    printf '%s' "${EAR_VERSION#v}"
    return 0
  fi
  location="$(curl -sI "${RELEASES_URL}/latest" | tr -d '\r' | awk 'tolower($1) == "location:" { print $2 }' | tail -n 1)"
  tag="${location##*/}"
  [ -n "$tag" ] && [ "$tag" != "latest" ] || err "could not resolve the latest release; set EAR_VERSION to pin one"
  printf '%s' "${tag#v}"
}

verify_sha256() {
  file="$1"
  name="$2"
  checksums="$3"

  expected="$(awk -v n="$name" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print $1; exit } }' "$checksums")"
  [ -n "$expected" ] || err "no checksum entry for ${name} in checksums.txt"

  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$file" | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "$file" | awk '{print $1}')"
  else
    err "neither sha256sum nor shasum found; cannot verify ${name}"
  fi

  [ "$expected" = "$actual" ] || err "checksum mismatch for ${name} (expected ${expected}, got ${actual})"
}

# download_asset <base-url> <asset-name> -> verified file at $TMPDIR_EAR/<asset-name>
download_asset() {
  base="$1"
  asset="$2"
  if [ ! -f "${TMPDIR_EAR}/checksums.txt" ]; then
    info "Downloading checksums.txt..."
    curl -fsSL "${base}/checksums.txt" -o "${TMPDIR_EAR}/checksums.txt" || err "failed to download checksums.txt"
  fi
  info "Downloading ${asset}..."
  curl -fsSL "${base}/${asset}" -o "${TMPDIR_EAR}/${asset}" || err "failed to download ${asset}"
  info "Verifying SHA256 checksum..."
  verify_sha256 "${TMPDIR_EAR}/${asset}" "$asset" "${TMPDIR_EAR}/checksums.txt"
}

notify_if_running() {
  if pgrep -x Ear >/dev/null 2>&1 || pgrep -x Ear.bin >/dev/null 2>&1; then
    warn "Ear is currently running; restart it to use the new version."
  fi
}

link_cli() {
  [ "$DESKTOP_ONLY" -eq 0 ] || return 0
  info "Linking the ear CLI..."
  "$1" install-cli || err "ear install-cli failed"
}

install_macos() {
  asset="Ear-${VERSION}-macos-aarch64.zip"
  need_cmd unzip
  download_asset "$BASE_URL" "$asset"
  unzip -q "${TMPDIR_EAR}/${asset}" -d "${TMPDIR_EAR}/extract"
  [ -d "${TMPDIR_EAR}/extract/Ear.app" ] || err "Ear.app not found inside ${asset}"

  target_dir="$APP_DIR"
  if [ ! -d "$target_dir" ] || [ ! -w "$target_dir" ]; then
    target_dir="${HOME}/Applications"
    mkdir -p "$target_dir"
    warn "${APP_DIR} is not writable; installing Ear.app to ${target_dir}"
  fi

  notify_if_running
  info "Installing Ear.app to ${target_dir}/Ear.app..."
  rm -rf "${target_dir}/Ear.app"
  cp -R "${TMPDIR_EAR}/extract/Ear.app" "${target_dir}/Ear.app"

  link_cli "${target_dir}/Ear.app/Contents/Helpers/ear"
  info "Done! Launch Ear from ${target_dir}/Ear.app."
}

install_linux() {
  asset="Ear-${VERSION}-linux-x86_64.tar.gz"
  need_cmd tar
  download_asset "$BASE_URL" "$asset"
  mkdir -p "${TMPDIR_EAR}/extract"
  tar -xzf "${TMPDIR_EAR}/${asset}" -C "${TMPDIR_EAR}/extract"
  [ -x "${TMPDIR_EAR}/extract/Ear/Ear" ] || err "launcher Ear/Ear not found inside ${asset}"

  data_dir="${HOME}/.local/share/ear"
  app_dir="${data_dir}/Ear"
  apps_dir="${HOME}/.local/share/applications"

  notify_if_running
  info "Installing Ear to ${app_dir}..."
  mkdir -p "$data_dir" "$apps_dir"
  rm -rf "$app_dir"
  mv "${TMPDIR_EAR}/extract/Ear" "$app_dir"

  cat > "${apps_dir}/ear.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Ear
Comment=Ear
Exec=${app_dir}/Ear
Icon=${app_dir}/ear.png
Terminal=false
Categories=AudioVideo;
DESKTOP
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
  fi

  link_cli "${app_dir}/ear"
  info "Done! Open Ear from your application menu."
}

main() {
  parse_args "$@"
  need_cmd curl

  os="$(uname -s)"
  arch="$(uname -m)"
  case "${os}/${arch}" in
    Darwin/arm64 | Darwin/aarch64) platform=macos ;;
    Linux/x86_64 | Linux/amd64) platform=linux ;;
    MINGW* | MSYS* | CYGWIN*)
      err "Windows is not supported by install.sh. Run: irm https://ear.yuler.dev/install.ps1 | iex" ;;
    *) err "unsupported platform: ${os}/${arch} (supported: macOS aarch64, Linux x86_64). Download manually: ${RELEASES_URL}" ;;
  esac

  TMPDIR_EAR="$(mktemp -d)"
  trap cleanup EXIT INT TERM

  VERSION="$(resolve_version)"
  BASE_URL="${RELEASES_URL}/download/v${VERSION}"
  info "Installing Ear ${VERSION}..."

  case "$platform" in
    macos) install_macos ;;
    linux) install_linux ;;
  esac
}

main "$@"
