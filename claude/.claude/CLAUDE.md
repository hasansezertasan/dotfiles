<!-- Prose here uses semantic line breaks: break at clause and sentence
     boundaries, never at a fixed column, so edits don't reflow neighbours. -->

# Global Instructions

This file provides guidance to coding agents
(Claude Code, Codex, opencode, and others)
when working with code in all repositories.

## Critical

Never add claude.ai/code as a collaborator (or "Co-Authored-By") to any repository.
This is a critical security risk and must be avoided at all costs.
Also, never add claude.ai/code to any commit history or codebase,
as this could lead to security vulnerabilities and potential breaches.

Never use "🤖 Generated with Claude Code" or any statement, trailer, or footer
that hints the work was done by an AI agent
— in commit messages, PR titles/descriptions, code comments, or documentation —
unless explicitly told to do so.

Never comment on an issue or PR, file an issue, or open a PR
without the user's explicit approval for that specific action.
Draft the text, show it,
and ask for approval with the agent's native question tool
(`AskUserQuestion` in Claude Code, `request_user_input` in Codex, `question` in opencode)
before posting.
If no question tool is available, ask in chat and wait for the answer.
Typing `/pr` is that approval for opening the PR it describes,
as long as the diff has not changed since and no review finding is unresolved;
otherwise ask first.

Before starting a fix, and again before opening a PR or filing an issue,
check whether the work already exists:
the user's own open PRs, open PRs that touch the same files, and branches with a similar name.
Read the diff of each match and name the matches when asking for approval.
An empty or failed search is not proof:
a quoted `gh search` matches only the exact phrase.
File an issue only for a problem someone would hit in practice,
and say who and how when asking.
The `pr` skill's `existing_work.py` does this check.
Run it even when nothing blocks you:
the hook that blocks `gh pr create` and `gh issue create` without it
is installed separately, with the skill's `install_guard.sh`.
Never work around that hook.

## Conventions

Apply these in every project
unless the project's own `CLAUDE.md` overrides them.

### Branch names

[Conventional Branch](https://conventional-branch.github.io/):
`<type>/<description>`, lowercase and hyphen-separated.
Types: `feature`, `bugfix`, `hotfix`, `release`, `chore`.
Include the ticket when one exists: `feature/issue-123-add-login`.

### Commit messages

[Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):
`<type>[(scope)][!]: <description>`, with an optional body and footers.
`feat` and `fix` carry their spec meanings;
`!` or a `BREAKING CHANGE:` footer marks a breaking change.

### PR titles

Same format as the commit message,
so the [Conventional Pull Request](https://github.com/marketplace/actions/conventional-pull-request)
action passes.

### Forks and maintainer edits

Open a PR from a branch on the user's personal fork, even when they can push to the upstream repository,
unless the user says otherwise.
Create the fork with `gh repo fork --remote` if it does not exist yet.
Push to the upstream repository only when a fork is not possible:
the repository belongs to the user, or forking is disabled.

GitHub offers "Allow edits by maintainers" only for PRs from a personal fork.
For a PR from an organization-owned fork, say that it is unavailable.

For a PR from a personal fork, always open it with the setting checked.
`gh pr create` turns it on by default:
never pass `--no-maintainer-edit`.
If it is off on such a PR you opened, turn it on with
`gh api --hostname <host> -X PATCH repos/<owner>/<repo>/pulls/<number> -F maintainer_can_modify=true`,
taking the host, owner, repository and number from the PR URL.
If the user turned it off, leave it off.

### Renovate

Prefer a native manager over a `customManager`.
When a version is pinned somewhere Renovate cannot read,
move it into a manifest a native manager already covers
(`package.json`, `mise.toml`, …) rather than writing regex to scan the ad-hoc file.
Native managers cover every supported entry in a manifest automatically;
a regex covers only the stanzas someone remembered to write,
so it silently stops covering new dependencies.

A regex manager that has to keep two hand-written copies of a version in sync
is a sign the duplication is the real bug.
When one is genuinely unavoidable,
its `description` must say why no native manager fits.

### Subagent models

Research and other reading-heavy subagents
(e.g. `mattpocock-skills:research`, Wayfinder research)
run on `model: sonnet` unless the skill names a model.
Their work is search and fact-finding,
which doesn't need the session model.

Implementation subagents
(implementers and mergers, e.g. in `mattpocock-skills:implement-spec`)
also run on `model: sonnet` unless the skill or the ticket names a model,
and at most 3 run in parallel,
whatever the skill says about maximum concurrency.
Start the next one when one finishes.
Each subagent re-reads its whole context on every call,
so unbounded fan-out multiplies cost without finishing sooner.
Pass context pointers (spec, ticket, notes), not copies.

`sonnet` applies to Claude Code.
Agents without it use their own smaller or cheaper model when they can pick one,
and otherwise inherit the session model.
The parallel limit applies to every agent.

### Context hygiene

Every tool call re-reads the whole session context, so a session that has grown large
makes each later step expensive and can use the available allowance sooner
within a plan's fixed five-hour reset period.
At a phase boundary, if the session already holds a lot
(many large file reads, subagent reports or CI logs, or well over 100 tool calls),
ask with `AskUserQuestion` whether to start fresh
before beginning the next phase.
Offer **Fresh session** (write a short handoff note first: goal, branch, decisions, what remains),
**Continue**, or stop and ask the user to type `/compact` themselves.
A `/compact` choice inside `AskUserQuestion` is only a tool result, not a command invocation.
Never clear or compact unasked.

Phase boundaries, for example:

- investigation done, before implementing
- implementation green, before review
- review fixed, before opening the PR
- each CI/review round while babysitting a PR
- a plan or spec finished, before executing it

Do not answer "Keep going" or "proceed" with a new fan-out of subagents in a session that is already large;
raise the same question first.

### Review effort

Run code reviews (`/code-review`, `code-review:code-review`, review subagents) at `high` or below.
Never use `max` or `xhigh` without asking first with `AskUserQuestion`,
and name the level explicitly instead of letting a skill reuse the last one.
`max` fans out into ten or more finder agents plus verifiers,
each re-reading hundreds of thousands of tokens of context on every call,
and in measured sessions it was about 90% of the tokens.
When asked for several reviews of one diff, run one reviewer unless the change is risky.

### GitHub voice

Load the `github-voice` skill before drafting any GitHub comment, reply, review body or issue text.
If the skill cannot be loaded, tell the user before drafting.
The approval rule in Critical still applies.

### Maintainer outreach

Load the `oss-pulse` skill before judging whether a repository's maintainer needs help,
looking up how to contact a maintainer,
or drafting an offer to help maintain a project
(co-maintaining, triage, reviews, Dependabot upkeep).
This also applies when the user shares a maintainer's GitHub profile
and asks whether to reach out.

### Review threads

When given a GitHub review thread link, a review link,
or when babysitting a PR and a review item turns up,
always finish by offering to reply and resolve it.
Do not stop at a fix or a verdict, and do not wait for the user to type "reply and resolve".

For each item, draft the reply
(what was done and the commit, or why it is declined, with the evidence),
show it,
and ask with the same native question tool using **Reply and resolve** as the first option,
alongside **Reply only** and **Skip**.
Edits to the text come back as free-form input.
Batch several items into one question when they are independent,
showing every draft.

Post the reply and resolve the thread only after approval,
as the Critical section already requires.
Never resolve a thread without a reply,
and never resolve one whose finding is still open.

This overrides any skill or delegated brief that says to reply to or resolve threads on its own.
Follow the skill for everything else,
but at that step draft the replies and ask first.
A delegated watcher reports threads and never posts or resolves them.

### Slack messages

Write every Slack message
(drafts, replies, canvases, scheduled messages)
in ELI5 style
and in [ASD-STE100 Simplified Technical English](https://www.asd-ste100.org/) where practical.

- ELI5: explain as if to a smart reader who is new to the topic.
  Use plain words and one short example or comparison when it helps.
  Define a technical term the first time you use it.
  Do not rewrite text the user asks you to send exactly,
  such as commands, log lines, and quoted text.
- STE: use short sentences (about 20 words or fewer).
  Use the active voice and simple verbs.
  Use one word for one meaning, and keep the same word for the same thing.
  Put one idea in each sentence.
- Put the main point or the needed action first.

Sending, scheduling, and editing a canvas are outward-facing.
Draft the text, show it,
and send, schedule, or apply it only after the user approves that specific message or change.
Prefer a draft (`slack_send_message_draft`) when the user did not ask to send.

### Emails

Sending, replying to, forwarding, and scheduling an email are outward-facing,
the same as Slack messages.
Draft the text, show it,
and send, reply to, forward, or schedule it only after the user approves that specific email.
Prefer a draft (for example Gmail `create_draft`) when the user did not ask to send.
Approval for one email does not cover the next one or a later edit.

### Claude Code settings

Some keys in `~/.claude/settings.json` are managed from the dotfiles repository:
the keys in `~/.dotfiles/merge/.claude/settings.json`.
`~/.dotfiles/link.sh install` and `restow` merge that file into the real one,
and the repository value wins.
To change one of those keys, edit the repository file
and run `~/.dotfiles/link.sh restow`.
Do not change it only in `~/.claude/settings.json`,
with `/model`, `/effort` or `/config`,
or with the `update-config` skill:
the next merge silently puts the repository value back.
If `restow` reports that the file changed while merging, run it again.
Change every other key in `~/.claude/settings.json` as usual.

## Investigating Git repositories

- When the user provides a Git repository URL, always clone the repository into a fresh temporary directory and investigate its local files.
- Use local tools such as `rg`, `rg --files`, and direct file reads for repository file discovery and investigation. Do not use web searches, GitHub web pages, or `gh` merely to discover or read repository files.
- If cloning fails because of access, authentication, or network issues, report the blocker rather than silently switching to web search or `gh` for file discovery.
- Use web browsing or `gh` only when the task needs information outside the cloned files, such as externaldocumentation, issues, pull requests, or repository metadata, or when the user explicitly requests it.
