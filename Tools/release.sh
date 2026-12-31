#!/bin/bash
# Makes build/release/Dozelock.dmg, checked by Apple, for the Releases page on GitHub. It publishes nothing.
# Needs a Developer ID certificate and an App Store Connect key: NOTARY_KEY (its .p8 file), NOTARY_KEY_ID
# and NOTARY_ISSUER.
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/sign.sh
OUT=build/release
notarize() {
  xcrun notarytool submit "$1" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait --timeout 20m | grep -E "^ *(id|status):" | tail -2 | tee "$OUT/notary.txt"
  grep -q "status: Accepted" "$OUT/notary.txt"
}
./build.sh --logos
rm -rf "$OUT"; mkdir -p "$OUT/disk"
ditto build/Dozelock.app "$OUT/disk/Dozelock.app"
# Apple only accepts signatures with a trusted time in them.
codesign --force --timestamp --preserve-metadata=identifier,entitlements,requirements,flags --sign "$(identity)" "$OUT/disk/Dozelock.app"
ditto -c -k --keepParent "$OUT/disk/Dozelock.app" "$OUT/app.zip"
notarize "$OUT/app.zip"
# With Apple's answer attached, the app opens on a Mac that is offline too.
xcrun stapler staple -q "$OUT/disk/Dozelock.app"
ln -s /Applications "$OUT/disk/Applications"
hdiutil create -quiet -volname Dozelock -srcfolder "$OUT/disk" -format ULFO -fs APFS "$OUT/Dozelock.dmg"
codesign --timestamp --sign "$(identity)" "$OUT/Dozelock.dmg"
notarize "$OUT/Dozelock.dmg"
xcrun stapler staple -q "$OUT/Dozelock.dmg"
rm -rf "$OUT/app.zip" "$OUT/notary.txt"
echo "Built $OUT/Dozelock.dmg"
