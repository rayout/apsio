#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
cp -R Resources/*.lproj .build/
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    Sources/Core/*.swift Tests/CoreTests.swift -o .build/CoreTests
.build/CoreTests
if [[ "${1:-}" == "--window" ]]; then
    ./build.sh --window-tests
    log="$PWD/.build/window-tests.log"
    : > "$log"
    run_id="$(uuidgen)"
    run_window_test() {
        open -n -W --stdout "$log" --stderr "$PWD/.build/window-tests.err" .build/WindowTests.app --args "$run_id" "$@"
    }
    run_window_test
    grep -q '^Window OK$' "$log" || { cat "$log" .build/window-tests.err >&2; exit 1; }
    run_window_test --restore
    cat "$log"
    grep -q '^Restore OK$' "$log" || { cat .build/window-tests.err >&2; exit 1; }
    log="$PWD/.build/hidden-tests.log"
    : > "$log"
    run_id="$(uuidgen)"
    run_window_test --hidden-check &
    test_pid=$!
    for ((attempt=0; attempt<100; attempt++)); do
        if grep -q '^Closed OK$' "$log"; then
            open .build/WindowTests.app
            break
        fi
        if ! kill -0 "$test_pid" 2>/dev/null; then break; fi
        sleep 0.15
    done
    wait "$test_pid"
    cat "$log"
    grep -q '^Hidden OK$' "$log" || { cat .build/window-tests.err >&2; exit 1; }
fi
