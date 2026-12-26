#!/usr/bin/env bash
# Publishes the newest macos-vX.Y.Z GitHub Release onto the Pages artifact:
# copies appcast.xml, writes version.json, and stamps the landing page
# macOS Native version + download URL.
# Fails if no matching published release, appcast.xml, or Ear-macos-arm64.zip exists.
# Called by .github/workflows/web-deploy.yml.
# Usage: pages-macos-appcast.sh [out-dir] [website-public-dir]
#   defaults: website/public/releases/macos  and  website/public
# Env: REPO (default: yuler/ear); needs gh (GH_TOKEN), jq, and python3.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/website/public/releases/macos}
PUBLIC=${2:-}
REPO=${REPO:-yuler/ear}

if [[ -z $PUBLIC ]]; then
  if [[ $OUT == */releases/macos ]]; then
    PUBLIC=$(dirname "$(dirname "$OUT")")
  else
    PUBLIC=$ROOT/website/public
  fi
fi

releases=$(gh api --paginate "repos/$REPO/releases?per_page=100" | jq -s 'add // []')

tag=$(jq -r '
  map(
    select(.draft | not)
    | select(.prerelease | not)
    | select(.tag_name | test("^macos-v[0-9]+\\.[0-9]+\\.[0-9]+$"))
  )
  | sort_by(.published_at)
  | last
  | .tag_name // empty
' <<<"$releases")

if [[ -z $tag ]]; then
  echo "macos: no published macos-vX.Y.Z release found in $REPO" >&2
  exit 1
fi

asset_present() {
  local name=$1
  jq -r --arg tag "$tag" --arg name "$name" '
    map(select(.tag_name == $tag))
    | first
    | (.assets // [])
    | any(.name == $name)
  ' <<<"$releases"
}

if [[ $(asset_present appcast.xml) != "true" ]]; then
  echo "macos: $tag has no appcast.xml asset" >&2
  exit 1
fi

if [[ $(asset_present Ear-macos-arm64.zip) != "true" ]]; then
  echo "macos: $tag has no Ear-macos-arm64.zip asset" >&2
  exit 1
fi

version="v${tag#macos-v}"
url="https://github.com/${REPO}/releases/download/${tag}/Ear-macos-arm64.zip"

mkdir -p "$OUT"
gh release download "$tag" --repo "$REPO" --pattern appcast.xml \
  --output "$OUT/appcast.xml" --clobber
jq -n --arg tag "$tag" --arg version "$version" --arg url "$url" \
  '{tag:$tag, version:$version, url:$url}' > "$OUT/version.json"

html="$PUBLIC/index.html"
if [[ -f $html ]]; then
  VERSION="$version" URL="$url" python3 - "$html" <<'PY'
import os, pathlib, re, sys

path = pathlib.Path(sys.argv[1])
version = os.environ["VERSION"]
url = os.environ["URL"]
text = path.read_text()
text = re.sub(
    r"https://github.com/[^\"']+/releases/download/macos-v[0-9]+\.[0-9]+\.[0-9]+/Ear-macos-arm64\.zip",
    url,
    text,
)
text = re.sub(r"macOS Native · v[0-9]+\.[0-9]+\.[0-9]+", f"macOS Native · {version}", text)
text = re.sub(
    r'(id="dl-mac-native-meta">)v[0-9]+\.[0-9]+\.[0-9]+',
    rf"\1{version}",
    text,
)
path.write_text(text)
PY
fi

echo "macos: $tag -> $OUT/appcast.xml $OUT/version.json" >&2
