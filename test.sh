#!/bin/bash
# Checks code generation and importing. Uses made-up secrets only.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
python3 Tests/make_export.py "$OUT/export.txt" & EXPORT=$!
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 \
  Sources/Core.swift Sources/QR.swift Tests/main.swift -o "$OUT/tests"
wait "$EXPORT"
"$OUT/tests" "$OUT/export.txt"
