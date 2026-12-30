#!/usr/bin/env python3
"""Cuts build/take.mov into docs/dozelock.mp4: title, camera moves, captions, end card.

Needs ffmpeg, Pillow and numpy. Times are seconds after the clapper flash, as in build/take.txt.
"""
import math, subprocess, sys
from collections import deque
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H, FPS = 1920, 1080, 60
TAKE, OUT = "build/take.mov", sys.argv[1] if len(sys.argv) > 1 else "docs/dozelock.mp4"
mark = {}
for line in open("build/take.txt"):
    word, *rest = line.split()
    if word == "mark": mark[rest[0]] = float(rest[1])

# Cameras: center x, center y, zoom, in points of the 960 x 540 stage. The panel hangs at x = 640.
WIDE, REACH, FACE, SMALL, PUSH, ICON = (480, 270, 1), (560, 175, 1.5), (545, 150, 1.8), (535, 165, 1.62), (540, 155, 1.74), (560, 122, 2.2)
m = mark
# from, to, speed, camera, seconds to get there, caption
SHOTS = [
    (m["title"], m["title"] + 1.75, 1, WIDE, 0, None),
    (m["title"] + 1.75, m["open"], 1, REACH, 0.8, None),
    (m["open"], m["eyes"] - 0.1, 1, WIDE, 0.6, "Your codes,\none click away."),
    (m["eyes"] - 0.1, m["eyes"] + 2.75, 1, FACE, 0.8, "It watches\nyour cursor."),
    (m["search"] - 0.15, m["copy"] - 0.35, 1, SMALL, 0.6, "Type to\nfind a code."),
    (m["copy"] - 0.35, m["copy"] + 1.0, 1, PUSH, 0.5, "Return\ncopies it."),
    (m["copy"] + 1.0, m["again"] - 0.45, 1, ICON, 0.7, "Off your clipboard\nin a minute."),
    (m["again"] - 0.1, m["typo"] - 0.1, 1, WIDE, 0.55, "⌃⌥K opens it\nfrom any app."),
    (m["typo"] - 0.1, m["clear"], 1, SMALL, 0.6, "No match?\nA head shake."),
    (m["clear"], m["clear"] + 0.45, 1, WIDE, 0.6, None),
    (m["nervous"] - 0.1, m["nervous"] + 4.1, 1.45, FACE, 0.7, "It trembles as\ntime runs out."),
    (m["nervous"] + 4.1, m["doze"] - 0.1, 1, WIDE, 0.6, "Then every\ncode is fresh."),
    (m["doze"] - 0.1, m["doze"] + 3.3, 1.2, FACE, 0.8, "Leave it alone\nand it naps."),
]
TITLE, END = 1.75, 2.9

def ease(t):
    t = min(max(t, 0), 1)
    return t * t * t * (t * (6 * t - 15) + 10)

def font(size, weight):
    f = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", size)
    axes = f.get_variation_axes()
    f.set_variation_by_axes([weight if a["name"] in (b"Weight", "Weight") else min(max(28, a["minimum"]), a["maximum"])
                             if b"ptical" in (a["name"] if isinstance(a["name"], bytes) else a["name"].encode()) else a["default"] for a in axes])
    return f

INK = (43, 30, 46)
def text_layer(lines, size, weight=640, ink=INK, gap=1.14, center=False):
    f = font(size, weight)
    boxes = [f.getlength(l) for l in lines]
    im = Image.new("RGBA", (int(max(boxes)) + 20, int(size * gap * len(lines) + size * 0.4)), ink + (0,))
    d = ImageDraw.Draw(im)
    for i, l in enumerate(lines):
        d.text(((im.width - boxes[i]) / 2 if center else 4, i * size * gap), l, font=f, fill=ink + (255,))
    return im

def paste(frame, layer, x, y, alpha):
    if alpha <= 0: return
    if alpha < 1:
        layer = layer.copy(); layer.putalpha(layer.getchannel("A").point(lambda v: int(v * alpha)))
    frame.paste(layer, (round(x), round(y)), layer)

icon = Image.open("build/icon.png").convert("RGBA").resize((300, 300), Image.LANCZOS)
name = text_layer(["Dozelock"], 132, 720, center=True)
tagline = text_layer(["Your 2FA codes, in the menu bar"], 52, 480, center=True)
promise = text_layer(["No account. No network. No tracking."], 52, 480, center=True)
captions = {s[5]: text_layer(s[5].split("\n"), 84) for s in SHOTS if s[5]}

def card(frame, line, shown, hidden):
    """Icon, name and one line, arriving one after another."""
    for layer, y, delay in ((icon, 235, 0), (name, 540, 0.08), (line, 712, 0.16)):
        a = ease((shown - delay) / 0.5) * (1 - ease(hidden / 0.35))
        paste(frame, layer, (W - layer.width) / 2, y + 36 * (1 - ease((shown - delay) / 0.6)), a)

# The whole film as a list of (source time, camera, caption, caption age, caption time left, output time).
plan, camera, clock = [], WIDE, 0.0
for start, end, speed, target, travel, caption in SHOTS:
    length = (end - start) / speed
    before = camera
    for i in range(round(length * FPS)):
        t = i / FPS
        k = ease(t / travel) if travel else 1
        camera = (before[0] + (target[0] - before[0]) * k, before[1] + (target[1] - before[1]) * k,
                  math.exp(math.log(before[2]) + (math.log(target[2]) - math.log(before[2])) * k))
        plan.append((start + t * speed, camera, caption, t, length - t))
total = len(plan) / FPS + END

def clapper():
    """Seconds into the take at which the bottom left corner turns magenta."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-t", "6", "-i", TAKE, "-vf", f"fps={FPS},crop=40:40:20:{H - 60},scale=1:1",
                          "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    px = np.frombuffer(raw, np.uint8).reshape(-1, 3).astype(int)
    lit = np.flatnonzero((px[:, 0] > 200) & (px[:, 1] < 90) & (px[:, 2] > 200))
    assert len(lit), "no clapper flash found"
    return lit[0] / FPS

def frames():
    p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", TAKE, "-vf", f"fps={FPS}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         stdout=subprocess.PIPE, bufsize=W * H * 3)
    try:
        while len(b := p.stdout.read(W * H * 3)) == W * H * 3: yield b
    finally:
        p.kill(); p.wait()

def render(raw, shot, n):
    _, (cx, cy, z), caption, age, left = shot
    w, h = W / z, H / z
    x, y = min(max(cx * 2 - w / 2, 0), W - w), min(max(cy * 2 - h / 2, 0), H - h)
    im = Image.frombuffer("RGB", (W, H), raw)
    if z > 1.001: im = im.resize((W, H), Image.LANCZOS, box=(x, y, x + w, y + h))
    else: im = im.copy()
    t = n / FPS
    if t < TITLE + 0.4: card(im, tagline, t + 0.35, max(0, t - TITLE + 0.2))
    if caption:
        layer = captions[caption]
        a = ease((age - 0.12) / 0.4)
        # Beside the menu bar icon in the close-up, halfway down otherwise.
        middle = 540 if z < 2 else 400
        paste(im, layer, 110, middle - layer.height / 2 + 30 * (1 - a), a * ease(left / 0.18))
    return im.tobytes()

def render_end(last, blank, n):
    t = n / FPS
    im = Image.blend(last, blank, ease(t / 0.5))
    card(im, promise, t - 0.25, 0)
    return im.tobytes()

offset = clapper()
print(f"clapper at {offset:.2f} s, film is {total:.1f} s")
out = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                        "-vf", "scale=out_color_matrix=bt709:out_range=tv,gradfun=1.6:20,format=yuv420p", "-c:v", "libx264", "-preset", "medium", "-crf", "17",
                        "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", OUT], stdin=subprocess.PIPE)
source, index, raw, blank = frames(), -1, None, None
with ThreadPoolExecutor(4) as pool:
    waiting = deque()
    for n, shot in enumerate(plan):
        want = round((shot[0] + offset) * FPS)
        while index < want:
            raw = next(source); index += 1
        if blank is None: blank = Image.frombytes("RGB", (W, H), raw)
        waiting.append(pool.submit(render, raw, shot, n))
        if len(waiting) >= 10: last = waiting.popleft().result(); out.stdin.write(last)
    while waiting: last = waiting.popleft().result(); out.stdin.write(last)
    last = Image.frombytes("RGB", (W, H), last)
    for part in pool.map(lambda n: render_end(last, blank, n), range(round(END * FPS))): out.stdin.write(part)
source.close()
out.stdin.close()
sys.exit(out.wait())
