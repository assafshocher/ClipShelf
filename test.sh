#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/build/module-cache"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH"
mkdir -p build
sources=(Sources/Clips.swift Sources/Model.swift Sources/Images.swift Sources/ShelfView.swift Sources/Capture.swift Sources/DetailViews.swift Sources/ShelfShortcut.swift)
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" "${sources[@]}" Tests/Fixtures.swift Tests/Checks.swift -o build/checks
build/checks

if [ "${1:-}" = "--render" ]; then
    xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" "${sources[@]}" Tests/Fixtures.swift Tests/Render.swift -o build/render
    build/render
fi
