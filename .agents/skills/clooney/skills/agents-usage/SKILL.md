---
name: agents-usage
description: Measure where Claude Code and Codex tokens go, per project, day, model, agent or chain role from local transcripts, and the fixed context a fresh session starts with. Use when the user asks who or what used the most Claude or Codex tokens, why usage or cache read is high, or how big a new session's context is.
---

## Who used the tokens

Run [scripts/agents-usage](scripts/agents-usage) (in this skill's folder) with Python 3; `--help` lists the flags (`--by`, `--days`, `--today`, `--since`, `--limit`, `--source`, `--codex-home`). It scans every transcript, so allow a few minutes of timeout.
- For a 5-hour limit window, use `--since HH:MM` (local time today) or `--since YYYY-MM-DDTHH:MM`. To find when heavy use started, rerun with a few earlier `--since` times and compare totals.
- Rows are wide. Read them with `awk '{print $1, $(NF-2), $(NF-1), $NF}' | column -t` (name, total, requests, avg context).
- Agent names come from the first tmux-ask message a session received; `(unnamed)` is a session nobody messaged. For chain roles, group `--by agent` names on their `-main` / `-secondary` suffix; the rest are sub agents.
- Claude transcripts come from `$CLAUDE_CONFIG_DIR` or `~/.claude`. `--source codex` or `all` reads `$CODEX_HOME` or `~/.codex`, plus any extra homes in `AGENTS_USAGE_CODEX_HOMES` (path-separated) or `--codex-home`. Ask the user about a second Codex account before reporting Codex totals. Rows lead with the account (the home's folder name without its dot), and each account gets its own total. Never add the totals across accounts. Codex input is net of cached input, its output includes reasoning, and it logs no cache writes. Codex agent names come from tmux-agents session records. `codex-auto-review` rows are guardian approval reviews, counted under the agent they reviewed.
- Cache read ≈ avg context × requests. High avg context means long sessions; high requests means many tool calls, messages or polling. Name which one drives the top rows.

## Fixed overhead of a new session

- Headless: `claude -p "reply with just ok" --output-format json --max-turns 1` and sum `input_tokens + cache_read_input_tokens + cache_creation_input_tokens`. Test a cut before making it with `--disallowedTools X` or `--settings '{...}'` and diff against the baseline.
- Headless misses Artifact, AskUserQuestion and SendFeedback and undercounts skills. For those, ask the user to run `/context` in a fresh session; trust its total, not the System tools row. Its percentage is of `autoCompactWindow` when settings set one, while a status line may divide by the model's own window and read lower. Check the window size the status line shows before treating the gap as a bug.
- Knobs in Claude settings (`~/.claude/settings.json` or the project's `.claude/settings.json`): `permissions.deny` (whole tool names), `skillOverrides` (`off` / `user-invocable-only` / `name-only`), `env.ENABLE_CLAUDEAI_MCP_SERVERS`. Check what is already there before adding.
- Measure before recommending a cut; early guesses here were wrong both ways.
