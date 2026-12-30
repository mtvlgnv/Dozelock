#!/bin/bash
# Builds and signs build/Latch.app.  ./build.sh install  also puts it in /Applications.
set -euo pipefail
cd "$(dirname "$0")"
source Tools/sign.sh
SWIFTC=(xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 -parse-as-library)
APP=build/Latch.app
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"

make_icon() {
  "${SWIFTC[@]}" Sources/Mascot.swift Tools/icon.swift -o build/icon
  build/icon build/icon.png
  mkdir -p build/Latch.iconset
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out build/Latch.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s * 2)) $((s * 2)) build/icon.png --out build/Latch.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/Latch.iconset -o build/Latch.icns
}

# The icon is only redrawn when its sources change, and alongside the app compile.
ICON=
if [ ! -f build/Latch.icns ] || [ Sources/Mascot.swift -nt build/Latch.icns ] || [ Tools/icon.swift -nt build/Latch.icns ]; then
  make_icon & ICON=$!
fi
"${SWIFTC[@]}" -O Sources/*.swift -o "$APP/Contents/MacOS/Latch"
if [ -n "$ICON" ]; then wait "$ICON"; fi
cp Info.plist "$APP/Contents/Info.plist"
cp build/Latch.icns "$APP/Contents/Resources/Latch.icns"
sign "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
if [ "${1:-}" = install ]; then
  ditto "$APP" /Applications/Latch.app
  echo "Installed /Applications/Latch.app"
fi
