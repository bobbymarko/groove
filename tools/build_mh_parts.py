# Builds Groove's MakeHuman character parts.
# Run: blender -b --python build_parts.py -- <out_dir>
# For each body (male, female): body.glb (skin + eyes, brows, lashes) and one glb per
# part, all skinned to the same game_engine skeleton for that body. The body's second
# UV map (UV2 in Godot) holds, per skin vertex, a bit for every part that covers it
# (low byte in U, high byte in V), so the game tucks only covered skin under clothes.
# Clothes take their bone weights from the skin under them, so they bend exactly like it
# and a shirt's hem never lifts off the trousers when the rider leans.
# Writes textures/ and parts.json (catalog with credits and each covering part's bit).
# Then run tools/mh_textures.py on the texjobs.json written next to the output folder.
import bpy, sys, os, json, math, re, traceback
from mathutils import Vector
from mathutils.bvhtree import BVHTree

OUT = sys.argv[sys.argv.index("--") + 1]
LOG = open(os.path.join(os.path.dirname(OUT.rstrip("/\\")), "build_log.txt"), "w")
def p(*a):
    LOG.write(" ".join(str(x) for x in a) + "\n"); LOG.flush()

from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.locationservice import LocationService
DATA = LocationService.get_user_data()

BODIES = {
    "male": {"gender": 1.0, "age": 0.5, "muscle": 0.6, "weight": 0.45, "proportions": 0.6, "height": 0.5,
             "cupsize": 0.5, "firmness": 0.5, "race": {"asian": 0.33, "caucasian": 0.34, "african": 0.33}},
    "female": {"gender": 0.0, "age": 0.5, "muscle": 0.55, "weight": 0.45, "proportions": 0.6, "height": 0.58,
               "cupsize": 0.45, "firmness": 0.6, "race": {"asian": 0.33, "caucasian": 0.34, "african": 0.33}},
}
## Where each body sits on the saddle: the hip bone this far above it and this far behind
## its middle, in metres (RiderBody). The woman is shorter, so she sits lower and further
## forward to reach the pedals and bars (measured on the city bike).
SEAT = {"male": (0.07, 0.06), "female": (0.0, 0.01)}
## How far the saddle is slid down for each body and bottom, in metres (Rider), so it never
## comes through the seat (measured on the city bike).
SADDLE_DOWN = {"bottom_shorts": {"male": 0.03, "female": 0.08}, "bottom_cargo": {"male": 0.03, "female": 0.09},
               "bottom_tights": {"male": 0.09, "female": 0.10}}
## Tops cut short, made this much longer, in metres: they rode up and bared the back of a
## rider leaning over the bars.
LONGER = {"top_tucked": 0.11, "top_tank": 0.11}
# id, kind, display name, source (str, or {body: str}), folder, default colour
PARTS = [
    ("hair_short_a", "hair", "Short", "short02", "hair", "#3a2a1e"),
    ("hair_short_b", "hair", "Short spiky", "short04", "hair", "#2a2420"),
    ("hair_short_c", "hair", "Short side part", "short01", "hair", "#4a3424"),
    ("hair_crop", "hair", "Crop", "short03", "hair", "#1c1a18"),
    ("hair_messy", "hair", "Messy", "cortu_short_messy_hair", "hair", "#6a4a2c"),
    ("hair_afro", "hair", "Afro", "afro01", "hair", "#1a1614"),
    ("hair_bob", "hair", "Bob", "toigo_blunt_bob", "hair", "#5a3a22"),
    ("hair_ponytail", "hair", "Ponytail", "ponytail01", "hair", "#7a5230"),
    ("hair_long", "hair", "Long", "long01", "hair", "#3a2618"),
    ("hair_braid", "hair", "Braid", "braid01", "hair", "#2a1e16"),
    ("hair_bun", "hair", "Bun", "rehmanpolanski_hair_bun_brown", "hair", "#4a3020"),
    ("hair_wavy", "hair", "Wavy", "culturalibre_hair_05", "hair", "#6a4628"),
    ("beard_scruffy", "beard", "Stubble beard", "wdg_scruffy_beard", "clothes", "#3a2a1e"),
    ("beard_full", "beard", "Full beard", "rehmanpolanski_beard_viking", "clothes", "#3a2a1e"),
    ("beard_moustache", "beard", "Moustache", "rehmanpolanski_moustache_viking", "clothes", "#3a2a1e"),
    ("top_tshirt", "top", "T-shirt", {"male": "elvs_crude_t-shirt_male", "female": "joepal_crude_t-shirt_female"}, "clothes", "#d23c3c"),
    ("top_tucked", "top", "Fitted tee", "toigo_basic_tucked_t-shirt", "clothes", "#2f6fd0"),
    ("top_polo", "top", "Polo", "namuhekam_male_polo_shirt", "clothes", "#f2f2f2"),
    ("top_sweater", "top", "Long sleeve", "toigo_fisherman_sweater", "clothes", "#3a8a5a"),
    ("top_tank", "top", "Tank top", "toigo_camisole_top", "clothes", "#f0b83a"),
    ("bottom_shorts", "bottom", "Shorts", "cortu_jeans_shorts", "clothes", "#22252c"),
    ("bottom_cargo", "bottom", "Cargo trousers", "cortu_cargo_pants", "clothes", "#5a5a48"),
    ("bottom_tights", "bottom", "Tights", "toigo_wool_pants", "clothes", "#1a1a1e"),
    ("shoes_trainers", "shoes", "Trainers", "shoes05", "clothes", "#f4f4f4"),
    ("shoes_runners", "shoes", "Runners", "shoes06", "clothes", "#2a4a9a"),
    ("shoes_sneakers", "shoes", "Sneakers", "shoes02", "clothes", "#8a8a8a"),
    ("shoes_smart", "shoes", "Smart shoes", "shoes01", "clothes", "#6a3a1e"),
    ("shoes_boots", "shoes", "Boots", "shoes03", "clothes", "#222222"),
    ("gloves_short", "gloves", "Gloves", "toigo_gloves_short", "clothes", "#222226"),
    ("glasses_round", "glasses", "Glasses", "kwnet_at_optical_glasses", "clothes", "#222222"),
    ("glasses_frames", "glasses", "Thick frames", "spamrakuen_tbm_glasses_frames_01", "clothes", "#111111"),
    ("glasses_shades", "glasses", "Shades", "frankyaye_glasses_library_male", "clothes", "#111111"),
]
# A source "smoke:<Name>" is a 4K skin from Smokeworks' Skins Vol.0/Vol.1 (CC BY 4.0, by
# Rashad Patterson, ZSTUDIOS), which fit MakeHuman's body. Unpack both packs into one
# folder and set GROOVE_SMOKE_SKINS to it; without it the MakeHuman skin after "|" is used.
SKINS = {
    "male": [("light", "Light", "toigo_light_skin_male_freckles"), ("fair", "Fair", "smoke:Mike|young_caucasian_male"),
             ("older", "Older", "smoke:dave|middleage_caucasian_male"),
             ("tan", "Tan", "smoke:Hwang|young_asian_male"), ("brown", "Brown", "middleage_african_male"),
             ("dark", "Dark", "young_african_male")],
    "female": [("light", "Light", "toigo_light_skin_female_freckles"), ("fair", "Fair", "smoke:Hannah|young_caucasian_female"),
               ("tan", "Tan", "young_asian_female"), ("brown", "Brown", "middleage_african_female"),
               ("dark", "Dark", "smoke:tinasia|young_african_female")],
}
SMOKE = os.environ.get("GROOVE_SMOKE_SKINS", "")
SMOKE_AUTHOR = "Rashad Patterson (ZSTUDIOS), https://rpatterson-zstudios.itch.io/ (based on his Skins Vol.0/Vol.1)"


def smoke_maps(name):
    """The colour, normal and occlusion/roughness PNGs of a Smokeworks skin, or None."""
    if not SMOKE:
        return None
    found = {}
    for root, _dirs, files in os.walk(SMOKE):
        if os.path.basename(root) != "PNG":
            continue
        for f in files:
            if ("_%s_" % name) not in f:
                continue
            for key, tag in (("color", "BaseColor"), ("normal", "Normal"), ("orm", "OcclusionRoughness")):
                if tag in f:
                    found[key] = os.path.join(root, f)
    return found if len(found) == 3 else None
EYES = [("brown", "Brown"), ("brownlight", "Hazel"), ("blue", "Blue"), ("green", "Green"), ("grey", "Grey")]
EYE_SWATCH = {"brown": "#4a2e1c", "brownlight": "#8a6436", "blue": "#3f6fae", "green": "#4c7f4e", "grey": "#7d8792"}
FACE = {"eyebrows": "eyebrow001", "eyelashes": "eyelashes01"}

COVER_KINDS = ("top", "bottom", "shoes", "gloves")
## Clothes over clothes: a part tucks under any covering part of a higher layer.
LAYER = {"shoes": 1, "bottom": 2, "top": 3, "gloves": 4}
COVER_PARTS = [q[0] for q in PARTS if q[1] in COVER_KINDS]
## The cover mask's top bit marks a part's inner layer (the inside of a folded
## waistband or cuff): its normal points into the body, so it tucks the other way.
INNER_BIT = 15
assert len(COVER_PARTS) <= INNER_BIT, "the cover mask has 15 bits for parts"


def mhmat_of(folder, name):
    d = os.path.join(DATA, folder, name)
    for f in os.listdir(d):
        if f.endswith(".mhclo"):
            for line in open(os.path.join(d, f), encoding="utf-8", errors="replace"):
                m = re.match(r"\s*material\s+(\S+)", line)
                if m:
                    return os.path.join(d, m.group(1))
    return None


def normal_of(mhmat):
    """The material's own normal map, or None (most skins and many clothes have none)."""
    if not mhmat or not os.path.exists(mhmat):
        return None
    for line in open(mhmat, encoding="utf-8", errors="replace"):
        parts = line.split()
        if len(parts) >= 2 and parts[0] in ("normalmapTexture", "bumpTexture"):
            t = os.path.join(os.path.dirname(mhmat), parts[1])
            if os.path.exists(t) and re.search(r"norm", parts[1], re.I):
                return t
    return None


def tex_of(mhmat):
    d = os.path.dirname(mhmat)
    for line in open(mhmat, encoding="utf-8", errors="replace"):
        m = re.match(r"\s*diffuseTexture\s+(.+)", line)
        if m:
            t = m.group(1).strip()
            for cand in [os.path.join(d, t), os.path.join(d, os.path.basename(t))]:
                if os.path.exists(cand):
                    return cand
    return None


def author_of(folder, name):
    d = os.path.join(DATA, folder, name)
    for f in sorted(os.listdir(d)):
        if f.endswith((".mhclo", ".mhmat")):
            for line in open(os.path.join(d, f), encoding="utf-8", errors="replace"):
                m = re.match(r"#\s*author:?\s+(.+)", line, re.I)
                if m:
                    return m.group(1).strip()
    return "MakeHuman Community"


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.armatures, bpy.data.materials, bpy.data.images):
        for b in list(coll):
            if b.users == 0:
                coll.remove(b)


def evaluated_coords(obj):
    """World positions with shape keys, before any modifier, in original vertex order."""
    saved = [(m, m.show_viewport) for m in obj.modifiers]
    for m, _ in saved:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    co = [obj.matrix_world @ v.co for v in me.vertices]
    polys = [tuple(pl.vertices) for pl in me.polygons]
    ev.to_mesh_clear()
    for m, s in saved:
        m.show_viewport = s
    return co, polys


def body_vertices(body):
    """Skin vertex indices (helpers left out), world positions and normals incl. shape keys."""
    saved = [(m, m.show_viewport) for m in body.modifiers]
    for m, _ in saved:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = body.evaluated_get(dg)
    me = ev.to_mesh()
    co = [body.matrix_world @ v.co for v in me.vertices]
    nrm = [(body.matrix_world.to_3x3() @ v.normal).normalized() for v in me.vertices]
    ev.to_mesh_clear()
    for m, sv in saved:
        m.show_viewport = sv
    grp = body.vertex_groups["body"].index
    skin = [v.index for v in body.data.vertices if any(g.group == grp for g in v.groups)]
    return skin, co, nrm


def covered(part, skin, co, nrm, lift=0.0):
    """Skin vertices the part lies over: a short ray out along the skin normal hits it.
    lift: also count vertices up to this far below the part's edge (a hem rides up as you lean)."""
    pco, ppolys = evaluated_coords(part)
    if not ppolys:
        return set()
    tree = BVHTree.FromPolygons(pco, ppolys)
    out = set()
    for vi in skin:
        hit = tree.ray_cast(co[vi] - nrm[vi] * 0.004, nrm[vi], 0.08)
        if hit[0] is None and lift > 0.0:
            hit = tree.ray_cast(co[vi] + Vector((0.0, 0.0, lift)) - nrm[vi] * 0.004, nrm[vi], 0.08)
        if hit[0] is None and lift > 0.0:
            # A rolled waistband's normal points up: look straight out from the body's middle too.
            out_dir = Vector((co[vi].x, co[vi].y, 0.0))
            if out_dir.length > 1e-4:
                out_dir.normalize()
                for up in (0.0, lift):
                    hit = tree.ray_cast(co[vi] + Vector((0.0, 0.0, up)) - out_dir * 0.004, out_dir, 0.08)
                    if hit[0] is not None:
                        break
        if hit[0] is not None:
            out.add(vi)
    return out


def write_cover_uv(obj, mask):
    """Second UV map: low byte of the cover mask in U, high byte in V."""
    uv = obj.data.uv_layers.new(name="cover")
    for loop in obj.data.loops:
        m = mask.get(loop.vertex_index, 0)
        uv.data[loop.index].uv = (float(m & 255), float(m >> 8))
    obj.data.uv_layers.active_index = 0


def part_vertices(part):
    """All of a part's vertices, world positions and normals."""
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = part.data
    co = [part.matrix_world @ v.co for v in me.vertices]
    nrm = [(part.matrix_world.to_3x3() @ v.normal).normalized() for v in me.vertices]
    return list(range(len(co))), co, nrm


def hull_radius(points, ang):
    """How far the tight band round some (x, y) points reaches from their middle, at an angle."""
    dx, dy = math.cos(ang), math.sin(ang)
    best = 0.0
    n = len(points)
    for i in range(n):
        (ax, ay), (bx, by) = points[i], points[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        det = ex * dy - ey * dx
        if abs(det) < 1e-9:
            continue
        r = (ex * ay - ey * ax) / det
        t = (dx * ay - dy * ax) / det
        if r > 0.0 and -1e-6 <= t <= 1.0 + 1e-6:
            best = max(best, r)
    return best


def lengthen(part, body, skin, by, band=0.24):
    """Draw a top's hem down: the last `band` metres above it stretch, the hem the most. It
    hangs like cloth, straight across the hollows of the body (a tight band round each
    height), never down into them, and stays outside the wider hips."""
    from mathutils.geometry import convex_hull_2d
    bco, _polys = evaluated_coords(body)
    mw = part.matrix_world.copy(); inv = mw.inverted()
    torso = [v for v in part.data.vertices if abs((mw @ v.co).x) < 0.22]      # not the sleeves
    hem = min((mw @ v.co).z for v in torso)
    pts = [bco[i] for i in skin if abs(bco[i].x) < 0.24 and hem - by - 0.05 < bco[i].z < hem + band + 0.05]
    step = 0.01
    rings = {}
    def ring(k):
        if k not in rings:
            z = k * step
            near = [Vector((q.x, q.y)) for q in pts if abs(q.z - z) < 0.012]
            mid = Vector((0.0, (min(q.y for q in near) + max(q.y for q in near)) * 0.5))
            hull = [near[i] - mid for i in convex_hull_2d(near)]
            rings[k] = (mid, [(q.x, q.y) for q in hull])
        return rings[k]
    def reach(at):
        """(middle, angle, radius, the band's radius there), smooth between heights."""
        k = math.floor(at.z / step); f = at.z / step - k
        (m0, h0), (m1, h1) = ring(k), ring(k + 1)
        mid = m0.lerp(m1, f)
        d = Vector((at.x, at.y)) - mid
        ang = math.atan2(d.y, d.x)
        return mid, ang, d.length, hull_radius(h0, ang) * (1.0 - f) + hull_radius(h1, ang) * f
    n = 0
    for v in torso:
        at = mw @ v.co
        t = 1.0 - (at.z - hem) / band
        if t <= 0.0:
            continue
        ease = t * t * (3.0 - 2.0 * t)
        _m, _a, r, h = reach(at)
        gap = r - h
        at.z -= by * ease
        mid, ang, r, h = reach(at)
        want = h + min(max(gap, 0.008), 0.02)
        r += (want - r) * min(ease * 3.0, 1.0)
        at.x = mid.x + math.cos(ang) * r
        at.y = mid.y + math.sin(ang) * r
        v.co = inv @ at
        n += 1
    part.data.update()
    p(part.name, "longer by", by, "verts moved", n, "hem was at", round(hem, 3))


def take_body_weights(part, body, rig):
    """Give the part the bone weights of the skin nearest it (each vertex: the face under it)."""
    bones = {b.name for b in rig.data.bones if b.use_deform}
    for g in list(part.vertex_groups):
        part.vertex_groups.remove(g)
    for g in body.vertex_groups:
        if g.name in bones:
            part.vertex_groups.new(name=g.name)
    m = part.modifiers.new("Body weights", "DATA_TRANSFER")
    m.object = body
    m.use_vert_data = True
    m.data_types_verts = {"VGROUP_WEIGHTS"}
    m.vert_mapping = "POLYINTERP_NEAREST"
    m.layers_vgroup_select_src = "ALL"
    m.layers_vgroup_select_dst = "NAME"
    m.mix_mode = "REPLACE"
    m.mix_factor = 1.0
    # Before the armature, so the game gets the weights and the skeleton still moves it.
    while part.modifiers.find(m.name) > 0:
        with bpy.context.temp_override(object=part, active_object=part):
            bpy.ops.object.modifier_move_up(modifier=m.name)
    with bpy.context.temp_override(object=part, active_object=part, selected_objects=[part]):
        bpy.ops.object.modifier_apply(modifier=m.name)
        bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
        bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    for g in list(part.vertex_groups):     # bones nothing of the part follows
        if not any(g.index == e.group and e.weight > 0 for v in part.data.vertices for e in v.groups):
            part.vertex_groups.remove(g)


def drop_masks(body):
    """MPFB hides skin under clothes with mask modifiers; the cover mask does that in the game."""
    for m in list(body.modifiers):
        if m.type == "MASK" and m.name != "Hide helpers":
            body.modifiers.remove(m)


def export(objs, path, materials="PLACEHOLDER"):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_apply=True,
                              export_skins=True, export_animations=False, export_materials=materials,
                              export_morph=False, export_yup=True, export_texcoords=True, export_normals=True)
    return os.path.getsize(path)


def main():
    os.makedirs(os.path.join(OUT, "textures"), exist_ok=True)
    catalog = {"bodies": {}, "parts": [], "eyes": []}
    texjobs = {}   # dest name -> (src, mode)
    part_meta = {}
    for body_id, macro in BODIES.items():
        clear()
        os.makedirs(os.path.join(OUT, body_id), exist_ok=True)
        # Not moved to the floor: MPFB fits the rig to the body only where it was made.
        # The helpers (joint markers) and their vertex groups must be there: without them
        # MPFB leaves every joint where its default body has it, so both bodies would get
        # the same skeleton and bend in the wrong places (saddle and clothes poking through).
        body = HumanService.create_human(macro_detail_dict=macro, detailed_helpers=True, extra_vertex_groups=True,
                                         scale=0.1, feet_on_ground=False)
        bpy.context.view_layer.update()
        HumanService.add_builtin_rig(body, "game_engine")
        rig = body.parent
        body.name = "body"
        face = []
        eyes = HumanService.add_mhclo_asset(os.path.join(DATA, "eyes", "low-poly", "low-poly.mhclo"), body, asset_type="Eyes", subdiv_levels=0)
        eyes.name = "eyes"
        face.append(eyes)
        for kind, name in FACE.items():
            o = HumanService.add_mhclo_asset(os.path.join(DATA, kind, name, name + ".mhclo"), body, asset_type=kind.capitalize(), subdiv_levels=0)
            o.name = kind
            face.append(o)
            texjobs[kind + ".png"] = (tex_of(mhmat_of(kind, name)), "alpha")
        drop_masks(body)
        skin, co, nrm = body_vertices(body)
        mask = {}
        skins = []
        ndest = "skin_%s_n.jpg" % body_id    # one per body: the skins share their UVs and creases
        texjobs[ndest] = (tex_of(os.path.join(DATA, "skins", "young_caucasian_" + body_id, "young_caucasian_%s.mhmat" % body_id)),
                          "skin_normal")      # wrinkles and creases, from a skin picture
        for sid, sname, src in SKINS[body_id]:
            dest = "skin_%s_%s.jpg" % (body_id, sid)
            entry = {"id": sid, "name": sname, "tex": "textures/" + dest, "normal": "textures/" + ndest}
            smoke = smoke_maps(src.split("|")[0][6:]) if src.startswith("smoke:") else None
            if smoke:
                texjobs[dest] = (smoke["color"], "skin_smoke")
                texjobs["skin_%s_%s_d.jpg" % (body_id, sid)] = (smoke["normal"], "detail")
                texjobs["skin_%s_%s_orm.jpg" % (body_id, sid)] = (smoke["orm"], "orm")
                entry.update({"detail": "textures/skin_%s_%s_d.jpg" % (body_id, sid),
                              "orm": "textures/skin_%s_%s_orm.jpg" % (body_id, sid),
                              "author": SMOKE_AUTHOR, "license": "CC BY 4.0"})
            else:
                mh = src.split("|")[-1]
                texjobs[dest] = (tex_of(os.path.join(DATA, "skins", mh, mh + ".mhmat")), "skin")
                entry.update({"author": author_of("skins", mh), "license": "CC0"})
            skins.append(entry)
        zs = [co[i].z for i in skin]
        catalog["bodies"][body_id] = {"file": body_id + "/body.glb", "skins": skins,
                                      "height_m": round(max(zs) - min(zs), 3), "ground_m": round(-min(zs), 4),
                                      "seat_m": SEAT[body_id][0], "seat_back_m": SEAT[body_id][1]}
        worn = {}   # pid -> (object, kind) for the parts that cover
        for pid, kind, pname, src, folder, colour in PARTS:
            s = src[body_id] if isinstance(src, dict) else src
            try:
                part = HumanService.add_mhclo_asset(os.path.join(DATA, folder, s, s + ".mhclo"), body, asset_type="Clothes", subdiv_levels=0)
            except Exception:
                p("FAILED", pid, body_id, traceback.format_exc())
                continue
            drop_masks(body)
            part.name = pid
            if pid in LONGER:
                lengthen(part, body, skin, LONGER[pid])
            if kind in COVER_KINDS:
                take_body_weights(part, body, rig)
            cov = set()
            if pid in COVER_PARTS:
                bit = COVER_PARTS.index(pid)
                cov = covered(part, skin, co, nrm)
                for vi in cov:
                    mask[vi] = mask.get(vi, 0) | (1 << bit)
                worn[pid] = (part, kind)
            tex = tex_of(mhmat_of(folder, s))
            tname = "%s.%s" % (s, "png" if kind in ("hair", "beard", "glasses") else "jpg")
            texjobs[tname] = (tex, "alpha_grey" if kind in ("hair", "beard", "glasses") else "grey")
            nname = None
            if kind in COVER_KINDS:     # bumps of the fabric: its own map, or one made from the picture
                own = normal_of(mhmat_of(folder, s))
                nname = "%s_n.jpg" % s
                texjobs[nname] = (own, "normal") if own else (tex, "normal_from")
            elif kind in ("hair", "beard"):    # a bump for every strand
                nname = "%s_n.jpg" % s
                texjobs[nname] = (tex, "hair_normal")
            meta = part_meta.setdefault(pid, {"id": pid, "kind": kind, "name": pname, "color": colour, "license": "CC0",
                                              "author": author_of(folder, s), "bodies": {}})
            if pid in COVER_PARTS:
                meta["bit"] = COVER_PARTS.index(pid)
            meta["bodies"][body_id] = {"file": "%s/%s.glb" % (body_id, pid), "tex": "textures/" + tname}
            if pid in SADDLE_DOWN:
                meta["bodies"][body_id]["saddle_down_m"] = SADDLE_DOWN[pid][body_id]
            if nname:
                meta["bodies"][body_id]["normal"] = "textures/" + nname
            if pid in COVER_PARTS:
                p(body_id, pid, "covers skin", len(cov))
                continue          # exported below, once every part over it is known
            size = export([rig, part], os.path.join(OUT, body_id, pid + ".glb"))
            p(body_id, pid, "verts", len(part.data.vertices), "bytes", size)
            bpy.data.objects.remove(part, do_unlink=True)
        # Clothes over clothes: each covering part's vertices get the bits of the parts above it.
        bco, bpolys = evaluated_coords(body)
        btree = BVHTree.FromPolygons(bco, bpolys)
        for pid, (part, kind) in worn.items():
            idx, pco, pn = part_vertices(part)
            pmask = {}
            for vi in idx:           # inner layers: facing the same way as the skin under them? no
                near = btree.find_nearest(pco[vi])
                if near[1] is not None and pn[vi].dot(near[1]) < 0.0:
                    pmask[vi] = 1 << INNER_BIT
            for oid, (other, okind) in worn.items():
                if LAYER[okind] <= LAYER[kind]:
                    continue
                for vi in covered(other, idx, pco, pn, 0.03 if kind == "bottom" and okind == "top" else 0.0):
                    pmask[vi] = pmask.get(vi, 0) | (1 << COVER_PARTS.index(oid))
            write_cover_uv(part, pmask)
            size = export([rig, part], os.path.join(OUT, body_id, pid + ".glb"))
            p(body_id, pid, "verts", len(part.data.vertices), "bytes", size, "tucks under",
              sum(1 for m in pmask.values() if m & ~(1 << INNER_BIT)), "inner", sum(1 for m in pmask.values() if m >> INNER_BIT))
        for part, _ in worn.values():
            bpy.data.objects.remove(part, do_unlink=True)
        drop_masks(body)
        write_cover_uv(body, mask)
        for o in face:
            o.data.materials.clear()   # the game gives eyes, brows and lashes their own
        body.data.materials.clear()
        size = export([rig, body] + face, os.path.join(OUT, body_id, "body.glb"))
        p(body_id, "body.glb", size, "skin verts", len(skin), "covered", len(mask))
    for eid, ename in EYES:
        texjobs["eye_%s.png" % eid] = (os.path.join(DATA, "eyes", "materials", eid + "_eye.png"), "eye")
        catalog["eyes"].append({"id": eid, "name": ename, "tex": "textures/eye_%s.png" % eid, "swatch": EYE_SWATCH[eid]})
    catalog["parts"] = [part_meta[pid] for pid, *_ in PARTS if pid in part_meta]
    texjobs["skin_pores_n.jpg"] = ("", "pores")    # made, not from MakeHuman
    catalog["face"] = {"eyebrows": "textures/eyebrows.png", "eyelashes": "textures/eyelashes.png", "pores": "textures/skin_pores_n.jpg",
                       "author": "MakeHuman Community", "license": "CC0"}
    json.dump(catalog, open(os.path.join(OUT, "parts.json"), "w"), indent=1)
    json.dump({k: [v[0], v[1]] for k, v in texjobs.items()}, open(os.path.join(OUT, "..", "texjobs.json"), "w"), indent=1)
    p("DONE")


try:
    main()
except Exception:
    p(traceback.format_exc())
LOG.close()
