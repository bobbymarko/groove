# Draws the Windows installer's two pictures from the game's own art:
#   python tools/installer_art.py        (needs Pillow)
# tools/installer/welcome.bmp  the tall picture on the first and last page
# tools/installer/header.bmp   the wordmark at the top of the other pages
# Run it again only when the menu picture or the wordmark changes.
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INK = (1, 17, 43)          # the installer's dark blue (MUI_BGCOLOR in windows-installer.nsi)
bg = Image.open(os.path.join(ROOT, "assets/images/menu-bg.png")).convert("RGB")
mark = Image.open(os.path.join(ROOT, "assets/images/groove-wordmark-transparent.png")).convert("RGBA")
out = os.path.join(ROOT, "tools/installer")


def wordmark(width):
    return mark.resize((width, round(mark.height * width / mark.width)), Image.LANCZOS)


# Welcome: 164 x 314 at twice the size (Windows scales it down, sharper on big screens).
W, H = 328, 628
# The left peak of the menu picture, from the stars down to the trees.
src_h = 700
src_w = round(src_h * W / H)
x0 = 95
tall = bg.crop((x0, 40, x0 + src_w, 40 + src_h)).resize((W, H), Image.LANCZOS)
# Fade the bottom third into the ink, and the right edge a little, so it joins the page.
ink = Image.new("RGB", (W, H), INK)
fade = Image.new("L", (W, H), 0)
px = fade.load()
for y in range(H):
    down = max(0.0, (y - H * 0.62) / (H * 0.30))
    for x in range(W):
        side = max(0.0, (x - W * 0.82) / (W * 0.18))
        px[x, y] = round(255 * min(1.0, max(down, side * side)))
tall = Image.composite(ink, tall, fade)
m = wordmark(250)
tall.paste(m, ((W - m.width) // 2, H - m.height - 46), m)
tall.save(os.path.join(out, "welcome.bmp"))

# Header: 150 x 57 at twice the size, the wordmark on the ink.
head = Image.new("RGB", (300, 114), INK)
m = wordmark(210)
head.paste(m, (300 - m.width - 24, (114 - m.height) // 2), m)
head.save(os.path.join(out, "header.bmp"))
print("wrote", out)
