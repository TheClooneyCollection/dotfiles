#!/bin/bash
# Map each claude/codex process to its tmux pane: pid, RSS, elapsed, pane, window, dir.
panes=$(mktemp)
trap 'rm -f "$panes"' EXIT
tmux list-panes -a -F '#{pane_pid}|#{session_name}:#{window_index}.#{pane_index}|#{window_name}|#{pane_current_path}' > "$panes"
for p in $(ps -Ao pid,comm | awk '$2 ~ /(^|\/)(claude|codex)$/ {print $1}'); do
  rss=$(ps -o rss= -p "$p"); et=$(ps -o etime= -p "$p" | tr -d ' ')
  q=$p; pane=""
  while [ -n "$q" ] && [ "$q" -gt 1 ]; do
    pane=$(grep "^$q|" "$panes"); [ -n "$pane" ] && break
    q=$(ps -o ppid= -p "$q" | tr -d ' ')
  done
  if [ -n "$pane" ]; then IFS='|' read -r _ tgt wn dir <<< "$pane"
  else tgt="(no pane)"; wn="-"; dir=$(lsof -a -p "$p" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'); fi
  printf "%6s %5dMB %12s %-28s %-28s %s\n" "$p" $((rss/1024)) "$et" "$tgt" "$wn" "${dir/#$HOME/~}"
done | sort -k4,4 -k1n
