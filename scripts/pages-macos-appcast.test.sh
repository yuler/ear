#!/usr/bin/env bash
# Hermetic regressions for scripts/pages-macos-appcast.sh (no network or GitHub calls).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  api)
    cat "$MOCK_RELEASES_JSON"
    ;;
  release)
    shift
    [ "${1:-}" = "download" ] || exit 1
    tag="$2"
    shift 2
    out=""
    repo=""
    pattern=""
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --repo) repo="$2"; shift 2 ;;
        --pattern) pattern="$2"; shift 2 ;;
        --output) out="$2"; shift 2 ;;
        --clobber) shift ;;
        *) shift ;;
      esac
    done
    [ "$pattern" = "appcast.xml" ] || { echo "unexpected pattern: $pattern" >&2; exit 1; }
    printf '<rss version="2.0" data-repo="%s" data-tag="%s"/>\n' "$repo" "$tag" > "$out"
    ;;
  *)
    echo "unexpected gh subcommand: $*" >&2
    exit 1
    ;;
esac
MOCK
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

# Case 1: picks newest published macos-vX.Y.Z, ignoring drafts, prereleases, and other tags.
cat > "$tmp/releases.json" <<'JSON'
[
  {
    "tag_name": "desktop-v9.9.9",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-10T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-appcast",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-09T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-v0.1.0",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-01T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-v0.2.0",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-05T00:00:00Z",
    "assets": [{ "name": "Ear-macos-arm64.zip" }, { "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-v0.3.0",
    "draft": true,
    "prerelease": false,
    "published_at": "2026-04-08T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-v0.4.0",
    "draft": false,
    "prerelease": true,
    "published_at": "2026-04-08T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  }
]
JSON

out1="$tmp/out1"
MOCK_RELEASES_JSON="$tmp/releases.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out1" 2>/dev/null
expected='<rss version="2.0" data-repo="test/ear" data-tag="macos-v0.2.0"/>'
actual=$(cat "$out1/appcast.xml")
[ "$actual" = "$expected" ] || { echo "Expected $expected, got $actual" >&2; exit 1; }

# Case 2: no published macos-v* release -> skips gracefully with exit 0.
cat > "$tmp/empty.json" <<'JSON'
[
  {
    "tag_name": "desktop-v1.0.0",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-01T00:00:00Z",
    "assets": []
  },
  {
    "tag_name": "macos-v0.1.0",
    "draft": true,
    "prerelease": false,
    "published_at": "2026-04-02T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  }
]
JSON

out2="$tmp/out2"
MOCK_RELEASES_JSON="$tmp/empty.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out2" 2>/dev/null
test ! -e "$out2/appcast.xml"

# Case 3: published macos-v* release without appcast.xml asset -> skips gracefully with exit 0.
cat > "$tmp/no-asset.json" <<'JSON'
[
  {
    "tag_name": "macos-v0.1.0",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-01T00:00:00Z",
    "assets": [{ "name": "Ear-macos-arm64.zip" }]
  }
]
JSON

out3="$tmp/out3"
MOCK_RELEASES_JSON="$tmp/no-asset.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out3" 2>/dev/null
test ! -e "$out3/appcast.xml"

printf 'pages-macos-appcast.sh regressions passed (3 cases).\n'
