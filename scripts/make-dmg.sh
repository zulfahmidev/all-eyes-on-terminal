#!/usr/bin/env bash
# Builds the release app and packs it into build/AEOT-<version>.dmg: a Finder window
# with the app, an Applications shortcut and an arrow between them (drag to install).
#
# Optional notarization (needs an Apple Developer ID identity):
#   AEOT_SIGN_IDENTITY="Developer ID Application: …" \
#   NOTARY_PROFILE=<notarytool keychain profile> scripts/make-dmg.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

"$ROOT/scripts/bundle.sh"

APP="$ROOT/build/AEOT.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$ROOT/build/AEOT-$VERSION.dmg"

rm -f "$DMG"

# The installer window (background with an arrow, icons placed, no toolbar) is written by
# dmgbuild, kept in a local virtualenv under .build (pinned; nothing installed globally).
DMGBUILD_VERSION="2.0.0"
VENV="$ROOT/.build/dmg-venv"
if [ ! -x "$VENV/bin/dmgbuild" ] || ! "$VENV/bin/python" -c "import importlib.metadata as m, sys; sys.exit(m.version('dmgbuild') != '$DMGBUILD_VERSION')" 2>/dev/null; then
  python3 -m venv "$VENV" >/dev/null 2>&1 && "$VENV/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==$DMGBUILD_VERSION" >/dev/null 2>&1 || true
fi

if [ -x "$VENV/bin/dmgbuild" ]; then
  "$VENV/bin/dmgbuild" -s "$ROOT/scripts/dmg-settings.py" \
    -D app="$APP" -D background="$ROOT/Resources/dmg-background.tiff" -D volume_icon="$ROOT/Resources/AppIcon.icns" \
    "AEOT $VERSION" "$DMG" >/dev/null
else
  # Offline / no Python: a plain DMG (the app and an Applications shortcut).
  echo "warning: dmgbuild unavailable; building a plain DMG without the installer window" >&2
  STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE"' EXIT
  ditto "$APP" "$STAGE/AEOT.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -quiet -volname "AEOT $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
fi

# Sign the disk image too (with the app's identity), so its contents can't be swapped
# without notice.
if [ -n "${AEOT_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$AEOT_SIGN_IDENTITY" "$DMG"
  echo "Signed DMG with \"$AEOT_SIGN_IDENTITY\""
fi

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi

hdiutil verify -quiet "$DMG"
echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
