# Blender script: builds the hardtail mountain bike, assets/bike/hardtail.glb, from measurements.
#   blender --background --factory-startup --python tools/build_hardtail.py -- assets/bike/hardtail.glb [picture.png]
# A steel trail hardtail's proportions (size medium: stack 626, reach 464, head angle 65,
# seat angle 76, chainstay 425, BB drop 60, 29 x 2.4 tyres, 140 mm fork). Our own drawing: no maker's marks.
# Written in the game's axes: +Z forward, +Y up, +X the rider's left, metres, tyres on y = 0,
# the bottom bracket at z = 0. Parts (their origins are what they turn about):
#   Frame, Steer (fork, stem, bars: at the head tube's foot), WheelFront, WheelRear (hubs),
#   Crank (bottom bracket; its -X arm points down), Pedal (its middle), Saddle (middle of its top), Post,
#   LinkOuter and LinkInner (one link of chain each, lying along Z), Jockey (a wheel of the rear mech).
# Where the chain runs goes in <name>_chain.json beside it, for the game to lay the links along.
import bpy, sys, math, json
from math import sin, cos, pi, radians, sqrt
from mathutils import Vector as V, Matrix

args = sys.argv[sys.argv.index("--") + 1:]
OUT = args[0]
bpy.ops.wm.read_factory_settings(use_empty=True)

R = 0.371                                  # wheel
BB = V((0, R - 0.060, 0))
REAR = V((0, R, -sqrt(0.425 ** 2 - 0.06 ** 2)))
HA, SA = radians(65), radians(76)
AXIS = V((0, sin(HA), -cos(HA)))           # up the head tube
AHEAD = V((0, cos(HA), sin(HA)))           # square to it, forward
HEAD_TOP = BB + V((0, 0.626, 0.464))
HEAD_FOOT = HEAD_TOP - AXIS * 0.110
OFFSET = 0.044
FRONT = HEAD_FOOT + AHEAD * OFFSET
FRONT = FRONT - AXIS * ((FRONT.y - R) / AXIS.y)
SEAT = V((0, sin(SA), -cos(SA)))           # up the seat tube
SEAT_TOP = BB + SEAT * 0.42

MATS = {  # colour, metallic, roughness (the game has its own versions of these, by name)
    "paint": ((0.9, 0.14, 0.01), 0.0, 0.3), "black": ((0.012, 0.012, 0.013), 0.0, 0.42), "satin": ((0.03, 0.031, 0.034), 0.6, 0.38),
    "rubber": ((0.014, 0.014, 0.014), 0.0, 0.85), "steel": ((0.5, 0.5, 0.52), 1.0, 0.28), "chain": ((0.22, 0.21, 0.2), 1.0, 0.36),
    "stanchion": ((0.02, 0.02, 0.022), 0.9, 0.12), "bottle": ((0.55, 0.57, 0.58), 0.0, 0.4)}


class Part:
    def __init__(self, name, origin=V((0, 0, 0))):
        self.name, self.origin = name, V(origin)
        self.v, self.f, self.m = [], [], []

    def add(self, verts, faces, mat):
        k = len(self.v)
        self.v += [V(p) for p in verts]
        self.f += [[i + k for i in f] for f in faces]
        self.m += [mat] * len(faces)

    def tube(self, pts, rad, mat, n=14, smooth=0, oval=1.0, caps=True, closed=False):
        """A round tube through pts; rad one radius or one a point; smooth: points put between each two."""
        pts = [V(p) for p in pts]
        rad = list(rad) if isinstance(rad, (list, tuple)) else [rad] * len(pts)
        if smooth:
            q, r = [], []
            for i in range(len(pts) - 1):
                a, b, c, d = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
                for j in range(smooth):
                    t = j / smooth
                    q.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
                    r.append(rad[i] + (rad[i + 1] - rad[i]) * t)
            pts, rad = q + [pts[-1]], r + [rad[-1]]
        vs, fs, m = [], [], len(pts)
        side = None
        for i, p in enumerate(pts):
            d = (pts[(i + 1) % m] - pts[i - 1]) if closed else (pts[min(i + 1, m - 1)] - pts[max(i - 1, 0)])
            d.normalize()
            if side is None:
                side = d.cross(V((0, 1, 0)) if abs(d.y) < 0.95 else V((0, 0, 1)))
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            vs += [p + side * (cos(2 * pi * j / n) * rad[i]) + up * (sin(2 * pi * j / n) * rad[i] * oval) for j in range(n)]
        for i in range(m if closed else m - 1):
            for j in range(n):
                a, b = i * n, ((i + 1) % m) * n
                fs.append([a + j, a + (j + 1) % n, b + (j + 1) % n, b + j])
        if caps and not closed:
            fs += [list(range(n))[::-1], list(range((m - 1) * n, m * n))]
        self.add(vs, fs, mat)

    def lathe(self, c, profile, mat, n=48, axis=V((1, 0, 0)), closed=False):
        """profile [(along, radius)] turned about `axis` through c; closed: a ring (the profile joins up)."""
        axis = V(axis).normalized()
        a = axis.cross(V((0, 1, 0)) if abs(axis.y) < 0.9 else V((0, 0, 1))).normalized()
        b = axis.cross(a)
        m = len(profile)
        vs = [V(c) + axis * x + (a * cos(2 * pi * j / n) + b * sin(2 * pi * j / n)) * r for x, r in profile for j in range(n)]
        fs = [[i * n + j, i * n + (j + 1) % n, ((i + 1) % m) * n + (j + 1) % n, ((i + 1) % m) * n + j] for i in range(m if closed else m - 1) for j in range(n)]
        if not closed:
            fs += [list(range(n))[::-1], list(range((m - 1) * n, m * n))]
        self.add(vs, fs, mat)

    def box(self, c, size, mat, x=V((1, 0, 0)), y=V((0, 1, 0)), taper=1.0):
        x, y = V(x).normalized(), V(y)
        z = x.cross(y).normalized()
        y = z.cross(x)
        h = V(size) * 0.5
        vs = [V(c) + x * (sx * h.x * (taper if sy > 0 else 1)) + y * (sy * h.y) + z * (sz * h.z * (taper if sy > 0 else 1)) for sy in (-1, 1) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        self.add(vs, [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]], mat)

    def plate(self, poly, x0, x1, mat):
        """A flat shape (z, y) from x0 to x1."""
        n = len(poly)
        self.add([(x, y, z) for x in (x0, x1) for z, y in poly],
                 [list(range(n)), list(range(n, 2 * n))[::-1]] + [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)], mat)

    def ring_gear(self, c, teeth, pitch_r, x0, x1, inner, mat):
        """A toothed ring."""
        vs, fs = [], []
        prof = [(0.0, -0.0035), (0.3, -0.0032), (0.42, 0.0026), (0.58, 0.0026), (0.7, -0.0032)]
        n = teeth * len(prof)
        for x in (x0, x1):
            for t in range(teeth):
                for f, dr in prof:
                    a = 2 * pi * (t + f) / teeth
                    vs.append(V(c) + V((x, sin(a) * (pitch_r + dr), cos(a) * (pitch_r + dr))))
            for k in range(n):
                a = 2 * pi * k / n
                vs.append(V(c) + V((x, sin(a) * inner, cos(a) * inner)))
        for k in range(n):
            q = (k + 1) % n
            fs += [[k, q, n + q, n + k], [2 * n + k, 3 * n + k, 3 * n + q, 2 * n + q], [k, 2 * n + k, 2 * n + q, q], [n + k, n + q, 3 * n + q, 3 * n + k]]
        self.add(vs, fs, mat)

    def weld(self, a, d, r, b, axis, big):
        """The bead where a tube (from a along d, radius r) runs into a bigger one (through b along axis, radius big)."""
        d, axis = V(d).normalized(), V(axis).normalized()
        s = d.cross(axis).normalized()
        u = d.cross(s)
        ring = []
        for j in range(40):
            p = V(a) + (s * cos(2 * pi * j / 40) + u * sin(2 * pi * j / 40)) * r
            w = (p - V(b)) - axis * (p - V(b)).dot(axis)
            e = d - axis * d.dot(axis)
            A, B, C = e.dot(e), 2 * w.dot(e), w.dot(w) - big * big
            disc = B * B - 4 * A * C
            if disc < 0:
                return
            ring.append(p + d * ((-B - sqrt(disc)) / (2 * A)))
        self.tube(ring, 0.0026, "paint", n=6, closed=True)

    def done(self):
        conv = lambda p: V((p.x, -p.z, p.y))
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([conv(p - self.origin) for p in self.v], [], self.f)
        names = list(dict.fromkeys(self.m))
        for n in names:
            me.materials.append(bpy.data.materials[n])
        for poly, n in zip(me.polygons, self.m):
            poly.material_index = names.index(n)
        import bmesh
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        me.shade_smooth()
        me.set_sharp_from_angle(angle=radians(38))
        ob = bpy.data.objects.new(self.name, me)
        ob.location = conv(self.origin)
        bpy.context.scene.collection.objects.link(ob)
        me.calc_loop_triangles()
        print("[bike] %-11s %6d triangles" % (self.name, len(me.loop_triangles)))
        return ob


for n, (c, metal, rough) in MATS.items():
    m = bpy.data.materials.new(n)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough

# ------------------------------------------------------------------ the frame
f = Part("Frame")
RT, RD, RS, RH = 0.0155, 0.0185, 0.0165, 0.0245      # top, down, seat and head tube
f.tube([HEAD_FOOT, HEAD_FOOT + AXIS * 0.003, HEAD_FOOT + AXIS * 0.006, HEAD_TOP - AXIS * 0.006, HEAD_TOP - AXIS * 0.003, HEAD_TOP], [0.0262, 0.0262, RH, RH, 0.0262, 0.0262], "paint", n=28)
top_a = HEAD_TOP - AXIS * 0.028
top_b = BB + SEAT * 0.372
down_a = HEAD_FOOT + AXIS * 0.030
f.tube([top_a, top_b], RT, "paint", n=22)
# The down tube dips away from the fork's crown before it runs straight to the bottom bracket.
down_dir = (BB - down_a).normalized()
bend = down_a + (down_dir + V((0, 0.10, -0.06))).normalized() * 0.11
f.tube([down_a, bend, bend.lerp(BB, 0.5), BB], [0.0175, RD, RD, RD], "paint", n=22, smooth=6)
f.tube([BB, SEAT_TOP], RS, "paint", n=22)
f.weld(top_a.lerp(top_b, 0.3), top_a - top_b, RT, HEAD_TOP, AXIS, RH)
f.weld(top_a.lerp(top_b, 0.6), top_b - top_a, RT, BB, SEAT, RS)
f.weld(down_a.lerp(bend, 0.9), down_a - bend, 0.0178, HEAD_TOP, AXIS, RH)
f.lathe(BB, [(-0.0365, 0.0205), (-0.0355, 0.0215), (0.0355, 0.0215), (0.0365, 0.0205)], "paint", n=28)
f.weld(BB + SEAT * 0.1, -SEAT, RS, BB, (1, 0, 0), 0.0213)
f.weld(BB + (bend - BB).normalized() * 0.1, BB - bend, RD, BB, (1, 0, 0), 0.0213)
for s in (-1, 1):
    f.lathe(BB + V((s * 0.0405, 0, 0)), [(-0.004, 0.0222), (0.004, 0.0222)], "satin", n=28)
    # Chainstay: out round the tyre, and back to the dropout.
    drop = REAR + V((s * 0.0735, 0.0, 0.0))
    c0, c1 = BB + V((0, -0.004, -0.008)), REAR + V((0, -0.006, 0.035))
    f.tube([c0.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.022), (0.18, 0.040), (0.45, 0.0485), (0.78, 0.0635), (1, 0.0725))],
           [0.0115, 0.0125, 0.0115, 0.0095, 0.008], "paint", n=14, smooth=6)
    st = BB + SEAT * 0.365
    c1 = REAR + V((0, 0.035, 0.022))
    f.tube([st.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.012), (0.10, 0.029), (0.32, 0.046), (0.70, 0.063), (1, 0.0725))],
           [0.0085, 0.0085, 0.008, 0.0075, 0.007], "paint", n=12, smooth=6)
    # Dropout: a plate with its sliding chip and the axle through it.
    z, y = REAR.z, REAR.y
    f.plate([(z + 0.045, y - 0.014), (z + 0.045, y + 0.002), (z + 0.033, y + 0.020), (z + 0.030, y + 0.046), (z + 0.016, y + 0.046), (z + 0.006, y + 0.028), (z - 0.016, y + 0.020), (z - 0.022, y), (z - 0.016, y - 0.018), (z + 0.01, y - 0.022)], s * 0.0695, s * 0.0765, "paint")
    f.plate([(z - 0.014, y - 0.011), (z + 0.022, y - 0.011), (z + 0.026, y), (z + 0.022, y + 0.011), (z - 0.014, y + 0.011), (z - 0.018, y)], s * 0.0755, s * 0.0782, "satin")
    f.lathe(REAR + V((s * 0.079, 0, 0)), [(-0.001, 0.0085), (0.0015, 0.0085), (0.0015, 0.004), (-0.0005, 0.0035)], "satin", n=16)
    f.lathe(REAR + V((s * 0.078, 0, 0.0175)), [(-0.001, 0.0038), (0.0016, 0.0034)], "steel", n=10)
# Bridge between the stays, over the tyre.
bridge = (BB + SEAT * 0.365).lerp(REAR + V((0, 0.035, 0.022)), 0.12)
f.tube([bridge - V((0.030, 0, 0)), bridge + V((0.030, 0, 0))], 0.0055, "paint", n=10)
f.lathe(SEAT_TOP - SEAT * 0.006, [(-0.010, 0.0185), (-0.009, 0.0198), (0.007, 0.0198), (0.008, 0.0185)], "satin", n=24, axis=SEAT)   # seat clamp
f.box(SEAT_TOP - SEAT * 0.006 + V((0, 0, -0.022)), (0.016, 0.011, 0.01), "satin", y=SEAT)
f.lathe(HEAD_TOP + AXIS * 0.005, [(-0.005, 0.0262), (0.002, 0.0258), (0.006, 0.0195)], "satin", n=28, axis=AXIS)          # headset
# Rear brake caliper, inside the left stays.
cal = REAR + V((0.050, 0.048, 0.052))
f.box(cal, (0.034, 0.05, 0.026), "satin", y=V((0, 1, 0.9)), taper=0.85)
f.tube([cal + V((0.008, 0.02, 0.022)), REAR + V((0.061, 0.125, 0.115)), BB + SEAT * 0.345 + V((0.044, -0.045, -0.058)), BB + SEAT * 0.35 + V((0.012, 0, -0.014))], 0.0026, "black", n=6, smooth=6)
# A bottle in its cage on the down tube.
dn = (BB - bend).normalized()
nor = V((0, dn.z, -dn.y))
nor = nor if nor.y > 0 else -nor
bo = bend.lerp(BB, 0.56) + nor * (RD + 0.041)
for k in (-0.032, 0.032):
    f.lathe(bend.lerp(BB, 0.56) + nor * (RD + 0.001) + dn * k, [(-0.002, 0.0045), (0.004, 0.0045)], "steel", n=10, axis=nor)
f.lathe(bo, [(-0.092, 0.018), (-0.091, 0.034), (-0.086, 0.0365), (-0.03, 0.0365), (-0.022, 0.0335), (-0.012, 0.0335), (-0.004, 0.0365), (0.052, 0.0365), (0.064, 0.032), (0.069, 0.029)], "bottle", n=28, axis=-dn)
f.lathe(bo - dn * 0.069, [(0.0, 0.031), (0.012, 0.031), (0.018, 0.022), (0.022, 0.010), (0.034, 0.009), (0.036, 0.011), (0.041, 0.010)], "black", n=24, axis=-dn)
for s in (-1, 1):
    x = V((s, 0, 0))
    f.tube([bo - nor * 0.040 + x * 0.006 - dn * 0.05, bo - nor * 0.030 + x * 0.026 - dn * 0.02, bo + x * 0.0385 + dn * 0.015, bo + nor * 0.020 + x * 0.033 + dn * 0.05, bo + nor * 0.012 + x * 0.02 + dn * 0.0945, bo - nor * 0.030 + x * 0.008 + dn * 0.0945, bo - nor * 0.040 + x * 0.006 + dn * 0.05], 0.0028, "black", n=7, smooth=5)
f.box(bo - nor * 0.0405, (0.016, 0.11, 0.004), "black", y=dn)

# --------------------------------------------- the chain's path; the mech is on the frame
PITCH = 0.0127
ring_r, cog_r = 32 * PITCH / (2 * pi), 21 * PITCH / (2 * pi)
RING_X, COG_X = -0.052, -0.0525
UP, LOW = REAR + V((0, -0.128, 0.012)), REAR + V((0, -0.208, 0.046))
circles = [(V((BB.z, BB.y)), ring_r), (V((LOW.z, LOW.y)), 0.024), (V((UP.z, UP.y)), -0.024), (V((REAR.z, REAR.y)), cog_r)]
outs, ins = [], []
for i in range(4):
    (c1, r1), (c2, r2) = circles[i], circles[(i + 1) % 4]
    v = c2 - c1
    D = v.length
    u = v / D
    co = (r1 - r2) / D
    nn = u * co + V((-u.y, u.x)) * sqrt(1 - co * co)
    outs.append(c1 + nn * r1)
    ins.append(c2 + nn * r2)
path = []
for i in range(4):
    c, r = circles[i]
    a0 = math.atan2((ins[i - 1] - c).y, (ins[i - 1] - c).x)
    a1 = math.atan2((outs[i] - c).y, (outs[i] - c).x)
    if r > 0:
        while a1 > a0: a1 -= 2 * pi
    else:
        while a1 < a0: a1 += 2 * pi
    k = max(3, int(abs(a1 - a0) / 0.08))
    path += [c + V((cos(a0 + (a1 - a0) * j / k), sin(a0 + (a1 - a0) * j / k))) * abs(r) for j in range(k + 1)]
length = sum((path[i] - path[i - 1]).length for i in range(len(path)))
links = int(round(length / PITCH / 2)) * 2
SUB = 6                                    # places a link, for the chain to move through
pins, walked, i = [], 0.0, 0
for k in range(links * SUB):
    want = length * k / (links * SUB)
    while walked + (path[(i + 1) % len(path)] - path[i]).length < want:
        walked += (path[(i + 1) % len(path)] - path[i]).length
        i += 1
    a, b = path[i], path[(i + 1) % len(path)]
    pins.append(a.lerp(b, (want - walked) / max((b - a).length, 1e-9)))
run = []
for p in pins:
    t = min(1.0, max(0.0, (p.x - BB.z) / (REAR.z - BB.z)))
    run += [round(RING_X + (COG_X - RING_X) * t, 5), round(p.y, 5), round(p.x, 5)]
with open(OUT.replace(".glb", "_chain.json"), "w") as out:
    json.dump({"links": links, "sub": SUB, "teeth": 32, "jockey_teeth": 12, "jockeys": [[COG_X, UP.y, UP.z], [COG_X, LOW.y, LOW.z]], "run": run}, out, separators=(",", ":"))
for name, w in (("LinkOuter", 0.0029), ("LinkInner", 0.0017)):
    k = Part(name)
    for s in (-1, 1):
        k.box(V((s * w, 0, 0)), (0.0010, 0.0078, 0.0165), "chain")
    k.tube([V((-0.0031, 0, -PITCH / 2)), V((0.0031, 0, -PITCH / 2))], 0.0024, "chain", n=6)
    k.done()
j = Part("Jockey")
j.ring_gear(V((0, 0, 0)), 12, 0.0235, -0.0012, 0.0012, 0.005, "black")
j.done()
for c in (UP, LOW):
    f.lathe(c + V((COG_X, 0, 0)), [(-0.009, 0.005), (0.009, 0.005)], "satin", n=12)
cage = (LOW - UP).normalized()
cs = V((0, -cage.z, cage.y))
for s in (-1, 1):
    poly = [UP + (cs * cos(a) + -cage * sin(a)) * 0.014 for a in [pi * j / 8 for j in range(9)]] + [LOW + (cs * cos(a) + -cage * sin(a)) * 0.012 for a in [pi + pi * j / 8 for j in range(9)]]
    f.plate([(p.z, p.y) for p in poly], COG_X + s * 0.006, COG_X + s * 0.0078, "satin")
hang = REAR + V((-0.080, -0.020, -0.004))
f.tube([REAR + V((-0.079, 0, 0)), hang], 0.008, "satin", n=10)
knuckle = UP + V((-0.066, 0.016, 0))
f.lathe(hang, [(-0.013, 0.010), (-0.011, 0.0135), (0.006, 0.0135)], "satin", n=18)
for a, b in ((-0.010, -0.004), (0.010, 0.012)):      # the two links its body swings on
    f.tube([hang + V((-0.010, -0.006, a)), hang.lerp(knuckle, 0.5) + V((-0.010, 0, (a + b) / 2 - 0.006)), knuckle + V((-0.006, 0, b))], [0.0075, 0.0065, 0.0085], "satin", n=10, smooth=4, oval=1.25)
f.lathe(UP + V((-0.068, 0.006, -0.004)), [(-0.014, 0.016), (-0.012, 0.0195), (0.010, 0.0195), (0.012, 0.016)], "satin", n=20)
f.tube([hang + V((-0.004, -0.02, -0.02)), REAR + V((-0.083, 0.005, -0.055)), REAR + V((-0.080, 0.02, 0.0)), REAR + V((-0.074, -0.018, 0.075)), BB + V((-0.045, -0.006, -0.11)), BB + V((-0.02, -0.018, -0.02))], 0.0024, "black", n=6, smooth=6)
f.done()

# --------------------------------------------------- fork, stem and bars: they turn
g = Part("Steer", HEAD_FOOT)
g.lathe(HEAD_FOOT, [(-0.008, 0.0235), (-0.006, 0.027), (0.0, 0.0268)], "satin", n=28, axis=AXIS)
crown = HEAD_FOOT - AXIS * 0.022
LEG = 0.030                                          # the legs stand this far ahead of the steerer
span = (HEAD_FOOT - FRONT).dot(AXIS)
for s in (-1, 1):
    x = V((s * 0.0675, 0, 0))
    leg = HEAD_FOOT + AHEAD * LEG + x
    foot = leg - AXIS * span
    g.tube([HEAD_FOOT - AXIS * 0.018, crown + AHEAD * 0.016 + x * 0.5 + AXIS * 0.002, crown + AHEAD * LEG + x - AXIS * 0.004], [0.0265, 0.0215, 0.0225], "black", n=18, smooth=4)
    g.lathe(crown + AHEAD * LEG + x, [(-0.026, 0.021), (-0.024, 0.0235), (0.012, 0.0235), (0.016, 0.020), (0.018, 0.012)], "black", n=24, axis=AXIS)
    g.tube([leg - AXIS * 0.03, leg - AXIS * 0.24], 0.0175, "stanchion", n=24)
    seal = leg - AXIS * 0.178
    g.lathe(seal, [(-0.002, 0.0235), (0.004, 0.0225), (0.007, 0.0195)], "rubber", n=24, axis=AXIS)
    g.tube([seal, seal - AXIS * 0.02, seal - AXIS * 0.14, foot + AXIS * 0.05, foot + AXIS * 0.012, foot - AXIS * 0.004], [0.0242, 0.0225, 0.0215, 0.0185, 0.0165, 0.012], "black", n=22)
    # The dropout, ahead of the leg, and the axle's end.
    d0, d1 = foot, FRONT + V((s * 0.0675, 0, 0))
    g.tube([d0 + AXIS * 0.012, d1], [0.013, 0.014], "black", n=14, oval=1.0)
    g.lathe(d1, [(-0.0125, 0.0135), (-0.011, 0.0155), (0.011, 0.0155), (0.0125, 0.0135)], "black", n=20)
    g.lathe(d1 + V((s * 0.0128, 0, 0)), [(-0.001, 0.0085), (0.0018, 0.0085), (0.0018, 0.004), (0.0002, 0.0035)], "satin", n=16)
# The arch, in front of the tyre.
arch = HEAD_FOOT + AHEAD * LEG - AXIS * 0.180
g.tube([arch + V((-0.066, 0, 0)) + AHEAD * 0.010, arch + V((-0.056, 0, 0)) + AXIS * 0.030 + AHEAD * 0.026, arch + V((-0.026, 0, 0)) + AXIS * 0.052 + AHEAD * 0.034, arch + V((0.026, 0, 0)) + AXIS * 0.052 + AHEAD * 0.034, arch + V((0.056, 0, 0)) + AXIS * 0.030 + AHEAD * 0.026, arch + V((0.066, 0, 0)) + AHEAD * 0.010], [0.011, 0.0095, 0.008, 0.008, 0.0095, 0.011], "black", n=12, smooth=5)
g.lathe(crown + AHEAD * LEG + V((-0.0675, 0, 0)) + AXIS * 0.020, [(-0.003, 0.0145), (0.005, 0.0145), (0.007, 0.012)], "satin", n=18, axis=AXIS)
# Spacers, stem, bars.
for k in range(2):
    g.lathe(HEAD_TOP + AXIS * (0.0135 + k * 0.0102), [(-0.0049, 0.0172), (0.0049, 0.0172)], "satin", n=24, axis=AXIS)
ST = HEAD_TOP + AXIS * 0.050
g.lathe(ST, [(-0.021, 0.0175), (-0.019, 0.0192), (0.019, 0.0192), (0.021, 0.0175)], "black", n=24, axis=AXIS)
g.lathe(ST + AXIS * 0.023, [(-0.003, 0.0165), (0.002, 0.0165), (0.0045, 0.013)], "satin", n=24, axis=AXIS)
CL = ST + AHEAD * 0.045
g.box(ST.lerp(CL, 0.5), (0.034, 0.030, 0.050), "black", y=AXIS, taper=0.92)
g.lathe(CL, [(-0.024, 0.0205), (-0.022, 0.0225), (0.022, 0.0225), (0.024, 0.0205)], "black", n=24)
for s in (-1, 1):
    for k in (-1, 1):
        g.lathe(CL + V((s * 0.015, 0, 0)) + AXIS * (k * 0.0135) + AHEAD * 0.0185, [(-0.004, 0.0038), (0.0015, 0.0038)], "steel", n=8, axis=AHEAD)
RISE = V((0, 0.024, 0))
bar = []
for x, up, back in ((0.0, 0, 0), (0.035, 0, 0), (0.075, 0.12, 0.002), (0.155, 0.92, 0.010), (0.19, 1.0, 0.014), (0.38, 1.13, 0.040)):
    bar.append(CL + V((x, 0, -back)) + RISE * up)
mirror = lambda p: V((-p.x, p.y, p.z))
g.tube([mirror(p) for p in bar[:0:-1]] + bar, [0.0111, 0.0111, 0.0115, 0.0155, 0.0159] + [0.0159] + [0.0159, 0.0155, 0.0115, 0.0111, 0.0111], "black", n=18, smooth=6)
out = (bar[5] - bar[4]).normalized()
for s in (-1, 1):
    fl = (lambda p: p) if s > 0 else mirror
    o = fl(out)
    end = fl(bar[5])
    # Grip with its rings, and the clamp at its inner end.
    prof = [(-0.132, 0.0155), (-0.131, 0.0162)]
    for k in range(20):
        a = -0.128 + k * 0.0062
        prof += [(a, 0.0162), (a + 0.0012, 0.0172), (a + 0.0042, 0.0172), (a + 0.0054, 0.0162)]
    prof += [(-0.003, 0.0166), (0.001, 0.015)]
    g.lathe(end, prof, "rubber", n=20, axis=o)
    g.lathe(end - o * 0.136, [(-0.006, 0.0158), (-0.005, 0.0172), (0.004, 0.0172), (0.005, 0.0158)], "satin", n=20, axis=o)
    # Brake: clamp, body, and a lever that curls to one finger.
    c = end - o * 0.168
    fwd = V((0, -0.52, 0.85)).normalized()
    g.lathe(c, [(-0.007, 0.0145), (-0.006, 0.0165), (0.006, 0.0165), (0.007, 0.0145)], "satin", n=18, axis=o)
    body = c + fwd * 0.025 - o * 0.008
    g.tube([body - o * 0.030, body, body + o * 0.030], [0.0075, 0.0095, 0.0085], "satin", n=12)
    piv = body + o * 0.022 + fwd * 0.006
    g.tube([piv, piv + o * 0.025 + fwd * 0.016, piv + o * 0.060 + fwd * 0.012, piv + o * 0.088 + fwd * 0.014], [0.005, 0.0042, 0.0045, 0.005], "satin", n=9, smooth=5, oval=1.3)
    # Shifter on the right, the seat post's lever on the left: both under the bar.
    pod = c - o * 0.022 + V((0, -0.021, 0.004))
    g.box(pod, (0.030, 0.018, 0.034), "satin", x=o, taper=0.85)
    g.tube([pod + V((0, -0.006, -0.004)), pod + o * 0.016 + V((0, -0.010, -0.026)), pod + o * 0.034 + V((0, -0.008, -0.036))], [0.004, 0.0045, 0.006], "satin", n=8, smooth=4, oval=0.5)
    # Hoses: both ends of every one turn with the bars (they go in at the headset's top; the front brake's goes down its leg).
    inn = HEAD_TOP + AXIS * 0.010 + AHEAD * 0.024 + V((s * 0.006, 0, 0))
    hose = [body - o * 0.030, body - o * 0.085 + V((0, 0.0, 0.030)), CL + V((s * 0.060, -0.030, 0.055)), CL + V((s * 0.024, -0.075, 0.035)), inn]
    if s > 0:
        g.tube(hose[:3] + [CL + V((0.072, -0.11, 0.06)), crown + AHEAD * (LEG + 0.030) + V((0.066, -0.03, 0)), arch + AHEAD * 0.022 + V((0.088, -0.03, 0)), FRONT + V((0.094, 0.16, -0.045)), FRONT + V((0.072, 0.092, -0.048))], 0.0026, "black", n=6, smooth=7)
    else:
        g.tube(hose, 0.0026, "black", n=6, smooth=7)
    g.tube([pod - o * 0.016, pod - o * 0.06 + V((0, -0.01, 0.045)), CL + V((s * 0.040, -0.055, 0.050)), CL + V((s * 0.012, -0.085, 0.022)), inn - V((s * 0.010, 0.003, 0))], 0.0022, "black", n=6, smooth=7)
g.box(FRONT + V((0.050, 0.078, -0.042)), (0.036, 0.056, 0.028), "satin", y=AXIS, taper=0.85)        # front caliper
g.done()


# ------------------------------------------------------------------------- wheels
def wheel(name, c, rotor, cogs):
    w = Part(name, c)
    c = V(c)
    half = 0.0735 if cogs else 0.055
    # Tyre: its carcass, then the knobs: two rows down the middle, one between, one on each shoulder.
    bead, mid_r, sec = 0.3165, 0.3385, 0.0300
    prof = []
    for k in range(17):
        a = radians(-128 + 256 * k / 16)
        prof.append((sin(a) * sec * 1.0, mid_r + cos(a) * sec * 0.965))
    w.lathe(c, prof, "rubber", n=72, closed=True)
    rows = 76
    for k in range(rows):
        for th, off, sx, sz, h in ((-9, 0.0, 0.0078, 0.0125, 0.0042), (9, 0.0, 0.0078, 0.0125, 0.0042), (-31, 0.5, 0.0088, 0.0115, 0.0038), (31, 0.5, 0.0088, 0.0115, 0.0038),
                                   (-57, 0.0, 0.0095, 0.0150, 0.0044), (57, 0.0, 0.0095, 0.0150, 0.0044)):
            a = 2 * pi * (k + off) / rows
            rad = V((0, sin(a), cos(a)))
            t = radians(th)
            n = V((1, 0, 0)) * sin(t) + rad * cos(t)
            p = c + V((sin(t) * sec, 0, 0)) + rad * (mid_r + cos(t) * sec * 0.965)
            w.box(p + n * (h * 0.5 - 0.0012), (sx, h, sz), "rubber", x=V((1, 0, 0)) * cos(t) - rad * sin(t), y=n, taper=0.8)
    w.lathe(c, [(-0.0165, 0.3225), (-0.0165, 0.309), (-0.0145, 0.301), (-0.008, 0.2935), (0.0, 0.2915), (0.008, 0.2935), (0.0145, 0.301), (0.0165, 0.309), (0.0165, 0.3225), (0.0, 0.3145)], "black", n=72, closed=True)
    # Hub, with a flange for the spokes each side.
    fl = (-0.020, 0.034) if cogs else (-0.033, 0.026)
    w.lathe(c, [(-half + 0.003, 0.0095), (-half + 0.003, 0.0125), (fl[0] - 0.006, 0.0165), (fl[0] - 0.0025, 0.0290), (fl[0] + 0.0015, 0.0290), (fl[0] + 0.006, 0.0190), (0.0, 0.0165), (fl[1] - 0.006, 0.0190), (fl[1] - 0.0015, 0.0290), (fl[1] + 0.0025, 0.0290), (fl[1] + 0.006, 0.0165), (half - 0.003, 0.0125), (half - 0.003, 0.0095)], "satin", n=28)
    n = 32
    for k in range(n):
        side = k % 2
        lead = 1 if (k // 2) % 2 else -1
        a = 2 * pi * k / n
        b = a + lead * radians(62)
        p0 = c + V((fl[side] + lead * 0.001, sin(b) * 0.0262, cos(b) * 0.0262))
        p1 = c + V(((-0.003, 0.003)[side], sin(a) * 0.2925, cos(a) * 0.2925))
        w.tube([p0, p1], 0.00115, "black", n=5)
        w.tube([p1, p1 + (p0 - p1).normalized() * 0.013], 0.0021, "satin", n=6)
    w.tube([c + V((0.0, 0.0, 0.2925)), c + V((0.0, 0.0, 0.252))], 0.003, "black", n=8)             # valve
    # Brake disc: two thin rings joined by slanted bars, and its arms.
    x = half - (0.0165 if cogs else 0.0115)
    ro = rotor
    for r0, r1 in ((ro - 0.0032, ro), (ro - 0.0145, ro - 0.0112)):
        w.lathe(c, [(x - 0.0009, r0), (x + 0.0009, r0), (x + 0.0009, r1), (x - 0.0009, r1)], "steel", n=48, closed=True)
    for k in range(36):
        a, b = 2 * pi * k / 36, 2 * pi * (k + 0.55) / 36
        p, q = V((x, sin(a) * (ro - 0.0125), cos(a) * (ro - 0.0125))), V((x, sin(b) * (ro - 0.002), cos(b) * (ro - 0.002)))
        w.box(c + (p + q) * 0.5, (0.0017, (q - p).length, 0.0062), "steel", y=q - p)
    for k in range(6):
        a = 2 * pi * k / 6
        pts = [V((x, sin(a + e) * r, cos(a + e) * r)) for r, e in ((0.018, 0.0), (ro * 0.5, 0.32), (ro - 0.013, 0.42))]
        for p, q in zip(pts, pts[1:]):
            w.box(c + (p + q) * 0.5, (0.0019, (q - p).length + 0.004, 0.0085), "satin", y=q - p)
    w.lathe(c + V((x, 0, 0)), [(-0.002, 0.0235), (0.0015, 0.0235), (0.003, 0.018)], "satin", n=28)
    if cogs:
        teeth = (51, 45, 39, 34, 30, 26, 23, 20, 18, 15, 12, 10)
        for i, t in enumerate(teeth):
            x = -0.0290 - i * 0.0034
            r = t * PITCH / (2 * pi)
            w.ring_gear(c, t, r, x - 0.0009, x + 0.0009, max(r - 0.016, 0.014), "chain" if i < 2 else "steel")
            if t > 23:
                for k in range(6):
                    a = 2 * pi * k / 6 + i * 0.12
                    rad = V((0, sin(a), cos(a)))
                    w.box(c + V((x, 0, 0)) + rad * (r * 0.5), (0.0018, r - 0.016, 0.006), "chain" if i < 2 else "steel", y=rad)
        w.lathe(c, [(-0.069, 0.0155), (-0.028, 0.0165)], "satin", n=20)
    return w.done()


wheel("WheelFront", FRONT, 0.090, False)
wheel("WheelRear", REAR, 0.080, True)

# --------------------------------------------------------------- cranks and pedals
k = Part("Crank", BB)
k.ring_gear(BB, 32, ring_r, RING_X - 0.0014, RING_X + 0.0014, ring_r - 0.011, "satin")
for i in range(4):
    a = 2 * pi * i / 4 + pi / 4
    rad = V((0, sin(a), cos(a)))
    k.box(BB + V((RING_X - 0.001, 0, 0)) + rad * 0.036, (0.0042, 0.046, 0.013), "satin", y=rad, taper=0.7)
k.lathe(BB, [(-0.066, 0.0125), (0.066, 0.0125)], "satin", n=20)
CR = 0.17
for s in (-1, 1):
    d = V((0, s, 0))                                # -X arm down
    p0, p1 = BB + V((s * 0.064, 0, 0)), BB + V((s * 0.086, 0, 0)) + d * CR
    k.lathe(p0, [(-0.010, 0.0185), (-0.008, 0.0200), (0.008, 0.0195), (0.010, 0.0170)], "satin", n=24)
    k.lathe(p0 + V((s * 0.0105, 0, 0)), [(-0.001, 0.0115), (0.0012, 0.0115), (0.0012, 0.0055), (0.0, 0.005)] if s > 0 else [(-0.0012, 0.0055), (-0.0012, 0.0115), (0.001, 0.0115)], "black", n=18)
    steps = 9
    vs, fs = [], []
    for i in range(steps):
        t = i / (steps - 1)
        c = p0.lerp(p1, t) + V((s * 0.004 * sin(pi * t), 0, 0))
        w, h = 0.0165 + (0.0125 - 0.0165) * t, 0.0078 - 0.0010 * t
        for dx, dz in ((-1, -0.72), (-0.55, -1), (0.55, -1), (1, -0.72), (1, 0.72), (0.55, 1), (-0.55, 1), (-1, 0.72)):
            vs.append(c + V((dx * h, 0, dz * w)))
    for i in range(steps - 1):
        for j in range(8):
            fs.append([i * 8 + j, i * 8 + (j + 1) % 8, i * 8 + 8 + (j + 1) % 8, i * 8 + 8 + j])
    fs += [list(range(8))[::-1], list(range((steps - 1) * 8, steps * 8))]
    k.add(vs, fs, "satin")
    k.lathe(p1, [(-0.0072, 0.0115), (-0.0062, 0.0128), (0.0062, 0.0128), (0.0072, 0.0115)], "satin", n=20)
    k.tube([p1, p1 + V((s * 0.022, 0, 0))], 0.0055, "steel", n=12)
k.done()

p = Part("Pedal")
W, L, T = 0.100, 0.102, 0.0135
p.lathe(V((0, 0, 0)), [(-0.053, 0.0070), (-0.050, 0.0085), (0.050, 0.0085), (0.053, 0.0070)], "black", n=16)
for s in (-1, 1):
    p.box(V((0, 0, s * (L / 2 - 0.006))), (W - 0.016, T, 0.012), "black")
    p.box(V((s * (W / 2 - 0.0065), 0, 0)), (0.013, T, L - 0.022), "black")
    p.box(V((0, 0, s * 0.026)), (0.006, T * 0.8, 0.044), "black")
    for u in (-1, 1):
        for a, b in ((0.042, 0.046), (0.0, 0.046), (-0.042, 0.046), (0.044, 0.016), (-0.044, 0.016)):
            p.tube([V((a, u * (T / 2 - 0.001), s * b)), V((a, u * (T / 2 + 0.0032), s * b))], 0.0016, "steel", n=6)
p.done()

# ------------------------------------------------------------ saddle and its post
q = Part("Saddle")
vs, fs = [], []
ROWS, COLS = 26, 17
for i in range(ROWS):
    t = i / (ROWS - 1)                               # 0 the tail, 1 the nose
    z = -0.135 + 0.262 * t
    wide = 0.021 + 0.050 * (1 - min(1.0, max(0.0, (t - 0.16) / 0.50))) ** 1.5
    wide *= sqrt(max(0.0, 1 - ((0.10 - t) / 0.115) ** 2)) if t < 0.10 else 1.0
    wide *= sqrt(max(0.02, 1 - ((t - 0.93) / 0.0735) ** 2)) if t > 0.93 else 1.0
    wide = max(wide, 0.006)
    top = 0.007 * ((0.5 - t) / 0.5) ** 2 * (1 if t < 0.5 else -0.35) - (0.010 * ((t - 0.85) / 0.15) ** 2 if t > 0.85 else 0)
    for j in range(COLS):
        u = -1 + 2 * j / (COLS - 1)
        drop_ = (0.030 * abs(u) ** 2.6 + 0.004 * u * u) * min(1.0, 0.25 + 0.75 * wide / 0.021)
        groove = -0.005 * math.exp(-(u * wide / 0.008) ** 2) * (1 if 0.12 < t < 0.8 else 0)
        vs.append(V((u * wide, top - drop_ + groove, z)))
for i in range(ROWS):                                # the shell underneath, a little inside
    for j in range(COLS):
        b = vs[i * COLS + j]
        u = -1 + 2 * j / (COLS - 1)
        vs.append(V((b.x * 0.94, min(b.y - 0.004, vs[i * COLS].y - 0.001) if abs(u) > 0.9 else vs[i * COLS].y + 0.002, b.z * 0.985)))
K = ROWS * COLS
for i in range(ROWS - 1):
    for j in range(COLS - 1):
        a = i * COLS + j
        fs += [[a, a + 1, a + COLS + 1, a + COLS], [K + a, K + a + COLS, K + a + COLS + 1, K + a + 1]]
    for j in (0, COLS - 1):
        a = i * COLS + j
        fs.append([a, a + COLS, K + a + COLS, K + a])
for i in (0, ROWS - 1):
    for j in range(COLS - 1):
        a = i * COLS + j
        fs.append([a, a + 1, K + a + 1, K + a])
q.add(vs, fs, "black")
for s in (-1, 1):
    q.tube([V((s * 0.030, -0.026, -0.105)), V((s * 0.024, -0.046, -0.072)), V((s * 0.022, -0.050, -0.045)), V((s * 0.022, -0.050, 0.030)), V((s * 0.016, -0.036, 0.075)), V((s * 0.009, -0.022, 0.105))], 0.0036, "steel", n=8, smooth=5)
q.done()

# The post's top is where the saddle's rails are; it goes down into the seat tube.
o = Part("Post")
o.lathe(V((0, 0, 0)), [(-0.019, 0.011), (-0.016, 0.0135), (0.016, 0.0135), (0.019, 0.011)], "satin", n=20)
for s in (-1, 1):
    o.box(V((s * 0.022, 0.0, 0)), (0.010, 0.016, 0.036), "satin")
o.tube([V((0, -0.006, 0)), V((0, -0.020, 0))], [0.0125, 0.0135], "satin", n=20)
o.tube([V((0, -0.018, 0)), V((0, -0.34, 0))], 0.0135, "stanchion", n=24)
o.done()

for n, p in {"grip_l": bar[5] - out * 0.070, "seat": SEAT_TOP, "head_top": HEAD_TOP}.items():
    e = bpy.data.objects.new("at_" + n, None)
    e.location = (p.x, -p.z, p.y)
    bpy.context.scene.collection.objects.link(e)
    print("[bike] at_%s" % n, tuple(round(v, 4) for v in p))
print("[bike] front", tuple(round(v, 4) for v in FRONT), "rear", tuple(round(v, 4) for v in REAR), "bb", tuple(round(v, 4) for v in BB), "links", links)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_apply=False, export_animations=False)

if len(args) > 1:                                    # a picture to check it by
    sad = BB + SEAT * ((0.985 - BB.y) / SEAT.y)
    bpy.data.objects["Saddle"].location = (0, -(sad.z + 0.02), sad.y)
    po = sad - SEAT * 0.05
    bpy.data.objects["Post"].location = (0, -po.z, po.y)
    bpy.data.objects["Post"].rotation_euler = (-(pi / 2 - SA), 0, 0)
    ped = bpy.data.objects["Pedal"]
    ped.location = (-0.160, 0, BB.y - CR)
    p2 = ped.copy()
    p2.location = (0.160, 0, BB.y + CR)
    sc = bpy.context.scene
    sc.collection.objects.link(p2)
    me = bpy.data.meshes.new("floor")
    me.from_pydata([(-4, -4, 0), (4, -4, 0), (4, 4, 0), (-4, 4, 0)], [], [[0, 1, 2, 3]])
    sc.collection.objects.link(bpy.data.objects.new("floor", me))
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.8, 0.9, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.7
    for loc, e, size in (((-3, 1.5, 3.5), 160, 2.0), ((3, -2, 3), 80, 2.0), ((-2.5, -3, 1.2), 60, 1.5)):
        l = bpy.data.lights.new("l", "AREA")
        l.energy, l.size = e, size
        ob = bpy.data.objects.new("l", l)
        ob.location = loc
        ob.rotation_euler = (V((0, 0, 0.5)) - V(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(ob)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 1500, 1000
    for i, (loc, at, lens) in enumerate((((-4.2, -0.18, 0.75), (0, -0.18, 0.53), 75), ((-1.7, -2.3, 1.25), (0, -0.25, 0.55), 55), ((-0.95, 0.75, 0.45), (0, 0.22, 0.36), 50), ((0.75, -1.15, 1.35), (0, -0.45, 0.95), 50))):
        cam.location = loc
        cam.data.lens = lens
        cam.rotation_euler = (V(at) - V(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = args[1].replace(".png", "_%d.png" % i)
        bpy.ops.render.render(write_still=True)
