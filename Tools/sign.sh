# Signs the app at $1. A Developer ID keeps its identity stable, so the keychain still trusts it
# after a rebuild. Without one it is signed for this Mac only. DOZELOCK_SIGN_ID picks another identity.
sign() {
  local id="${DOZELOCK_SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
  codesign --force --options runtime --timestamp=none --entitlements Dozelock.entitlements --sign "${id:--}" "$1"
}
