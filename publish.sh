#!/bin/bash
set -euo pipefail

tag="${RELEASE_TAG:?Missing release tag}"
sparkle="${DAYLIST_SPARKLE_DIR:?Missing Sparkle tool directory}"
seed="${SPARKLE_EDDSA_SEED:?Missing GitHub Actions signing secret}"
unset SPARKLE_EDDSA_SEED
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Info.plist)"
test "$tag" = "v$version"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

cp Daylist-Apple-Silicon.zip "$stage/"
cp RELEASE.md "$stage/Daylist-Apple-Silicon.md"
base="https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/"
printf '%s\n' "$seed" | "$sparkle/bin/generate_appcast" --ed-key-file - \
  --maximum-deltas 0 --embed-release-notes --download-url-prefix "$base" "$stage"
printf '%s\n' "$seed" | "$sparkle/bin/sign_update" --ed-key-file - --verify "$stage/appcast.xml"

python3 - "$stage" "$base" "$build" <<'PY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

stage, base, build = sys.argv[1:]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
item = ET.parse(Path(stage, "appcast.xml")).getroot().find("./channel/item")
assert item is not None and item.findtext(ns + "version") == build, "Incorrect update build"
archive = item.find("enclosure")
assert archive is not None and archive.attrib[ns + "edSignature"], "Missing archive signature"
assert archive.attrib["url"] == base + "Daylist-Apple-Silicon.zip", "Incorrect archive URL"
assert int(archive.attrib["length"]) == Path(stage, "Daylist-Apple-Silicon.zip").stat().st_size
PY

# Test a downgrade fixture using the same signed ZIP, then publish the
# appcast and archive together so the latest feed always has a usable asset.
printf '%s\n' "$seed" | bash Tests/Updates/check.sh "$stage" "$build"
unset seed
gh release create "$tag" Daylist-Apple-Silicon.zip "$stage/appcast.xml" \
  --draft --verify-tag --title "Дела $version" --notes-file RELEASE.md
gh release edit "$tag" --draft=false --latest
