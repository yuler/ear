#!/usr/bin/env bash
# Resolve release scopes, [skip] gating, stale SHA, version/tag, and release mode.
# Writes key=value pairs to $GITHUB_OUTPUT (or stdout when unset).
set -euo pipefail

OUT="${GITHUB_OUTPUT:-/dev/stdout}"
EVENT_NAME="${EVENT_NAME:-push}"
FILTER_CLI="${FILTER_CLI:-false}"
FILTER_DESKTOP="${FILTER_DESKTOP:-false}"
FILTER_EXTENSION="${FILTER_EXTENSION:-false}"
FILTER_IOS="${FILTER_IOS:-false}"
INPUT_DESKTOP="${INPUT_DESKTOP:-false}"
INPUT_EXTENSION="${INPUT_EXTENSION:-false}"
INPUT_IOS="${INPUT_IOS:-false}"
FORCE_FULL_UPDATE="${FORCE_FULL_UPDATE:-false}"
OVERRIDE_TAG="${OVERRIDE_TAG:-}"
PUSH_BEFORE="${PUSH_BEFORE:-}"
PUSH_SHA="${PUSH_SHA:-}"
RELEASE_SHA="${RELEASE_SHA:-}"
MAIN_TIP="${MAIN_TIP:-}"
CLAIM_TAG="${CLAIM_TAG:-false}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NULL_SHA='0000000000000000000000000000000000000000'

emit_skip() {
  local reason="$1"
  echo "$reason"
  {
    echo "should_release=false"
    echo "run_desktop=false"
    echo "run_extension=false"
    echo "run_ios=false"
    echo "make_latest=false"
    echo "scopes="
    echo "release_mode=none"
  } >> "$OUT"
  exit 0
}

# Match .github/workflows/release.yml paths-filter globs (source of truth for push).
apply_filters_from_push_diff() {
  local before="$1" sha="$2" f
  if [ -z "$before" ] || [ "$before" = "$NULL_SHA" ]; then
    echo "::error::github.event.before is missing or null SHA; refusing fail-open full release" >&2
    exit 1
  fi
  if ! git cat-file -e "${before}^{commit}" 2>/dev/null; then
    echo "::error::github.event.before ${before} is not a known commit; refusing fail-open full release" >&2
    exit 1
  fi
  if ! git cat-file -e "${sha}^{commit}" 2>/dev/null; then
    echo "::error::Release SHA ${sha} is not a known commit" >&2
    exit 1
  fi

  FILTER_CLI=false
  FILTER_DESKTOP=false
  FILTER_EXTENSION=false
  FILTER_IOS=false

  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
      cli/*)
        FILTER_CLI=true
        ;;
      desktop/*|mise.toml|scripts/linux-launcher.sh|scripts/macos-launcher.sh|scripts/macos-sign-and-notarize.sh|scripts/release-manifest.sh|scripts/release-mode.sh|scripts/release-baseline.sh)
        FILTER_DESKTOP=true
        ;;
      extension/*)
        FILTER_EXTENSION=true
        ;;
      ios/*|scripts/ios-lib.sh|scripts/ios-xcodegen.sh|scripts/resolve-version.sh|.github/certs/AppleWWDRCAG3.cer|.github/workflows/ios-testflight.yml)
        FILTER_IOS=true
        ;;
    esac
  done < <(git diff --name-only "$before" "$sha")
}

next_patch_version() {
  local latest major minor patch
  latest=$(git for-each-ref --sort=-version:refname --count=1 --format='%(refname:short)' 'refs/tags/v*')
  if [ -z "$latest" ]; then
    printf '%s\n' "0.0.1"
    return
  fi
  latest="${latest#v}"
  major=$(echo "$latest" | cut -d. -f1)
  minor=$(echo "$latest" | cut -d. -f2)
  patch=$(echo "$latest" | cut -d. -f3 | cut -d- -f1)
  printf '%s\n' "${major:-0}.${minor:-0}.$((patch + 1))"
}

bump_patch() {
  local v="$1" major minor patch
  major=$(echo "$v" | cut -d. -f1)
  minor=$(echo "$v" | cut -d. -f2)
  patch=$(echo "$v" | cut -d. -f3 | cut -d- -f1)
  printf '%s\n' "${major}.${minor}.$((patch + 1))"
}

tag_points_at_sha() {
  local tag="$1" sha="$2" tip
  tip=$(git rev-list -n 1 "$tag" 2>/dev/null || true)
  [ -n "$tip" ] && [ "$tip" = "$sha" ]
}

claim_tag() {
  local subject="$1" remote_sha
  if [ -n "$OVERRIDE_TAG" ]; then
    if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && ! tag_points_at_sha "$TAG" "$RELEASE_SHA"; then
      echo "::error::Override tag $TAG already exists on another commit" >&2
      exit 1
    fi
    if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
      git tag -a "$TAG" -m "$subject"
      git push origin "$TAG"
    fi
    echo "Claimed override tag $TAG for $RELEASE_SHA"
    return 0
  fi

  while true; do
    if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
      if tag_points_at_sha "$TAG" "$RELEASE_SHA"; then
        echo "Tag $TAG already points at $RELEASE_SHA"
        return 0
      fi
      VERSION=$(bump_patch "$VERSION")
      TAG="v$VERSION"
      continue
    fi

    remote_sha=$(git ls-remote --tags origin "refs/tags/$TAG" 2>/dev/null | awk '{print $1; exit}' || true)
    if [ -n "$remote_sha" ]; then
      git fetch origin "refs/tags/$TAG:refs/tags/$TAG" --force 2>/dev/null || true
      if tag_points_at_sha "$TAG" "$RELEASE_SHA"; then
        echo "Tag $TAG already points at $RELEASE_SHA on origin"
        return 0
      fi
      VERSION=$(bump_patch "$VERSION")
      TAG="v$VERSION"
      continue
    fi

    git tag -a "$TAG" -m "$subject"
    if git push origin "$TAG"; then
      echo "Claimed tag $TAG for $RELEASE_SHA"
      return 0
    fi
    git tag -d "$TAG" >/dev/null 2>&1 || true
    git fetch origin --tags --force >/dev/null 2>&1 || true
    VERSION=$(bump_patch "$VERSION")
    TAG="v$VERSION"
  done
}

COMMIT_MSG=$(git log -1 --format="%s%n%b" 2>/dev/null || true)
if [ "$EVENT_NAME" = "push" ] && printf '%s\n' "$COMMIT_MSG" | grep -iqE '\[skip([[:space:]]+release)?\]'; then
  emit_skip "Skipping release due to [skip] / [skip release] marker in commit message."
fi

if [ -z "$RELEASE_SHA" ]; then
  RELEASE_SHA=$(git rev-parse HEAD)
fi
if [ -z "$MAIN_TIP" ] && git rev-parse -q --verify origin/main >/dev/null 2>&1; then
  MAIN_TIP=$(git rev-parse origin/main)
fi

if [ "$EVENT_NAME" = "push" ] && [ -n "$PUSH_BEFORE" ]; then
  apply_filters_from_push_diff "$PUSH_BEFORE" "${PUSH_SHA:-$RELEASE_SHA}"
fi

RUN_DESKTOP=false
RUN_EXTENSION=false
RUN_IOS=false
SCOPE_LIST=()

if [ "$EVENT_NAME" = "workflow_dispatch" ]; then
  if [ "$INPUT_DESKTOP" = "true" ]; then
    RUN_DESKTOP=true
    RUN_EXTENSION=true
    SCOPE_LIST+=("cli" "desktop" "extension")
  elif [ "$INPUT_EXTENSION" = "true" ]; then
    RUN_EXTENSION=true
    SCOPE_LIST+=("extension")
  fi
  if [ "$INPUT_IOS" = "true" ]; then
    RUN_IOS=true
    SCOPE_LIST+=("ios")
  fi
else
  if [ "$FILTER_CLI" = "true" ]; then
    RUN_DESKTOP=true
    SCOPE_LIST+=("cli")
  fi
  if [ "$FILTER_DESKTOP" = "true" ] || [ "$FILTER_CLI" = "true" ]; then
    RUN_DESKTOP=true
    SCOPE_LIST+=("desktop")
  fi
  if [ "$FILTER_EXTENSION" = "true" ]; then
    RUN_EXTENSION=true
    SCOPE_LIST+=("extension")
  elif [ "$RUN_DESKTOP" = "true" ]; then
    # Keep GitHub `latest` complete with extension bundles (~10s build).
    RUN_EXTENSION=true
  fi
  if [ "$FILTER_IOS" = "true" ]; then
    RUN_IOS=true
    SCOPE_LIST+=("ios")
  fi
fi

if [ "$RUN_DESKTOP" != "true" ] && [ "$RUN_EXTENSION" != "true" ] && [ "$RUN_IOS" != "true" ]; then
  emit_skip "No releasable scopes changed; skipping release."
fi

# Stale re-run: never rebuild Desktop/extension or take latest for an old SHA.
STALE=false
if [ -n "$MAIN_TIP" ] && [ "$RELEASE_SHA" != "$MAIN_TIP" ]; then
  STALE=true
fi

if [ "$STALE" = true ]; then
  echo "Stale release SHA $RELEASE_SHA (main tip $MAIN_TIP); skipping desktop/extension and make_latest."
  RUN_DESKTOP=false
  RUN_EXTENSION=false
  MAKE_LATEST=false
  SCOPE_LIST=()
  if [ "$RUN_IOS" = true ]; then
    # Re-evaluate ios from original intent: FILTER/INPUT already set RUN_IOS.
    SCOPE_LIST+=("ios")
  else
    emit_skip "Stale SHA with no iOS scope; nothing to publish."
  fi
fi

SCOPES=""
for s in "${SCOPE_LIST[@]}"; do
  SCOPES="${SCOPES:+${SCOPES}, }${s}"
done

if [ "$STALE" != true ]; then
  MAKE_LATEST="$RUN_DESKTOP"
else
  MAKE_LATEST=false
fi

if [ "$RUN_DESKTOP" = "true" ]; then
  RELEASE_BASELINE=$(bash "$SCRIPT_DIR/release-baseline.sh")
  RELEASE_MODE=$(bash "$SCRIPT_DIR/release-mode.sh" "$RELEASE_BASELINE" HEAD "$FORCE_FULL_UPDATE")
else
  RELEASE_MODE="none"
fi

if [ -n "$OVERRIDE_TAG" ]; then
  if [[ ! "$OVERRIDE_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$ ]]; then
    echo "::error::Invalid override tag format: $OVERRIDE_TAG" >&2
    exit 1
  fi
  TAG="$OVERRIDE_TAG"
  VERSION="${TAG#v}"
else
  VERSION=$(next_patch_version)
  TAG="v$VERSION"
fi

BUILD=$(git rev-list --count "$RELEASE_SHA" 2>/dev/null || git rev-list --count HEAD 2>/dev/null || echo 1)
COMMIT_SUBJECT=$(git log -1 --format="%s" "$RELEASE_SHA" 2>/dev/null || git log -1 --format="%s" 2>/dev/null || echo "Release $TAG")

if [ "$CLAIM_TAG" = "true" ]; then
  git config user.name "github-actions[bot]"
  git config user.email "github-actions[bot]@users.noreply.github.com"
  claim_tag "$COMMIT_SUBJECT"
fi

echo "Release plan: tag=$TAG scopes=[$SCOPES] desktop=$RUN_DESKTOP extension=$RUN_EXTENSION ios=$RUN_IOS make_latest=$MAKE_LATEST mode=$RELEASE_MODE stale=$STALE"

{
  echo "should_release=true"
  echo "run_desktop=$RUN_DESKTOP"
  echo "run_extension=$RUN_EXTENSION"
  echo "run_ios=$RUN_IOS"
  echo "make_latest=$MAKE_LATEST"
  echo "scopes=$SCOPES"
  echo "release_mode=$RELEASE_MODE"
  echo "tag=$TAG"
  echo "version=$VERSION"
  echo "build=$BUILD"
  echo "release_title=$TAG"
  echo "changelog=$TAG — $COMMIT_SUBJECT"
} >> "$OUT"
