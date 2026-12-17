#!/bin/sh
set -eu

# Ear installer (macOS aarch64 & Linux x86_64)
# Usage:
#   curl -fsSL https://ear.yuler.dev/install.sh | sh
#   curl -fsSL https://ear.yuler.dev/install.sh | sh -s -- --cli-only
#
# Options:
#   --desktop-only    Install the desktop app only (skip linking the CLI)
#   --cli-only        Install only the standalone `ear` binary (no Desktop)
#   --uninstall       Remove Desktop and the `ear` CLI; keep the data directory
#   --purge           With --uninstall, also delete the data directory
#
# Environment variables:
#   EAR_VERSION       Version to install, with or without leading "v" (default: latest)
#   EAR_INSTALL_DIR   Directory for the `ear` CLI link/binary (default: ~/.local/bin)
#   EAR_APP_DIR       macOS Applications directory (default: /Applications)

REPO="yuler/ear"
RELEASES_URL="https://github.com/${REPO}/releases"
APP_DIR="${EAR_APP_DIR:-/Applications}"
INSTALL_DIR="${EAR_INSTALL_DIR:-${HOME}/.local/bin}"
DESKTOP_ONLY=0
CLI_ONLY=0
UNINSTALL=0
PURGE=0
CLI_LEGACY_ASSET=0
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
      --cli-only) CLI_ONLY=1 ;;
      --uninstall) UNINSTALL=1 ;;
      --purge) PURGE=1 ;;
      *) err "unknown option: $1" ;;
    esac
    shift
  done
  [ "$PURGE" -eq 0 ] || [ "$UNINSTALL" -eq 1 ] || err "--purge only works together with --uninstall"
  [ "$CLI_ONLY" -eq 0 ] || [ "$DESKTOP_ONLY" -eq 0 ] || err "--cli-only and --desktop-only cannot be combined"
  [ "$CLI_ONLY" -eq 0 ] || [ "$UNINSTALL" -eq 0 ] || err "--cli-only and --uninstall cannot be combined"
  [ "$DESKTOP_ONLY" -eq 0 ] || [ "$UNINSTALL" -eq 0 ] || err "--desktop-only and --uninstall cannot be combined"
}

# Strips known release tag prefixes (desktop-v, cli-v, v) from a tag/version string.
strip_tag_prefix() {
  raw="$1"
  case "$raw" in
    desktop-v*) printf '%s' "${raw#desktop-v}" ;;
    cli-v*) printf '%s' "${raw#cli-v}" ;;
    v*) printf '%s' "${raw#v}" ;;
    *) printf '%s' "$raw" ;;
  esac
}

# Resolves the Desktop release tag (e.g. desktop-v0.1.0 or legacy v0.0.124).
resolve_desktop_tag() {
  if [ -n "${EAR_VERSION:-}" ]; then
    case "$EAR_VERSION" in
      desktop-v* | v*) printf '%s' "$EAR_VERSION" ;;
      *) printf 'desktop-v%s' "$EAR_VERSION" ;;
    esac
    return 0
  fi
  location="$(curl -sI "${RELEASES_URL}/latest" | tr -d '\r' | awk 'tolower($1) == "location:" { print $2 }' | tail -n 1)"
  tag="${location##*/}"
  [ -n "$tag" ] && [ "$tag" != "latest" ] || err "could not resolve the latest release; set EAR_VERSION to pin one"
  printf '%s' "$tag"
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
  need_cmd ditto
  download_asset "$BASE_URL" "$asset"
  # ditto, not unzip: unzip writes AppleDouble ._* entries as real files and breaks the code signature.
  ditto -x -k "${TMPDIR_EAR}/${asset}" "${TMPDIR_EAR}/extract"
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

# Removes an `ear` command at $1 only when it is ours: a symlink into an Ear
# install (including the scripts/install-prod.sh layout in ~/.local/share/ear-app),
# or a regular file whose `--version` starts with "ear ". Anything else is left alone.
remove_cli_at() {
  f="$1"
  if [ -L "$f" ]; then
    case "$(readlink "$f")" in
      */Ear.app/* | */.local/share/ear/Ear/* | "${HOME}"/.local/share/ear/* | \
        "${HOME}"/.local/share/ear-app | "${HOME}"/.local/share/ear-app/*) rm -f "$f"; info "Removed ${f}" ;;
      *) warn "${f} is a link to something else; leaving it" ;;
    esac
  elif [ -f "$f" ]; then
    case "$("$f" --version 2>/dev/null || true)" in
      "ear "*) rm -f "$f"; info "Removed ${f}" ;;
      *) warn "${f} does not look like Ear's CLI; leaving it" ;;
    esac
  fi
}

remove_cli() {
  remove_cli_at "${INSTALL_DIR}/ear"
  # scripts/install-prod.sh always links ~/.local/bin/ear, even if EAR_INSTALL_DIR differs.
  [ "${INSTALL_DIR}" = "${HOME}/.local/bin" ] || remove_cli_at "${HOME}/.local/bin/ear"
}

# scripts/install-prod.sh writes a wrapper script at ~/.local/bin/Ear that execs
# ~/.local/share/ear-app/Ear. Remove it only if it is that wrapper.
remove_prod_wrapper() {
  f="${HOME}/.local/bin/Ear"
  [ -f "$f" ] && [ ! -L "$f" ] || return 0
  if grep -Fq "exec \"${HOME}/.local/share/ear-app/Ear\"" "$f" 2>/dev/null; then
    rm -f "$f"
    info "Removed ${f}"
  fi
}

uninstall() {
  case "$(uname -s)" in
    Darwin)
      for d in "$APP_DIR" /Applications "${HOME}/Applications"; do
        [ ! -d "${d}/Ear.app" ] || { rm -rf "${d}/Ear.app"; info "Removed ${d}/Ear.app"; }
      done
      data_dir="${HOME}/Library/Application Support/dev.yuler.ear" ;;
    Linux)
      apps_dir="${HOME}/.local/share/applications"
      # Only the app directory. ~/.local/share/ear may also hold the legacy
      # library (~/.local/share/ear/library), which is user data and is kept.
      rm -rf "${HOME}/.local/share/ear/Ear"
      rm -f "${apps_dir}/ear.desktop"
      # scripts/install-prod.sh layout: app in ~/.local/share/ear-app and its desktop entry.
      rm -rf "${HOME}/.local/share/ear-app"
      prod_desktop="${apps_dir}/dev.yuler.ear.desktop"
      if [ -f "$prod_desktop" ] && grep -Fq "${HOME}/.local/share/ear-app/" "$prod_desktop"; then
        rm -f "$prod_desktop"
      fi
      remove_prod_wrapper
      if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
      fi
      data_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/dev.yuler.ear" ;;
    *) err "unsupported platform for --uninstall: $(uname -s)" ;;
  esac
  remove_cli
  if [ "$PURGE" -eq 1 ]; then
    rm -rf "$data_dir"
    info "Removed data directory ${data_dir}"
  else
    info "Kept data directory ${data_dir} (use --purge to delete it)"
  fi
  info "Ear uninstalled."
}

install_cli_only() {
  if [ "${CLI_LEGACY_ASSET:-0}" -eq 1 ]; then
    asset="Ear-cli-${VERSION}-${platform}-${arch_name}.tar.gz"
  else
    asset="Ear-cli-${platform}-${arch_name}.tar.gz"
  fi
  need_cmd tar
  download_asset "$BASE_URL" "$asset"
  mkdir -p "${TMPDIR_EAR}/extract" "$INSTALL_DIR"
  tar -xzf "${TMPDIR_EAR}/${asset}" -C "${TMPDIR_EAR}/extract"
  [ -f "${TMPDIR_EAR}/extract/ear" ] || err "ear binary not found inside ${asset}"
  info "Installing ear to ${INSTALL_DIR}/ear..."
  cp "${TMPDIR_EAR}/extract/ear" "${INSTALL_DIR}/.ear.new"
  chmod 755 "${INSTALL_DIR}/.ear.new"
  mv -f "${INSTALL_DIR}/.ear.new" "${INSTALL_DIR}/ear"
  case ":${PATH}:" in
    *":${INSTALL_DIR}:"*) ;;
    *) warn "${INSTALL_DIR} is not on your PATH. Add it with: export PATH=\"${INSTALL_DIR}:\$PATH\"" ;;
  esac
  info "Done! Run: ear --help"
}

main() {
  parse_args "$@"
  if [ "$UNINSTALL" -eq 1 ]; then
    uninstall
    return 0
  fi
  need_cmd curl

  os="$(uname -s)"
  arch="$(uname -m)"
  case "${os}/${arch}" in
    Darwin/arm64 | Darwin/aarch64) platform=macos; arch_name=aarch64 ;;
    Linux/x86_64 | Linux/amd64) platform=linux; arch_name=x86_64 ;;
    MINGW* | MSYS* | CYGWIN*)
      err "Windows is not supported by install.sh. Run: irm https://ear.yuler.dev/install.ps1 | iex" ;;
    *) err "unsupported platform: ${os}/${arch} (supported: macOS aarch64, Linux x86_64). Download manually: ${RELEASES_URL}" ;;
  esac

  TMPDIR_EAR="$(mktemp -d)"
  trap cleanup EXIT INT TERM

  if [ "$CLI_ONLY" -eq 1 ]; then
    if [ -n "${EAR_VERSION:-}" ]; then
      case "$EAR_VERSION" in
        cli-v* | v*) TAG="$EAR_VERSION" ;;
        *) TAG="cli-v${EAR_VERSION}" ;;
      esac
      VERSION="$(strip_tag_prefix "$TAG")"
      BASE_URL="${RELEASES_URL}/download/${TAG}"
      info "Installing Ear CLI ${VERSION}..."
    elif curl -fsSL -o /dev/null "${RELEASES_URL}/download/cli-latest/checksums.txt" 2>/dev/null; then
      BASE_URL="${RELEASES_URL}/download/cli-latest"
      info "Installing latest Ear CLI..."
    else
      # Transition: before the first cli-v* release, cli-latest does not exist yet.
      # Fall back to the legacy monolithic v* release, whose CLI assets are versioned.
      TAG="$(resolve_desktop_tag)"
      case "$TAG" in
        v[0-9]*) ;;
        *) err "cli-latest is not available yet; see ${RELEASES_URL}" ;;
      esac
      VERSION="$(strip_tag_prefix "$TAG")"
      BASE_URL="${RELEASES_URL}/download/${TAG}"
      CLI_LEGACY_ASSET=1
      info "Installing Ear CLI ${VERSION} (legacy ${TAG})..."
    fi
    install_cli_only
    return 0
  fi

  TAG="$(resolve_desktop_tag)"
  VERSION="$(strip_tag_prefix "$TAG")"
  BASE_URL="${RELEASES_URL}/download/${TAG}"
  info "Installing Ear ${VERSION}..."

  case "$platform" in
    macos) install_macos ;;
    linux) install_linux ;;
  esac
}

main "$@"
