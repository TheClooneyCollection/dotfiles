#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
status=0
. ./scripts/style-env.sh
# Let SwiftLint discover the root and nested test configuration.
swiftformat $paths --config .swiftformat --lint || status=1
swiftlint lint --strict --quiet || status=1
python3 scripts/style_format.py --check $paths || status=1
style_report
exit "$status"
