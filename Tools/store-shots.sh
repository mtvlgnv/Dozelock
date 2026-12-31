#!/bin/bash
# Makes the App Store pictures in build/store/pictures, 2880 x 1800, and the reviewer's test QR code.
# Fills the screen for about 40 seconds. Needs a 1440 x 900 display and Pillow.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/store/pictures; rm -rf "$OUT"; mkdir -p "$OUT/raw"
xcrun swift Tools/review-qr.swift build/store/test-codes.png
build/ui-test/Dozelock.app/Contents/MacOS/Dozelock --store | while read -r _ name window; do
  screencapture -x -o -l"$window" "$OUT/raw/$name.png"
done
python3 Tools/store.py "$OUT"
