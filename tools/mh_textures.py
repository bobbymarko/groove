# Run: python -I mh_textures.py <texjobs.json> <out>/textures
# Makes the game's textures from MakeHuman's. Modes:
#   skin         the skin picture at 2048 (faces are seen up close in the Character screen)
#   skin_normal  creases and wrinkles: a normal map made from the skin picture's fine detail
#   pores        a small tiling normal map of skin pores (made here, nothing from MakeHuman)
#   rgb          colour, 1024
#   eye          an eye, 512; MakeHuman's brown iris is red, so it is turned brown
#   grey         luminance stretched so a colour tint gives the chosen colour with the detail kept
#   trousers     grey, for the trousers of a whole suit (the lower part of its picture); the shirt is wiped
#   normal       a part's own normal map, 1024
#   normal_from  a fabric normal map made from the part's picture (weave, seams, folds)
#   alpha, alpha_grey  keep transparency (brows, lashes; hair, beards, glasses)
import sys, json, os
import numpy as np
from PIL import Image, ImageFilter, ImageDraw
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


def hair_mask(a):
    """Where a Smokeworks skin has hair painted on its scalp, 0..1, the size of the picture.
    MakeHuman UVs: the head is the right part of the picture, face on its side. The big
    dark patch is the hair; near it, every darker-than-skin speck counts too (the wispy
    hairline), but only as much as it is darker, so nothing else on the face is touched."""
    H, W = a.shape[:2]
    lum = a @ np.array([0.3, 0.59, 0.11], np.float32)
    x0 = int(W * 0.62)
    head = lum[:, x0:]
    ref = np.median(lum[int(H * .44):int(H * .52), int(W * .86):int(W * .92)])    # a cheek
    hw, hh = head.shape[1], H
    def img(arr): return Image.fromarray((arr.clip(0, 1) * 255).astype(np.uint8))
    def arr(im): return np.asarray(im.resize((hw, hh), Image.BILINEAR)).astype(np.float32) / 255.0
    s = max(1, H // 512)     # work at 512 for the big shapes
    small = img(head < ref * 0.55).resize((hw // s, hh // s), Image.BILINEAR)
    core = small.filter(ImageFilter.MinFilter(5)).filter(ImageFilter.MaxFilter(7))   # big patches only
    n = core.size[1]; u0 = lambda u: int((u - 0.62) / 0.38 * core.size[0])
    core.paste(0, (u0(0.86), int(n * .42), u0(0.95), int(n * .61)))      # the open mouth is dark too, but not hair
    # The soft edge of the hairline across the forehead goes completely, or a line of it stays.
    edge = Image.new("L", core.size, 0); front = (0, int(n * .378), u0(0.812), int(n * .657))
    edge.paste(core.filter(ImageFilter.MaxFilter(11)).crop(front), front[:2])
    edge = edge.filter(ImageFilter.GaussianBlur(1.5))
    zone = arr(core.filter(ImageFilter.MaxFilter(13)).filter(ImageFilter.GaussianBlur(3)))
    core = arr(core.filter(ImageFilter.GaussianBlur(1.5)))
    soft = np.asarray(img(head).filter(ImageFilter.GaussianBlur(2))).astype(np.float32) / 255.0
    dark = np.clip((ref * 0.97 - soft) / (ref * 0.18), 0, 1)
    hm = np.maximum(np.maximum(core, arr(edge)), dark * np.clip(zone * 1.5, 0, 1))
    hm = np.asarray(img(hm).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(2))).astype(np.float32) / 255.0
    m = np.zeros_like(lum)
    m[:, x0:] = hm
    # The brows' own band goes whole; just below it, towards the nose, only the dark hairs.
    def smooth(b): return np.asarray(Image.fromarray((b * 255).clip(0, 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(3))).astype(np.float32) / 255.0
    hairs = np.clip((ref * 0.8 - lum) / (ref * 0.15), 0, 1) * (brow_mask(W, H, 0.8325) > 0.5)
    return np.maximum(np.maximum(m, brow_mask(W, H)), smooth(hairs))


def brow_mask(W, H, low=0.8265):
    """Where the eyebrows are on MakeHuman's face, 0..1. The game lays its own over them,
    in the colour of the hair, so painted ones would make a second pair."""
    im = Image.new("L", (1024, 1024), 0); d = ImageDraw.Draw(im)
    for top, bottom in ((0.436, 0.509), (0.524, 0.597)):
        d.rounded_rectangle((0.805 * 1024, top * 1024, low * 1024, bottom * 1024), 9, fill=255)
    im = im.filter(ImageFilter.GaussianBlur(2.5)).resize((W, H), Image.BILINEAR)
    return np.asarray(im).astype(np.float32) / 255.0


GRAIN = [0, 0, 0, 0]    # y, x, size, picture size: the clean patch of the skin being worked on


def find_grain(a, ref):
    """A plain patch of face skin: no eye, brow, lip or nostril in it (all darker), even light."""
    H, W = a.shape[:2]; n = H // 14
    lum = a @ np.array([0.3, 0.59, 0.11], np.float32)
    best = None
    for y in range(int(H * .2), int(H * .8) - n, n // 4):
        for x in range(int(W * .66), W - n, n // 4):
            b = lum[y:y + n, x:x + n]
            if b.min() < ref * 0.8 or abs(b.mean() - ref) > ref * 0.1: continue
            score = b.std() + abs(b[: n // 2].mean() - b[n // 2:].mean()) + abs(b[:, : n // 2].mean() - b[:, n // 2:].mean())
            if best is None or score < best[0]: best = (score, y, x)
    if best: GRAIN[:] = [best[1], best[2], n, H]


def skin_grain(a, flat):
    """Fine grain (pores, specks) like a clean patch of the face's, over the whole picture:
    random noise with that patch's mix of fine and coarse detail, so a filled scalp has the
    same texture as the face (no smooth smear) and no copied pattern repeats. flat is what
    "no grain" is (0 for colour)."""
    H, W = a.shape[:2]
    if a.shape[0] == GRAIN[3]: src = a
    else: src = np.asarray(Image.fromarray((a * 255).clip(0, 255).astype(np.uint8)).resize((GRAIN[3], GRAIN[3]), Image.LANCZOS)).astype(np.float32) / 255.0
    n = GRAIN[2]; p = src[GRAIN[0]:GRAIN[0] + n, GRAIN[1]:GRAIN[1] + n]
    p = p - p.mean((0, 1))
    win = np.outer(np.hanning(n), np.hanning(n))[..., None]
    spec = np.abs(np.fft.fft2(p * win, axes=(0, 1))) ** 2 / (win ** 2).sum()
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n)))
    bins = np.linspace(0, 0.71, 40); idx = np.digitize(k, bins)
    prof = np.stack([[spec[..., c][idx == i].mean() if (idx == i).any() else 0 for i in range(len(bins) + 1)] for c in range(3)], 1)
    prof[: 3] = 0       # nothing broad: only grain (the fill gives the broad colour)
    scale = GRAIN[3] / H     # this picture may be smaller than the colour picture
    K = np.hypot(*np.meshgrid(np.fft.fftfreq(W), np.fft.fftfreq(H))) * scale
    I = np.clip(np.digitize(K, bins), 0, len(bins))
    rng = np.random.default_rng(3)
    ph = np.fft.fft2(rng.standard_normal((H, W)))
    out = np.stack([np.real(np.fft.ifft2(ph * np.sqrt(prof[I, c]))) for c in range(3)], -1)
    return out.astype(np.float32) + flat

def push_pull(a, w):
    """Fills where the weight w is low with a smooth blend of the good colour around it."""
    levels = [(a * w[..., None], w)]
    while min(levels[-1][1].shape) > 2:
        ca, cw = levels[-1]; h, wd = cw.shape
        def down(x): return x[: h // 2 * 2, : wd // 2 * 2].reshape(h // 2, 2, wd // 2, 2, *x.shape[2:]).mean((1, 3))
        levels.append((down(ca), down(cw)))
    ca, cw = levels[-1]
    col = ca / np.maximum(cw, 1e-6)[..., None]
    for ca, cw in reversed(levels[:-1]):
        h, wd = cw.shape
        up = np.stack([np.asarray(Image.fromarray(col[..., c].astype(np.float32), "F").resize((wd, h), Image.BILINEAR))
                       for c in range(col.shape[2])], -1)
        k = np.clip(cw * 4.0, 0, 1)[..., None]
        col = k * (ca / np.maximum(cw, 1e-6)[..., None]) + (1 - k) * up
    return col


MASKS = {}


def dehair(im, key, mask=None):
    """Paints the hair a Smokeworks map has on its scalp over with what is around it, so
    it never shows under lighter hair or on the forehead. The skin's colour picture makes
    the mask (kept under key); its bump and shine maps reuse it at their own size."""
    a = np.asarray(im.convert("RGB")).astype(np.float32) / 255.0
    H, W = a.shape[:2]
    if mask is None:
        mask = hair_mask(a); MASKS[key] = mask
        lum = a @ np.array([0.3, 0.59, 0.11], np.float32)
        find_grain(a, np.median(lum[int(H * .44):int(H * .52), int(W * .86):int(W * .92)]))
    m = np.asarray(Image.fromarray(mask.astype(np.float32), "F").resize((W, H), Image.BILINEAR)).clip(0, 1)
    fill = push_pull(a, 1.0 - m) + (skin_grain(a, 0.0) * 0.8 if GRAIN[2] else 0.0)
    out = a * (1 - m[..., None]) + fill * m[..., None]
    return Image.fromarray((out.clip(0, 1) * 255).astype(np.uint8))


def base_mask(name):
    """The hair mask of the skin a _d or _orm picture belongs to (made from its colour picture)."""
    key = name.rsplit("_", 1)[0] + ".jpg"
    if key not in MASKS and key in jobs and jobs[key][0] and os.path.exists(jobs[key][0]):
        im = Image.open(jobs[key][0]).convert("RGB").resize((2048, 2048), Image.LANCZOS)
        dehair(im, key)
    return MASKS.get(key)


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
        im = dehair(im.convert("RGB").resize((2048, 2048), Image.LANCZOS), name)
        im.save(dest, quality=90)
    elif mode == "detail":     # a skin's own fine bumps (pores), kept sharp
        im = im.convert("RGB"); im.thumbnail((2048, 2048), Image.LANCZOS)
        m = base_mask(name)
        if m is not None: im = dehair(im, name, m)     # no hair strands left in the bumps
        # Only the pores: broad shapes (kneecaps, collarbones) are in the body already, and
        # drawn a second time they come out as dark outlines.
        im = im.resize((1024, 1024), Image.LANCZOS)
        f = np.asarray(im).astype(np.float32); broad = np.asarray(im.filter(ImageFilter.GaussianBlur(3))).astype(np.float32)
        # Strokes on the elbows and throat stand far out of the pores around them: capped to pore size.
        pore = f - broad; cap = 2.0 * np.median(np.abs(pore[..., :2])) + 2.0
        pore = np.clip(pore, -cap, cap)
        strong = np.abs(f - broad)[..., :2].max(-1) > cap * 1.6
        many = np.asarray(Image.fromarray((strong * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(4))).astype(np.float32) / 255.0
        pore *= 1.0 - np.clip(many * 4.0 - 0.3, 0, 0.9)[..., None]      # where they crowd together, nearly flat
        print(name, "cap", round(float(cap), 2), "strong", round(float(strong.mean()), 4))
        im = Image.fromarray((pore + np.array([128, 128, 255], np.float32)).clip(0, 255).astype(np.uint8))
        im.save(dest, quality=92)
    elif mode == "orm":        # red: shadow in folds, green: roughness
        im = im.convert("RGB"); im.thumbnail((1024, 1024), Image.LANCZOS)
        m = base_mask(name)
        if m is not None: im = dehair(im, name, m)     # the scalp's shine like the forehead's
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
        elif mode == "trousers":
            l = im.convert("L"); w, h = l.size; top = int(h * 0.41)
            low = l.crop((0, top, w, h))
            cloth = low.crop((int(w * 0.1), int(h * 0.12), int(w * 0.35), int(h * 0.5)))
            mid = sorted(cloth.getdata())[cloth.width * cloth.height // 2]
            if mid < 90:      # black cloth: made light, or no colour would show on it
                low = low.point(lambda v: min(255, int(255 * (0.7 + 0.3 * v / 255.0))))
            else:
                low = stretch(low)
            im = Image.new("L", (w, h), 200); im.paste(low, (0, top)); im.save(dest, quality=88)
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
