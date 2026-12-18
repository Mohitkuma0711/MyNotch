#!/bin/sh
# Builds MyNotch with the full Xcode toolchain (even if xcode-select points at the CLT).
# Usage: ./build.sh [Debug|Release]
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
CONFIG="${1:-Debug}"
xcodebuild -project MyNotch.xcodeproj -scheme MyNotch -configuration "$CONFIG" \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' build 2>&1 \
  | grep -E "warning:|error:|BUILD (SUCCEEDED|FAILED)" | grep -v "^note:" | sort -u
echo "App: build/DerivedData/Build/Products/$CONFIG/MyNotch.app"
