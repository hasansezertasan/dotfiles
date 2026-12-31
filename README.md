# dotfiles

Personal macOS configuration, managed with GNU Stow.

## Setup

With Homebrew, Git, and Zsh available, run:

```sh
./bootstrap.sh
```

The bootstrap installs the `Brewfile` dependencies, checks for symlink
conflicts, clones Oh My Zsh when needed, activates the managed links, and
applies the macOS settings below. It preserves valid existing installations and
refuses to overwrite conflicting paths.

Homebrew packages are declared in the repository's `Brewfile` and installed with
`brew bundle`. The bootstrap passes `--no-upgrade`, so already-installed
formulae keep their current version. Inspect or upgrade them directly with:

```sh
brew bundle check --file Brewfile
brew bundle upgrade --file Brewfile
```

The `Brewfile` declares casks as well as formulae. It is a curated list rather
than a dump of everything installed, so an app has to be added deliberately.

Formulae from the personal tap need that tap's trust declared in the same file.
Homebrew will not load a formula from an untrusted third-party tap and
`brew bundle` cannot prompt, so a bare `tap` line makes the bootstrap fail.
Adding a formula to the tap means adding it to both the install list and the
`trusted:` list.
Zed is required rather than optional: the macOS settings below make it the
default handler for a list of file types, which needs the app present.

## Symlinks

Configuration is grouped into explicit Stow packages. The link script currently
manages `agents`, `atuin`, `claude`, `codex`, `delegate-skills`, `gh`, `git`,
`mise`, `olink`, `opencode`, `pi`, `ssh`, `zed`, and `zsh`; it intentionally does not discover packages so that
adding a directory to the repository cannot unexpectedly change `$HOME`.

Preview changes before installing:

```sh
./link.sh check
```

Manage the links with:

```sh
./link.sh install
./link.sh restow
./link.sh uninstall
```

The script uses Stow's `--no-folding` option. Files inside shared directories
such as `~/.claude` and `~/.config` are linked individually, leaving those
directories available for application-owned state.

Existing files and incorrect links are treated as conflicts. The sole exception
is a regular `~/.agents/.skill-lock.json`: `install` and `restow` adopt that
portable manifest into the `agents` package, preserving its local contents
before linking it. Move or back up every other conflicting target explicitly,
then rerun the script.

### Git

The `git` package links `~/.gitconfig`. Git resolves the symlink when writing,
so `git config --global` edits the tracked file in place and shows up as a
repository change instead of replacing the link.

An existing `~/.gitconfig` is a conflict like any other target. Move it aside
once, then install:

```sh
mv ~/.gitconfig ~/.gitconfig.backup
./link.sh install
```

The same applies to any newly managed path other than the agents skill lock.
Stow abandons the whole invocation on a conflict, so the skill lock is adopted
only after the remaining packages have passed a simulated preflight.

### Command-line tools

The `gh`, `mise`, and `atuin` packages link a single configuration file each:
`~/.config/gh/config.yml`, `~/.config/mise/config.toml`, and
`~/.config/atuin/config.toml`. All three tools write to their configuration
through the symlink, so `gh config set`, `mise use -g`, and `atuin config set`
keep working and their changes appear as repository changes.

`~/.config/gh/hosts.yml` is deliberately excluded and gitignored. GitHub CLI
keeps the token in the system keyring when one is available, but writes it into
that file when one is not, so the path must never become tracked.

Because Git records only `644` and `755`, linking a configuration file that was
`600` makes it group- and world-readable. That is acceptable for these three,
which hold no credentials, and is a further reason to keep `hosts.yml` out.

### Additional tool configuration

The `agents` package manages only `~/.agents/.skill-lock.json`, the portable
manifest used by the `skills` CLI to restore globally installed skills. The
generated `~/.agents/skills/` content remains local and ignored. The CLI writes
through the manifest symlink, so global skill additions and updates remain
visible as repository changes. On a machine that already has a regular
manifest, `link.sh check` previews its adoption and `link.sh install` or
`link.sh restow` adopts it into the repository package before creating the
symlink; the local manifest is therefore preserved as the source of truth.

`~/.claude/settings.json` is merged, not linked (ADR 0029). The file is
mostly hooks that Orca and Open Island inject with absolute paths, plus
plugin and work-specific auto-mode state, and Claude Code replaces it with an
atomic rename. The portable keys (`cleanupPeriodDays`, `attribution`, `model`,
`modelSettings`, `theme`, `tui`, `skipDangerousModePermissionPrompt`) live in
`merge/.claude/settings.json`. `link.sh install` and `restow` deep-merge that
fragment into the real file with `jq`: fragment keys win, every other key is
kept, and the file is rewritten only when something changes. `link.sh check`
prints a `MERGE:` line when a merge is pending. `install` and `restow` check the
file before Stow runs. They refuse to merge, and change nothing, when it is not
a single JSON object in a readable, writable regular file, or when it is a
symlink. If another tool saves the file while the merge computes, the merge
stops without overwriting that save; run it again. A save in the instant
between that last check and the rename can still be lost, because Claude Code
takes no lock, so run the merge while no session is changing settings.
`uninstall` leaves the file alone.
An in-app change to a managed key (`/model`, `/effort`, `/config`) is
overwritten on the next merge, so make it in the fragment instead. To manage
another key, add it to the fragment.

The `codex` package manages only `~/.codex/AGENTS.md`, a link that resolves to
the `claude` package's `CLAUDE.md` so Codex reads the same global instructions.
It does not manage `hooks.json` (ADR 0017). A hand-made `~/.codex/AGENTS.md`
link is a conflict: remove it once, then run `./link.sh install`.

The `pi` package manages only `~/.pi/agent/AGENTS.md`, a link to the `claude`
package's `CLAUDE.md`. Authentication, models, sessions, extensions, and
settings in `~/.pi/agent` stay untracked. As with `codex`, a hand-made link at
that path is a conflict: remove it once, then run `./link.sh install`.

The `ssh` package manages only `~/.ssh/config`. Private keys, host keys,
`known_hosts`, sockets, and other machine-maintained SSH data must remain
untracked. The repository ignore rules allow only the config file inside this
package.

The `olink` package manages `~/.config/olink/pins.json`.

The `opencode` package manages the canonical global `opencode.jsonc`, an
`AGENTS.md` link to the `claude` package's `CLAUDE.md`, and the
dependency manifest used by locally installed plugins. OpenCode automatically
loads JavaScript files from `~/.config/opencode/plugins`, so the Open Island
plugin, its installer marker, and `node_modules` remain application-managed.

The `zed` package manages only `~/.config/zed/settings.json`. Zed's prompt
database and other mutable state remain outside the repository. Zed's behaviour
when saving settings through a symlink has not been verified; after changing a
setting in the interface, confirm the path is still linked:

```sh
ls -l ~/.config/zed/settings.json
```

The `delegate-skills` package manages `~/.config/delegate-skills/config.json`,
a read-only configuration file for delegate-fleet lane settings.

Codex's `hooks.json` is not managed. Its hook definition was a package until
the installer that writes `~/.codex/hooks.json` proved to rewrite `$HOME` into an
absolute user path on every run; see ADR 0017. Authentication, history,
sessions, databases, caches, and `config.toml` were already excluded.

### Zsh

The `zsh` package links `.zshrc` and the portable configuration fragments under
`~/.config/zsh/conf.d`. Machine-specific configuration and secrets can be put in
the untracked `~/.zshrc.local`, which is sourced last when present.

`.zprofile` is deliberately unmanaged because it currently contains local
OrbStack and TinyTeX setup. `.zshenv` should only be added if a setting must be
available to every Zsh process, including non-interactive shells.

## macOS settings

After installing shell dependencies and links, `bootstrap.sh` applies macOS
preferences. It is executable configuration, not a dotfile, and is therefore
not part of any Stow package.

## Checks

Tracked shell scripts are checked with ShellCheck, and the Zsh package gets a
parse-only check:

```sh
git ls-files -z '*.sh' | xargs -0 shellcheck
git ls-files -z 'zsh/.zshrc' 'zsh/*.zsh' | xargs -0 -n1 zsh -n
```

`link.sh` has a behavioural test that runs it against a scratch `HOME`, so it
never touches the real home directory:

```sh
./link_test.sh
```

It checks that `install` creates every expected link, that `--no-folding`
leaves `~/.claude` and `~/.config` as real directories, that `uninstall`
reverses cleanly, and that an existing file is refused rather than overwritten
or adopted. It also checks that the Claude settings fragment is
merged without dropping other keys or changing the file mode, that `check` and
`uninstall` do not write it, that an unmergeable settings file is refused before
anything is linked, and that a save made during the merge is kept.

The `CI` workflow runs all of these on every push to `main` and on every pull
request. Each uses a pathspec rather than a fixed file list, so a new script or
Zsh fragment is covered without editing the workflow.

`zsh -n` needs one invocation per file. It reads a single script and treats any
further arguments as positional parameters, so passing several files at once
would silently check only the first — hence `xargs -n1`.

## Agent skills

Project skills are declared in `skills-lock.json` and their generated files
under `.agents/skills/` are tracked as `linguist-generated` content (see
`.gitattributes`) — do not edit them by hand. Regenerate them with:

```sh
npx skills experimental_install
```

### Hook for opening PRs and issues

`bootstrap.sh` does not install this one. The personal `pr` skill has a hook that
blocks `gh pr create` and `gh issue create` until existing work was checked
([ADR 0031](docs/adr/0031-check-for-existing-work-before-publishing.md)). Once
the skill is linked, run this once per machine:

```sh
bash ~/.agents/skills/pr/scripts/install_guard.sh
```

Then open `/hooks` in Codex and trust the new hook. Codex skips it until then.
