#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacLoad"
APP_VERSION="${MACLOAD_VERSION:-0.1.0}"
ARCH="$(uname -m)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
STAGING_DIR="$BUILD_DIR/dmg-staging"
DMG_NAME="$APP_NAME-$APP_VERSION-$ARCH.dmg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
SHA_PATH="$DMG_PATH.sha256"

MACLOAD_VERSION="$APP_VERSION" "$ROOT_DIR/scripts/build-app.sh"

rm -rf "$STAGING_DIR" "$DMG_PATH" "$SHA_PATH"
mkdir -p "$STAGING_DIR"
ditto "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "Creating $DMG_PATH..."
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

rm -rf "$STAGING_DIR"
hdiutil verify "$DMG_PATH"
(cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")

echo "DMG ready: $DMG_PATH"
cat "$SHA_PATH"
