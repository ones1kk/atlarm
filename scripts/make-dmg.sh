#!/usr/bin/env bash
# Packs dist/Atlarm.app into a drag-to-install disk image (plan P1-16).
#
#   scripts/make-dmg.sh [version]   -> dist/Atlarm-<version>.dmg
#
# The version defaults to scripts/version.sh. Build the app first with scripts/bundle.sh.
# Uses only tools that ship with macOS (hdiutil, ditto).

set -euo pipefail

readonly APP_NAME="Atlarm"
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIST="$REPO_ROOT/dist"
APP="$DIST/$APP_NAME.app"

VERSION="${1:-$("$REPO_ROOT/scripts/version.sh" short)}"
DMG="$DIST/$APP_NAME-$VERSION.dmg"

if [[ ! -d "$APP" ]]; then
    printf 'error: %s not found. Run scripts/bundle.sh release first.\n' "$APP" >&2
    exit 1
fi

STAGING=$(mktemp -d "${TMPDIR:-/tmp}/atlarm-dmg.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT

# ditto keeps the code signature and extended attributes intact.
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$DMG" >/dev/null

printf '==> %s\n' "$DMG"
