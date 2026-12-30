# Prints the identity to sign with. A Developer ID stays the same from build to build, so the keychain
# still trusts the app after a rebuild. Without one ("-") it is signed for this Mac only.
# DOZELOCK_SIGN_ID picks another identity.
identity() {
  local id="${DOZELOCK_SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
  echo "${id:--}"
}
