# Blender script: builds the game's own bikes from measurements, assets/bike/<kind>.glb:
#   blender --background --factory-startup --python tools/build_bikes.py -- <kind> assets/bike/<kind>.glb [picture.png]
# hardtail: a steel trail hardtail; packer: a steel bikepacking bike on a rigid fork, with its bags;
# gravel: a carbon gravel bike with drop bars; fat: a carbon fat bike on 26 x 4.6 in tyres;
# bmx: a steel 24 in BMX, one gear and a back brake. Their proportions are those of real bikes (size medium:
# SPECS below). Our own drawing: no maker's marks.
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
KIND, OUT = args[0], args[1]
bpy.ops.wm.read_factory_settings(use_empty=True)

SPECS = {     # metres, degrees. seat: length of the seat tube; sec: half the tyre's width; stem: its length
    "hardtail": dict(R=0.371, drop=0.060, chainstay=0.425, head=65, tilt=76, stack=0.626, reach=0.464, tube=0.110, offset=0.044, seat=0.42, sec=0.030, stem=0.045,
                     ring=32, cog=21, teeth=(51, 45, 39, 34, 30, 26, 23, 20, 18, 15, 12, 10), tubes=(0.0155, 0.0185, 0.0165, 0.0245)),
    "packer": dict(R=0.374, drop=0.068, chainstay=0.430, head=68, tilt=74, stack=0.623, reach=0.416, tube=0.115, offset=0.055, seat=0.45, sec=0.0325, stem=0.080,
                   ring=32, cog=21, teeth=(51, 45, 39, 34, 30, 26, 23, 20, 18, 15, 12, 10), tubes=(0.0145, 0.0175, 0.0155, 0.0235)),
    "gravel": dict(R=0.353, drop=0.070, chainstay=0.430, head=71.5, tilt=73.5, stack=0.555, reach=0.385, tube=0.107, offset=0.050, seat=0.50, sec=0.0222, stem=0.080,
                   ring=40, cog=19, teeth=(44, 38, 33, 29, 25, 21, 19, 17, 15, 13, 11, 10), tubes=(0.0175, 0.0245, 0.0175, 0.0265)),
    "fat": dict(R=0.380, drop=0.061, chainstay=0.450, head=68, tilt=74.5, stack=0.594, reach=0.456, tube=0.102, offset=0.051, seat=0.42, sec=0.0565, stem=0.055,
                ring=30, cog=21, teeth=(51, 45, 39, 34, 30, 26, 23, 20, 18, 15, 12, 10), tubes=(0.0185, 0.0270, 0.0168, 0.0275)),
    "bmx": dict(R=0.305, drop=-0.010, chainstay=0.3734, head=74.5, tilt=71, stack=0.453, reach=0.445, tube=0.116, offset=0.032, seat=0.262, sec=0.0265, stem=0.050,
                ring=25, cog=9, teeth=(), tubes=(0.0168, 0.0190, 0.0160, 0.0225))}
SPEC = SPECS[KIND]
TRAIL, PACK, GRAVEL, FAT, BMX = (KIND == k for k in ("hardtail", "packer", "gravel", "fat", "bmx"))
MOULD = GRAVEL or FAT                      # carbon: moulded, not welded
DX, FX = (0.025, 0.020) if FAT else (-0.0145, -0.0045) if BMX else (0.0, 0.0)     # how much further out the rear and front hubs' ends are, for a fat tyre
CX = 0.014 if FAT else 0.0                 # and the cranks
R = SPEC["R"]                              # wheel
BB = V((0, R - SPEC["drop"], 0))
REAR = V((0, R, -sqrt(SPEC["chainstay"] ** 2 - SPEC["drop"] ** 2)))
HA, SA = radians(SPEC["head"]), radians(SPEC["tilt"])
AXIS = V((0, sin(HA), -cos(HA)))           # up the head tube
AHEAD = V((0, cos(HA), sin(HA)))           # square to it, forward
HEAD_TOP = BB + V((0, SPEC["stack"], SPEC["reach"]))
HEAD_FOOT = HEAD_TOP - AXIS * SPEC["tube"]
OFFSET = SPEC["offset"]
FRONT = HEAD_FOOT + AHEAD * OFFSET
FRONT = FRONT - AXIS * ((FRONT.y - R) / AXIS.y)
SEAT = V((0, sin(SA), -cos(SA)))           # up the seat tube
TOP = SPEC["seat"]
SEAT_TOP = BB + SEAT * TOP

MATS = {  # colour, metallic, roughness (the game has its own versions of these, by name)
    "paint": ((0.9, 0.14, 0.01), 0.0, 0.3), "black": ((0.012, 0.012, 0.013), 0.0, 0.42), "satin": ((0.03, 0.031, 0.034), 0.6, 0.38),
    "rubber": ((0.014, 0.014, 0.014), 0.0, 0.85), "steel": ((0.5, 0.5, 0.52), 1.0, 0.28), "chain": ((0.22, 0.21, 0.2), 1.0, 0.36),
    "stanchion": ((0.02, 0.02, 0.022), 0.9, 0.12), "bottle": ((0.55, 0.57, 0.58), 0.0, 0.4),
    "bag": ((0.052, 0.060, 0.036), 0.0, 0.95), "tape": ((0.02, 0.02, 0.021), 0.0, 0.8)}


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
        if MOULD:
            return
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
fb = Part("FrameBags")                                # bags and what straps them on come off as one: the game leaves these parts out
RT, RD, RS, RH = SPEC["tubes"]      # top, down, seat and head tube
f.tube([HEAD_FOOT, HEAD_FOOT + AXIS * 0.003, HEAD_FOOT + AXIS * 0.006, HEAD_TOP - AXIS * 0.006, HEAD_TOP - AXIS * 0.003, HEAD_TOP], [RH + 0.0017, RH + 0.0017, RH, RH, RH + 0.0017, RH + 0.0017], "paint", n=28)
top_a = HEAD_TOP - AXIS * 0.028
BIG = 0.005 if MOULD else 0.0                       # a moulded frame's bigger bottom bracket
top_b = BB + SEAT * (TOP - (0.022 if BMX else 0.048))
down_a = HEAD_FOOT + AXIS * 0.030
if MOULD:
    f.tube([top_a + AXIS * 0.004, top_a.lerp(top_b, 0.12), top_a.lerp(top_b, 0.5), top_a.lerp(top_b, 0.9), top_b], [0.022, 0.0192, RT, 0.0155, 0.0165], "paint", n=24, smooth=5, oval=1.0)
else:
    f.tube([top_a, top_b], RT, "paint", n=22)
# The down tube dips away from the fork's crown before it runs straight to the bottom bracket.
down_dir = (BB - down_a).normalized()
bend = down_a + (down_dir + V((0, 0.10, -0.06)) * (1.0 if TRAIL else 0.0 if BMX else 0.3)).normalized() * 0.11
f.tube([down_a, bend, bend.lerp(BB, 0.5), BB], [0.0175 if TRAIL else RD * 0.95, RD, RD, RD], "paint", n=22, smooth=6)
f.tube([BB, SEAT_TOP], RS, "paint", n=22)
f.weld(top_a.lerp(top_b, 0.3), top_a - top_b, RT, HEAD_TOP, AXIS, RH)
f.weld(top_a.lerp(top_b, 0.6), top_b - top_a, RT, BB, SEAT, RS)
f.weld(down_a.lerp(bend, 0.9), down_a - bend, 0.0178 if TRAIL else RD * 0.97, HEAD_TOP, AXIS, RH)
SH = 0.0415 if FAT else 0.0365                       # half the shell
f.lathe(BB, [(-SH, 0.0205 + BIG), (0.001 - SH, 0.0215 + BIG), (SH - 0.001, 0.0215 + BIG), (SH, 0.0205 + BIG)], "paint", n=28)
f.weld(BB + SEAT * 0.1, -SEAT, RS, BB, (1, 0, 0), 0.0213)
f.weld(BB + (bend - BB).normalized() * 0.1, BB - bend, RD, BB, (1, 0, 0), 0.0213)
STAY = TOP - (0.15 if GRAVEL else 0.075 if FAT else 0.026 if BMX else 0.055)             # where the seat stays meet the seat tube: low on the gravel bike, which gives there
for s in (-1, 1):
    f.lathe(BB + V((s * (SH + 0.004), 0, 0)), [(-0.004, 0.0222), (0.004, 0.0222)], "satin", n=28)
    # Chainstay: out round the tyre, and back to the dropout.
    drop = REAR + V((s * 0.0735, 0.0, 0.0))
    c0, c1 = BB + V((0, -0.004, -0.008)), REAR + V((0, -0.006, 0.035))
    if FAT:                                          # tucked in behind the chainring, then well out round the tyre
        f.tube([c0.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.027), (0.13, 0.043), (0.22, 0.0615), (0.32, 0.0725), (0.5, 0.0765), (0.78, 0.0865), (1, 0.0955))],
               [0.0150, 0.0125, 0.0098, 0.0088, 0.0088, 0.0088, 0.0085], "paint", n=18, smooth=6, oval=1.45)
    elif BMX:
        f.tube([c0.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.020), (0.18, 0.034), (0.45, 0.0400), (0.78, 0.0520), (1, 0.0580))],
               [0.0110, 0.0110, 0.0105, 0.0090, 0.0078], "paint", n=16, smooth=6)
    else:
        f.tube([c0.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.022), (0.18, 0.040), (0.45, 0.0485), (0.78, 0.0635), (1, 0.0725))],
               [0.0115 + BIG, 0.0125 + BIG * 0.4, 0.0115, 0.0095 + BIG * 0.3, 0.008 + BIG * 0.3], "paint", n=14, smooth=6)
    if BMX:                                          # straight from the seat tube's top to a plate for a bolted axle
        st, c1 = BB + SEAT * STAY, REAR + V((0, 0.010, 0.014))
        f.tube([st.lerp(c1, t) + V((s * x, 0, 0)) for t, x in ((0, 0.012), (0.09, 0.029), (0.22, 0.0405), (0.70, 0.0520), (1, 0.0580))], [0.0095, 0.0095, 0.0092, 0.0082, 0.0076], "paint", n=16, smooth=6)
        z, y = REAR.z, REAR.y
        f.plate([(z + 0.046, y - 0.011), (z + 0.046, y + 0.001), (z + 0.030, y + 0.020), (z + 0.018, y + 0.027), (z + 0.004, y + 0.019), (z - 0.014, y + 0.014), (z - 0.020, y), (z - 0.014, y - 0.014), (z + 0.01, y - 0.016)], s * 0.0553, s * 0.0610, "paint")
        f.lathe(REAR + V((s * 0.0612, 0, 0)), [(-0.001, 0.0135), (0.0015, 0.0135), (0.0015, 0.0098), (0.0085, 0.0098), (0.0092, 0.0075)], "satin", n=18, axis=V((s, 0, 0)))
        f.lathe(REAR + V((s * 0.0700, 0, 0)), [(0.0, 0.0068), (0.0055, 0.0068), (0.0062, 0.0055)], "satin", n=14, axis=V((s, 0, 0)))
        continue
    st = BB + SEAT * STAY
    c1 = REAR + V((0, 0.035, 0.022))
    f.tube([st.lerp(c1, t) + V((s * x, 0, 0)) for t, x in (((0, 0.012), (0.09, 0.044), (0.20, 0.068), (0.45, 0.0765), (0.75, 0.0875), (1, 0.0960)) if FAT else ((0, 0.012), (0.10, 0.029), (0.32, 0.046), (0.70, 0.063), (1, 0.0725)))],
           [0.0105, 0.0098, 0.0088, 0.0082, 0.0080, 0.0080] if FAT else [0.0085, 0.0085, 0.008, 0.0075, 0.007], "paint", n=12, smooth=6, oval=1.3 if FAT else 1.0)
    # Dropout: a plate with its sliding chip and the axle through it.
    z, y = REAR.z, REAR.y
    f.plate([(z + 0.045, y - 0.014), (z + 0.045, y + 0.002), (z + 0.033, y + 0.020), (z + 0.030, y + 0.046), (z + 0.016, y + 0.046), (z + 0.006, y + 0.028), (z - 0.016, y + 0.020), (z - 0.022, y), (z - 0.016, y - 0.018), (z + 0.01, y - 0.022)], s * (0.0695 + DX), s * (0.0765 + DX), "paint")
    f.plate([(z - 0.014, y - 0.011), (z + 0.022, y - 0.011), (z + 0.026, y), (z + 0.022, y + 0.011), (z - 0.014, y + 0.011), (z - 0.018, y)], s * (0.0755 + DX), s * (0.0782 + DX), "satin")
    f.lathe(REAR + V((s * (0.079 + DX), 0, 0)), [(-0.001, 0.0085), (0.0015, 0.0085), (0.0015, 0.004), (-0.0005, 0.0035)], "satin", n=16)
    f.lathe(REAR + V((s * (0.078 + DX), 0, 0.0175)), [(-0.001, 0.0038), (0.0016, 0.0034)], "steel", n=10)
# Bridge between the stays, over the tyre.
bridge = (BB + SEAT * STAY).lerp(REAR + V((0, 0.035, 0.022)), 0.12)
f.tube([bridge - V((0.030, 0, 0)), bridge + V((0.030, 0, 0))], 0.0055, "paint", n=10)
f.lathe(SEAT_TOP - SEAT * 0.006, [(-0.010, RS + 0.002), (-0.009, RS + 0.0033), (0.007, RS + 0.0033), (0.008, RS + 0.002)], "satin", n=24, axis=SEAT)   # seat clamp
f.box(SEAT_TOP - SEAT * 0.006 + V((0, 0, -0.022)), (0.016, 0.011, 0.01), "satin", y=SEAT)
f.lathe(HEAD_TOP + AXIS * 0.005, [(-0.005, RH + 0.0017), (0.002, RH + 0.0013), (0.006, 0.0195)], "satin", n=28, axis=AXIS)          # headset
if not BMX:
    # Rear brake caliper, inside the left stays.
    cal = REAR + V((0.050 + DX, 0.048, 0.052))
    f.box(cal, (0.034, 0.05, 0.026), "satin", y=V((0, 1, 0.9)), taper=0.85)
    f.tube([cal + V((0.008, 0.02, 0.022)), REAR + V((0.061 + DX, 0.125, 0.115)), BB + SEAT * (STAY - 0.02) + V((0.044 + DX, -0.045, -0.058)), BB + SEAT * (STAY - 0.015) + V((0.012, 0, -0.014))], 0.0026, "black", n=6, smooth=6)
else:
    # A U-brake over the tyre: its arms turn on the seat stays and cross above it; the cable runs under the top tube.
    st, c1 = BB + SEAT * STAY, REAR + V((0, 0.010, 0.014))
    up = (st - c1).normalized()
    back_ = V((0, -up.z, up.y))
    back_ = back_ if back_.z < 0 else -back_
    piv = REAR + up * 0.262
    yoke = REAR + up * 0.338 + back_ * 0.018
    for s in (-1, 1):
        x = V((s, 0, 0))
        f.lathe(piv + x * 0.042 + back_ * 0.016, [(-0.012, 0.0085), (0.016, 0.0085), (0.018, 0.0065)], "satin", n=16, axis=back_)
        f.tube([piv + x * 0.041 + back_ * 0.030 - up * 0.016, piv + x * 0.043 + back_ * 0.030, piv + x * 0.046 + back_ * 0.029 + up * 0.026, piv + x * 0.034 + back_ * 0.026 + up * 0.056, yoke + x * 0.004 + back_ * (0.005 * s), yoke - x * 0.016 + back_ * (0.005 * s) + up * 0.006],
               [0.0062, 0.0085, 0.0072, 0.0066, 0.0058, 0.0048], "satin", n=12, smooth=5, oval=0.8)
        f.box(piv + x * 0.0265 + back_ * 0.006 - up * 0.014, (0.011, 0.040, 0.011), "rubber", y=back_)        # its pad, by the rim
        f.tube([piv + x * 0.030 + back_ * 0.026 - up * 0.014, piv + x * 0.042 + back_ * 0.026 - up * 0.014], 0.0042, "steel", n=8)
    run = (top_b - top_a).normalized()
    nor = V((0, -abs(run.z), run.y * (1 if run.z < 0 else -1)))
    CABLE = top_a + nor * 0.004 + V((0.030, 0, 0.010))                 # where the bars' cable comes to the frame
    under = lambda t: top_a.lerp(top_b, t) + V((0.006, -RT - 0.0065, 0))
    f.tube([CABLE, top_a.lerp(top_b, 0.08) + V((0.026, -0.012, 0)), under(0.20), under(0.5), under(0.80)], 0.0025, "black", n=7, smooth=7)
    for t in (0.22, 0.50, 0.78):
        f.box(under(t) + V((-0.002, 0.003, 0)), (0.010, 0.010, 0.012), "satin", y=V((0, 1, 0)))
    f.tube([under(0.80), BB + SEAT * (STAY - 0.022) + V((0.030, 0, 0.004)), yoke + up * 0.004 + V((0.006, 0, 0))], 0.0011, "steel", n=5, smooth=5)
# A bottle in its cage on a tube, `at` on its line, `dn` down it, r its radius.
def bottle(at, dn, r, f=f):
    nor = V((0, dn.z, -dn.y))
    nor = nor if (nor.y if abs(dn.z) > 0.4 else nor.z) > 0 else -nor
    bo = at + nor * (r + 0.041)
    for k in (-0.032, 0.032):
        f.lathe(at + nor * (r + 0.001) + dn * k, [(-0.002, 0.0045), (0.004, 0.0045)], "steel", n=10, axis=nor)
    f.lathe(bo, [(-0.092, 0.018), (-0.091, 0.034), (-0.086, 0.0365), (-0.03, 0.0365), (-0.022, 0.0335), (-0.012, 0.0335), (-0.004, 0.0365), (0.052, 0.0365), (0.064, 0.032), (0.069, 0.029)], "bottle", n=28, axis=-dn)
    f.lathe(bo - dn * 0.069, [(0.0, 0.031), (0.012, 0.031), (0.018, 0.022), (0.022, 0.010), (0.034, 0.009), (0.036, 0.011), (0.041, 0.010)], "black", n=24, axis=-dn)
    for s in (-1, 1):
        x = V((s, 0, 0))
        f.tube([bo - nor * 0.040 + x * 0.006 - dn * 0.05, bo - nor * 0.030 + x * 0.026 - dn * 0.02, bo + x * 0.0385 + dn * 0.015, bo + nor * 0.020 + x * 0.033 + dn * 0.05, bo + nor * 0.012 + x * 0.02 + dn * 0.0945, bo - nor * 0.030 + x * 0.008 + dn * 0.0945, bo - nor * 0.040 + x * 0.006 + dn * 0.05], 0.0028, "black", n=7, smooth=5)
    f.box(bo - nor * 0.0405, (0.016, 0.11, 0.004), "black", y=dn)


down = (BB - bend).normalized()
if not PACK and not BMX:
    bottle(bend.lerp(BB, 0.56 if TRAIL else 0.43), down, RD)
if GRAVEL:
    bottle(BB + SEAT * 0.285, -SEAT, RS)
bo_ = Part("Bottles")                                # on the packer in place of its frame bag
if PACK:
    bottle(bend.lerp(BB, 0.50), down, RD, bo_)
if PACK:                                             # a bag that fills the frame, laced to its tubes
    def inside(p, q, r0, side):                      # a tube's line moved into the triangle
        d = (q - p).normalized()
        n = V((0, d.z, -d.y)) * side
        return p + n * (r0 + 0.004), d
    def cross(a, b):
        (p, d), (q, e) = a, b
        t = ((q.y - p.y) * e.z - (q.z - p.z) * e.y) / (d.y * e.z - d.z * e.y)
        return p + d * t
    mid = (top_a + top_b + BB) / 3
    def toward(p, q, r0):
        a = inside(p, q, r0, 1)
        return a if (mid - a[0]).dot(a[0] - p) > 0 else inside(p, q, r0, -1)
    lt, ld, ls = toward(top_a, top_b, RT), toward(bend, BB, RD), toward(BB, SEAT_TOP, RS)
    lh = toward(HEAD_TOP, HEAD_FOOT, RH + 0.02)
    corners = [cross(lt, ls), cross(lt, lh), cross(ld, lh), cross(ld, ls)]
    round_ = []
    for k in range(4):
        a, b, c = corners[k - 1], corners[k], corners[(k + 1) % 4]
        r0 = min(0.022, (a - b).length * 0.4, (c - b).length * 0.4)
        p, q = b + (a - b).normalized() * r0, b + (c - b).normalized() * r0
        round_ += [p.lerp(b, t).lerp(b.lerp(q, t), t) for t in (0, 0.25, 0.5, 0.75, 1)]
    cen = sum(round_, V((0, 0, 0))) / len(round_)
    vs, fs, layers = [], [], ((-0.027, 0.90), (-0.0255, 0.955), (-0.018, 0.99), (0.0, 1.0), (0.018, 0.99), (0.0255, 0.955), (0.027, 0.90))
    n = len(round_)
    for x, k in layers:
        vs += [cen + (p - cen) * k + V((x, 0, 0)) for p in round_]
    for a in range(len(layers) - 1):
        fs += [[a * n + j, a * n + (j + 1) % n, (a + 1) * n + (j + 1) % n, (a + 1) * n + j] for j in range(n)]
    for a, x in ((0, -0.033), ((len(layers) - 1) * n, 0.033)):      # its sides, a little full
        k = len(vs)
        vs += [cen + (p - cen) * 0.5 + V((x, 0, 0)) for p in round_] + [cen + V((x * 1.03, 0, 0))]
        fs += [[a + j, a + (j + 1) % n, k + (j + 1) % n, k + j] for j in range(n)] + [[k + j, k + (j + 1) % n, k + n] for j in range(n)]
    fb.add(vs, fs, "bag")
    for s in (-1, 1):                                # a zip along the top of each side
        a, b = corners[0].lerp(corners[3], 0.20), corners[1].lerp(corners[2], 0.28)
        fb.tube([a.lerp(b, 0.10) + V((s * 0.0305, 0, 0)), a.lerp(b, 0.5) + V((s * 0.0325, 0, 0)), a.lerp(b, 0.90) + V((s * 0.0300, 0, 0))], 0.0022, "black", n=6, smooth=6)
        fb.box(a.lerp(b, 0.12) + V((s * 0.033, -0.010, 0)), (0.0025, 0.022, 0.006), "satin")
    for p, q, r0, ts in ((top_a, top_b, RT, (0.16, 0.5, 0.84)), (bend, BB, RD, (0.15, 0.6)), (BB, SEAT_TOP, RS, (0.3, 0.72))):      # its straps
        d = (q - p).normalized()
        for t in ts:
            fb.lathe(p.lerp(q, t), [(-0.011, r0 + 0.0006), (-0.010, r0 + 0.0022), (0.010, r0 + 0.0022), (0.011, r0 + 0.0006)], "black", n=20, axis=d)


# --------------------------------------------- the chain's path; the mech is on the frame
PITCH = 0.0127
ring_r, cog_r = SPEC["ring"] * PITCH / (2 * pi), SPEC["cog"] * PITCH / (2 * pi)
RING_X, COG_X = (-0.046, -0.046) if BMX else (-0.052 - CX, -0.0525 - DX)
UP, LOW = REAR + V((0, -0.128, 0.012)), REAR + V((0, -0.208, 0.046))
circles = [(V((BB.z, BB.y)), ring_r), (V((LOW.z, LOW.y)), 0.024), (V((UP.z, UP.y)), -0.024), (V((REAR.z, REAR.y)), cog_r)]
if BMX:                                              # one gear: no mech
    circles = [circles[0], circles[3]]
outs, ins = [], []
for i in range(len(circles)):
    (c1, r1), (c2, r2) = circles[i], circles[(i + 1) % len(circles)]
    v = c2 - c1
    D = v.length
    u = v / D
    co = (r1 - r2) / D
    nn = u * co + V((-u.y, u.x)) * sqrt(1 - co * co)
    outs.append(c1 + nn * r1)
    ins.append(c2 + nn * r2)
path = []
for i in range(len(circles)):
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
    json.dump({"links": links, "sub": SUB, "teeth": SPEC["ring"], "jockey_teeth": 12, "jockeys": [] if BMX else [[COG_X, UP.y, UP.z], [COG_X, LOW.y, LOW.z]], "run": run}, out, separators=(",", ":"))
for name, w in (("LinkOuter", 0.0029), ("LinkInner", 0.0017)):
    k = Part(name)
    for s in (-1, 1):
        k.box(V((s * w, 0, 0)), (0.0010, 0.0078, 0.0165), "chain")
    k.tube([V((-0.0031, 0, -PITCH / 2)), V((0.0031, 0, -PITCH / 2))], 0.0024, "chain", n=6)
    k.done()
if not BMX:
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
    hang = REAR + V((-0.080 - DX, -0.020, -0.004))
    f.tube([REAR + V((-0.079 - DX, 0, 0)), hang], 0.008, "satin", n=10)
    knuckle = UP + V((-0.066 - DX, 0.016, 0))
    f.lathe(hang, [(-0.013, 0.010), (-0.011, 0.0135), (0.006, 0.0135)], "satin", n=18)
    for a, b in ((-0.010, -0.004), (0.010, 0.012)):      # the two links its body swings on
        f.tube([hang + V((-0.010, -0.006, a)), hang.lerp(knuckle, 0.5) + V((-0.010, 0, (a + b) / 2 - 0.006)), knuckle + V((-0.006, 0, b))], [0.0075, 0.0065, 0.0085], "satin", n=10, smooth=4, oval=1.25)
    f.lathe(UP + V((-0.068 - DX, 0.006, -0.004)), [(-0.014, 0.016), (-0.012, 0.0195), (0.010, 0.0195), (0.012, 0.016)], "satin", n=20)
    f.tube([hang + V((-0.004, -0.02, -0.02)), REAR + V((-0.083 - DX, 0.005, -0.055)), REAR + V((-0.080 - DX, 0.02, 0.0)), REAR + V((-0.074 - DX, -0.018, 0.075)), BB + V((-0.045, -0.006, -0.11)), BB + V((-0.02, -0.018, -0.02))], 0.0024, "black", n=6, smooth=6)
f.done()
if PACK:
    fb.done()
    bo_.done()

# --------------------------------------------------- fork, stem and bars: they turn
g = Part("Steer", HEAD_FOOT)
gb = Part("SteerBags", HEAD_FOOT)
g.lathe(HEAD_FOOT, [(-0.008, RH - 0.001), (-0.006, RH + 0.0025), (0.0, RH + 0.0023)], "satin", n=28, axis=AXIS)
crown = HEAD_FOOT - AXIS * 0.022
LEG = 0.030                                          # the legs stand this far ahead of the steerer
span = (HEAD_FOOT - FRONT).dot(AXIS)
if TRAIL:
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
elif BMX:                                            # straight, tapering legs, the axle in plates a little ahead of them
    for s in (-1, 1):
        x = V((s, 0, 0))
        end = FRONT + x * (0.0615 + FX)
        foot = HEAD_FOOT + x * 0.0560 - AXIS * (span - 0.010) + AHEAD * 0.010
        g.tube([HEAD_FOOT - AXIS * 0.012, HEAD_FOOT - AXIS * 0.016 + x * 0.018, HEAD_FOOT - AXIS * 0.032 + x * 0.039, HEAD_FOOT - AXIS * 0.062 + x * 0.0465, (HEAD_FOOT - AXIS * 0.062 + x * 0.0465).lerp(foot, 0.5), foot],
               [0.0190, 0.0178, 0.0165, 0.0160, 0.0140, 0.0098], "paint", n=20, smooth=6)
        g.tube([foot + AXIS * 0.014, end - AHEAD * 0.004], [0.0100, 0.0110], "paint", n=14, smooth=0)
        g.lathe(end, [(-0.0035, 0.0125), (-0.0028, 0.0138), (0.0028, 0.0138), (0.0035, 0.0125)], "paint", n=20)
        g.lathe(end + x * 0.0040, [(-0.001, 0.0118), (0.0012, 0.0118), (0.0012, 0.0084), (0.0078, 0.0084), (0.0084, 0.0066)], "satin", n=18, axis=x)
        g.lathe(end + x * 0.0120, [(0.0, 0.0047), (0.0050, 0.0047), (0.0056, 0.0036)], "satin", n=12, axis=x)
else:
    # A rigid fork: shoulders over the tyre, and blades that sweep down and forward to the axle.
    kind = "black" if PACK else "paint"
    wide = 0.058 if PACK else 0.081 if FAT else 0.047
    low = HEAD_FOOT - AXIS * 0.030
    g.tube([HEAD_FOOT - AXIS * 0.006, HEAD_FOOT - AXIS * 0.026], [RH, RH - 0.002], kind, n=26)
    for s in (-1, 1):
        x = V((s, 0, 0))
        end = FRONT + x * (0.0615 + FX)
        knee = low + x * wide - AXIS * 0.040 + AHEAD * 0.004
        g.tube([HEAD_FOOT - AXIS * 0.017, low + x * wide * 0.62 + AXIS * 0.006, knee, knee.lerp(end, 0.35) - AHEAD * 0.004, knee.lerp(end, 0.75) - AHEAD * 0.005, end + AXIS * 0.012],
               [0.0215, 0.0190, 0.0170, 0.0150, 0.0118, 0.0100] if PACK else [0.0230, 0.0200, 0.0180, 0.0155, 0.0115, 0.0095], kind, n=18, smooth=6, oval=1.25)
        g.lathe(end, [(-0.0065, 0.0125), (-0.0055, 0.0142), (0.0055, 0.0142), (0.0065, 0.0125)], kind, n=20)
        g.lathe(end + x * 0.0068, [(-0.001, 0.0085), (0.0018, 0.0085), (0.0018, 0.004), (0.0002, 0.0035)], "satin", n=16)
        out_ = (knee - end).normalized()
        for t in (0.42, 0.55, 0.68):                 # threads for carrying things
            g.lathe(knee.lerp(end, t) + x * 0.0135 - AHEAD * 0.004, [(-0.002, 0.0042), (0.0022, 0.0038)], "steel", n=8)
        if PACK:                                     # a rolled bag strapped to each leg
            c = knee.lerp(end, 0.53) + x * 0.062 - AHEAD * 0.002
            gb.lathe(c, [(-0.108, 0.018), (-0.104, 0.036), (-0.092, 0.0445), (-0.03, 0.0465), (0.04, 0.0455), (0.084, 0.0425), (0.097, 0.033), (0.104, 0.024), (0.124, 0.021), (0.128, 0.012)], "bag", n=26, axis=out_)
            gb.box(c - x * 0.048, (0.006, 0.175, 0.022), "satin", y=out_)
            for t in (-0.055, 0.045):
                gb.lathe(c + out_ * t, [(-0.0095, 0.0462), (-0.0085, 0.0478), (0.0085, 0.0478), (0.0095, 0.0462)], "black", n=26, axis=out_)
                gb.box(c + out_ * t + x * 0.046 + AHEAD * 0.012, (0.008, 0.026, 0.018), "satin", y=out_)
if BMX:                                              # a stem that holds the bar on its top, and tall bars with a brace
    ST = HEAD_TOP + AXIS * 0.033
    CL = ST + AHEAD * SPEC["stem"] + AXIS * 0.016
    g.lathe(ST, [(-0.020, 0.0185), (-0.018, 0.0205), (0.016, 0.0205), (0.018, 0.0190)], "black", n=28, axis=AXIS)
    g.lathe(ST + AXIS * 0.020, [(-0.003, 0.0175), (0.002, 0.0175), (0.004, 0.0140)], "satin", n=24, axis=AXIS)
    g.box(ST.lerp(CL, 0.48) - AXIS * 0.006, (0.046, 0.028, 0.050), "black", y=AXIS)
    g.box(CL - AXIS * 0.010, (0.054, 0.020, 0.040), "black", y=AXIS)
    g.box(CL + AXIS * 0.0115, (0.054, 0.013, 0.040), "black", y=AXIS, taper=0.9)
    for s in (-1, 1):
        for k_ in (-1, 1):
            g.lathe(CL + V((s * 0.019, 0, 0)) + AXIS * 0.018 + AHEAD * (k_ * 0.0145), [(-0.003, 0.0044), (0.0022, 0.0044)], "steel", n=10, axis=AXIS)
        g.tube([ST + V((s * 0.0235, 0, 0)) - AHEAD * 0.014 + AXIS * 0.008, ST + V((s * 0.0235, 0, 0)) - AHEAD * 0.014 - AXIS * 0.012], 0.0036, "steel", n=8)
    mirror = lambda p: V((-p.x, p.y, p.z))
    at = lambda x, u_, b_: CL + V((x, 0, 0)) + AXIS * u_ + V((0, 0, -b_))
    bar = [at(*q) for q in ((0, 0, 0), (0.040, 0, 0), (0.058, 0.003, 0), (0.072, 0.014, 0), (0.084, 0.036, 0), (0.108, 0.084, 0), (0.137, 0.142, 0), (0.151, 0.169, 0), (0.166, 0.188, 0.001), (0.188, 0.1975, 0.004), (0.212, 0.2000, 0.0085), (0.290, 0.2035, 0.0235), (0.3734, 0.2075, 0.0400))]
    g.tube([mirror(p) for p in bar[:0:-1]] + bar, 0.0111, "black", n=18, smooth=5)
    g.tube([at(-0.139, 0.147, 0), at(0.139, 0.147, 0)], 0.0088, "black", n=14)
    out = (bar[-1] - bar[-2]).normalized()
    for s in (-1, 1):
        fl = (lambda p: p) if s > 0 else mirror
        o, end = fl(out), fl(bar[-1])
        prof = [(-0.154, 0.0148), (-0.153, 0.0160)]
        for k in range(24):                          # flangeless grips, ribbed
            a = -0.150 + k * 0.0060
            prof += [(a, 0.0156), (a + 0.0010, 0.0166), (a + 0.0042, 0.0166), (a + 0.0052, 0.0156)]
        prof += [(-0.003, 0.0166), (0.001, 0.0160)]
        g.lathe(end, prof, "rubber", n=20, axis=o)
        g.lathe(end, [(0.0, 0.0150), (0.004, 0.0150), (0.0055, 0.0120)], "black", n=18, axis=o)
    o, c = mirror(out), mirror(bar[-1]) - mirror(out) * 0.166      # the back brake's lever, on the right
    fwd = V((0, -0.52, 0.85)).normalized()
    g.lathe(c, [(-0.006, 0.0135), (-0.005, 0.0155), (0.005, 0.0155), (0.006, 0.0135)], "satin", n=18, axis=o)
    body = c + fwd * 0.022
    g.tube([body - o * 0.020, body, body + o * 0.012], [0.0055, 0.0085, 0.0080], "satin", n=12)
    piv_ = body + o * 0.008 + fwd * 0.004
    g.tube([piv_, piv_ + o * 0.018 + fwd * 0.018, piv_ + o * 0.050 + fwd * 0.016, piv_ + o * 0.078 + fwd * 0.018], [0.0055, 0.0048, 0.0050, 0.0056], "satin", n=10, smooth=5, oval=1.4)
    # Its cable loops out ahead of the bars and back to the frame.
    b0 = body - o * 0.020
    g.tube([b0, b0 + V((0.060, 0.006, 0.022)), V((-0.030, b0.y - 0.006, b0.z + 0.085)), V((0.020, b0.y - 0.060, b0.z + 0.165)), V((0.036, b0.y - 0.170, b0.z + 0.205)), V((0.040, CABLE.y + 0.055, CABLE.z + 0.120)), V((0.034, CABLE.y + 0.006, CABLE.z + 0.045)), CABLE], 0.0025, "black", n=7, smooth=8)
else:
    # Spacers, stem, bars.
    for k in range(2):
        g.lathe(HEAD_TOP + AXIS * (0.0135 + k * 0.0102), [(-0.0049, 0.0172), (0.0049, 0.0172)], "satin", n=24, axis=AXIS)
    ST = HEAD_TOP + AXIS * 0.050
    g.lathe(ST, [(-0.021, 0.0175), (-0.019, 0.0192), (0.019, 0.0192), (0.021, 0.0175)], "black", n=24, axis=AXIS)
    g.lathe(ST + AXIS * 0.023, [(-0.003, 0.0165), (0.002, 0.0165), (0.0045, 0.013)], "satin", n=24, axis=AXIS)
    CL = ST + AHEAD * SPEC["stem"]
    if TRAIL:
        g.box(ST.lerp(CL, 0.5), (0.034, 0.030, 0.050), "black", y=AXIS, taper=0.92)
    else:
        g.tube([ST, ST.lerp(CL, 0.3), ST.lerp(CL, 0.8), CL], [0.0180, 0.0158, 0.0158, 0.0178], "black", n=18, smooth=4)
    g.lathe(CL, [(-0.024, 0.0205), (-0.022, 0.0225), (0.022, 0.0225), (0.024, 0.0205)], "black", n=24)
    for s in (-1, 1):
        for k in (-1, 1):
            g.lathe(CL + V((s * 0.015, 0, 0)) + AXIS * (k * 0.0135) + AHEAD * 0.0185, [(-0.004, 0.0038), (0.0015, 0.0038)], "steel", n=8, axis=AHEAD)
if BMX:
    pass
elif not GRAVEL:
    RISE = V((0, 0.024 if TRAIL else 0.012, 0))
    bar = []
    for x, up, back in ((0.0, 0, 0), (0.035, 0, 0), (0.075, 0.12, 0.002), (0.155, 0.92, 0.010), (0.19, 1.0, 0.014), (0.38, 1.13, 0.040 if TRAIL else 0.062)):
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
        if s > 0 and not TRAIL:
            g.tube(hose[:3] + [HEAD_TOP + AHEAD * 0.050 + V((0.030, -0.03, 0)), HEAD_FOOT + AHEAD * 0.040 + V((0.040, -0.02, 0)), low + V((0.078 + FX * 1.3, -0.09, -0.018)), FRONT + V((0.082 + FX, 0.16, -0.045)), FRONT + V((0.066 + FX, 0.092, -0.042))], 0.0026, "black", n=6, smooth=7)
        elif s > 0:
            g.tube(hose[:3] + [CL + V((0.072, -0.11, 0.06)), crown + AHEAD * (LEG + 0.030) + V((0.066, -0.03, 0)), arch + AHEAD * 0.022 + V((0.088, -0.03, 0)), FRONT + V((0.094, 0.16, -0.045)), FRONT + V((0.072, 0.092, -0.048))], 0.0026, "black", n=6, smooth=7)
        else:
            g.tube(hose, 0.0026, "black", n=6, smooth=7)
        g.tube([pod - o * 0.016, pod - o * 0.06 + V((0, -0.01, 0.045)), CL + V((s * 0.040, -0.055, 0.050)), CL + V((s * 0.012, -0.085, 0.022)), inn - V((s * 0.010, 0.003, 0))], 0.0022, "black", n=6, smooth=7)
    g.box(FRONT + V((0.050 if TRAIL else 0.046 + FX, 0.078, -0.042)), (0.036, 0.056, 0.028), "satin", y=AXIS, taper=0.85)        # front caliper
    if PACK:                                             # a roll strapped under the bars
        c = CL + V((0, -0.070, 0.088))
        gb.lathe(c, [(-0.262, 0.020), (-0.258, 0.030), (-0.236, 0.034), (-0.226, 0.052), (-0.208, 0.064), (-0.18, 0.068), (0.0, 0.069), (0.18, 0.068), (0.208, 0.064), (0.226, 0.052), (0.236, 0.034), (0.258, 0.030), (0.262, 0.020)], "bag", n=34)
        for x in (-0.095, 0.095):
            e = V((x, 0, 0))
            gb.lathe(c + e, [(-0.0125, 0.0690), (-0.0115, 0.0708), (0.0115, 0.0708), (0.0125, 0.0690)], "black", n=34)
            gb.tube([c + e + V((0, 0.060, -0.034)), CL + e + V((0, 0.016, 0.012)), CL + e + V((0, 0.020, -0.006)), CL + e + V((0, 0.004, -0.018)), c + e + V((0, 0.030, -0.062))], 0.006, "black", n=8, smooth=4, oval=0.5)
            gb.box(c + e + V((0, 0.020, 0.069)), (0.026, 0.030, 0.008), "satin", y=V((0, 1, -0.3)))
        for s in (-1, 1):
            gb.tube([c + V((s * 0.256, 0.022, 0)), c + V((s * 0.272, 0.0, 0)), c + V((s * 0.256, -0.022, 0))], 0.0045, "black", n=7, smooth=4, oval=1.6)
else:
    # Drop bars, flared, taped from beside the stem to their ends; brake and gears in one lever.
    bar = [CL + V(q) for q in ((0.0, 0, 0), (0.035, 0, 0), (0.10, 0, 0), (0.165, 0, 0.001), (0.196, -0.001, 0.016), (0.205, -0.004, 0.048), (0.209, -0.020, 0.074), (0.214, -0.050, 0.087),
                               (0.221, -0.083, 0.078), (0.228, -0.108, 0.050), (0.233, -0.119, 0.012), (0.236, -0.123, -0.030))]
    mirror = lambda p: V((-p.x, p.y, p.z))
    g.tube([mirror(p) for p in bar[:0:-1]] + bar, [0.0118] * 9 + [0.0135, 0.0159, 0.0159, 0.0159, 0.0135] + [0.0118] * 9, "black", n=16, smooth=5)
    HOOD = bar[5] + V((0.001, 0.016, 0.030))
    for s in (-1, 1):
        fl = (lambda p: p) if s > 0 else mirror
        w = lambda x, y, z: fl(HOOD + V((x, y, z)))
        # The tape, wound on with a small ridge at each turn.
        line = []
        for i in range(2, len(bar) - 1):
            a, b, c, d = bar[i - 1], bar[i], bar[i + 1], bar[min(i + 2, len(bar) - 1)]
            line += [0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3) for t in [k / 24 for k in range(24)]]
        line.append(bar[-1])
        even, walked = [line[0]], 0.0
        for a, b in zip(line, line[1:]):
            walked += (b - a).length
            if walked >= 0.0042:
                even.append(b)
                walked = 0.0
        g.tube([fl(q) for q in even], [0.0152 + (0.0011 if k % 3 == 1 else 0.0004 if k % 3 == 2 else 0.0) for k in range(len(even))], "tape", n=14)
        g.lathe(fl(even[0]), [(-0.006, 0.0140), (-0.005, 0.0156), (0.005, 0.0156), (0.006, 0.0140)], "satin", n=16, axis=fl(even[1]) - fl(even[0]))
        g.lathe(fl(bar[-1]), [(-0.002, 0.0160), (0.003, 0.0160), (0.006, 0.012)], "black", n=16, axis=fl(bar[-1]) - fl(bar[-2]))
        # Hood: the body a hand rests on, rising to a horn at its front.
        g.tube([w(0, -0.016, -0.036), w(0, -0.004, -0.018), w(0, 0.000, 0.010), w(-0.001, 0.003, 0.036), w(-0.002, 0.014, 0.056), w(-0.003, 0.030, 0.066), w(-0.003, 0.041, 0.065)],
               [0.0155, 0.0165, 0.0160, 0.0165, 0.0165, 0.0130, 0.0070], "rubber", n=16, smooth=6, oval=1.18)
        # The brake's lever, with the shift paddle behind it.
        g.tube([w(0, 0.000, 0.058), w(0.002, -0.022, 0.071), w(0.006, -0.060, 0.072), w(0.012, -0.098, 0.060), w(0.017, -0.122, 0.060)], [0.0085, 0.0070, 0.0062, 0.0062, 0.0050], "satin", n=10, smooth=6, oval=0.62)
        g.tube([w(-0.004, -0.012, 0.050), w(-0.002, -0.040, 0.056), w(0.004, -0.076, 0.050), w(0.008, -0.092, 0.045)], [0.0050, 0.0055, 0.0075, 0.0050], "black", n=8, smooth=5, oval=0.45)
        # Hoses leave the tape by the stem and go in at the headset's top; the front brake's runs on down its blade.
        inn = HEAD_TOP + AXIS * 0.008 + AHEAD * 0.022 + V((s * 0.007, 0, 0))
        q = fl(even[0])
        g.tube([q + V((s * 0.01, -0.013, 0.004)), q + V((s * -0.018, -0.022, 0.018)), CL + V((s * 0.030, -0.045, 0.018)), inn], 0.0025, "black", n=6, smooth=7)
    g.tube([low + V((0.050, -0.06, -0.018)), FRONT + V((0.070, 0.20, -0.055)), FRONT + V((0.064, 0.092, -0.040))], 0.0025, "black", n=6, smooth=6)
    g.box(FRONT + V((0.045, 0.074, -0.040)), (0.032, 0.046, 0.024), "satin", y=AXIS, taper=0.85)        # front caliper
g.done()
if PACK:
    gb.done()


# ------------------------------------------------------------------------- wheels
def wheel(name, c, rotor, cogs):
    w = Part(name, c)
    c = V(c)
    half = 0.0735 + DX if cogs else 0.055 + FX
    # Tyre: its carcass, then the knobs: two rows down the middle, one between, one on each shoulder.
    sec = SPEC["sec"]
    mid_r = R - sec * 0.965 - (0.0021 if GRAVEL else 0.0012 if BMX else 0.0036)
    DR = -0.0575 if BMX else 0.0                     # a 24 in rim, not a 29 in one
    prof = []
    for k in range(17):
        a = radians(-128 + 256 * k / 16)
        prof.append((sin(a) * sec * 1.0, mid_r + cos(a) * sec * 0.965 if TRAIL or cos(a) > 0 else max(mid_r + cos(a) * sec * 0.965, 0.3165 + DR if not FAT else 0.2835)))
    w.lathe(c, prof, "rubber", n=72, closed=True)
    rows = 76 if not GRAVEL else 104
    knobs = FAT and [(s_ * th, off, sx, sz, h) for th, off, sx, sz, h in ((8.5, 0.0, 0.0125, 0.0145, 0.0046), (25, 0.5, 0.0120, 0.0130, 0.0042), (41, 0.0, 0.0115, 0.0130, 0.0042), (59, 0.5, 0.0120, 0.0160, 0.0048)) for s_ in (-1, 1)]
    if BMX:                                          # a street tread: low ribs slanting out from the middle
        rows = 110
        knobs = [(s_ * th, off, sx, sz, h) for th, off, sx, sz, h in ((9, 0.0, 0.0078, 0.0112, 0.0022), (27, 0.35, 0.0078, 0.0112, 0.0022), (45, 0.7, 0.0078, 0.0112, 0.0022), (62, 1.05, 0.0070, 0.0112, 0.0022)) for s_ in (-1, 1)]
    for k in range(rows):
        for th, off, sx, sz, h in knobs or ((-9, 0.0, 0.0078, 0.0125, 0.0042), (9, 0.0, 0.0078, 0.0125, 0.0042), (-31, 0.5, 0.0088, 0.0115, 0.0038), (31, 0.5, 0.0088, 0.0115, 0.0038),
                                   (-57, 0.0, 0.0095, 0.0150, 0.0044), (57, 0.0, 0.0095, 0.0150, 0.0044)) if not GRAVEL else (
                                   (0, 0.0, 0.0085, 0.0150, 0.0026), (-24, 0.5, 0.0052, 0.0080, 0.0024), (24, 0.5, 0.0052, 0.0080, 0.0024), (-44, 0.0, 0.0054, 0.0085, 0.0028), (44, 0.0, 0.0054, 0.0085, 0.0028), (-62, 0.5, 0.0056, 0.0100, 0.0030), (62, 0.5, 0.0056, 0.0100, 0.0030)):
            a = 2 * pi * (k + off) / rows
            rad = V((0, sin(a), cos(a)))
            t = radians(th)
            n = V((1, 0, 0)) * sin(t) + rad * cos(t)
            p = c + V((sin(t) * sec, 0, 0)) + rad * (mid_r + cos(t) * sec * 0.965)
            w.box(p + n * (h * 0.5 - 0.0012), (sx, h, sz), "rubber", x=V((1, 0, 0)) * cos(t) - rad * sin(t), y=n, taper=0.8)
    if FAT:                                          # a rim 8 cm wide, and its strip showing through the holes between the spokes
        w.lathe(c, [(-0.040, 0.2880), (-0.040, 0.2770), (-0.036, 0.2735), (-0.012, 0.2705), (0.012, 0.2705), (0.036, 0.2735), (0.040, 0.2770), (0.040, 0.2880), (0.0, 0.2780)], "black", n=72, closed=True)
        for k in range(32):
            a = 2 * pi * (k + 0.5) / 32
            rad = V((0, sin(a), cos(a)))
            w.box(c + rad * 0.2702, (0.030, 0.0016, 0.026), "satin", y=rad)
    else:
        w.lathe(c, [(a_, b_ + DR) for a_, b_ in ((-0.0165, 0.3225), (-0.0165, 0.309), (-0.0145, 0.301), (-0.008, 0.2935), (0.0, 0.2915), (0.008, 0.2935), (0.0145, 0.301), (0.0165, 0.309), (0.0165, 0.3225), (0.0, 0.3145))], "black", n=72, closed=True)
    # Hub, with a flange for the spokes each side.
    fl = ((-0.034, 0.054) if cogs else (-0.050, 0.044)) if FAT else (-0.020, 0.034) if cogs else (-0.033, 0.026)
    if BMX:
        fl = (-0.022, 0.034) if cogs else (-0.033, 0.033)
    at_rim, apart = (0.2710, 0.018) if FAT else (0.2925 + DR, 0.003)
    w.lathe(c, [(-half + 0.003, 0.0095), (-half + 0.003, 0.0125), (fl[0] - 0.006, 0.0165), (fl[0] - 0.0025, 0.0290), (fl[0] + 0.0015, 0.0290), (fl[0] + 0.006, 0.0190), (0.0, 0.0165), (fl[1] - 0.006, 0.0190), (fl[1] - 0.0015, 0.0290), (fl[1] + 0.0025, 0.0290), (fl[1] + 0.006, 0.0165), (half - 0.003, 0.0125), (half - 0.003, 0.0095)], "satin", n=28)
    n = 36 if BMX else 32
    for k in range(n):
        side = k % 2
        lead = 1 if (k // 2) % 2 else -1
        a = 2 * pi * k / n
        b = a + lead * radians(62)
        p0 = c + V((fl[side] + lead * 0.001, sin(b) * 0.0262, cos(b) * 0.0262))
        p1 = c + V(((-apart, apart)[side], sin(a) * at_rim, cos(a) * at_rim))
        w.tube([p0, p1], 0.00115, "black", n=5)
        w.tube([p1, p1 + (p0 - p1).normalized() * 0.013], 0.0021, "satin", n=6)
    w.tube([c + V((0.0, 0.0, at_rim)), c + V((0.0, 0.0, at_rim - 0.0405))], 0.003, "black", n=8)             # valve
    if BMX:
        if cogs:
            r = ring_r * SPEC["cog"] / SPEC["ring"]
            w.ring_gear(c, SPEC["cog"], r, COG_X - 0.0014, COG_X + 0.0014, 0.0100, "chain")
            w.lathe(c, [(-0.050, 0.0115), (-0.030, 0.0125)], "satin", n=20)
        return w.done()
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
        teeth = SPEC["teeth"]
        for i, t in enumerate(teeth):
            x = -0.0290 - DX - i * 0.0034
            r = t * PITCH / (2 * pi)
            w.ring_gear(c, t, r, x - 0.0009, x + 0.0009, max(r - 0.016, 0.014), "chain" if i < 2 else "steel")
            if t > 23:
                for k in range(6):
                    a = 2 * pi * k / 6 + i * 0.12
                    rad = V((0, sin(a), cos(a)))
                    w.box(c + V((x, 0, 0)) + rad * (r * 0.5), (0.0018, r - 0.016, 0.006), "chain" if i < 2 else "steel", y=rad)
        w.lathe(c, [(-0.069 - DX, 0.0155), (-0.028 - DX, 0.0165)], "satin", n=20)
    return w.done()


wheel("WheelFront", FRONT, 0.090 if not GRAVEL else 0.080, False)
wheel("WheelRear", REAR, 0.080 if not GRAVEL else 0.070, True)

# --------------------------------------------------------------- cranks and pedals
k = Part("Crank", BB)
k.ring_gear(BB, SPEC["ring"], ring_r, RING_X - 0.0014, RING_X + 0.0014, ring_r - 0.011, "satin" if not BMX else "black")
for i in range(4):
    a = 2 * pi * i / 4 + pi / 4
    rad = V((0, sin(a), cos(a)))
    k.box(BB + V((RING_X - 0.001, 0, 0)) + rad * ((ring_r + 0.007) / 2), (0.0042, ring_r - 0.0187 if not GRAVEL else ring_r - 0.025, 0.013), "satin", y=rad, taper=0.7)
k.lathe(BB, [(-0.066 - CX, 0.0125), (0.066 + CX, 0.0125)], "satin", n=20)
CR = 0.17
for s in (-1, 1):
    d = V((0, s, 0))                                # -X arm down
    p0, p1 = BB + V((s * (0.064 + CX), 0, 0)), BB + V((s * (0.086 + CX), 0, 0)) + d * CR
    k.lathe(p0, [(-0.010, 0.0185), (-0.008, 0.0200), (0.008, 0.0195), (0.010, 0.0170)], "satin", n=24)
    k.lathe(p0 + V((s * 0.0105, 0, 0)), [(-0.001, 0.0115), (0.0012, 0.0115), (0.0012, 0.0055), (0.0, 0.005)] if s > 0 else [(-0.0012, 0.0055), (-0.0012, 0.0115), (0.001, 0.0115)], "black", n=18)
    if BMX:                                          # a round steel tube with a boss at each end
        k.lathe(p0, [(-0.013, 0.0160), (-0.011, 0.0180), (0.011, 0.0180), (0.013, 0.0160)], "black", n=24)
        k.tube([p0, p0.lerp(p1, 0.5), p1], [0.0128, 0.0120, 0.0108], "black", n=18)
        k.lathe(p1, [(-0.0095, 0.0125), (-0.0085, 0.0138), (0.0085, 0.0138), (0.0095, 0.0125)], "black", n=20)
        k.tube([p1, p1 + V((s * 0.022, 0, 0))], 0.0055, "steel", n=12)
        continue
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
            p.tube([V((a, u * (T / 2 - 0.001), s * b)), V((a, u * (T / 2 + 0.0032), s * b))], 0.0016, "black" if BMX else "steel", n=6)
p.done()

# ------------------------------------------------------------ saddle and its post
q = Part("Saddle")
qb = Part("SaddleBags")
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
    if BMX:                                          # padded, short, its nose turned up
        top = 0.030 * max(0.0, (t - 0.35) / 0.65) ** 1.7 + 0.016 * max(0.0, (0.35 - t) / 0.35) ** 1.6 - 0.014 * max(0.0, (t - 0.90) / 0.10) ** 2
        wide = max(wide, 0.0235 * sqrt(max(0.02, 1 - ((t - 0.90) / 0.1035) ** 2)) if t > 0.90 else 0.0235 if t > 0.5 else wide)
    for j in range(COLS):
        u = -1 + 2 * j / (COLS - 1)
        drop_ = (0.030 * abs(u) ** 2.6 + 0.004 * u * u) * min(1.0, 0.25 + 0.75 * wide / 0.021)
        if BMX:
            drop_ = (0.034 * abs(u) ** 3.0 + 0.005 * u * u) * min(1.0, 0.35 + 0.65 * wide / 0.0235)
        groove = 0.0 if BMX else -0.005 * math.exp(-(u * wide / 0.008) ** 2) * (1 if 0.12 < t < 0.8 else 0)
        vs.append(V((u * wide, top - drop_ + groove, z)))
for i in range(ROWS):                                # the shell underneath, a little inside
    for j in range(COLS):
        b = vs[i * COLS + j]
        u = -1 + 2 * j / (COLS - 1)
        vs.append(V((b.x * 0.94, min(b.y - 0.004, vs[i * COLS].y - 0.001) if abs(u) > 0.9 else vs[i * COLS].y + 0.002 - (0.006 if BMX else 0.0), b.z * 0.985)))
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
if BMX:                                              # on one bolt, no rails
    q.tube([V((0, -0.022, -0.050)), V((0, -0.034, -0.020)), V((0, -0.030, 0.030))], [0.010, 0.019, 0.010], "black", n=16, smooth=4)
for s in () if BMX else (-1, 1):
    q.tube([V((s * 0.030, -0.026, -0.105)), V((s * 0.024, -0.046, -0.072)), V((s * 0.022, -0.050, -0.045)), V((s * 0.022, -0.050, 0.030)), V((s * 0.016, -0.036, 0.075)), V((s * 0.009, -0.022, 0.105))], 0.0036, "steel", n=8, smooth=5)

if PACK:                                             # a seat pack, strapped to the saddle's rails and the post
    def pack(t):                                     # its middle line, tail up, and how wide and tall it is there
        return V((0, -0.105 + 0.030 * t, -0.085 - 0.345 * t)), 0.036 + 0.036 * sin(min(1.0, t * 1.35) * pi / 2), 0.040 + 0.030 * sin(min(1.0, t * 1.5) * pi / 2)
    vs, fs, n, rows = [], [], 22, 22
    for i in range(rows):
        t = i / (rows - 1)
        c, wd, ht = pack(t)
        k = sqrt(max(0.03, 1 - ((0.07 - t) / 0.0705) ** 2)) if t < 0.07 else (sqrt(max(0.06, 1 - ((t - 0.84) / 0.165) ** 2)) if t > 0.84 else 1.0)
        for j_ in range(n):
            a = 2 * pi * j_ / n
            e = lambda v: math.copysign(abs(v) ** 0.72, v)          # squarish
            vs.append(c + V((e(cos(a)) * wd * (k if t < 0.5 else 1 - (1 - k) * 0.35), e(sin(a)) * ht * k, 0)))
    fs = [[i * n + j_, i * n + (j_ + 1) % n, (i + 1) * n + (j_ + 1) % n, (i + 1) * n + j_] for i in range(rows - 1) for j_ in range(n)] + [list(range(n))[::-1], list(range((rows - 1) * n, rows * n))]
    qb.add(vs, fs, "bag")
    for t in (0.30, 0.62, 0.84):
        c, wd, ht = pack(t)
        ring = [c + V((math.copysign(abs(cos(a)) ** 0.72, cos(a)) * (wd + 0.0015), math.copysign(abs(sin(a)) ** 0.72, sin(a)) * (ht + 0.0015), 0)) for a in [2 * pi * (k + 0.5) / 28 for k in range(28)]]
        qb.tube(ring, 0.0035, "black", n=6, closed=True, oval=2.2)
    for s in (-1, 1):
        qb.tube([V((s * 0.023, -0.050, -0.050)), V((s * 0.046, -0.062, -0.120)), pack(0.30)[0] + V((s * 0.060, 0.030, 0))], 0.0055, "black", n=7, smooth=4, oval=0.5)
    qb.box(pack(0.985)[0] + V((0, 0.0, -0.006)), (0.060, 0.014, 0.010), "satin")

q.done()
if PACK:
    qb.done()

# The post's top is where the saddle's rails are; it goes down into the seat tube.
o = Part("Post")
if BMX:                                              # a long one: these riders sit high, as on every bike
    o.tube([V((0, 0.018, 0)), V((0, 0.004, 0)), V((0, -0.016, 0)), V((0, -0.44, 0))], [0.0165, 0.0165, 0.0127, 0.0127], "black", n=24)
else:
    o.lathe(V((0, 0, 0)), [(-0.019, 0.011), (-0.016, 0.0135), (0.016, 0.0135), (0.019, 0.011)], "satin", n=20)
    for s in (-1, 1):
        o.box(V((s * 0.022, 0.0, 0)), (0.010, 0.016, 0.036), "satin")
    o.tube([V((0, -0.006, 0)), V((0, -0.020, 0))], [0.0125, 0.0135], "satin", n=20)
    o.tube([V((0, -0.018, 0)), V((0, -0.34, 0))], 0.0135, "stanchion" if TRAIL else "black", n=24)
o.done()

for n, p in {"grip_l": HOOD if GRAVEL else bar[-1] - out * 0.077 if BMX else bar[5] - out * 0.070, "seat": SEAT_TOP, "head_top": HEAD_TOP}.items():
    e = bpy.data.objects.new("at_" + n, None)
    e.location = (p.x, -p.z, p.y)
    bpy.context.scene.collection.objects.link(e)
    print("[bike] at_%s" % n, tuple(round(v, 4) for v in p))
print("[bike] front", tuple(round(v, 4) for v in FRONT), "rear", tuple(round(v, 4) for v in REAR), "bb", tuple(round(v, 4) for v in BB), "links", links)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_apply=False, export_animations=False)

if len(args) > 2:                                    # a picture to check it by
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
        sc.render.filepath = args[2].replace(".png", "_%d.png" % i)
        bpy.ops.render.render(write_still=True)
