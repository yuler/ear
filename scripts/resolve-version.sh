#!/usr/bin/env bash
# Resolve the canonical Ear Desktop semver version.
# Priority:
#   1. EAR_VERSION environment variable (explicit CI/build override)
#   2. Highest desktop-vX.Y.Z Git tag in the repository (fallback: legacy vX.Y.Z)
#   3. Fallback "0.0.0"

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SEMVER_REGEX='^([0-9]+)\.([0-9]+)\.([0-9]+)(-([0-9A-Za-z.-]+))?$'

clean_version() {
  local raw="$1"
  raw="${raw#desktop-v}"
  raw="${raw#cli-v}"
  raw="${raw#extension-v}"
  raw="${raw#macos-v}"
  raw="${raw#ios-v}"
  raw="${raw#v}"
  printf '%s' "$raw" | tr -d '[:space:]'
}

if [[ -n "${EAR_VERSION:-}" ]]; then
  candidate="$(clean_version "$EAR_VERSION")"
  if [[ ! "$candidate" =~ $SEMVER_REGEX ]]; then
    echo "Invalid EAR_VERSION: ${EAR_VERSION} (expected X.Y.Z or X.Y.Z-prerelease)" >&2
    exit 1
  fi
  printf '%s\n' "$candidate"
  exit 0
fi

if command -v git >/dev/null 2>&1 && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  tag="$(git -C "$ROOT" tag --list 'desktop-v*' --sort=-v:refname 2>/dev/null | grep -E '^desktop-v[0-9]+\.[0-9]+\.[0-9]+$' | head -n 1 || true)"
  if [[ -n "$tag" ]]; then
    printf '%s\n' "${tag#desktop-v}"
    exit 0
  fi
  tag="$(git -C "$ROOT" tag --list 'v*' --sort=-v:refname 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -n 1 || true)"
  if [[ -n "$tag" ]]; then
    printf '%s\n' "${tag#v}"
    exit 0
  fi
fi

printf '0.0.0\n'
