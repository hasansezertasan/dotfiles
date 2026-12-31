# Check for Existing Work Before Opening PRs and Issues

## Context and Problem Statement

`claude/.claude/CLAUDE.md` is linked as the global instructions for Claude
Code, Codex, pi, and opencode. It requires approval before a PR or issue is
opened, but not a check for whether the work already exists. An agent opened a
PR that repeated one from the day before, because a quoted `gh search` matches
only the exact phrase and returned nothing. Earlier, an agent filed an issue
that had no real use case.

## Considered Options

* Add a global rule, and enforce it with a hook installed by the `pr` skill (chosen)
* Only add the global rule
* Keep a memory note in the affected project

## Decision Outcome

Chosen option: "Add a global rule, and enforce it with a hook installed by the
`pr` skill". The rule reaches every agent and says what to check. The hook
stops an agent that skips it.

A project memory note reaches one agent in one project, while many agents work
in parallel in many worktrees. A rule alone still depends on being followed.

### Consequences

* The hook is not in `merge/.claude/settings.json`. That merge replaces whole
  arrays ([ADR 0029](0029-merge-portable-claude-settings.md)), so it would drop
  the `PreToolUse` hooks that other tools add.
* The hook must be installed once per machine with the skill's
  `install_guard.sh`, and Codex must be told to trust it. The README has the
  steps.
* Pi has no hook, so there only the rule applies.
