# agents-usage

Reports where Claude Code and Codex tokens go, from the transcripts already on your machine, and how much context a fresh session starts with.

**Why:** I wanted to know which agent or chain role used the most Claude tokens, why cache read was so high, and how much a new session cost before I typed anything. This answers from local transcripts and measures each cut before I make it.

**Use it:** ask who or what used the most Claude or Codex tokens, why usage or cache read is high, or how big a new session's context is.

## What it does

- Sums input, output, cache read and cache write tokens by project, day, model, project and day, agent or session, with request counts and average context per request.
- Limits the window with `--days`, `--today` or `--since` (for a 5-hour limit window).
- Reads Codex homes with `--source codex` or `all`, keeping a separate total per account.
- Names agents from tmux-agents messages and session records when [tmux-agents](https://github.com/TheClooneyCollection/tmux-agents) is in use.
- Measures a new session's fixed context headlessly and with `/context`, and tests a cut before you make it.

## Run

```sh
python3 skills/agents-usage/scripts/agents-usage --today --by agent
python3 skills/agents-usage/scripts/agents-usage --source all --since 09:00
```

Claude transcripts are read from `$CLAUDE_CONFIG_DIR` or `~/.claude`; Codex from `$CODEX_HOME` or `~/.codex`. Add more Codex homes with `--codex-home PATH` (repeatable) or `AGENTS_USAGE_CODEX_HOMES` (path-separated).

## Needs

Python 3, standard library only. Nothing leaves your machine.

## Files

- [SKILL.md](SKILL.md): agent instructions.
- [scripts/agents-usage](scripts/agents-usage): the report. Tests: `python3 tools/test_agents_usage.py`.
