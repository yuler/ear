#!/usr/bin/env bash
# Hermetic release-policy regressions: no signing keys, builds or GitHub writes.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo"
cd "$tmp/repo"
git init -q -b main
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
for path in desktop/icon.png desktop/nsh.json cli/src/main.rs mise.toml scripts/linux-launcher.sh .github/workflows/release-desktop.yml; do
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

# Desktop baseline lookup via `releases/latest` (desktop-v* or legacy v*).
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
git tag desktop-v0.1.0 "$base"
export SHIPPED_TAG=desktop-v0.1.0
native_head=$(git rev-parse HEAD)
git tag desktop-v0.1.1 "$native_head"
published=$(bash "$root/scripts/release-baseline.sh")
expect_mode full "$published"
printf 'after failed release' >> desktop/ui/View.tsx
git add . && git commit -qm UI-after-failure
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG=desktop-v0.1.1
expect_mode ota "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG=''
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG='desktop-v9.9.9-missing'
expect_mode full "$(bash "$root/scripts/release-baseline.sh")"
export SHIPPED_TAG=desktop-v0.1.1
expect_mode full "$(LOOKUP_FAIL=true bash "$root/scripts/release-baseline.sh")"

# Manifest generation regressions.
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
touch dist/Ear-cli-linux-x86_64.tar.gz dist/Ear-cli-macos-aarch64.tar.gz dist/Ear-cli-windows-x86_64.zip
bash "$root/scripts/release-manifest.sh" ota 42
jq -e '.package != null' dist/latest.json >/dev/null
[[ "$(<"$NSH_CALLS")" == *'publish --key'* ]]
[[ "$(<"$NSH_CALLS")" != *'Ear-cli-'* ]]
[[ "$(<"$NSH_CALLS")" == *'dist/Ear-1.0.0-linux-x86_64.tar.gz'* ]]
[[ "$(<"$NSH_CALLS")" == *'--package dist/dev.yuler.ear-42.nshpkg'* ]]
[[ "$(<"$NSH_CALLS")" == *'--key keys/update.secret'* ]]
: > "$NSH_CALLS"
bash "$root/scripts/release-manifest.sh" full 42
jq -e 'has("package") | not' dist/latest.json >/dev/null
[[ "$(<"$NSH_CALLS")" != *'publish --key'* ]]
[[ "$(<"$NSH_CALLS")" != *'--package'* ]]
rm keys/release.secret
: > "$NSH_CALLS"
bash "$root/scripts/release-manifest.sh" ota 42
jq -e 'has("package") | not' dist/latest.json >/dev/null
rm keys/update.secret
bash "$root/scripts/release-manifest.sh" full 42
jq -e 'has("updater") | not' desktop/nsh.json >/dev/null
if BAD_MANIFEST=true bash "$root/scripts/release-manifest.sh" full 42 >/dev/null 2>&1; then exit 1; fi
if bash "$root/scripts/release-manifest.sh" invalid 42 >/dev/null 2>&1; then exit 1; fi
bash "$root/scripts/macos-sign.test.sh"
bash "$root/scripts/pages-macos-appcast.test.sh"

# Shared preflight guard (scripts/release-preflight.sh) and release helper (scripts/release.sh).
cd "$tmp/repo"
git update-ref refs/remotes/origin/main HEAD
expect_kv() {
  local file="$1" key="$2" expected="$3" actual
  actual=$(awk -F= -v k="$key" '$1 == k { print substr($0, length(k) + 2); exit }' "$file")
  [ "$actual" = "$expected" ] || { echo "Expected $key=$expected, got $actual" >&2; exit 1; }
}

# Valid tag strictly greater than previous desktop-v0.1.1
git tag desktop-v0.2.0 HEAD
out="$tmp/preflight.out"
: > "$out"
GITHUB_OUTPUT="$out" bash "$root/scripts/release-preflight.sh" desktop desktop-v0.2.0 >/dev/null
expect_kv "$out" tag desktop-v0.2.0
expect_kv "$out" version 0.2.0
expect_kv "$out" build 200
expect_kv "$out" prev_tag desktop-v0.1.1

# Non-increasing tag must fail
git tag desktop-v0.1.2 "$base"
if bash "$root/scripts/release-preflight.sh" desktop desktop-v0.1.2 >/dev/null 2>&1; then
  echo "Expected non-increasing tag desktop-v0.1.2 (< 0.2.0) to fail" >&2
  exit 1
fi

# First tag for a product (cli-v0.1.0) succeeds with empty prev_tag
git tag cli-v0.1.0 HEAD
: > "$out"
GITHUB_OUTPUT="$out" bash "$root/scripts/release-preflight.sh" cli cli-v0.1.0 >/dev/null
expect_kv "$out" tag cli-v0.1.0
expect_kv "$out" version 0.1.0
expect_kv "$out" prev_tag ""

# Tag on a commit not reachable from origin/main must fail
git checkout -qb side-branch
printf 'side' > side.txt
git add side.txt && git commit -qm side
git tag cli-v0.2.0 HEAD
if bash "$root/scripts/release-preflight.sh" cli cli-v0.2.0 >/dev/null 2>&1; then
  echo "Expected tag off origin/main to fail" >&2
  exit 1
fi
git checkout -q main
git tag -d cli-v0.2.0 >/dev/null

# scripts/release.sh supports --help, --dry-run, and direct annotated tagging
bash "$root/scripts/release.sh" --help | grep -qF -- '--dry-run'
EAR_RELEASE_NO_FETCH=1 EAR_RELEASE_NO_PUSH=1 \
  bash "$root/scripts/release.sh" cli patch --dry-run | grep -qF -- 'git tag -a cli-v0.1.1'
if git rev-parse -q --verify refs/tags/cli-v0.1.1 >/dev/null 2>&1; then
  echo "Expected --dry-run not to create cli-v0.1.1" >&2
  exit 1
fi
EAR_RELEASE_NO_FETCH=1 EAR_RELEASE_NO_PUSH=1 EAR_RELEASE_YES=1 \
  bash "$root/scripts/release.sh" cli patch >/dev/null
[ "$(git cat-file -t refs/tags/cli-v0.1.1)" = "tag" ]
EAR_RELEASE_NO_FETCH=1 EAR_RELEASE_NO_PUSH=1 EAR_RELEASE_YES=1 \
  bash "$root/scripts/release.sh" extension minor >/dev/null
[ "$(git cat-file -t refs/tags/extension-v0.1.0)" = "tag" ]
# Interactive TUI mode without a TTY exits cleanly with an error
if bash "$root/scripts/release.sh" </dev/null >/dev/null 2>&1; then
  echo "Expected interactive mode without TTY to fail" >&2
  exit 1
fi

# Multi-tag pushes must run one `git push origin <tag>` per tag (GitHub drops
# push/create webhooks when >3 tags are pushed in a single git push).
mkdir -p "$tmp/push-bin"
cat > "$tmp/push-bin/git" <<'MOCKGIT'
#!/usr/bin/env bash
set -euo pipefail
args=("$@")
if [[ "${args[0]:-}" == "-C" ]]; then
  args=("${args[@]:2}")
fi
if [[ "${args[0]:-}" == "push" ]]; then
  printf '%s\n' "${args[*]}" >> "$PUSH_LOG"
  if [[ -n "${FAIL_ON_TAG:-}" && "${args[2]:-}" == "$FAIL_ON_TAG" ]]; then
    exit 1
  fi
  exit 0
fi
exec /usr/bin/git "$@"
MOCKGIT
chmod +x "$tmp/push-bin/git"

PUSH_LOG="$tmp/push.log"
: > "$PUSH_LOG"
(
  export PATH="$tmp/push-bin:$PATH" PUSH_LOG
  # shellcheck source=release.sh
  source "$root/scripts/release.sh"
  push_tags_individually desktop-v0.1.0 cli-v0.1.0 extension-v0.1.0 macos-v0.1.0 ios-v0.1.0 >/dev/null
)
expected_pushes=$'push origin desktop-v0.1.0\npush origin cli-v0.1.0\npush origin extension-v0.1.0\npush origin macos-v0.1.0\npush origin ios-v0.1.0'
[ "$(<"$PUSH_LOG")" = "$expected_pushes" ] || {
  echo "Expected 5 individual git push calls, got:" >&2
  cat "$PUSH_LOG" >&2
  exit 1
}

# Mid-way push failure fails fast and prints already-pushed + remaining retry commands
: > "$PUSH_LOG"
fail_err="$tmp/push-fail.err"
if (
  export PATH="$tmp/push-bin:$PATH" PUSH_LOG FAIL_ON_TAG="extension-v0.1.0"
  # shellcheck source=release.sh
  source "$root/scripts/release.sh"
  push_tags_individually desktop-v0.1.0 cli-v0.1.0 extension-v0.1.0 macos-v0.1.0 ios-v0.1.0
) >/dev/null 2>"$fail_err"; then
  echo "Expected push_tags_individually to fail when extension-v0.1.0 fails" >&2
  exit 1
fi
expected_partial=$'push origin desktop-v0.1.0\npush origin cli-v0.1.0\npush origin extension-v0.1.0'
[ "$(<"$PUSH_LOG")" = "$expected_partial" ] || {
  echo "Expected fail-fast after 3rd tag, got:" >&2
  cat "$PUSH_LOG" >&2
  exit 1
}
grep -qF -- 'Already pushed: desktop-v0.1.0 cli-v0.1.0' "$fail_err"
grep -qF -- 'git push origin extension-v0.1.0' "$fail_err"
grep -qF -- 'git push origin macos-v0.1.0' "$fail_err"
grep -qF -- 'git push origin ios-v0.1.0' "$fail_err"

grep -qF -- '[tasks.release]' "$root/mise.toml"

# resolve-version.sh prefers desktop-v* over legacy v* and ignores other product prefixes
git tag macos-v9.9.9 HEAD
git tag macos-appcast HEAD
git tag v1.0.1 HEAD
mkdir -p "$tmp/repo/scripts"
cp "$root/scripts/resolve-version.sh" "$tmp/repo/scripts/resolve-version.sh"
resolved_ver=$(EAR_VERSION='' bash "$tmp/repo/scripts/resolve-version.sh")
[ "$resolved_ver" = "0.2.0" ] || { echo "Expected resolve-version.sh=0.2.0 (desktop-v0.2.0), got $resolved_ver" >&2; exit 1; }

# Verify all 5 release workflows and removal of obsolete files.
test ! -e "$root/.github/workflows/release.yml"
test ! -e "$root/.github/workflows/macos-release.yml"
test ! -e "$root/.github/workflows/ios-testflight.yml"
test ! -e "$root/scripts/release-plan.sh"

desktop_wf="$root/.github/workflows/release-desktop.yml"
for marker in "desktop-v*" "EAR_CLI_CHANNEL: bundled" "scripts/release-preflight.sh desktop" "--latest=true" "--notes-start-tag" ".nsh/out/Ear/nsh/assets/@ear/ear" ".nsh/out/Ear/nsh/assets/@ear/ear.exe"; do
  grep -qF -- "$marker" "$desktop_wf" || { echo "Missing release-desktop.yml marker: $marker" >&2; exit 1; }
done
if grep -qF -- '.nsh/out/Ear/ear.exe' "$desktop_wf"; then exit 1; fi
if grep -qF -- 'ear-extension-' "$desktop_wf"; then exit 1; fi

cli_wf="$root/.github/workflows/release-cli.yml"
for marker in "cli-v*" "EAR_CLI_CHANNEL: standalone" "scripts/release-preflight.sh cli" "cli-latest" "Ear-cli-linux-x86_64.tar.gz" "Ear-cli-macos-aarch64.tar.gz" "Ear-cli-windows-x86_64.zip" "--latest=false" "--notes-start-tag"; do
  grep -qF -- "$marker" "$cli_wf" || { echo "Missing release-cli.yml marker: $marker" >&2; exit 1; }
done

ext_wf="$root/.github/workflows/release-extension.yml"
for marker in "extension-v*" "scripts/release-preflight.sh extension" "extension-latest" "ear-extension-chrome.zip" "ear-extension-firefox.zip" "--latest=false" "--notes-start-tag"; do
  grep -qF -- "$marker" "$ext_wf" || { echo "Missing release-extension.yml marker: $marker" >&2; exit 1; }
done

macos_wf="$root/.github/workflows/release-macos.yml"
for marker in "macos-v*" "scripts/release-preflight.sh macos" "EAR_CLI_CHANNEL: bundled" "--latest=false" "actions: write" "gh workflow run web-deploy.yml --ref main" "generate_appcast" "--notes-start-tag"; do
  grep -qF -- "$marker" "$macos_wf" || { echo "Missing release-macos.yml marker: $marker" >&2; exit 1; }
done
if grep -qF -- 'macos-appcast' "$macos_wf"; then exit 1; fi

web_deploy_wf="$root/.github/workflows/web-deploy.yml"
for marker in "'scripts/pages-macos-appcast.sh'" "bash scripts/pages-macos-appcast.sh website/public/releases/macos website/public"; do
  grep -qF -- "$marker" "$web_deploy_wf" || { echo "Missing web-deploy.yml marker: $marker" >&2; exit 1; }
done

ios_wf="$root/.github/workflows/testflight.yml"
for marker in "ios-v*" "scripts/testflight-version.sh" "date -u +%Y%m%d%H%M" "group: ios-testflight" "pull_request:" "TestFlight"; do
  grep -qF -- "$marker" "$ios_wf" || { echo "Missing testflight.yml marker: $marker" >&2; exit 1; }
done
grep -qF -- "release-preflight.sh" "$root/scripts/testflight-version.sh" || { echo "Missing formal preflight call in testflight-version.sh" >&2; exit 1; }

# Manual TestFlight with no tag reuses the latest ios-v* version and builds HEAD.
git tag ios-v0.0.1 HEAD
printf 'next\n' > next-ios.txt
git add next-ios.txt && git commit -qm next-ios
: > "$out"
EVENT_NAME=workflow_dispatch INPUT_TAG='' GITHUB_OUTPUT="$out" bash "$root/scripts/testflight-version.sh" >/dev/null
expect_kv "$out" version 0.0.1
expect_kv "$out" commit "$(git rev-parse HEAD)"

# No ios-v* tag falls back to ios-v0.0.1 and still builds HEAD.
git tag -d ios-v0.0.1 >/dev/null
: > "$out"
EVENT_NAME=pull_request GITHUB_OUTPUT="$out" bash "$root/scripts/testflight-version.sh" >/dev/null
expect_kv "$out" tag ios-v0.0.1
expect_kv "$out" version 0.0.1
expect_kv "$out" commit "$(git rev-parse HEAD)"

if grep -qF -- 'gh release create' "$ios_wf"; then exit 1; fi

printf 'Release policy regressions passed (%s mode cases; preflight, release.sh, manifest, and 5 product workflows).\n' "$count"
