#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/clang-cache .build/manual
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
dir=".build/manual"
flags=(-target "$(uname -m)-apple-macosx14.0" -module-cache-path "$CLANG_MODULE_CACHE_PATH" -swift-version 5)
swiftc "${flags[@]}" -O -emit-module -emit-object -whole-module-optimization -parse-as-library -module-name ClipboardCore -emit-module-path "$dir/ClipboardCore.swiftmodule" -o "$dir/ClipboardCore.o" Sources/ClipboardCore/*.swift
swiftc "${flags[@]}" -I "$dir" -o "$dir/ClipboardChecks" Sources/ClipboardChecks/main.swift "$dir/ClipboardCore.o"
"$dir/ClipboardChecks"
swiftc "${flags[@]}" -D DEBUG -I "$dir" -o "$dir/LocalClipboardSmoke" Sources/LocalClipboard/*.swift "$dir/ClipboardCore.o"
app="build.noindex/AlphaClipboard.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
if [[ -f "Resources/AppIcon.icns" ]]; then
    mkdir -p "$app/Contents/Resources"
    cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon.icns' "$app/Contents/Info.plist"
fi
swiftc "${flags[@]}" -O -I "$dir" -o "$app/Contents/MacOS/AlphaClipboard" Sources/LocalClipboard/*.swift "$dir/ClipboardCore.o"
codesign --force --sign - --entitlements Sandbox.plist "$app"
codesign --verify --strict --verbose=2 "$app"
