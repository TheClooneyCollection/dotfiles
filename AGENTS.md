# AGENTS.md

Notes for AI agents working in this dotfiles repo.

Claude also loads this file in every project under `~`. The rules just below apply only to the dotfiles repo, and a project's own AGENTS.md wins. The section after them points to steps other projects need.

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

## Steps other projects point to

- Before changing one of the user's own skills, read `~/docs/own-skills.md` (where they live, pushing, updating the vendored copy here).
- After each tmux-agents release, the agent that released it reads `~/docs/tmux-agents-install.md` and follows it: update the installed copy, refresh and commit the Codex rules, add the blog timeline entry. Read it too before touching `~/.local/share/tmux-agents`.
