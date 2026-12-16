#!/bin/bash
set -euo pipefail
app="${1:-build.noindex/AlphaClipboard.app}"
test -x "$app/Contents/MacOS/AlphaClipboard"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" = app.alphakopia.macos
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleDisplayName' "$app/Contents/Info.plist")" = 'Альфа-Копия'
codesign --verify --strict --verbose=2 "$app"
entitlements="$(codesign -d --entitlements :- "$app" 2>/dev/null | /usr/bin/plutil -convert json -o - - | /usr/bin/tr -d '[:space:]')"
if [[ "$entitlements" != '{"com.apple.security.app-sandbox":true}' ]]; then
    printf '%s\n' 'Unexpected signed entitlements (expected only App Sandbox).' >&2
    exit 1
fi
printf '%s\n' 'Signed entitlements: App Sandbox only'

test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$app/Contents/Info.plist")" = AppIcon.icns
test -s "$app/Contents/Resources/AppIcon.icns"
sips -g format -g pixelWidth -g pixelHeight "$app/Contents/Resources/AppIcon.icns"
