#!/bin/bash
# Builds and signs build/Dozelock.app.
#   ./build.sh --logos    adds the brand logos in Logos/logos.json.
#   ./build.sh install    also puts the app in /Applications.
set -euo pipefail
cd "$(dirname "$0")"
source Tools/sign.sh
xcodebuild -project Dozelock.xcodeproj -scheme Dozelock -configuration Release -derivedDataPath build/xcode \
  -destination "generic/platform=macOS" -quiet build \
  CODE_SIGN_IDENTITY="$(identity)" OTHER_CODE_SIGN_FLAGS=--timestamp=none
rm -rf build/Dozelock.app
ditto build/xcode/Build/Products/Release/Dozelock.app build/Dozelock.app
if [[ " $* " == *" --logos "* ]]; then
  cp Logos/logos.json build/Dozelock.app/Contents/Resources/
  codesign --force --timestamp=none --preserve-metadata=identifier,entitlements,requirements,flags --sign "$(identity)" build/Dozelock.app 2>/dev/null
fi
codesign --verify --strict build/Dozelock.app
echo "Built build/Dozelock.app"
if [[ " $* " == *" install "* ]]; then
  rm -rf /Applications/Dozelock.app
  ditto build/Dozelock.app /Applications/Dozelock.app
  echo "Installed /Applications/Dozelock.app"
fi
