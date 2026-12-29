function codex-2nd --wraps codex --description "Run Codex CLI with a second account (CODEX_HOME=~/.codex-2nd)"
    set -l codex_home "$HOME/.codex-2nd"
    test -d "$codex_home"; or mkdir -p "$codex_home"
    set -l pins (__codex_tmux_pins codex-2nd); or begin
        echo 'tmux-agents: cannot pin this pane, launching Codex unpinned. Pass --from ME.' >&2
        set pins
    end
    command env -u TMUX_AGENTS_ID -u TMUX_AGENTS_PINNED -u CLAUDECODE CODEX_HOME="$codex_home" codex $pins $argv
end
