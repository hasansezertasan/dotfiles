# Merge Portable Claude Settings Instead of Linking

## Context and Problem Statement

`~/.claude/settings.json` holds settings that should be the same on every
machine, mainly `cleanupPeriodDays: 36500`, which keeps session transcripts.
Other examples are commit attribution, the model and the theme. The file is
65 KB of mostly other content. Orca and Open Island inject hooks with absolute
paths, `/plugin` rewrites plugin state, and auto mode stores work-specific
context. Claude Code also replaces the file with an atomic rename. Stowing the
whole file would publish machine and work data, and the symlink could be lost.

## Considered Options

* Merge a tracked fragment into the real file with `jq` from `link.sh`
* Alias `claude` to pass `--settings` with a tracked file
* Link a fragment into `managed-settings.d/`
* Stow the whole `settings.json`
* Leave the file unmanaged

## Decision Outcome

Chosen option: "Merge a tracked fragment into the real file with `jq` from
`link.sh`". It is the only option where every launch path reads the value from
the real file, without admin rights and without locking the settings.

`merge/.claude/settings.json` holds `cleanupPeriodDays`, `attribution`,
`model`, `modelSettings`, `theme`, `tui` and
`skipDangerousModePermissionPrompt`. `link.sh` lists the files it merges
explicitly, in `MERGED_FILES`, just as it lists `PACKAGES`. `install` and
`restow` deep-merge each fragment, with fragment keys winning. They write only
when the result changes, and they keep the file mode. `check` reports a pending
merge without writing it. `install` and `restow` check each target before Stow
runs, and refuse one that is a symlink, is not a readable and writable regular
file, or is not a single JSON object. A stream of several values matters most:
merging it would silently drop the fragment. Just before the rename, the merge
re-reads the target and stops if another tool saved it in the meantime. This
narrows the race but cannot close it: Claude Code, Orca and Open Island take no
lock, so a save between that re-read and the rename is still overwritten.
`uninstall` does not change the file.

The `--settings` alias was rejected because a launch without the alias, such
as the desktop app, an IDE or Orca, would use the 30-day default and could
delete transcripts. Managed drop-ins were rejected because they need `sudo`,
they lock the values, and a parse error blocks startup. Stowing the whole file
was rejected for the reasons above.

### Consequences

* Good, because `cleanupPeriodDays` and the other portable keys reach every
  Claude Code session on a new machine after `./link.sh install`.
* Good, because hooks, plugins and auto-mode context stay local and
  untracked.
* Bad, because an in-app change to a managed key (`/model`, `/effort`,
  `/config`) is not saved back to the repository, and the next merge overwrites
  it.
  The global `CLAUDE.md` tells agents to change managed keys in the fragment
  and run `link.sh restow`.
* Bad, because `link.sh` now requires `jq`. The Brewfile already installs it.
* Bad, because a merge that runs while a session saves settings can, in a short
  window, overwrite that save. Run it while no session is changing settings.
* Bad, because a key removed from the fragment stays in the live file until it
  is removed by hand. The repository `AGENTS.md` requires that step in
  the same change.

## Related Research

* [Claude Code user settings in the dotfiles](../research/0022-claude-user-settings.md)
