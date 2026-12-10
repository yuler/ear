#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="$ROOT/extension/dist/chrome"
EAR_BIN="$ROOT/cli/target/debug/ear"
EXT_ID="${EAR_CHROME_EXTENSION_ID:-lffjnhinhgajghpabghgnjckiepbmgkn}"
PROFILE_DIR="${EAR_EXTENSION_DEV_PROFILE:-${TMPDIR:-/tmp}/ear-extension-dev}"
START_URL="${1:-https://www.youtube.com/}"

if [[ ! -d "$EXT_DIR" ]]; then
  echo "Extension dist missing at $EXT_DIR. Run 'mise run extension:build' first." >&2
  exit 1
fi

if [[ ! -x "$EAR_BIN" ]]; then
  echo "Debug CLI binary missing at $EAR_BIN. Run 'mise run cli:dev' first." >&2
  exit 1
fi

find_chrome() {
  if [[ -n "${CHROME_BIN:-}" && -x "${CHROME_BIN}" ]]; then
    echo "$CHROME_BIN"
    return
  fi
  for bin in google-chrome-stable google-chrome chromium chromium-browser; do
    if command -v "$bin" >/dev/null 2>&1; then
      command -v "$bin"
      return
    fi
  done
  if [[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]]; then
    echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    return
  fi
  return 1
}

CHROME="$(find_chrome || true)"
if [[ -z "$CHROME" ]]; then
  echo "No Chrome/Chromium binary found. Set CHROME_BIN=/path/to/chrome." >&2
  exit 1
fi

# Register Native Messaging Host inside the isolated dev profile so it binds
# directly to this repo's cli/target/debug/ear without touching your daily Chrome.
HOST_DIR="$PROFILE_DIR/NativeMessagingHosts"
WRAPPER="$PROFILE_DIR/ear-native-host.sh"
mkdir -p "$HOST_DIR"

cat >"$WRAPPER" <<EOF
#!/bin/sh
exec '$EAR_BIN' native-host "\$@"
EOF
chmod +x "$WRAPPER"

cat >"$HOST_DIR/dev.yuler.ear.json" <<EOF
{
  "name": "dev.yuler.ear",
  "description": "Ear CLI native messaging host (dev)",
  "path": "$WRAPPER",
  "type": "stdio",
  "allowed_origins": [
    "chrome-extension://$EXT_ID/"
  ]
}
EOF

echo "Launching Chrome with unpacked Ear extension:"
echo "  Extension : $EXT_DIR"
echo "  CLI       : $EAR_BIN"
echo "  Profile   : $PROFILE_DIR"
exec "$CHROME" \
  --user-data-dir="$PROFILE_DIR" \
  --load-extension="$EXT_DIR" \
  --no-first-run \
  --no-default-browser-check \
  "$START_URL"
