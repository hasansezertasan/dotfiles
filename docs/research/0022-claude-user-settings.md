# Claude Code user settings in the dotfiles

Research snapshot: 2026-12-03 on macOS 27.0.1, Claude Code 2.1.334.

## Executive conclusion

`~/.claude/settings.json` cannot be stowed. It is 65 KB, and 51 KB of it is
hooks that other tools inject with absolute paths. It also holds plugin state
and work-specific auto-mode context, and Claude Code replaces the file with an
atomic rename. About seven keys are portable. The best fit is to track only
those keys as a fragment and deep-merge the fragment into the real file.

## Inventory method

Each top-level key was measured with `jq`/`python3`. Hook commands were
grouped by text to find their source. Absolute home paths were found with
`grep`. Claude Code's settings behaviour comes from the official docs:
[Settings](https://code.claude.com/docs/en/settings.md),
[Managed settings](https://code.claude.com/docs/en/managed-settings.md),
[CLI reference](https://code.claude.com/docs/en/cli-reference.md) and
[issue #78162](https://github.com/anthropics/claude-code/issues/78162).

## Top-level keys

| Key | Size (bytes) | Classification |
| --- | ---: | --- |
| `hooks` | 51,238 | generated-state: 15 Orca entries, 14 Open Island entries with `/Users/...` paths, 1 herdr hook |
| `autoMode` | 4,364 | machine-specific: employer domains, secret names and a workspace path |
| `enabledPlugins` | 2,320 | generated-state: rewritten by `/plugin` |
| `_openIslandOriginalStatusLine` | 1,911 | generated-state: Open Island installer backup |
| `extraKnownMarketplaces` | 1,253 | generated-state: rewritten by `/plugin` |
| `statusLine` | 110 | machine-specific: absolute Open Island path |
| `cleanupPeriodDays`, `attribution`, `model`, `modelSettings`, `theme`, `tui`, `skipDangerousModePermissionPrompt` | < 100 each | portable-config |

No credentials were found in the file. The file mode is `644`.

## Claude Code settings layering

- At user scope, only one file exists: `~/.claude/settings.json`. User scope
  has no `settings.local.json`, no `settings.d/`, and no `include` or `extends`
  key.
- `--settings <file>` adds one file, but only for that session. Launches that
  do not pass it get no value from it, for example the desktop app, an IDE or
  Orca-spawned sessions. For `cleanupPeriodDays`, such a launch would apply the
  30-day default and could delete old transcripts.
- `managed-settings.d/` drop-ins exist under
  `/Library/Application Support/ClaudeCode/`. Using them needs admin rights.
  They override every other level, so the values are locked. A drop-in that
  fails to parse stops Claude Code from starting.
- Claude Code writes the file atomically, with a temp file and `rename`. Issue
  #78162 reports that it follows a symlink only one hop, and that a longer
  chain is replaced by a regular file without an error. Orca and Open Island
  also rewrite the file. Their write behaviour was not verified.

## Merge behaviour

`jq -s '.[0] * .[1]'` merges objects deeply, and the right-hand side wins.
Arrays are replaced, not combined. The fragment holds no arrays, so this does
not matter today. Because the live file stays a regular file, the question of
writing through a symlink does not apply. The merge writes beside the file and
renames, and it keeps the existing file mode. On this machine the first real
merge was a no-op, because the live values already matched the fragment.
