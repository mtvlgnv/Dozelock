#!/bin/bash
# Redraws the app icon in Assets.xcassets. Run it after changing Sources/Mascot.swift or Tools/icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 -parse-as-library \
  Sources/Mascot.swift Tools/icon.swift -o "$OUT/icon"
"$OUT/icon" "$OUT/icon.png"
SET=Assets.xcassets/AppIcon.appiconset
mkdir -p "$SET"
IMAGES=()
for s in 16 32 128 256 512; do
  for x in 1 2; do
    sips -z $((s * x)) $((s * x)) "$OUT/icon.png" --out "$SET/$s@$x.png" >/dev/null
    IMAGES+=("    { \"idiom\": \"mac\", \"size\": \"${s}x${s}\", \"scale\": \"${x}x\", \"filename\": \"$s@$x.png\" }")
  done
done
INFO='"info": { "author": "xcode", "version": 1 }'
echo "{ $INFO }" > Assets.xcassets/Contents.json
(IFS=$'\n'; echo "{"; echo "  \"images\": ["; echo "${IMAGES[*]}" | sed '$!s/$/,/'; echo "  ],"; echo "  $INFO"; echo "}") > "$SET/Contents.json"
