#!/usr/bin/env bash
# Compute, confirm, create, and push the next per-product release tag.
#
# Usage:
#   scripts/release.sh <desktop|cli|extension|macos|ios> <patch|minor|major>
set -euo pipefail

usage() {
  echo "Usage: $0 <desktop|cli|extension|macos|ios> <patch|minor|major>" >&2
  exit 1
}

PRODUCT="${1:-}"
BUMP="${2:-}"

case "$PRODUCT" in
  desktop|cli|extension|macos|ios) ;;
  *) usage ;;
esac

case "$BUMP" in
  patch|minor|major) ;;
  *) usage ;;
esac

PREFIX="${PRODUCT}-v"

if [ "${EAR_RELEASE_NO_FETCH:-0}" != "1" ]; then
  git fetch origin main --tags --force
fi

HEAD_SHA="$(git rev-parse HEAD)"
MAIN_REF="${RELEASE_MAIN_REF:-origin/main}"
if ! git merge-base --is-ancestor "$HEAD_SHA" "$MAIN_REF"; then
  echo "Error: HEAD (${HEAD_SHA:0:12}) is not reachable from ${MAIN_REF}." >&2
  echo "Merge your PR into main and check out a commit on ${MAIN_REF} before tagging." >&2
  exit 1
fi

LATEST_TAG=""
SEMVER_RE="^${PREFIX}([0-9]+)\.([0-9]+)\.([0-9]+)$"
while IFS= read -r candidate; do
  [ -z "$candidate" ] && continue
  if [[ "$candidate" =~ $SEMVER_RE ]]; then
    LATEST_TAG="$candidate"
    break
  fi
done < <(git tag --list "${PREFIX}*" --sort=-v:refname)

if [ -n "$LATEST_TAG" ]; then
  [[ "$LATEST_TAG" =~ $SEMVER_RE ]]
  MAJOR="${BASH_REMATCH[1]}"
  MINOR="${BASH_REMATCH[2]}"
  PATCH="${BASH_REMATCH[3]}"
else
  MAJOR=0
  MINOR=0
  PATCH=0
fi

case "$BUMP" in
  major) MAJOR=$((10#$MAJOR + 1)); MINOR=0; PATCH=0 ;;
  minor) MINOR=$((10#$MINOR + 1)); PATCH=0 ;;
  patch) PATCH=$((10#$PATCH + 1)) ;;
esac

NEXT_TAG="${PREFIX}${MAJOR}.${MINOR}.${PATCH}"
SUBJECT="$(git log -1 --format='%s' "$HEAD_SHA")"

echo "Product:  ${PRODUCT}"
echo "Previous: ${LATEST_TAG:-<none>}"
echo "Next tag: ${NEXT_TAG}"
echo "Commit:   ${HEAD_SHA:0:12} — ${SUBJECT}"

if [ "${EAR_RELEASE_YES:-0}" != "1" ]; then
  printf 'Create and push annotated tag %s? [y/N] ' "$NEXT_TAG"
  read -r reply
  case "$reply" in
    y|Y|yes|YES) ;;
    *)
      echo "Aborted."
      exit 1
      ;;
  esac
fi

git tag -a "$NEXT_TAG" -m "Release ${NEXT_TAG}" "$HEAD_SHA"
if [ "${EAR_RELEASE_NO_PUSH:-0}" != "1" ]; then
  git push origin "$NEXT_TAG"
fi
echo "Tagged and pushed ${NEXT_TAG}."
