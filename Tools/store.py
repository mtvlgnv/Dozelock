"""Finishes the App Store pictures: picks one take of the sparks, and gives the scanner something to look at.
store.py folder [take, 0 to 7]"""
import sys
from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
load = lambda name: Image.open(f"{out}/raw/{name}.png").convert("RGB")

def phone(size):
    """What the camera would see: a phone held up to it, showing the test export."""
    w, h = size
    room = Image.new("RGB", size, (92, 84, 88)); d = ImageDraw.Draw(room)
    for x, y, r, c in ((.1, .2, .30, (196, 160, 120)), (.93, .25, .26, (120, 132, 160)), (.05, .9, .32, (70, 62, 74)), (.95, .95, .3, (150, 110, 100))):
        d.ellipse([w * x - h * r, h * y - h * r, w * x + h * r, h * y + h * r], fill=c)
    room = room.filter(ImageFilter.GaussianBlur(60))
    pw, ph = 560, 1100
    body = Image.new("RGBA", (pw, ph), (0, 0, 0, 0)); d = ImageDraw.Draw(body)
    d.rounded_rectangle([0, 0, pw - 1, ph - 1], 84, fill=(24, 24, 28, 255)); d.rounded_rectangle([5, 5, pw - 6, ph - 6], 80, outline=(96, 96, 104, 255), width=3)
    d.rounded_rectangle([20, 20, pw - 21, ph - 21], 66, fill=(250, 250, 252, 255))
    code = Image.open("build/store/test-codes.png").convert("RGBA").resize((490, 490), Image.LANCZOS)
    body.alpha_composite(code, ((pw - 490) // 2, (ph - 490) // 2))
    body = body.rotate(3, Image.BICUBIC, expand=True)
    shade = Image.new("RGBA", size, (0, 0, 0, 0)); shade.paste((0, 0, 0, 120), ((w - body.width) // 2, (h - body.height) // 2 + 14), body.split()[3])
    room = Image.alpha_composite(room.convert("RGBA"), shade.filter(ImageFilter.GaussianBlur(24)))
    layer = Image.new("RGBA", size, (0, 0, 0, 0)); layer.paste(body, ((w - body.width) // 2, (h - body.height) // 2), body)
    return Image.alpha_composite(room, layer).convert("RGB").filter(ImageFilter.GaussianBlur(0.9))

load("1-open").save(f"{out}/1.png"); load("2-search").save(f"{out}/2.png"); load("5-nap").save(f"{out}/5.png")
# The button's tick is still being drawn while the sparks fly, so it comes from a moment later.
copied, tick = load(f"3-copied-{sys.argv[2] if len(sys.argv) > 2 else 3}"), (2405, 1490, 2525, 1605)
copied.paste(load("3-ticked").crop(tick), tick); copied.save(f"{out}/3.png")

scan = load("4-scan"); grey = scan.convert("L")
# The viewfinder's edges, measured down and across its dark middle.
down = [y for y in range(300, 1300) if grey.getpixel((1700, y)) < 60]; across = [x for x in range(1500, 2600) if grey.getpixel((x, 600)) < 60]
box = (across[0] - 2, down[0] - 2, across[-1] + 3, down[-1] + 3)
view = grey.crop(box); dark = view.getpixel((view.width // 2, view.height // 2))
# Whatever isn't the black viewfinder, such as the corner marks and what lies outside its rounded edge, stays on top.
keep = view.point(lambda v: max(0, min(255, round((v - dark) * 255 / (235 - dark)))))
scan.paste(Image.composite(scan.crop(box), phone(view.size), keep), box); scan.save(f"{out}/4.png")
