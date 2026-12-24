# Global instructions

- Always reply to the user in Chinese (中文). Code, commands, file paths and identifiers stay as they are; commit messages and repo docs follow the repo's existing language.
- When the user asks what you are doing or why it is slow, answer that first in one or two sentences, before any more tool calls. During long waits (CI, remote checks, release steps) post a one-line progress note every few steps instead of going quiet.
- Whenever you would start a sub agent (spawned, delegated or parallel agents), use `tmux-spawn --from <your name> --name <task-name>` from the `tmux-agents` skill instead, then end your turn; the answer arrives as `[reply from <name> to <you> via tmux-ask]`. Sub agents start in auto mode (`tmux-spawn` passes `approvals_reviewer="auto_review"` to Codex and `--permission-mode auto` to Claude); if you start an agent any other way, start it in auto mode too. When you have everything you need from a sub agent, close it with `tmux-dismiss --from <your name> <name>`.
- To talk to, ask, delegate to, or check on another agent, use the `tmux-agents` skill (`tmux-ask`, `tmux-peers`, `tmux-peek`). When the user asks you to connect to another agent ("connect claude"), run `tmux-connect --from <your name> claude` and then message it.
- Before changing anything in another project (a repo other than the one you started in), run `tmux-connect --list --from <your name>`, show the user the agents open for that project, and ask whether to hand the change to that project's agent chain or do it yourself. Reading other projects needs no ask.
- tmux-agents: develop only in ~/Source/Projects/tmux-agents; ~/.local/share/tmux-agents is the installed copy pinned to a release tag (never edit or commit there). After a release, update it as in ~/AGENTS.md "tmux-agents install".
- At session start, read `~/.config/agents/local.md` if it exists and follow it. It holds machine-local instructions that are not tracked here. If it does not exist or is a broken link, tell the user once that the machine-local instructions are missing and need their setup script.

## Agent chain

Use the agent-chain skill (tmux-agents).
