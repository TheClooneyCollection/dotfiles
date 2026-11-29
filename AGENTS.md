# AGENTS.md

Notes for AI agents working in this dotfiles repo.

Claude also loads this file in every project under `~`. The rules just below apply only to the dotfiles repo, and a project's own AGENTS.md wins. The sections after them are steps that other projects point to.

- The Git repo root is `~/`. Dotfile directories like `.emacs.d/` are tracked subdirectories, not separate repos.
- Run shell and Git commands from the current working directory with relative paths. Do not use `git -C` or absolute paths in commands.
- This repo is mostly allowlisted through `.gitignore`. If a new root file should be tracked, update `.gitignore` explicitly.
- Follow the existing commit style: `feat(scope): ...`, `docs(scope): ...`, `chore(scope): ...`.
- `.claude/settings.json` denies Agent, Artifact, Workflow and ScheduleWakeup and hides rarely used skills with `skillOverrides` to keep each session's fixed context small. Measure with the `agents-usage` skill before re-enabling any of them.
- Keep `main` linear: no merge commits. Land a branch with `git merge --ff-only`; if it does not fast-forward, rebase the branch onto `main` first. Never pass `--no-ff` or merge `main` into a branch.
- Releases are time-versioned, not semver. Use `vYYYY.MM.X`, where `YYYY` is the year, `MM` is the zero-padded month, and `X` is that month's release counter starting at `0`.
- Keep the month zero-padded consistently. Existing tags show an older inconsistency (`v2026.5.1` vs `v2026.05.0`); prefer `vYYYY.MM.X`.
- Do not imply semver meaning in release numbers. They are chronological snapshot labels for this dotfiles repo.
- Keep docs concise and practical. Add local workflow notes where future agents are likely to make the same mistake.

## Own skills

- The user's own skills live in `~/Source/Projects/skills` (https://github.com/TheClooneyCollection/skills). `.agents/skills/clooney/` is a vendored copy; never edit it.
- Change a skill there and push to `main`. Then always update it here in the same task, without asking: `.bin/skill-manager update --source clooney` (plus `import --source clooney skills/<name>` and its three `.gitignore` link lines for a new skill), and commit. It tracks latest `main`; do not pin `--ref`.
- `maintain-skills` stays in `.agents/skills/local/` because it drives `.bin/skill-manager`.

## tmux-agents install

- tmux-agents is developed in `~/Source/Projects/tmux-agents`. `~/.local/share/tmux-agents` is the installed copy: a clean clone of https://github.com/TheClooneyCollection/tmux-agents checked out detached at the newest commit under test (`main` or a mission branch, fetched as soon as it is committed). After a release it moves to the tag only if nothing newer is installed. It is not tracked by dotfiles; never edit or commit in it.
- After each tmux-agents release, the agent that released it updates the installed copy (these `git -C` commands are the user's explicit exception to the no-`git -C` rule):
  1. `git -C ~/.local/share/tmux-agents fetch --tags`
  2. `git -C ~/.local/share/tmux-agents checkout vX.Y.Z`
  3. `cd ~/.local/share/tmux-agents && ./install.sh`. Checkout alone leaves the copied Codex rules (`~/.codex/rules`, `~/.codex-2nd/rules`) stale; `install.sh` refreshes them.
  4. Commit the refreshed `.codex/rules` and `.codex-2nd/rules` here: `chore(tmux-agents): update rules to vX.Y.Z`.
  5. `tmux-agents --chip-layout on`
- Roll back by checking out the previous tag the same way, then rerun `install.sh`.
- After each tmux-agents release, add a timeline entry for it on the blog (blog.clooney.io), using the tagged commit's time.
