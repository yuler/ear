#!/usr/bin/env bash
# Resolve the commit SHA of the last published Desktop+CLI release (`releases/latest`).
# Non-desktop releases (e.g. iOS-only or extension-only) set make_latest=false, so
# `releases/latest` is always the shipped Desktop baseline for OTA vs full mode.
set -euo pipefail
repo=${GITHUB_REPOSITORY:?Expected GITHUB_REPOSITORY}
if ! tag=$(gh api "repos/$repo/releases/latest" --jq '.tag_name // empty'); then
  echo "::warning::Cannot resolve latest GitHub release; requiring a full update" >&2
  exit 0
fi
if [ -z "$tag" ]; then
  exit 0
fi
if ! baseline=$(git rev-list -n 1 "$tag" 2>/dev/null); then
  echo "::warning::Cannot resolve commit for release tag $tag; requiring a full update" >&2
  exit 0
fi
printf '%s\n' "$baseline"
