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
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 "${SOURCES[@]}" Tests/UI/*.swift -o "$APP/Contents/MacOS/Dozelock"
# DOZELOCK_LOGOS=1 shows brand logos, like ./build.sh --logos.
rm -rf "$APP/Contents/Resources"
if [ -n "${DOZELOCK_LOGOS:-}" ]; then mkdir "$APP/Contents/Resources"; cp Logos/logos.json "$APP/Contents/Resources/"; fi
codesign --force --options runtime --timestamp=none --entitlements Dozelock.entitlements --sign "$(identity)" "$APP" 2>/dev/null
# --rest checks that nothing keeps running once the panel is closed, whatever was going on.
if [ "$*" = --rest ]; then
  bad=0
  for group in "never quickly drowsy alarmed" "renaming typing locked shortcut" "backup moving twice party"; do
    runs=()
    for how in $group; do "$APP/Contents/MacOS/Dozelock" --rest "$how" & runs+=($!); done
    for run in "${runs[@]}"; do wait "$run" || bad=1; done
  done
  exit $bad
fi
if [ "${1:-}" != build ]; then exec "$APP/Contents/MacOS/Dozelock" "$@"; fi
