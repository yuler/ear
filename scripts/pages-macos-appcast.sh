#!/usr/bin/env bash
# Copies appcast.xml from the newest published (non-draft, non-prerelease)
# GitHub Release whose tag is macos-vX.Y.Z into <out-dir>/appcast.xml.
# Gracefully skips (exits 0) if no matching release or appcast.xml asset exists yet.
# Called by .github/workflows/web-deploy.yml.
# Usage: pages-macos-appcast.sh [out-dir]   (default: web/public/releases/macos)
# Env: REPO (default: yuler/ear); needs gh (GH_TOKEN) and jq.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/web/public/releases/macos}
REPO=${REPO:-yuler/ear}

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
  echo "macos: no published macos-vX.Y.Z release found in $REPO; skipping appcast.xml" >&2
  exit 0
fi

has_asset=$(jq -r --arg tag "$tag" '
  map(select(.tag_name == $tag))
  | first
  | (.assets // [])
  | any(.name == "appcast.xml")
' <<<"$releases")

if [[ $has_asset != "true" ]]; then
  echo "macos: $tag has no appcast.xml asset; skipping" >&2
  exit 0
fi

mkdir -p "$OUT"
gh release download "$tag" --repo "$REPO" --pattern appcast.xml \
  --output "$OUT/appcast.xml" --clobber
echo "macos: $tag -> $OUT/appcast.xml" >&2
