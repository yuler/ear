#!/usr/bin/env bash
set -euo pipefail

# Behavior test for website/public/install.sh against a fake HOME with mocked
# curl/uname and tiny fixture archives. No network, no real macOS needed.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$REPO_ROOT/website/public/install.sh"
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
[ "${1:-}" = "--version" ] && { echo "ear 0.0.99"; exit 0; }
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

# CLI-only fixtures (fixed unversioned asset names in cli-latest / cli-v*)
for t in linux-x86_64 macos-aarch64; do
  mkdir -p "$STAGE/cli-$t"
  write_fake_ear "$STAGE/cli-$t/ear"
  tar -czf "$ASSETS/Ear-cli-$t.tar.gz" -C "$STAGE/cli-$t" ear
done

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
if [ "\${MOCK_NO_CLI_LATEST:-0}" = 1 ]; then case "\$url" in *releases/download/cli-latest/*) exit 22 ;; esac; fi
if [ "\$head" = 1 ]; then
  printf "HTTP/2 302\r\nlocation: https://github.com/yuler/ear/releases/tag/\${MOCK_LATEST_TAG:-desktop-v$VER}\r\n\r\n"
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
# Mock ditto (absent on Linux CI): only `ditto -x -k <zip> <dir>`, backed by unzip.
cat > "$MOCK_BIN/ditto" <<EOS
#!/bin/sh
echo "\$*" >> "$TMP_ROOT/ditto.log"
[ "\$1" = "-x" ] && [ "\$2" = "-k" ] || exit 2
unzip -q "\$3" -d "\$4"
EOS
chmod +x "$MOCK_BIN/curl" "$MOCK_BIN/uname" "$MOCK_BIN/ditto"

# run_install <os> <arch> [args...]; sets $HOME_DIR (fresh unless REUSE_HOME=1), $OUT, $RC.
run_install() {
  local os="$1" arch="$2"; shift 2
  if [[ "${REUSE_HOME:-0}" != 1 ]]; then
    HOME_DIR="$TMP_ROOT/home-$RANDOM"
    mkdir -p "$HOME_DIR"
  fi
  : > "$TMP_ROOT/curl.log"
  RC=0
  OUT="$(HOME="$HOME_DIR" XDG_DATA_HOME="$HOME_DIR/.local/share" PATH="$MOCK_BIN:$PATH" MOCK_OS="$os" MOCK_ARCH="$arch" \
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
grep -q "releases/download/desktop-v$VER/checksums.txt" "$TMP_ROOT/curl.log" || fail "checksums downloaded"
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
grep -q "^-x -k .*Ear-$VER-macos-aarch64.zip" "$TMP_ROOT/ditto.log" || fail "macos zip extracted with ditto"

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

# 9. --cli-only: real file, mode 755, overwrites a link, no Desktop; downloads from cli-latest
run_install Linux x86_64
run_install Linux x86_64 --cli-only
[[ "$RC" -eq 0 ]] || fail "cli-only linux"
test -f "$HOME_DIR/.local/bin/ear" && test ! -L "$HOME_DIR/.local/bin/ear" && test -x "$HOME_DIR/.local/bin/ear" || fail "cli-only binary"
test ! -e "$HOME_DIR/.local/share/ear" || fail "cli-only installed desktop"
grep -q "releases/download/cli-latest/Ear-cli-linux-x86_64.tar.gz" "$TMP_ROOT/curl.log" || fail "cli asset url"
grep -q "not on your PATH" <<<"$OUT" || fail "cli-only PATH hint"
run_install Darwin arm64 --cli-only
[[ "$RC" -eq 0 ]] || fail "cli-only macos"
grep -q "releases/download/cli-latest/Ear-cli-macos-aarch64.tar.gz" "$TMP_ROOT/curl.log" || fail "cli macos asset url"
EAR_INSTALL_DIR="$TMP_ROOT/cli-dir" run_install Linux x86_64 --cli-only
test "$(stat -c %a "$TMP_ROOT/cli-dir/ear" 2>/dev/null || stat -f %Lp "$TMP_ROOT/cli-dir/ear")" = 755 || fail "cli-only mode"

# 9a. --cli-only before the first cli-v* release: cli-latest missing falls back to legacy v* CLI assets
for t in linux-x86_64 macos-aarch64; do
  cp "$ASSETS/Ear-cli-$t.tar.gz" "$ASSETS/Ear-cli-$VER-$t.tar.gz"
done
good_checksums
MOCK_NO_CLI_LATEST=1 MOCK_LATEST_TAG="v$VER" run_install Linux x86_64 --cli-only
[[ "$RC" -eq 0 ]] || fail "cli-only legacy fallback linux"
test -f "$HOME_DIR/.local/bin/ear" && test ! -L "$HOME_DIR/.local/bin/ear" || fail "cli-only legacy fallback binary"
grep -q "releases/download/v$VER/Ear-cli-$VER-linux-x86_64.tar.gz" "$TMP_ROOT/curl.log" || fail "cli legacy fallback asset url"
MOCK_NO_CLI_LATEST=1 MOCK_LATEST_TAG="v$VER" run_install Darwin arm64 --cli-only
[[ "$RC" -eq 0 ]] || fail "cli-only legacy fallback macos"
grep -q "releases/download/v$VER/Ear-cli-$VER-macos-aarch64.tar.gz" "$TMP_ROOT/curl.log" || fail "cli legacy fallback macos asset url"
# cli-latest missing and latest is already desktop-v*: no legacy CLI assets, must fail clearly
MOCK_NO_CLI_LATEST=1 run_install Linux x86_64 --cli-only
expect_fail "cli-latest missing without legacy" "cli-latest is not available yet"
rm -f "$ASSETS"/Ear-cli-$VER-*.tar.gz
good_checksums

# 9b. --cli-only checksum failure installs nothing
sed "s/^[0-9a-f]\{8\}/00000000/" "$TMP_ROOT/checksums.good" > "$ASSETS/checksums.txt"
run_install Linux x86_64 --cli-only
expect_fail "cli mismatch" "checksum mismatch"
test ! -e "$HOME_DIR/.local/bin/ear" || fail "cli mismatch installed"
cp "$TMP_ROOT/checksums.good" "$ASSETS/checksums.txt"

# 10. --uninstall (Linux): removes everything, keeps data; --purge removes data; idempotent
run_install Linux x86_64
DATA="$HOME_DIR/.local/share/dev.yuler.ear"
mkdir -p "$DATA" && touch "$DATA/library.db"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "uninstall linux"
test ! -e "$HOME_DIR/.local/share/ear/Ear" && test ! -e "$HOME_DIR/.local/share/applications/ear.desktop" \
  && test ! -e "$HOME_DIR/.local/bin/ear" && test ! -L "$HOME_DIR/.local/bin/ear" || fail "uninstall left files"
test -f "$DATA/library.db" || fail "uninstall removed data"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "uninstall rerun"
REUSE_HOME=1 run_install Linux x86_64 --uninstall --purge
[[ "$RC" -eq 0 ]] && test ! -e "$DATA" || fail "purge"
unset REUSE_HOME

# 10a. Legacy library ~/.local/share/ear/library is user data: kept by --uninstall and by --purge
run_install Linux x86_64
LEGACY="$HOME_DIR/.local/share/ear/library"
DATA="$HOME_DIR/.local/share/dev.yuler.ear"
mkdir -p "$LEGACY" "$DATA" && echo '{"videoId":"legacy-1"}' > "$LEGACY/legacy.json" && touch "$DATA/library.db"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "legacy uninstall"
test ! -e "$HOME_DIR/.local/share/ear/Ear" || fail "legacy uninstall left app"
grep -q "legacy-1" "$LEGACY/legacy.json" || fail "uninstall removed legacy library"
test -f "$DATA/library.db" || fail "uninstall removed data"
REUSE_HOME=1 run_install Linux x86_64 --uninstall --purge
[[ "$RC" -eq 0 ]] && test ! -e "$DATA" || fail "legacy purge data"
grep -q "legacy-1" "$LEGACY/legacy.json" || fail "purge removed legacy library"
unset REUSE_HOME

# 10a2. scripts/install-prod.sh layout on Linux: ~/.local/share/ear-app, dev.yuler.ear.desktop,
# ~/.local/bin/ear -> ear-app/ear and the ~/.local/bin/Ear wrapper. Unrelated files are kept.
run_install Linux x86_64 --uninstall
PROD_APP="$HOME_DIR/.local/share/ear-app"
LEGACY="$HOME_DIR/.local/share/ear/library"
mkdir -p "$PROD_APP" "$LEGACY" "$HOME_DIR/.local/bin" "$HOME_DIR/.local/share/applications"
touch "$PROD_APP/Ear" "$PROD_APP/ear" && echo legacy > "$LEGACY/legacy.json"
ln -sf "$PROD_APP/ear" "$HOME_DIR/.local/bin/ear"
printf '#!/usr/bin/env bash\nexec "%s/Ear" "$@"\n' "$PROD_APP" > "$HOME_DIR/.local/bin/Ear"
printf '[Desktop Entry]\nExec=%s/Ear\n' "$PROD_APP" > "$HOME_DIR/.local/share/applications/dev.yuler.ear.desktop"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "prod-layout uninstall"
test ! -e "$PROD_APP" || fail "prod-layout app left"
test ! -e "$HOME_DIR/.local/share/applications/dev.yuler.ear.desktop" || fail "prod-layout desktop left"
test ! -L "$HOME_DIR/.local/bin/ear" || fail "prod-layout cli link left"
test ! -e "$HOME_DIR/.local/bin/Ear" || fail "prod-layout wrapper left"
grep -q "legacy" "$LEGACY/legacy.json" || fail "prod-layout uninstall removed legacy library"
# Unrelated ~/.local/bin/Ear and dev.yuler.ear.desktop are left alone
printf '#!/bin/sh\necho other\n' > "$HOME_DIR/.local/bin/Ear"
printf '[Desktop Entry]\nExec=/opt/other/other\n' > "$HOME_DIR/.local/share/applications/dev.yuler.ear.desktop"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "prod-layout unrelated rerun"
test -f "$HOME_DIR/.local/bin/Ear" || fail "unrelated ~/.local/bin/Ear removed"
test -f "$HOME_DIR/.local/share/applications/dev.yuler.ear.desktop" || fail "unrelated dev.yuler.ear.desktop removed"
unset REUSE_HOME

# 10b. uninstall removes a --cli-only binary, on a fresh home with nothing installed too
run_install Linux x86_64 --cli-only
REUSE_HOME=1 run_install Linux x86_64 --uninstall
test ! -e "$HOME_DIR/.local/bin/ear" || fail "uninstall cli-only binary"
unset REUSE_HOME
run_install Linux x86_64 --uninstall
[[ "$RC" -eq 0 ]] || fail "uninstall on empty home"

# 10c. macOS uninstall: both app locations, data kept / purged
run_install Darwin arm64
MDATA="$HOME_DIR/Library/Application Support/dev.yuler.ear"
mkdir -p "$MDATA" "$HOME_DIR/Applications/Ear.app" "$TMP_ROOT/Applications/Ear.app" && touch "$MDATA/x"
REUSE_HOME=1 run_install Darwin arm64 --uninstall
test ! -e "$HOME_DIR/Applications/Ear.app" && test ! -e "$TMP_ROOT/Applications/Ear.app" && test ! -L "$HOME_DIR/.local/bin/ear" || fail "mac uninstall"
test -f "$MDATA/x" || fail "mac uninstall removed data"
REUSE_HOME=1 run_install Darwin arm64 --uninstall --purge
test ! -e "$MDATA" || fail "mac purge"
unset REUSE_HOME

# 11. Unrelated `ear` is left untouched
run_install Linux x86_64
mkdir -p "$HOME_DIR/.local/bin"
rm -f "$HOME_DIR/.local/bin/ear"; printf '#!/bin/sh\necho other\n' > "$HOME_DIR/.local/bin/ear"; chmod +x "$HOME_DIR/.local/bin/ear"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
test -f "$HOME_DIR/.local/bin/ear" || fail "unrelated file removed"
rm "$HOME_DIR/.local/bin/ear"; ln -s /bin/sh "$HOME_DIR/.local/bin/ear"
REUSE_HOME=1 run_install Linux x86_64 --uninstall
test -L "$HOME_DIR/.local/bin/ear" || fail "unrelated link removed"
unset REUSE_HOME

# 12. Flag conflicts
run_install Linux x86_64 --cli-only --desktop-only
expect_fail "cli+desktop" "cannot be combined"
run_install Linux x86_64 --cli-only --uninstall
expect_fail "cli+uninstall" "cannot be combined"
run_install Linux x86_64 --desktop-only --uninstall
expect_fail "desktop+uninstall" "cannot be combined"
run_install Linux x86_64 --purge
expect_fail "purge alone" "only works together with --uninstall"

echo "PASS: install-sh.test.sh"
