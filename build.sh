#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD"
output="$root/build"
app="$output/ClipShelf.app"
cache="$output/module-cache"
mkdir -p "$cache"
export CLANG_MODULE_CACHE_PATH="$cache"
export SWIFT_MODULECACHE_PATH="$cache"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/ClipShelf-build.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
bundle="$scratch/ClipShelf.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
/usr/bin/plutil -lint Info.plist
cp Info.plist "$bundle/Contents/"
xcrun swiftc -O -whole-module-optimization -swift-version 5 -target "$(uname -m)-apple-macos14" \
    Sources/*.swift -o "$bundle/Contents/MacOS/ClipShelf"
xcrun swiftc Tools/MakeIcon.swift -o "$scratch/MakeIcon"
"$scratch/MakeIcon" "$scratch/ClipShelf.iconset"
cp "$scratch/ClipShelf.icns" "$bundle/Contents/Resources/ClipShelf.icns"
if [ -f README.md ]; then cp README.md "$bundle/Contents/Resources/"; fi
/usr/bin/xattr -cr "$bundle"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --deep --verbose=2 "$bundle"
ditto --norsrc --noextattr --noqtn -c -k --keepParent "$bundle" "$output/ClipShelf-Mac.zip"
if [ -d "$app" ]; then mv "$app" "$scratch/previous.app"; fi
mv "$bundle" "$app"
echo "Built $app"
