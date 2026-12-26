# tmux-agents install

- tmux-agents is developed in `~/Source/Projects/tmux-agents`. `~/.local/share/tmux-agents` is the installed copy: a clean clone of https://github.com/TheClooneyCollection/tmux-agents checked out detached at the newest commit under test (`dev` or a mission branch, fetched as soon as it is committed). After a release it moves to the tag only if nothing newer is installed. It is not tracked by dotfiles; never edit or commit in it.
- After each tmux-agents release, the agent that released it updates the installed copy (these `git -C` commands are the user's explicit exception to the no-`git -C` rule):
  1. `git -C ~/.local/share/tmux-agents fetch --tags`
  2. `git -C ~/.local/share/tmux-agents checkout vX.Y.Z`
  3. `cd ~/.local/share/tmux-agents && ./install.sh`. Checkout alone leaves the copied Codex rules (`~/.codex/rules`, `~/.codex-2nd/rules`) stale; `install.sh` refreshes them.
  4. Commit the refreshed `.codex/rules` and `.codex-2nd/rules` in dotfiles (`~`): `chore(tmux-agents): update rules to vX.Y.Z`.
  5. `tmux-agents --chip-layout on`
- Roll back by checking out the previous tag the same way, then rerun `install.sh`.
- After each tmux-agents release, add a timeline entry for it on the blog (blog.clooney.io), using the tagged commit's time.
