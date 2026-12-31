#!/bin/bash
# Makes build/store/Dozelock.pkg for App Store Connect. Needs an Apple Distribution and a Mac installer
# certificate, and an App Store profile called "Dozelock App Store". It uploads nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
TEAM="$(security find-certificate -c "Apple Distribution" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/.*organizationalUnitName *= //p' | head -1)"
rm -rf build/store; mkdir -p build/store
xcodebuild -project Dozelock.xcodeproj -scheme Dozelock -configuration Store -derivedDataPath build/xcode \
  -destination "generic/platform=macOS" -archivePath build/store/Dozelock.xcarchive -quiet archive \
  DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" PROVISIONING_PROFILE_SPECIFIER="Dozelock App Store"
cat > build/store/options.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>export</string>
<key>teamID</key><string>$TEAM</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>Apple Distribution</string>
<key>installerSigningCertificate</key><string>3rd Party Mac Developer Installer</string>
<key>provisioningProfiles</key><dict><key>com.matveiloginov.dozelock</key><string>Dozelock App Store</string></dict>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath build/store/Dozelock.xcarchive -exportOptionsPlist build/store/options.plist -exportPath build/store -quiet
echo "Built build/store/Dozelock.pkg"
