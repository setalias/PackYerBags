"""Draws media/wordmark.tga, the name in the settings window header.

"PackYer" in gold, "Bags" in toxic green, heavy italic with a dark outline and a
soft shadow, drawn at 4x and scaled down. The text sits in the top-left corner
of a 512x128 texture; the size it uses is printed for Settings.lua (WORDMARK).

Usage: python3 tools/make-wordmark.py  (needs Pillow and the Inter fonts)
"""
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT = "/usr/share/fonts/opentype/inter/InterDisplay-BlackItalic.otf"
S = 4  # supersampling
PARTS = [("PackYer", ((255, 222, 130), (214, 150, 40))), ("Bags", ((160, 255, 110), (60, 170, 30)))]
SIZE = 62 * S
OUTLINE = 3 * S
PADDING = 4 * S


def gradient(w, h, top, bottom):
    g = Image.new("RGBA", (w, h))
    px = g.load()
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        for x in range(w):
            px[x, y] = c + (255,)
    return g


font = ImageFont.truetype(FONT, SIZE)
canvas_w, canvas_h = 512 * S, 128 * S
fill = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
mask_all = Image.new("L", (canvas_w, canvas_h), 0)
x = PADDING + OUTLINE
y = PADDING + OUTLINE - font.getbbox("P")[1]
for word, (top, bottom) in PARTS:
    m = Image.new("L", (canvas_w, canvas_h), 0)
    ImageDraw.Draw(m).text((x, y), word, font=font, fill=255)
    box = m.getbbox()
    grad = gradient(canvas_w, canvas_h, top, bottom)
    # The gradient runs over the letters only, not the whole texture.
    grad = gradient(canvas_w, box[3] - box[1], top, bottom)
    layer = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    layer.paste(grad, (0, box[1]))
    fill.paste(layer, (0, 0), m)
    mask_all = Image.composite(Image.new("L", m.size, 255), mask_all, m)
    x += font.getlength(word) - 2 * S

outline = mask_all.filter(ImageFilter.MaxFilter(OUTLINE * 2 + 1))
shadow = outline.filter(ImageFilter.GaussianBlur(3 * S))
out = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
out.paste((0, 0, 0, 150), (S, 2 * S), shadow)
dark = Image.new("RGBA", (canvas_w, canvas_h), (28, 18, 10, 255))
out = Image.composite(dark, out, outline)
out.alpha_composite(fill)

box = out.getbbox()
small = out.resize((512, 128), Image.LANCZOS)
w, h = -(-box[2] // S), -(-box[3] // S)
small.save("media/wordmark.tga")
print("wordmark uses %dx%d of 512x128" % (w, h))
