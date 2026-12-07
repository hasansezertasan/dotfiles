#!/usr/bin/env bash

# Behavioural test for link.sh. Every operation runs against a scratch HOME, so
# the real home directory is never touched.

set -euo pipefail

DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly DOTFILES_DIR

# Paths the packages are expected to place in the target directory.
readonly -a EXPECTED_LINKS=(
  .agents/.skill-lock.json
  .claude/CLAUDE.md
  .codex/AGENTS.md
  .config/atuin/config.toml
  .config/delegate-skills/config.json
  .config/gh/config.yml
  .config/mise/config.toml
  .config/olink/pins.json
  .config/opencode/AGENTS.md
  .config/opencode/opencode.jsonc
  .config/opencode/package.json
  .config/zed/settings.json
  .config/zsh/conf.d/00-path.zsh
  .config/zsh/conf.d/10-oh-my-zsh.zsh
  .gitconfig
  .pi/agent/AGENTS.md
  .ssh/config
  .zshrc
)

# --no-folding must leave these as real directories so applications can keep
# their own state alongside the managed files.
readonly -a EXPECTED_DIRS=(
  .agents
  .claude
  .codex
  .config
  .config/atuin
  .config/delegate-skills
  .config/gh
  .config/mise
  .config/olink
  .config/opencode
  .config/zed
  .config/zsh
  .config/zsh/conf.d
  .pi
  .pi/agent
  .ssh
)

failures=0

fail() {
  printf '  FAIL: %s\n' "$1" >&2
  failures=$((failures + 1))
}

# Resolve a symlink without readlink -f, which is not portable to macOS.
resolve_link() {
  local link="$1" value
  value="$(readlink -- "${link}")"
  (
    cd -- "$(dirname -- "${link}")" || exit 1
    cd -- "$(dirname -- "${value}")" || exit 1
    printf '%s/%s\n' "$(pwd -P)" "$(basename -- "${value}")"
  )
}

make_home() {
  mktemp -d "${TMPDIR:-/tmp}/link-test.XXXXXX"
}

run_link() {
  local home="$1"
  shift
  HOME="${home}" "${DOTFILES_DIR}/link.sh" "$@"
}

run_link_from() {
  local repo="$1" home="$2"
  shift 2
  HOME="${home}" "${repo}/link.sh" "$@"
}

test_install_creates_expected_links() {
  echo "install creates every expected link, pointing into the repository"
  local home
  home="$(make_home)"

  run_link "${home}" install > /dev/null

  local link target resolved
  for link in "${EXPECTED_LINKS[@]}"; do
    target="${home}/${link}"
    if [ ! -L "${target}" ]; then
      fail "${link} is not a symlink"
      continue
    fi
    if [ ! -e "${target}" ]; then
      fail "${link} is a broken symlink"
      continue
    fi
    resolved="$(resolve_link "${target}")"
    case "${resolved}" in
      "${DOTFILES_DIR}/"*) ;;
      *) fail "${link} resolves outside the repository: ${resolved}" ;;
    esac
  done

  rm -rf "${home}"
}

test_shared_directories_are_not_links() {
  echo "--no-folding leaves shared directories as real directories"
  local home
  home="$(make_home)"

  run_link "${home}" install > /dev/null

  local dir target
  for dir in "${EXPECTED_DIRS[@]}"; do
    target="${home}/${dir}"
    if [ -L "${target}" ]; then
      fail "${dir} is a symlink; folding was not disabled"
    elif [ ! -d "${target}" ]; then
      fail "${dir} is not a directory"
    fi
  done

  rm -rf "${home}"
}

test_uninstall_removes_every_link() {
  echo "uninstall removes every link it created"
  local home
  home="$(make_home)"

  run_link "${home}" install > /dev/null
  run_link "${home}" uninstall > /dev/null

  local remaining
  remaining="$(find "${home}" -type l | wc -l | tr -d ' ')"
  if [ "${remaining}" -ne 0 ]; then
    fail "${remaining} link(s) survived uninstall"
  fi

  rm -rf "${home}"
}

test_existing_skill_lock_is_adopted() {
  echo "an existing Skills CLI manifest is adopted into the agents package"
  local home fixture
  home="$(make_home)"
  fixture="$(make_home)"
  fixture="$(cd -- "${fixture}" && pwd -P)"
  cp -R "${DOTFILES_DIR}/." "${fixture}"

  mkdir -p "${home}/.agents"
  printf '%s\n' \
    '{"version":3,"skills":{"fixture-local":{"source":"example/skills","sourceType":"github","sourceUrl":"https://example.invalid/skills.git","skillPath":"skills/fixture/SKILL.md","skillFolderHash":"0000000000000000000000000000000000000000","installedAt":"2026-09-10T00:00:00.000Z","updatedAt":"2026-09-10T00:00:00.000Z"}},"dismissed":{},"lastSelectedAgents":[]}' \
    > "${home}/.agents/.skill-lock.json"

  if ! run_link_from "${fixture}" "${home}" check > /dev/null 2>&1; then
    fail "check rejected an existing Skills CLI manifest"
  fi
  if [ -L "${home}/.agents/.skill-lock.json" ]; then
    fail "check modified the existing Skills CLI manifest"
  fi

  run_link_from "${fixture}" "${home}" install > /dev/null

  local target resolved
  target="${home}/.agents/.skill-lock.json"
  if [ ! -L "${target}" ]; then
    fail ".agents/.skill-lock.json was not replaced with a symlink"
  elif [ ! -e "${target}" ]; then
    fail ".agents/.skill-lock.json is a broken symlink"
  else
    resolved="$(resolve_link "${target}")"
    if [ "${resolved}" != "${fixture}/agents/.agents/.skill-lock.json" ]; then
      fail ".agents/.skill-lock.json resolves to ${resolved}, not the agents package"
    elif ! grep -q 'fixture-local' "${fixture}/agents/.agents/.skill-lock.json"; then
      fail ".agents/.skill-lock.json did not preserve the local manifest contents"
    fi
  fi

  rm -rf "${home}"
  rm -rf "${fixture}"
}

test_conflict_prevents_skill_lock_adoption() {
  echo "an unrelated conflict prevents skill-lock adoption"
  local home
  home="$(make_home)"

  mkdir -p "${home}/.agents"
  cp "${DOTFILES_DIR}/agents/.agents/.skill-lock.json" \
    "${home}/.agents/.skill-lock.json"
  printf '%s\n' "original contents" > "${home}/.gitconfig"

  if run_link "${home}" install > /dev/null 2>&1; then
    fail "install succeeded despite an unrelated conflict"
  fi
  if [ -L "${home}/.agents/.skill-lock.json" ]; then
    fail ".agents/.skill-lock.json was adopted despite an unrelated conflict"
  fi

  rm -rf "${home}"
}

test_conflict_is_refused() {
  echo "an existing file is refused, not overwritten or partially applied"
  local home
  home="$(make_home)"

  local existing="original contents"
  printf '%s\n' "${existing}" > "${home}/.gitconfig"

  if run_link "${home}" check > /dev/null 2>&1; then
    fail "check succeeded despite a conflicting target"
  fi
  if run_link "${home}" install > /dev/null 2>&1; then
    fail "install succeeded despite a conflicting target"
  fi

  if [ -L "${home}/.gitconfig" ]; then
    fail ".gitconfig was replaced with a link"
  elif [ "$(cat "${home}/.gitconfig")" != "${existing}" ]; then
    fail ".gitconfig contents were modified"
  fi

  # Stow applies an invocation as a whole, so a conflict in one package must
  # leave the other packages unlinked too.
  local created
  created="$(find "${home}" -type l | wc -l | tr -d ' ')"
  if [ "${created}" -ne 0 ]; then
    fail "${created} link(s) were applied despite the conflict"
  fi

  rm -rf "${home}"
}

test_stale_codex_hook_link_is_dropped() {
  echo "a codex hook link left by the removed package is dropped"
  local home
  home="$(make_home)"
  mkdir -p "${home}/.codex"
  # Exactly what an earlier revision left behind: a link into the deleted
  # codex package, now dangling.
  ln -s "${DOTFILES_DIR}/codex/.codex/hooks.json" "${home}/.codex/hooks.json"

  run_link "${home}" install > /dev/null

  if [ -e "${home}/.codex/hooks.json" ] || [ -L "${home}/.codex/hooks.json" ]; then
    fail "the stale codex hook link survived install"
  fi

  # A real hook file is Codex's own and must be left alone.
  printf '%s\n' '{"hooks":{}}' > "${home}/.codex/hooks.json"
  run_link "${home}" restow > /dev/null
  if [ ! -f "${home}/.codex/hooks.json" ]; then
    fail "restow removed a real Codex hook file"
  fi

  rm -rf "${home}"
}

test_unrelated_dangling_link_survives() {
  echo "a dangling hook link owned by something else is left alone"
  local home
  home="$(make_home)"
  mkdir -p "${home}/.codex"
  ln -s "${home}/elsewhere/hooks.json" "${home}/.codex/hooks.json"

  run_link "${home}" install > /dev/null

  if [ ! -L "${home}/.codex/hooks.json" ]; then
    fail "an unrelated dangling hook link was deleted"
  fi

  rm -rf "${home}"
}

test_recreated_hook_file_is_recovered() {
  echo "a hook file recreated through the stale link is moved back home"
  local home fixture
  home="$(make_home)"
  fixture="$(make_home)"
  fixture="$(cd -- "${fixture}" && pwd -P)"
  cp -R "${DOTFILES_DIR}/." "${fixture}"

  # Codex followed the dangling link and wrote the file inside the repository
  # before link.sh ran.
  mkdir -p "${fixture}/codex/.codex" "${home}/.codex"
  printf '%s\n' '{"recreated":true}' > "${fixture}/codex/.codex/hooks.json"
  ln -s "${fixture}/codex/.codex/hooks.json" "${home}/.codex/hooks.json"

  run_link_from "${fixture}" "${home}" install > /dev/null

  if [ -L "${home}/.codex/hooks.json" ]; then
    fail "the stale link survived instead of being replaced by the file"
  elif [ ! -f "${home}/.codex/hooks.json" ]; then
    fail "the recreated hook file was not moved into the home directory"
  elif ! grep -q 'recreated' "${home}/.codex/hooks.json"; then
    fail "the recovered hook file lost its contents"
  fi
  if [ -e "${fixture}/codex/.codex/hooks.json" ]; then
    fail "the recreated hook file was left inside the repository"
  fi

  rm -rf "${home}"
  rm -rf "${fixture}"
}

test_stale_pr_skill_links_are_dropped() {
  echo "pr skill links left by the removed vendored skill are dropped"
  local home
  home="$(make_home)"
  # Exactly what an earlier revision left behind: links into the deleted
  # claude/.claude/skills/pr files, now dangling, plus a real file an
  # unrelated skill keeps beside them.
  mkdir -p "${home}/.claude/skills/pr/scripts" "${home}/.claude/skills/other"
  ln -s "${DOTFILES_DIR}/claude/.claude/skills/pr/SKILL.md" "${home}/.claude/skills/pr/SKILL.md"
  ln -s "${DOTFILES_DIR}/claude/.claude/skills/pr/scripts/preflight.sh" "${home}/.claude/skills/pr/scripts/preflight.sh"
  ln -s "${DOTFILES_DIR}/claude/.claude/skills/pr/scripts/test_preflight.sh" "${home}/.claude/skills/pr/scripts/test_preflight.sh"
  printf '%s\n' 'other' > "${home}/.claude/skills/other/SKILL.md"

  run_link "${home}" install > /dev/null

  local rel
  for rel in .claude/skills/pr/SKILL.md .claude/skills/pr/scripts/preflight.sh .claude/skills/pr/scripts/test_preflight.sh; do
    if [ -e "${home}/${rel}" ] || [ -L "${home}/${rel}" ]; then
      fail "the stale pr skill link ${rel} survived install"
    fi
  done
  if [ -e "${home}/.claude/skills/pr/scripts" ] || [ -e "${home}/.claude/skills/pr" ]; then
    fail "the emptied pr skill directories survived install"
  fi
  if [ ! -f "${home}/.claude/skills/other/SKILL.md" ]; then
    fail "an unrelated skill file was removed with the pr skill cleanup"
  fi

  rm -rf "${home}"
}

test_unrelated_pr_skill_link_survives() {
  echo "a pr skill link owned by something else is left alone"
  local home
  home="$(make_home)"
  mkdir -p "${home}/.claude/skills/pr" "${home}/elsewhere"
  printf '%s\n' 'elsewhere' > "${home}/elsewhere/SKILL.md"
  ln -s "${home}/elsewhere/SKILL.md" "${home}/.claude/skills/pr/SKILL.md"

  run_link "${home}" install > /dev/null

  if [ ! -L "${home}/.claude/skills/pr/SKILL.md" ]; then
    fail "an unrelated pr skill link was deleted"
  fi

  rm -rf "${home}"
}

readonly FRAGMENT="${DOTFILES_DIR}/merge/.claude/settings.json"

# Fail unless no merge temp file is left beside the settings file.
assert_no_merge_temp() {
  local leftover
  for leftover in "$1".merge.*; do
    if [ -e "${leftover}" ]; then
      fail "a temporary merge file was left behind: ${leftover##*/}"
    fi
  done
}

test_settings_fragment_is_merged() {
  echo "the Claude settings fragment is merged into the real settings file"
  local home live
  home="$(make_home)"
  live="${home}/.claude/settings.json"

  # A fresh home gets the fragment as a regular file with the umask's mode.
  (umask 022 && run_link "${home}" install > /dev/null)
  if [ -L "${live}" ] || [ ! -f "${live}" ]; then
    fail ".claude/settings.json was not created as a regular file"
  elif ! jq -e --slurpfile f "${FRAGMENT}" '. == $f[0]' "${live}" > /dev/null; then
    fail "a fresh .claude/settings.json differs from the fragment"
  fi
  if [ -z "$(find "${live}" -perm 644)" ]; then
    fail "a fresh .claude/settings.json did not get mode 644 under umask 022"
  fi

  # An existing file keeps the tools' own keys; fragment keys win, and
  # nested objects merge key by key. 640 differs from mktemp's 0600, so this
  # proves the mode is copied rather than left at the temp file's default.
  printf '%s\n' \
    '{"hooks":{"Stop":[{"hooks":[]}]},"cleanupPeriodDays":30,"modelSettings":{"other-model":{"effortLevel":"low"}}}' \
    > "${live}"
  chmod 640 "${live}"
  run_link "${home}" restow > /dev/null
  jq -e '.hooks.Stop | length == 1' "${live}" > /dev/null \
    || fail "merge dropped a key the fragment does not manage"
  jq -e --slurpfile f "${FRAGMENT}" \
    '.cleanupPeriodDays == $f[0].cleanupPeriodDays' "${live}" > /dev/null \
    || fail "merge did not let the fragment win a conflicting key"
  jq -e '.modelSettings["other-model"].effortLevel == "low"' "${live}" > /dev/null \
    || fail "merge replaced a nested object instead of merging it"
  if [ -z "$(find "${live}" -perm 640)" ]; then
    fail "merge did not keep the existing file mode"
  fi
  assert_no_merge_temp "${live}"

  # A run with nothing to change leaves the file untouched, and check reports
  # nothing to merge. Backdating the file makes a rewrite visible without
  # depending on a platform's ls time format.
  local marker="${home}/marker" output
  touch -t 200101010000 "${marker}"
  touch -t 200001010000 "${live}"
  run_link "${home}" restow > /dev/null
  if [ "${live}" -nt "${marker}" ]; then
    fail "an up-to-date settings file was rewritten"
  fi
  output="$(run_link "${home}" check 2>&1)"
  if grep -q '^MERGE:' <<< "${output}"; then
    fail "check reported a merge for an up-to-date settings file"
  fi

  # uninstall leaves the merged file, with the tools' keys, in place.
  run_link "${home}" uninstall > /dev/null
  if [ ! -f "${live}" ] || ! jq -e '.hooks.Stop' "${live}" > /dev/null; then
    fail "uninstall removed or changed the merged settings file"
  fi

  rm -rf "${home}"
}

test_check_does_not_merge() {
  echo "check reports a pending merge without writing it"
  local home live output
  home="$(make_home)"
  live="${home}/.claude/settings.json"

  output="$(run_link "${home}" check 2>&1)"
  if ! grep -q '^MERGE: merge/.claude/settings.json' <<< "${output}"; then
    fail "check did not report the merge for a fresh home"
  fi
  if [ -e "${live}" ]; then
    fail "check created .claude/settings.json"
  fi

  mkdir -p "${home}/.claude"
  printf '%s\n' '{"cleanupPeriodDays":30}' > "${live}"
  output="$(run_link "${home}" check 2>&1)"
  if ! grep -q '^MERGE: merge/.claude/settings.json' <<< "${output}"; then
    fail "check did not report the pending settings merge"
  fi
  if [ "$(cat "${live}")" != '{"cleanupPeriodDays":30}' ]; then
    fail "check modified .claude/settings.json"
  fi

  rm -rf "${home}"
}

test_unmergeable_settings_are_refused() {
  echo "unmergeable settings files are refused before anything is linked"
  local home live content output
  home="$(make_home)"
  live="${home}/.claude/settings.json"
  mkdir -p "${home}/.claude"

  # Each must be refused with a clear message, left unchanged, and stop
  # install before Stow links anything. Two concatenated objects matter most:
  # merging that stream would silently drop the fragment.
  for content in '{not json' '' '[]' 'null' '{"a":1}{"b":2}'; do
    printf '%s' "${content}" > "${live}"
    if output="$(run_link "${home}" install 2>&1)"; then
      fail "install succeeded despite settings content '${content}'"
    fi
    if ! grep -q '^Refusing to merge into .*settings.json' <<< "${output}"; then
      fail "settings content '${content}' was not refused with a clear message"
    fi
    if [ "$(cat "${live}")" != "${content}" ]; then
      fail "settings content '${content}' was modified"
    fi
    if [ -n "$(find "${home}" -type l)" ]; then
      fail "install linked packages despite settings content '${content}'"
      run_link "${home}" uninstall > /dev/null 2>&1 || :
    fi
    assert_no_merge_temp "${live}"
  done

  # A directory is reported as such, not as invalid JSON.
  rm -f "${live}"
  mkdir "${live}"
  output="$(run_link "${home}" restow 2>&1)" && fail "restow succeeded despite a directory at the settings path"
  grep -q 'not a readable regular file' <<< "${output}" \
    || fail "a directory at the settings path was not reported as such"
  rmdir "${live}"

  # A read-only file is refused before anything is linked, and no temp file
  # is left behind.
  printf '%s\n' '{}' > "${live}"
  chmod 400 "${live}"
  if output="$(run_link "${home}" install 2>&1)"; then
    fail "install succeeded despite a read-only settings file"
  fi
  grep -q 'not writable' <<< "${output}" \
    || fail "a read-only settings file was not reported as such"
  if [ "$(cat "${live}")" != '{}' ]; then
    fail "a read-only settings file was modified"
  fi
  if [ -n "$(find "${home}" -type l)" ]; then
    fail "install linked packages despite a read-only settings file"
    run_link "${home}" uninstall > /dev/null 2>&1 || :
  fi
  assert_no_merge_temp "${live}"
  chmod 600 "${live}"

  # A symlink is neither replaced nor written through.
  rm -f "${live}"
  printf '%s\n' '{}' > "${home}/elsewhere.json"
  ln -s "${home}/elsewhere.json" "${live}"
  if run_link "${home}" restow > /dev/null 2>&1; then
    fail "restow succeeded despite a symlinked settings file"
  fi
  if [ ! -L "${live}" ] || [ "$(cat "${home}/elsewhere.json")" != '{}' ]; then
    fail "a symlinked settings file was replaced or written through"
  fi

  rm -rf "${home}"
}

test_concurrent_write_is_not_lost() {
  echo "a settings write made while the merge computes is kept, not overwritten"
  local home bin live real_jq
  home="$(make_home)"
  bin="$(make_home)"
  live="${home}/.claude/settings.json"
  real_jq="$(command -v jq)"
  mkdir -p "${home}/.claude"
  printf '%s\n' '{"tool":1}' > "${live}"

  # Stand in for Claude Code saving the file between the merge's read and its
  # rename: the second merge computation (restow's apply, after its preflight
  # check) rewrites the live file before handing over to the real jq.
  cat > "${bin}/jq" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *'.[0] * .[1]'*)
    n=\$((\$(cat "${bin}/count" 2>/dev/null || echo 0) + 1))
    echo "\${n}" > "${bin}/count"
    [ "\${n}" -ne 2 ] || printf '%s\n' '{"tool":2}' > "${live}"
    ;;
esac
exec "${real_jq}" "\$@"
EOF
  chmod +x "${bin}/jq"

  if PATH="${bin}:${PATH}" run_link "${home}" restow > /dev/null 2>&1; then
    fail "restow succeeded although the settings file changed during the merge"
  fi
  if [ "$(cat "${live}")" != '{"tool":2}' ]; then
    fail "a settings write made during the merge was overwritten"
  fi
  assert_no_merge_temp "${live}"

  run_link "${home}" uninstall > /dev/null 2>&1 || :
  rm -rf "${home}" "${bin}"
}

test_usage_is_rejected() {
  echo "an unknown subcommand exits non-zero"
  local home
  home="$(make_home)"

  if run_link "${home}" bogus > /dev/null 2>&1; then
    fail "an unknown subcommand succeeded"
  fi

  rm -rf "${home}"
}

if ! command -v stow > /dev/null 2>&1; then
  echo "GNU Stow is required. Install it with: brew install stow" >&2
  exit 1
fi

if ! command -v jq > /dev/null 2>&1; then
  echo "jq is required. Install it with: brew install jq" >&2
  exit 1
fi

# A mise shim for jq would run mise inside each scratch HOME, which reads the
# linked mise config and records it under .local/state. Put the real binary
# first so the scratch HOME holds only what link.sh creates.
for jq_bin in $(type -ap jq); do
  case "${jq_bin}" in
    */mise/shims/*) ;;
    *)
      PATH="$(dirname -- "${jq_bin}"):${PATH}"
      break
      ;;
  esac
done

test_install_creates_expected_links
test_shared_directories_are_not_links
test_uninstall_removes_every_link
test_existing_skill_lock_is_adopted
test_conflict_prevents_skill_lock_adoption
test_conflict_is_refused
test_stale_codex_hook_link_is_dropped
test_unrelated_dangling_link_survives
test_recreated_hook_file_is_recovered
test_stale_pr_skill_links_are_dropped
test_unrelated_pr_skill_link_survives
test_settings_fragment_is_merged
test_check_does_not_merge
test_unmergeable_settings_are_refused
test_concurrent_write_is_not_lost
test_usage_is_rejected

if [ "${failures}" -ne 0 ]; then
  printf '\n%d check(s) failed\n' "${failures}" >&2
  exit 1
fi

echo
echo "all checks passed"
