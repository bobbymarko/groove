# Run: python -I mh_textures.py <texjobs.json> <out>/textures
# Makes the game's textures from MakeHuman's. Modes:
#   skin         the skin picture at 2048 (faces are seen up close in the Character screen)
#   skin_normal  creases and wrinkles: a normal map made from the skin picture's fine detail
#   pores        a small tiling normal map of skin pores (made here, nothing from MakeHuman)
#   rgb          colour, 1024
#   eye          an eye, 512; MakeHuman's brown iris is red, so it is turned brown
#   grey         luminance stretched so a colour tint gives the chosen colour with the detail kept
#   normal       a part's own normal map, 1024
#   normal_from  a fabric normal map made from the part's picture (weave, seams, folds)
#   alpha, alpha_grey  keep transparency (brows, lashes; hair, beards, glasses)
import sys, json, os
import numpy as np
from PIL import Image, ImageFilter
jobs = json.load(open(sys.argv[1], encoding="utf-8")); out = sys.argv[2]


def stretch(l):
    hist = l.histogram(); total = sum(hist); acc = 0; hi = 255
    for i in range(255, -1, -1):
        acc += hist[i]
        if acc > total * 0.03: hi = max(i, 1); break
    return l.point(lambda v: min(255, int(v * 235 / hi)))


def normal_from_height(h, strength, wrap=False):
    """Height (float array, 0..1) to an OpenGL-style normal map picture (Godot's)."""
    if wrap:
        dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    else:
        dy, dx = np.gradient(h)
    nx, ny, nz = -dx * strength, dy * strength, np.ones_like(h)
    n = np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([nx / n, ny / n, nz / n], -1) * 0.5 + 0.5
    return Image.fromarray((rgb * 255).clip(0, 255).astype(np.uint8), "RGB")


def detail_height(im, size, blur):
    """Only the fine detail of a picture: its luminance less a blurred copy (no big light and shade)."""
    l = im.convert("L").resize((size, size), Image.LANCZOS)
    fine = np.asarray(l, np.float32) / 255.0
    broad = np.asarray(l.filter(ImageFilter.GaussianBlur(blur)), np.float32) / 255.0
    return fine - broad


def pores(size=512, seed=7):
    """Tiling skin pores: small dents scattered over a soft bumpy surface."""
    rng = np.random.default_rng(seed)
    def wrap_blur(a, r):
        f = np.fft.fft2(a)
        ky = np.fft.fftfreq(a.shape[0])[:, None]; kx = np.fft.fftfreq(a.shape[1])[None, :]
        return np.real(np.fft.ifft2(f * np.exp(-2 * (np.pi * r) ** 2 * (kx * kx + ky * ky))))
    h = wrap_blur(rng.standard_normal((size, size)), 9.0) * 0.5
    h += wrap_blur(rng.standard_normal((size, size)), 2.5) * 0.4
    dents = np.zeros((size, size)); idx = rng.integers(0, size, (1500, 2)); dents[idx[:, 0], idx[:, 1]] = 1.0
    h -= wrap_blur(dents, 2.2) * 25.0
    h = (h - h.min()) / (h.max() - h.min())
    return normal_from_height(h, 3.0, wrap=True)


def dehair(im, keep=0.18):
    """Paints the dark hair a Smokeworks skin has on its scalp over with the skin around
    it (keeping a faint shadow), so it never shows under lighter hair. MakeHuman UVs:
    the head is the right part of the picture, face on its side."""
    im = im.convert("RGB"); W, H = im.size
    a = np.asarray(im).astype(np.float32) / 255.0
    lum = a @ np.array([0.3, 0.59, 0.11], np.float32)
    x0 = int(W * 0.62)
    head = lum[:, x0:]
    # skin brightness: a cheek patch
    cheek = lum[int(H * .44):int(H * .52), int(W * .86):int(W * .92)]
    ref = np.median(cheek)
    dark = (head < ref * 0.55).astype(np.uint8) * 255
    m = Image.fromarray(dark).resize((head.shape[1] // 2, H // 2), Image.BILINEAR)
    m = m.filter(ImageFilter.MinFilter(21)).filter(ImageFilter.MaxFilter(31))    # big patches only
    m = m.filter(ImageFilter.GaussianBlur(6)).resize((head.shape[1], H), Image.BILINEAR)
    mask = np.asarray(m).astype(np.float32) / 255.0
    mask = np.minimum(mask, np.clip((ref * 0.8 - head) / (ref * 0.4), 0, 1) * 0 + 1) * mask
    # colour to fill with: skin around it, spread in with a masked blur
    part = a[:, x0:]
    good = (1.0 - (mask > 0.05)).astype(np.float32)
    def blur(arr, r):
        h, w = arr.shape    # blur by shrinking and growing again
        small = Image.fromarray(arr.astype(np.float32), "F").resize((max(1, w // r), max(1, h // r)), Image.BOX)
        return np.asarray(small.resize((w, h), Image.BILINEAR))
    fill = np.zeros_like(part)
    for r in (8, 32, 128):
        g = blur(good, r)
        f = np.stack([blur(part[..., c] * good, r) for c in range(3)], -1) / np.maximum(g, 1e-4)[..., None]
        fill = np.where((fill.sum(-1) == 0)[..., None] & (g[..., None] > 0.05), f, fill)
    fill = np.where(fill.sum(-1, keepdims=True) == 0, np.median(part[good > 0], 0), fill)
    k = (mask * (1 - keep))[..., None]
    a[:, x0:] = part * (1 - k) + fill * k
    return Image.fromarray((a.clip(0, 1) * 255).astype(np.uint8))


for name, (src, mode) in jobs.items():
    dest = os.path.join(out, name)
    if mode == "pores":
        im = pores(); im.save(dest, quality=92)
        print(name, im.size, os.path.getsize(dest)); continue
    if not src or not os.path.exists(src):
        print("MISSING", name, src); continue
    im = Image.open(src)
    if mode == "skin_normal":
        im = normal_from_height(detail_height(im, 1024, 3.0), 6.0)
        im.save(dest, quality=92)
    elif mode == "hair_normal":     # strands as ridges: fine detail only, strong
        im = normal_from_height(detail_height(im.convert("RGB"), 1024, 2.5), 9.0)
        im.save(dest, quality=92)
    elif mode == "normal_from":
        im = normal_from_height(detail_height(im, 1024, 4.0), 5.0)
        im.save(dest, quality=92)
    elif mode == "skin_smoke":
        im = dehair(im.convert("RGB").resize((2048, 2048), Image.LANCZOS))
        im.save(dest, quality=90)
    elif mode == "detail":     # a skin's own fine bumps (pores), kept sharp
        im = im.convert("RGB"); im.thumbnail((2048, 2048), Image.LANCZOS)
        im.save(dest, quality=92)
    elif mode == "orm":        # red: shadow in folds, green: roughness
        im = im.convert("RGB"); im.thumbnail((1024, 1024), Image.LANCZOS)
        im.save(dest, quality=90)
    elif mode == "normal":
        im = im.convert("RGB"); im.thumbnail((1024, 1024), Image.LANCZOS)
        im.save(dest, quality=92)
    elif mode == "eye":
        rgba = im.convert("RGBA"); im = Image.new("RGB", rgba.size)    # see-through parts black
        im.paste(rgba, mask=rgba.getchannel("A")); im.thumbnail((512, 512), Image.LANCZOS)
        if name == "eye_brown.png":
            hsv = np.asarray(im.convert("HSV")).astype(np.int16)
            h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
            red = (s > 70) & ((h < 18) | (h > 240))      # PIL hue 0..255
            h[red] = 14; s[red] = (s[red] * 0.8).astype(np.int16); v[red] = (v[red] * 0.75).astype(np.int16)
            im = Image.fromarray(hsv.clip(0, 255).astype(np.uint8), "HSV").convert("RGB")
        im.save(dest, optimize=True)
    else:
        size = {"skin": 2048}.get(mode, 1024)
        im.thumbnail((size, size), Image.LANCZOS)
        if mode in ("rgb", "skin"):
            im = im.convert("RGB")
            if dest.endswith(".jpg"): im.save(dest, quality=90)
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
