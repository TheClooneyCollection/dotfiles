# tmux workspace behavior

`tmux-workspace` links existing windows into an independent session and keeps hidden windows alive in `tw-hold-NAME`. It never uses the `agents-` session prefix.

## Ownership and updates

`apply NAME --from SOURCE --include @ID... --hide @ID...` validates the complete selection before mutation. Stable window IDs must belong to the source or already be hidden by this workspace. Included and hidden selections cannot overlap. Windows managed by another workspace are rejected. A named destination or holding session must be absent or owned by this workspace.

A nonempty `--include` replaces the previous included selection. Omitting it keeps that selection. Hidden windows accumulate until `restore`; reruns retain their first original snapshot. `hide` creates only a holding session; a later `apply` can add the destination. `create` is an alias for apply, permitting an empty workspace.

Ownership uses `@tmux_workspace_owner`; recovery data lives in the server option `@tmux_workspace_state`, tied to its socket, PID and start time. A per-user advisory lock serializes this CLI's operations on the same server. Other tmux clients can still change windows concurrently; stop such changes while applying or restoring.

## Hide and restore

The original snapshot records every session link and index, each session's group, and whether the window had a local `@hidden` option and its value. Before any unlink, the CLI links the window into the holding session and sets window `@hidden=1`; the holding session is also hidden. A scratch window keeps a source session or group alive when its last original window is hidden. Pane IDs, processes and agent options stay intact.

Restore recreates original links, restores each window's prior local hidden option (including absence), and removes the holding links. An occupied original index is preserved; the restored link takes a free index reported in the result. Grouped links remain shared. Tool-owned scratch windows and destination links are removed, but user-added windows and the only remaining link to a window are preserved. Surviving destination sessions lose ownership and become ordinary sessions.

## Recovery and limits

The snapshot is saved before hiding; operations are idempotent and failures retain the state. Inspect `status NAME`, then retry the same apply/hide or `restore NAME`. Once restore starts, finish restore before applying again. If an original session disappears or changes group, restoration stops before mutation and retains state for manual recovery. Server restart ends both tmux windows and recovery state; this is not a session backup.

External renumbering or new windows may occupy original indices; restore relocates without overwriting. The tool does not attach clients or change focus intentionally, although tmux selects another window when the active link is removed. Hiding is not security isolation: direct tmux commands, agent pickers and agent-open commands remain accessible. Navigation pickers must independently honor both session and window `@hidden=1` or `true`.

Run `python3 tools/test_tmux_workspace.py` from the repository root. Tests use unique tmux sockets, an empty tmux config and sleep stub processes; they never rearrange the live server.
