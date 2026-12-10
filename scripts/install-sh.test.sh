#!/usr/bin/env bash
set -euo pipefail

# Behavior test for web/public/install.sh against a fake HOME with mocked
# curl/uname and tiny fixture archives. No network, no real macOS needed.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$REPO_ROOT/web/public/install.sh"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

ASSETS="$TMP_ROOT/assets"
MOCK_BIN="$TMP_ROOT/bin"
STAGE="$TMP_ROOT/stage"
VER="0.0.99"
mkdir -p "$ASSETS" "$MOCK_BIN" "$STAGE"

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi; }

# Fake `ear`: install-cli links $EAR_INSTALL_DIR (or ~/.local/bin)/ear to itself.
write_fake_ear() {
  cat > "$1" <<'EOS'
#!/bin/sh
if [ "${1:-}" = "install-cli" ]; then
  dir="${EAR_INSTALL_DIR:-$HOME/.local/bin}"
  mkdir -p "$dir"
  ln -sf "$(cd "$(dirname "$0")" && pwd)/ear" "$dir/ear"
  echo "$dir" >> "$HOME/install-cli.log"
fi
EOS
  chmod +x "$1"
}

# Linux fixture
mkdir -p "$STAGE/linux/Ear"
for f in Ear Ear.bin; do printf '#!/bin/sh\n' > "$STAGE/linux/Ear/$f"; chmod +x "$STAGE/linux/Ear/$f"; done
write_fake_ear "$STAGE/linux/Ear/ear"
printf 'png' > "$STAGE/linux/Ear/ear.png"
tar -czf "$ASSETS/Ear-$VER-linux-x86_64.tar.gz" -C "$STAGE/linux" Ear

# macOS fixture
mkdir -p "$STAGE/mac/Ear.app/Contents/MacOS" "$STAGE/mac/Ear.app/Contents/Helpers"
printf '#!/bin/sh\n' > "$STAGE/mac/Ear.app/Contents/MacOS/Ear"; chmod +x "$STAGE/mac/Ear.app/Contents/MacOS/Ear"
write_fake_ear "$STAGE/mac/Ear.app/Contents/Helpers/ear"
(cd "$STAGE/mac" && zip -qr -y "$ASSETS/Ear-$VER-macos-aarch64.zip" Ear.app)

good_checksums() {
  : > "$ASSETS/checksums.txt"
  for a in "$ASSETS"/Ear-*; do (cd "$ASSETS" && sha "$(basename "$a")") >> "$ASSETS/checksums.txt"; done
}
good_checksums

# Mock curl: serves $ASSETS by basename; `-sI` prints a redirect header.
cat > "$MOCK_BIN/curl" <<EOS
#!/bin/sh
url=""; out=""; head=0
while [ \$# -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift ;;
    -sI) head=1 ;;
    http*) url="\$1" ;;
  esac
  shift
done
echo "\$url" >> "$TMP_ROOT/curl.log"
if [ "\$head" = 1 ]; then
  printf 'HTTP/2 302\r\nlocation: https://github.com/yuler/ear/releases/tag/v$VER\r\n\r\n'
  exit 0
fi
src="$ASSETS/\$(basename "\$url")"
[ -f "\$src" ] || exit 22
cp "\$src" "\$out"
EOS
cat > "$MOCK_BIN/uname" <<'EOS'
#!/bin/sh
case "${1:-}" in
  -s) echo "$MOCK_OS" ;;
  -m) echo "$MOCK_ARCH" ;;
  *) echo "$MOCK_OS" ;;
esac
EOS
chmod +x "$MOCK_BIN/curl" "$MOCK_BIN/uname"

# run_install <os> <arch> [args...]; sets $HOME_DIR (fresh unless REUSE_HOME=1), $OUT, $RC.
run_install() {
  local os="$1" arch="$2"; shift 2
  if [[ "${REUSE_HOME:-0}" != 1 ]]; then
    HOME_DIR="$TMP_ROOT/home-$RANDOM"
    mkdir -p "$HOME_DIR"
  fi
  : > "$TMP_ROOT/curl.log"
  RC=0
  OUT="$(HOME="$HOME_DIR" PATH="$MOCK_BIN:$PATH" MOCK_OS="$os" MOCK_ARCH="$arch" \
    EAR_APP_DIR="$TMP_ROOT/Applications" sh "$INSTALLER" "$@" 2>&1)" || RC=$?
}

fail() { echo "FAIL: $*" >&2; echo "$OUT" >&2; exit 1; }
expect_fail() { [[ "$RC" -ne 0 ]] || fail "expected failure: $1"; grep -q "$2" <<<"$OUT" || fail "expected '$2' in output"; }

# 1. Linux full install (latest via redirect)
run_install Linux x86_64
[[ "$RC" -eq 0 ]] || fail "linux install"
APP="$HOME_DIR/.local/share/ear/Ear"
test -x "$APP/Ear" && test -x "$APP/Ear.bin" && test -f "$APP/ear.png" || fail "linux layout"
DESK="$HOME_DIR/.local/share/applications/ear.desktop"
grep -qx "Exec=$APP/Ear" "$DESK" || fail "desktop Exec"
grep -qx "Icon=$APP/ear.png" "$DESK" || fail "desktop Icon"
grep -q "^Categories=AudioVideo;" "$DESK" || fail "desktop Categories"
test "$(readlink "$HOME_DIR/.local/bin/ear")" = "$APP/ear" || fail "cli link"
grep -q "releases/download/v$VER/checksums.txt" "$TMP_ROOT/curl.log" || fail "checksums downloaded"
grep -q "releases/latest" "$TMP_ROOT/curl.log" || fail "latest resolved via redirect"

# 2. Idempotent re-run over same HOME
REUSE_HOME=1 run_install Linux x86_64
[[ "$RC" -eq 0 ]] || fail "linux rerun"
test -x "$APP/Ear" && test "$(readlink "$HOME_DIR/.local/bin/ear")" = "$APP/ear" || fail "rerun layout"
unset REUSE_HOME

# 3. EAR_VERSION pin (with v prefix), no redirect lookup; EAR_INSTALL_DIR passthrough
export EAR_VERSION="v$VER" EAR_INSTALL_DIR="$TMP_ROOT/custom-bin"
run_install Linux x86_64
unset EAR_VERSION EAR_INSTALL_DIR
[[ "$RC" -eq 0 ]] || fail "pinned install"
grep -q "releases/latest" "$TMP_ROOT/curl.log" && fail "pin must skip latest lookup"
test -L "$TMP_ROOT/custom-bin/ear" || fail "EAR_INSTALL_DIR link"

# 4. --desktop-only skips install-cli
run_install Linux x86_64 --desktop-only
[[ "$RC" -eq 0 ]] || fail "desktop-only"
test -x "$HOME_DIR/.local/share/ear/Ear/Ear" || fail "desktop-only layout"
test ! -e "$HOME_DIR/.local/bin/ear" && test ! -e "$HOME_DIR/install-cli.log" || fail "desktop-only linked cli"

# 5. macOS layout, Applications dir not writable -> ~/Applications fallback
run_install Darwin arm64
[[ "$RC" -eq 0 ]] || fail "macos install"
MAC_APP="$HOME_DIR/Applications/Ear.app"
test -x "$MAC_APP/Contents/MacOS/Ear" || fail "macos app"
test "$(readlink "$HOME_DIR/.local/bin/ear")" = "$MAC_APP/Contents/Helpers/ear" || fail "macos cli link"

# 5b. macOS writable Applications dir, replacing existing app
mkdir -p "$TMP_ROOT/Applications/Ear.app" && touch "$TMP_ROOT/Applications/Ear.app/stale"
run_install Darwin aarch64
[[ "$RC" -eq 0 ]] || fail "macos writable install"
test -x "$TMP_ROOT/Applications/Ear.app/Contents/MacOS/Ear" && test ! -e "$TMP_ROOT/Applications/Ear.app/stale" || fail "macos replace"

# 6. Checksum mismatch aborts, nothing installed
cp "$ASSETS/checksums.txt" "$TMP_ROOT/checksums.good"
sed "s/^[0-9a-f]\{8\}/00000000/" "$TMP_ROOT/checksums.good" > "$ASSETS/checksums.txt"
run_install Linux x86_64
expect_fail "mismatch" "checksum mismatch"
test ! -e "$HOME_DIR/.local/share/ear" || fail "mismatch installed files"

# 7. Missing checksum entry aborts
grep -v "linux-x86_64" "$TMP_ROOT/checksums.good" > "$ASSETS/checksums.txt"
run_install Linux x86_64
expect_fail "missing entry" "no checksum entry"
cp "$TMP_ROOT/checksums.good" "$ASSETS/checksums.txt"

# 8. Unsupported platforms
run_install Linux aarch64
expect_fail "linux aarch64" "github.com/yuler/ear/releases"
run_install Darwin x86_64
expect_fail "intel mac" "github.com/yuler/ear/releases"
run_install FreeBSD amd64
expect_fail "freebsd" "unsupported platform"
run_install MINGW64_NT x86_64
expect_fail "windows" "install.ps1"

echo "PASS: install-sh.test.sh"
