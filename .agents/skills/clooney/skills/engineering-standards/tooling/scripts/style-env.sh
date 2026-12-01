#!/bin/sh
# From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
# Change it there first, then copy it into projects.
# Sourced by style-check.sh and style-fix.sh from the project root (POSIX sh).
# STYLE_PATHS: whitespace-separated source roots; default: style-paths.sh discovery.
# STYLE_INDEX_STORE: existing index store; default: build/Index.noindex/DataStore
# after building the project and tests when xcodebuild is available.
# STYLE_PROJECT: Xcode project path; default: the sole ./*.xcodeproj directory.
# STYLE_SCHEME: scheme name; default: the project basename without .xcodeproj.
# STYLE_XCODE_DESTINATION: default: generic/platform=iOS Simulator.

# Source paths are whitespace-separated; paths containing spaces are unsupported.
paths=${STYLE_PATHS:-$(scripts/style-paths.sh)}
package=scripts/StyleLint
swift build -c release --package-path "$package" -q
bin="$(swift build -c release --package-path "$package" --show-bin-path)/style-lint-syntax"

style_report() {
    raw=$(mktemp)
    index_log=$(mktemp)
    trap 'rm -f "$raw" "$index_log"' 0
    python3 scripts/style_lint.py --json $paths > "$raw" || exit 2
    # Build tests as well: test-only callers count as real cross-file references.
    index_store=${STYLE_INDEX_STORE:-}
    if [ -z "$index_store" ] && command -v xcodebuild >/dev/null 2>&1; then
        if [ -n "${STYLE_PROJECT:-}" ]; then
            set -- "$STYLE_PROJECT"
        else
            set -- ./*.xcodeproj
        fi
        if [ "$#" -eq 1 ] && [ -d "$1" ]; then
            project=$1
            scheme=${STYLE_SCHEME:-$(basename "$project" .xcodeproj)}
            if xcodebuild -quiet -project "$project" -scheme "$scheme" \
                -destination "${STYLE_XCODE_DESTINATION:-generic/platform=iOS Simulator}" \
                -derivedDataPath build \
                COMPILER_INDEX_STORE_ENABLE=YES build-for-testing > "$index_log" 2>&1; then
                index_store=build/Index.noindex/DataStore
            else
                cat "$index_log" >&2
                status=1
            fi
        fi
    fi
    if [ -n "$index_store" ] && [ -d "$index_store" ]; then
        "$bin" --external "$raw" --index-store "$index_store" $paths || status=1
    else
        echo 'style-lint-syntax: note: single-use-internal skipped; no index store available.'
        "$bin" --external "$raw" $paths || status=1
    fi
}
