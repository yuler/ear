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

copy_site() {
  local dest="$1"
  mkdir -p "$dest"
  cp "$root/website/public/index.html" "$dest/index.html"
}

# Case 1: picks newest published macos-vX.Y.Z, ignoring drafts, prereleases, and other tags.
# Also writes version.json and stamps the landing page version + download URL.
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
    "assets": [{ "name": "Ear-macos-arm64.zip" }, { "name": "appcast.xml" }]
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
    "assets": [{ "name": "Ear-macos-arm64.zip" }, { "name": "appcast.xml" }]
  },
  {
    "tag_name": "macos-v0.4.0",
    "draft": false,
    "prerelease": true,
    "published_at": "2026-04-08T00:00:00Z",
    "assets": [{ "name": "Ear-macos-arm64.zip" }, { "name": "appcast.xml" }]
  }
]
JSON

out1="$tmp/out1"
site1="$tmp/site1"
copy_site "$site1"
MOCK_RELEASES_JSON="$tmp/releases.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out1" "$site1"
expected='<rss version="2.0" data-repo="test/ear" data-tag="macos-v0.2.0"/>'
actual=$(cat "$out1/appcast.xml")
[ "$actual" = "$expected" ] || { echo "Expected $expected, got $actual" >&2; exit 1; }

jq -e '
  .tag == "macos-v0.2.0"
  and .version == "v0.2.0"
  and .url == "https://github.com/test/ear/releases/download/macos-v0.2.0/Ear-macos-arm64.zip"
' "$out1/version.json" >/dev/null

grep -q 'macOS Native · v0.2.0' "$site1/index.html"
grep -q 'v0.2.0 · Apple Silicon' "$site1/index.html"
grep -q 'releases/download/macos-v0.2.0/Ear-macos-arm64.zip' "$site1/index.html"
if grep -q 'macos-v0.0.1' "$site1/index.html"; then
  echo "stamped index.html still contains macos-v0.0.1" >&2
  exit 1
fi
if grep -q 'v0.0.1' "$site1/index.html"; then
  echo "stamped index.html still contains v0.0.1" >&2
  exit 1
fi

# Case 2: no published macos-v* release -> fail the Pages build.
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
    "assets": [{ "name": "Ear-macos-arm64.zip" }, { "name": "appcast.xml" }]
  }
]
JSON

out2="$tmp/out2"
site2="$tmp/site2"
copy_site "$site2"
if MOCK_RELEASES_JSON="$tmp/empty.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out2" "$site2" 2>/dev/null; then
  echo "expected missing macos release to fail" >&2
  exit 1
fi
test ! -e "$out2/appcast.xml"
test ! -e "$out2/version.json"
grep -q 'macos-v0.0.1' "$site2/index.html"

# Case 3: published macos-v* release without appcast.xml asset -> fail.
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
site3="$tmp/site3"
copy_site "$site3"
if MOCK_RELEASES_JSON="$tmp/no-asset.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out3" "$site3" 2>/dev/null; then
  echo "expected missing appcast.xml to fail" >&2
  exit 1
fi
test ! -e "$out3/appcast.xml"
test ! -e "$out3/version.json"

# Case 4: published macos-v* release without the macOS zip -> fail.
cat > "$tmp/no-zip.json" <<'JSON'
[
  {
    "tag_name": "macos-v0.1.0",
    "draft": false,
    "prerelease": false,
    "published_at": "2026-04-01T00:00:00Z",
    "assets": [{ "name": "appcast.xml" }]
  }
]
JSON

out4="$tmp/out4"
site4="$tmp/site4"
copy_site "$site4"
if MOCK_RELEASES_JSON="$tmp/no-zip.json" REPO="test/ear" \
  bash "$root/scripts/pages-macos-appcast.sh" "$out4" "$site4" 2>/dev/null; then
  echo "expected missing Ear-macos-arm64.zip to fail" >&2
  exit 1
fi
test ! -e "$out4/version.json"

printf 'pages-macos-appcast.sh regressions passed (4 cases).\n'
