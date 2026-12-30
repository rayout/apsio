#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
compiler=(xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0")
if [[ $# == 0 || "${1:-}" == "--trackpad" || "${1:-}" == "--window" ]]; then
    "${compiler[@]}" Sources/Core/{AppsGesture,TrackpadSignal}.swift Sources/Trackpad/{PinchRecognizer,TrackpadSurface}.swift \
        Tests/{AppsGestureTests,TrackpadFrames,TrackpadTests}.swift -o .build/TrackpadTests
    .build/TrackpadTests
    if [[ "${1:-}" == "--trackpad" ]]; then exit 0; fi
fi
run_core_tests() {
    cp -R Resources/*.lproj .build/
    "${compiler[@]}" Sources/Core/*.swift Tests/{CoreTests,FolderTests,PerformanceTests,LauncherFeatures,StartupTests,AgendaTests}.swift -o .build/CoreTests
    .build/CoreTests "$@"
}
if [[ "${1:-}" == "--features" ]]; then run_core_tests --features; exit 0; fi
if [[ "${1:-}" == "--startup" ]]; then run_core_tests --startup; exit 0; fi
if [[ $# == 0 || "${1:-}" == "--workspace" ]]; then
    cp -R Resources/*.lproj .build/
    "${compiler[@]}" Sources/Core/*.swift Tests/WorkspaceTests.swift -o .build/WorkspaceTests
    .build/WorkspaceTests
    if [[ "${1:-}" == "--workspace" ]]; then exit 0; fi
fi
if [[ $# == 0 || "${1:-}" == "--boards" || "${1:-}" == "--window" ]]; then
    cp -R Resources/*.lproj .build/
    "${compiler[@]}" Sources/Core/*.swift Tests/BoardTests.swift -o .build/BoardTests
    .build/BoardTests
    if [[ "${1:-}" == "--boards" ]]; then exit 0; fi
fi
if [[ "${1:-}" == "--board-window" ]]; then
    ./build.sh --window-tests
    log="$PWD/.build/boards-window.log"
    err="$PWD/.build/boards-window.err"
    : > "$log"
    run_id="$(uuidgen)"
    if [[ "${2:-}" == "--board-favicons" ]]; then
        open -n -W --stdout "$log" --stderr "$err" .build/WindowTests.app --args "$run_id" --board-window --board-favicons
    else
        open -n -W --stdout "$log" --stderr "$err" .build/WindowTests.app --args "$run_id" --board-window
    fi
    grep -q '^Boards window OK$' "$log" || { cat "$log" "$err" >&2; exit 1; }
    open -n -W --stdout "$log" --stderr "$err" .build/WindowTests.app --args "$run_id" --board-window --restore
    cat "$log"
    grep -q '^Boards restored OK$' "$log" || { cat "$err" >&2; exit 1; }
    exit 0
fi
if [[ "${1:-}" == "--status-menu-window" ]]; then
    "${compiler[@]}" Tests/StatusMenuClient.swift -o .build/StatusMenuClient
    ./build.sh --window-tests
    .build/StatusMenuClient
    exit 0
fi
if [[ "${1:-}" == "--favorites-window" ]]; then
    target=.build/ApsioFocusTarget.app
    mkdir -p "$target/Contents/MacOS"
    "${compiler[@]}" Tests/FocusTarget.swift -o "$target/Contents/MacOS/ApsioFocusTarget"
    cat > "$target/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>local.projectresume.tests.focus-target</string>
    <key>CFBundleExecutable</key><string>ApsioFocusTarget</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST
    codesign --force --sign - --timestamp=none "$target"
fi
case "${1:-}" in
    --editor-focus|--home-window|--reopen|--icons|--features-window|--updates-window|--trackpad-window|--favorites-window|--calendar-window|--search-window|--page-motion-window|--view-window|--workspace-window)
        case "$1" in
            --workspace-window) flag=workspace-window; name=workspace-window; marker="Workspace window" ;;
            --view-window) flag=view-window; name=view-window; marker="Window modes" ;;
            --page-motion-window) flag=page-motion-window; name=page-motion-window; marker="Page motion" ;;
            --search-window) flag=search-window; name=search-window; marker="Search window" ;;
            --favorites-window) flag=favorites-window; name=favorites-window; marker="Favorites window" ;;
            --calendar-window) flag=calendar-window; name=calendar-window; marker="Calendar window" ;;
            --trackpad-window) flag=trackpad-window; name=trackpad-window; marker="Trackpad window" ;;
            --updates-window) flag=updates-window; name=updates-window; marker="Updates window" ;;
            --features-window) flag=features-window; name=features-window; marker="Features window" ;;
            --editor-focus) flag=editor-focus; name=editor-focus; marker=Focus ;;
            --home-window) flag=home-window; name=home-window; marker=Home ;;
            --reopen) flag=reopen-check; name=reopen-check; marker=Reopen ;;
            --icons) flag=folder-icons; name=folder-tests; marker=Icons ;;
        esac
        ./build.sh --window-tests
        log="$PWD/.build/$name.log"
        err="$PWD/.build/$name.err"
        : > "$log"
        : > "$err"
        launch_flags=(-n -W)
        app_flags=("--$flag")
        if [[ "$flag" == "search-window" || "$flag" == "page-motion-window" || "$flag" == "view-window" || "$flag" == "workspace-window" ]]; then
            launch_flags+=(-g)
            app_flags+=(--start-hidden)
        fi
        open "${launch_flags[@]}" --stdout "$log" --stderr "$err" .build/WindowTests.app --args "${app_flags[@]}"
        cat "$log"
        grep -qx "$marker OK" "$log" || { cat "$err" >&2; exit 1; }
        exit 0 ;;
esac
if [[ "${1:-}" != "--updates" && "${1:-}" != "--smart" ]]; then
    "${compiler[@]}" Sources/Core/{Catalog,Layout,FolderStyle,Preferences,DockLauncher}.swift Tests/DockTests.swift -o .build/DockTests
    .build/DockTests
    if [[ "${1:-}" == "--dock" ]]; then exit 0; fi
fi
if [[ "${1:-}" != "--updates" ]]; then
    "${compiler[@]}" Sources/Core/*.swift Tests/SmartTests.swift -o .build/SmartTests
    .build/SmartTests
    if [[ "${1:-}" == "--smart" ]]; then exit 0; fi
fi
"${compiler[@]}" Sources/Core/Updates.swift Tests/UpdateTests.swift -o .build/UpdateTests
.build/UpdateTests
if [[ "${1:-}" == "--updates" ]]; then exit 0; fi
run_core_tests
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
