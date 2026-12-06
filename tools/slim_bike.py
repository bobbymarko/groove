# Blender script: turn the Sketchfab "Bicycle m." model (Milionna, CC BY 4.0,
# https://sketchfab.com/3d-models/bicycle-m-f927bdf50ecd4848b89a8f0961270bc1)
# into the game's city bike, assets/bike/city_bike.glb.
#   blender --background --factory-startup --python tools/slim_bike.py -- <scene.gltf> <out.glb> [report]
# The Windows Store build's launcher drops everything after "--": the arguments
# can instead sit one per line in slim_bike.args beside this script.
#
# What it does:
#  - splits the model into its loose pieces and sorts them into the front
#    wheel, the rear wheel and the frame (a piece wholly inside a wheel's circle
#    is that wheel's), so the game can spin the wheels;
#  - drops the model's own cranks and pedals (the game draws turning ones);
#  - slims every group to about TARGET_TRIS triangles in all (from 656,000);
#  - keeps only the colour textures, at most TEX_MAX px (the cel shader reads no
#    normal or metal maps);
#  - turns and scales it to the game's bike: forward +Z, up +Y, metres, the
#    rear axle at z = -0.55 and the front at z = 0.62 (Rider's wheelbase),
#    tyres on y = 0. Each wheel's origin is its hub.
# "report" lists the parts (names, triangles, size) and stops.
import bpy, bmesh, sys, os, math, mathutils

if "--" in sys.argv:
    args = sys.argv[sys.argv.index("--") + 1:]
else:
    args = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "slim_bike.args"), encoding="utf-8").read().splitlines()
    args = [a.strip() for a in args if a.strip()]
src, out = args[0], args[1]
report = "report" in args

TARGET_TRIS = 24000
TEX_MAX = 1024
# The source model's measurements (Blender units, +X forward, +Z up), found with "report".
REAR_HUB = mathutils.Vector((-4.941, 0.0, 0.406))
FRONT_HUB = mathutils.Vector((3.852, 0.0, 0.406))
WHEEL_R = 2.65                ## a little past the tyre's outer edge (2.55)
HUB_HALF_WIDTH = 0.45         ## pieces reaching further sideways are not part of a wheel
SPOKE_INNER = 0.6             ## a spoke starts within this of the axle ...
SPOKE_OUTER = 1.4             ## ... and reaches past this toward the rim
TREAD_INNER = 2.0             ## pieces wholly between this and WHEEL_R are the tyre's (its knobs)
DROP = ["group19_mirrored_z_3", "_pCube18group20"]   ## its cranks and pedals (lying flat, they never turn) and its kickstand (down while riding)
GAME_REAR_Z, GAME_FRONT_Z = -0.55, 0.62

_log = open(out + ".log", "w", encoding="utf-8")
_print = print
def print(*a):
    _print(*a)
    _log.write(" ".join(str(x) for x in a) + chr(10))
    _log.flush()

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)


def meshes():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def bounds(o):
    pts = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    lo = mathutils.Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = mathutils.Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def select_only(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


total = sum(tris(o) for o in meshes())
print("[bike] %d mesh parts, %d triangles" % (len(meshes()), total))
if report:
    for o in sorted(meshes(), key=tris, reverse=True):
        lo, hi = bounds(o)
        print("[bike] %-40s %8d tris  size %s  centre %s" % (o.name, tris(o), tuple(round(v, 3) for v in hi - lo), tuple(round(v, 3) for v in (lo + hi) / 2)))
    sys.exit(0)

# Bake every transform into the vertices (the import nests the parts under scaled empties).
for o in meshes():
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes()[0]
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in list(bpy.context.scene.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o, do_unlink=True)

for o in meshes():
    if any(d in o.name for d in DROP) or tris(o) < 2:
        print("[bike] dropped", o.name)
        bpy.data.objects.remove(o, do_unlink=True)

# Sort each part's loose pieces (islands of connected faces) by wheel. A part
# that spans both wheels (all the spokes in one mesh) is split apart; pieces
# are found in bmesh and moved out with one separate per wheel, because one
# object per piece (thousands of chain links) takes Blender many minutes.
# A piece turns with a wheel if it lies within the hub's width and either
# wraps round the axle (tyre, rim, disc, hub) or runs from near the axle out
# toward the rim (a spoke), or sits in the tyre's band (a tread knob).
# Brake callipers and the derailleur do none of these.
def wheel_of(pts):
    lo_y = min(p.y for p in pts)
    hi_y = max(p.y for p in pts)
    if lo_y < -HUB_HALF_WIDTH or hi_y > HUB_HALF_WIDTH:
        return ""
    for name, hub in (("rear", REAR_HUB), ("front", FRONT_HUB)):
        r = [math.hypot(p.x - hub.x, p.z - hub.z) for p in pts]
        if max(r) > WHEEL_R:
            continue
        lo_x = min(p.x for p in pts) - hub.x
        hi_x = max(p.x for p in pts) - hub.x
        lo_z = min(p.z for p in pts) - hub.z
        hi_z = max(p.z for p in pts) - hub.z
        wraps = lo_x < 0.0 < hi_x and lo_z < 0.0 < hi_z
        radiates = min(r) < SPOKE_INNER and max(r) > SPOKE_OUTER
        tread = min(r) > TREAD_INNER          # a knob of the tyre's tread
        if wraps or radiates or tread:
            return name
    return ""


def classify(o):
    """Face index -> "rear" / "front" / "" for every face of the object."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.faces.ensure_lookup_table()
    seen = set()
    which = {}
    for f in bm.faces:
        if f.index in seen:
            continue
        island = []
        stack = [f]
        seen.add(f.index)
        while stack:
            g = stack.pop()
            island.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        w = wheel_of([v.co.copy() for g in island for v in g.verts])
        for g in island:
            which[g.index] = w
    bm.free()
    return which


groups = {"frame": [], "rear": [], "front": []}
for o in list(meshes()):
    if "MASH" in o.name:
        groups["frame"].append(o)    # the chain stays on the frame, wherever it wraps
        continue
    which = classify(o)
    kinds = set(which.values())
    if kinds <= {""}:
        groups["frame"].append(o)
        continue
    if len(kinds) == 1:
        groups[kinds.pop()].append(o)
        continue
    for k in ("rear", "front"):
        if k not in kinds:
            continue
        select_only([o])
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_mode(type="FACE")
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.object.mode_set(mode="OBJECT")
        for poly in o.data.polygons:
            poly.select = which.get(poly.index, "") == k
        before = set(meshes())
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.separate(type="SELECTED")
        bpy.ops.object.mode_set(mode="OBJECT")
        groups[k].extend([n for n in meshes() if n not in before])
        which = classify(o)          # face indices changed with the separate
    if len(o.data.polygons) > 0:
        groups["frame"].append(o)
    else:
        bpy.data.objects.remove(o, do_unlink=True)
for k, v in groups.items():
    print("[bike] %-5s %4d parts %7d tris" % (k, len(v), sum(tris(o) for o in v)))

# One object per group, named for the game.
names = {"frame": "Frame", "rear": "WheelRear", "front": "WheelFront"}
joined = {}
for k, objs in groups.items():
    if not objs:
        continue
    select_only(objs)
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = names[k]
    o.data.name = names[k]
    joined[k] = o

# Slim each group by the same share, so the small parts are not wiped out.
ratio = min(1.0, TARGET_TRIS / max(sum(tris(o) for o in joined.values()), 1))
for o in joined.values():
    m = o.modifiers.new("slim", "DECIMATE")
    m.ratio = ratio
    m.use_collapse_triangulate = True
    select_only([o])
    bpy.ops.object.modifier_apply(modifier="slim")
print("[bike] slimmed by %.3f to %d triangles" % (ratio, sum(tris(o) for o in joined.values())))

# Turn and scale to the game's bike: +X forward becomes -Y (glTF +Z, the game's
# forward); the wheelbase becomes the Rider's; tyres on the ground.
s = (GAME_FRONT_Z - GAME_REAR_Z) / (FRONT_HUB.x - REAR_HUB.x)
ground = min(bounds(o)[0].z for o in joined.values())
for o in joined.values():
    me = o.data
    for v in me.vertices:
        p = v.co
        v.co = mathutils.Vector((p.y * s, -((p.x - REAR_HUB.x) * s + GAME_REAR_Z), (p.z - ground) * s))
    me.update()
hub_h = (REAR_HUB.z - ground) * s
print("[bike] scale %.4f, wheel radius %.3f m, hub height %.3f m" % (s, (REAR_HUB.z - ground) * s, hub_h))
# Each wheel's origin at its hub, so the game spins it about its own axle.
for k, z in (("rear", GAME_REAR_Z), ("front", GAME_FRONT_Z)):
    if k in joined:
        o = joined[k]
        hub = mathutils.Vector((0.0, -z, hub_h))
        for v in o.data.vertices:
            v.co -= hub
        o.location = hub

# Colour textures only, and smaller.
for mat in bpy.data.materials:
    if not mat.use_nodes:
        continue
    for node in mat.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            for sock in ("Normal", "Metallic", "Roughness"):
                for link in list(node.inputs[sock].links):
                    mat.node_tree.links.remove(link)
    # Image nodes (and normal-map nodes) that no longer feed anything go, so their pictures are not exported.
    changed = True
    while changed:
        changed = False
        for node in list(mat.node_tree.nodes):
            if node.type in ("TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR", "SEPRGB") and not any(o.links for o in node.outputs):
                mat.node_tree.nodes.remove(node)
                changed = True
for img in bpy.data.images:
    w, h = img.size
    if max(w, h) > TEX_MAX:
        k = TEX_MAX / max(w, h)
        img.scale(max(1, int(w * k)), max(1, int(h * k)))
for img in list(bpy.data.images):
    if img.users == 0:
        bpy.data.images.remove(img)
print("[bike] %d textures kept" % len(bpy.data.images))

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True)
print("[bike] wrote", out, os.path.getsize(out), "bytes")
