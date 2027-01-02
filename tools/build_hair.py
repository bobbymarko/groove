# Grows the riders' hair onto their own heads: no wigs, no scans.
# Run: blender --background --factory-startup --python tools/build_hair.py -- [atlas] [part ids…]
# Reads assets/character/mh/<body>/body.glb; writes <body>/hair_*.glb (locks), <body>/hair_*_fuzz.glb
# and textures/hair_strands.png, and lists the parts in parts.json. Then let Godot import,
# and run tools/render_char_thumbs.gd for the editor's pictures.
#
# Two things make a head of hair:
# - Fuzz: his scalp several times over, each layer a little further out along the hairs, a dot
#   per hair on each (mh_beard.gdshader, as his beard). It hides the skin under the locks, and
#   alone it is clipped hair: a buzz cut, a fade, a soft hairline.
# - Locks: thin ribbons with a picture of some twenty hairs, grown a step at a time the way the
#   style is combed, held off the head by the hair under them, and drawn together in clumps.
# Long hair hangs: it falls from where it is combed to, past the face, and lies on neck and shoulders.
# Space as in build_kit.py: metres, Y up, he faces +Z, +X is his left. Hers is worked on as if
# it were his: her body is moved so that the heads match (Scalp.to), and the hair moved back.
import importlib.util, os, sys, json, fcntl, glob, struct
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
    def __init__(self, body, him=None):
        self.body = body; self.to = np.eye(4)
        if him is not None:       # the same mesh, point for point: the best fit of her skull on his
            a, b = (x.acc(next(m for m in x.j["meshes"] if m["name"].startswith("base"))["primitives"][0]["attributes"]["POSITION"]).astype(float) for x in (body, him))
            s = (b[:, 1] > .78) & (np.abs(b[:, 0]) < .075) & (np.linalg.norm(b - MID, axis=1) < .14); a, b = a[s], b[s]; ca, cb = a.mean(0), b.mean(0)
            k = ((a - ca) * (b - cb)).sum(0) / ((a - ca) ** 2).sum(0); self.to[:3, :3] = np.diag(k); self.to[:3, 3] = cb - ca * k
            body.P = body.P * k + self.to[:3, 3]; body.tree = kit.BVHTree.FromPolygons([tuple(p) for p in body.P], [tuple(f) for f in body.F.tolist()])
            print("[hair] her head to his: scale", k.round(3), "left over (mm)", (np.abs(a * k + self.to[:3, 3] - b).mean(0) * 1000).round(1))
        self.N = kit.Mesh(body.P, body.F).normals(); self.out = np.zeros(len(body.P))
        if him is not None: self.out = self.clothed(body)
        head = body.limb(["head", "neck"]) > 0.9
        F = body.F[head[body.F].all(1)]; c = body.P[F].mean(1)
        out = unit(np.cross(body.P[F[:, 1]] - body.P[F[:, 0]], body.P[F[:, 2]] - body.P[F[:, 0]]))
        ok = (above_line(c) > -0.02) & ~on_ear(c) & ((out * unit(c - MID)).sum(1) > 0.2)
        self.F = F[ok]

    def clothed(self, body):
        """How far the outermost of her tops stands off the skin, at each point of it (m): what hair lies on."""
        P, N = body.P, self.N; low = np.where((P[:, 1] < .76) & (P[:, 1] > .30) & (np.abs(P[:, 0]) < .20))[0]; out = np.zeros(len(P))
        for f in sorted(glob.glob(os.path.join(MH, body.name, "top_*.glb"))):
            raw = open(f, "rb").read(); n = struct.unpack("<I", raw[12:16])[0]; top = object.__new__(kit.Body); top.j = json.loads(raw[20:20 + n]); top.bin = raw[28 + n:]
            for m in top.j["meshes"]:
                for q in m["primitives"]:
                    V = top.acc(q["attributes"]["POSITION"]).astype(float) * np.diag(self.to)[:3] + self.to[:3, 3]; F = top.acc(q["indices"]).reshape(-1, 3).astype(int)
                    tree = kit.BVHTree.FromPolygons([tuple(v) for v in V], [tuple(t) for t in F.tolist()])
                    for i in low:
                        hit = tree.ray_cast(kit.Vector(P[i] + N[i] * .05), kit.Vector(-N[i]), .05)
                        if hit[0] is not None: out[i] = max(out[i], .05 - hit[3])
        E = np.concatenate([body.F[:, [0, 1]], body.F[:, [1, 2]], body.F[:, [2, 0]]]); E = np.concatenate([E, E[:, ::-1]]); k = np.maximum(np.bincount(E[:, 0], minlength=len(P)), 1); raw = out
        for _ in range(4): out = np.maximum(raw, .5 * out + .5 * np.bincount(E[:, 0], out[E[:, 1]], len(P)) / k)       # no steps at a hem
        return out

    def cloth(self):
        """The same, where under() last looked."""
        f, w = self.at; return (self.out[f] * w).sum(1) / w.sum(1)

    def under(self, pts):
        """The skin nearest each point: where, its smooth normal, how far out the point is."""
        b = self.body; C, _n, T = b.nearest(pts); f = b.F[T]
        w = 1.0 / np.maximum(np.linalg.norm(b.P[f] - C[:, None], axis=2), 1e-5)
        self.at = f, w; n = unit((self.N[f] * w[:, :, None]).sum(1)); d = pts - C
        return C, n, np.linalg.norm(d, axis=1) * np.sign((d * n).sum(1) + 1e-12)

    def roots(self, n, density, rng):
        """n places on the scalp, more where density (0..1) is higher, evenly apart."""
        P = self.body.P; A, B, C = (P[self.F[:, k]] for k in range(3))
        area = np.linalg.norm(np.cross(B - A, C - A), axis=1)
        t = rng.choice(len(self.F), max(n * 14, 6000), p=area / area.sum()); u, v = rng.random((2, len(t)))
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
        half = P[E].mean(1); bow = sum(half - ((half - P[E[:, c]]) * N[E[:, c]]).sum(1, keepdims=True) * N[E[:, c]] for c in (0, 1)) / 2      # rounder: between the two ends' own planes
        P, N = np.concatenate([P, half + (bow - half) * 0.75]), unit(np.concatenate([N, N[E].mean(1)]))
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


def write(scalp, part, m, rides=None):
    """Hair on the head moves with it; what hangs follows the neck and back it lies on, never an arm."""
    b = scalp.body; J = {n: i for i, n in enumerate(b.joints)}; m.W = np.zeros((len(m.P), len(b.joints))); low = np.where(m.P[:, 1] < .775)[0]
    if len(low):
        w = b.weights(m.P[low]); own = np.zeros_like(w); arms = [i for n, i in J.items() if n.startswith(("clavicle", "upperarm", "lowerarm", "hand"))]
        for n in ("head", "neck_01", "spine_03", "spine_02", "spine_01", "pelvis"): own[:, J[n]] = w[:, J[n]]
        own[:, J["spine_03"]] += w[:, arms].sum(1); own /= np.maximum(own.sum(1), 1e-6)[:, None]; m.W[low] = own * smooth(.775, .60, m.P[low][:, 1])[:, None]
    if rides is not None and len(low):       # (on the back: just as the skin under it moves)
        skin = b.weights(m.P[low]); k = (rides[low] * smooth(.79, .70, m.P[low][:, 1]))[:, None]; m.W[low] = m.W[low] * (1 - k) + skin * k
    m.W[:, J["head"]] += 1 - m.W.sum(1)
    k = np.diag(scalp.to)[:3]; m.P = (m.P - scalp.to[:3, 3]) / k; m.N = unit(m.N * k)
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


def ribbons(X, nq, deep, width, strip, rng, roll=0.35, taper=0.45, v=None, root=0.6):
    """Flat strips along the paths X (n, k, 3), lying on the surface whose normals are nq."""
    n, k = X.shape[:2]; go = np.empty_like(X); go[:, 1:-1] = X[:, 2:] - X[:, :-2]; go[:, 0] = X[:, 1] - X[:, 0]; go[:, -1] = X[:, -1] - X[:, -2]; go = unit(go)
    side = unit(np.cross(go, nq)); up = np.cross(side, go); a = rng.normal(0, roll, n)[:, None, None]; side, up = side * np.cos(a) + up * np.sin(a), up * np.cos(a) - side * np.sin(a)
    s = np.linspace(0, 1, k)[None, :, None]; w = width[:, None, None] * 0.5 * (1 - taper * s ** 2) * (root + (1 - root) * np.minimum(s * 9, 1))
    V = np.stack([X - side * w, X + side * w], 2); N = np.stack([unit(nq * 0.7 + up * 0.45 - side * 0.45), unit(nq * 0.7 + up * 0.45 + side * 0.45)], 2)
    flip = rng.random(n) < 0.5; u0 = (strip + np.where(flip, 0.97, 0.03)) / STRIPS; u1 = (strip + np.where(flip, 0.03, 0.97)) / STRIPS; v = np.broadcast_to(np.linspace(0.005, 0.995, k) if v is None else v, (n, k))
    U = np.stack([np.stack([np.repeat(u0[:, None], k, 1), v], 2), np.stack([np.repeat(u1[:, None], k, 1), v], 2)], 2)
    H = np.stack([np.stack([np.repeat(rng.random(n)[:, None], k, 1), deep], 2)] * 2, 2)
    order = np.argsort(np.linalg.norm(X - MID, axis=2).mean(1)); V, N, U, H = V[order], N[order], U[order], H[order]       # the inner ones first: the thin edges blend over them
    i = (np.arange(n)[:, None] * k * 2 + np.arange(k - 1)[None] * 2).reshape(-1); F = np.concatenate([np.stack([i, i + 1, i + 3], 1), np.stack([i, i + 3, i + 2], 1)], 1).reshape(-1, 3)
    return V.reshape(-1, 3), N.reshape(-1, 3), U.reshape(-1, 2), H.reshape(-1, 2), F


def hang(scalp, rng, n, grow, flow, cut, thick, width=0.0085, steps=15, strips=DENSE, clump=(90, 0.5), stray=0.06,
         wave=(0.0, 1.0), lift=0.3, face=0.056, ragged=0.02, curl=0.0, start=None, clear=0.012, comb=1.0, apart=0.0, root=0.6, front=.085, spread=(.066, .022), sheet=0.0, hug=0.0, shade=1.0, lay=False):
    """Long ribbons: combed over the head, then let fall, down to the height cut(p). They go round the
    face, and lie on neck and shoulders (clear: over the clothes). start: (points, ways) to grow from instead
    of the scalp; curl: how far the ends turn in (m); apart: spreading as they fall."""
    if start is None: R = scalp.roots(n, grow, rng); _c, N0, _d = scalp.under(R); go = None
    else: R, go = start; N0 = unit(go)
    n = len(R); high = rng.random(n) ** 0.8; T = thick(R); turn = rng.normal(0, stray, n); stop = cut(R) + rng.normal(0, ragged, n); ph = rng.random(n) * 6.28; gone = np.zeros(n); DS = 0.014
    pos = R + N0 * 0.0004; c, nq, d = scalp.under(pos); path, norm, side = [pos], [nq if start is None else N0], np.where(R[:, 0] >= 0, 1.0, -1.0)
    if start is None:
        t = flow(pos); t = unit(t - nq * (t * nq).sum(1, keepdims=True)); go = unit(t * np.cos(lift) + nq * np.sin(lift)); side = np.where(t[:, 0] + 2 * (np.abs(R[:, 0]) > .03) * np.sign(R[:, 0]) >= 0, 1.0, -1.0)
    ahead = R[:, 2] + .03 * (high - .5) > front; lane = np.zeros(n); rear = np.where(~ahead)[0]       # sheet: how wide it lies, evenly, over the back (m)
    lane[rear[np.argsort(np.arctan2(R[rear, 0], .12 - R[rear, 2]))]] = np.linspace(-sheet, sheet, len(rear))
    hold = 1.0 if sheet or hug else 0.0
    for k in range(64):
        on = smooth(.79, .84, pos[:, 1]) * smooth(.045, .02, d) * comb if start is None else np.zeros(n); t = flow(pos); t = unit(t - nq * (t * nq).sum(1, keepdims=True))
        a = turn; t = t * np.cos(a)[:, None] + np.cross(nq, t) * np.sin(a)[:, None]
        want_go = t * on[:, None] + np.array([0, -1.0, 0]) * (1 - on)[:, None]; go = unit(go * (1.1 if start is None else 2.6) + want_go); pos = pos + go * DS; gone += DS
        c, nq, d = scalp.under(pos); s = smooth(0, .05, gone); body = smooth(.72, .66, c[:, 1]); gap = scalp.cloth() + .003
        want = 0.0006 + T * (0.12 + 0.88 * high) * s * (1 - .6 * body * hold) + gap * body; push = np.maximum(want - d, 0)
        over = np.maximum(d - want * 1.3 - .004, 0) * on * .6; pos = pos + nq * (push - over)[:, None]
        if hug: pos = pos - nq * (np.maximum(d - want, 0) * hug * smooth(.85, .82, pos[:, 1]))[:, None]      # each at its own depth between the neck and the hair outside it
        # In front of the shoulder or behind it, not out along it.
        by = smooth(.76, .71, pos[:, 1]); pos[:, 0] -= np.sign(pos[:, 0]) * np.maximum(np.abs(pos[:, 0]) - spread[0] - spread[1] * high, 0) * .35 * by
        if sheet: pos[:, 0] += np.where(ahead, 0, (lane - pos[:, 0]) * .16 * by)
        go[:, 2] += np.where(R[:, 2] + .03 * (high - .5) > front, .9, -.9) * smooth(.3, .7, nq[:, 1]) * smooth(gap + .014, gap + .003, d) * by      # only where it lands on it
        # Past the face, not over it.
        if face:
            inside = (pos[:, 2] > .085) & (pos[:, 1] < .872) & (np.abs(pos[:, 0]) < face + .012 * high); reach = (face + .012 * high) * smooth(.875, .835, pos[:, 1]); x = np.abs(pos[:, 0])
            pos[:, 0] = np.where(inside & (x < reach), side * np.maximum(x, reach), pos[:, 0]); pos[:, 2] -= np.maximum(pos[:, 2] - .094, 0) * .6 * smooth(.872, .850, pos[:, 1]) * smooth(.72, .76, pos[:, 1])
        path.append(pos.copy()); norm.append(nq)
    Y = np.stack(path, 1); M = np.stack(norm, 1)
    for _ in range(3): Y[:, 1:-1] = Y[:, 1:-1] * .5 + (Y[:, :-2] + Y[:, 2:]) * .25
    # Cut at its height, and laid out again in even steps.
    X = np.zeros((n, steps + 1, 3)); Q = np.zeros_like(X); at = np.arange(Y.shape[1])
    for i in range(n):
        below = np.where(Y[i, :, 1] < stop[i])[0]; e = below[0] if len(below) else Y.shape[1] - 1; e = max(e, 3); s = np.linspace(0, e, steps + 1)
        for q in range(3): X[i, :, q] = np.interp(s, at, Y[i, :, q]); Q[i, :, q] = np.interp(s, at, M[i, :, q])
    if start is None and n > 200:       # no lock on its own across the face
        some = np.ones(n, bool)
        for k in (steps // 3, steps * 2 // 3): m = X[:, k]; some &= (((m[:, None] - m[None]) ** 2).sum(2) < .020 ** 2).sum(1) >= n * .011
        X, Q, R, T, high, ph = X[some], Q[some], R[some], T[some], high[some], ph[some]; n = len(X)
    Q = unit(Q); s = np.linspace(0, 1, steps + 1); L = np.linalg.norm(np.diff(X, axis=1), axis=2).sum(1)
    if clump[1] > 0:
        G = rng.choice(n, min(clump[0], n), replace=False); dist = ((X[:, None, steps // 2] - X[G][None, :, steps // 2]) ** 2).sum(2) + ((R[:, None] - R[G][None]) ** 2).sum(2); g = G[dist.argmin(1)]
        mate = np.sign(X[g][:, -1, 0]) == np.sign(X[:, -1, 0]); pull = s[None, :, None] ** 1.2 * clump[1] * rng.uniform(.6, 1, n)[:, None, None] * (mate * smooth(.045, .02, np.linalg.norm(R - R[g], axis=1)))[:, None, None]
        X = X + (X[g] + (R - R[g])[:, None] * .35 - X) * pull; ph = np.where(rng.random(n) < .93, ph[g] + rng.normal(0, .25, n), ph)
    if wave[0]:
        across = unit(np.cross(Q, np.array([0, -1.0, 0]))); w = wave[0] * smooth(.05, .45, s)[None] * rng.uniform(.6, 1.2, n)[:, None]; th = s[None] * L[:, None] / wave[1] * 6.28 + ph[:, None]
        X = X + across * (w * np.cos(th))[..., None] + Q * (w * .8 * (1 + np.sin(th)))[..., None]
    if curl: X = X - Q * (curl * smooth(.75, 1, s) ** 2)[None, :, None]
    if apart: X = X + unit(rng.normal(0, 1, (n, 3)) * [1, .2, 1])[:, None] * (apart * np.sin(s * 2.4) * rng.random(n)[:, None])[..., None]
    if lay:       # each lock down onto the clothes in one easy curve
        for _ in range(2):
            D = lie(scalp, X.reshape(-1, 3), np.repeat(high, steps + 1)).reshape(X.shape) - X
            for _ in range(4): D[:, 1:-1] = D[:, 1:-1] * .5 + (D[:, :-2] + D[:, 2:]) * .25; D[:, -1] = (D[:, -1] + D[:, -2]) * .5
            X = X + D
    _c, nq, d = scalp.under(X.reshape(-1, 3)); d = d.reshape(n, -1); nq = nq.reshape(X.shape); low = smooth(.72, .66, _c.reshape(X.shape)[..., 1]); least = .0008 + (scalp.cloth().reshape(n, -1) + .002) * low + .15 * T[:, None] * high[:, None]; X = X + nq * np.maximum(least - d, 0)[..., None]
    deep = np.clip(mix(high[:, None], 1, .25 * s[None]) * shade, 0, 1)
    return ribbons(X, Q, deep, width * rng.uniform(.7, 1.25, n), rng.choice(list(strips), n), rng, roll=.3, taper=.35, root=root)


def lie(scalp, P, high):
    """What hangs below the shoulders rests on her clothes, the outer hair on the inner."""
    _c, nq, d = scalp.under(P); want = scalp.cloth() + .003 + .009 * high
    return P + nq * ((want - d) * smooth(.70, .62, P[:, 1]))[:, None]


def write_locks(scalp, pid, sets, ride=False):
    V, N, U, H, F, at = [], [], [], [], [], 0
    for v, nn, u, h, f in sets: V.append(v); N.append(nn); U.append(u); H.append(h); F.append(f + at); at += len(v)
    m = kit.Mesh(np.concatenate(V), np.concatenate(F)); m.N = np.concatenate(N); m.UV = np.concatenate(U)[m.F]; m.hard = np.concatenate(H)
    m.hard[:, 0] = m.hard[:, 0] * .98 + np.round(8 * smooth(.71, .65, m.P[:, 1]))       # how much of it lies on clothes, in eighths (mh_locks.gdshader)
    if ride:       # leaning over the bars the back comes up under what hangs: there it lies along the nape and the back
        up = m.P.copy(); _c, nq, d = scalp.under(up); back = smooth(.035, -.01, up[:, 2]); near = scalp.cloth() + .003 + .009 * m.hard[:, 1] + .024 * smooth(.66, .76, up[:, 1])
        in_ = np.maximum(d - near, 0) * (1 - mix(1, .12, smooth(.815, .70, up[:, 1]) * back)); m.P = up - nq * in_[:, None]; write(scalp, pid + "_ride", m, back); m.P = up
    write(scalp, pid, m)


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
    fuzz(s, pid, lambda p: mix(0.004, 0.009, sides_up(p, .79, .85)), hairline(), flow)
    away = lambda p: inner()(p) * (np.abs(p[:, 0] - PART) > .0006)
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
    fuzz(s, pid, const1(0.0034), lambda p: hairline(.012, 0, .002)(p) * .6, outward, lean=.5, step=.0005, most=7)
    return "fuzz"


def fade(s, pid, rng):
    flow = blend(outward, const((-.35, .3, -1)), lambda p: top(p, .3, .6) * smooth(-.05, 0.0, p[:, 2]))
    fuzz(s, pid, lambda p: mix(0.0008, 0.011, sides_up(p, .80, .868) ** 1.5), lambda p: hairline()(p) * mix(.16, 1, sides_up(p, .778, .858)), flow)
    up = lambda p: inner()(p) * smooth(.856, .872, p[:, 1])
    write_locks(s, pid, [
        locks(s, rng, 1200, up, flow, lambda p: mix(.022, .046, smooth(-.02, .09, p[:, 2])), (1.1, 0.1), lambda p: mix(.011, .027, smooth(-.02, .12, p[:, 2])), .008, 7, clump=(110, .65), stray=.25),
        locks(s, rng, 300, lambda p: inner(.004, .0005)(p) * smooth(.06, .08, p[:, 2]), flow, const1(.030), (0.3, 0.1), const1(.009), .0085, 6, clump=(120, .3), stray=.1),
        locks(s, rng, 420, lambda p: up(p) * smooth(.03, .07, p[:, 2]), flow, const1(.055), (1.4, 0.2), lambda p: mix(.018, .036, smooth(.02, .12, p[:, 2])), .0085, 8, clump=(45, .75), stray=.3, cling=.4)])


def swept(s, pid, rng):
    def flow(p):
        back = np.stack([p[:, 0] * 1.5, mix(.02, -.55, smooth(.01, -.04, p[:, 2])), -np.ones(len(p))], 1); down = np.stack([p[:, 0] * .8, -np.ones(len(p)), np.full(len(p), -.12)], 1); w = smooth(-.005, -.045, p[:, 2])[:, None]
        return unit(unit(back) * (1 - w) + unit(down) * w)
    fuzz(s, pid, lambda p: mix(.007, .0016, smooth(.03, .06, p[:, 2])), hairline(), flow)
    long = lambda p: np.clip((p[:, 1] - .755) * .95 + np.maximum(p[:, 2] + .03, 0) * .75, .018, .21)
    write_locks(s, pid, [
        locks(s, rng, 1300, lambda p: inner(.01, .003)(p) * smooth(.772, .786, p[:, 1]), flow, lambda p: long(p) * .85, (0.15, 0.0), lambda p: mix(.005, .011, top(p, .2, .7)), .0075, 11, clump=(110, .5), stray=.06, fall=.12, tip=.8, wave=(.0025, 1.3)),
        locks(s, rng, 1000, lambda p: inner(.004, .0)(p) * smooth(.045, .065, p[:, 2]), flow, lambda p: long(p) * .7, (0.16, 0.0), const1(.007), .0075, 10, clump=(260, .15), stray=.06, tip=.8),
        locks(s, rng, 950, lambda p: top(p, .2, .5) * inner()(p), flow, long, (0.42, 0.0), lambda p: mix(.008, .017, top(p, .2, .7)), .0075, 11, clump=(110, .4), stray=.08, fall=.12, tip=.8, wave=(.004, 1.2)),
        locks(s, rng, 50, lambda p: top(p, .1, .5) * inner()(p), flow, long, (0.5, 0.1), const1(.020), .006, 11, WISP, clump=(20, .2), stray=.2, fall=.2, wave=(.006, 1.4))])


TIE = np.array([0.0, .880, -.052])      # where a man bun is tied
def man_bun(s, pid, rng):
    flow = lambda p: unit(TIE - p)
    fuzz(s, pid, lambda p: mix(.004, .0016, smooth(.03, .06, p[:, 2])), hairline(), flow)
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


# ---- hers ------------------------------------------------------------------------------------

def her_line(soft=.008, inset=0.0):
    """Her hairline: rounder at the temples, a wisp before the ear and no sideburn."""
    f = lambda p: hairline(soft, inset - .013 * smooth(68, 82, around(p)) * smooth(126, 108, around(p)))(p)      # (her ears sit lower)
    return lambda p: f(p) * (1 - smooth(56, 64, around(p)) * smooth(92, 86, around(p)) * smooth(.832, .818, p[:, 1]))


def parted(at, back=-.35):
    """Combed away from a parting at x = at, and down."""
    def flow(p):
        w = np.tanh((p[:, 0] - at) / .006); d = unit(p - MID); up = smooth(.3, .9, d[:, 1]); behind = smooth(.03, -.02, p[:, 2])
        return unit(np.stack([w * mix(.25, 1, up) * (1 - behind) - p[:, 0] * 2.5 * behind, -np.ones(len(p)) * mix(1, .25, up), np.full(len(p), back) * mix(1, 1.6, behind * up)], 1))
    return flow


def let_down(s, pid, rng, at, cut, thick, wave=(0, 1), curl=0.0, n=1500, ragged=.02, face=.056, clump=(150, .45), lift=.3, more=0, under=900, **fall):
    fall["lay"] = fall.get("sheet", 0) > 0 or wave[0] > .006
    flow = parted(at); fuzz(s, pid, const1(.0016), her_line(), flow)       # right across the parting: where the locks fall apart is line enough
    grow = her_line(.006, .002); off = lambda p: grow(p) * (np.abs(p[:, 0] - at) > .0005)
    write_locks(s, pid, [
        hang(s, rng, n, off, flow, cut, lambda p: thick(p) * .8, .0105, 17 if fall["lay"] else 13, clump=clump, wave=wave, curl=curl, ragged=ragged, face=face, **fall, lift=lift * .7),
        hang(s, rng, int(n * .55), lambda p: off(p) * top(p, .25, .6), flow, cut, thick, .0085, 22 if wave[0] > .006 else 15 + more, clump=(clump[0] // 2, clump[1]), wave=wave, curl=curl, ragged=ragged, face=face, **fall, lift=lift),
        # From the nape and behind the ears: fills the room between the neck and what falls outside it.
        hang(s, rng, under, lambda p: her_line(.005, 0)(p) * smooth(.87, .845, p[:, 1]) * smooth(.030, .018, p[:, 2]), lambda p: unit(np.stack([p[:, 0] * 2, -np.ones(len(p)), np.full(len(p), -.1)], 1)), cut, const1(.020), .0105, 15, clump=(200, .25), stray=.10, wave=wave, curl=curl, ragged=ragged, face=0, **{**fall, "front": .004, "sheet": 0.0}, lift=.25, hug=.22, shade=.3, clear=.006),
        # Flat over the skin along the parting and the hairline.
        hang(s, rng, 700, lambda p: her_line(.004, .0)(p) * np.maximum(smooth(.022, .008, np.abs(p[:, 0] - at)) * top(p, .3, .6) * (np.abs(p[:, 0] - at) > .0004), smooth(.016, .006, above_line(p)) * (p[:, 2] > .03)), flow, cut, const1(.0045), .0105, 20 if wave[0] > .006 else 13, clump=(200, .2), stray=.03, wave=wave, curl=curl, ragged=ragged, face=face, **fall, lift=.08, root=.15),
        hang(s, rng, 60, lambda p: off(p) * top(p, .3, .6) * (p[:, 2] < .07), flow, cut, lambda p: thick(p) * 1.25, .007, 16, WISP, clump=(20, .1), stray=.14, wave=(max(wave[0], .004), .16), ragged=ragged * 2, face=face, **fall, lift=lift)], ride=fall.get("sheet", 0) > 0 or wave[0] > .006)
    return "ride" if fall.get("sheet", 0) > 0 or wave[0] > .006 else None


def long(s, pid, rng): return let_down(s, pid, rng, 0.0, lambda p: np.full(len(p), .50) + .03 * smooth(.02, .1, p[:, 2]), lambda p: mix(.010, .016, top(p)), wave=(.0035, .17), ragged=.022, curl=.004, n=1750, clump=(240, .3), more=4, front=.035, spread=(.056, .064), sheet=.078)
def bob(s, pid, rng): return let_down(s, pid, rng, .024, lambda p: np.full(len(p), .700) - .012 * smooth(0, .1, p[:, 2]), lambda p: mix(.013, .018, top(p)), ragged=.004, curl=.014, n=1400, clump=(170, .3))
def wavy(s, pid, rng): return let_down(s, pid, rng, -.022, lambda p: np.full(len(p), .625), lambda p: mix(.016, .026, top(p)), wave=(.010, .080), ragged=.018, n=1500, clump=(130, .8), lift=.5)


def pulled(s, pid, rng, tie, loose=90):
    """Hair drawn back to where it is tied."""
    flow = lambda p: unit(tie - p); reach = lambda p: np.linalg.norm(tie - p, axis=1) * 1.16
    fuzz(s, pid, const1(.0016), her_line(.012), flow)
    return [locks(s, rng, 1500, her_line(.006, .001), flow, reach, (.25, 0), lambda p: mix(.0045, .010, top(p, .1, .7)), .0092, 9, clump=(90, .35), stray=.03, tip=1.0),
            locks(s, rng, loose, her_line(.006, .001), flow, lambda p: reach(p) * .8, (.5, .1), const1(.011), .006, 10, WISP, clump=(20, .1), stray=.15, tip=1.0, cling=.3)]


def wound(rng, mid, out, n, radius, deep, width, turns=(1.6, 2.8), flat=.85, tilt=.55, band=.9, k=14):
    """Hair wound round and round a ball."""
    a1 = unit(np.cross(out, [1.0, 0, 0])); a2 = np.cross(out, a1); spin = rng.random(n) * 6.28; h = rng.random(n) ** .7; rad = radius + deep * h
    th = spin[:, None] + np.linspace(0, 1, k)[None] * rng.uniform(*turns, n)[:, None]; el = np.arcsin(rng.uniform(-band, band, n))[:, None] + rng.normal(0, tilt, n)[:, None] * np.sin(th)
    d = (a1 * np.cos(th)[..., None] + a2 * np.sin(th)[..., None]) * np.cos(el)[..., None] + out * np.sin(el)[..., None] * flat
    X = mid + d * (rad[:, None] * (1 + .06 * np.sin(th * 2 + spin[:, None] * 3)))[..., None]
    return ribbons(X, unit(d), np.repeat(h[:, None], k, 1) * .7 + .3, width * rng.uniform(.7, 1.2, n), rng.choice(list(DENSE), n), rng, taper=.3, v=np.linspace(.01, .7, k))


def ponytail(s, pid, rng):
    tie = np.array([0, .872, -.047]); out = unit(np.array([0, .25, -1.0])); sets = pulled(s, pid, rng, tie); n = 420
    a = rng.random(n) * 6.28; r = .0095 * np.sqrt(rng.random(n)); R = tie + out * .006 + np.stack([np.cos(a) * r, np.sin(a) * r, 0 * r], 1); go = unit(out + np.stack([np.cos(a) * r, np.sin(a) * r, 0 * r], 1) * 22 + rng.normal(0, .05, (n, 3)))
    sets.append(hang(s, rng, n, None, outward, lambda p: np.full(len(p), .565) + .10 * rng.random(len(p)) ** 2, const1(.010), .0095, 15, clump=(40, .35), wave=(.004, .2), face=0, start=(R, go), clear=.014, apart=.034, ragged=.012))
    sets.append(wound(rng, tie + out * .006, out, 50, .0105, .003, .006, turns=(3, 5), flat=.5, tilt=.1, band=.5)); write_locks(s, pid, sets)


def bun(s, pid, rng):
    tie = np.array([0, .876, -.050]); out = unit(tie - MID + np.array([0, .01, 0])); sets = pulled(s, pid, rng, tie)
    sets.append(wound(rng, tie + out * .016, out, 620, .0325, .007, .011, flat=.78)); write_locks(s, pid, sets)


def braid(s, pid, rng):
    tie = np.array([0, .775, -.050]); sets = pulled(s, pid, rng, tie)
    # The line it hangs on, over neck and back, then three strands plaited along it.
    pos = tie.copy(); go = unit(np.array([0, -.5, -1.0])); line = [pos + [0, .012, .010]]
    for _ in range(40):
        line.append(pos.copy()); go = unit(go * 1.5 + [0, -1, 0]); pos = pos + go * .009; c, nq, d = s.under(pos[None]); need = .020 + .010 * smooth(.72, .66, c[:, 1])[0]; pos = pos + nq[0] * max(need - d[0], 0) * [0, 1, 1]
    C = np.array(line); k = len(C)
    for _ in range(6): C[1:-1] = C[1:-1] * .5 + (C[:-2] + C[2:]) * .25
    fine = np.linspace(0, k - 1, 120); C = np.stack([np.interp(fine, np.arange(k), C[:, q]) for q in range(3)], 1); k = len(C); L = np.concatenate([[0], np.linalg.norm(np.diff(C, axis=0), axis=1).cumsum()])
    down = unit(np.gradient(C, axis=0)); x = np.tile([1.0, 0, 0], (k, 1)); back = unit(np.cross(x, down)); back *= np.sign((back @ np.array([0, .2, -1.0])))[:, None]; big = mix(1.0, .6, L / L[-1]) * smooth(-.01, .02, L)
    for st in range(3):
        th = L / .058 * 6.28 + st * 2.094; mid = C + x * (np.sin(th) * .0125 * big)[:, None] + back * (np.sin(2 * th) * .0055 * big)[:, None]; along = unit(np.gradient(mid, axis=0)); u = unit(back - along * (back * along).sum(1, keepdims=True)); v = np.cross(along, u); m = 20
        ang = np.linspace(0, 6.28, m, endpoint=False) + rng.normal(0, .1, m); d = u[None] * np.cos(ang)[:, None, None] * .75 + v[None] * np.sin(ang)[:, None, None]; rr = (.0098 * big)[None, :, None] * rng.uniform(.88, 1.06, (m, 1, 1))
        wrap = np.abs((L / .05 + rng.random()) % 2 - 1) * .4 + .06; sets.append(ribbons(mid[None] + d * rr, unit(d), np.clip(.45 + .55 * (d @ np.array([0, .2, -1.0]) > -.1) * np.ones((m, k)), 0, 1), .0056 * rng.uniform(.8, 1.2, m), rng.choice(list(DENSE), m), rng, roll=.15, taper=.3, v=wrap))
    end, way = C[-1], down[-1]; sets.append(wound(rng, end, -way, 24, .0062, .0015, .005, turns=(3, 5), flat=.8, tilt=.1, band=.6))
    n = 60; a = rng.random(n) * 6.28; r = .004 * np.sqrt(rng.random(n)); off = np.stack([np.cos(a) * r, 0 * r, np.sin(a) * r], 1)
    sets.append(hang(s, rng, n, None, outward, lambda p: np.full(len(p), end[1] - .055), const1(.004), .007, 7, clump=(8, .5), face=0, start=(end + off, unit(way + off * 50)), clear=.014, ragged=.012)); write_locks(s, pid, sets)


STYLES = [("hair_short_a", "Short", "#33271f", short), ("hair_fade", "Fade", "#2a211b", fade), ("hair_short_c", "Side part", "#4d3a2d", side_part), ("hair_swept", "Swept back", "#4d3a2d", swept),
          ("hair_manbun", "Man bun", "#33271f", man_bun), ("hair_messy", "Messy", "#6d5542", messy), ("hair_short_b", "Spiky", "#2a2420", spiky), ("hair_crop", "Crop", "#1c1a18", crop),
          ("hair_buzz", "Buzz cut", "#33271f", buzz), ("hair_afro", "Afro", "#1a1614", afro)]
HERS = [("hair_ponytail", "Ponytail", "#4d3a2d", ponytail), ("hair_long", "Long", "#33271f", long), ("hair_wavy", "Wavy", "#6d5542", wavy), ("hair_bob", "Bob", "#33271f", bob),
        ("hair_braid", "Braid", "#2a211b", braid), ("hair_bun", "Bun", "#4d3a2d", bun), ("hair_afro", "Afro", "#1a1614", afro)]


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
    ids = [a for a in ARGS if a != "atlas"]; done = {}; him = kit.Body("male")
    for body, styles in (("male", STYLES), ("female", HERS)):
        styles = [(k, x) for k, x in enumerate(styles) if not ARGS or x[0] in ids or body + "/" + x[0] in ids]
        if not styles: continue
        scalp = Scalp(him) if body == "male" else Scalp(kit.Body("female"), kit.Body("male"))
        for k, (pid, name, color, grow) in styles:
            entry = {"file": "%s/%s.glb" % (body, pid), "fuzz": "%s/%s_fuzz.glb" % (body, pid), "tex": "textures/hair_strands.png"}
            kind = grow(scalp, pid, np.random.default_rng(100 + k))
            if kind == "fuzz": entry = {"file": entry["fuzz"]}       # clipped all over
            if kind == "ride": entry["ride"] = "%s/%s_ride.glb" % (body, pid)       # how it lies on a rider leaning forward
            done.setdefault(pid, {"id": pid, "kind": "hair", "name": name, "color": color, "license": "Groove", "author": "Groove", "bodies": {}})["bodies"][body] = entry
    path = os.path.join(MH, "parts.json"); lock = open(path); fcntl.flock(lock, fcntl.LOCK_EX); cat = json.load(open(path)); old = {p["id"]: p for p in cat["parts"]}
    for pid, part in done.items(): part["bodies"] = {**old.get(pid, {}).get("bodies", {}), **part["bodies"]}; old[pid] = part
    order = [x[0] for x in STYLES[:-1] + HERS]; mine = [i for i in order if i in old]; first = next(i for i, p in enumerate(cat["parts"]) if p["kind"] == "hair"); rest = [p["id"] for p in cat["parts"] if p["id"] not in mine]
    at = sum(1 for p in cat["parts"][:first] if p["id"] not in mine); cat["parts"] = [old[i] for i in rest[:at] + mine + rest[at:]]
    json.dump(cat, open(path, "w"), indent=1)


if __name__ == "__main__": main()
