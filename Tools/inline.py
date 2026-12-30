#!/usr/bin/env python3
"""Makes docs/dozelock.webp, the silent loop shown in the README, from docs/dozelock.mp4."""
import subprocess
from PIL import Image
W, H, FPS = 960, 540, 20
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", "docs/dozelock.mp4", "-vf", f"fps={FPS},scale={W}:{H}:flags=lanczos",
                      "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
size = W * H * 3
frames = [Image.frombytes("RGB", (W, H), raw[i:i + size]) for i in range(0, len(raw), size)]
frames[0].save("docs/dozelock.webp", save_all=True, append_images=frames[1:], duration=1000 // FPS, loop=0, quality=72, method=3)
