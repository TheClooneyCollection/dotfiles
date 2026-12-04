---
name: tmux-workspace
description: Create a focused tmux workspace, hide selected windows from navigation while keeping their processes alive, and restore their original links. Use for streaming workspaces, window hiding, or workspace restoration.
---

Resolve the user's source session and selected windows to stable `@ID`s with `tmux list-windows -a`. Translate the requested arrangement into one call to the bundled `scripts/tmux-workspace`:

```sh
tmux-workspace apply stream --from main --include @12 @15 --hide @18 @21
```

Use the bundled script's path if it is not on PATH. `--from` names a tmux session, not an agent. A destination is independent; reruns update only a tool-owned workspace. Existing unmanaged sessions are rejected. Do not adopt or remove them to bypass that guard.

Use `status [NAME]` to inspect saved state, `hide NAME --from SOURCE --hide @ID...` for hiding without a destination, and `restore NAME` to return links and prior hidden options. For another server, put `-L SOCKET` or `-S PATH` before the subcommand. Report the resulting workspace and any restore relocations. On failure, inspect status and retry the same operation or restore; retain the recovery state.

Hiding changes navigation, not access control: tmux commands and agent open/picker tools can still reach the panes. Only promise filtering in pickers that honor window and session `@hidden=1` or `true`. Use [README.md](README.md) for terminal installation and [workspace behavior](references/behavior.md) for recovery and limits.
