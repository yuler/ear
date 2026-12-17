#!/usr/bin/env bash
# Hermetic release-policy regressions: no signing keys, builds or GitHub writes.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo"
cd "$tmp/repo"
git init -q
git config user.name Cozilla
git config user.email cozilla41@gmail.com
mkdir -p desktop/ui cli/src
printf 'old' > desktop/icon.png
printf '{}' > desktop/nsh.json
printf 'old' > cli/src/main.rs
printf 'old' > mise.toml
printf 'old' > desktop/ui/View.tsx
git add .
git commit -qm initial
base=$(git rev-parse HEAD)
count=0
expect_mode() {
  local expected=$1 from=$2 force=${3:-false} actual
  actual=$(bash "$root/scripts/release-mode.sh" "$from" HEAD "$force")
  [ "$actual" = "$expected" ] || { echo "Expected $expected, got $actual" >&2; exit 1; }
  count=$((count + 1))
}
expect_mode full ''
expect_mode ota "$base"
expect_mode full "$base" true
printf 'UI' >> desktop/ui/View.tsx
git add . && git commit -qm UI
expect_mode ota "$base"
for path in desktop/icon.png desktop/nsh.json cli/src/main.rs mise.toml scripts/linux-launcher.sh .github/workflows/release.yml; do
  before=$(git rev-parse HEAD)
  mkdir -p "$(dirname "$path")"
  printf 'native change' >> "$path"
  git add . && git commit -qm native
  expect_mode full "$before"
done
# A subsequent UI commit must not hide an unreleased shell change.
printf 'more UI' >> desktop/ui/View.tsx
git add . && git commit -qm UI
expect_mode full "$base"
# Detect removed/renamed native inputs, too.
before=$(git rev-parse HEAD)
git mv desktop/icon.png desktop/renamed.png
git commit -qm rename
expect_mode full "$before"
if bash "$root/scripts/release-mode.sh" missing-ref HEAD false >/dev/null 2>&1; then exit 1; fi
if bash "$root/scripts/release-mode.sh" "$base" HEAD invalid >/dev/null 2>&1; then exit 1; fi

# A pushed tag or non-latest (iOS/extension-only) release is not a Desktop baseline.
# Mock the `releases/latest` lookup so reruns and subsequent UI pushes use the last
# shipped Desktop+CLI release tag.
mkdir -p "$tmp/baseline-bin"
cat > "$tmp/baseline-bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
[[ "$*" == *'repos/test/ear/releases/latest'* ]]
[ "${LOOKUP_FAIL:-false}" = false ] || exit 1
printf '%s\n' "${SHIPPED_TAG:-}"
GH
chmod +x "$tmp/baseline-bin/gh"
export PATH="$tmp/baseline-bin:$PATH" GITHUB_REPOSITORY=test/ear
git tag v1.0.0 "$base"
export SHIPPED_TAG=v1.0.0
# Model tag creation (or iOS/extension-only make_latest=false release) after a native change.
native_head=$(git rev-parse HEAD)
git tag v1.0.1 "$native_head"
published=$(bash "$root/scripts/release-baseline.sh")
expect_mode full "$published"
printf 'after failed release' >> desktop/ui/View.tsx
git add . && git commit -qm UI-after-failure
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
# Once the native Desktop release becomes `latest`, a subsequent UI diff is OTA.
export SHIPPED_TAG=v1.0.1
expect_mode ota "$(bash "$root/scripts/release-baseline.sh")"
# No latest release, unknown tag, or a failed API lookup must never silently offer OTA.
export SHIPPED_TAG=''
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG='v9.9.9-missing'
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG=v1.0.1
expect_mode full "$(LOOKUP_FAIL=true bash "$root/scripts/release-baseline.sh")"

mkdir -p "$tmp/bin" "$tmp/fixture/desktop" "$tmp/fixture/dist" "$tmp/fixture/keys"
cat > "$tmp/bin/nsh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$NSH_CALLS"
case "$1" in
  publish)
    while [ "$1" != '-o' ]; do shift; done
    touch "$2"
    ;;
  update-manifest)
    package=false
    for arg in "$@"; do
      if [ "$arg" = --package ]; then package=true; fi
    done
    if [ "$package" = true ] || [ "${BAD_MANIFEST:-false}" = true ]; then
      printf '{"package":{"url":"test.nshpkg"}}' > dist/latest.json
    else
      printf '{"platforms":{}}' > dist/latest.json
    fi
    ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/bin/nsh"
export PATH="$tmp/bin:$PATH" NSH_CALLS="$tmp/calls"
cd "$tmp/fixture"
printf '{"updater":{}}' > desktop/nsh.json
touch keys/release.secret keys/release.cert keys/update.secret
touch dist/Ear-1.0.0-linux-x86_64.tar.gz dist/Ear-1.0.0-macos-aarch64.zip dist/release_notes.md
touch dist/Ear-cli-1.0.0-linux-x86_64.tar.gz dist/Ear-cli-1.0.0-macos-aarch64.tar.gz dist/Ear-cli-1.0.0-windows-x86_64.zip
# OTA with signing material must publish and include the package.
bash "$root/scripts/release-manifest.sh" ota 42
jq -e '.package != null' dist/latest.json >/dev/null
[[ "$(<"$NSH_CALLS")" == *'publish --key'* ]]
# Standalone CLI packages must never reach the manifest inputs.
[[ "$(<"$NSH_CALLS")" != *'Ear-cli-'* ]]
[[ "$(<"$NSH_CALLS")" == *'dist/Ear-1.0.0-linux-x86_64.tar.gz'* ]]
[[ "$(<"$NSH_CALLS")" == *'--package dist/dev.yuler.ear-42.nshpkg'* ]]
[[ "$(<"$NSH_CALLS")" == *'--key keys/update.secret'* ]]
# Even a stale signed package must not leak into a full-update manifest.
: > "$NSH_CALLS"
bash "$root/scripts/release-manifest.sh" full 42
jq -e 'has("package") | not' dist/latest.json >/dev/null
[[ "$(<"$NSH_CALLS")" != *'publish --key'* ]]
[[ "$(<"$NSH_CALLS")" != *'--package'* ]]
[[ "$(<"$NSH_CALLS")" == *'--key keys/update.secret'* ]]
# Missing release keys retain the existing full-app fallback (no stale package).
rm keys/release.secret
: > "$NSH_CALLS"
bash "$root/scripts/release-manifest.sh" ota 42
jq -e 'has("package") | not' dist/latest.json >/dev/null
[[ "$(<"$NSH_CALLS")" != *'--package'* ]]
# Missing update key retains the unsigned fallback, with no updater declaration.
rm keys/update.secret
bash "$root/scripts/release-manifest.sh" full 42
jq -e 'has("updater") | not' desktop/nsh.json >/dev/null
# An unexpected package emitted by the tool must block a full release.
if BAD_MANIFEST=true bash "$root/scripts/release-manifest.sh" full 42 >/dev/null 2>&1; then exit 1; fi
if bash "$root/scripts/release-manifest.sh" invalid 42 >/dev/null 2>&1; then exit 1; fi
bash "$root/scripts/macos-sign.test.sh"
# Release plan routing & [skip] gating regressions.
cd "$tmp/repo"
export SHIPPED_TAG=v1.0.1
run_plan() {
  local out="$tmp/plan.out"
  : > "$out"
  GITHUB_OUTPUT="$out" "$@" bash "$root/scripts/release-plan.sh" >/dev/null
  cat "$out"
}
expect_kv() {
  local plan="$1" key="$2" expected="$3" actual
  actual=$(printf '%s\n' "$plan" | awk -F= -v k="$key" '$1 == k { print substr($0, length(k) + 2); exit }')
  [ "$actual" = "$expected" ] || { echo "Expected $key=$expected, got $actual" >&2; exit 1; }
}
# 1. No scopes changed -> skip release
plan=$(run_plan env EVENT_NAME=push)
expect_kv "$plan" should_release false
# 2. Pure iOS change -> tag + TestFlight, make_latest=false, no desktop/extension
plan=$(run_plan env EVENT_NAME=push FILTER_IOS=true)
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop false
expect_kv "$plan" run_extension false
expect_kv "$plan" run_ios true
expect_kv "$plan" make_latest false
expect_kv "$plan" scopes ios
expect_kv "$plan" tag v1.0.2
# 3. Pure extension change -> extension only, make_latest=false
plan=$(run_plan env EVENT_NAME=push FILTER_EXTENSION=true)
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop false
expect_kv "$plan" run_extension true
expect_kv "$plan" run_ios false
expect_kv "$plan" make_latest false
expect_kv "$plan" scopes extension
# 4. CLI change -> triggers desktop + extension (latest complete), no iOS
plan=$(run_plan env EVENT_NAME=push FILTER_CLI=true)
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop true
expect_kv "$plan" run_extension true
expect_kv "$plan" run_ios false
expect_kv "$plan" make_latest true
expect_kv "$plan" scopes "cli, desktop"
# 5. [skip] and [skip release] in commit message block push release
printf 'skip1' >> desktop/ui/View.tsx
git add . && git commit -qm "docs: tweak [skip]"
plan=$(run_plan env EVENT_NAME=push FILTER_DESKTOP=true FILTER_IOS=true)
expect_kv "$plan" should_release false
printf 'skip2' >> desktop/ui/View.tsx
git add . && git commit -qm "chore: wip [SKIP RELEASE]"
plan=$(run_plan env EVENT_NAME=push FILTER_DESKTOP=true)
expect_kv "$plan" should_release false
# 6. workflow_dispatch ignores commit [skip] marker and honors explicit scopes
plan=$(run_plan env EVENT_NAME=workflow_dispatch INPUT_IOS=true)
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop false
expect_kv "$plan" run_ios true
expect_kv "$plan" make_latest false

# 7. Stale SHA behind main tip: drop desktop/extension, keep iOS only
tip=$(git rev-parse HEAD)
printf 'stale-ui' >> desktop/ui/View.tsx
git add . && git commit -qm "desktop ahead"
main_tip=$(git rev-parse HEAD)
plan=$(run_plan env EVENT_NAME=push FILTER_DESKTOP=true FILTER_IOS=true \
  RELEASE_SHA="$tip" MAIN_TIP="$main_tip")
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop false
expect_kv "$plan" run_extension false
expect_kv "$plan" run_ios true
expect_kv "$plan" make_latest false
expect_kv "$plan" scopes ios

# 8. Stale SHA with no iOS scope -> skip entirely
plan=$(run_plan env EVENT_NAME=push FILTER_DESKTOP=true \
  RELEASE_SHA="$tip" MAIN_TIP="$main_tip")
expect_kv "$plan" should_release false

# 9. Push diff scopes: ios-only paths must not enable desktop (fail-open guard)
ios_base=$(git rev-parse HEAD)
mkdir -p ios/Ear
printf 'ios' > ios/Ear/App.swift
git add . && git commit -qm "ios only"
ios_sha=$(git rev-parse HEAD)
plan=$(run_plan env EVENT_NAME=push PUSH_BEFORE="$ios_base" PUSH_SHA="$ios_sha" \
  RELEASE_SHA="$ios_sha" MAIN_TIP="$ios_sha")
expect_kv "$plan" should_release true
expect_kv "$plan" run_desktop false
expect_kv "$plan" run_extension false
expect_kv "$plan" run_ios true
expect_kv "$plan" make_latest false
expect_kv "$plan" scopes ios

# 10. Null before SHA must refuse fail-open
if GITHUB_OUTPUT="$tmp/plan.null" env EVENT_NAME=push \
  PUSH_BEFORE=0000000000000000000000000000000000000000 \
  PUSH_SHA="$ios_sha" RELEASE_SHA="$ios_sha" MAIN_TIP="$ios_sha" \
  bash "$root/scripts/release-plan.sh" >/dev/null 2>&1; then
  echo "Expected null before SHA to fail" >&2
  exit 1
fi

# Release workflow publishes standalone CLI packages, Linux icon, scope routing, and make_latest gating.
wf="$root/.github/workflows/release.yml"
for asset in 'Ear-cli-${VERSION}-linux-x86_64.tar.gz' 'Ear-cli-${VERSION}-macos-aarch64.tar.gz' 'Ear-cli-$($env:VERSION)-windows-x86_64.zip' \
  'Ear-cli-${{ needs.prepare.outputs.version }}-*.tar.gz' 'Ear-cli-${{ needs.prepare.outputs.version }}-*.zip' \
  'cp desktop/icon.png .nsh/out/Ear/ear.png' '.nsh/out/Ear/nsh/assets/@ear/ear' '.nsh/out/Ear/nsh/assets/@ear/ear.exe' "'nsh/assets/@ear/ear.exe'" "'Ear.exe'" \
  'bash scripts/release-plan.sh' \
  'make_latest: ${{ needs.prepare.outputs.make_latest }}' \
  'Updated Scopes' \
  'group: release-desktop-main' \
  'PUSH_BEFORE' \
  'CLAIM_TAG'; do
  grep -qF -- "$asset" "$wf" || { echo "Missing workflow marker: $asset" >&2; exit 1; }
done
# Publish must not wait on TestFlight.
if grep -qE 'needs:.*ios-testflight' "$wf"; then
  echo "publish-release must not need ios-testflight" >&2
  exit 1
fi
# No workflow-level concurrency lock (job-level under publish-release is fine).
if awk '/^concurrency:/ { if (!jobs) bad=1 } /^jobs:/ { jobs=1 } END { exit bad ? 1 : 0 }' "$wf"; then
  :
else
  echo "Unexpected top-level concurrency in release.yml" >&2
  exit 1
fi
# The CLI must never be copied next to the desktop Ear.exe (case-insensitive collision).
if grep -qF -- '.nsh/out/Ear/ear.exe' "$wf"; then exit 1; fi
# iOS workflow must not auto-trigger on arbitrary v* tag pushes.
ios_wf="$root/.github/workflows/ios-testflight.yml"
if grep -qE '^[[:space:]]*tags:[[:space:]]*$' "$ios_wf"; then
  echo "Unexpected push tags trigger in ios-testflight.yml" >&2
  exit 1
fi
grep -qF 'group: ios-testflight' "$ios_wf"

# macOS native tags (macos-v* and macos-appcast) must never interfere with v* version resolution.
cd "$tmp/repo"
git tag macos-v9.9.9 HEAD
git tag macos-appcast HEAD
mkdir -p "$tmp/repo/scripts"
cp "$root/scripts/resolve-version.sh" "$tmp/repo/scripts/resolve-version.sh"
resolved_ver=$(EAR_VERSION='' bash "$tmp/repo/scripts/resolve-version.sh")
[ "$resolved_ver" = "1.0.1" ] || { echo "Expected resolve-version.sh=1.0.1 despite macos-v* tags, got $resolved_ver" >&2; exit 1; }
plan=$(run_plan env EVENT_NAME=push FILTER_IOS=true)
expect_kv "$plan" tag v1.0.2
macos_wf="$root/.github/workflows/macos-release.yml"
for marker in "macos-v*" "--latest=false" "macos-appcast" "generate_appcast" "SPARKLE_PUBLIC_ED_KEY" "SPARKLE_EDDSA_PRIVATE_KEY"; do
  grep -qF -- "$marker" "$macos_wf" || { echo "Missing macos-release.yml marker: $marker" >&2; exit 1; }
done

printf 'Release policy regressions passed (%s mode cases; signed OTA, full, stale artifact, missing keys, fail-closed manifest, scoped routing, macos-v* tag isolation).\n' "$count"
