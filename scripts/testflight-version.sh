#!/usr/bin/env bash
# Resolve the iOS version for the TestFlight workflow.
#
# Formal releases keep the existing strict preflight:
#   - push of an ios-v* tag
#   - workflow_dispatch with a non-empty tag input
# Those builds check out the tag commit.
#
# Compatible uploads reuse the latest ios-v* version, or ios-v0.0.1 when no
# ios-v* tag exists, and build the commit already checked out:
#   - workflow_dispatch with an empty tag input (typically from main)
#   - pull_request labeled TestFlight
#
# Outputs (printed and written to $GITHUB_OUTPUT if set):
#   tag, version, build, prev_tag, commit
set -euo pipefail

EVENT_NAME="${EVENT_NAME:-}"
INPUT_TAG="${INPUT_TAG:-}"
PREFIX="ios-v"
DEFAULT_TAG="ios-v0.0.1"
SEMVER_RE="^ios-v([0-9]+)\.([0-9]+)\.([0-9]+)(-([0-9A-Za-z.-]+))?$"

emit() {
  local tag="$1" version="$2" build="$3" prev_tag="$4" commit="$5"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
      echo "tag=$tag"
      echo "version=$version"
      echo "build=$build"
      echo "prev_tag=$prev_tag"
      echo "commit=$commit"
    } >> "$GITHUB_OUTPUT"
  fi
  echo "TestFlight version: tag=${tag} version=${version} build=${build} commit=${commit:0:12}"
}

formal=false
if [ "$EVENT_NAME" = "push" ]; then
  formal=true
elif [ "$EVENT_NAME" = "workflow_dispatch" ] && [ -n "$INPUT_TAG" ]; then
  formal=true
fi

if [ "$formal" = true ]; then
  exec bash "$(dirname "${BASH_SOURCE[0]}")/release-preflight.sh" ios "$INPUT_TAG"
fi

LATEST=""
while IFS= read -r candidate; do
  [ -z "$candidate" ] && continue
  if [[ "$candidate" =~ $SEMVER_RE ]]; then
    LATEST="$candidate"
    break
  fi
done < <(git tag --list "${PREFIX}*" --sort=-v:refname)

TAG="${LATEST:-$DEFAULT_TAG}"
if [[ ! "$TAG" =~ $SEMVER_RE ]]; then
  echo "::error::Could not resolve an iOS version (got '${TAG}')." >&2
  exit 1
fi

MAJOR="${BASH_REMATCH[1]}"
MINOR="${BASH_REMATCH[2]}"
PATCH="${BASH_REMATCH[3]}"
VERSION="${TAG#"$PREFIX"}"
BUILD=$(( 10#$MAJOR * 10000 + 10#$MINOR * 100 + 10#$PATCH ))
[ "$BUILD" -lt 1 ] && BUILD=1
COMMIT="$(git rev-parse HEAD)"

emit "$TAG" "$VERSION" "$BUILD" "${LATEST}" "$COMMIT"
