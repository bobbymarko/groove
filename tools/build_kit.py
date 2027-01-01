# Builds Groove's own cycling clothes onto the character bodies: no scans, no brands, no logos.
# Run: blender --background --factory-startup --python tools/build_kit.py -- [male|female] [part ids…]
# Reads assets/character/mh/<body>/body.glb, writes <body>/<part>.glb and textures/kit_*.png
# beside it, and lists the parts in parts.json. Then let Godot import, and run
# tools/render_char_thumbs.gd for the editor's pictures.
#
# Everything is in the glTF's own space: metres, Y up, the rider facing +Z, +X the rider's left.
# A garment starts as the skin it covers, so it bends exactly like it. Lycra is pulled tight
# over that (the smoothest skin that stays outside the body); loose cloth is hung on it
# (Blender's cloth). Its picture is painted from where each texel is on the body, so panels,
# seams and hems land where a tailor would put them whatever the unwrap looks like.
#
# Pictures: grey in RGB, and A says how much of the part's colour it takes (1 all, 0 none:
# black rubber stays black under any colour). Hard things (helmet, shoes, glasses) keep
# their roughness and metal in UV2; cloth keeps (0, 1) there: nothing is worn over it.
import bpy, bmesh, json, math, os, struct, sys
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MH = os.path.join(ROOT, "assets/character/mh")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def line(x, w, soft=0.0008):
    """1 on x = 0, w wide each side, soft edged."""
    return 1.0 - smooth(w, w + soft, np.abs(x))


# ---- the body ---------------------------------------------------------------------------

class Body:
    CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
    NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}

    def __init__(self, name):
        self.name = name
        raw = open(os.path.join(MH, name, "body.glb"), "rb").read()
        n = struct.unpack("<I", raw[12:16])[0]
        self.j = json.loads(raw[20:20 + n]); self.bin = raw[28 + n:]
        prim = next(m for m in self.j["meshes"] if m["name"].startswith("base"))["primitives"][0]
        at = prim["attributes"]
        P = self.acc(at["POSITION"]).astype(np.float64)
        F = self.acc(prim["indices"]).reshape(-1, 3).astype(np.int64)
        skin = self.j["skins"][0]
        self.joints = [self.j["nodes"][k]["name"] for k in skin["joints"]]
        self.ibm = self.acc(skin["inverseBindMatrices"]).astype(np.float32)
        J, Wt = self.acc(at["JOINTS_0"]), self.acc(at["WEIGHTS_0"]).astype(np.float64)
        if Wt.max() > 1.5: Wt /= Wt.max()
        W = np.zeros((len(P), len(self.joints)))
        for c in range(4): np.add.at(W, (np.arange(len(P)), J[:, c]), Wt[:, c])
        # One vertex where the picture's seams made two.
        _, first, back = np.unique(np.round(P, 5), axis=0, return_index=True, return_inverse=True)
        back = back.reshape(-1)
        self.P, self.W = P[first], W[first]; F = back[F]
        self.F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
        inv = np.linalg.inv(self.ibm.reshape(-1, 4, 4).transpose(0, 2, 1).astype(np.float64))
        self.bone = {n: inv[i][:3, 3] for i, n in enumerate(self.joints)}
        self.tree = BVHTree.FromPolygons([tuple(p) for p in self.P], [tuple(f) for f in self.F.tolist()])

    def acc(self, i):
        a = self.j["accessors"][i]; v = self.j["bufferViews"][a["bufferView"]]; c = self.NC[a["type"]]
        return np.frombuffer(self.bin, self.CT[a["componentType"]], a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, c)

    def limb(self, names, side=""):
        ids = [i for i, n in enumerate(self.joints) if any(n.startswith(k) for k in names) and n.endswith(side)]
        return self.W[:, ids].sum(1)

    def nearest(self, pts):
        """(closest point, its normal, its triangle) for each point."""
        C, N, T = np.zeros_like(pts), np.zeros_like(pts), np.zeros(len(pts), int)
        for i, p in enumerate(pts):
            c, n, t, _d = self.tree.find_nearest(Vector(p))
            C[i], N[i], T[i] = c, n, t
        return C, N, T

    def weights(self, pts):
        """Bone weights of the skin under each point."""
        C, _n, T = self.nearest(pts)
        A, B, D = (self.P[self.F[T, k]] for k in range(3))
        v0, v1, v2 = B - A, D - A, C - A
        d00, d01, d11 = (v0 * v0).sum(1), (v0 * v1).sum(1), (v1 * v1).sum(1)
        d20, d21 = (v2 * v0).sum(1), (v2 * v1).sum(1)
        den = np.maximum(d00 * d11 - d01 * d01, 1e-18)
        b = np.clip((d11 * d20 - d01 * d21) / den, 0, 1); c = np.clip((d00 * d21 - d01 * d20) / den, 0, 1)
        a = np.clip(1 - b - c, 0, 1)
        return self.W[self.F[T, 0]] * a[:, None] + self.W[self.F[T, 1]] * b[:, None] + self.W[self.F[T, 2]] * c[:, None]


def bust_points(body):
    """The two foremost points of the chest: cloth presses these flat."""
    P, sh = body.P, body.bone["upperarm_l"]; out = []
    for s in (1, -1):
        ok = np.where((P[:, 0] * s > 0.04) & (P[:, 0] * s < 0.13) & (P[:, 1] < sh[1] - 0.06) & (P[:, 1] > sh[1] - 0.24), P[:, 2], -9); out.append(P[ok.argmax()])
    return out


def press_chest(name):
    """A body that always wears a top: the points of its chest pressed flat, as in a sports top, so
    no cloth shows them. Writes body.glb again in place; run it once on one fresh from
    build_mh_parts.py (-- body)."""
    path = os.path.join(MH, name, "body.glb"); body = Body(name); raw = bytearray(open(path, "rb").read()); j = body.j; off = len(raw) - len(body.bin)
    at = next(m for m in j["meshes"] if m["name"].startswith("base"))["primitives"][0]["attributes"]
    def where(i): a = j["accessors"][i]; return off + j["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
    m = Mesh(body.P, body.F); N0 = m.normals(); e = m.neighbours(); S = m.P.copy()
    for _ in range(40): S = m.average(S, e)
    k = np.max([1 - smooth(0.018, 0.042, np.linalg.norm(m.P - b, axis=1)) for b in bust_points(body)], axis=0)[:, None]
    m.P = m.P * (1 - k) + (S - N0 * 0.0015) * k; N1 = m.normals(); P = body.acc(at["POSITION"]).copy(); N = body.acc(at["NORMAL"]).copy()
    kd = {tuple(np.round(q, 5)): i for i, q in enumerate(body.P)}; n = 0
    for i, q in enumerate(P.astype(np.float64)):
        v = kd.get(tuple(np.round(q, 5)))
        if v is not None and k[v, 0] > 0: P[i] = m.P[v]; N[i] = N1[v]; n += 1
    for a, X in ((at["POSITION"], P), (at["NORMAL"], N)): b = X.astype(np.float32).tobytes(); raw[where(a):where(a) + len(b)] = b
    open(path, "wb").write(raw); print("[kit]", name, "chest pressed,", n, "points")


# ---- meshes -------------------------------------------------------------------------------

class Mesh:
    """Triangles with per-corner UVs: points P, faces F, corner coordinates UV (len(F), 3, 2)."""
    def __init__(self, P, F, UV=None):
        self.P, self.F, self.UV = np.asarray(P, float), np.asarray(F, int), UV
        self.W = None; self.hard = None      # hard: per vertex (roughness, metal)
        self.N = None                        # normals of its own (hair lies on a head's)

    def normals(self):
        n = np.cross(self.P[self.F[:, 1]] - self.P[self.F[:, 0]], self.P[self.F[:, 2]] - self.P[self.F[:, 0]])
        N = np.zeros_like(self.P)
        for k in range(3): np.add.at(N, self.F[:, k], n)
        return N / np.maximum(np.linalg.norm(N, axis=1), 1e-12)[:, None]

    def neighbours(self):
        e = np.concatenate([self.F[:, [0, 1]], self.F[:, [1, 2]], self.F[:, [2, 0]]])
        e = np.unique(np.sort(e, 1), axis=0)
        return np.concatenate([e, e[:, ::-1]])

    def average(self, X, e=None):
        e = self.neighbours() if e is None else e
        out, n = np.zeros_like(X), np.zeros(len(X))
        np.add.at(out, e[:, 0], X[e[:, 1]]); np.add.at(n, e[:, 0], 1)
        return out / np.maximum(n, 1)[(...,) + (None,) * (X.ndim - 1)]

    def rims(self):
        """The open edges, as loops of vertices."""
        e = np.concatenate([self.F[:, [0, 1]], self.F[:, [1, 2]], self.F[:, [2, 0]]])
        key = {}
        for a, b in e.tolist(): key[(a, b)] = 1
        nxt = {a: b for (a, b) in key if (b, a) not in key}
        loops, seen = [], set()
        for s in nxt:
            if s in seen: continue
            loop, v = [], s
            while v in nxt and v not in seen: seen.add(v); loop.append(v); v = nxt[v]
            if len(loop) > 8: loops.append(np.array(loop))
        return loops

    @staticmethod
    def join(parts):
        P, F, UV, W, H, n = [], [], [], [], [], 0
        for m in parts:
            P.append(m.P); F.append(m.F + n); n += len(m.P); UV.append(m.UV); W.append(m.W); H.append(m.hard)
        out = Mesh(np.concatenate(P), np.concatenate(F), np.concatenate(UV))
        if all(w is not None for w in W): out.W = np.concatenate(W)
        if all(h is not None for h in H): out.hard = np.concatenate(H)
        return out


def to_bm(P, F):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in np.asarray(P).tolist()]
    for f in np.asarray(F).tolist():
        try: bm.faces.new([vs[i] for i in f])
        except ValueError: pass
    bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    return bm


def from_bm(bm):
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.verts.index_update()
    m = Mesh([v.co[:] for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces])
    bm.free()
    return m


def to_object(m, name="tmp"):
    me = bpy.data.meshes.new(name); me.from_pydata(m.P.tolist(), [], m.F.tolist()); me.update()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    return ob


def evaluated(ob):
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()); me = ev.to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); ev.to_mesh_clear()
    return from_bm(bm)


def with_modifiers(m, *mods):
    """Mesh m through Blender modifiers: (type, {settings})…"""
    ob = to_object(m)
    for kind, opts in mods:
        mod = ob.modifiers.new(kind, kind)
        for k, v in opts.items(): setattr(mod, k, v)
    out = evaluated(ob)
    bpy.data.objects.remove(ob, do_unlink=True)
    return out


def covering(body, keep, cuts, finer=1):
    """The skin where keep (per vertex, 0..1) is over a half or near a cut, cut clean along
    planes: (point, normal pointing off the garment, which vertices it may cut)."""
    fine = keep > 0.5
    bm = to_bm(body.P, body.F[fine[body.F].any(1)])
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    bmesh.ops.join_triangles(bm, faces=bm.faces[:], angle_face_threshold=1.2, angle_shape_threshold=1.2)
    if finer: bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=finer, use_grid_fill=True, smooth=0.0)
    for point, normal, where in cuts:
        near = {v for v in bm.verts if where(np.array(v.co))}
        faces = [f for f in bm.faces if all(v in near for v in f.verts)]
        edges = {e for f in faces for e in f.edges}; verts = {v for f in faces for v in f.verts}
        bmesh.ops.bisect_plane(bm, geom=list(verts) + list(edges) + faces, dist=0.0012, plane_co=point, plane_no=normal, clear_outer=True)
    # Only the biggest piece: no scraps of fingers or ears beyond a cut.
    seen, best = set(), []
    for v in bm.verts:
        if v in seen: continue
        piece, stack = [], [v]; seen.add(v)
        while stack:
            a = stack.pop(); piece.append(a)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b not in seen: seen.add(b); stack.append(b)
        if len(piece) > len(best): best = piece
    best = set(best)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v not in best], context="VERTS")
    return from_bm(bm)


def pull_tight(body, m, off, rounds=40, hold=0.15):
    """Stretch fabric: as smooth as it goes while staying `off` outside the skin (bridges
    hollows, as lycra does). off: metres, one or per vertex. The open edges keep their line."""
    off = np.broadcast_to(np.asarray(off, float), (len(m.P),))
    start = m.P + m.normals() * off[:, None]; P = start.copy()
    e = m.neighbours(); rim = np.zeros(len(P), bool)
    for loop in m.rims(): rim[loop] = True
    for r in range(rounds):
        Q = m.average(P, e); P = np.where(rim[:, None], P, P + (Q - P) * 0.6)
        if r % 5 == 4 or r == rounds - 1:
            C, N, _t = body.nearest(P); d = ((P - C) * N).sum(1)
            far = np.linalg.norm(P - C, axis=1) > 0.06
            push = np.where(far, 0.0, np.maximum(off - d, 0.0)); P = P + N * push[:, None]
    m.P = P
    return m


def even_rims(m, rounds=14):
    """Open edges as scissors leave them: even along their line, the cloth beside them following."""
    e = m.neighbours(); ring = np.zeros(len(m.P)); was = m.P.copy()
    for l in m.rims():
        L = m.P[l]
        for _ in range(rounds): L = L * 0.5 + (np.roll(L, 1, 0) + np.roll(L, -1, 0)) * 0.25
        m.P[l] = L; ring[l] = 1.0
    move = m.P - was; held = ring > 0
    for _ in range(6): move = np.where(held[:, None], m.P - was, m.average(move, e) * 0.85)
    m.P = was + move
    return m


def level_rim(m, loop, waves=4, folds=8):
    """One open edge cut level: no ripple in its height shorter than a 1/waves of the way round;
    its folds in and out stay, down to 1/folds. The cloth near it follows."""
    L = m.P[loop]; seg = np.linalg.norm(np.roll(L, -1, 0) - L, axis=1); at = np.concatenate([[0], np.cumsum(seg)[:-1]]) / seg.sum() * 2 * np.pi; new = L.copy()
    for ax, top in ((0, folds), (1, waves), (2, folds)):
        B = np.stack([np.ones_like(at)] + [f(k * at) for k in range(1, top + 1) for f in (np.sin, np.cos)], 1); new[:, ax] = B @ np.linalg.lstsq(B * seg[:, None] ** 0.5, L[:, ax] * seg ** 0.5, rcond=None)[0]
    e = m.neighbours(); held = np.zeros(len(m.P), bool); held[loop] = True; fix = np.zeros_like(m.P); fix[loop] = new - L; move = fix.copy()
    for _ in range(10): move = np.where(held[:, None], fix, m.average(move, e) * 0.9)
    m.P = m.P + move
    return m


def hem(m, body, deep=0.007, which=lambda c: True):
    """Turn the open edges in: cloth has a thickness, and no one sees an edge thin as paper."""
    even_rims(m); N = m.normals(); P, F = [m.P], [m.F]; n = len(m.P)
    for loop in m.rims():
        mid = m.P[loop].mean(0)
        if not which(mid): continue
        L = m.P[loop]; k = len(loop)
        # Inward along the cloth (away from the open side), then a little under it.
        ring1 = L - N[loop] * 0.0022
        inside = np.stack([m.P[b] for b in loop]) * 0
        cen = m.average(m.P)[loop]; dirn = cen - L; dirn /= np.maximum(np.linalg.norm(dirn, axis=1), 1e-9)[:, None]
        ring2 = ring1 + dirn * deep - N[loop] * 0.0006
        P += [ring1, ring2]; a = np.arange(k); b = (a + 1) % k
        r1, r2 = n + a, n + k + a; n += 2 * k
        F.append(np.stack([loop[b], loop[a], r1[a]], 1)); F.append(np.stack([loop[b], r1[a], r1[b]], 1))
        F.append(np.stack([r1[b], r1[a], r2[a]], 1)); F.append(np.stack([r1[b], r2[a], r2[b]], 1))
    m.P, m.F = np.concatenate(P), np.concatenate(F)
    return m


def unwrap(m, label):
    """UVs: one island for each label (per face), flat and all at one scale. Returns texture
    lengths per metre."""
    ob = to_object(m); me = ob.data
    lab = label.tolist(); pair = {}
    for p in me.polygons:
        for k in p.edge_keys: pair.setdefault(k, []).append(lab[p.index])
    for e in me.edges:
        l = pair.get(tuple(sorted(e.vertices)), []); e.use_seam = len(l) == 2 and l[0] != l[1]
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    me.uv_layers.new(name="uv")
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.004)
    bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=False, margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = np.zeros(len(me.loops) * 2); me.uv_layers["uv"].uv.foreach_get("vector", uv)
    m.UV = uv.reshape(-1, 3, 2); m.UV[..., 1] = 1.0 - m.UV[..., 1]      # v runs down, as in glTF
    bpy.data.objects.remove(ob, do_unlink=True)
    a = np.linalg.norm(m.P[m.F[:, 1]] - m.P[m.F[:, 0]], axis=1).sum()
    return np.linalg.norm(m.UV[:, 1] - m.UV[:, 0], axis=1).sum() / a


# ---- pictures -----------------------------------------------------------------------------

class Paint:
    """A part's picture: arrays over the texels its triangles cover, by position on the body."""
    def __init__(self, m, size, extra=None):
        self.size = size; idx = np.full((size, size), -1, np.int64); bary = np.zeros((size, size, 3), np.float32)
        uv = m.UV * size - 0.5
        for t in range(len(m.F)):
            a, b, c = uv[t]; lo = np.floor(uv[t].min(0)).astype(int) - 1; hi = np.ceil(uv[t].max(0)).astype(int) + 2
            lo = np.maximum(lo, 0); hi = np.minimum(hi, size)
            if (hi <= lo).any(): continue
            xs, ys = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
            d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(d) < 1e-9: continue
            l0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / d
            l1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / d
            l2 = 1 - l0 - l1; ok = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
            idx[ys[ok], xs[ok]] = t; bary[ys[ok], xs[ok]] = np.stack([l0[ok], l1[ok], l2[ok]], -1)
        self.idx, self.bary, self.m = idx, bary, m; self.mask = idx >= 0
        self.P = self.at(m.P); self.N = self.at(m.normals())
        self.grey = np.ones((size, size)) * 0.9; self.tint = np.ones((size, size)); self.h = np.zeros((size, size))
        self.rgb = None

    def at(self, X):
        t = np.maximum(self.idx, 0); f = self.m.F[t]
        if X.ndim == 1: X = X[:, None]
        return sum(X[f[..., k]] * self.bary[..., k][..., None] for k in range(3))

    def panel(self, mask, grey, tint=None):
        self.grey = self.grey * (1 - mask) + grey * mask
        if tint is not None: self.tint = self.tint * (1 - mask) + tint * mask

    def seam(self, d, dark=0.72, stitch=True, along=None):
        """A seam where d (metres) is 0: a groove, and a row of stitches each side."""
        near = line(d, 0.0009, 0.0012)
        self.grey *= 1 - (1 - dark) * near; self.h -= near * 0.0009
        puff = np.exp(-(d / 0.006) ** 2) * (1 - near); self.h += puff * 0.0006
        if stitch and along is not None:
            row = line(np.abs(d) - 0.0042, 0.0005, 0.0007) * (np.mod(along, 0.0042) < 0.0028)
            self.grey *= 1 - 0.22 * row; self.h -= row * 0.0004

    def spread(self, X, rounds=10):
        """Past the islands' edges: what is beside them, so mipmaps do not bleed."""
        X = X.copy(); have = self.mask.copy()
        for _ in range(rounds):
            s, n = np.zeros_like(X), np.zeros(have.shape)
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, -1), (1, -1), (-1, 1)):
                h = np.roll(have, (dy, dx), (0, 1)); v = np.roll(X, (dy, dx), (0, 1))
                s += v * (h[..., None] if X.ndim == 3 else h); n += h
            new = ~have & (n > 0); d = np.maximum(n, 1)
            X[new] = (s / (d[..., None] if X.ndim == 3 else d))[new]; have |= new
        if X.ndim == 3: X[~have] = X[have].mean(0)
        else: X[~have] = X[have].mean()
        return X

    def save(self, name, per_metre, strength=1.0):
        rgb = self.rgb if self.rgb is not None else np.repeat(self.grey[..., None], 3, 2)
        rgba = self.spread(np.concatenate([rgb, self.tint[..., None]], -1))
        save_png(os.path.join(MH, "textures", name + ".png"), rgba)
        px = per_metre * self.size; h = self.spread(self.h)
        dy, dx = np.gradient(h * px * strength)
        n = np.stack([-dx, dy, np.ones_like(h)], -1); n[~self.mask] = (0, 0, 1)
        n /= np.linalg.norm(n, axis=-1)[..., None]
        save_png(os.path.join(MH, "textures", name + "_n.png"), np.concatenate([n * 0.5 + 0.5, np.ones_like(h)[..., None]], -1))


def save_png(path, rgba):
    import zlib
    h, w = rgba.shape[:2]; a = np.clip(rgba * 255 + 0.5, 0, 255).astype(np.uint8)
    if (a[..., 3] == 255).all(): a = a[..., :3]
    c = a.shape[2]; raw = np.zeros((h, 1 + w * c), np.uint8); raw[:, 0] = 1       # each pixel less the one before it
    f = a.reshape(h, w * c).astype(np.int16); f[:, c:] -= a.reshape(h, w * c)[:, :-c].astype(np.int16); raw[:, 1:] = f.astype(np.uint8)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6 if c == 4 else 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw.tobytes(), 9)) + chunk(b"IEND", b""))


def noise(P, scale, seed=0):
    """Soft 3D value noise, 0..1, at points P (metres), blobs about `scale` across."""
    q = P / scale + seed * 17.3; i = np.floor(q).astype(np.int64); f = q - i; f = f * f * (3 - 2 * f); out = 0
    def rnd(a, b, c):
        h = (a * 374761393 + b * 668265263 + c * 2147483647 + seed * 974711) & 0xFFFFFFFF
        h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
        return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * (f[..., 2] if dz else 1 - f[..., 2])
                out = out + w * rnd(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz)
    return out


# ---- writing ------------------------------------------------------------------------------

def write_glb(body, part, m):
    """The part on the body's own skeleton (its very joints and bind poses)."""
    W = m.W; top = np.argsort(-W, 1)[:, :4]; w = np.take_along_axis(W, top, 1); w /= np.maximum(w.sum(1), 1e-9)[:, None]
    N = m.normals() if m.N is None else m.N
    # A vertex for each corner with its own UV.
    flat = m.F.reshape(-1); uv = m.UV.reshape(-1, 2)
    key = np.concatenate([flat[:, None], np.round(uv * 65536).astype(np.int64)], 1)
    _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
    v = flat[first]; idx = back.reshape(-1).astype(np.uint32)
    uv2 = m.hard[v] if m.hard is not None else np.tile([0.0, 1.0], (len(v), 1))
    data = [(m.P[v].astype(np.float32), "VEC3", 5126), (N[v].astype(np.float32), "VEC3", 5126), (uv[first].astype(np.float32), "VEC2", 5126),
            (uv2.astype(np.float32), "VEC2", 5126), (top[v].astype(np.uint16), "VEC4", 5123), (w[v].astype(np.float32), "VEC4", 5126),
            (idx, "SCALAR", 5125), (body.ibm.astype(np.float32), "MAT4", 5126)]
    blob, views, accs = b"", [], []
    for i, (a, t, ct) in enumerate(data):
        blob += b"\0" * (-len(blob) % 4); raw = a.tobytes()
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw)}); blob += raw
        acc = {"bufferView": i, "componentType": ct, "count": a.size if t == "SCALAR" else len(a), "type": t}
        if i == 0: acc["min"], acc["max"] = a.min(0).tolist(), a.max(0).tolist()
        accs.append(acc)
    blob += b"\0" * (-len(blob) % 4)
    # The nodes as the body has them, its meshes swapped for this one.
    nodes = [dict(n) for n in body.j["nodes"]]; mine = [i for i, n in enumerate(nodes) if "mesh" in n]; keep = mine[0]
    nodes[keep] = {"name": part, "mesh": 0, "skin": 0}
    order = [i for i in range(len(nodes)) if i not in mine[1:]]; new = {o: k for k, o in enumerate(order)}
    out = []
    for i in order:
        n = nodes[i]
        if "children" in n: n["children"] = [new[c] for c in n["children"] if c in new]
        out.append(n)
    skin = dict(body.j["skins"][0]); skin["joints"] = [new[k] for k in skin["joints"]]; skin["inverseBindMatrices"] = 7
    if "skeleton" in skin: skin["skeleton"] = new[skin["skeleton"]]
    sc = dict(body.j["scenes"][body.j.get("scene", 0)]); sc["nodes"] = [new[k] for k in sc["nodes"] if k in new]
    j = {"asset": {"version": "2.0", "generator": "groove build_kit"}, "scene": 0, "scenes": [sc], "nodes": out, "skins": [skin],
         "meshes": [{"name": part, "primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2, "TEXCOORD_1": 3, "JOINTS_0": 4, "WEIGHTS_0": 5}, "indices": 6}]}],
         "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    js = json.dumps(j, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    path = os.path.join(MH, body.name, part + ".glb")
    open(path, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob)
    print("[kit]", body.name, part, "verts", len(v), "triangles", len(m.F), os.path.getsize(path) // 1024, "KB", flush=True)


def finish_cloth(body, part, m, smooth_weights=3):
    W = body.weights(m.P); e = m.neighbours()
    for _ in range(smooth_weights): W = W * 0.5 + m.average(W, e) * 0.5
    m.W = W
    write_glb(body, part, m)


# ---- clothes ------------------------------------------------------------------------------

def unit(v): return np.asarray(v, float) / np.linalg.norm(v)


def torso_z(body, y):
    """The middle of the trunk, front to back, at height y."""
    ys = [body.bone[b][1] for b in ("pelvis", "spine_03", "neck_01")]
    return np.interp(y, ys, [body.bone["pelvis"][2] + 0.01, body.bone["spine_03"][2] + 0.035, body.bone["neck_01"][2]])


def top_shell(body, sleeve, neck_up, hem_front, hem_back, finer=1):
    """The skin a top covers, cut at the sleeves (0..1 along the upper arm), the neck and the hem."""
    B = body.bone; arm = body.limb(["upperarm", "lowerarm", "hand", "index", "middle", "ring", "pinky", "thumb"])
    hip = B["thigh_l"][1]; cuts = []
    for s, sg in (("l", 1), ("r", -1)):
        a, b = B["upperarm_" + s], B["lowerarm_" + s]
        cuts.append((a + (b - a) * sleeve, unit(b - a), lambda p, sg=sg, x=abs(a[0]), y=b[1]: p[0] * sg > x - 0.03 and p[1] > y - 0.07))
    n = B["neck_01"]
    cuts.append((n + np.array([0, neck_up, 0.0]), unit([0, 1.0, 0.42]), lambda p: abs(p[0]) < 0.14 and p[1] > n[1] - 0.12))
    zf, zb = 0.13, -0.10
    cuts.append((np.array([0, hip + hem_front, zf]), -unit([0, zf - zb, -(hem_front - hem_back)]), lambda p: p[1] < hip + 0.16 and abs(p[0]) < 0.27))
    low = (body.P[:, 1] > hip - 0.1) & (body.P[:, 1] < B["head"][1] + 0.02)
    keep = np.where(low, 1.0, 0.0) * (body.P[:, 1] > hip - 0.08)
    return covering(body, keep, cuts, finer)


def top_labels(body, m):
    c = m.P[m.F].mean(1); B = body.bone; lab = np.zeros(len(c), int)
    lab[c[:, 2] < torso_z(body, c[:, 1])] = 1
    for k, s in enumerate("lr"):
        a, b = B["upperarm_" + s], B["lowerarm_" + s]; d = unit(b - a); t = (c - a) @ d; sg = 1 if s == "l" else -1
        on = (t > 0.02) & (c[:, 0] * sg > abs(a[0]) - 0.035)
        up = unit(np.cross(d, [0, 0, 1.0]) * sg); side = ((c - a) @ up) > 0
        lab[on] = 2 + 2 * k + side[on]
    return lab


def along_arm(body, P):
    """(metres down the upper arm, how much of an arm this is)."""
    B = body.bone; s = np.where(P[..., 0] > 0, 1.0, -1.0)
    a, b = B["upperarm_l"], B["lowerarm_l"]; d = unit(b - a); Q = P.copy(); Q[..., 0] = np.abs(Q[..., 0])
    return (Q - a) @ d, np.linalg.norm(b - a), s


def arm_of(body, m, p):
    """How much each texel belongs to an arm."""
    ids = [i for i, n in enumerate(body.joints) if n.startswith(("upperarm", "lowerarm", "hand"))]
    return p.at(m.W[:, ids].sum(1))[..., 0]


def over_chest(body, m, rounds):
    """Cloth lies over the chest in one soft curve, not round every point of it."""
    near = np.min([np.linalg.norm(m.P - b, axis=1) for b in bust_points(body)], axis=0); k = (1 - smooth(0.03, 0.085, near))[:, None]; e = m.neighbours()
    for _ in range(rounds): m.P = m.P * (1 - 0.6 * k) + m.average(m.P, e) * 0.6 * k


def jersey_fit(body):
    """XC race jersey: lycra, full zip, stand collar, gripper hem and cuffs, three back pockets."""
    m = top_shell(body, 0.74, 0.030, 0.05, -0.03)
    pull_tight(body, m, 0.0055, 90); over_chest(body, m, 14)
    B = body.bone; hip = B["thigh_l"][1]
    # The pockets stand off a little, as if there is a bar in them.
    z = m.P[:, 2] - torso_z(body, m.P[:, 1]); back = smooth(0.03, 0.07, -z) * smooth(hip + 0.02, hip + 0.06, m.P[:, 1]) * (1 - smooth(hip + 0.15, hip + 0.17, m.P[:, 1])) * (1 - smooth(0.09, 0.12, np.abs(m.P[:, 0])))
    m.P += m.normals() * (back * 0.006)[:, None]
    hem(m, body)
    d = unwrap(m, top_labels(body, m)); finish_cloth(body, "top_xc", m)
    p = Paint(m, 1024); P = p.P; x, y, zz = P[..., 0], P[..., 1], P[..., 2]; zc = torso_z(body, y); front = smooth(-0.01, 0.01, zz - zc)
    t, L, _s = along_arm(body, P); aw = arm_of(body, m, p); sleeve = smooth(-0.003, 0.003, t - 0.02) * (aw > 0.25)
    p.grey[:] = 0.9 - 0.05 * noise(P, 0.05)
    ang = np.degrees(np.arctan2(np.abs(x), zz - zc))                        # 0 the breastbone, 180 the spine
    sh = B["upperarm_l"]
    # Dark mesh panels: the sides, widening to the back, and under the arms.
    edge_f = 62 + 14 * smooth(hip, sh[1] - 0.05, y); edge_b = 128
    arm_d = 0.12 * (np.pi / 180)
    side = smooth(-1.2, 1.2, ang - edge_f) * smooth(-1.2, 1.2, edge_b - ang) * (1 - sleeve) * (1 - smooth(sh[1] - 0.035, sh[1] - 0.025, y))
    p.panel(side, 0.34)
    # A chest band a shade off, with a fine bright rule under it.
    yb = y - (sh[1] - 0.115) - 0.25 * np.abs(x)
    band = smooth(-0.022, -0.021, yb) * smooth(-0.022, -0.021, -yb) * (1 - side) * (1 - sleeve)
    p.panel(band, 0.55)
    rule = line(yb + 0.030, 0.0018) * (1 - side) * (1 - sleeve); p.panel(rule, 0.95, 0.0)
    # Cuffs and hem: elastic grippers.
    cuff = smooth(-0.001, 0.001, t - (L * 0.74 - 0.032)) * sleeve; p.panel(cuff, 0.34)
    p.panel(line(t - (L * 0.74 - 0.036), 0.0016) * sleeve, 0.95, 0.0)
    hy = hip + np.interp(zz, [-0.10, 0.13], [-0.03, 0.05]); gr = (1 - smooth(hy + 0.019, hy + 0.021, y)) * (1 - sleeve)
    p.panel(gr, 0.3); p.h += gr * 0.0002 * np.sin(y * 2 * np.pi / 0.004)
    # Collar.
    n = B["neck_01"]; nn = unit([0, 1.0, 0.42]); dc = (P - (n + np.array([0, 0.030, 0]))) @ nn + 0.030; nk = np.hypot(x, zz - n[2]) < 0.10
    collar = smooth(-0.001, 0.001, dc) * nk; p.panel(collar, 0.34); p.seam(np.where(nk, dc, 1), stitch=False)
    # Seams: the panels', the armholes, the shoulders.
    rad = np.hypot(x, zz - zc)
    for e in (edge_f, edge_b): p.seam(np.where((sleeve < 0.5) & (y < sh[1] - 0.03), np.radians(ang - e) * rad, 1.0), along=y)
    p.seam(np.where((np.abs(x) > 0.1) & (aw > 0.15), t - 0.02, 1.0), along=zz)
    # The zip, top to bottom, its teeth, garage and a puller.
    f = (front > 0.5) & (sleeve < 0.5)
    tape = np.where(f, line(x, 0.0055), 0); p.panel(tape, 0.12, 0.3); p.h += tape * 0.0008
    teeth = np.where(f, line(x, 0.0018), 0); p.panel(teeth * (np.mod(y, 0.003) < 0.0017), 0.45, 0.0); p.h += teeth * 0.0008 * (np.mod(y, 0.003) < 0.0017)
    top_y = n[1] - 0.005
    pull = np.where(f, line(x, 0.0030) * smooth(top_y - 0.020, top_y - 0.019, y) * smooth(-top_y, -top_y + 0.001, -y), 0); p.panel(pull, 0.7, 0.0); p.h += pull * 0.0016
    # Three back pockets: their top hem, and the seams between.
    bk = (front < 0.5) & (ang > edge_b)
    ty = hip + 0.165 - 0.35 * np.clip(np.abs(x) - 0.045, 0, 1)
    inp = np.where(bk & (y < ty), 1.0, 0.0); p.panel(inp * (1 - gr), 0.78)
    for v in (x - 0.045, x + 0.045): p.seam(np.where(bk & (y < ty) & (y > hy + 0.02), v, 1.0), along=y)
    lip = np.where(bk, line(y - ty + 0.006, 0.006), 0); p.panel(lip, 0.36); p.h += lip * 0.0010
    p.panel(np.where(bk, line(x, 0.022) * line(y - (hip + 0.045), 0.003), 0), 0.98, 0.0)      # a reflective tab
    p.save("kit_xc_%s" % body.name, d, 1.4)
    return {"tex": "textures/kit_xc_%s.png" % body.name, "normal": "textures/kit_xc_%s_n.png" % body.name, "weave": round(1 / d / 0.012, 1)}


def drape(body, m, pin, frames=45, mass=0.18, shrink=0.0, bend=0.06, tension=18.0):
    """Hang loose cloth on the body: Blender's cloth, held where pin (0..1) is."""
    scene = bpy.context.scene; scene.gravity = (0, -9.81, 0); scene.frame_start = 1; scene.frame_end = frames
    col = to_object(Mesh(body.P, body.F), "body"); c = col.modifiers.new("c", "COLLISION")
    col.collision.thickness_outer = 0.003; col.collision.cloth_friction = 12
    ob = to_object(m, "cloth"); g = ob.vertex_groups.new(name="pin")
    for i, w in enumerate(pin): 
        if w > 0: g.add([i], float(w), "REPLACE")
    cl = ob.modifiers.new("cloth", "CLOTH"); s = cl.settings
    s.quality = 8; s.mass = mass; s.tension_stiffness = tension; s.compression_stiffness = tension; s.shear_stiffness = 4; s.bending_stiffness = bend
    s.vertex_group_mass = "pin"; s.pin_stiffness = 1.0; s.shrink_min = shrink; s.air_damping = 3
    cl.collision_settings.distance_min = 0.003; cl.collision_settings.use_self_collision = False; cl.collision_settings.collision_quality = 3
    cl.point_cache.frame_start = 1; cl.point_cache.frame_end = frames
    for f in range(1, frames + 1): scene.frame_set(f)
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()); me = ev.to_mesh()
    P = np.zeros(len(me.vertices) * 3); me.vertices.foreach_get("co", P); ev.to_mesh_clear(); P = P.reshape(-1, 3)
    for o in (ob, col): bpy.data.objects.remove(o, do_unlink=True)
    scene.frame_set(1)
    print("[kit] draped, moved up to", round(float(np.linalg.norm(P - m.P, axis=1).max()), 3), flush=True)
    m.P = P
    # Nowhere inside the skin.
    for _ in range(3):
        C, N, _t = body.nearest(m.P); d = ((m.P - C) * N).sum(1); near = np.linalg.norm(m.P - C, axis=1) < 0.04
        m.P = m.P + N * np.where(near, np.maximum(0.004 - d, 0), 0)[:, None]
    return m


def jersey_loose(body):
    """Trail jersey: boxy and light, raglan sleeves to the elbow, a tail longer than the front."""
    m = top_shell(body, 0.93, -0.004, -0.005, -0.055)
    B = body.bone; hip = B["thigh_l"][1]; sh = B["upperarm_l"]
    pull_tight(body, m, 0.006, 90)
    t, L, sg = along_arm(body, m.P); N = m.normals()
    low = 1 - smooth(hip + 0.05, sh[1] - 0.02, m.P[:, 1])
    ease = 0.010 + 0.016 * low; arm = smooth(0.0, 0.10, t) * (np.abs(m.P[:, 0]) > abs(sh[0]) - 0.04)
    ease = np.where(arm > 0, 0.010 + 0.022 * arm, ease)
    near_neck = smooth(0.0, 0.07, np.linalg.norm((m.P - B["neck_01"]) * [1, 1, 1], axis=1) - 0.075); m.P = m.P + N * (ease * near_neck)[:, None]
    # Straight down from the chest and seat, not back in at the waist.
    e = m.neighbours(); rim = np.zeros(len(m.P), bool)
    for l in m.rims(): rim[l] = True
    for _ in range(25): m.P = np.where(rim[:, None], m.P, m.P * 0.5 + m.average(m.P, e) * 0.5)
    neck_rim = min(m.rims(), key=lambda l: abs(m.P[l].mean(0)[0]) * 10 - m.P[l].mean(0)[1]); dn = np.min(np.linalg.norm(m.P[:, None] - m.P[neck_rim][None, ::3], axis=2), 1)
    drape(body, m, 1 - smooth(0.012, 0.03, dn))
    over_chest(body, m, 30)
    for l in m.rims(): level_rim(m, l, 3 if abs(m.P[l].mean(0)[0]) < 0.05 else 2, 7)
    neck = m.P[max((l for l in m.rims() if abs(m.P[l].mean(0)[0]) < 0.05), key=lambda l: m.P[l].mean(0)[1])].copy()
    hem(m, body, 0.010)
    d = unwrap(m, top_labels(body, m)); finish_cloth(body, "top_trail", m, 6)
    p = Paint(m, 1024); P = p.P; x, y, zz = P[..., 0], P[..., 1], P[..., 2]; zc = torso_z(body, y)
    t, L, _s = along_arm(body, P); aw = arm_of(body, m, p); t = np.where(aw > 0.2, t, -1.0); front = zz > zc
    p.grey[:] = 0.90 - 0.10 * noise(P, 0.0035, 1) - 0.05 * noise(P, 0.04, 2)          # heathered yarn
    # Raglan: a line from the collar to the armpit, the sleeve beyond it darker.
    n = B["neck_01"]; ax = np.abs(x); a0 = np.array([0.060, n[1] - 0.020]); a1 = np.array([abs(sh[0]) - 0.030, sh[1] - 0.10])
    dv = unit(a1 - a0); dr = (ax - a0[0]) * -dv[1] + (y - a0[1]) * dv[0]
    on = y > a1[1] - 0.06; rag = smooth(-0.001, 0.001, dr) * on
    p.panel(np.where((t > 0.10) & (aw > 0.6), 1.0, rag), 0.50)
    p.seam(np.where((y > a1[1] - 0.01) & (t < 0.10), dr, 1.0), along=y)
    ang = np.degrees(np.arctan2(ax, zz - zc)); rad = np.hypot(x, zz - zc)
    p.seam(np.where((y < a1[1]) & (t < 0.05), np.radians(ang - 96) * rad, 1.0), along=y)
    # Collar rib, hems with a double stitch.
    dc = 0.021 - p.at(np.min(np.linalg.norm(m.P[:, None] - neck[None], axis=2), 1))[..., 0]; nk = np.hypot(x, zz - n[2]) < 0.105
    col = smooth(-0.0008, 0.0008, dc) * nk; p.panel(col, 0.34); p.h += col * 0.0003 * np.sin(np.arctan2(x, zz - n[2]) * 120); p.seam(np.where(nk, dc, 1.0), stitch=False)
    hy = m.P[:, 1]; rims = [m.P[l] for l in Mesh(m.P, m.F).rims()]
    hemd = np.interp(zz, [-0.10, 0.13], [0.0, 0.05]) + hip - 0.055
    cuffd = L * 0.93 - t
    for dd, where in ((cuffd - 0.02, t > 0.08), (cuffd - 0.016, t > 0.08)):
        st = np.where(where, line(dd, 0.0005, 0.0007), 0) * (np.mod(P @ np.array([0.3, 0.1, 1.0]), 0.004) < 0.0027); p.grey *= 1 - 0.3 * st; p.h -= st * 0.0005
    # A small woven tab at the hem, and a zipped pocket at the side seam.
    tab = np.where(front & (t < 0), line(x - 0.085, 0.008) * line(y - (hip + 0.055), 0.0055), 0); p.panel(tab, 0.85, 0.0); p.h += tab * 0.0006
    zi = np.where(~front & (t < 0), line(x + 0.075, 0.0035) * line(y - (hip + 0.09), 0.055), 0); p.panel(zi, 0.10, 0.2); p.h += zi * 0.0008
    p.save("kit_trail_%s" % body.name, d, 1.4)
    return {"tex": "textures/kit_trail_%s.png" % body.name, "normal": "textures/kit_trail_%s_n.png" % body.name, "weave": round(1 / d / 0.012, 1)}


def bottom_shell(body, leg, waist, finer=1):
    B = body.bone; hip = B["thigh_l"][1]; cuts = []
    for s, sg in (("l", 1), ("r", -1)):
        a, b = B["thigh_" + s], B["calf_" + s]; d = unit((b - a) * [0.35, 1, 1])
        cuts.append((a + (b - a) * leg, d, lambda p, sg=sg: p[0] * sg > 0.0 and p[1] < hip - 0.06))
    cuts.append((np.array([0, hip + waist, 0.0]), unit([0, 1.0, 0.10]), lambda p: p[1] > hip and abs(p[0]) < 0.25))
    arm = body.limb(["upperarm", "lowerarm", "hand", "index", "middle", "ring", "pinky", "thumb"])
    keep = ((body.P[:, 1] < hip + waist + 0.08) & (body.P[:, 1] > B["calf_l"][1] - 0.08) & (arm < 0.3)).astype(float)
    return covering(body, keep, cuts, finer)


def leg_at(body, P):
    """(metres down the thigh, its length, distance in front of the leg's middle, outward of it)."""
    a, b = body.bone["thigh_l"], body.bone["calf_l"]; d = b - a; L = np.linalg.norm(d); d = d / L
    Q = P.copy(); Q[..., 0] = np.abs(Q[..., 0]); r = Q - a; t = r @ d; off = r - t[..., None] * d
    return t, L, off[..., 2], off[..., 0]


def bottom_labels(body, m):
    c = m.P[m.F].mean(1); t, L, fr, out = leg_at(body, c); hip = body.bone["thigh_l"][1]
    return (fr < 0).astype(int) + 2 * (c[:, 0] > 0).astype(int)


def bibs(body):
    """Bib shorts: lycra to above the knee, panelled, with wide grippers. (Straps and top are under the jersey.)"""
    m = bottom_shell(body, 0.66, 0.16)
    pull_tight(body, m, 0.0032, 60); hem(m, body)
    d = unwrap(m, bottom_labels(body, m)); finish_cloth(body, "bottom_bib", m)
    p = Paint(m, 1024); P = p.P; x, y = P[..., 0], P[..., 1]; t, L, fr, out = leg_at(body, P); hip = body.bone["thigh_l"][1]
    p.grey[:] = 0.82 - 0.05 * noise(P, 0.05)
    ang = np.degrees(np.arctan2(out, fr)); rad = np.hypot(out, fr); leg = t > 0.05
    side = smooth(-2, 2, ang - 58) * smooth(-2, 2, 122 - ang) * (leg | (y < hip + 0.12)); p.panel(side, 0.58)
    for e in (58, 122): p.seam(np.where(y < hip + 0.13, np.radians(ang - e) * rad, 1.0), along=y)
    inner = np.where(t > 0.02, np.radians(np.abs(ang) - 140) * rad, 1.0); p.seam(np.where(ang < 0, inner, 1.0), along=y)
    g = smooth(-0.001, 0.001, t - (0.66 * L - 0.058)); p.panel(g, 0.66); p.seam(t - (0.66 * L - 0.058), stitch=False)
    p.h += g * 0.00035 * np.sin(t * 2 * np.pi / 0.0045)
    p.panel(line(t - (0.66 * L - 0.050), 0.0014), 0.95, 0.0)
    p.panel(line(t - (0.66 * L - 0.030), 0.011) * line(np.radians(ang - 90) * rad, 0.003), 0.95, 0.0)      # a reflective tab
    p.seam(np.where((np.abs(x) < 0.05) & (y > hip - 0.06), x, 1.0), along=y)
    p.save("kit_bib_%s" % body.name, d, 1.4)
    return {"tex": "textures/kit_bib_%s.png" % body.name, "normal": "textures/kit_bib_%s_n.png" % body.name, "weave": round(1 / d / 0.010, 1)}


def baggies(body):
    """Trail shorts: loose to the knee, a stretch yoke, zipped pockets, a popper and tabs at the waist."""
    m = bottom_shell(body, 0.90, 0.105)
    pull_tight(body, m, 0.006, 60)
    hip = body.bone["thigh_l"][1]; t, L, fr, out = leg_at(body, m.P); N = m.normals()
    ease = 0.004 + 0.030 * smooth(-0.03, 0.22, t); sgn = np.where(m.P[:, 0] >= 0, 1.0, -1.0); ax = np.abs(m.P[:, 0])
    Q = m.P + N * ease[:, None]
    inner = t > 0.03; lim = 0.004 + 0.02 * smooth(0.05, 0.2, t)      # the legs never cross in the middle
    Q[:, 0] = np.where(inner & (ax > 0.003), sgn * np.maximum(np.abs(np.where(np.sign(Q[:, 0]) == sgn, Q[:, 0], 0)), np.minimum(lim, ax)), Q[:, 0]); m.P = Q
    e = m.neighbours(); rim = np.zeros(len(m.P), bool)
    for l in m.rims(): rim[l] = True
    for _ in range(12): m.P = np.where(rim[:, None], m.P, m.P * 0.5 + m.average(m.P, e) * 0.5)
    drape(body, m, smooth(hip + 0.055, hip + 0.085, m.P[:, 1]), mass=0.28, bend=0.25)
    hem(m, body, 0.012)
    d = unwrap(m, bottom_labels(body, m)); finish_cloth(body, "bottom_trail", m, 6)
    p = Paint(m, 1024); P = p.P; x, y, zz = P[..., 0], P[..., 1], P[..., 2]; ax = np.abs(x); t, L, fr, out = leg_at(body, P)
    p.grey[:] = 0.88 - 0.05 * noise(P, 0.03, 4) - 0.03 * noise(P, 0.004, 5); front = np.where(y > hip - 0.07, zz > torso_z(body, y) + 0.01, fr > 0)
    ang = np.degrees(np.arctan2(out, fr)); rad = np.hypot(out, fr)
    wb = smooth(hip + 0.066, hip + 0.068, y); p.panel(wb, 0.62); p.seam(y - (hip + 0.067), along=x)
    yoke = np.where(~front, smooth(-0.001, 0.001, y - (hip + 0.012) + 0.18 * (ax - 0.05)), 0) * (1 - wb); p.panel(yoke, 0.55)
    p.seam(np.where(~front, y - (hip + 0.012) + 0.18 * (ax - 0.05), 1.0), along=x)
    p.seam(np.where(y < hip + 0.066, np.radians(ang - 92) * rad, 1.0), along=y)
    p.seam(np.where((ang < -60) & (t > 0.10), np.radians(ang + 100) * rad, 1.0), along=y)
    p.seam(np.where((ax < 0.04) & (y > hip - 0.07), x, 1.0), along=y)
    # Fly and popper.
    p.seam(np.where(front & (y > hip - 0.03) & (y < hip + 0.066), x - 0.028, 1.0), along=y, dark=0.85)
    pop = np.hypot(x, y - (hip + 0.086)); pp = np.where(front, 1 - smooth(0.0065, 0.0072, pop), 0); p.panel(pp, 0.5, 0.0); p.h += pp * 0.0015
    tabm = np.where(np.abs(ang - 70) < 16, line(y - (hip + 0.085), 0.007), 0) * (t < 0.0); p.panel(tabm, 0.3); p.h += tabm * 0.0010
    # Zips: two hand pockets aslant, one on the thigh.
    sl = np.radians(ang - 66) * rad; pz = np.where(front, line(sl + 0.45 * (y - (hip - 0.0)), 0.0032) * line(y - (hip - 0.002), 0.055), 0); p.panel(pz, 0.12, 0.2); p.h += pz * 0.0012
    th = np.where((x > 0), line(np.radians(ang - 74) * rad, 0.0032) * line(t - L * 0.56, 0.065), 0); p.panel(th, 0.12, 0.2); p.h += th * 0.0012
    p.panel(np.where(x > 0, line(np.radians(ang - 74) * rad, 0.0028) * line(t - L * 0.56 + 0.058, 0.007), 0), 0.75, 0.0)
    # Hem: double stitched, and laser-cut vents inside the thigh.
    for k in (0.020, 0.024): 
        st = line(t - (0.90 * L - k), 0.0005, 0.0007) * (np.mod(np.radians(ang) * rad, 0.004) < 0.0027); p.grey *= 1 - 0.3 * st; p.h -= st * 0.0005
    gx, gy = np.mod(np.radians(ang) * rad, 0.009) - 0.0045, np.mod(t, 0.009) - 0.0045
    hole = np.where((np.abs(ang + 95) < 20) & (np.abs(t - L * 0.5) < 0.07), 1 - smooth(0.0014, 0.0022, np.hypot(gx, gy)), 0); p.panel(hole, 0.15); p.h -= hole * 0.0008
    p.save("kit_shorts_%s" % body.name, d, 1.4)
    return {"tex": "textures/kit_shorts_%s.png" % body.name, "normal": "textures/kit_shorts_%s_n.png" % body.name, "weave": round(1 / d / 0.008, 1)}


# ---- hard things ----------------------------------------------------------------------------

def tube(path, radius, sides=10, caps=True):
    path = np.asarray(path, float); r = np.broadcast_to(np.asarray(radius, float), (len(path),)); P, F = [], []
    T = np.gradient(path, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]; up = np.array([0.13, 1.0, 0.07])
    for k, (c, t) in enumerate(zip(path, T)):
        a = unit(np.cross(t, up)); b = np.cross(t, a); up = -np.cross(t, a) if k else up
        an = np.arange(sides) * 2 * np.pi / sides; P.append(c + (np.cos(an)[:, None] * a + np.sin(an)[:, None] * b) * r[k])
    for k in range(len(path) - 1):
        for i in range(sides):
            j = (i + 1) % sides; A, B, C, D = k * sides + i, k * sides + j, (k + 1) * sides + i, (k + 1) * sides + j; F += [[A, C, B], [B, C, D]]
    P = np.concatenate(P)
    if caps:
        n = len(P); P = np.concatenate([P, path[:1], path[-1:]]); e = (len(path) - 1) * sides
        for i in range(sides): j = (i + 1) % sides; F += [[n, i, j], [n + 1, e + j, e + i]]
    return outward(Mesh(P, F))


def outward(m):
    """Faces turned so a closed mesh's volume is positive."""
    a, b, c = (m.P[m.F[:, k]] - m.P.mean(0) for k in range(3))
    if (a * np.cross(b, c)).sum() < 0: m.F = m.F[:, ::-1].copy()
    return m


def slab(top, normal, thick):
    """A closed sheet from a grid of points (rows, cols, 3): `thick` deep against its normals."""
    R, C = top.shape[:2]; P = np.concatenate([top.reshape(-1, 3), (top - normal * thick).reshape(-1, 3)]); n = R * C; F = []
    for r in range(R - 1):
        for c in range(C - 1):
            a, b, d, e = r * C + c, r * C + c + 1, (r + 1) * C + c, (r + 1) * C + c + 1
            F += [[a, d, b], [b, d, e], [n + a, n + b, n + d], [n + b, n + e, n + d]]
    rim = [c for c in range(C)] + [r * C + C - 1 for r in range(1, R)] + [(R - 1) * C + c for c in range(C - 2, -1, -1)] + [r * C for r in range(R - 2, 0, -1)]
    for a, b in zip(rim, rim[1:] + rim[:1]): F += [[a, b, n + a], [b, n + b, n + a]]
    return outward(Mesh(P, F))


def ribbon(path, normals, width, thick=0.0012):
    path, normals = np.asarray(path, float), np.asarray(normals, float); T = np.gradient(path, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]
    s = np.cross(T, normals); s /= np.linalg.norm(s, axis=1)[:, None]
    return slab(np.stack([path + s * width * 0.5, path, path - s * width * 0.5], 1), np.stack([normals] * 3, 1), thick)


def curve(pts, n):
    """A smooth line through points."""
    p = np.asarray(pts, float); p = np.concatenate([[2 * p[0] - p[1]], p, [2 * p[-1] - p[-2]]]); out = []
    for t in np.linspace(0, len(pts) - 1 - 1e-9, n):
        i = int(t); f = t - i; a, b, c, d = p[i:i + 4]; out.append(0.5 * ((2 * b) + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f * f + (3 * b - a - 3 * c + d) * f ** 3))
    return np.array(out)


def made(m, rough, metal=0.0):
    m.hard = np.tile([rough, metal], (len(m.P), 1)).astype(float); return m


def box_uv(m):
    """Flat islands for hard things."""
    ob = to_object(m); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.006); bpy.ops.object.mode_set(mode="OBJECT")
    uv = np.zeros(len(ob.data.loops) * 2); ob.data.uv_layers.active.uv.foreach_get("vector", uv); m.UV = uv.reshape(-1, 3, 2); m.UV[..., 1] = 1 - m.UV[..., 1]
    bpy.data.objects.remove(ob, do_unlink=True); return m


def patch_uv(m, u0, v0, u1, v1):
    """Everything in one small flat patch of the picture (a part all of one colour)."""
    lo, hi = m.P.min(0), m.P.max(0); q = (m.P - lo) / np.maximum(hi - lo, 1e-6); q = np.stack([q[:, 0] * 0.5 + q[:, 2] * 0.5, q[:, 1]], 1)
    m.UV = (np.array([u0, v0]) + q * np.array([u1 - u0, v1 - v0]))[m.F]; return m


def side_hit(body, y, z, s=1):
    """Where the head's side is at this height and depth (from outside, sideways)."""
    h = body.tree.ray_cast(Vector((0.4 * s, y, z)), Vector((-s, 0, 0)), 0.6); return (np.array(h[0]), np.array(h[1])) if h[0] else (np.array([0.07 * s, y, z]), np.array([s, 0, 0.0]))


def head_of(body):
    """Sizes of the head: brow height, ear, chin, and the ellipsoid round the scalp."""
    j = body.j; brow = next(m for m in j["meshes"] if "eyebrow" in m["name"]); by = body.acc(brow["primitives"][0]["attributes"]["POSITION"])[:, 1].mean()
    eye = next(m for m in j["meshes"] if "low-poly" in m["name"]); E = body.acc(eye["primitives"][0]["attributes"]["POSITION"]); eye_y = (E[:, 1].min() + E[:, 1].max()) / 2
    H = body.P[body.limb(["head"]) > 0.5]; S = H[H[:, 1] > by + 0.012]
    k = np.linalg.lstsq(np.stack([S[:, 0] ** 2, S[:, 1] ** 2, S[:, 2] ** 2, S[:, 1], S[:, 2]], 1), np.ones(len(S)), rcond=None)[0]
    cy, cz = -k[3] / (2 * k[1]), -k[4] / (2 * k[2]); q = 1 + k[1] * cy ** 2 + k[2] * cz ** 2; r = np.sqrt(q / k[:3]); c = np.array([0, cy, cz])
    r = r * np.linalg.norm((S - c) / r, axis=1).max()
    ear = H[H[:, 0].argmax()]; low = H[(np.abs(H[:, 0]) < 0.02) & (H[:, 2] > cz + 0.05)]; chin = low[low[:, 1].argmin()]
    return {"brow": by, "eye": eye_y, "eye_z": E[:, 2].max(), "c": c, "r": r, "ear": ear, "chin": chin}


def head_weights(body, m):
    m.W = np.zeros((len(m.P), len(body.joints))); m.W[:, body.joints.index("head")] = 1.0


## Vents: across from the middle and back from the crown's top (metres over the shell), half width, half length.
VENTS = [(0, 0.108, 0.0095, 0.022), (0, 0.040, 0.0105, 0.034), (0, -0.046, 0.0105, 0.038), (0, -0.136, 0.0090, 0.030),
         (0.037, 0.098, 0.0105, 0.032), (0.039, 0.012, 0.0115, 0.042), (0.039, -0.086, 0.0110, 0.040), (0.036, -0.168, 0.0075, 0.020),
         (0.077, 0.078, 0.0100, 0.034), (0.080, -0.012, 0.0112, 0.042), (0.077, -0.108, 0.0100, 0.038),
         (0.116, 0.044, 0.0080, 0.034), (0.118, -0.050, 0.0085, 0.040)]


def vents(n, grow=0.0):
    """How much of a vent there is this way out of the head (unit vectors): 0..1."""
    phi = np.arcsin(np.clip(n[..., 0], -1, 1)); u, w = np.abs(phi) * 0.13, np.arctan2(n[..., 2], n[..., 1]) * 0.14; out = np.zeros(u.shape)
    for vu, vw, hw, hl in VENTS:
        du = u - vu - 0.10 * np.sign(vu) * (w - vw); dw = w - vw; wide = hw * (1 - 0.40 * np.clip(-dw / hl, 0, 1))
        d = np.hypot(np.maximum(np.abs(du) - wide * 0.45, 0), np.maximum(np.abs(dw) - hl + hw * 0.55, 0)) - wide * 0.55 - grow; out = np.maximum(out, 1 - smooth(-0.0018, 0.0024, d))
    return out


def helmet(body):
    """Trail and XC helmet: a ribbed, vented shell low at the back, a short visor, straps and a dial."""
    h = head_of(body); c, r0 = h["c"], h["r"] + 0.006; by = h["brow"]
    rim_z = np.array([-0.16, -0.09, -0.02, 0.06, 0.13]) + c[2]; rim_y = np.array([-0.034, -0.020, 0.016, 0.024, 0.042]) + by
    NA, NS = 720, 300; az = np.arange(NA) * 2 * np.pi / NA       # fine enough to draw a vent's edge cleanly; thinned out after
    def thick(n):
        fr = n[..., 2]; side = np.abs(n[..., 0]); phi = np.arcsin(np.clip(n[..., 0], -1, 1)); a = np.abs(phi) * 0.13
        rib = 0.0036 * np.cos(a * 2 * np.pi / 0.0385 + np.pi) * smooth(0.32, 0.62, n[..., 1]) * (1 - smooth(0.085, 0.115, a))
        return 0.026 + 0.011 * smooth(0.2, 1.0, -fr) + 0.006 * smooth(0.3, 1, fr) - 0.004 * smooth(0.6, 1, side) + rib
    def radius(n): return 1 / np.sqrt(((n / r0) ** 2).sum(-1))
    def direction(th, a): return np.stack([np.sin(th) * np.sin(a), np.cos(th), np.sin(th) * np.cos(a)], -1)
    th = np.full(NA, 1.5)
    for _ in range(40):
        n = direction(th, az); R = radius(n) + thick(n); want = np.interp(c[2] + R * n[:, 2], rim_z, rim_y); th = th * 0.5 + 0.5 * np.arccos(np.clip((want - c[1]) / R, -0.9, 0.9))
    s = np.linspace(0.004, 1, NS) ** 0.9; TH = s[:, None] * th[None]; A = np.broadcast_to(az, TH.shape); n = direction(TH, A)
    vent = vents(n) * (1 - smooth(0.83, 0.87, s[:, None]))
    lip = smooth(0.94, 1.0, s)[:, None]; R = radius(n) + thick(n) - vent * (thick(n) - 0.004) - lip ** 2 * 0.007
    step = (1 - smooth(0.872, 0.880, s))[:, None] * 0.0016; R = R + step * (1 - vent)         # the hard shell ends above a bare foam edge
    P = [c + n * R[..., None]]
    # Under the edge and a little way up inside.
    for k, (inn, up) in enumerate(((0.35, 0.000), (0.8, 0.002), (1.0, 0.012), (1.0, 0.05))):
        last = P[0][-1] if k == 0 else P[0][-1]; nn = n[-1]; rin = radius(nn) + 0.001; rr = R[-1] * (1 - inn) + rin * inn; q = c + nn * rr[:, None]; q[:, 1] += up
        if up > 0.01: dd = q - c; q = c + dd * (1 / np.linalg.norm(dd / r0, axis=1))[:, None]
        P.append(q[None])
    G = np.concatenate(P); K = len(G); P = np.concatenate([G.reshape(-1, 3), [c + np.array([0, 1, 0]) * (radius(np.array([0, 1.0, 0])) + thick(np.array([0, 1.0, 0])) - 0.02)]])
    vmask = np.concatenate([vent.reshape(-1), np.zeros((K - NS) * NA), [1]]); sv = np.concatenate([np.repeat(s, NA), np.ones((K - NS) * NA) * 1.2, [0]])
    F = []; i = np.arange(NA); jn = (i + 1) % NA
    for k in range(K - 1):
        a, b, d, e = k * NA + i, k * NA + jn, (k + 1) * NA + i, (k + 1) * NA + jn; F += [np.stack([a, d, b], 1), np.stack([b, d, e], 1)]
    F.append(np.stack([np.full(NA, len(P) - 1), i, jn], 1)); m = Mesh(P, np.concatenate(F))
    full = m; tree_p = P; m = with_modifiers(full, ("DECIMATE", {"ratio": 22000 / len(full.F)}))
    from mathutils.kdtree import KDTree
    kd = KDTree(len(P)); [kd.insert(q, i) for i, q in enumerate(P.tolist())]; kd.balance(); near = np.array([kd.find(q)[1] for q in m.P.tolist()])
    vm, sm = vmask[near], sv[near]; rough = np.where((vm > 0.5) | (sm > 0.876), 0.88, 0.33); m.hard = np.stack([rough, np.zeros_like(rough)], 1)
    # Its picture: seen from above, unrolled sideways and front to back.
    d = m.P - c; d = d / np.linalg.norm(d, axis=1)[:, None]; inside = sm > 1.05
    uu = np.arcsin(np.clip(d[:, 0], -1, 1)) / np.pi + 0.5; vv = np.arctan2(d[:, 2], d[:, 1]) / (2 * np.pi) + 0.5
    uv = np.stack([0.02 + uu * 0.76, 0.02 + vv * 0.96], 1); uv[inside] = (0.9, 0.1); cor = uv[m.F]; spread = (cor.max(1) - cor.min(1)).max(1); cor[spread > 0.3] = (0.9, 0.1); m.UV = cor; shell = m
    # Visor: short, turned up a touch.
    ax = np.radians(np.linspace(-52, 52, 29)); rows = np.linspace(0, 1, 7); top = np.zeros((7, 29, 3)); nor = np.zeros((7, 29, 3))
    for k, t in enumerate(rows):
        for q, a in enumerate(ax):
            dn = direction(np.interp(a, az, th) if a >= 0 else np.interp(a + 2 * np.pi, az, th), a); dn = direction(np.arccos(dn[1]) - 0.25, a); base = c + dn * (radius(dn) + thick(dn) - 0.004)
            reach = 0.050 * (1 - (abs(a) / math.radians(56)) ** 2.6); top[k, q] = base + np.array([np.sin(a) * 0.55, 0.20, np.cos(a)]) * reach * t + np.array([0, 0.004 * np.cos(a * 1.7) - 0.010 * t * t, 0]); nor[k, q] = unit([np.sin(a) * 0.5, 1, 0.1])
    visor = patch_uv(made(slab(top, nor, 0.0026), 0.5), 0.84, 0.20, 0.96, 0.28); parts = [shell, visor]
    # Straps: down in front of and behind the ear, together under it, on to a buckle beneath the chin.
    ear, chin = h["ear"], h["chin"]; black = (0.84, 0.04, 0.96, 0.16)
    for sg in (1, -1):
        join = np.array([ear[1] - 0.058, ear[2] + 0.014]); ends = []
        for z0 in (0.050, -0.036):
            y0 = np.interp(ear[2] + z0, rim_z, rim_y) + 0.008; path, nn = [], []
            for t in np.linspace(0, 1, 12):
                q, qn = side_hit(body, y0 + (join[0] - y0) * t, ear[2] + z0 + (join[1] - ear[2] - z0) * t, sg); lift = 0.0035 + 0.022 * (1 - t) ** 3 * (1.0); path.append(q + np.array([sg, 0, 0]) * lift); nn.append(unit(qn + np.array([sg, 0, 0]) * 1.5))
            path = np.array(path)
            for _ in range(3): path[1:-1] = path[1:-1] * 0.5 + (path[:-2] + path[2:]) * 0.25
            path[:, 0] = np.where(sg > 0, np.maximum(path[:, 0], 0), path[:, 0]); parts.append(patch_uv(made(ribbon(path, nn, 0.0125), 0.85), *black)); ends.append(path[-1])
        # Pulled tight: the outline of the jaw cut from ear to chin, and only what stands out of it.
        J = (ends[0] + ends[1]) / 2; under = np.array([0, chin[1] - 0.004, chin[2] - 0.036]); O = np.array([0, J[1] + 0.012, J[2]]); ex = np.array([sg, 0, 0.0]); ey = unit(under - O); pts = []
        for a in np.radians(np.linspace(-8, 98, 54)):
            dr = ex * math.cos(a) + ey * math.sin(a); hit = body.tree.ray_cast(Vector(O + dr * 0.25), Vector(-dr), 0.25)
            if hit[0] is not None: q = np.array(hit[0]) + dr * 0.0042 - O; pts.append((q @ ex, q @ ey))
        pts = np.array(pts); pts = np.concatenate([pts, pts * [-1, 1]]); start = np.array([(J - O) @ ex, (J - O) @ ey]); pts = np.concatenate([pts, [start, start * [-1, 1]]])
        up = [] # (the outline's far side: a hull from one ear to the other)
        for q in sorted(pts.tolist()):
            while len(up) > 1 and (up[-1][0] - up[-2][0]) * (q[1] - up[-2][1]) - (up[-1][1] - up[-2][1]) * (q[0] - up[-2][0]) >= 0: up.pop()
            up.append(q)
        up = np.array(up); up = up[up[:, 0] >= 0][::-1]; up = np.concatenate([[start], up[up[:, 1] > start[1] + 0.004]]); up = np.concatenate([up, [[0, np.interp(0, up[::-1, 0], up[::-1, 1])]]])
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(up, axis=0), axis=1))]); ss = np.linspace(0, run[-1], 14); flat = np.stack([np.interp(ss, run, up[:, 0]), np.interp(ss, run, up[:, 1])], 1)
        path = O + flat[:, :1] * ex + flat[:, 1:] * ey; tang = np.gradient(flat, axis=0); nn = [unit(ex * -(-t[1]) + ey * -t[0]) for t in tang]; path[0] = J
        parts.append(patch_uv(made(ribbon(path, nn, 0.0135), 0.85), *black))
        parts.append(patch_uv(made(ribbon(J + np.linspace(-0.011, 0.011, 4)[:, None] * np.array([0, 1, 0.0]) + np.array([sg * 0.0016, 0, 0]), [[sg, 0, 0.0]] * 4, 0.020, 0.004), 0.5), *black))
        if sg > 0: parts.append(patch_uv(made(ribbon(path[4:8] + np.array(nn[4:8]) * 0.002, nn[4:8], 0.019, 0.006), 0.4), *black))
    # The cradle round the back of the head, and its dial.
    band, nn = [], []
    for a in np.radians(np.linspace(125, 235, 21)):
        y = by - 0.040 - 0.006 * math.cos(a) * -1; hit = body.tree.ray_cast(Vector((0.3 * math.sin(a), y, c[2] + 0.3 * math.cos(a))), Vector((-math.sin(a), 0, -math.cos(a))), 0.4); q = np.array(hit[0]); nr = unit([math.sin(a), 0.0, math.cos(a)]); band.append(q + nr * 0.006); nn.append(nr)
    parts.append(patch_uv(made(ribbon(band, nn, 0.015, 0.0025), 0.6), *black)); mid = np.array(band[10])
    parts.append(patch_uv(made(tube([mid, mid + [0, 0, -0.004], mid + [0, 0, -0.011], mid + [0, 0, -0.0125]], [0.014, 0.0145, 0.0135, 0.011], 24), 0.45), *black))
    m = Mesh.join(parts); head_weights(body, m); write_glb(body, "helmet_trail", m)
    p = Paint(m, 1024); ys, xs = np.mgrid[0:1024, 0:1024] / 1024.0; on = xs < 0.80
    vt = p.at(np.concatenate([vm, np.zeros(len(m.P) - len(vm))]))[..., 0]; st = p.at(np.concatenate([sm, np.zeros(len(m.P) - len(sm))]))[..., 0]
    d = p.P - c; d = d / np.maximum(np.linalg.norm(d, axis=-1), 1e-6)[..., None]; vt = vents(d, 0.0022) * (st < 0.85)      # (the lip too: no colour runs down a wall)
    p.grey[:] = 0.92; dark = smooth(0.0, 0.06, vt); p.panel(dark * on, 0.035, 0.0); foam = smooth(0.873, 0.878, st) * on; p.panel(foam, 0.06, 0.0)
    # Two tones: the back and the lowest ribs darker.
    la = np.abs(np.arcsin(np.clip(d[..., 0], -1, 1))) * 0.13; fore = np.arctan2(d[..., 2], d[..., 1]) * 0.14
    low = smooth(0.0975, 0.0985, la + 0.16 * np.clip(-fore, 0, 1)) * on * (1 - foam) * (1 - dark); p.panel(low, 0.24)
    edge = line(la + 0.10 * np.clip(-fore, 0, 1) - 0.0960, 0.0008) * on * (1 - foam) * (1 - dark); p.panel(edge, 0.85, 0.15)
    p.panel((xs > 0.82) & (ys < 0.18), 0.045, 0.0); p.panel((xs > 0.82) & (ys >= 0.18), 0.16, 0.5); p.panel((xs > 0.82) & (ys < 0.18) & (np.mod((xs + ys) * 1024, 8) < 2), 0.06, 0.0)
    p.save("kit_helmet_%s" % body.name, 1.9)
    return {"tex": "textures/kit_helmet_%s.png" % body.name, "gear": True, "crown": {"c": [round(float(v), 4) for v in c], "r": [round(float(v), 4) for v in r0],
            "rim": [[round(float(a), 4), round(float(b), 4)] for a, b in zip(rim_z, rim_y)]}}


def shield(body):
    """Wraparound riding glasses: one mirrored lens, a half frame, straight arms."""
    h = head_of(body); ey = h["eye"]; zc = h["eye_z"] + 0.0165; R = 0.088; X = np.linspace(-0.067, 0.067, 45); V = np.linspace(0, 1, 9)
    hit = body.tree.ray_cast(Vector((0, ey + 0.004, 0.4)), Vector((0, 0, -1)), 0.5); zc = max(zc, hit[0][2] + 0.004)
    def zat(x, y): return zc - (R - np.sqrt(R * R - x * x)) - 2.2 * (y - ey - 0.006) ** 2 - 0.08 * (ey + 0.018 - y)
    ax = np.abs(X); hi = ey + 0.021 - 0.010 * smooth(0.035, 0.068, ax); lo = ey - 0.004 - 0.021 * smooth(0.004, 0.024, ax) + 0.020 * smooth(0.040, 0.069, ax)
    Y = lo[None] + (hi - lo)[None] * V[::-1, None]; XX = np.broadcast_to(X, Y.shape); top = np.stack([XX, Y, zat(XX, Y)], -1)
    nx = np.stack([XX / R, np.zeros_like(Y) + 0.05, np.sqrt(1 - (XX / R) ** 2)], -1); lens = made(slab(top, nx, 0.0018), 0.06, 0.75)
    q = (lens.P - lens.P.min(0)) / np.ptp(lens.P, axis=0); lens.UV = np.stack([0.03 + q[:, 0] * 0.94, 0.03 + (1 - q[:, 1]) * 0.60], 1)[lens.F]; parts = [lens]
    dark = (0.05, 0.75, 0.95, 0.95); bar = np.stack([X, hi + 0.001, zat(X, hi) + 0.0005], 1); parts.append(patch_uv(made(tube(bar, 0.0023 + 0.0016 * smooth(0.045, 0.067, ax), 8), 0.45), *dark))
    for sg in (1, -1):
        e = bar[-1] if sg > 0 else bar[0]; ear = h["ear"]; pts = [e + [0, -0.003, 0]]
        for z in (ear[2] + 0.075, ear[2] + 0.045, ear[2] + 0.018, ear[2] - 0.004):
            y = np.interp(z, [ear[2], e[2]], [h["brow"] - 0.004, e[1] - 0.003]); q, _n = side_hit(body, y, z, sg); x = min(max(abs(q[0]) + 0.003, abs(e[0]) + 0.001), abs(e[0]) + 0.016); pts.append([sg * x, y, z])
        pts.append([pts[-1][0] * 0.97, pts[-1][1] - 0.016, ear[2] - 0.020]); L = curve(pts, 26); n = np.tile([float(sg), 0, 0], (26, 1)); parts.append(patch_uv(made(ribbon(L, n, 0.0062, 0.0026), 0.45), *dark))
    for sg in (1, -1): parts.append(patch_uv(made(tube(curve([[sg * 0.0045, ey - 0.002, zat(0.0045, ey) - 0.003], [sg * 0.009, ey - 0.011, zat(0.009, ey - 0.01) - 0.006], [sg * 0.0125, ey - 0.019, zat(0.012, ey - 0.02) - 0.007]], 7), 0.0022, 8), 0.8), *dark))
    m = Mesh.join(parts); head_weights(body, m); write_glb(body, "glasses_shield", m)
    n = 256; y, x = np.mgrid[0:n, 0:n] / n; A = np.array([0.95, 0.33, 0.06]); B = np.array([0.80, 0.10, 0.20]); C = np.array([0.20, 0.12, 0.42]); g = np.clip(y / 0.62, 0, 1)[..., None]
    rgb = np.where(g < 0.5, A * (1 - g * 2) + B * g * 2, B * (2 - g * 2) + C * (g * 2 - 1)); rgba = np.concatenate([rgb * 0.85, np.zeros((n, n, 1))], -1); rgba[y[..., 0] > 0.68 if y.ndim == 3 else y > 0.68] = (0.9, 0.9, 0.9, 1)
    save_png(os.path.join(MH, "textures/kit_shield.png"), rgba)
    return {"tex": "textures/kit_shield.png", "gear": True}


def shoes_xc(body):
    """XC race shoes: a stiff lugged sole, two dials, a strap over the toes, and a knit sock."""
    B = body.bone; an = B["foot_l"]; floor = body.P[:, 1].min(); legs = body.limb(["calf", "foot", "ball"], "_l")
    keep = ((legs > 0.5) & (body.P[:, 1] < an[1] + 0.20)).astype(float)
    sock = covering(body, keep, [(an + np.array([0, 0.118, 0]), unit([0, 1, 0]), lambda p: True)], 1); foot = Mesh(sock.P.copy(), sock.F.copy())
    low = to_bm(sock.P, sock.F); g = low.verts[:] + low.edges[:] + low.faces[:]
    bmesh.ops.bisect_plane(low, geom=g, dist=0.0005, plane_co=an + np.array([0, -0.020, 0]), plane_no=(0, -1, 0), clear_outer=True); sock = from_bm(low)
    # Upper: the foot blown up a little until the toes are one, then smoothed.
    bm = to_bm(foot.P, foot.F); bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0); closed = from_bm(bm)
    up = with_modifiers(closed, ("DISPLACE", {"strength": 0.0062, "mid_level": 0.0}), ("REMESH", {"mode": "VOXEL", "voxel_size": 0.0038}), ("SMOOTH", {"factor": 0.5, "iterations": 22}), ("DISPLACE", {"strength": 0.0022, "mid_level": 0.0}))
    bm = to_bm(up.P, up.F); g = bm.verts[:] + bm.edges[:] + bm.faces[:]
    col_p = an + np.array([0, 0.006, 0.02]); col_n = unit([0, 1, -0.28]); bmesh.ops.bisect_plane(bm, geom=g, dist=0.0005, plane_co=col_p, plane_no=col_n, clear_outer=True); up = from_bm(bm)
    flat = floor - 0.001; up.P[:, 1] = np.maximum(up.P[:, 1], flat)
    from mathutils.geometry import convex_hull_2d
    pts = [Vector((q[0], q[2])) for q in up.P[up.P[:, 1] < floor + 0.024]]; hull = np.array([pts[i][:] for i in convex_hull_2d(pts)])
    # Sole outline: that footprint, evened, waisted at the arch.
    seg = np.linalg.norm(np.roll(hull, -1, 0) - hull, axis=1); cum = np.concatenate([[0], np.cumsum(seg)]); tt = np.linspace(0, cum[-1], 97)[:-1]; HL = np.concatenate([hull, hull[:1]]); O = np.stack([np.interp(tt, cum, HL[:, k]) for k in (0, 1)], 1)
    for _ in range(4): O = O * 0.5 + (np.roll(O, 1, 0) + np.roll(O, -1, 0)) * 0.25
    zmin, zmax = O[:, 1].min(), O[:, 1].max(); LZ = zmax - zmin; mid = lambda z: np.interp(z, [zmin, zmin + 0.4 * LZ, zmax], [an[0] - 0.000, an[0] + 0.002, B["ball_l"][0] + 0.001])
    f = (O[:, 1] - zmin) / LZ; waist = np.exp(-((f - 0.40) / 0.16) ** 2); inner = O[:, 0] < mid(O[:, 1]); O[:, 0] += np.where(inner, 0.010, -0.005) * waist
    def under(z): f = (z - zmin) / LZ; return -0.8356 + 0.007 * np.exp(-((f - 0.42) / 0.10) ** 2) + 0.012 * smooth(0.84, 1.0, f) ** 2
    cen = O.mean(0); P, F = [], []; n = len(O)
    for gro, fy in ((-0.0035, 1.0), (0.0022, 0.86), (0.0030, 0.55), (0.0018, 0.25), (-0.0008, 0.02), (-0.006, 0.0), (-0.020, 0.0)):
        d = O - np.stack([mid(O[:, 1]), np.clip(O[:, 1], zmin + 0.03, zmax - 0.035)], 1); d /= np.linalg.norm(d, axis=1)[:, None]; q = O + d * gro; y0 = under(q[:, 1]) + 0.0035; y1 = flat + 0.011 + 0.009 * smooth(0.86, 1.0, f) + 0.006 * smooth(0.12, 0.0, f); P.append(np.stack([q[:, 0], y0 + (y1 - y0) * fy, q[:, 1]], 1))
    k = np.arange(n); kn = (k + 1) % n
    for r in range(len(P) - 1): F += [np.stack([r * n + k, r * n + kn, (r + 1) * n + k], 1), np.stack([r * n + kn, (r + 1) * n + kn, (r + 1) * n + k], 1)]
    e = (len(P) - 1) * n; P.append(np.array([[cen[0], under(cen[1]) + 0.0035, cen[1]]])); F.append(np.stack([e + k, e + kn, np.full(n, e + n)], 1)); sole = outward(Mesh(np.concatenate(P), np.concatenate(F)))
    lugs = []
    for fz, half in ((0.11, 0.017), (0.16, 0.022), (0.21, 0.024), (0.61, 0.034), (0.70, 0.036), (0.79, 0.034), (0.87, 0.026)):
        z = zmin + fz * LZ
        for sx in (-1, 1):
            c = np.array([mid(z) + sx * half * 0.72, 0, z]); w, l = 0.0080, 0.0070; y = under(z); q = []
            for yy, k2 in ((y + 0.006, 1.1), (y + 0.0006, 0.95)): q += [[c[0] + a * w * k2, yy, c[2] + b * l * k2 + sx * a * 0.002] for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            lugs.append(outward(Mesh(q, [[0, 1, 5], [0, 5, 4], [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7], [4, 5, 6], [4, 6, 7], [0, 2, 1], [0, 3, 2]])))
    up = with_modifiers(up, ("DECIMATE", {"ratio": 0.45})); hem(up, body, 0.006); hem(sock, body, 0.005, lambda c: c[1] > an[1] + 0.05)
    N = sock.normals(); sock.P = sock.P + N * 0.0030
    upt = BVHTree.FromPolygons(up.P.tolist(), up.F.tolist()); dials = []; spots = []
    for fz in (0.44, 0.62):
        z = zmin + fz * LZ; o = Vector((mid(z) + 0.10, floor + 0.17, z)); hit = upt.ray_cast(o, (Vector((mid(z) + 0.010, floor + 0.035, z)) - o).normalized(), 0.4)
        q, nr = np.array(hit[0]), np.array(hit[1]); spots.append(q); dials.append(tube([q - nr * 0.001, q + nr * 0.004, q + nr * 0.0042, q + nr * 0.0088, q + nr * 0.0098], [0.0125, 0.0118, 0.0102, 0.0098, 0.0078], 20))
    pieces = [made(up, 0.42), made(sole, 0.75)] + [made(l, 0.85) for l in lugs] + [made(d, 0.35, 0.2) for d in dials] + [made(sock, 0.95)]
    kind = np.concatenate([np.full(len(p.P), k) for p, k in zip(pieces, [0, 1] + [1] * len(lugs) + [2] * len(dials) + [3])]).astype(float)
    for p_ in pieces: p_.UV = np.zeros((len(p_.F), 3, 2))
    m = Mesh.join(pieces); W = body.weights(m.P); ids = [i for i, q in enumerate(body.joints) if q.endswith("_l")]; WW = np.zeros_like(W); WW[:, ids] = W[:, ids]
    WW /= np.maximum(WW.sum(1), 1e-9)[:, None]; en = m.neighbours()
    for _ in range(4): WW = WW * 0.5 + m.average(WW, en) * 0.5
    # A stiff sole: across the shoe it all turns with the ball or the foot as one.
    ball, ft = body.joints.index("ball_l"), body.joints.index("foot_l"); bz = B["ball_l"][2]; hard_ = (kind == 1); bb = smooth(bz - 0.02, bz + 0.03, m.P[:, 2]); WW[hard_] = 0; WW[hard_, ball] = bb[hard_]; WW[hard_, ft] = 1 - bb[hard_]
    m.W = WW; box_uv(m); hard0 = m.hard.copy()
    swap = [body.joints.index(q[:-2] + "_r") if q.endswith("_l") else (body.joints.index(q[:-2] + "_l") if q.endswith("_r") else i) for i, q in enumerate(body.joints)]
    R = Mesh(m.P * [-1, 1, 1], m.F[:, ::-1].copy(), m.UV[:, ::-1].copy()); R.W = m.W[:, swap]; R.hard = hard0; write_glb(body, "shoes_xc", Mesh.join([m, R]))
    p = Paint(m, 1024); P = p.P; k = p.idx; fk = kind[m.F[np.maximum(k, 0), 0]]; x, y, z = P[..., 0], P[..., 1], P[..., 2]; a = np.linalg.norm(m.P[m.F[:, 1]] - m.P[m.F[:, 0]], axis=1).sum(); d = np.linalg.norm(m.UV[:, 1] - m.UV[:, 0], axis=1).sum() / a
    U, S_, D, K_ = (fk == 0), (fk == 1), (fk == 2), (fk == 3); f = (z - zmin) / LZ; cx = x - mid(z); p.grey[:] = 0.92
    p.panel(U & (y < floor + 0.024 + 0.014 * smooth(0.86, 1.0, f)), 0.05, 0.0); heel = U & (f < 0.20 + 0.25 * (y - floor - 0.03)); p.panel(heel, 0.28)      # rubber rand, heel cup
    tong = U & (np.abs(cx - 0.004) < 0.017 + 0.01 * f) & (f > 0.30) & (f < 0.74) & (y > floor + 0.045); p.panel(tong, 0.10, 0.2); p.h -= tong * 0.0012
    per = U & ~tong & ~heel & (y > floor + 0.022); px, pz = np.mod(z, 0.0062) - 0.0031, np.mod(np.where(p.N[..., 1] > 0.6, cx, y), 0.0062) - 0.0031; hole = np.where(per & (f > 0.80) & (f < 0.93), 1 - smooth(0.0006, 0.0012, np.hypot(px, pz)), 0); p.panel(hole, 0.1); p.h -= hole * 0.0006
    strap = np.where(U & (y > floor + 0.020), line(f - 0.755 - 0.35 * cx, 0.030, 0.004), 0); p.panel(strap, 0.34); p.h += strap * 0.0014
    for q in spots:          # the wires, from each dial over the tongue and back
        for dz in (-0.010, 0.010): w = np.where(U & (cx < q[0] - mid(q[2]) + 0.002) & (cx > -0.024), line(z - q[2] - dz * np.clip((q[0] - x) / 0.03, 0, 1), 0.0009, 0.0005), 0); p.panel(w, 0.8, 0.0); p.h += w * 0.001
    p.seam(np.where(U & ~tong, y - floor - 0.040 - 0.03 * (1 - f), 1.0) * (f < 0.66) + (f >= 0.66) * 1.0, along=z, dark=0.6)
    p.panel(U & (np.abs(y - floor - 0.030) < 0.0016) & (f > 0.22) & (f < 0.62), 0.95, 0.0)
    p.panel(S_, 0.055, 0.0); p.panel(D, 0.10, 0.0); p.panel(K_, 0.86 - 0.06 * (np.mod(np.arctan2(x - an[0], z - an[2]) * 26, 1) < 0.35), 0.0); sy = y - an[1]; p.panel(K_ & (sy > 0.088) & (sy < 0.106), 0.9, 1.0); p.h += np.where(K_, 0.0004 * np.sin(np.arctan2(x - an[0], z - an[2]) * 26 * 2 * np.pi), 0)
    p.save("kit_shoes_%s" % body.name, d, 1.2)
    return {"tex": "textures/kit_shoes_%s.png" % body.name, "normal": "textures/kit_shoes_%s_n.png" % body.name, "gear": True}


# id, kind, name, colour, makes it, covers the skin like (an older part's cover bit), saddle slid down
KIT = [
    ("top_xc", "top", "XC jersey", "#c8412b", jersey_fit, "top_tucked", None),
    ("top_trail", "top", "Trail jersey", "#4f7d6e", jersey_loose, "top_tshirt", None),
    ("bottom_bib", "bottom", "Bib shorts", "#1a1a1e", bibs, "bottom_cycling", "bottom_cycling"),
    ("bottom_trail", "bottom", "Trail shorts", "#5b5346", baggies, "bottom_shorts", "bottom_shorts"),
    ("shoes_xc", "shoes", "XC shoes", "#e8e8e4", shoes_xc, "shoes_trainers", None),
    ("helmet_trail", "helmet", "Helmet", "#e8e8e4", helmet, None, None),
    ("glasses_shield", "glasses", "Riding glasses", "#1a1a1e", shield, None, None),
]


def weave():
    """A tiling knit: rows of little stitches, as a normal map."""
    n = 256; y, x = np.mgrid[0:n, 0:n] / n * 12.0
    v = np.abs(np.mod(x, 1) - 0.5) * 2; h = 0.5 + 0.5 * np.cos(2 * np.pi * (y + 0.35 * v)); h = h * (1 - v ** 4) 
    dy, dx = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2, (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2
    N = np.stack([-dx * 2.2, dy * 2.2, np.ones_like(h)], -1); N /= np.linalg.norm(N, axis=-1)[..., None]
    save_png(os.path.join(MH, "textures/kit_weave_n.png"), np.concatenate([N * 0.5 + 0.5, np.ones_like(h)[..., None]], -1))


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = os.path.join(MH, "parts.json"); cat = json.load(open(path)); parts = {p["id"]: p for p in cat["parts"]}
    if "body" in ARGS:
        for b in cat["bodies"]: press_chest(b)
        return
    if not ARGS: weave()
    only = [a for a in ARGS if a in cat["bodies"]]; ids = [a for a in ARGS if a not in only]
    bodies = {b: Body(b) for b in only or cat["bodies"]}; done = {}
    for pid, kind, name, color, make, like, seat in KIT:
        if ids and pid not in ids: continue
        part = {"id": pid, "kind": kind, "name": name, "color": color, "license": "Groove", "author": "Groove", "bodies": {}}; done[pid] = part
        for b, body in bodies.items():
            entry = {"file": "%s/%s.glb" % (b, pid)}; entry.update(make(body))
            if seat: entry["saddle_down_m"] = parts[seat]["bodies"][b]["saddle_down_m"]
            part["bodies"][b] = entry
        if like: part["hides"] = parts[like]["bit"]
    # The list is read again before it is written: each body may be a run of its own, side by side.
    import fcntl
    lock = open(path); fcntl.flock(lock, fcntl.LOCK_EX); cat = json.load(open(path)); parts = {p["id"]: p for p in cat["parts"]}
    for pid, part in done.items():
        part["bodies"] = {b: {**parts.get(pid, {}).get("bodies", {}), **part["bodies"]}[b] for b in cat["bodies"] if b in part["bodies"] or b in parts.get(pid, {}).get("bodies", {})}
        parts[pid] = part
    # Ours first in each kind: this is a cycling game.
    mine = [k[0] for k in KIT if k[0] in parts]; rest = [i for i in parts if i not in mine]
    cat["parts"] = [parts[i] for i in mine + rest]
    json.dump(cat, open(path, "w"), indent=1)


if __name__ == "__main__": main()
