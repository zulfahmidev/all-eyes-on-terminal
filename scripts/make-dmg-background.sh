#!/usr/bin/env bash
# Regenerates Resources/dmg-background.tiff (1x + Retina 2x) from scripts/make-dmg-background.swift.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swift "$ROOT/scripts/make-dmg-background.swift" "$TMP/bg.png" 1 >/dev/null
swift "$ROOT/scripts/make-dmg-background.swift" "$TMP/bg@2x.png" 2 >/dev/null
tiffutil -cathidpicheck "$TMP/bg.png" "$TMP/bg@2x.png" -out "$ROOT/Resources/dmg-background.tiff" 2>/dev/null
echo "Wrote Resources/dmg-background.tiff"
