#!/bin/sh
# From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
# Change it there first, then copy it into projects.
set -eu
cd "$(dirname "$0")/.."
status=0
paths=${STYLE_PATHS:-$(scripts/style-paths.sh)}
# Let SwiftLint discover the root and nested test configuration.
swiftlint lint --fix || status=1
swiftformat $paths --config .swiftformat || status=1
exit "$status"
