"""Builds media/banner.tga, the picture in the settings window header, from media/banner.png
(sandy's PackYerBags banner).

Crops to the bag and the name and makes the near-black background clear (by brightness, so the
green swirls and the art stay), softens every edge along a cosine curve so nothing ends in a
hard line, and scales it into the top-left corner of a 1024x512 texture.
The size it uses is printed for Settings.lua (the header in Options.lua).

Usage: python3 tools/make-banner.py  (needs Pillow)
"""
import math

from PIL import Image

CROP = (0, 10, 2172, 714)  # left, top, right, bottom in banner.png
FEATHER_X, FEATHER_Y = 0.02, 0.04  # share of the width / height that fades out at each edge
DARK, BRIGHT = 0.09, 0.35  # brightness that is fully clear / fully solid

im = Image.open("media/banner.png").convert("RGBA").crop(CROP)
w, h = im.size


def ramp(i, n, share):
    edge = n * share
    d = min(i, n - 1 - i)
    if d >= edge:
        return 1.0
    return 0.5 - 0.5 * math.cos(math.pi * d / edge)


cols = [ramp(x, w, FEATHER_X) for x in range(w)]
rows = [ramp(y, h, FEATHER_Y) for y in range(h)]
px = list(getattr(im, "get_flattened_data", im.getdata)())


def solid(p):
    v = max(p[0], p[1], p[2]) / 255
    t = min(1.0, max(0.0, (v - DARK) / (BRIGHT - DARK)))
    return t * t * (3 - 2 * t)


alpha = Image.new("L", (w, h))
alpha.putdata([int(255 * solid(px[y * w + x]) * rows[y] * cols[x]) for y in range(h) for x in range(w)])
im.putalpha(alpha)

out_w = 1024
out_h = round(h * out_w / w)
small = im.resize((out_w, out_h), Image.LANCZOS)
canvas = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
canvas.paste(small, (0, 0))
canvas.save("media/banner.tga")
print("banner uses %dx%d of 1024x512" % (out_w, out_h))
