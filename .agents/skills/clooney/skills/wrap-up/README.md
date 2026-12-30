# wrap-up

The agent writes a local `HANDOFF.md` before you clear and reads it when you return.

**Why:** Wrap-up kept asking me what to write to the handoff or memory, which slowed down every clear. Now it writes the handoff itself and gives me a short summary.

**Use it:** Say you’re about to clear, reset or end the session. Afterwards, say “cleared, resume please.”

## What you get

- **Before clearing** you see what’s done, what’s next, any warning you need before clearing and confirmation that the handoff is ready. Jobs, agents and Git changes stay as they are.
- **Lessons** get one follow-up question only if the agent needed your help and would likely repeat the mistake. You can clear without answering. Proposed wording and destinations stay in the handoff until you decide what to save.
- **On resume** the agent runs the handoff’s setup steps, reports the next step, older pending work and open lessons, then waits for you.

The handoff stays untracked in the project root through Git’s local exclude file. If it’s already tracked, the agent flags the conflict and leaves it alone.

Agent instructions: [SKILL.md](SKILL.md).
