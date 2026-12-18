#!/bin/sh
# Builds a Release (universal) MyNotch and packages it as dist/MyNotch-<version>.dmg
# with a drag-to-Applications layout.
set -e
cd "$(dirname "$0")"
./build.sh Release
APP="build/DerivedData/Build/Products/Release/MyNotch.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
STAGE="build/dmg-stage"
OUT="dist/MyNotch-$VERSION.dmg"

rm -rf "$STAGE" && mkdir -p "$STAGE" dist
ditto "$APP" "$STAGE/MyNotch.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -volname "MyNotch $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$OUT" >/dev/null
rm -rf "$STAGE"
hdiutil verify "$OUT" >/dev/null && echo "Created $OUT ($(du -h "$OUT" | cut -f1))"
