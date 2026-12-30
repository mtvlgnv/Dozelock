#!/bin/bash
# Retakes the pictures in docs/ with made-up accounts on a plain backdrop.
set -euo pipefail
cd "$(dirname "$0")/.."
build/ui-test/Dozelock.app/Contents/MacOS/Dozelock --shots | while read -r _ name region; do
  screencapture -x -R"$region" "docs/$name.png"
done
