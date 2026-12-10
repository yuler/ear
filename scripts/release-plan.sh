#!/usr/bin/env bash
# Resolve release scopes, [skip] gating, version/tag, and release mode.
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
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

COMMIT_MSG=$(git log -1 --format="%s%n%b" 2>/dev/null || true)
if [ "$EVENT_NAME" = "push" ] && printf '%s\n' "$COMMIT_MSG" | grep -iqE '\[skip([[:space:]]+release)?\]'; then
  emit_skip "Skipping release due to [skip] / [skip release] marker in commit message."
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

SCOPES=""
for s in "${SCOPE_LIST[@]}"; do
  SCOPES="${SCOPES:+${SCOPES}, }${s}"
done
MAKE_LATEST="$RUN_DESKTOP"

if [ "$RUN_DESKTOP" = "true" ]; then
  RELEASE_BASELINE=$(bash "$SCRIPT_DIR/release-baseline.sh")
  RELEASE_MODE=$(bash "$SCRIPT_DIR/release-mode.sh" "$RELEASE_BASELINE" HEAD "$FORCE_FULL_UPDATE")
else
  RELEASE_MODE="none"
fi

LATEST_TAG=$(git for-each-ref --sort=-version:refname --count=1 --format='%(refname:short)' 'refs/tags/v*')
if [ -n "$OVERRIDE_TAG" ]; then
  if [[ ! "$OVERRIDE_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z]+)*$ ]]; then
    echo "::error::Invalid override tag format: $OVERRIDE_TAG" >&2
    exit 1
  fi
  TAG="$OVERRIDE_TAG"
  VERSION="${TAG#v}"
else
  if [ -z "$LATEST_TAG" ]; then
    VERSION="0.0.1"
  else
    V_CLEAN="${LATEST_TAG#v}"
    MAJOR=$(echo "$V_CLEAN" | cut -d. -f1)
    MINOR=$(echo "$V_CLEAN" | cut -d. -f2)
    PATCH=$(echo "$V_CLEAN" | cut -d. -f3 | cut -d- -f1)
    NEXT_PATCH=$((PATCH + 1))
    VERSION="${MAJOR:-0}.${MINOR:-0}.${NEXT_PATCH}"
  fi
  TAG="v$VERSION"
fi

BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
COMMIT_SUBJECT=$(git log -1 --format="%s" 2>/dev/null || echo "Release $TAG")

echo "Release plan: tag=$TAG scopes=[$SCOPES] desktop=$RUN_DESKTOP extension=$RUN_EXTENSION ios=$RUN_IOS make_latest=$MAKE_LATEST mode=$RELEASE_MODE"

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
