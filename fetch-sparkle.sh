#!/bin/bash
set -euo pipefail

destination="${1:?Supply the Sparkle extraction directory}"
version=2.10.1
sha256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
mkdir -p "$destination"
archive="$destination/Sparkle.tar.xz"
curl --fail --silent --show-error --location --retry 3 \
  "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$archive"
printf '%s  %s\n' "$sha256" "$archive" | shasum -a 256 -c
tar -xf "$archive" -C "$destination" ./Sparkle.framework ./bin ./LICENSE
