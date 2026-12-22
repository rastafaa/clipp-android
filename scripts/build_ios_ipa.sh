#!/bin/bash
set -euo pipefail

# Builds a device .ipa without an Apple account. It can't be installed as is: a
# sideloading tool (AltStore, Sideloadly, ...) re-signs it with your Apple ID. The
# ad-hoc signature here only carries the entitlements for that tool to pick up.
#
# With a Mac at hand, opening ios/Clipp.xcodeproj and pressing Run is simpler.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

BUILD_DIR="$REPO_ROOT/build/ios-ipa"
APP="$BUILD_DIR/Build/Release-iphoneos/Clipp.app"

"$SCRIPT_DIR/setup_ios_vcpkg.sh" --device-only

echo "[*] Building iOS device app (Release)..."
xcodebuild -project ios/Clipp.xcodeproj -target Clipp -configuration Release -sdk iphoneos \
    SYMROOT="$BUILD_DIR/Build" OBJROOT="$BUILD_DIR/Intermediates" CODE_SIGNING_ALLOWED=NO build

app_group="$(/usr/libexec/PlistBuddy -c 'Print :ClippAppGroup' "$APP/Info.plist")"
sign() {
    local bundle="$1" entitlements="$2" resolved="$BUILD_DIR/$(basename "$1").entitlements"
    # Ten X's stand in for the team ID, which the sideloading tool fills in.
    sed -e "s/\$(CLIPP_APP_GROUP)/$app_group/" -e 's/\$(AppIdentifierPrefix)/XXXXXXXXXX./' \
        "$entitlements" > "$resolved"
    codesign --force --sign - --entitlements "$resolved" "$bundle"
}
sign "$APP/PlugIns/ClippShareExtension.appex" ios/ClippShareExtension/ClippShareExtension.entitlements
sign "$APP/PlugIns/ClippWidget.appex" ios/ClippWidget/ClippWidget.entitlements
sign "$APP/PlugIns/ClippKeyboard.appex" ios/ClippKeyboard/ClippKeyboard.entitlements
sign "$APP" ios/Clipp/Clipp.entitlements
codesign --verify --deep --strict "$APP"

rm -rf "$BUILD_DIR/Payload" "$BUILD_DIR/Clipp.ipa"
mkdir "$BUILD_DIR/Payload"
cp -R "$APP" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry Clipp.ipa Payload)
echo "[*] Built $BUILD_DIR/Clipp.ipa"
