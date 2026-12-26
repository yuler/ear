#!/usr/bin/env bash
# Canary & production installer for the Ear browser extension.
#
# Usage:
#   scripts/extension-install.sh local [--browser chrome|firefox]
#   scripts/extension-install.sh prod [--browser chrome|firefox] [--version <tag>]
#
# Env overrides:
#   EAR_GITHUB_REPO   (default: yuler/ear)
#   EAR_EXT_BASE_DIR  (default: ~/.local/share/ear)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

REPO="${EAR_GITHUB_REPO:-yuler/ear}"
BASE_DIR="${EAR_EXT_BASE_DIR:-${HOME}/.local/share/ear}"

die() {
  ui_err "$*"
  exit 1
}

verify_checksum() {
  local dir="$1"
  local asset="$2"
  local checksums="$dir/checksums.txt"
  [[ -f "$checksums" ]] || die "Missing checksums.txt in downloaded release"
  local line
  line="$(grep -F " ${asset}" "$checksums" || grep -F "${asset}" "$checksums" || true)"
  [[ -n "$line" ]] || die "Asset ${asset} not found in checksums.txt"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$dir" && printf '%s\n' "$line" | sha256sum -c - >/dev/null)
  elif command -v shasum >/dev/null 2>&1; then
    (cd "$dir" && printf '%s\n' "$line" | shasum -a 256 -c - >/dev/null)
  else
    die "Neither sha256sum nor shasum is available for checksum verification"
  fi
}

download_release_asset() {
  local tag="$1"
  local asset="$2"
  local dest_dir="$3"
  if command -v gh >/dev/null 2>&1; then
    gh release download "$tag" --repo "$REPO" --pattern "$asset" --dir "$dest_dir" --clobber
  else
    curl -fsSL "https://github.com/${REPO}/releases/download/${tag}/${asset}" -o "${dest_dir}/${asset}"
  fi
}

dest_for() {
  local channel="$1"
  local browser="$2"
  if [[ "$browser" == "chrome" ]]; then
    printf '%s/extension-%s\n' "$BASE_DIR" "$channel"
  else
    printf '%s/extension-%s-%s\n' "$BASE_DIR" "$channel" "$browser"
  fi
}

print_load_hint() {
  local browser="$1"
  local dest="$2"
  if [[ "$browser" == "chrome" ]]; then
    ui_step "Load unpacked in Chrome: chrome://extensions -> Developer mode -> Load unpacked -> ${dest}"
  else
    ui_step "Load temporary add-on in Firefox: about:debugging#/runtime/this-firefox -> Load Temporary Add-on -> ${dest}/manifest.json"
  fi
}

cmd_local() {
  local browser="chrome"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --browser)
        [[ $# -ge 2 ]] || die "--browser requires chrome or firefox"
        browser="$2"
        shift 2
        ;;
      *)
        die "Unknown option for extension-install.sh local: $1"
        ;;
    esac
  done

  [[ "$browser" == "chrome" || "$browser" == "firefox" ]] || die "Unsupported browser: $browser (expected chrome or firefox)"
  command -v bun >/dev/null 2>&1 || die "bun is required to build the local extension"

  ui_spin "Building Ear extension (DEV)..." bash -c "cd '$ROOT_DIR/extension' && bun run build.ts --dev"

  local src="$ROOT_DIR/extension/dist/$browser"
  [[ -d "$src" ]] || die "Built extension directory not found at $src"

  local dest
  dest="$(dest_for dev "$browser")"
  rm -rf "$dest"
  mkdir -p "$dest"
  cp -a "$src/." "$dest/"

  ui_ok "Installed DEV ${browser} extension to ${dest}"
  print_load_hint "$browser" "$dest"
}

cmd_prod() {
  local browser="chrome"
  local tag=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --browser)
        [[ $# -ge 2 ]] || die "--browser requires chrome or firefox"
        browser="$2"
        shift 2
        ;;
      --version)
        [[ $# -ge 2 ]] || die "--version requires a value (e.g. extension-v0.1.0 or 0.1.0)"
        tag="$2"
        shift 2
        ;;
      *)
        die "Unknown option for extension-install.sh prod: $1"
        ;;
    esac
  done

  [[ "$browser" == "chrome" || "$browser" == "firefox" ]] || die "Unsupported browser: $browser (expected chrome or firefox)"

  if [[ -n "$tag" && "$tag" != extension-* ]]; then
    tag="extension-v${tag#v}"
  fi
  local resolve_tag="${tag:-extension-latest}"
  local asset="ear-extension-${browser}.zip"

  local tmp_dir
  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ear-ext-prod.XXXXXX")"
  trap 'rm -rf "$tmp_dir"' RETURN

  ui_step "Downloading production Ear extension (${resolve_tag}, ${asset})..."
  download_release_asset "$resolve_tag" "$asset" "$tmp_dir"
  download_release_asset "$resolve_tag" "checksums.txt" "$tmp_dir"
  verify_checksum "$tmp_dir" "$asset"

  local dest
  dest="$(dest_for prod "$browser")"
  rm -rf "$dest"
  mkdir -p "$dest"
  unzip -qo "${tmp_dir}/${asset}" -d "$dest"

  ui_ok "Installed production ${browser} extension (${resolve_tag}) to ${dest}"
  print_load_hint "$browser" "$dest"
}

main() {
  local subcmd="${1:-local}"
  shift || true
  case "$subcmd" in
    local) cmd_local "$@" ;;
    prod)  cmd_prod "$@" ;;
    -h|--help|help)
      cat <<'EOF'
Usage:
  extension-install.sh local [--browser chrome|firefox]
  extension-install.sh prod [--browser chrome|firefox] [--version <tag>]
EOF
      ;;
    *)
      die "Unknown subcommand: $subcmd (expected: local | prod)"
      ;;
  esac
}

main "$@"
