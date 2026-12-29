#!/bin/sh
set -eu

if [ "${CI_XCODEBUILD_ACTION:-}" != build ] || [ "${CI_XCODEBUILD_EXIT_CODE:-0}" != 0 ]; then
    exit 0
fi

ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT"

for check in ${MDP_CHECKS:-}; do
    echo "== $check"
    case "$check" in
        swift)
            TIMING="$(mktemp -d)/test-timing.tsv"
            RESULT=0
            MDP_TEST_TIMING="$TIMING" swift test --package-path tests/swift-tests --parallel || RESULT=$?
            if [ -f "$TIMING" ]; then
                python3 tests/test-timing-report.py "$TIMING" || true
            fi
            if [ "$RESULT" != 0 ]; then
                exit "$RESULT"
            fi
            python3 tests/test-mode-transitions.py
            python3 tests/test-checkbox-saves.py
            ;;
        core)
            markdown-core/test.sh
            ;;
        *)
            echo "error: MDP_CHECKS has an unknown check: $check" >&2
            exit 1
            ;;
    esac
done
