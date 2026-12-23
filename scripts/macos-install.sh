#!/usr/bin/env bash
# Build Release native macOS Ear.app (with bundled ear CLI), sign it,
# install to /Applications/Ear.app + ~/.local/bin/ear, and launch it.
#
# Signing priority:
#   1. Developer ID from APPLE_DEVELOPER_ID_P12_BASE64 + APPLE_DEVELOPER_ID_P12_PASSWORD
#      (optional MACOS_DEVELOPER_ID_G2_CA_BASE64) in env or .env
#   2. Explicit EAR_SIGN_IDENTITY (SHA-1 or identity name from local keychain)
#   3. Ad-hoc signing (-) for local installs without Developer ID credentials
#
# Env overrides:
#   APP_VERSION, APP_BUILD, SPARKLE_PUBLIC_ED_KEY, ENV_FILE,
#   INSTALL_DEST (default /Applications/Ear.app),
#   EAR_BIN_DIR  (default ~/.local/bin),
#   EAR_SIGN_IDENTITY, EAR_NO_LAUNCH (set to 1 to skip launching).

set -euo pipefail

# shellcheck source=scripts/macos-lib.sh
source "$(dirname "$0")/macos-lib.sh"

INSTALL_DEST="${INSTALL_DEST:-/Applications/Ear.app}"
BIN_DIR="${EAR_BIN_DIR:-${HOME}/.local/bin}"

log_step() {
  if command -v gum >/dev/null 2>&1 && [[ -t 1 ]]; then
    gum style --foreground 212 --bold "==> $*"
  else
    printf '==> %s\n' "$*"
  fi
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# Read a KEY=VALUE field from an env file without executing it as shell code.
read_env_field() {
  local file="$1"
  local key="$2"
  awk -v k="$key" 'index($0, k "=") == 1 {
    v = substr($0, length(k) + 2)
    sub(/\r$/, "", v)
    if ((v ~ /^".*"$/) || (v ~ /^\x27.*\x27$/)) {
      v = substr(v, 2, length(v) - 2)
    }
    print v
    exit
  }' "$file"
}

load_local_env() {
  local env_file="${ENV_FILE:-$ROOT/.env}"
  if [[ -z "${ENV_FILE:-}" && ! -f "$env_file" ]]; then
    local common_dir
    common_dir="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
    if [[ -n "$common_dir" && -f "$(dirname "$common_dir")/.env" ]]; then
      env_file="$(dirname "$common_dir")/.env"
    fi
  fi
  [[ -f "$env_file" ]] || return 0

  local key val
  for key in \
    APPLE_DEVELOPER_ID_P12_BASE64 \
    APPLE_DEVELOPER_ID_P12_PASSWORD \
    MACOS_DEVELOPER_ID_G2_CA_BASE64 \
    SPARKLE_PUBLIC_ED_KEY \
    EAR_SIGN_IDENTITY
  do
    if [[ -z "${!key:-}" ]]; then
      val="$(read_env_field "$env_file" "$key")"
      if [[ -n "$val" ]]; then
        export "$key=$val"
      fi
    fi
  done
}

resolve_install_version() {
  if [[ -z "${APP_VERSION:-}" ]]; then
    local tag
    tag="$(git -C "$ROOT" describe --tags --abbrev=0 --match 'macos-v[0-9]*' 2>/dev/null || true)"
    if [[ -n "$tag" ]]; then
      APP_VERSION="${tag#macos-v}"
      APP_VERSION="${APP_VERSION%%[-+]*}"
    fi
  fi
  load_app_version
}

KEYCHAIN_PATH=""
KEYCHAIN_CREATED=false
PREV_DEFAULT=""
EXISTING_KEYCHAINS=()
WORK=""
INSTALL_STAGE=""

cleanup() {
  if [[ -n "$PREV_DEFAULT" ]]; then
    security default-keychain -s "$PREV_DEFAULT" >/dev/null 2>&1 || true
  fi
  if [[ "${#EXISTING_KEYCHAINS[@]}" -gt 0 ]]; then
    security list-keychains -d user -s "${EXISTING_KEYCHAINS[@]}" >/dev/null 2>&1 || true
  fi
  if [[ "$KEYCHAIN_CREATED" == true || ( -n "$KEYCHAIN_PATH" && -f "$KEYCHAIN_PATH" ) ]]; then
    security delete-keychain "$KEYCHAIN_PATH" >/dev/null 2>&1 || true
  fi
  if [[ -n "$INSTALL_STAGE" && -d "$INSTALL_STAGE/previous.app" && ! -e "$INSTALL_DEST" ]]; then
    mv "$INSTALL_STAGE/previous.app" "$INSTALL_DEST" || true
  fi
  if [[ -n "$INSTALL_STAGE" ]]; then
    rm -rf "$INSTALL_STAGE"
  fi
  if [[ -n "$WORK" ]]; then
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

setup_developer_id_keychain() {
  local work="$1"
  local pw p12 ca kc
  pw="$(openssl rand -hex 24)"
  p12="$work/developer-id.p12"
  ca="$work/DeveloperIDG2CA.cer"
  KEYCHAIN_PATH="$work/app-signing.keychain-db"

  printf '%s' "$APPLE_DEVELOPER_ID_P12_BASE64" | tr -d '\r\n' | openssl base64 -d -A -out "$p12"
  chmod 600 "$p12"

  PREV_DEFAULT="$(security default-keychain | tr -d '"')"
  PREV_DEFAULT="${PREV_DEFAULT#"${PREV_DEFAULT%%[![:space:]]*}"}"
  PREV_DEFAULT="${PREV_DEFAULT%"${PREV_DEFAULT##*[![:space:]]}"}"
  EXISTING_KEYCHAINS=()
  while IFS= read -r kc; do
    kc="${kc#"${kc%%[![:space:]]*}"}"
    kc="${kc#\"}"
    kc="${kc%\"}"
    [[ -n "$kc" ]] && EXISTING_KEYCHAINS+=("$kc")
  done < <(security list-keychains -d user)

  security create-keychain -p "$pw" "$KEYCHAIN_PATH"
  KEYCHAIN_CREATED=true
  security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
  security unlock-keychain -p "$pw" "$KEYCHAIN_PATH"
  if [[ -n "${MACOS_DEVELOPER_ID_G2_CA_BASE64:-}" ]]; then
    printf '%s' "$MACOS_DEVELOPER_ID_G2_CA_BASE64" | tr -d '\r\n' | openssl base64 -d -A -out "$ca"
    security import "$ca" -k "$KEYCHAIN_PATH" -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1 || true
  fi
  security import "$p12" -k "$KEYCHAIN_PATH" -P "$APPLE_DEVELOPER_ID_P12_PASSWORD" -f pkcs12 \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$KEYCHAIN_PATH" >/dev/null
  if [[ "${#EXISTING_KEYCHAINS[@]}" -gt 0 ]]; then
    security list-keychains -d user -s "$KEYCHAIN_PATH" "${EXISTING_KEYCHAINS[@]}"
  else
    security list-keychains -d user -s "$KEYCHAIN_PATH"
  fi
  security default-keychain -s "$KEYCHAIN_PATH"
  rm -f "$p12" "$ca"

  SIGN_IDENTITY="$(security find-identity -v -p codesigning "$KEYCHAIN_PATH" | awk -F'"' '/Developer ID Application:/ { print $2; exit }')"
  [[ -n "$SIGN_IDENTITY" ]] || die "No Developer ID Application signing identity found in imported keychain"
}

sign_app_inside_out() {
  local app="$1"
  shift
  local sign_args=("$@")

  local macho_list
  macho_list="$(mktemp "$WORK/macho.XXXXXX")"
  find "$app" -type f -print0 | while IFS= read -r -d '' bin; do
    if grep -q 'Mach-O' <<<"$(file -b "$bin")"; then
      local depth
      depth="$(awk -F/ '{print NF}' <<<"$bin")"
      printf '%s\t%s\n' "$depth" "$bin"
    fi
  done | sort -t $'\t' -k1,1nr | while IFS=$'\t' read -r _depth bin; do
    printf '%s\n' "$bin"
  done >"$macho_list"

  while IFS= read -r bin; do
    [[ -n "$bin" ]] && codesign "${sign_args[@]}" "$bin"
  done <"$macho_list"
  rm -f "$macho_list"

  find "$app" -depth -type d \( \
    -name '*.framework' -o -name '*.appex' -o -name '*.xpc' -o -name '*.bundle' -o -name '*.app' \
  \) -print | while IFS= read -r bundle; do
    codesign "${sign_args[@]}" "$bundle"
  done

  codesign --verify --deep --strict "$app"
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

  log_step "Stopping running Ear..."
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

main() {
  [[ "$(uname -s)" == "Darwin" ]] || die "macos:install is only supported on macOS"
  command -v xcodebuild >/dev/null 2>&1 || die "xcodebuild is required (install Xcode)"
  command -v cargo >/dev/null 2>&1 || die "cargo is required to build the bundled ear CLI"

  load_local_env
  resolve_install_version

  umask 077
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/ear-macos-install.XXXXXX")"

  log_step "Building bundled ear CLI (Release)..."
  EAR_CLI_CHANNEL=bundled cargo build --release --manifest-path "$ROOT/cli/Cargo.toml"
  local cli_bin="$ROOT/cli/target/release/ear"
  [[ -x "$cli_bin" ]] || die "Expected release CLI binary not found at $cli_bin"

  log_step "Generating Xcode project and building Ear $APP_VERSION ($APP_BUILD, Release)..."
  generate_macos_project
  local derived_data
  derived_data="$(macos_derived_data_path)"

  xcodebuild build \
    -quiet \
    -project "$MACOS_PROJECT" \
    -scheme "$MACOS_SCHEME" \
    -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$derived_data" \
    ONLY_ACTIVE_ARCH=YES \
    COMPILER_INDEX_STORE_ENABLE=NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    MARKETING_VERSION="$APP_VERSION" \
    CURRENT_PROJECT_VERSION="$APP_BUILD" \
    SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"

  local built_app="$derived_data/Build/Products/Release/Ear.app"
  [[ -d "$built_app" ]] || die "Built Release app not found at $built_app"

  local staged_app="$WORK/Ear.app"
  ditto "$built_app" "$staged_app"
  mkdir -p "$staged_app/Contents/Helpers"
  cp "$cli_bin" "$staged_app/Contents/Helpers/ear"
  chmod +x "$staged_app/Contents/Helpers/ear"

  SIGN_IDENTITY=""
  if [[ -n "${APPLE_DEVELOPER_ID_P12_BASE64:-}" && -n "${APPLE_DEVELOPER_ID_P12_PASSWORD:-}" ]]; then
    log_step "Signing Ear.app with Developer ID..."
    setup_developer_id_keychain "$WORK"
    sign_app_inside_out "$staged_app" --force --options runtime --timestamp --keychain "$KEYCHAIN_PATH" --sign "$SIGN_IDENTITY"
  elif [[ -n "${EAR_SIGN_IDENTITY:-}" ]]; then
    log_step "Signing Ear.app with $EAR_SIGN_IDENTITY..."
    sign_app_inside_out "$staged_app" --force --options runtime --timestamp=none --sign "$EAR_SIGN_IDENTITY"
  else
    log_step "Signing Ear.app ad-hoc (set APPLE_DEVELOPER_ID_P12_BASE64/PASSWORD in .env or EAR_SIGN_IDENTITY for Developer ID)..."
    sign_app_inside_out "$staged_app" --force --timestamp=none --sign -
  fi

  stop_running_app

  log_step "Installing to $INSTALL_DEST..."
  local install_parent
  install_parent="$(dirname "$INSTALL_DEST")"
  mkdir -p "$install_parent"
  INSTALL_STAGE="$(mktemp -d "$install_parent/.ear-install.XXXXXX")"
  if [[ -d "$INSTALL_DEST" ]]; then
    mv "$INSTALL_DEST" "$INSTALL_STAGE/previous.app"
  fi
  ditto "$staged_app" "$INSTALL_DEST"
  xattr -dr com.apple.quarantine "$INSTALL_DEST" 2>/dev/null || true
  rm -rf "$INSTALL_STAGE"
  INSTALL_STAGE=""

  log_step "Symlinking CLI to $BIN_DIR/ear..."
  mkdir -p "$BIN_DIR"
  ln -sf "$INSTALL_DEST/Contents/Helpers/ear" "$BIN_DIR/ear"

  if [[ "${EAR_NO_LAUNCH:-0}" != "1" ]]; then
    log_step "Launching $INSTALL_DEST..."
    open "$INSTALL_DEST"
  fi

  if command -v gum >/dev/null 2>&1 && [[ -t 1 ]]; then
    gum style --border rounded --padding "0 1" --border-foreground 42 \
      "Installed Ear ${APP_VERSION} (${APP_BUILD}):" \
      "  App : ${INSTALL_DEST}" \
      "  CLI : ${BIN_DIR}/ear"
  else
    printf '\nInstalled Ear %s (%s):\n  App : %s\n  CLI : %s/ear\n' \
      "$APP_VERSION" "$APP_BUILD" "$INSTALL_DEST" "$BIN_DIR"
  fi
}

main "$@"
