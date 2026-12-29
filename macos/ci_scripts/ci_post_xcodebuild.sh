#!/bin/sh
set -eu

if [ "${CI_XCODEBUILD_ACTION:-}" != build ] || [ "${CI_XCODEBUILD_EXIT_CODE:-0}" != 0 ]; then
    exit 0
fi

ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$ROOT"

run_swift() {
    TIMING="$(mktemp -d)/test-timing.tsv"
    RESULT=0
    MDP_TEST_TIMING="$TIMING" swift test --package-path macos/tests/swift-tests --parallel || RESULT=$?
    if [ -f "$TIMING" ]; then
        python3 macos/tests/test-timing-report.py "$TIMING" || true
    fi
    if [ "$RESULT" != 0 ]; then
        return "$RESULT"
    fi
    python3 macos/tests/test-mode-transitions.py
    python3 macos/tests/test-checkbox-saves.py
}

run_core() {
    markdown-core/test.sh
}

for check in ${MDP_CHECKS:-}; do
    case "$check" in
        swift | core) ;;
        *)
            echo "error: MDP_CHECKS has an unknown check: $check" >&2
            exit 1
            ;;
    esac
done

LOGS="$(mktemp -d)"
STARTED=""
for check in ${MDP_CHECKS:-}; do
    (
        ( set -e; "run_$check" ) > "$LOGS/$check.log" 2>&1 &
        STATUS=0
        wait "$!" || STATUS=$?
        echo "== $check: exit $STATUS"
        cat "$LOGS/$check.log"
        exit "$STATUS"
    ) &
    STARTED="$STARTED $!"
done

RESULT=0
for check in $STARTED; do
    wait "$check" || RESULT=$?
done
exit "$RESULT"
