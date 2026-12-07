#!/bin/bash
set -euo pipefail

IFS= read -r seed
stage="${1:?Missing release staging directory}"
build="${2:?Missing release build number}"
sparkle="${DAYLIST_SPARKLE_DIR:?Missing Sparkle tool directory}"
local_feed="http://localhost:8765"
mkdir -p "$stage/test-feed" "$stage/previous"
ln "$stage/Daylist-Apple-Silicon.zip" "$stage/test-feed/Daylist-Apple-Silicon.zip"
printf '%s\n' "$seed" | "$sparkle/bin/generate_appcast" --ed-key-file - \
  --maximum-deltas 0 --download-url-prefix "$local_feed/" "$stage/test-feed"
unset seed

ditto -x -k "$stage/Daylist-Apple-Silicon.zip" "$stage/previous"
old="$stage/previous/Дела.app"
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $((build - 1))" "$old/Contents/Info.plist"
codesign --force --sign - "$old"
xcrun clang -fobjc-arc -F "$sparkle" -framework Sparkle -framework AppKit \
  -Wl,-rpath,"$sparkle" Tests/Updates/Install.m -o "$stage/check-update"
python3 -m http.server 8765 --bind 127.0.0.1 --directory "$stage/test-feed" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl --silent --fail --retry 5 --retry-connrefused "$local_feed/appcast.xml" -o /dev/null

# Close the release bundle from the preceding window smoke test, leaving
# no app with this bundle ID running when the disposable update is installed.
pkill -x Daylist || true
defaults delete local.daylist.notebook SULastCheckTime 2>/dev/null || true
"$stage/check-update" "$old" "$local_feed/appcast.xml"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$old/Contents/Info.plist")" = "$build"
codesign --verify --deep --strict "$old"
