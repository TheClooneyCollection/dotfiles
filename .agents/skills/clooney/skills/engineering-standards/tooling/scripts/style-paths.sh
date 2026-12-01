#!/bin/sh
# From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
# Change it there first, then copy it into projects.
set -eu
cd "$(dirname "$0")/.."
# Print whitespace-separated source roots. Paths with spaces are unsupported.
paths=
for path in */; do
    path=${path%/}
    case "$path" in
        .*|build|DerivedData|scripts|*.xcodeproj) continue ;;
    esac
    [ -d "$path" ] && [ ! -L "$path" ] || continue
    if [ -n "$(find "$path" -type f -name '*.swift' -print -quit)" ]; then
        case "$path" in
            *' '*) echo "style-paths: paths with spaces are unsupported: $path" >&2; exit 2 ;;
        esac
        paths="${paths:+$paths }$path"
    fi
done
printf '%s\n' "$paths"
