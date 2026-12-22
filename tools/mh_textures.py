# Run: python -I mh_textures.py <texjobs.json> <out>/textures
# Shrinks MakeHuman textures for the game. grey = luminance stretched so a colour tint
# gives the chosen colour while keeping fabric detail; alpha_* keeps transparency.
import sys, json, os
from PIL import Image, ImageOps
jobs = json.load(open(sys.argv[1], encoding="utf-8")); out = sys.argv[2]
def stretch(l):
    hist = l.histogram(); total = sum(hist); acc = 0; hi = 255
    for i in range(255, -1, -1):
        acc += hist[i]
        if acc > total * 0.03: hi = max(i, 1); break
    return l.point(lambda v: min(255, int(v * 235 / hi)))
for name, (src, mode) in jobs.items():
    if not src or not os.path.exists(src):
        print("MISSING", name, src); continue
    im = Image.open(src)
    size = 256 if mode == "rgb_small" else 1024
    im.thumbnail((size, size), Image.LANCZOS)
    dest = os.path.join(out, name)
    if mode in ("rgb", "rgb_small"):
        im = im.convert("RGB")
        if dest.endswith(".jpg"): im.save(dest, quality=88)
        else: im.save(dest, optimize=True)
    elif mode == "grey":
        im = stretch(im.convert("L")); im.save(dest, quality=88)
    elif mode == "alpha_grey":
        rgba = im.convert("RGBA"); a = rgba.getchannel("A")
        l = stretch(rgba.convert("L")); Image.merge("LA", (l, a)).save(dest, optimize=True)
    elif mode == "alpha":
        rgba = im.convert("RGBA"); rgba.save(dest, optimize=True)
    print(name, im.size, os.path.getsize(dest))
# Skin swatches for the Character screen: the average colour of each skin's face area.
cat_path = os.path.join(out, "..", "parts.json")
if os.path.exists(cat_path):
    cat = json.load(open(cat_path, encoding="utf-8"))
    for b in cat["bodies"].values():
        for s in b["skins"]:
            im = Image.open(os.path.join(out, "..", s["tex"])).convert("RGB")
            w, h = im.size
            c = im.crop((int(w * 0.3), int(h * 0.15), int(w * 0.7), int(h * 0.45))).resize((1, 1), Image.BOX).getpixel((0, 0))
            s["swatch"] = "#%02x%02x%02x" % c
    json.dump(cat, open(cat_path, "w", encoding="utf-8"), indent=1)
    print("swatches written")
