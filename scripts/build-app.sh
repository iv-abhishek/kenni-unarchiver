#!/bin/bash
# Builds "Kenni Unarchiver.app" into ./build and, with --dmg, a DMG beside it.
# Needs Xcode or the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Kenni Unarchiver"
EXECUTABLE="KenniUnarchiver"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

# The 7-Zip helper: opens password-protected RAR / 7z, creates 7z and ZIP.
bash scripts/fetch-7zz.sh

echo "==> Compiling (release, Apple silicon + Intel)"
if swift build -c release --arch arm64 --arch x86_64; then
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
    echo "==> Universal build not available here; building for this Mac only"
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path)"
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Helpers"
cp Vendor/7zz "$APP/Contents/Helpers/7zz"
cp Vendor/7-Zip-License.txt "$APP/Contents/Resources/7-Zip-License.txt"
cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/THIRD-PARTY-NOTICES.md"

# Ad-hoc signature by default. To sign with your Developer ID:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
echo "==> Signing ($SIGN_IDENTITY)"
# The helper is signed first, then the app around it.
if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP/Contents/Helpers/7zz"
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/7zz"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

if [ "${1:-}" = "--dmg" ]; then
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
    DMG="$BUILD_DIR/Kenni-Unarchiver-$VERSION.dmg"
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    rm -f "$DMG"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
    rm -rf "$STAGE"
    echo "==> DMG: $DMG"
fi

echo "==> Done: $APP"
