#!/bin/bash
# Runs the real panel through a script for about 15 seconds. Safe to run while you work.
set -euo pipefail
cd "$(dirname "$0")"
source Tools/sign.sh
APP=build/ui-test/Dozelock.app
mkdir -p "$APP/Contents/MacOS"
# The test app gets an id of its own, so it never shares preferences or files with the real one.
sed -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/com.matveiloginov.dozelock.test/' -e 's/$(PRODUCT_NAME)/Dozelock/' \
  -e 's/$(EXECUTABLE_NAME)/Dozelock/' -e 's/$(MARKETING_VERSION)/1.0/' -e 's/$(CURRENT_PROJECT_VERSION)/1/' \
  -e 's/$(MACOSX_DEPLOYMENT_TARGET)/26.0/' Info.plist > "$APP/Contents/Info.plist"
SOURCES=()
for f in Sources/*.swift; do [ "$f" = Sources/Main.swift ] || SOURCES+=("$f"); done
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 "${SOURCES[@]}" Tests/UI/main.swift -o "$APP/Contents/MacOS/Dozelock"
codesign --force --options runtime --timestamp=none --entitlements Dozelock.entitlements --sign "$(identity)" "$APP" 2>/dev/null
if [ "${1:-}" != build ]; then exec "$APP/Contents/MacOS/Dozelock" "$@"; fi
