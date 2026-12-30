#!/bin/bash
# Runs the real panel through a script for about 15 seconds. Safe to run while you work.
set -euo pipefail
cd "$(dirname "$0")"
source Tools/sign.sh
APP=build/ui-test/Dozelock.app
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
SOURCES=()
for f in Sources/*.swift; do [ "$f" = Sources/Main.swift ] || SOURCES+=("$f"); done
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 "${SOURCES[@]}" Tests/UI/main.swift -o "$APP/Contents/MacOS/Dozelock"
sign "$APP" 2>/dev/null
if [ "${1:-}" != build ]; then exec "$APP/Contents/MacOS/Dozelock"; fi
