#!/usr/bin/env bash
set -euo pipefail

REPO="${EAR_GITHUB_REPO:-yuler/ear}"
TARGET="chrome"
TAG="${EAR_VERSION:-}"
USE_LOCAL=0
OPEN_BROWSER=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --chrome) TARGET="chrome" ;;
    --firefox) TARGET="firefox" ;;
    --local) USE_LOCAL=1 ;;
    --no-open) OPEN_BROWSER=0 ;;
    --version|-v)
      shift
      TAG="${1:-}"
      ;;
    -h|--help)
      cat <<'EOF'
Usage: install-extension.sh [--chrome|--firefox] [--version <tag>] [--local] [--no-open]

Downloads the latest Ear browser extension zip from GitHub Releases (or uses
local extension/dist/<target> with --local), unpacks it into a stable directory,
registers the Ear Native Messaging Host, copies the directory path to clipboard,
and opens the browser's extensions page.
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
  shift
done

OS="$(uname -s)"
if [[ "$OS" == "Darwin" ]]; then
  DEST_DIR="${HOME}/Library/Application Support/dev.yuler.ear/extension/${TARGET}"
else
  DEST_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/ear/extension/${TARGET}"
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [[ "$USE_LOCAL" -eq 1 ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  SRC_DIR="${SCRIPT_DIR}/../extension/dist/${TARGET}"
  if [[ ! -d "$SRC_DIR" ]]; then
    echo "Error: Local build not found at ${SRC_DIR}. Run 'mise run extension:build' first." >&2
    exit 1
  fi
  rm -rf "$DEST_DIR"
  mkdir -p "$DEST_DIR"
  cp -a "${SRC_DIR}/." "$DEST_DIR/"
  echo "Installed local Ear ${TARGET} extension → ${DEST_DIR}"
else
  if [[ -z "$TAG" ]]; then
    if command -v gh >/dev/null 2>&1; then
      TAG="$(gh release view --repo "$REPO" --json tagName --jq '.tagName')"
    else
      TAG="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1)"
    fi
  fi

  if [[ -z "$TAG" ]]; then
    echo "Error: Could not resolve latest release tag for ${REPO}." >&2
    exit 1
  fi

  ASSET="ear-extension-${TARGET}.zip"
  echo "Downloading ${ASSET} (${TAG}) from ${REPO}…"
  if command -v gh >/dev/null 2>&1; then
    gh release download "$TAG" --repo "$REPO" --pattern "$ASSET" --dir "$TMP_DIR" --clobber
  else
    curl -fsSL "https://github.com/${REPO}/releases/download/${TAG}/${ASSET}" -o "${TMP_DIR}/${ASSET}"
  fi

  mkdir -p "$TMP_DIR/unpacked"
  if command -v unzip >/dev/null 2>&1; then
    unzip -qo "${TMP_DIR}/${ASSET}" -d "$TMP_DIR/unpacked"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "${TMP_DIR}/${ASSET}" "$TMP_DIR/unpacked"
  else
    echo "Error: Neither unzip nor python3 is available to extract ${ASSET}." >&2
    exit 1
  fi

  rm -rf "$DEST_DIR"
  mkdir -p "$DEST_DIR"
  cp -a "$TMP_DIR/unpacked/." "$DEST_DIR/"
  echo "Unpacked Ear ${TARGET} extension (${TAG}) → ${DEST_DIR}"
fi

# Register Native Messaging Host if `ear` CLI is available
if command -v ear >/dev/null 2>&1; then
  ear extension install --browser "$TARGET" >/dev/null 2>&1 || ear extension install || true
  echo "✓ Registered Ear Native Messaging Host"
else
  echo "! 'ear' CLI not found in PATH — run 'ear extension install' after installing Ear CLI."
fi

# Copy unpacked extension directory path to clipboard for quick pasting
COPIED=0
if command -v wl-copy >/dev/null 2>&1 && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
  printf '%s' "$DEST_DIR" | wl-copy && COPIED=1
elif command -v xclip >/dev/null 2>&1 && [[ -n "${DISPLAY:-}" ]]; then
  printf '%s' "$DEST_DIR" | xclip -selection clipboard && COPIED=1
elif command -v xsel >/dev/null 2>&1 && [[ -n "${DISPLAY:-}" ]]; then
  printf '%s' "$DEST_DIR" | xsel --clipboard --input && COPIED=1
elif command -v pbcopy >/dev/null 2>&1; then
  printf '%s' "$DEST_DIR" | pbcopy && COPIED=1
fi

EXT_ID="${EAR_CHROME_EXTENSION_ID:-lffjnhinhgajghpabghgnjckiepbmgkn}"

if [[ "$TARGET" == "chrome" ]]; then
  echo ""
  echo "Extension directory (stable path for future updates):"
  echo "  ${DEST_DIR}"
  if [[ "$COPIED" -eq 1 ]]; then
    echo "  (Copied to clipboard)"
  fi
  echo ""
  echo "Next step in Chrome:"
  echo "  • First install : Open chrome://extensions → enable Developer mode → Load unpacked → paste path above"
  echo "  • Already loaded: Open chrome://extensions/?id=${EXT_ID} → click Reload"

  if [[ "$OPEN_BROWSER" -eq 1 ]]; then
    for bin in google-chrome-stable google-chrome chromium chromium-browser; do
      if command -v "$bin" >/dev/null 2>&1; then
        nohup "$bin" "chrome://extensions/?id=${EXT_ID}" >/dev/null 2>&1 &
        break
      fi
    done
    if [[ "$OS" == "Darwin" && -d "/Applications/Google Chrome.app" ]]; then
      open -a "Google Chrome" "chrome://extensions/?id=${EXT_ID}" >/dev/null 2>&1 || true
    fi
  fi
else
  echo ""
  echo "Firefox unpacked directory:"
  echo "  ${DEST_DIR}"
  echo "Open about:debugging#/runtime/this-firefox → Load Temporary Add-on → select manifest.json"
fi
