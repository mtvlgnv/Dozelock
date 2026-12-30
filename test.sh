#!/bin/bash
# Checks code generation, importing, storage, backups and the camera reader. Uses made-up secrets only.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
python3 Tests/make_export.py "$OUT/export.txt" & EXPORT=$!
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 \
  -O Sources/{Core,QR,Vault,Backup,Pictures,HotKey}.swift Tests/{main,Camera,Storage}.swift -o "$OUT/tests"
wait "$EXPORT"
"$OUT/tests" "$OUT/export.txt" "$OUT/backup.dozelock"
python3 Tests/open_backup.py "$OUT/backup.dozelock"
