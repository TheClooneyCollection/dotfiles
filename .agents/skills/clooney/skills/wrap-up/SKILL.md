---
name: wrap-up
description: Write a local handoff without asking and summarise the session. After a clear, report from the handoff and wait. Use when the user says they will clear, reset or end the session, or says 收工 / 要清 session 了, or after a clear says "cleared, resume please", "cleared resume" or 清完了，继续.
---

## Wrap up

1. Gather what finished, the current task and next step, older unfinished work, live state and any chain role. Leave live state alone. Do not commit, push, stop jobs or close agents.
2. Prepare the project-root `HANDOFF.md` without asking. Verify it is untracked first. If tracked, stop and report the conflict. Ensure `/HANDOFF.md` is in the local Git exclude file (`git rev-parse --git-path info/exclude`). Never change shared ignore rules or commit the handoff.
3. Read any existing handoff before editing. Immediately rewrite only this session's section in full, carrying unresolved entries forward. Preserve other sessions' sections and the user's content. In a chain, head the section with your role or agent name.

   - **Goal** — one or two lines.
   - **In progress** — current task and next step.
   - **Pending** — older unfinished work. List it until the user asks to resume it.
   - **Live state** — branches, worktree paths, jobs, agents, uncommitted or unpushed changes.
   - **Lessons to confirm** — omit when empty. Keep only mistakes you could not have corrected on your own and would likely repeat without a note. Drop anything you got right, caught and fixed yourself, or can already find in code, repo docs, AGENTS.md, skills or memory. Give each surviving lesson a proposed home and exact wording.
   - **Resume steps** — project-specific commands to run first, or none. For a chain role, always start with “Load `agent-chain`. You are `<role>` (`<name>`).”

4. Once written, give one sentence per line. Omit Attention unless the user needs to know something before clearing, such as a job that dies with the session.

   ```text
   Done: <what finished>.
   Next: <current task and next step>.
   Attention: <what matters before clearing>.
   Handoff written, safe to clear.
   ```

5. Only if lessons survived, ask one question after the summary about which to save. Number them with their proposed homes and wording. Write to AGENTS.md, docs, skills or memory only with explicit approval. Leave unanswered lessons in the handoff.

## Resume

Read `HANDOFF.md` and run its Resume steps. If the user names a role or the handoff lists chain roles, load `agent-chain` first and resume the relevant role. Report the current next step, pending items and lessons awaiting approval in a few lines. Then stop and wait for the user. Start no work on your own.

## Clear resolved entries

Remove an entry only when completed, explicitly dropped by the user or saved to its approved home. Reading the handoff resolves nothing. Delete the file only when every entry is resolved and no user content remains.
