#!/bin/bash
# Make a QA-only copy of ClipShelf using a private macOS pasteboard and sample clips.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/build/module-cache"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/ClipShelf-test.XXXXXXXX")"
app="$scratch/ClipShelf Test.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp build/ClipShelf.app/Contents/Resources/ClipShelf.icns "$app/Contents/Resources/"
plutil -replace CFBundleIdentifier -string local.clipshelf.test "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "ClipShelf Test" "$app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "ClipShelf Test" "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" -DCLIPSHELF_QA Sources/*.swift Tests/Fixtures.swift -o "$app/Contents/MacOS/ClipShelf"
xattr -cr "$app"
codesign --force --sign - "$app"
echo "$app"
