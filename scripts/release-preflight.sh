#!/usr/bin/env bash
# Shared preflight guard for per-product prefixed-tag release workflows.
#
# Usage:
#   bash scripts/release-preflight.sh <desktop|cli|extension|macos|ios> [tag_override]
#
# Checks:
#   1. Tag matches `<product>-vX.Y.Z` (optional prerelease suffix).
#   2. Tag commit is reachable from `origin/main`.
#   3. Tag version is strictly greater than the highest previous same-prefix tag.
#
# Outputs (printed and written to $GITHUB_OUTPUT if set):
#   tag, version, build, prev_tag, commit
set -euo pipefail

PRODUCT="${1:?Usage: release-preflight.sh <desktop|cli|extension|macos|ios> [tag_override]}"
INPUT_TAG="${2:-}"

case "$PRODUCT" in
  desktop|cli|extension|macos|ios) ;;
  *)
    echo "::error::Unsupported product: $PRODUCT (expected desktop|cli|extension|macos|ios)" >&2
    exit 1
    ;;
esac

PREFIX="${PRODUCT}-v"
TAG=""
if [ -n "$INPUT_TAG" ]; then
  TAG="$INPUT_TAG"
elif [ "${REF_TYPE:-}" = "tag" ] && [ -n "${REF_NAME:-}" ]; then
  TAG="$REF_NAME"
else
  TAG="$(git describe --tags --exact-match --match "${PREFIX}*" HEAD 2>/dev/null || true)"
fi

SEMVER_RE="^${PREFIX}([0-9]+)\.([0-9]+)\.([0-9]+)(-([0-9A-Za-z.-]+))?$"
if [[ ! "$TAG" =~ $SEMVER_RE ]]; then
  echo "::error::Expected tag matching ${PREFIX}X.Y.Z (got '${TAG}'). Pass the tag input when triggering manually." >&2
  exit 1
fi

MAJOR="${BASH_REMATCH[1]}"
MINOR="${BASH_REMATCH[2]}"
PATCH="${BASH_REMATCH[3]}"
VERSION="${TAG#"$PREFIX"}"
BUILD=$(( 10#$MAJOR * 10000 + 10#$MINOR * 100 + 10#$PATCH ))
[ "$BUILD" -lt 1 ] && BUILD=1

if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
  COMMIT="$(git rev-list -n 1 "refs/tags/${TAG}")"
else
  COMMIT="$(git rev-parse HEAD)"
fi

MAIN_REF="${RELEASE_MAIN_REF:-origin/main}"
if ! git rev-parse -q --verify "$MAIN_REF" >/dev/null 2>&1; then
  echo "::error::Cannot resolve ${MAIN_REF}; ensure origin/main is fetched." >&2
  exit 1
fi
if ! git merge-base --is-ancestor "$COMMIT" "$MAIN_REF"; then
  echo "::error::Tag ${TAG} (${COMMIT}) is not reachable from ${MAIN_REF}." >&2
  exit 1
fi

# Find highest previous same-prefix semver tag (excluding $TAG itself).
PREV_TAG=""
while IFS= read -r candidate; do
  [ -z "$candidate" ] && continue
  [ "$candidate" = "$TAG" ] && continue
  if [[ "$candidate" =~ $SEMVER_RE ]]; then
    PREV_TAG="$candidate"
    break
  fi
done < <(git tag --list "${PREFIX}*" --sort=-v:refname)

semver_gt() {
  local a="$1" b="$2"
  local amj amn apt bmj bmn bpt
  IFS=. read -r amj amn apt <<< "${a%%-*}"
  IFS=. read -r bmj bmn bpt <<< "${b%%-*}"
  if [ "$((10#$amj))" -ne "$((10#$bmj))" ]; then
    [ "$((10#$amj))" -gt "$((10#$bmj))" ]
    return
  fi
  if [ "$((10#$amn))" -ne "$((10#$bmn))" ]; then
    [ "$((10#$amn))" -gt "$((10#$bmn))" ]
    return
  fi
  if [ "$((10#$apt))" -ne "$((10#$bpt))" ]; then
    [ "$((10#$apt))" -gt "$((10#$bpt))" ]
    return
  fi
  # Same major.minor.patch: stable > prerelease; otherwise reject equal/lower.
  if [[ "$a" != *-* && "$b" == *-* ]]; then
    return 0
  fi
  return 1
}

if [ -n "$PREV_TAG" ]; then
  PREV_VERSION="${PREV_TAG#"$PREFIX"}"
  if ! semver_gt "$VERSION" "$PREV_VERSION"; then
    echo "::error::Tag ${TAG} (${VERSION}) must be strictly greater than previous tag ${PREV_TAG} (${PREV_VERSION})." >&2
    exit 1
  fi
fi

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "tag=$TAG"
    echo "version=$VERSION"
    echo "build=$BUILD"
    echo "prev_tag=$PREV_TAG"
    echo "commit=$COMMIT"
  } >> "$GITHUB_OUTPUT"
fi

echo "Preflight OK: product=${PRODUCT} tag=${TAG} version=${VERSION} build=${BUILD} prev_tag=${PREV_TAG:-<none>} commit=${COMMIT:0:12}"
