# collaborated-machine-cleanup

When the machine slows down, the agent finds what is eating CPU and memory, and asks each tmux project's main agent to close its own stale agents instead of killing them.

**Why:** "What is eating my performance?" Usually agents left running across tmux projects. This measures what is heavy, asks each project's main to wrap up and dismiss what has landed, and shows memory and swap before and after.

**Use it:** when the fan is loud, the machine is slow or memory is tight, ask "what is eating my performance?", or ask it to clean up agents across tmux projects.

## What it does

- Ranks CPU and memory use per program.
- Maps every Claude and Codex process to its tmux pane and flags agents that look stale.
- Quits heavy apps only with your OK, gracefully; reports unknown heavy processes instead of stopping them.
- Sends each project's main one request to wrap up and dismiss what has landed, skipping projects with a mission still running.
- Reports process count, memory and swap before and after.

## Needs

macOS, bash, tmux and [tmux-agents](https://github.com/TheClooneyCollection/tmux-agents).

## Files

- [SKILL.md](SKILL.md): agent instructions.
- [scripts/agent-sessions.sh](scripts/agent-sessions.sh): lists each agent process with its memory, run time, pane and directory.
