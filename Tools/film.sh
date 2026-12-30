#!/bin/bash
# Records the demo take to build/take.mov and its timings to build/take.txt. Needs ffmpeg.
# Everything happens on a backdrop that stays up until the camera is off.
set -euo pipefail
cd "$(dirname "$0")/.."
SCREEN=$(ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | sed -n 's/.*\[\([0-9]*\)\] Capture screen 0.*/\1/p' || true)
build/ui-test/Dozelock.app/Contents/MacOS/Dozelock --demo-film > build/take.txt & RUN=$!
until grep -q ^region build/take.txt; do sleep 0.05; done
IFS=, read -r X Y W H <<< "$(sed -n 's/^region //p' build/take.txt)"
sleep 0.3
ffmpeg -nostdin -v error -y -f avfoundation -capture_cursor 0 -framerate 60 -pixel_format nv12 -t 31.5 -i "$SCREEN:none" \
  -vf "crop=$((W * 2)):$((H * 2)):$((X * 2)):$((Y * 2))" -c:v h264_videotoolbox -b:v 45M build/take.mov 2>&1 | grep -v NSKVONotifying || true
wait $RUN
