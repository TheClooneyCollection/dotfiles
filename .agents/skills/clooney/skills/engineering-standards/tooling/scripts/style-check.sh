#!/bin/sh
# From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
# Change it there first, then copy it into projects.
set -eu
cd "$(dirname "$0")/.."
status=0
. ./scripts/style-env.sh
python3 scripts/style_format.py --check $paths || status=1
"$bin" --check-format $paths || status=1
style_report
exit "$status"
