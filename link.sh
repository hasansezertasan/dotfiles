#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly DOTFILES_DIR
readonly TARGET_DIR="${HOME:?HOME must be set}"
readonly -a PACKAGES=(agents atuin claude codex delegate-skills gh git mise olink opencode pi ssh zed zsh)

# JSON files whose portable keys live in merge/ and are deep-merged into the
# real file under $HOME instead of being linked (ADR 0029). The target stays a
# regular file because the owning tools rewrite it with machine-specific state
# and replace it atomically. Listed explicitly, like PACKAGES, so adding a file
# under merge/ cannot unexpectedly change $HOME.
readonly MERGE_DIR="${DOTFILES_DIR}/merge"
readonly -a MERGED_FILES=(.claude/settings.json)

if ! command -v stow >/dev/null 2>&1; then
  echo "GNU Stow is required. Install it with: brew install stow" >&2
  exit 1
fi

run_stow() {
  stow \
    --dir="${DOTFILES_DIR}" \
    --target="${TARGET_DIR}" \
    --no-folding \
    "$@" \
    "${PACKAGES[@]}"
}

run_agents_stow() {
  stow \
    --dir="${DOTFILES_DIR}" \
    --target="${TARGET_DIR}" \
    --no-folding \
    "$@" \
    agents
}

run_non_agents_stow() {
  stow \
    --dir="${DOTFILES_DIR}" \
    --target="${TARGET_DIR}" \
    --no-folding \
    "$@" \
    "${PACKAGES[@]:1}"
}

skill_lock_needs_adoption() {
  local skill_lock="${TARGET_DIR}/.agents/.skill-lock.json"
  [ -f "${skill_lock}" ] && [ ! -L "${skill_lock}" ]
}

adopt_skill_lock() {
  if skill_lock_needs_adoption; then
    run_agents_stow --adopt
  fi
}

preflight_non_agents() {
  run_non_agents_stow --simulate "$@"
}

# ADR 0017 removed the codex package. A machine linked by an earlier revision
# still has ~/.codex/hooks.json pointing at the deleted target, and Stow is no
# longer told about the package, so it never cleans that link up. Codex writing
# through the dangling link would recreate the file inside this repository.
readonly CODEX_HOOK_LINK="${TARGET_DIR}/.codex/hooks.json"
readonly CODEX_HOOK_FORMER_TARGET="${DOTFILES_DIR}/codex/.codex/hooks.json"

# Resolve '.' and '..' textually. The former target no longer exists, so the
# link cannot be resolved by cd-ing to it, and a dangling link alone must not
# be taken as evidence: another tool may own an unrelated one.
lexical_path() {
  local input="$1" part
  local -a parts=() raw=()
  local old_ifs="${IFS}"
  IFS='/'
  # shellcheck disable=SC2206 # splitting on path separators is the point
  raw=(${input})
  IFS="${old_ifs}"
  for part in ${raw[@]+"${raw[@]}"}; do
    case "${part}" in
      '' | .) ;;
      ..)
        if [ "${#parts[@]}" -gt 0 ]; then
          parts=(${parts[@]+"${parts[@]:0:$((${#parts[@]} - 1))}"})
        fi
        ;;
      *) parts+=("${part}") ;;
    esac
  done
  local resolved=""
  for part in ${parts[@]+"${parts[@]}"}; do
    resolved="${resolved}/${part}"
  done
  printf '%s\n' "${resolved:-/}"
}

codex_hook_link_target() {
  local value
  value="$(readlink -- "${CODEX_HOOK_LINK}")"
  case "${value}" in
    /*) lexical_path "${value}" ;;
    *) lexical_path "$(dirname -- "${CODEX_HOOK_LINK}")/${value}" ;;
  esac
}

codex_hook_link_is_stale() {
  [ -L "${CODEX_HOOK_LINK}" ] || return 1
  [ "$(codex_hook_link_target)" = "$(lexical_path "${CODEX_HOOK_FORMER_TARGET}")" ]
}

drop_stale_codex_hook_link() {  codex_hook_link_is_stale || return 0
  local target
  target="$(codex_hook_link_target)"
  rm -- "${CODEX_HOOK_LINK}"
  if [ -f "${target}" ]; then
    # Codex wrote through the stale link before this ran, recreating the file
    # inside the repository. Keep that content in the home directory, where
    # Codex expects it, and leave nothing behind in the repository.
    mv -- "${target}" "${CODEX_HOOK_LINK}"
    rmdir -- "$(dirname -- "${target}")" 2>/dev/null || :
    rmdir -- "$(dirname -- "$(dirname -- "${target}")")" 2>/dev/null || :
  fi
}

# ADR 0020 removed the vendored pr skill from the claude package. A machine
# linked by an earlier revision still has ~/.claude/skills/pr/... links
# pointing at the deleted files, and Stow is no longer told about them, so it
# never cleans those links up. Skill files are only read, so unlike the Codex
# hook there is no write-through content to recover — dropping the stale
# links and any directories left empty is enough.
readonly -a PR_SKILL_FORMER_FILES=(
  .claude/skills/pr/SKILL.md
  .claude/skills/pr/scripts/preflight.sh
  .claude/skills/pr/scripts/test_preflight.sh
)

pr_skill_link_is_stale() {
  local link="$1" former="$2" value target
  [ -L "${link}" ] || return 1
  value="$(readlink -- "${link}")"
  case "${value}" in
    /*) target="$(lexical_path "${value}")" ;;
    *) target="$(lexical_path "$(dirname -- "${link}")/${value}")" ;;
  esac
  [ "${target}" = "$(lexical_path "${former}")" ]
}

drop_stale_pr_skill_links() {
  local rel link former
  for rel in ${PR_SKILL_FORMER_FILES[@]+"${PR_SKILL_FORMER_FILES[@]}"}; do
    link="${TARGET_DIR}/${rel}"
    former="${DOTFILES_DIR}/claude/${rel}"
    pr_skill_link_is_stale "${link}" "${former}" || continue
    rm -- "${link}"
  done
  # rmdir only removes empty directories, so unrelated content is safe.
  rmdir -- "${TARGET_DIR}/.claude/skills/pr/scripts" 2>/dev/null || :
  rmdir -- "${TARGET_DIR}/.claude/skills/pr" 2>/dev/null || :
}

# Temp file of a merge in progress, removed if link.sh exits before renaming it.
MERGE_TMP=""
trap '[ -z "${MERGE_TMP}" ] || rm -f -- "${MERGE_TMP}"' EXIT

refuse_merge() {
  echo "Refusing to merge into $1: $2" >&2
  return 1
}

# Print the target's current content, normalised, or nothing when it is
# absent. Refuses anything that is not one JSON object in a readable regular
# file: jq accepts a stream of values, and merging a stream would silently
# drop the fragment.
read_merge_target() {
  local live="$1"
  if [ -L "${live}" ]; then
    refuse_merge "${live}" "it is a symlink, expected a regular file"
    return 1
  fi
  [ -e "${live}" ] || return 0
  if [ ! -f "${live}" ] || [ ! -r "${live}" ]; then
    refuse_merge "${live}" "it is not a readable regular file"
    return 1
  fi
  if [ ! -w "${live}" ]; then
    refuse_merge "${live}" "it is not writable"
    return 1
  fi
  if ! jq -e -s 'length == 1 and (.[0] | type == "object")' "${live}" > /dev/null 2>&1; then
    refuse_merge "${live}" "it is not a single JSON object"
    return 1
  fi
  jq --indent 2 . "${live}"
}

# Write the merged content beside the target and rename it into place, unless
# the target changed since it was read: Claude Code, Orca and Open Island
# rewrite the file while running, and renaming over their write would lose it.
# They take no lock, so this narrows the race rather than closing it: a save
# between the re-read below and the rename is still overwritten.
write_merge_target() {
  local live="$1" merged="$2" current="$3" now
  mkdir -p -- "$(dirname -- "${live}")" || return 1
  MERGE_TMP="$(mktemp "${live}.merge.XXXXXX")" || return 1
  if [ -e "${live}" ]; then
    # Keep the existing file's mode.
    cp -p -- "${live}" "${MERGE_TMP}" || return 1
    chmod u+w "${MERGE_TMP}" || return 1
  else
    # mktemp creates 0600; give a new file the mode the umask would.
    chmod "$(printf '%o' $((0666 & ~0$(umask))))" "${MERGE_TMP}" || return 1
  fi
  printf '%s\n' "${merged}" > "${MERGE_TMP}" || return 1
  if [ -e "${live}" ]; then
    now="$(read_merge_target "${live}")" || return 1
  else
    now=""
  fi
  if [ "${now}" != "${current}" ]; then
    refuse_merge "${live}" "it changed while merging; run link.sh again"
    return 1
  fi
  mv -- "${MERGE_TMP}" "${live}" || return 1
  MERGE_TMP=""
}

# Deep-merge each fragment in merge/ into its target: keys in the fragment win,
# every other key the tool keeps (hooks, plugins, machine paths) is preserved.
# "check" only reports; "apply" writes, and only when the result differs.
merge_json_files() {
  local mode="$1" rel live fragment merged current
  if ! command -v jq > /dev/null 2>&1; then
    echo "jq is required. Install it with: brew install jq" >&2
    return 1
  fi
  for rel in "${MERGED_FILES[@]}"; do
    live="${TARGET_DIR}/${rel}"
    fragment="${MERGE_DIR}/${rel}"
    current="$(read_merge_target "${live}")"
    if [ -n "${current}" ]; then
      merged="$(jq --indent 2 -s '.[0] * .[1]' "${live}" "${fragment}")"
    else
      merged="$(jq --indent 2 . "${fragment}")"
    fi
    [ "${merged}" = "${current}" ] && continue
    if [ "${mode}" = check ]; then
      echo "MERGE: ${fragment#"${DOTFILES_DIR}/"} => ${rel}"
      continue
    fi
    if ! write_merge_target "${live}" "${merged}" "${current}"; then
      rm -f -- "${MERGE_TMP}"
      MERGE_TMP=""
      return 1
    fi
  done
}

case "${1:-}" in
  check)
    if skill_lock_needs_adoption; then
      run_agents_stow --simulate --verbose=2 --adopt
      run_non_agents_stow --simulate --verbose=2
    else
      run_stow --simulate --verbose=2
    fi
    merge_json_files check
    ;;
  install)
    # Refuse an unmergeable settings file before Stow changes anything.
    merge_json_files check > /dev/null
    if skill_lock_needs_adoption; then
      preflight_non_agents
    fi
    drop_stale_codex_hook_link
    drop_stale_pr_skill_links
    adopt_skill_lock
    run_stow
    merge_json_files apply
    ;;
  restow)
    merge_json_files check > /dev/null
    if skill_lock_needs_adoption; then
      preflight_non_agents --restow
    fi
    drop_stale_codex_hook_link
    drop_stale_pr_skill_links
    adopt_skill_lock
    run_stow --restow
    merge_json_files apply
    ;;
  uninstall)
    drop_stale_codex_hook_link
    drop_stale_pr_skill_links
    # Merged files are left as they are: they hold the tools' own state too,
    # and which keys came from merge/ is not recorded.
    run_stow --delete
    ;;
  *)
    echo "Usage: $0 {check|install|restow|uninstall}" >&2
    exit 2
    ;;
esac
