# tmux-workspace

Create an independent tmux workspace and hide selected windows without stopping their processes. The same tool works in a terminal or through an agent.

**Why:** I want a streaming workspace with selected windows, while other windows stay running out of the navigation list and can be restored afterwards.

Requires tmux, Python 3.9+ and a Unix-like system. No tmux-agents dependency. Add this folder's `scripts/` directory to PATH, or run `scripts/tmux-workspace` directly. Copying that executable alone is sufficient for terminal use.

```sh
tmux-workspace apply stream --from main --include @12 @15 --hide @18 @21
tmux-workspace status stream
tmux-workspace restore stream
```

Find window IDs with `tmux list-windows -a -F '#{session_name}:#{window_index} #{window_id} #{window_name}'`. Put `-L SOCKET` or `-S PATH` before the command to select another server. `create` also accepts the apply flags; `hide` needs no destination session. Read `--help` and each subcommand's `--help` for arguments.

A supporting picker must filter both window and session `@hidden` values `1` and `true`. Hiding is navigation filtering; direct tmux access and agent navigation remain available.

Files: `SKILL.md` guides agents; `scripts/tmux-workspace` is the standalone CLI. [Behavior and recovery](references/behavior.md) explains ownership, retries and restoration. Tests live in `tools/test_tmux_workspace.py` at the repository root.
