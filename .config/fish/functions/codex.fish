function codex --wraps codex --description "Codex CLI; inside tmux, pins this pane's identity for tmux-agents"
    set -l pins (__codex_tmux_pins codex); or begin
        echo 'tmux-agents: cannot pin this pane, launching Codex unpinned. Pass --from ME.' >&2
        set pins
    end
    command env -u TMUX_AGENTS_ID -u TMUX_AGENTS_PINNED -u CLAUDECODE codex $pins $argv
end
