#!/usr/bin/env python3
"""Build a showcase route's bundled ground (assets/routes/<name>/) from public US data.

  tools/build_showcase.py <name> <route.gpx> <download dir>

Heights: USGS 3DEP (lidar, public domain). Aerial: USGS/USDA NAIP, four bands
(public domain). Downloads are kept in <download dir> and reused. Writes:
  near.dem, far.dem   heights, 16 bits split over R and G of a PNG (named .dem
                      so Godot does not import it), with near.json / far.json
  near.air, far.air   the ground's colour from above (JPEG)
  near.nrm            the near ground's normals (JPEG): cliffs seen from afar
  plants.dem          how green each 2 m square is (0..255), from red and infrared
  route.gpx           there and back, turning in a small loop at each end; or, from a
                      GPX with three segments, up the first, along the second, back along
                      it to where the third leaves it, and home along the third
An info.json already in the folder may ask for: "far_air" (pictures finer than the far
heights by this much) and "horizon" (metres: horizon.dem, the mountains beyond, dropped
by the earth's curve). For an "alpine" biome plants.dem also holds trees (G) and snow (B).
"streams": true (creeks and falls from OpenStreetMap, ODbL: laid along the lidar's own
gullies and cut into near.dem; streams.json, with where the trail crosses them).
Lakes and rivers come from OpenStreetMap: import the GPX in Groove once and copy its .cover here.
Needs only the standard library, curl and macOS sips.
"""
import array, concurrent.futures, json, math, os, re, struct, subprocess, sys, zlib

UA = "GrooveRouteBuilder/0.1"
DEM = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
NAIP = "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPPlus/ImageServer/exportImage"
STEP = 0.04            # metres per height unit (more where the land is taller than 2,600 m)
NEAR = (1250.0, 2.0)   # reach beyond the route, metres a pixel
FAR = (8800.0, 20.0)
HORIZON = 160.0        # metres a pixel


def fetch(url, box, w, h, kind, out):
    if os.path.exists(out):
        return
    q = f"{url}?bbox={','.join('%.6f' % v for v in box)}&bboxSR=4326&imageSR=4326&size={w},{h}&format=tiff&adjustAspectRatio=false&pixelType={kind}&interpolation=RSP_BilinearInterpolation&f=json"
    get = ["curl", "-sfL", "-m", "240", "--retry", "3", "--retry-delay", "5", "--retry-all-errors", "-A", UA]
    href = json.loads(subprocess.run(get + [q], check=True, stdout=subprocess.PIPE).stdout)["href"]
    subprocess.run(get + ["-o", out + ".part", href], check=True)
    os.replace(out + ".part", out)
    # (Left to itself the server widens the box to square its degrees.)
    got = corner(out)
    if max(abs(got[0] - box[0]) * w, abs(got[1] - box[3]) * h) > max(box[2] - box[0], box[3] - box[1]) * 0.6 or \
            abs(got[2] * w - (box[2] - box[0])) > 1e-5 or abs(got[3] * h - (box[3] - box[1])) > 1e-5:
        os.remove(out)
        sys.exit(f"{out}: the server sent another area than asked for: {got}")


def corner(path):
    """A GeoTIFF's west, north and degrees a pixel."""
    b = open(path, "rb").read()
    e = "<" if b[:2] == b"II" else ">"
    o = struct.unpack(e + "I", b[4:8])[0]
    at = {}
    for i in range(struct.unpack(e + "H", b[o:o + 2])[0]):
        tag, _, _, v = struct.unpack(e + "HHII", b[o + 2 + i * 12:o + 14 + i * 12])
        at[tag] = v
    west, north = struct.unpack(e + "2d", b[at[33922] + 24:at[33922] + 40])
    return (west, north) + struct.unpack(e + "2d", b[at[33550]:at[33550] + 16])


def tiff(path):
    """An uncompressed TIFF's pixels: (width, height, bytes per pixel, rows as one bytearray)."""
    b = open(path, "rb").read()
    e = "<" if b[:2] == b"II" else ">"
    at = struct.unpack(e + "I", b[4:8])[0]
    tags = {}
    size = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 11: 4, 12: 8, 16: 8}
    for i in range(struct.unpack(e + "H", b[at:at + 2])[0]):
        t, k, n, v = struct.unpack(e + "HHI4s", b[at + 2 + i * 12:at + 14 + i * 12])
        if k not in (3, 4):
            continue
        z = size[k] * n
        raw = v[:z] if z <= 4 else b[struct.unpack(e + "I", v)[0]:][:z]
        tags[t] = struct.unpack(e + str(n) + ("H" if k == 3 else "I"), raw)
    w, h = tags[256][0], tags[257][0]
    assert tags.get(259, (1,))[0] == 1, "compressed"
    bpp = sum(tags[258]) // 8
    out = bytearray(w * h * bpp)
    if 324 in tags:
        tw, th, offs = tags[322][0], tags[323][0], tags[324]
        across = (w + tw - 1) // tw
        for k, o in enumerate(offs):
            x0, y0 = (k % across) * tw, (k // across) * th
            n = min(tw, w - x0) * bpp
            for y in range(min(th, h - y0)):
                s = o + y * tw * bpp
                d = ((y0 + y) * w + x0) * bpp
                out[d:d + n] = b[s:s + n]
    else:
        rows, n = tags.get(278, (h,))[0], w * bpp
        for k, o in enumerate(tags[273]):
            for y in range(k * rows, min((k + 1) * rows, h)):
                s = o + (y - k * rows) * n
                out[y * n:(y + 1) * n] = b[s:s + n]
    return w, h, bpp, out


def png(path, w, h, ch, data, up=True):
    n = w * ch
    zero = bytes(n)
    raw = bytearray()
    for y in range(h):
        row = data[y * n:(y + 1) * n]
        if up:
            prev = data[(y - 1) * n:y * n] if y else zero
            raw.append(2)
            raw += bytes((a - b) & 255 for a, b in zip(row, prev))
        else:
            raw.append(0)
            raw += row
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, {1: 0, 3: 2}[ch], 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def heights(src, out, name, box, water=None):
    w, h, bpp, px = tiff(src)
    v = array.array("f", bytes(px))
    if name == "horizon":
        kx, ky = 111320.0 * math.cos(math.radians((box[1] + box[3]) / 2)) * (box[2] - box[0]) / w, 110540.0 * (box[3] - box[1]) / h
        for y in range(h):
            for x in range(w):
                v[y * w + x] = max(v[y * w + x], 0.0) - (((x - w / 2) * kx) ** 2 + ((y - h / 2) * ky) ** 2) / 14.8e6   # (light bends a little round it)
    if water is not None:
        water.cut(v, w, h, box)
    good = [x for x in v if -900 < x < 9000]
    base = math.floor(min(good))
    STEP = max(0.04, math.ceil((max(good) - base) / 650.0) / 100.0)
    rgb = bytearray(w * h * 3)
    for i, x in enumerate(v):
        k = min(max(int((x - base) / STEP + 0.5), 0), 65535)
        rgb[i * 3] = k >> 8
        rgb[i * 3 + 1] = k & 255
    png(f"{out}/{name}.dem", w, h, 3, rgb)
    if name == "near":
        normals(v, w, h, box, out)
    json.dump({"west": box[0], "south": box[1], "east": box[2], "north": box[3], "w": w, "h": h, "base": base, "step": STEP},
        open(f"{out}/{name}.json", "w"))
    print(name, w, h, "heights", round(min(good)), "to", round(max(good)), "m")


def normals(v, w, h, box, out):
    dx = (box[2] - box[0]) * 111320.0 * math.cos(math.radians((box[1] + box[3]) / 2)) / w * 2
    dz = (box[3] - box[1]) * 110540.0 / h * 2
    px = bytearray(b"\x80\xff\x80" * (w * h))
    for y in range(1, h - 1):
        r = y * w
        for x in range(1, w - 1):
            i = r + x
            gx, gz = (v[i - 1] - v[i + 1]) / dx, (v[i - w] - v[i + w]) / dz
            k = 127.0 / math.sqrt(gx * gx + gz * gz + 1.0)
            px[i * 3:i * 3 + 3] = bytes((int(128 + gx * k), int(128 + k), int(128 + gz * k)))
    jpeg(px, w, h, out, "near", "nrm", out + "/tmp")


def jpeg(rgb, w, h, out, name, ext, tmp):
    png(f"{tmp}.png", w, h, 3, rgb, False)
    subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "82", f"{tmp}.png", "--out", f"{tmp}.jpg"],
        check=True, stdout=subprocess.DEVNULL)
    os.replace(f"{tmp}.jpg", f"{out}/{name}.{ext}")
    os.remove(f"{tmp}.png")


def onto_ledge(pts, ground, kx, ky):
    """The mapped line lies a few metres off the path the lidar shows. Every 2 m, slide it
    sideways to where the ground is level across, changing height and offset gently (Viterbi)."""
    la0, lo0 = pts[0][0], pts[0][1]
    xy = [((p[1] - lo0) * kx, (p[0] - la0) * ky) for p in pts]
    line, left = [xy[0]], 0.0
    for a, b in zip(xy, xy[1:]):
        d = math.dist(a, b)
        t = 2.0 - left
        while t <= d:
            line.append((a[0] + (b[0] - a[0]) * t / d, a[1] + (b[1] - a[1]) * t / d))
            t += 2.0
        left = (left + d) % 2.0
    g = lambda x, y: ground(la0 + y / ky, lo0 + x / kx)
    offs = [o * 0.75 for o in range(-11, 12)]
    grid, cost, back = [], [], []
    for i, p in enumerate(line):
        a, b = line[max(i - 2, 0)], line[min(i + 2, len(line) - 1)]
        d = math.dist(a, b) or 1.0
        nx, ny = -(b[1] - a[1]) / d, (b[0] - a[0]) / d
        row, own = [], []
        for o in offs:
            x, y = p[0] + nx * o, p[1] + ny * o
            h = g(x, y)
            tilt = max(abs(g(x + nx * s, y + ny * s) - h) for s in (-2.0, 2.0)) / 2.0
            row.append((x, y, h))
            own.append(min(tilt, 3.0) ** 2 * 2.0 + (o / 5.0) ** 2)
        if i:
            now, frm = [], []
            for k, q in enumerate(row):
                best = min((cost[-1][j] + ((k - j) * 0.9) ** 2 + ((q[2] - grid[-1][j][2]) / 2.0 / 0.35) ** 2, j)
                    for j in range(max(k - 2, 0), min(k + 3, len(offs))))
                now.append(best[0] + own[k])
                frm.append(best[1])
            cost.append(now)
            back.append(frm)
        else:
            cost.append(own)
        grid.append(row)
    k = min(range(len(offs)), key=lambda j: cost[-1][j])
    out, moved = [], 0.0
    for i in range(len(line) - 1, -1, -1):
        out.append(grid[i][k])
        moved += abs(offs[k])
        if i:
            k = back[i - 1][k]
    out.reverse()
    print("moved the line %.1f m on average onto the ledge" % (moved / len(line)))
    hs = [q[2] for q in out]
    return [(la0 + q[1] / ky, lo0 + q[0] / kx, sum(hs[max(i - 4, 0):i + 5]) / len(hs[max(i - 4, 0):i + 5])) for i, q in enumerate(out)]


def woods_and_snow(r, g, b, green, w, h):
    """From the picture: conifers are the dark green, snow the white (each softened over 3 x 3)."""
    woods, snow = bytearray(w * h), bytearray(w * h)
    for i in range(w * h):
        if green[i] > 34 and r[i] + g[i] + b[i] < 250:
            woods[i] = 255
        else:
            low = min(r[i], g[i], b[i])
            if low > 178:
                snow[i] = min((low - 178) * 7, 255)
    def soft(m):
        for step in (1, w):
            a = bytes(step) + m[:-step]
            c = m[step:] + bytes(step)
            m = bytearray((x + 2 * y + z) >> 2 for x, y, z in zip(a, m, c))
        return m
    return soft(woods), soft(snow)


class Streams:
    """Mapped creeks near the route, slid sideways into the gully the lidar shows, flowing only
    downhill. cut() lowers their beds into the ground; save() writes streams.json."""
    REACH, STEP, SIDE = 600.0, 2.0, 9

    def __init__(self, path, box, pts):
        if not os.path.exists(path):
            q = "[out:json][timeout:60];(way[waterway~'^(stream|river)$'](%f,%f,%f,%f);way[bridge][highway](%f,%f,%f,%f););out body geom;" % ((box[1], box[0], box[3], box[2]) * 2)
            subprocess.run(["curl", "-sfL", "-m", "90", "-A", UA, "--data-urlencode", "data=" + q, "https://overpass-api.de/api/interpreter", "-o", path], check=True)
        self.ways = json.load(open(path))["elements"]
        self.la0, self.lo0 = (box[1] + box[3]) / 2, (box[0] + box[2]) / 2
        self.kx, self.ky = 111320.0 * math.cos(math.radians(self.la0)), 110540.0
        self.near = set()
        for a, o in pts[::10]:
            x, y = self.xy(a, o)
            self.near.add((int(x // 100), int(y // 100)))
        self.lines = []      # [width, [(x, y, water level)]]

    def xy(self, la, lo):
        return (lo - self.lo0) * self.kx, (la - self.la0) * self.ky

    def ll(self, x, y):
        return round(self.la0 + y / self.ky, 6), round(self.lo0 + x / self.kx, 6)

    def close(self, p):
        k = int(self.REACH // 100)
        cx, cy = int(p[0] // 100), int(p[1] // 100)
        return any((cx + i, cy + j) in self.near for i in range(-k, k + 1) for j in range(-k, k + 1) if i * i + j * j <= k * k)

    def cut(self, v, w, h, box):
        dx, dy = (box[2] - box[0]) * self.kx / w, (box[3] - box[1]) * self.ky / h
        x0, y1 = self.xy(box[3], box[0])
        def ground(x, y):
            fx, fy = min(max((x - x0) / dx - 0.5, 0.0), w - 1.01), min(max((y1 - y) / dy - 0.5, 0.0), h - 1.01)
            i, j = int(fx), int(fy)
            fx, fy, k = fx - i, fy - j, j * w + i
            return (v[k] * (1 - fx) + v[k + 1] * fx) * (1 - fy) + (v[k + w] * (1 - fx) + v[k + w + 1] * fx) * fy
        def rank(e):
            n = e["tags"].get("name", "")
            return 3.4 if e["tags"]["waterway"] == "river" or "River" in n else (2.4 if n else 1.3)
        ways = [e for e in self.ways if e["type"] == "way" and e["tags"].get("waterway") in ("stream", "river")
            and float(e["tags"].get("width", 0)) < 20 and "tunnel" not in e["tags"]]
        for e in sorted(ways, key=lambda e: (-rank(e), e["id"])):
            pts = [self.xy(q["lat"], q["lon"]) for q in e["geometry"]]
            run = []
            for a, b in zip(pts, pts[1:]):
                n = max(int(math.dist(a, b) / self.STEP), 1)
                run += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n)]
            run.append(pts[-1])
            part = []
            for q in run + [None]:
                if q is not None and self.close(q):
                    part.append(q)
                elif part:
                    if len(part) > 8:
                        self.lay(part, rank(e), ground, q is None)
                    part = []
        old = array.array("f", v)
        best = {}
        for width, line in self.lines:
            for i in range(len(line) - 1):
                a, b = line[i], line[i + 1]
                hw = self.half(width, line, i)
                R = hw + 3.4
                L2 = (b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2 or 1e-6
                for py in range(max(int((y1 - max(a[1], b[1]) - R) / dy), 0), min(int((y1 - min(a[1], b[1]) + R) / dy) + 1, h)):
                    for px in range(max(int((min(a[0], b[0]) - R - x0) / dx), 0), min(int((max(a[0], b[0]) + R - x0) / dx) + 1, w)):
                        x, y = x0 + (px + 0.5) * dx, y1 - (py + 0.5) * dy
                        t = min(max(((x - a[0]) * (b[0] - a[0]) + (y - a[1]) * (b[1] - a[1])) / L2, 0.0), 1.0)
                        d = math.hypot(x - a[0] - (b[0] - a[0]) * t, y - a[1] - (b[1] - a[1]) * t) - hw
                        k = py * w + px
                        if d < 3.4 and (k not in best or d < best[k][0]):
                            best[k] = (d, a[2] + (b[2] - a[2]) * t)
        self.wet = {}
        for k, (d, level) in best.items():
            if d < 0.5:
                v[k] = level - 0.3
            else:
                s = min(max((d - 0.5) / 2.9, 0.0), 1.0)
                s = s * s * (3 - 2 * s)
                bank = min(max(old[k], level + 0.12), level + 0.2 + (d - 0.5) * 1.6)
                v[k] = bank + (old[k] - bank) * s
            self.wet[k] = d
        print("creeks:", len(self.lines), "lines,", sum(len(q) for _, q in self.lines) * 2, "m")

    @staticmethod
    def half(width, line, i):
        """Half the water's width: a thread at the spring, spread out where it falls."""
        a, b = line[max(i - 1, 0)], line[min(i + 2, len(line) - 1)]
        fall = (a[2] - b[2]) / max(math.dist(a[:2], b[:2]), 0.5)
        return width * 0.5 * (0.55 + 0.45 * min(i / 150.0, 1.0)) * (1.0 + 1.9 * min(max((fall - 0.45) / 0.8, 0.0), 1.0))

    def lay(self, line, width, ground, whole):
        S = self.SIDE
        rows, cost, back = [], [], []
        for i, p in enumerate(line):
            a, b = line[max(i - 3, 0)], line[min(i + 3, len(line) - 1)]
            d = math.dist(a, b) or 1.0
            nx, ny = -(b[1] - a[1]) / d, (b[0] - a[0]) / d
            row = [(p[0] + nx * o, p[1] + ny * o) for o in range(-S, S + 1)]
            hs = [ground(*q) for q in row]
            low = min(hs)
            own = [(q - low) * 1.2 + (o / S) ** 2 * 0.6 for q, o in zip(hs, range(-S, S + 1))]
            if i:
                now, frm = [], []
                for k in range(2 * S + 1):
                    c = min((cost[-1][j] + abs(k - j) * 0.5, j) for j in range(max(k - 1, 0), min(k + 2, 2 * S + 1)))
                    now.append(c[0] + own[k])
                    frm.append(c[1])
                cost.append(now)
                back.append(frm)
            else:
                cost.append(own)
            rows.append(row)
        k = min(range(2 * S + 1), key=lambda j: cost[-1][j])
        out = []
        for i in range(len(line) - 1, -1, -1):
            out.append(rows[i][k])
            if i:
                k = back[i - 1][k]
        out.reverse()
        for _ in range(2):
            out = [out[0]] + [((a[0] + 2 * b[0] + c[0]) / 4, (a[1] + 2 * b[1] + c[1]) / 4) for a, b, c in zip(out, out[1:], out[2:])] + [out[-1]]
        # Its mouth runs on into the creek it joins.
        ends = [(math.dist(q[:2], out[-1]), q) for w, other in self.lines for q in other] if whole else []
        if ends and min(ends)[0] < 25.0:
            q = min(ends)[1]
            n = max(int(math.dist(q[:2], out[-1]) / 2.0), 1)
            e = out[-1]
            out += [(e[0] + (q[0] - e[0]) * i / n, e[1] + (q[1] - e[1]) * i / n) for i in range(1, n + 1)]
        level, res = 1e9, []
        for q in out:
            g = ground(*q)
            level = max(min(level, g), g - 7.0)
            res.append((q[0], q[1], level))
        self.lines.append((width, res))

    def bare(self, green):
        """No meadow in the water or on its stones."""
        for k, d in self.wet.items():
            if d < 1.6:
                green[k] = int(green[k] * min(max((d - 0.5) / 1.1, 0.0), 1.0))

    def save(self, out):
        gpx = [self.xy(float(a), float(o)) for a, o in re.findall(r'<trkpt lat="([-\d.]+)" lon="([-\d.]+)"', open(f"{out}/route.gpx").read())]
        grid = {}
        for width, line in self.lines:
            for i in range(len(line) - 1):
                grid.setdefault((int(line[i][0] // 10), int(line[i][1] // 10)), []).append((line, i, width))
        decks = [[self.xy(q["lat"], q["lon"]) for q in e["geometry"]] for e in self.ways if e["type"] == "way" and "bridge" in e["tags"]]
        found = []
        for a, b in zip(gpx, gpx[1:]):
            r = (b[0] - a[0], b[1] - a[1])
            for i in (-1, 0, 1):
                for j in (-1, 0, 1):
                    for line, n, width in grid.get((int(a[0] // 10) + i, int(a[1] // 10) + j), ()):
                        c, d = line[n], line[n + 1]
                        s = (d[0] - c[0], d[1] - c[1])
                        q = r[0] * s[1] - r[1] * s[0]
                        if abs(q) < 1e-9:
                            continue
                        u = ((c[0] - a[0]) * s[1] - (c[1] - a[1]) * s[0]) / q
                        t = ((c[0] - a[0]) * r[1] - (c[1] - a[1]) * r[0]) / q
                        if 0 <= u < 1 and 0 <= t < 1:
                            at = (a[0] + r[0] * u, a[1] + r[1] * u)
                            if all(math.dist(at, f[0]) > 8.0 for f in found):
                                deck = [math.dist(g[0], g[-1]) for g in decks if min(math.dist(at, g[0]), math.dist(at, g[-1])) < 16.0]
                                slant = min(math.hypot(*r) * math.hypot(*s) / abs(q), 1.8)
                                found.append((at, max(max(deck, default=0.0) / 2, self.half(width, line, n) * slant + 3.0, 4.0), c[2], bool(deck)))
        json.dump({"streams": [{"p": [c for i, q in enumerate(line) for c in (*self.ll(*q[:2]), round(q[2] - 0.12, 2), round(self.half(width, line, i), 2))]} for width, line in self.lines],
            "crossings": [{"at": self.ll(*at), "half": round(half, 1), "level": round(level, 2), "rails": rails} for at, half, level, rails in found]},
            open(f"{out}/streams.json", "w"), separators=(",", ":"))
        print("crossings:", [(round(q[1], 1), q[3]) for q in found])


def there_and_back(gpx, src, box, out, name):
    """The route out, a drop-shaped loop to turn, the same way back and a loop at the start."""
    text = open(gpx).read()
    pts = [(float(a), float(o), float(e)) for a, o, e in re.findall(r'<trkpt lat="([-\d.]+)" lon="([-\d.]+)"[^>]*>\s*<ele>([-\d.]+)', text)]
    w, h, bpp, px = tiff(src)
    v = array.array("f", bytes(px))
    kx, ky = 111320.0 * math.cos(math.radians((box[1] + box[3]) / 2)), 110540.0
    def ground(la, lo):
        x = min(max(int((lo - box[0]) / (box[2] - box[0]) * w), 0), w - 1)
        y = min(max(int((box[3] - la) / (box[3] - box[1]) * h), 0), h - 1)
        return v[y * w + x]
    legs = [[(float(a), float(o), 0.0) for a, o in re.findall(r'<trkpt lat="([-\d.]+)" lon="([-\d.]+)"', seg)] for seg in text.split("<trkseg>")[1:]]
    if len(legs) == 1:
        pts = onto_ledge(pts, ground, kx, ky)
    def loop(at, before):
        head = math.atan2((at[0] - before[0]) * ky, (at[1] - before[1]) * kx)
        best = None
        for turn, L in [(t, l) for t in range(-180, 180, 10) for l in (22.0, 17.0, 13.0)]:   # where the ground is most level
            a, ring = head + math.radians(turn), []
            for i in range(1, 24):
                t = math.pi / 4 - math.pi / 2 * i / 24
                r = L * math.sqrt(max(math.cos(2 * t), 0.0))
                la, lo = at[0] + r * math.sin(a + t) / ky, at[1] + r * math.cos(a + t) / kx
                ring.append((la, lo, ground(la, lo)))
            rough = max(abs(q[2] - ground(*at[:2])) for q in ring) + abs(turn) * 0.008 + (22.0 - L) * 0.15
            if best is None or rough < best[0]:
                best = (rough, ring, turn, L)
        print("turning loop: ground within %.1f m, turned %d, %.0f m long" % (best[0], best[2], best[3]))
        return best[1]
    if len(legs) == 1:
        all_ = pts + loop(pts[-1], pts[-4]) + pts[::-1] + loop(pts[0], pts[3]) + [pts[0]]
    else:
        up, spur, home = [onto_ledge(q, ground, kx, ky) for q in legs]
        far = lambda p, q: math.hypot((p[0] - q[0]) * ky, (p[1] - q[1]) * kx)
        def meet(leg, at, end):      # ease a leg's end over 40 m onto the point it starts from or leads to
            i0 = 0 if end == 0 else len(leg) - 1
            da, do = at[0] - leg[i0][0], at[1] - leg[i0][1]
            for i in range(len(leg)):
                k = max(1.0 - abs(i - i0) / 20.0, 0.0)
                k = k * k * (3.0 - 2.0 * k)
                if k > 0.0:
                    la, lo = leg[i][0] + da * k, leg[i][1] + do * k
                    leg[i] = (la, lo, ground(la, lo))
        meet(spur, up[-1], 0)
        j = min(range(len(spur)), key=lambda i: far(spur[i], home[0]))
        meet(home, spur[j], 0)
        meet(home, up[0], -1)
        print("legs %s m, home leaves the spur %d m up it" % ([len(q) * 2 for q in (up, spur, home)], j * 2))
        all_ = up + spur[1:] + loop(spur[-1], spur[-4]) + spur[:j - 1:-1] + home[1:]
    rows = "\n".join('<trkpt lat="%.7f" lon="%.7f"><ele>%.1f</ele></trkpt>' % q for q in all_)
    open(f"{out}/route.gpx", "w").write(f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- Path (c) OpenStreetMap contributors, ODbL. Heights: USGS 3DEP. -->
<gpx version="1.1" creator="Groove" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>{name}</name><trkseg>
{rows}
</trkseg></trk></gpx>
""")


def colour(src, out, name, tmp):
    w, h, bpp, px = tiff(src)
    rgb = bytearray(w * h * 3)
    for c in range(3):
        rgb[c::3] = px[c::bpp]
    jpeg(rgb, w, h, out, name, "air", f"{tmp}/{name}")
    return w, h, bpp, px


def main():
    name, gpx, tmp = sys.argv[1:4]
    out = f"assets/routes/{name}"
    os.makedirs(out, exist_ok=True)
    os.makedirs(tmp, exist_ok=True)
    pts = [(float(a), float(o)) for a, o in re.findall(r'<trkpt lat="([-\d.]+)" lon="([-\d.]+)"', open(gpx).read())]
    la, lo = [p[0] for p in pts], [p[1] for p in pts]
    def frame(reach, res):
        dy = reach / 110540.0
        kx = 111320.0 * math.cos(math.radians((min(la) + max(la)) / 2))
        b = (min(lo) - reach / kx, min(la) - dy, max(lo) + reach / kx, max(la) + dy)
        return b, round((b[2] - b[0]) * kx / res), round((b[3] - b[1]) * 110540.0 / res)
    nb, nw, nh = frame(*NEAR)
    fb, fw, fh = frame(*FAR)
    path = f"{out}/info.json"
    info = json.load(open(path)) if os.path.exists(path) else {}
    k = int(info.get("far_air", 2))
    wide = [frame(float(info["horizon"]), HORIZON)] if "horizon" in info else []
    with concurrent.futures.ThreadPoolExecutor() as pool:
        list(pool.map(lambda j: fetch(*j), [(DEM, b, bw, bh, "F32", f"{tmp}/horizon_dem.tif") for b, bw, bh in wide] + [
            (DEM, nb, nw, nh, "F32", f"{tmp}/near_dem.tif"), (DEM, fb, fw, fh, "F32", f"{tmp}/far_dem.tif"),
            (NAIP, nb, nw, nh, "U8", f"{tmp}/near_air.tif"), (NAIP, fb, fw * k, fh * k, "U8", f"{tmp}/far_air.tif")]))
    water = Streams(f"{tmp}/water.json", nb, pts) if info.get("streams") else None
    heights(f"{tmp}/near_dem.tif", out, "near", nb, water)
    heights(f"{tmp}/far_dem.tif", out, "far", fb)
    for b, _, _ in wide:
        heights(f"{tmp}/horizon_dem.tif", out, "horizon", b)
    colour(f"{tmp}/far_air.tif", out, "far", tmp)
    w, h, bpp, px = colour(f"{tmp}/near_air.tif", out, "near", tmp)
    r, ir = px[0::bpp], px[3::bpp]
    green = bytearray(min(max(int(255 * (b - a) / max(a + b, 1) * 1.6), 0), 255) for a, b in zip(r, ir))
    if water:
        water.bare(green)
    if info.get("biome") == "alpine":
        rgb = bytearray(w * h * 3)
        rgb[0::3] = green
        rgb[1::3], rgb[2::3] = woods_and_snow(px[0::bpp], px[1::bpp], px[2::bpp], green, w, h)
        jpeg(rgb, w, h, out, "plants", "dem", f"{tmp}/plants")
    else:
        png(f"{out}/plants.dem", w, h, 1, green)
    there_and_back(gpx, f"{tmp}/near_dem.tif", nb, out, name.replace("-", " ").title())
    if water:
        water.save(out)


if __name__ == "__main__":
    main()
