"""Draws Libs/ForeverKit/media/power.tga: a white power symbol (an open ring with a bar through the gap) on a
clear 64x64 texture, tinted in the game. Drawn at 4x and scaled down.

Usage: python3 tools/make-power.py  (needs Pillow)
"""
from PIL import Image, ImageDraw

S = 4
size = 64 * S
im = Image.new("L", (size, size), 0)
d = ImageDraw.Draw(im)
c, r, w = size / 2, 21 * S, 5 * S
d.arc((c - r, c - r + 3 * S, c + r, c + r + 3 * S), start=-60, end=240, fill=255, width=w)
d.rounded_rectangle((c - w / 2, 8 * S, c + w / 2, c + 2 * S), radius=w / 2, fill=255)
out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
out.putalpha(im)
out.resize((64, 64), Image.LANCZOS).save("Libs/ForeverKit/media/power.tga")
