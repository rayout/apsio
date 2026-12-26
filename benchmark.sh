#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
files=(Sources/Core/*.swift)
for file in Sources/App/*.swift; do
    if [[ "$file" != Sources/App/Application.swift ]]; then files+=("$file"); fi
done
cp -R Resources/*.lproj .build/
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -O -whole-module-optimization "${files[@]}" Tools/Performance.swift -o .build/Performance
if [[ "${1:-}" == "--open" ]]; then .build/Performance --open; exit 0; fi
if [[ "${1:-}" == "--startup" ]]; then .build/Performance --startup; exit 0; fi
.build/Performance --model
if [[ "${1:-}" == "--window" ]]; then .build/Performance; fi
