#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns from scripts/make-icon.swift.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swift "$ROOT/scripts/make-icon.swift" "$TMP/full.png" >/dev/null
swift "$ROOT/scripts/make-icon.swift" "$TMP/small.png" small >/dev/null
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"
# name size source
while read -r name px src; do
  sips -z "$px" "$px" "$TMP/$src.png" --out "$SET/$name" >/dev/null
done <<LIST
icon_16x16.png 16 small
icon_16x16@2x.png 32 small
icon_32x32.png 32 small
icon_32x32@2x.png 64 full
icon_128x128.png 128 full
icon_128x128@2x.png 256 full
icon_256x256.png 256 full
icon_256x256@2x.png 512 full
icon_512x512.png 512 full
icon_512x512@2x.png 1024 full
LIST
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"

echo "Wrote Resources/AppIcon.icns"
