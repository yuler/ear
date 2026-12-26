#!/usr/bin/env bash
# Symlink-switching installer for the Ear CLI (`~/.local/bin/ear`).
#
# Usage:
#   scripts/cli-install.sh local [--release]
#   scripts/cli-install.sh prod [--update] [--version <tag>]
#   scripts/cli-install.sh status
#
# Env overrides:
#   EAR_GITHUB_REPO   (default: yuler/ear)
#   EAR_BIN_DIR       (default: ~/.local/bin)
#   EAR_PROD_CLI_DIR  (default: ~/.local/share/ear/prod)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/ui.sh
source "$ROOT_DIR/scripts/lib/ui.sh"

REPO="${EAR_GITHUB_REPO:-yuler/ear}"
BIN_DIR="${EAR_BIN_DIR:-${HOME}/.local/bin}"
BIN_LINK="${BIN_DIR}/ear"
PROD_DIR="${EAR_PROD_CLI_DIR:-${HOME}/.local/share/ear/prod}"
PROD_BIN="${PROD_DIR}/ear"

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

cmd_local() {
  local profile="debug"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --release) profile="release"; shift ;;
      --debug)   profile="debug"; shift ;;
      *) die "Unknown option for cli-install.sh local: $1" ;;
    esac
  done

  command -v cargo >/dev/null 2>&1 || die "cargo is required to build local Ear CLI"

  local target_bin
  if [[ "$profile" == "release" ]]; then
    ui_spin "Building Ear CLI (release)..." cargo build --release --manifest-path "$ROOT_DIR/cli/Cargo.toml"
    target_bin="$ROOT_DIR/cli/target/release/ear"
  else
    ui_spin "Building Ear CLI (debug)..." cargo build --manifest-path "$ROOT_DIR/cli/Cargo.toml"
    target_bin="$ROOT_DIR/cli/target/debug/ear"
  fi

  [[ -x "$target_bin" ]] || die "Built CLI binary not found at $target_bin"

  mkdir -p "$BIN_DIR"
  ln -sfn "$target_bin" "$BIN_LINK"

  local ver
  ver="$("$BIN_LINK" --version 2>/dev/null || echo "unknown")"
  ui_ok "Linked local (${profile}) CLI: ${BIN_LINK} -> ${target_bin} (${ver})"
}

cmd_prod() {
  local force_update=false
  local tag=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --update)
        force_update=true
        shift
        ;;
      --version)
        [[ $# -ge 2 ]] || die "--version requires a value (e.g. cli-v0.1.0 or 0.1.0)"
        tag="$2"
        force_update=true
        shift 2
        ;;
      *)
        die "Unknown option for cli-install.sh prod: $1"
        ;;
    esac
  done

  if [[ -n "$tag" && "$tag" != cli-* ]]; then
    tag="cli-v${tag#v}"
  fi
  local resolve_tag="${tag:-cli-latest}"

  if [[ "$force_update" == true || ! -x "$PROD_BIN" ]]; then
    local os arch asset
    os="$(uname -s)"
    arch="$(uname -m)"
    case "${os}/${arch}" in
      Darwin/arm64)  asset="Ear-cli-macos-aarch64.tar.gz" ;;
      Linux/x86_64)  asset="Ear-cli-linux-x86_64.tar.gz" ;;
      *) die "Unsupported platform for production CLI download: ${os}/${arch}" ;;
    esac

    local tmp_dir
    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ear-cli-prod.XXXXXX")"
    trap 'rm -rf "$tmp_dir"' RETURN

    ui_step "Downloading production Ear CLI (${resolve_tag}, ${asset})..."
    download_release_asset "$resolve_tag" "$asset" "$tmp_dir"
    download_release_asset "$resolve_tag" "checksums.txt" "$tmp_dir"
    verify_checksum "$tmp_dir" "$asset"

    mkdir -p "$tmp_dir/extract" "$PROD_DIR"
    tar -xzf "${tmp_dir}/${asset}" -C "$tmp_dir/extract"
    [[ -f "$tmp_dir/extract/ear" ]] || die "Extracted archive did not contain 'ear' binary"

    install -m 755 "$tmp_dir/extract/ear" "$PROD_BIN"
    if [[ "$os" == "Darwin" ]]; then
      xattr -d com.apple.quarantine "$PROD_BIN" 2>/dev/null || true
    fi
  else
    ui_step "Using cached production CLI at ${PROD_BIN} (pass --update to re-download)"
  fi

  mkdir -p "$BIN_DIR"
  ln -sfn "$PROD_BIN" "$BIN_LINK"

  local ver
  ver="$("$BIN_LINK" --version 2>/dev/null || echo "unknown")"
  ui_ok "Linked prod CLI: ${BIN_LINK} -> ${PROD_BIN} (${ver})"
}

cmd_status() {
  local mode="not installed"
  local target=""
  local ver="n/a"

  if [[ -L "$BIN_LINK" ]]; then
    target="$(readlink "$BIN_LINK")"
    if [[ "$target" == "$PROD_BIN" || "$target" == "${PROD_DIR}/"* ]]; then
      mode="prod (cached)"
    elif [[ "$target" == *"/cli/target/debug/ear" ]]; then
      mode="local (debug)"
    elif [[ "$target" == *"/cli/target/release/ear" ]]; then
      mode="local (release)"
    elif [[ "$target" == *".app/Contents/Helpers/ear" ]]; then
      mode="bundled"
    else
      mode="custom symlink"
    fi
  elif [[ -x "$BIN_LINK" ]]; then
    target="$BIN_LINK"
    mode="standalone file"
  fi

  if [[ -x "$BIN_LINK" ]]; then
    ver="$("$BIN_LINK" --version 2>/dev/null || echo "unknown")"
  fi

  ui_header "Ear CLI Status"
  printf '  Mode    : %s\n' "$mode"
  printf '  Link    : %s\n' "$BIN_LINK"
  if [[ -n "$target" ]]; then
    printf '  Target  : %s\n' "$target"
  fi
  printf '  Version : %s\n' "$ver"
}

main() {
  local subcmd="${1:-status}"
  shift || true
  case "$subcmd" in
    local)  cmd_local "$@" ;;
    prod)   cmd_prod "$@" ;;
    status) cmd_status "$@" ;;
    -h|--help|help)
      cat <<'EOF'
Usage:
  cli-install.sh local [--release]
  cli-install.sh prod [--update] [--version <tag>]
  cli-install.sh status
EOF
      ;;
    *)
      die "Unknown subcommand: $subcmd (expected: local | prod | status)"
      ;;
  esac
}

main "$@"
