#!/usr/bin/env bash
# Builds AEOT (All Eyes On Terminal) and wraps it into build/AEOT.app.
#
#   scripts/bundle.sh                 release app → build/AEOT.app
#   CONFIG=debug scripts/bundle.sh    debug app (with the scripted DebugDriver) → build/AEOT-debug.app
#   AEOT_SIGN_IDENTITY="<name>"       sign with this code-signing identity instead of ad-hoc
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# CONFIG=debug builds a debug bundle (includes the scripted DebugDriver) at build/AEOT-debug.app.
CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/AEOT"

if [ "$CONFIG" = "release" ]; then APP="$ROOT/build/AEOT.app"; else APP="$ROOT/build/AEOT-$CONFIG.app"; fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AEOT"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# Build number = commit count, plus the commit (with "+" for uncommitted changes), so every
# build can be told apart in Settings without editing Resources/Info.plist.
if git -C "$ROOT" rev-parse HEAD >/dev/null 2>&1; then
  BUILD="$(git -C "$ROOT" rev-list --count HEAD)"
  COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"
  if [ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]; then COMMIT="$COMMIT+"; fi
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :AEOTCommit string $COMMIT" "$APP/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Set :AEOTCommit $COMMIT" "$APP/Contents/Info.plist"
fi
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# Hardened runtime: no library injection (DYLD_INSERT_LIBRARIES) into the app, so other
# processes can't borrow the folder permissions granted to the app.
# A stable identity (AEOT_SIGN_IDENTITY) lets macOS keep privacy permissions (e.g. access to
# Documents) across rebuilds; an ad-hoc signature changes with every build.
if [ -n "${AEOT_SIGN_IDENTITY:-}" ]; then
  if ! security find-certificate -c "$AEOT_SIGN_IDENTITY" >/dev/null 2>&1; then
    echo "error: no code-signing certificate named \"$AEOT_SIGN_IDENTITY\" (AEOT_SIGN_IDENTITY)" >&2
    exit 1
  fi
  codesign --force --options runtime --sign "$AEOT_SIGN_IDENTITY" "$APP"
  echo "Signed with \"$AEOT_SIGN_IDENTITY\""
else
  codesign --force --options runtime -s - "$APP"
  echo "Signed ad-hoc (set AEOT_SIGN_IDENTITY to keep macOS permissions across builds)"
fi

echo "Built $APP"
