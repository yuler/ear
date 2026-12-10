#!/usr/bin/env bash
# Hermetic tests for scripts/ci-mac-runner.sh (mocks gh CLI, uses temp .env).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin"
GH_STATE="$TMP/gh_var"
GH_CALLS="$TMP/gh_calls"
ENV_FILE="$TMP/.env"

cat > "$TMP/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$GH_CALLS"
case "${1:-}" in
  variable)
    case "${2:-}" in
      set)
        val=""
        for ((i=1; i<=$#; i++)); do
          if [[ "${!i}" == "--body" ]]; then
            next=$((i + 1))
            val="${!next}"
          fi
        done
        printf '%s' "$val" > "$GH_STATE"
        ;;
      get)
        if [[ -f "$GH_STATE" ]]; then
          cat "$GH_STATE"
        else
          exit 1
        fi
        ;;
      *) exit 1 ;;
    esac
    ;;
  api)
    printf '  - macmini-ear: online (busy=false, labels=self-hosted,macOS,ARM64,mac-mini,ear)\n'
    ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$TMP/bin/gh"

export PATH="$TMP/bin:$PATH"
export GH_STATE GH_CALLS
export CI_MAC_RUNNER_ENV_FILE="$ENV_FILE"
export GITHUB_REPO="test/ear"

# 1. Status when unset
out="$(bash "$ROOT/scripts/ci-mac-runner.sh" status)"
[[ "$out" == *"remote (test/ear): CI_USE_SELF_HOSTED_MAC=unset"* ]]
[[ "$out" == *"local  (.env):      CI_USE_SELF_HOSTED_MAC=unset"* ]]
[[ "$out" == *"macmini-ear: online"* ]]

# 2. Switch to local creates .env and sets repo variable
bash "$ROOT/scripts/ci-mac-runner.sh" local >/dev/null
[[ "$(cat "$GH_STATE")" == "true" ]]
grep -qx 'CI_USE_SELF_HOSTED_MAC=true' "$ENV_FILE"

# 3. Switch to hosted updates existing line in place (preserves other keys)
printf 'OTHER_KEY=keep\n' >> "$ENV_FILE"
bash "$ROOT/scripts/ci-mac-runner.sh" hosted >/dev/null
[[ "$(cat "$GH_STATE")" == "false" ]]
grep -qx 'CI_USE_SELF_HOSTED_MAC=false' "$ENV_FILE"
grep -qx 'OTHER_KEY=keep' "$ENV_FILE"
[[ "$(grep -c '^CI_USE_SELF_HOSTED_MAC=' "$ENV_FILE")" -eq 1 ]]

# 4. Status reflects updated values
out="$(bash "$ROOT/scripts/ci-mac-runner.sh" status)"
[[ "$out" == *"remote (test/ear): CI_USE_SELF_HOSTED_MAC=false"* ]]
[[ "$out" == *"local  (.env):      CI_USE_SELF_HOSTED_MAC=false"* ]]

# 5. Unknown command fails closed
if bash "$ROOT/scripts/ci-mac-runner.sh" invalid >/dev/null 2>&1; then
  echo "Expected invalid command to fail" >&2
  exit 1
fi

printf 'ci-mac-runner tests passed.\n'
