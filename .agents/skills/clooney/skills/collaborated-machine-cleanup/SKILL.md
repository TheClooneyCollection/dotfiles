---
name: collaborated-machine-cleanup
description: Free up a slow machine by finding what eats CPU and memory and getting each tmux project's main agent to close its own stale agents. Use when the fan is loud, the machine is slow or memory is tight, the user asks "what is eating my performance", or asks to clean up agents across tmux projects.
---

1. **Diagnose.** Find the top CPU and memory users, summed per program. Done: a ranked list with process count, memory and swap noted as the "before".
2. **Analyse agents.** Run [scripts/agent-sessions.sh](scripts/agent-sessions.sh) with bash (in zsh a variable named `path` overwrites `PATH`), alongside `tmux-connect --list`, which shows each pane's current task line. An agent is likely stale when its project already has a newer mission, its status says landed, done or LGTM, or it has run for a long time. tmux `pane_activity` can be 0, so don't use it for idle time. Done: suspected stale agents listed per project, with their status lines.
3. **Clean up apps.** Ask the user before quitting any app, then quit it gracefully (`osascript -e 'quit app "X"'`), never kill. Leave the user's own top-level sessions alone. Report unknown heavy processes (such as a test run) instead of stopping them. Done: every heavy app is quit with approval, kept, or reported.
4. **Collaborate.** Another project's agents belong to that project's main, so never dismiss them yourself. Send each project's main one `tmux-ask --any <main>` request listing the suspected stale agents (e.g. `agents-<project>`, `m12-worker`) and their status lines, asking it to wrap up through its chain, `tmux-dismiss` whatever has landed, and reply with what it closed, what it kept and why. Skip projects with a mission still running (such as a release in CI) and tell the user. Done: every contacted main has replied.
5. **Report.** Measure again and give the user before and after: process count, memory and swap. Swap shrinks slowly, so say so. Done: the report is sent.
