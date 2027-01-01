# Grows the men's hair onto his own head: no wigs, no scans.
# Run: blender --background --factory-startup --python tools/build_hair.py -- [atlas] [part ids…]
# Reads assets/character/mh/male/body.glb; writes male/hair_*.glb (locks), male/hair_*_fuzz.glb
# and textures/hair_strands.png, and lists the parts in parts.json. Then let Godot import,
# and run tools/render_char_thumbs.gd for the editor's pictures.
#
# Two things make a head of hair:
# - Fuzz: his scalp several times over, each layer a little further out along the hairs, a dot
#   per hair on each (mh_beard.gdshader, as his beard). It hides the skin under the locks, and
#   alone it is clipped hair: a buzz cut, a fade, a soft hairline.
# - Locks: thin ribbons with a picture of some twenty hairs, grown a step at a time the way the
#   style is combed, held off the head by the hair under them, and drawn together in clumps.
# Space as in build_kit.py: metres, Y up, he faces +Z, +X is his left.
import importlib.util, os, sys, json, fcntl
import numpy as np
_spec = importlib.util.spec_from_file_location("build_kit", os.path.join(os.path.dirname(os.path.abspath(__file__)), "build_kit.py"))
kit = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(kit)
smooth, MH = kit.smooth, kit.MH
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MID = np.array([0.0, 0.82, 0.05])          # the middle of the skull, level with the ears' tops
STRIPS = 16                                # pictures of hairs side by side in the atlas
DENSE, SPARSE, WISP, COIL = range(0, 6), range(6, 9), range(9, 12), range(12, 16)


def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)
def mix(a, b, t): return a + (b - a) * t


# ---- where hair grows ------------------------------------------------------------------------

LINE = np.array([(0, .872), (18, .874), (34, .876), (48, .868), (58, .853), (67, .833), (71, .812), (74, .792), (81, .790),
                 (84, .812), (88, .823), (104, .823), (112, .806), (122, .782), (140, .762), (160, .752), (180, .744)])


def around(p):
    """Degrees round the head from his nose, either side."""
    return np.degrees(np.arctan2(np.abs(p[:, 0]), p[:, 2] - MID[2]))


def above_line(p):
    """Height over his hairline (m)."""
    return p[:, 1] - np.interp(around(p), LINE[:, 0], LINE[:, 1])


def on_ear(p):
    return (np.abs(p[:, 0]) > 0.0735) & (p[:, 1] < 0.823) & (p[:, 2] > 0.004) & (p[:, 2] < 0.064)


def top(p, lo=0.45, hi=0.75):
    """1 on top of the head, 0 down its sides and back."""
    return smooth(lo, hi, unit(p - MID)[:, 1])


class Scalp:
    def __init__(self, body):
        self.body = body
        self.N = kit.Mesh(body.P, body.F).normals()
        head = body.limb(["head", "neck"]) > 0.9
        F = body.F[head[body.F].all(1)]; c = body.P[F].mean(1)
        out = unit(np.cross(body.P[F[:, 1]] - body.P[F[:, 0]], body.P[F[:, 2]] - body.P[F[:, 0]]))
        ok = (above_line(c) > -0.02) & ~on_ear(c) & ((out * unit(c - MID)).sum(1) > 0.2)
        self.F = F[ok]

    def under(self, pts):
        """The skin nearest each point: where, its smooth normal, how far out the point is."""
        b = self.body; C, _n, T = b.nearest(pts); f = b.F[T]
        w = 1.0 / np.maximum(np.linalg.norm(b.P[f] - C[:, None], axis=2), 1e-5)
        n = unit((self.N[f] * w[:, :, None]).sum(1)); d = pts - C
        return C, n, np.linalg.norm(d, axis=1) * np.sign((d * n).sum(1) + 1e-12)

    def roots(self, n, density, rng):
        """n places on the scalp, more where density (0..1) is higher, evenly apart."""
        P = self.body.P; A, B, C = (P[self.F[:, k]] for k in range(3))
        area = np.linalg.norm(np.cross(B - A, C - A), axis=1)
        t = rng.choice(len(self.F), n * 14, p=area / area.sum()); u, v = rng.random((2, len(t)))
        flip = u + v > 1; u[flip], v[flip] = 1 - u[flip], 1 - v[flip]
        q = A[t] + (B[t] - A[t]) * u[:, None] + (C[t] - A[t]) * v[:, None]
        q = q[rng.random(len(q)) < density(q)]
        # Keep each only if none kept yet stands too near (a coarse grid is enough).
        space = np.sqrt(area.sum() * 0.62 / n); kept, cells = [], {}
        for i, x in enumerate(q):
            k = tuple(np.floor(x / space).astype(int)); near = False
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for dz in (-1, 0, 1):
                        for o in cells.get((k[0] + dx, k[1] + dy, k[2] + dz), ()):
                            near = near or ((q[o] - x) ** 2).sum() < (space * 0.72) ** 2
            if not near: kept.append(i); cells.setdefault(k, []).append(i)
            if len(kept) >= n: break
        return q[kept]


# ---- fuzz ------------------------------------------------------------------------------------

def fuzz(scalp, pid, length, grow, flow, lean=0.7, step=0.0011, most=14):
    """Clipped hair. length(p): metres; grow(p): how thickly, 0..1; flow(p): the way it lies."""
    F = scalp.F; used, back = np.unique(F, return_inverse=True); P, N = scalp.body.P[used], scalp.N[used]; F = back.reshape(-1, 3)
    for _ in range(1):        # finer
        e = np.sort(np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), 1); E, k = np.unique(e, axis=0, return_inverse=True); k = k.reshape(3, -1) + len(P)
        P, N = np.concatenate([P, P[E].mean(1)]), unit(np.concatenate([N, N[E].mean(1)]))
        F = np.concatenate([np.stack(x, 1) for x in ((F[:, 0], k[0], k[2]), (F[:, 1], k[1], k[0]), (F[:, 2], k[2], k[1]), (k[0], k[1], k[2]))])
    g = np.clip(grow(P), 0, 1); L = length(P); F = F[g[F].max(1) > 0.02]; used, F = np.unique(F, return_inverse=True); F = F.reshape(-1, 3); P, N, g, L = P[used], N[used], g[used], L[used]
    t = flow(P); t = unit(t - N * (t * N).sum(1, keepdims=True))
    layers = int(np.clip(L.max() / step, 3, most)); V, NN, U, H, T = [], [], [], [], []
    d = unit(P - MID); r = np.arccos(np.clip(d[:, 1], -1, 1)) * 0.085; a = np.arctan2(d[:, 0], d[:, 2]); uv = np.stack([r * np.sin(a), r * np.cos(a)], 1)
    for k in range(layers):
        h = k / (layers - 1.0)
        V.append(P + N * (0.0004 + L * h * (1 - 0.35 * lean * h))[:, None] + t * (L * lean * h ** 1.5)[:, None]); NN.append(unit(N + t * 0.25 * h)); U.append(uv); H.append(np.stack([g, np.full(len(P), 1 - h)], 1))
        T.append(F + k * len(P))
    m = kit.Mesh(np.concatenate(V), np.concatenate(T)); m.N = np.concatenate(NN); m.UV = np.concatenate(U)[m.F]; m.hard = np.concatenate(H)
    write(scalp, pid + "_fuzz", m)


def write(scalp, part, m):
    m.W = np.zeros((len(m.P), len(scalp.body.joints))); m.W[:, scalp.body.joints.index("head")] = 1.0
    kit.write_glb(scalp.body, part, m)


# ---- locks -----------------------------------------------------------------------------------

def locks(scalp, rng, n, grow, flow, length, lift, thick, width=0.0085, steps=7, strips=DENSE, clump=(90, 0.5),
          stray=0.25, fall=0.0, wave=(0.0, 1.0), cling=0.6, tip=0.55, over=None):
    """Ribbons of hair. grow(p): where, 0..1; flow(p): the way it is combed there; length(p): metres;
    lift: (how steeply it leaves the skin, how steeply it ends), radians; thick(p): how deep the hair lies
    there, which each lies at some height in; clump: (how many, how tightly); wave: (metres, turns)."""
    R = scalp.roots(n, grow, rng); n = len(R); _c, N0, _d = scalp.under(R)
    L = length(R) * rng.uniform(0.78, 1.08, n); high = rng.random(n) ** 0.8; T = thick(R); turn = rng.normal(0, stray, n); ph = rng.random(n) * 6.28
    pos = R + N0 * 0.0004; path, norm = [pos], [N0]
    for k in range(1, steps + 1):
        s = k / steps; c, nq, d = scalp.under(pos); t = flow(pos); t = unit(t - nq * (t * nq).sum(1, keepdims=True))
        a = turn * (0.4 + s); t = t * np.cos(a)[:, None] + np.cross(nq, t) * np.sin(a)[:, None]
        e = mix(lift[0], lift[1], s ** 0.7) * (0.7 + 0.6 * high)
        go = t * np.cos(e)[:, None] + nq * np.sin(e)[:, None] + np.array([0, -1.0, 0]) * fall * s
        pos = pos + unit(go) * (L / steps)[:, None]
        if wave[0]: pos = pos + np.cross(nq, t) * (wave[0] * s * np.cos(s * wave[1] * 6.28 + ph))[:, None]
        path.append(pos); norm.append(nq)
    X = np.stack(path, 1)
    # Each is drawn toward the middle one of its clump, more toward the tip.
    if clump[1] > 0:
        G = rng.choice(n, min(clump[0], n), replace=False); near = ((R[:, None] - R[G][None]) ** 2).sum(2).argmin(1); g = G[near]
        s = (np.arange(steps + 1) / steps)[None, :, None] ** 1.3
        X = X + (X[g] + (R - R[g])[:, None] * 0.35 - X) * s * clump[1] * rng.uniform(0.6, 1.0, n)[:, None, None]
    # Held off the head by what lies under it, and no further than the hair is deep.
    flat = X.reshape(-1, 3); s = np.tile(np.arange(steps + 1) / steps, n); hi, th = np.repeat(high, steps + 1), np.repeat(T, steps + 1)
    for _ in range(2):
        c, nq, d = scalp.under(flat); want = 0.0006 + th * (0.12 + 0.88 * hi) * smooth(0.0, 0.3, s) * mix(1.0, tip, s ** 2)
        if over is not None: want = over(flat, want)
        far = np.maximum(d, want); far = far - np.maximum(far - want * 1.25 - 0.002, 0) * cling
        flat = c + unit(np.where((d > 0.0005)[:, None], flat - c, nq)) * far[:, None]
    X = flat.reshape(n, steps + 1, 3); _c, nq, d = scalp.under(flat); nq = nq.reshape(X.shape); d = d.reshape(n, steps + 1)
    X[:, 1:-1] = X[:, 1:-1] * 0.5 + (X[:, :-2] + X[:, 2:]) * 0.25
    return ribbons(X, nq, np.clip(d / np.maximum(T, 0.003)[:, None], 0, 1), width * rng.uniform(0.7, 1.25, n), rng.choice(list(strips), n), rng)


def ribbons(X, nq, deep, width, strip, rng, roll=0.35, taper=0.45):
    """Flat strips along the paths X (n, k, 3), lying on the surface whose normals are nq."""
    n, k = X.shape[:2]; go = np.empty_like(X); go[:, 1:-1] = X[:, 2:] - X[:, :-2]; go[:, 0] = X[:, 1] - X[:, 0]; go[:, -1] = X[:, -1] - X[:, -2]; go = unit(go)
    side = unit(np.cross(go, nq)); up = np.cross(side, go); a = rng.normal(0, roll, n)[:, None, None]; side, up = side * np.cos(a) + up * np.sin(a), up * np.cos(a) - side * np.sin(a)
    s = np.linspace(0, 1, k)[None, :, None]; w = width[:, None, None] * 0.5 * (1 - taper * s ** 2) * (0.75 + 0.25 * np.minimum(s * 6, 1))
    V = np.stack([X - side * w, X + side * w], 2); N = np.stack([unit(nq * 0.7 + up * 0.45 - side * 0.45), unit(nq * 0.7 + up * 0.45 + side * 0.45)], 2)
    flip = rng.random(n) < 0.5; u0 = (strip + np.where(flip, 0.97, 0.03)) / STRIPS; u1 = (strip + np.where(flip, 0.03, 0.97)) / STRIPS; v = np.broadcast_to(np.linspace(0.005, 0.995, k), (n, k))
    U = np.stack([np.stack([np.repeat(u0[:, None], k, 1), v], 2), np.stack([np.repeat(u1[:, None], k, 1), v], 2)], 2)
    H = np.stack([np.stack([np.repeat(rng.random(n)[:, None], k, 1), deep], 2)] * 2, 2)
    order = np.argsort(np.linalg.norm(X - MID, axis=2).mean(1)); V, N, U, H = V[order], N[order], U[order], H[order]       # the inner ones first: the thin edges blend over them
    i = (np.arange(n)[:, None] * k * 2 + np.arange(k - 1)[None] * 2).reshape(-1); F = np.concatenate([np.stack([i, i + 1, i + 3], 1), np.stack([i, i + 3, i + 2], 1)], 1).reshape(-1, 3)
    return V.reshape(-1, 3), N.reshape(-1, 3), U.reshape(-1, 2), H.reshape(-1, 2), F


def write_locks(scalp, pid, sets):
    V, N, U, H, F, at = [], [], [], [], [], 0
    for v, nn, u, h, f in sets: V.append(v); N.append(nn); U.append(u); H.append(h); F.append(f + at); at += len(v)
    m = kit.Mesh(np.concatenate(V), np.concatenate(F)); m.N = np.concatenate(N); m.UV = np.concatenate(U)[m.F]; m.hard = np.concatenate(H); write(scalp, pid, m)


# ---- combing ---------------------------------------------------------------------------------

WHORL = np.array([0.012, 0.91, -0.005])

def outward(p): return unit(p - WHORL)                                  # from the crown: forward in front, down at the sides and back
def const(v): return lambda p: np.tile(np.array(v, float), (len(p), 1))
def const1(x): return lambda p: np.full(len(p), float(x))
def blend(f, g, w): return lambda p: unit(f(p) * (1 - w(p))[:, None] + g(p) * w(p)[:, None])
def down_sides(p): return unit(np.stack([p[:, 0] * 0, -np.ones(len(p)), np.where(p[:, 2] > 0.05, -0.15, -0.35)], 1))


def hairline(soft=0.007, inset=0.0, rough=0.003):
    def f(p):
        nape = smooth(125, 145, around(p))                     # thins out down the neck, lowest in the middle
        wob = (kit.noise(p, 0.006, 3) - 0.5) * 2 * rough * (1 + nape) - nape * 0.05 * np.maximum(np.abs(p[:, 0]) - .012, 0) / .05 * .3
        edge = soft * (1 + 1.6 * nape); return smooth(-edge * 0.5, edge * 0.5, above_line(p) - inset + wob) * ~on_ear(p)
    return f


# ---- the styles ------------------------------------------------------------------------------

def sides_up(p, lo, hi):
    """0 by the ears and nape, 1 from hi upward: how far up the sides a clipper went."""
    return smooth(lo, hi, p[:, 1] + 0.10 * np.maximum(0.02 - p[:, 2], 0))


def inner(soft=0.01, inset=0.003):
    """Where locks start: the hairline without the sideburns, which are fuzz."""
    f = hairline(soft, inset)
    return lambda p: f(p) * (1 - smooth(66, 70, around(p)) * smooth(92, 88, around(p)) * smooth(.832, .824, p[:, 1]))


def short(s, pid, rng):
    flow = blend(outward, const((0.35, -0.1, 1)), lambda p: top(p) * smooth(0.0, 0.06, p[:, 2]))
    fuzz(s, pid, lambda p: mix(0.005, 0.011, sides_up(p, .79, .85)), hairline(), flow)
    write_locks(s, pid, [
        locks(s, rng, 950, inner(), flow, lambda p: mix(0.016, 0.034, top(p, .2, .7)), (0.45, 0.0), lambda p: mix(0.006, 0.016, top(p, .2, .7)), 0.008, 5, clump=(190, .4)),
        locks(s, rng, 700, lambda p: top(p, .35, .6) * inner()(p), flow, const1(0.045), (0.8, 0.1), const1(0.021), 0.0085, 6, clump=(80, .6), stray=.35),
        locks(s, rng, 70, lambda p: top(p, .3, .6) * (p[:, 2] < .09), flow, const1(0.04), (0.9, 0.4), const1(0.025), 0.007, 6, WISP, clump=(40, .2), stray=.5, cling=.2)])


def spiky(s, pid, rng):
    flow = blend(outward, const((0.1, 0.4, 1)), lambda p: top(p) * smooth(0.0, 0.06, p[:, 2]))
    fuzz(s, pid, lambda p: mix(0.005, 0.012, sides_up(p, .79, .85)), hairline(), flow)
    write_locks(s, pid, [
        locks(s, rng, 850, lambda p: inner()(p) * (1 - .7 * top(p)), flow, const1(0.016), (0.5, 0.15), const1(0.008), 0.0075, 5, clump=(190, .5)),
        locks(s, rng, 1300, lambda p: top(p, .3, .6) * inner()(p), flow, lambda p: mix(.026, .044, top(p)), (1.3, 1.0), lambda p: mix(.014, .038, top(p, .3, .8)), 0.0065, 5, clump=(52, 1.25), stray=.12, cling=.1, tip=1.0)])


PART = 0.030       # his parting, left of the middle
def side_part(s, pid, rng):
    def flow(p):
        over = unit(np.stack([-np.ones(len(p)), 0 * p[:, 0], mix(-0.75, -0.25, smooth(.12, .02, p[:, 2]))], 1)); down = unit(np.stack([np.sign(p[:, 0]) * .2, -np.ones(len(p)), np.full(len(p), -.45)], 1))
        w = top(p, .35, .7) * smooth(PART + .003, PART - .003, p[:, 0]) * smooth(-.045, -.01, p[:, 2]); return unit(over * w[:, None] + down * (1 - w[:, None]))
    parted = lambda p: 1 - .97 * (np.abs(p[:, 0] - PART) < .0013) * (p[:, 2] > 0.01) * (top(p) > .2)
    fuzz(s, pid, lambda p: mix(0.004, 0.010, sides_up(p, .79, .85)) * (.35 + .65 * (np.abs(p[:, 0] - PART) > .004)), lambda p: hairline()(p) * parted(p), flow)
    away = lambda p: inner()(p) * (np.abs(p[:, 0] - PART) > .002)
    write_locks(s, pid, [
        locks(s, rng, 1000, away, flow, lambda p: mix(0.022, 0.060, top(p, .3, .7)), (0.45, 0.0), lambda p: mix(0.006, 0.015, top(p, .2, .7)), 0.0085, 7, clump=(130, .45), stray=.12),
        locks(s, rng, 800, lambda p: away(p) * top(p, .35, .6), flow, const1(0.080), (1.0, 0.0), lambda p: mix(.014, .027, smooth(.04, .11, p[:, 2]) * (p[:, 0] < PART)), 0.0095, 9, clump=(60, .55), stray=.12),
        locks(s, rng, 40, lambda p: away(p) * top(p, .4, .6) * (p[:, 2] < .1), flow, const1(0.07), (.9, .1), const1(.027), .007, 8, WISP, clump=(20, .2), stray=.35)])


def crop(s, pid, rng):
    flow = blend(outward, const((0.12, -0.25, 1)), lambda p: top(p, .3, .6) * smooth(-.03, 0.03, p[:, 2]))
    fuzz(s, pid, lambda p: mix(0.0018, 0.010, sides_up(p, .79, .862)), lambda p: hairline()(p) * mix(.35, 1, sides_up(p, .775, .825)), flow)
    write_locks(s, pid, [
        locks(s, rng, 1500, lambda p: inner()(p) * smooth(.848, .868, p[:, 1]), flow, const1(0.026), (0.7, 0.05), lambda p: mix(.007, .014, top(p)), 0.0075, 5, clump=(170, .6), stray=.3, tip=.8),
        locks(s, rng, 260, lambda p: inner()(p) * smooth(.095, .11, p[:, 2]), flow, const1(0.030), (0.7, 0.0), const1(.012), 0.0075, 5, clump=(40, .5), stray=.15, tip=.7)])


def messy(s, pid, rng):
    def flow(p):
        b = blend(outward, const((0.5, -0.1, 1)), lambda q: top(q) * smooth(0.0, 0.06, q[:, 2]))(p); w = np.stack([kit.noise(p, .035, k) - .5 for k in (1, 2, 3)], 1)
        return unit(b + w * 1.7)
    fuzz(s, pid, const1(0.010), hairline(), flow)
    write_locks(s, pid, [
        locks(s, rng, 1100, inner(), flow, lambda p: mix(0.034, 0.055, top(p, .2, .7)), (0.6, 0.0), lambda p: mix(0.009, 0.018, top(p, .2, .7)), 0.0068, 7, clump=(200, .6), stray=.28, wave=(.0035, .7)),
        locks(s, rng, 1000, lambda p: top(p, .25, .55) * inner()(p), flow, const1(0.072), (1.0, -0.1), const1(0.030), 0.0066, 8, clump=(130, .7), stray=.36, wave=(.005, .75), cling=.4, tip=.7),
        locks(s, rng, 90, lambda p: top(p, .2, .6) * (p[:, 2] < .1), flow, const1(0.065), (1.1, .1), const1(.040), .007, 9, WISP, clump=(40, .2), stray=.8, wave=(.01, 1.1), cling=.2)])


def afro(s, pid, rng):
    flow = lambda p: unit(unit(p - MID) + (np.stack([kit.noise(p, .012, k) - .5 for k in (4, 5, 6)], 1)) * 3)
    deep = lambda p: mix(.020, .046, sides_up(p, .765, .86)) * mix(.3, 1, smooth(0, .035, above_line(p)))
    fuzz(s, pid, lambda p: deep(p) * .62, hairline(.008), flow, lean=.1, step=.004, most=9)
    write_locks(s, pid, [
        locks(s, rng, 1000, hairline(.01, .002), flow, lambda p: deep(p) * 1.0, (1.45, 1.1), deep, .015, 6, COIL, clump=(1, 0), stray=1.6, cling=.9, tip=1.0, wave=(.004, 1.5)),
        locks(s, rng, 1700, hairline(.01, .002), flow, lambda p: deep(p) * 1.25, (1.5, 0.5), lambda p: deep(p) * 1.08, .016, 7, COIL, clump=(1, 0), stray=3.0, cling=.9, tip=1.0, wave=(.007, 2))])


def buzz(s, pid, rng):
    fuzz(s, pid, const1(0.0042), lambda p: hairline(.009, 0, .002)(p) * .66, outward, lean=.4, step=.0005, most=8)
    return "fuzz"


def fade(s, pid, rng):
    flow = blend(outward, const((-.35, .3, -1)), lambda p: top(p, .3, .6) * smooth(-.05, 0.0, p[:, 2]))
    fuzz(s, pid, lambda p: mix(0.0008, 0.011, sides_up(p, .80, .868) ** 1.5), lambda p: hairline()(p) * mix(.16, 1, sides_up(p, .778, .858)), flow)
    up = lambda p: inner()(p) * smooth(.856, .872, p[:, 1])
    write_locks(s, pid, [
        locks(s, rng, 1200, up, flow, lambda p: mix(.022, .046, smooth(-.02, .09, p[:, 2])), (1.1, 0.1), lambda p: mix(.011, .027, smooth(-.02, .12, p[:, 2])), .008, 7, clump=(110, .65), stray=.25),
        locks(s, rng, 420, lambda p: up(p) * smooth(.03, .07, p[:, 2]), flow, const1(.055), (1.4, 0.2), lambda p: mix(.018, .036, smooth(.02, .12, p[:, 2])), .0085, 8, clump=(45, .75), stray=.3, cling=.4)])


def swept(s, pid, rng):
    def flow(p):
        back = np.stack([p[:, 0] * 1.5, mix(.02, -.55, smooth(.01, -.04, p[:, 2])), -np.ones(len(p))], 1); down = np.stack([p[:, 0] * -2, -np.ones(len(p)), np.full(len(p), -.12)], 1); w = smooth(-.005, -.045, p[:, 2])[:, None]
        return unit(unit(back) * (1 - w) + unit(down) * w)
    fuzz(s, pid, const1(0.007), hairline(), flow)
    long = lambda p: np.clip(.115 + (p[:, 2] + .05) * .55 + (p[:, 1] - .86) * .5, .05, .25)
    write_locks(s, pid, [
        locks(s, rng, 1300, inner(.01, .003), flow, lambda p: long(p) * .85, (0.15, 0.0), lambda p: mix(.005, .011, top(p, .2, .7)), .0075, 11, clump=(110, .5), stray=.06, fall=.12, tip=.8, wave=(.0025, 1.3)),
        locks(s, rng, 620, lambda p: inner(.004, .0005)(p) * smooth(.055, .075, p[:, 2]), flow, lambda p: long(p) * .7, (0.35, 0.0), const1(.009), .006, 9, clump=(200, .2), stray=.08, tip=.8),
        locks(s, rng, 950, lambda p: top(p, .2, .5) * inner()(p), flow, long, (0.42, 0.0), lambda p: mix(.008, .017, top(p, .2, .7)), .0075, 11, clump=(110, .4), stray=.08, fall=.12, tip=.8, wave=(.004, 1.2)),
        locks(s, rng, 50, lambda p: top(p, .1, .5) * inner()(p), flow, long, (0.5, 0.1), const1(.020), .006, 11, WISP, clump=(20, .2), stray=.2, fall=.2, wave=(.006, 1.4))])


TIE = np.array([0.0, .880, -.052])      # where a man bun is tied
def man_bun(s, pid, rng):
    flow = lambda p: unit(TIE - p)
    fuzz(s, pid, const1(0.004), hairline(), flow)
    reach = lambda p: np.linalg.norm(TIE - p, axis=1) * 1.16
    sets = [locks(s, rng, 1500, hairline(.008, .002), flow, lambda p: reach(p), (0.25, 0.0), lambda p: mix(.0045, .010, top(p, .1, .7)), .0095, 8, clump=(90, .35), stray=.03, tip=1.0),
            locks(s, rng, 60, hairline(.008, .002), flow, lambda p: reach(p) * .8, (0.5, 0.1), const1(.011), .006, 10, WISP, clump=(20, .1), stray=.15, tip=1.0, cling=.3)]
    # The knot: hair wound round and round a ball.
    out = unit(TIE - MID + np.array([0, .015, 0])); mid = TIE + out * .012; a1 = unit(np.cross(out, [1.0, 0, 0])); a2 = np.cross(out, a1); n, k = 420, 14
    tilt = rng.normal(0, .55, n); spin = rng.random(n) * 6.28; rad = .0265 + .006 * rng.random(n) ** .7; off = rng.uniform(-.8, .9, n); th = spin[:, None] + np.linspace(0, 1, k)[None] * rng.uniform(1.6, 2.8, n)[:, None]
    el = np.arcsin(np.clip(off, -1, 1))[:, None] + tilt[:, None] * np.sin(th); d = (a1 * np.cos(th)[..., None] + a2 * np.sin(th)[..., None]) * np.cos(el)[..., None] + out * np.sin(el)[..., None] * .85
    X = mid + d * (rad[:, None, None] * (1 + .06 * np.sin(th * 2 + spin[:, None] * 3))[..., None])
    sets.append(ribbons(X, unit(d), np.repeat(((rad - .0265) / .006)[:, None], k, 1) * .7 + .3, .010 * rng.uniform(.7, 1.2, n), rng.choice(list(DENSE), n), rng, taper=.3))
    write_locks(s, pid, sets)


STYLES = [("hair_short_a", "Short", "#3a2a1e", short), ("hair_fade", "Fade", "#2a1e16", fade), ("hair_short_c", "Side part", "#4a3424", side_part), ("hair_swept", "Swept back", "#5a3e28", swept),
          ("hair_manbun", "Man bun", "#3a2618", man_bun), ("hair_messy", "Messy", "#6a4a2c", messy), ("hair_short_b", "Spiky", "#2a2420", spiky), ("hair_crop", "Crop", "#1c1a18", crop),
          ("hair_buzz", "Buzz cut", "#3a2a1e", buzz), ("hair_afro", "Afro", "#1a1614", afro)]


# ---- the picture of hairs --------------------------------------------------------------------

def atlas(W=2048, H=1024):
    """STRIPS strips of hairs, root at the top. R: how light each hair is; A: where there is hair."""
    rng = np.random.default_rng(5); sw = W // STRIPS; img = np.zeros((H, W, 4), np.float32); y = np.arange(H) / (H - 1.0); big = 1
    for st in range(STRIPS):
        light = np.zeros((H, sw), np.float32); cover = np.zeros((H, sw), np.float32)
        kinds = (st in DENSE, st in SPARSE, st in WISP, st in COIL); count = 46 if kinds[0] else 22 if kinds[1] else 6 if kinds[2] else 15
        for h in range(count):
            z = h / count; x0 = rng.uniform(0.1, 0.9); gather = rng.uniform(0.6, 1.05) if not kinds[3] else 1.0
            x = 0.5 + (x0 - 0.5) * mix(1.0, gather, smooth(0.3, 1.0, y)) + 0.035 * np.sin(y * rng.uniform(1.5, 5) + rng.uniform(0, 6.3)) * y
            if kinds[3]: x = 0.5 + (x0 - 0.5) * 0.5 + rng.uniform(.10, .24) * np.sin(y * rng.uniform(22, 46) + rng.uniform(0, 6.3)) + 0.02 * np.sin(y * 71 + h)
            end = rng.uniform(0.55, 1.0) ** 1.2 if rng.random() < 0.7 else rng.uniform(0.3, 0.75); start = 0.0 if rng.random() < 0.8 else rng.uniform(0, 0.1)
            w = rng.uniform(1.8, 3.6) * (1 - 0.75 * smooth(end - 0.3, end, y)); there = (y < end) & (y >= start)
            px = x * sw; lo = mix(0.16, 1.0, z ** 0.8) * rng.uniform(0.6, 1.0)
            xs = np.arange(sw)[None]; off = np.abs(xs - px[:, None]); a = np.clip(w[:, None] - off + 0.5, 0, 1) * there[:, None]
            round_ = 1.0 - 0.45 * np.clip(off / np.maximum(w[:, None], 0.6), 0, 1) ** 2
            light = light * (1 - a) + lo * round_ * a; cover = np.maximum(cover, a)
        # Between the hairs their own shade, so small copies of the picture do not darken.
        fill = light.copy(); m = cover.copy()
        for _ in range(24):
            fill = np.where(cover > 0.02, fill, (np.roll(fill, 1, 1) + np.roll(fill, -1, 1)) * 0.5)
        img[:, st * sw:(st + 1) * sw, 0] = img[:, st * sw:(st + 1) * sw, 1] = img[:, st * sw:(st + 1) * sw, 2] = np.where(cover > 0.02, light / np.maximum(1, 1), fill * 0.9)
        img[:, st * sw:(st + 1) * sw, 3] = cover
    kit.save_png(os.path.join(MH, "textures/hair_strands.png"), np.clip(img, 0, 1))


def main():
    if not ARGS or "atlas" in ARGS: atlas()
    ids = [a for a in ARGS if a != "atlas"]; scalp = Scalp(kit.Body("male")); done = {}
    for k, (pid, name, color, grow) in enumerate(STYLES):
        if ARGS and pid not in ids: continue
        both = grow(scalp, pid, np.random.default_rng(100 + k)); entry = {"file": "male/%s.glb" % pid, "fuzz": "male/%s_fuzz.glb" % pid, "tex": "textures/hair_strands.png"}
        if both == "fuzz": entry = {"file": entry["fuzz"]}       # clipped all over
        done[pid] = {"id": pid, "kind": "hair", "name": name, "color": color, "license": "Groove", "author": "Groove", "bodies": {"male": entry}}
    path = os.path.join(MH, "parts.json"); lock = open(path); fcntl.flock(lock, fcntl.LOCK_EX); cat = json.load(open(path)); old = {p["id"]: p for p in cat["parts"]}
    for pid, part in done.items():
        if "female" in old.get(pid, {}).get("bodies", {}):       # hers stays as it is, with its maker's name
            part.update({k: old[pid][k] for k in ("license", "author")}); part["bodies"]["female"] = old[pid]["bodies"]["female"]
        old[pid] = part
    mine = [s[0] for s in STYLES if s[0] in old]; first = next(i for i, p in enumerate(cat["parts"]) if p["kind"] == "hair"); rest = [p["id"] for p in cat["parts"] if p["id"] not in mine]
    at = sum(1 for p in cat["parts"][:first] if p["id"] not in mine); cat["parts"] = [old[i] for i in rest[:at] + mine + rest[at:]]
    json.dump(cat, open(path, "w"), indent=1)


if __name__ == "__main__": main()
