#!/usr/bin/env bash
# Builds dist/Atlarm.app from the SwiftPM executable (plan P1-12).
#
#   scripts/bundle.sh [debug|release]      (default: debug)
#
# Environment:
#   CODESIGN_IDENTITY   signing identity; ad-hoc ("-") when unset. A stable self-signed
#                       identity avoids repeated Keychain prompts after each rebuild.

set -euo pipefail

readonly APP_NAME="Atlarm"

CONFIG="${1:-debug}"
case "$CONFIG" in
    debug|release) ;;
    *) printf 'usage: %s [debug|release]\n' "$0" >&2; exit 2 ;;
esac

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO_ROOT"

DIST="$REPO_ROOT/dist"
APP="$DIST/$APP_NAME.app"
CONTENTS="$APP/Contents"
WORK="$REPO_ROOT/.build/bundle"

printf '==> swift build -c %s\n' "$CONFIG"
swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR=$(swift build -c "$CONFIG" --show-bin-path)

printf '==> assembling %s\n' "$APP"
rm -rf "$APP" "$WORK"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$WORK"

cp "$BIN_DIR/$APP_NAME" "$CONTENTS/MacOS/$APP_NAME"

# Info.plist with the version from git tags.
SHORT_VERSION=$("$REPO_ROOT/scripts/version.sh" short)
BUILD_NUMBER=$("$REPO_ROOT/scripts/version.sh" build)
cp Support/Info.plist "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $SHORT_VERSION" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

# App icon from the 1024 px PNG (no asset catalog compiler without Xcode).
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Support/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Support/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns"

# Localizations and other resources. Nothing may live at the top level of the bundle,
# so SwiftPM `resources:` are not used (plan 5.3).
cp -R Support/Resources/. "$CONTENTS/Resources/"

IDENTITY="${CODESIGN_IDENTITY:--}"
printf '==> codesign (identity: %s)\n' "$IDENTITY"
codesign --force --options runtime \
    --entitlements Support/"$APP_NAME".entitlements \
    --sign "$IDENTITY" \
    "$APP"

printf '==> %s %s (%s)\n' "$APP_NAME" "$SHORT_VERSION" "$BUILD_NUMBER"
