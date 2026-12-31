#!/usr/bin/env bash
# Release tagger for Ear (desktop / cli / extension / macos / ios).
#
# Modes:
#   1. Interactive TUI (default):
#        scripts/release.sh [--dry-run]
#      Fetches origin/main + tags, lets you toggle release lines and adjust
#      versions in one table (patch/minor/major/custom/align), previews commits,
#      creates annotated tags on origin/main, and pushes them.
#   2. Direct CLI mode:
#        scripts/release.sh <desktop|cli|extension|macos|ios> <patch|minor|major> [--dry-run]
#      Computes the next version from same-prefix tags, prompts for confirmation,
#      creates an annotated tag, and pushes it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Use current git working tree if run from another repo (e.g. hermetic tests),
# otherwise default to the repo containing this script.
ROOT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || (cd "$SCRIPT_DIR/.." && pwd))"
# shellcheck source=lib/ui.sh
source "$SCRIPT_DIR/lib/ui.sh"

RELEASE_LINES=(desktop cli extension macos ios)
BUMP_MODES=(patch minor major)
DRY_RUN=false
MAX_COMMITS=10
MAIN_REF="${RELEASE_MAIN_REF:-origin/main}"
POSITIONAL=()

usage() {
  cat <<'EOF'
Usage:
  scripts/release.sh [--dry-run]
  scripts/release.sh <desktop|cli|extension|macos|ios> <patch|minor|major> [--dry-run]

Interactive TUI (no positional args):
  Toggle one or more release lines (desktop, cli, extension, macos, ios),
  choose patch/minor/major/custom versions, preview commits, and push annotated
  tags pointing at origin/main.

Direct CLI mode:
  Compute the next version for a single product, confirm, create an annotated
  tag, and push it.

Options:
  --dry-run   Preview planned tags and git commands without creating or pushing tags
  -h, --help  Show this help message
EOF
}

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    -h | --help)
      usage
      exit 0
      ;;
    -*)
      ui_err "Unknown option: $arg (try --help)"
      exit 1
      ;;
    *) POSITIONAL+=("$arg") ;;
  esac
done

latest_tag_for() {
  local line="$1"
  git -C "$ROOT_DIR" tag -l "${line}-v*" \
    | grep -E "^${line}-v[0-9]+\.[0-9]+\.[0-9]+$" \
    | sort -V \
    | tail -n 1 || true
}

bump_semver() {
  local base="$1" kind="$2" major minor patch
  IFS='.' read -r major minor patch <<<"$base"
  case "$kind" in
    patch) printf '%d.%d.%d\n' "$((10#$major))" "$((10#$minor))" "$((10#$patch + 1))" ;;
    minor) printf '%d.%d.%d\n' "$((10#$major))" "$((10#$minor + 1))" 0 ;;
    major) printf '%d.%d.%d\n' "$((10#$major + 1))" 0 0 ;;
  esac
}

# True when semver X.Y.Z $1 is strictly greater than X.Y.Z $2.
semver_gt() {
  local amj amn apt bmj bmn bpt
  IFS='.' read -r amj amn apt <<<"$1"
  IFS='.' read -r bmj bmn bpt <<<"$2"
  if ((10#$amj != 10#$bmj)); then ((10#$amj > 10#$bmj)); return; fi
  if ((10#$amn != 10#$bmn)); then ((10#$amn > 10#$bmn)); return; fi
  ((10#$apt > 10#$bpt))
}

# Sets DOWNGRADE_ERR when version $2 for line index $1 is not greater than that
# line's current version (release preflight rejects tags that are not strictly
# greater than the previous same-prefix tag).
DOWNGRADE_ERR=""
check_not_downgrade() {
  local idx="$1" ver="$2"
  DOWNGRADE_ERR=""
  if [[ -n "${PREV_TAGS[$idx]}" ]] && ! semver_gt "$ver" "${BASE_VERS[$idx]}"; then
    DOWNGRADE_ERR="Version '$ver' for ${RELEASE_LINES[$idx]} must be greater than current ${BASE_VERS[$idx]}."
    return 1
  fi
  return 0
}

tag_exists() {
  git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/$1" >/dev/null 2>&1
}

repo_actions_url() {
  local remote url
  remote="$(git -C "$ROOT_DIR" remote get-url origin 2>/dev/null || true)"
  url="${remote%.git}"
  case "$url" in
    git@github.com:*)
      printf 'https://github.com/%s/actions\n' "${url#git@github.com:}"
      ;;
    https://github.com/*)
      printf '%s/actions\n' "$url"
      ;;
    *)
      printf 'https://github.com/yuler/ear/actions\n'
      ;;
  esac
}

# Push tags one at a time. GitHub suppresses push/create webhooks (and therefore
# `on: push: tags:` Actions workflows) whenever more than 3 tags are pushed in
# a single `git push` invocation.
push_tags_individually() {
  local tags=("$@")
  local total="${#tags[@]}"
  local pushed=()
  local idx tag

  for ((idx = 0; idx < total; idx++)); do
    tag="${tags[$idx]}"
    if ! ui_spin "Pushing tag $tag ($((idx + 1))/$total)..." git -C "$ROOT_DIR" push origin "$tag"; then
      ui_err "Failed to push tag $tag."
      if ((${#pushed[@]} > 0)); then
        printf 'Already pushed: %s\n' "${pushed[*]}" >&2
      fi
      printf 'Retry remaining tag(s) individually:\n' >&2
      local rem
      for ((rem = idx; rem < total; rem++)); do
        printf '  git push origin %s\n' "${tags[$rem]}" >&2
      done
      return 1
    fi
    pushed+=("$tag")
  done
}

# ── Direct CLI mode ───────────────────────────────────────────────────────────
run_direct_mode() {
  local product="$1" bump="$2"
  case "$product" in
    desktop|cli|extension|macos|ios) ;;
    *) usage >&2; exit 1 ;;
  esac
  case "$bump" in
    patch|minor|major) ;;
    *) usage >&2; exit 1 ;;
  esac

  if [[ "${EAR_RELEASE_NO_FETCH:-0}" != "1" ]]; then
    git -C "$ROOT_DIR" fetch origin main --tags --force
  fi

  local head_sha
  head_sha="$(git -C "$ROOT_DIR" rev-parse HEAD)"
  if ! git -C "$ROOT_DIR" merge-base --is-ancestor "$head_sha" "$MAIN_REF"; then
    echo "Error: HEAD (${head_sha:0:12}) is not reachable from ${MAIN_REF}." >&2
    echo "Merge your PR into main and check out a commit on ${MAIN_REF} before tagging." >&2
    exit 1
  fi

  local prev base_ver next_ver next_tag subject
  prev="$(latest_tag_for "$product")"
  base_ver="${prev#"${product}-v"}"
  [[ -n "$prev" ]] || base_ver="0.0.0"
  next_ver="$(bump_semver "$base_ver" "$bump")"
  next_tag="${product}-v${next_ver}"
  subject="$(git -C "$ROOT_DIR" log -1 --format='%s' "$head_sha")"

  echo "Product:  ${product}"
  echo "Previous: ${prev:-<none>}"
  echo "Next tag: ${next_tag}"
  echo "Commit:   ${head_sha:0:12} — ${subject}"

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "Dry run — would run:"
    echo "  git tag -a ${next_tag} -m \"Release ${next_tag}\" ${head_sha}"
    echo "  git push origin ${next_tag}"
    return 0
  fi

  if [[ "${EAR_RELEASE_YES:-0}" != "1" ]]; then
    printf 'Create and push annotated tag %s? [y/N] ' "$next_tag"
    local reply
    read -r reply
    case "$reply" in
      y|Y|yes|YES) ;;
      *)
        echo "Aborted."
        exit 1
        ;;
    esac
  fi

  git -C "$ROOT_DIR" tag -a "$next_tag" -m "Release ${next_tag}" "$head_sha"
  if [[ "${EAR_RELEASE_NO_PUSH:-0}" != "1" ]]; then
    git -C "$ROOT_DIR" push origin "$next_tag"
  fi
  echo "Tagged and pushed ${next_tag}."
}

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
  return 0
fi

if [[ "${#POSITIONAL[@]}" -eq 2 ]]; then
  run_direct_mode "${POSITIONAL[0]}" "${POSITIONAL[1]}"
  exit 0
elif [[ "${#POSITIONAL[@]}" -ne 0 ]]; then
  usage >&2
  exit 1
fi

# ── Interactive TUI mode ──────────────────────────────────────────────────────
if ! command -v gum >/dev/null 2>&1; then
  ui_err "gum is not installed. Run: mise install"
  exit 1
fi

if [[ ! -t 0 || ! -t 1 ]]; then
  ui_err "Interactive release requires a TTY. For scripted use: scripts/release.sh <product> <patch|minor|major>"
  exit 1
fi

ui_header "Ear Release"

if [[ "${EAR_RELEASE_NO_FETCH:-0}" != "1" ]]; then
  ui_spin "Fetching origin/main and tags..." git -C "$ROOT_DIR" fetch origin main --tags --force --quiet
fi

TARGET_SHA="$(git -C "$ROOT_DIR" rev-parse --short "$MAIN_REF")"
TARGET_SUBJECT="$(git -C "$ROOT_DIR" log -1 --format=%s "$MAIN_REF")"
ui_step "Target commit: ${MAIN_REF} ($TARGET_SHA) $TARGET_SUBJECT"

PREV_TAGS=()
BASE_VERS=()
ROW_SELECTED=()
ROW_MODE=()   # patch | minor | major | custom
ROW_CUSTOM=() # custom X.Y.Z when ROW_MODE == custom

for line in "${RELEASE_LINES[@]}"; do
  prev="$(latest_tag_for "$line")"
  PREV_TAGS+=("$prev")
  if [[ -n "$prev" ]]; then
    BASE_VERS+=("${prev#"${line}-v"}")
  else
    BASE_VERS+=("0.0.0")
  fi
  ROW_SELECTED+=(0)
  ROW_MODE+=("patch")
  ROW_CUSTOM+=("")
done

row_next_ver() {
  local idx="$1"
  if [[ "${ROW_MODE[$idx]}" == "custom" ]]; then
    printf '%s\n' "${ROW_CUSTOM[$idx]}"
  else
    bump_semver "${BASE_VERS[$idx]}" "${ROW_MODE[$idx]}"
  fi
}

cycle_mode() {
  local idx="$1" delta="$2"
  local cur="${ROW_MODE[$idx]}" pos=0
  case "$cur" in
    patch) pos=0 ;;
    minor) pos=1 ;;
    major) pos=2 ;;
    custom) pos=0 ;;
  esac
  pos=$(((pos + delta + ${#BUMP_MODES[@]}) % ${#BUMP_MODES[@]}))
  ROW_MODE[$idx]="${BUMP_MODES[$pos]}"
  ROW_SELECTED[$idx]=1
}

# Single-screen interactive release table.
run_release_table() {
  local count=${#RELEASE_LINES[@]}
  local cursor=0
  local status_msg=""
  local rendered=0
  local table_lines=$((count + 4)) # header + rows + status + 2 help lines
  local i key rest

  draw_table() {
    if ((rendered)); then
      printf '\033[%dA' "$table_lines" >&2
    fi
    printf '\033[2K      \033[1;38;5;99m%-10s %-18s %-20s %s\033[0m\n' "LINE" "CURRENT" "NEXT" "BUMP" >&2
    for ((i = 0; i < count; i++)); do
      local line="${RELEASE_LINES[$i]}"
      local cur="${PREV_TAGS[$i]:-none}"
      local ptr="  " box="[ ]" next="-" mode_lbl="-" color="" reset=$'\033[0m'
      if ((i == cursor)); then
        ptr=$'\033[38;5;63m> \033[0m'
      fi
      if ((ROW_SELECTED[i] == 1)); then
        box="[✓]"
        local nv
        nv="$(row_next_ver "$i")"
        next="${line}-v${nv}"
        mode_lbl="${ROW_MODE[$i]}"
        color=$'\033[38;5;42m'
      elif ((i == cursor)); then
        color=$'\033[38;5;63m'
      fi
      printf '\033[2K%s%s%s %-10s %-18s %-20s %s%s\n' "$ptr" "$color" "$box" "$line" "$cur" "$next" "$mode_lbl" "$reset" >&2
    done
    if [[ -n "$status_msg" ]]; then
      printf '\033[2K\033[38;5;203m  %s\033[0m\n' "$status_msg" >&2
    else
      printf '\033[2K\n' >&2
    fi
    printf '\033[2K\033[2m  space select • ←→ patch/minor/major • e edit • = align all • enter confirm\033[0m\n' >&2
    printf '\033[2K\033[2m  p/m/M batch patch/minor/major • a toggle all • esc cancel\033[0m\n' >&2
    rendered=1
  }

  local restore_cursor='printf "\033[?25h" >&2'
  trap "$restore_cursor" EXIT
  trap "$restore_cursor; exit 130" INT TERM
  printf '\033[?25l' >&2
  draw_table

  while true; do
    IFS= read -rsn1 key || { eval "$restore_cursor"; trap - INT TERM; return 1; }
    status_msg=""
    case "$key" in
      " "|$'\t')
        ROW_SELECTED[$cursor]=$((1 - ROW_SELECTED[$cursor]))
        ;;
      "")
        local any=0 err=""
        for ((i = 0; i < count; i++)); do
          if ((ROW_SELECTED[i] == 1)); then
            any=1
            local t="${RELEASE_LINES[$i]}-v$(row_next_ver "$i")"
            if tag_exists "$t"; then
              err="Tag '$t' already exists — press 'e' to pick another version."
              break
            fi
            if ! check_not_downgrade "$i" "$(row_next_ver "$i")"; then
              err="$DOWNGRADE_ERR Press 'e' to pick another version."
              break
            fi
          fi
        done
        if [[ -n "$err" ]]; then
          status_msg="$err"
        elif ((any == 0)); then
          status_msg="Select at least one line with Space (or Esc to cancel)."
        else
          break
        fi
        ;;
      k|K)
        cursor=$(((cursor - 1 + count) % count))
        ;;
      j|J)
        cursor=$(((cursor + 1) % count))
        ;;
      h)
        cycle_mode "$cursor" -1
        ;;
      l)
        cycle_mode "$cursor" 1
        ;;
      p)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="patch"
        done
        ;;
      m)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="minor"
        done
        ;;
      M)
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && ROW_MODE[$i]="major"
        done
        ;;
      a|A)
        local all_on=1
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 0)) && all_on=0 && break
        done
        local target=$((1 - all_on))
        for ((i = 0; i < count; i++)); do
          ROW_SELECTED[$i]=$target
        done
        ;;
      e|E)
        eval "$restore_cursor"
        local cur_line="${RELEASE_LINES[$cursor]}"
        local cur_val
        cur_val="$(row_next_ver "$cursor")"
        local raw=""
        if raw="$(gum input --header "Custom version for ${cur_line} (X.Y.Z):" --prompt "${cur_line}-v" --placeholder "$cur_val" --value "$cur_val")"; then
          local ver="${raw#"${cur_line}-"}"
          ver="${ver#v}"
          if [[ ! "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            status_msg="Invalid version '$raw' (expected X.Y.Z)."
          elif tag_exists "${cur_line}-v${ver}"; then
            status_msg="Tag '${cur_line}-v${ver}' already exists."
          elif ! check_not_downgrade "$cursor" "$ver"; then
            status_msg="$DOWNGRADE_ERR"
          else
            ROW_SELECTED[$cursor]=1
            ROW_MODE[$cursor]="custom"
            ROW_CUSTOM[$cursor]="$ver"
          fi
        fi
        printf '\033[?25l' >&2
        rendered=0
        ;;
      "=")
        local any_sel=0
        for ((i = 0; i < count; i++)); do
          ((ROW_SELECTED[i] == 1)) && any_sel=1 && break
        done
        if ((any_sel == 0)); then
          status_msg="Select at least one line first before aligning versions."
        else
          eval "$restore_cursor"
          local seed
          seed="$(row_next_ver "$cursor")"
          local raw=""
          if raw="$(gum input --header "Align all selected lines to version (X.Y.Z):" --prompt "v" --placeholder "$seed" --value "$seed")"; then
            local ver="${raw#v}"
            if [[ ! "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
              status_msg="Invalid version '$raw' (expected X.Y.Z)."
            else
              local clash=""
              for ((i = 0; i < count; i++)); do
                if ((ROW_SELECTED[i] == 1)) && tag_exists "${RELEASE_LINES[$i]}-v${ver}"; then
                  clash="${RELEASE_LINES[$i]}-v${ver}"
                  break
                fi
              done
              if [[ -z "$clash" ]]; then
                for ((i = 0; i < count; i++)); do
                  if ((ROW_SELECTED[i] == 1)) && ! check_not_downgrade "$i" "$ver"; then
                    clash="downgrade"
                    status_msg="$DOWNGRADE_ERR"
                    break
                  fi
                done
              fi
              if [[ "$clash" == "downgrade" ]]; then
                : # status_msg already set by check_not_downgrade
              elif [[ -n "$clash" ]]; then
                status_msg="Tag '$clash' already exists."
              else
                for ((i = 0; i < count; i++)); do
                  if ((ROW_SELECTED[i] == 1)); then
                    ROW_MODE[$i]="custom"
                    ROW_CUSTOM[$i]="$ver"
                  fi
                done
              fi
            fi
          fi
          printf '\033[?25l' >&2
          rendered=0
        fi
        ;;
      q|Q)
        eval "$restore_cursor"
        trap - INT TERM
        return 1
        ;;
      $'\x1b')
        if IFS= read -rsn2 -t 0.05 rest; then
          case "$rest" in
            "[A") cursor=$(((cursor - 1 + count) % count)) ;;
            "[B") cursor=$(((cursor + 1) % count)) ;;
            "[D") cycle_mode "$cursor" -1 ;;
            "[C") cycle_mode "$cursor" 1 ;;
          esac
        else
          eval "$restore_cursor"
          trap - INT TERM
          return 1
        fi
        ;;
    esac
    draw_table
  done

  eval "$restore_cursor"
  trap - INT TERM
  return 0
}

echo ""
if ! run_release_table; then
  exit 0
fi

PLANNED_TAGS=()
PLANNED_PREVS=()
for i in "${!RELEASE_LINES[@]}"; do
  if ((ROW_SELECTED[i] == 1)); then
    PLANNED_TAGS+=("${RELEASE_LINES[$i]}-v$(row_next_ver "$i")")
    PLANNED_PREVS+=("${PREV_TAGS[$i]}")
  fi
done

echo ""
ui_header "Release Summary"
printf 'Target: %s (%s) %s\n\n' "$MAIN_REF" "$TARGET_SHA" "$TARGET_SUBJECT"

OLDEST_PREV=""
for i in "${!PLANNED_TAGS[@]}"; do
  tag="${PLANNED_TAGS[$i]}"
  prev="${PLANNED_PREVS[$i]}"
  if [[ -n "$prev" ]]; then
    printf '  \033[1;38;5;63m%-20s\033[0m (previous: %s)\n' "$tag" "$prev"
    if [[ -z "$OLDEST_PREV" ]] || git -C "$ROOT_DIR" merge-base --is-ancestor "$prev" "$OLDEST_PREV" 2>/dev/null; then
      OLDEST_PREV="$prev"
    fi
  else
    printf '  \033[1;38;5;63m%-20s\033[0m (first release)\n' "$tag"
  fi
done

echo ""
if [[ -n "$OLDEST_PREV" ]]; then
  total="$(git -C "$ROOT_DIR" rev-list --count "${OLDEST_PREV}..${MAIN_REF}")"
  printf 'Changes since %s (%s commit(s)):\n' "$OLDEST_PREV" "$total"
  if [[ "$total" -eq 0 ]]; then
    printf '  (no new commits)\n'
  else
    git -C "$ROOT_DIR" log --oneline -n "$MAX_COMMITS" "${OLDEST_PREV}..${MAIN_REF}" | sed 's/^/  /'
    if [[ "$total" -gt "$MAX_COMMITS" ]]; then
      printf '  ... and %d more commit(s)\n' $((total - MAX_COMMITS))
    fi
  fi
else
  printf 'Recent commits on %s:\n' "$MAIN_REF"
  git -C "$ROOT_DIR" log --oneline -n "$MAX_COMMITS" "$MAIN_REF" | sed 's/^/  /'
fi

echo ""
if [[ "$DRY_RUN" == "true" ]]; then
  ui_warn "Dry run mode — no tags created or pushed."
  for tag in "${PLANNED_TAGS[@]}"; do
    printf '  git tag -a %s -m "Release %s" %s\n' "$tag" "$tag" "$MAIN_REF"
  done
  for tag in "${PLANNED_TAGS[@]}"; do
    printf '  git push origin %s\n' "$tag"
  done
  exit 0
fi

if ! gum confirm "Create and push ${#PLANNED_TAGS[@]} annotated tag(s) (${PLANNED_TAGS[*]}) to origin?"; then
  ui_warn "Cancelled."
  exit 0
fi

for tag in "${PLANNED_TAGS[@]}"; do
  git -C "$ROOT_DIR" tag -a "$tag" -m "Release ${tag}" "$MAIN_REF"
  ui_ok "Created annotated tag $tag at $TARGET_SHA"
done

if [[ "${EAR_RELEASE_NO_PUSH:-0}" != "1" ]]; then
  push_tags_individually "${PLANNED_TAGS[@]}"
fi

ui_ok "Released: ${PLANNED_TAGS[*]}"
printf 'Actions: %s\n' "$(repo_actions_url)"
