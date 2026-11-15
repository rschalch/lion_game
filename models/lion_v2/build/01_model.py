"""lion_v2 step 1: copy the old lion, clean it, add detail and face bones.

  blender --background --python build/01_model.py -- <old lion.glb> <out master.blend> [review dir]

What it does to the copy:
  - drops the Sketchfab wrapper nodes, strips the numeric suffixes from the bone names
  - subdivides the body, head, tail and ears once (the cards of the mane stay as they are)
  - replaces the flat painted eye discs with eyeballs (own material) and upper and lower eyelids
  - adds face bones: FX_Eye, FX_LidUp, FX_LidLow, FX_Brow, FX_Lip, FX_Corner, FX_Ear (L and R) and FX_Nose
The units stay the old model's (about 75 units nose to tail tip); the game scales it on load.
"""
import bpy, bmesh, sys, os, math, re
import numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
REVIEW = argv[2] if len(argv) > 2 else None

# eyeball: radius, how far the cap stands out of the head, measured in model units (1 u = 4.8 cm in game)
EYE_R, EYE_OUT = 0.66, 0.13
LID_GAP = 0.035
LID_UP_EDGE, LID_LOW_EDGE = math.radians(13), math.radians(-25)  # rest edges, angle above the eye axis

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
scene = bpy.context.scene
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
mesh = next(o for o in bpy.data.objects if o.type == 'MESH' and o.vertex_groups)
for o in list(bpy.data.objects):
    if o not in (arm, mesh): bpy.data.objects.remove(o)
arm.parent = None; arm.matrix_world = Matrix.Identity(4)
arm.name = arm.data.name = ARM; mesh.name = mesh.data.name = MESH
sfx = re.compile(r"_\d+$")
for b in arm.data.bones: b.name = sfx.sub("", b.name)
for a in bpy.data.actions: a.name = "idle"
mat = mesh.data.materials[0]; mat.name = "LionFur"
for img in bpy.data.images:
    if img.name == "Image_0": img.name = "lion_albedo"
    if img.name == "Image_1": img.name = "lion_normal"
albedo = bpy.data.images["lion_albedo"]
# rest pose for all the edits below
act = arm.animation_data.action
arm.animation_data.action = None
for pb in arm.pose.bones: pb.matrix_basis.identity()

# ------------------------------------------------------------------ classify the mesh islands
me = mesh.data
bm = bmesh.new(); bm.from_mesh(me)
sm_layer = bm.verts.layers.int.new("smooth_set")   # before any vertex is referenced: adding a layer reallocates them
bm.verts.ensure_lookup_table()
isl = sorted(islands(bm), key=lambda c: -len(c))
body, head = isl[0], isl[1]
tail = next(c for c in isl[2:] if len(c) > 80 and bbox(c)[1].x < -10)
eyes, ears = [], []
for c in isl[2:]:
    lo, hi = bbox(c)
    if len(c) == 20 and lo.x > 29 and hi.z < 27.6 and lo.z > 26.5: eyes.append(c)
    if len(c) == 37 and lo.z > 27: ears.append(c)
assert len(eyes) == 2 and len(ears) == 2, (len(eyes), len(ears))
print("islands: body", len(body), "head", len(head), "tail", len(tail))

# eye frames (centre on the surface, outward normal) from the painted discs, then delete the discs
eye_frames = []
for c in eyes:
    cen = sum((v.co for v in c), Vector()) / len(c)
    faces = {f for v in c for f in v.link_faces}
    n = sum((f.normal * f.calc_area() for f in faces), Vector()).normalized()
    if n.x < 0: n = -n
    n = Vector((n.x, n.y, n.z * 0.35)).normalized()   # the discs tilt down; the eyeball looks ahead
    eye_frames.append((cen.copy(), n.copy()))
eye_frames.sort(key=lambda e: -e[0].y)  # L (+Y) first
print("eyes", [(tuple(round(x, 2) for x in c), tuple(round(x, 2) for x in n)) for c, n in eye_frames])
bmesh.ops.delete(bm, geom=[v for c in eyes for v in c], context='VERTS')

# ------------------------------------------------------------------ smooth the big closed forms
smooth = {v for c in (body, head, tail) + tuple(ears) for v in c}
bm.verts.ensure_lookup_table()
for v in bm.verts: v[sm_layer] = 1 if v in smooth else 0
bm.to_mesh(me); bm.free()

bpy.context.view_layer.objects.active = mesh
mesh.select_set(True)
vals = [0] * len(me.vertices); me.attributes["smooth_set"].data.foreach_get("value", vals)
for v in me.vertices: v.select = bool(vals[v.index])
for e in me.edges: e.select = all(vals[i] for i in e.vertices)
for p in me.polygons: p.select = all(vals[i] for i in p.vertices)
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.select_mode(type='FACE')
bpy.ops.mesh.separate(type='SELECTED')
bpy.ops.object.mode_set(mode='OBJECT')
part = next(o for o in bpy.data.objects if o.type == 'MESH' and o != mesh)
bq = bmesh.new(); bq.from_mesh(part.data)
bmesh.ops.join_triangles(bq, faces=bq.faces[:], cmp_seam=True, cmp_uvs=True, angle_face_threshold=0.7, angle_shape_threshold=0.7)
bq.to_mesh(part.data); bq.free()
ss = part.modifiers.new("Subdiv", 'SUBSURF'); ss.levels = 1
ss.uv_smooth = 'PRESERVE_BOUNDARIES'; ss.boundary_smooth = 'PRESERVE_CORNERS'
for m_ in list(part.modifiers):
    if m_.type == 'ARMATURE': part.modifiers.remove(m_)
dg = bpy.context.evaluated_depsgraph_get()
new_me = bpy.data.meshes.new_from_object(part.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
part.modifiers.remove(ss)
part.data = new_me
md_ = part.modifiers.new("Armature", 'ARMATURE'); md_.object = arm
me_p = part.data
for p in me_p.polygons: p.use_smooth = True

# ------------------------------------------------------------------ eyeballs and eyelids
def dark_uv(center):
    """UV of the darkest opaque patch of the albedo near the eye (the painted eyeliner)."""
    bmh = bmesh.new(); bmh.from_mesh(me_p); uvl = bmh.loops.layers.uv.active
    best = min((l for f in bmh.faces for l in f.loops), key=lambda l: (l.vert.co - center).length)
    uv = best[uvl].uv.copy(); bmh.free()
    W, H = albedo.size
    px = np.array(albedo.pixels[:], dtype=np.float32).reshape(H, W, 4)
    x0, y0 = int((uv.x % 1) * W), int((uv.y % 1) * H)
    bestv, bestxy = 9, (x0, y0)
    for y in range(max(2, y0 - 28), min(H - 2, y0 + 28)):
        for x in range(max(2, x0 - 28), min(W - 2, x0 + 28)):
            p = px[y - 2:y + 3, x - 2:x + 3]
            if p[..., 3].min() < 0.9: continue
            v = p[..., :3].mean()
            if v < bestv: bestv, bestxy = v, (x, y)
    print("lid colour", bestv, bestxy)
    return Vector(((bestxy[0] + 0.5) / W, (bestxy[1] + 0.5) / H + math.floor(uv.y)))

def eye_texture():
    S = 256
    y, x = np.mgrid[0:S, 0:S].astype(np.float32)
    dx, dy = (x - S / 2) / (S / 2), (y - S / 2) / (S / 2)
    r = np.sqrt(dx * dx + dy * dy); a = np.arctan2(dy, dx)
    rng = np.random.default_rng(7)
    streak = sum(np.sin(a * k + ph) * amp for k, ph, amp in zip(rng.integers(9, 60, 14), rng.uniform(0, 6.3, 14), rng.uniform(0.02, 0.06, 14)))
    IR, PR = 0.62, 0.20   # iris and pupil radius, as a fraction of the eyeball radius
    t = np.clip((r - PR) / (IR - PR), 0, 1)
    inner, mid, outer = np.array([0.95, 0.62, 0.10]), np.array([0.80, 0.46, 0.06]), np.array([0.30, 0.13, 0.02])
    iris = np.where(t[..., None] < 0.55, inner + (mid - inner) * (t[..., None] / 0.55), mid + (outer - mid) * ((t[..., None] - 0.55) / 0.45))
    iris = iris * (1 + streak[..., None] * 2.2)
    limbal = np.clip(1 - np.abs(r - IR) / 0.07, 0, 1)[..., None]
    sclera = np.array([0.20, 0.13, 0.10]) * np.clip(1.4 - r, 0.3, 1)[..., None]
    col = np.where((r < IR)[..., None], iris, sclera)
    col = col * (1 - 0.85 * limbal)
    pupil = np.clip((PR - r) / 0.025 + 0.5, 0, 1)[..., None]
    col = col * (1 - pupil) + np.array([0.01, 0.01, 0.01]) * pupil
    img = bpy.data.images.new("lion_eye", S, S, alpha=False)
    rgba = np.concatenate([np.clip(col, 0, 1), np.ones((S, S, 1), np.float32)], axis=2)
    img.pixels = rgba.astype(np.float32).ravel(); img.pack()
    return img

eye_mat = bpy.data.materials.new("LionEye")
nt = eye_mat.node_tree
bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = eye_texture()
nt.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
bsdf.inputs['Roughness'].default_value = 0.06
bsdf.inputs['Metallic'].default_value = 0.0

eye_bm = bmesh.new()
uvl = eye_bm.loops.layers.uv.new("UVMap")
eye_bm.loops.layers.uv.new("UVMap.001")
grp = eye_bm.verts.layers.int.new("grp")   # 1 eye, 2 upper lid, 3 lower lid; negative = right side
eye_info = []
for side, (cen, n) in zip(("L", "R"), eye_frames):
    sgn = 1 if side == "L" else -1
    s = n.cross(UP).normalized(); u = s.cross(n).normalized()
    if u.z < 0: u = -u
    c0 = cen - n * (EYE_R - EYE_OUT)
    lid_uv = dark_uv(cen)
    def P(r, lon, lat): return c0 + r * (math.cos(lat) * (math.cos(lon) * n + math.sin(lon) * u) + math.sin(lat) * s)
    def patch(r, lon0, lon1, lat0, lat1, nl, nt_, g, uvf):
        rows = [[eye_bm.verts.new(P(r, lon0 + (lon1 - lon0) * i / nl, lat0 + (lat1 - lat0) * j / nt_)) for j in range(nt_ + 1)] for i in range(nl + 1)]
        for row in rows:
            for v in row: v[grp] = g * sgn
        fs = []
        for i in range(nl):
            for j in range(nt_):
                f = eye_bm.faces.new((rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]))
                if f.calc_center_median().dot(n) < 0: pass
                fs.append(f)
        for f in fs:
            f.smooth = True
            for l in f.loops: l[uvl].uv = uvf(l.vert.co)
        return fs
    def eye_uv(co):
        d = co - c0
        return Vector((0.5 + 0.5 * d.dot(s) / EYE_R, 0.5 + 0.5 * d.dot(u) / EYE_R))
    # the front 100 degrees of the eyeball is all that can ever show
    fs = patch(EYE_R, -math.radians(80), math.radians(80), -math.radians(80), math.radians(80), 12, 12, 1, eye_uv)
    for f in fs: f.material_index = 1
    lr = EYE_R + LID_GAP
    patch(lr, LID_UP_EDGE, LID_UP_EDGE + math.radians(85), -math.radians(72), math.radians(72), 6, 10, 2, lambda co: lid_uv)
    patch(lr, LID_LOW_EDGE - math.radians(70), LID_LOW_EDGE, -math.radians(72), math.radians(72), 5, 10, 3, lambda co: lid_uv)
    eye_info.append((side, c0, n, s, u))
bmesh.ops.recalc_face_normals(eye_bm, faces=eye_bm.faces)
eye_me = bpy.data.meshes.new("eyes"); eye_bm.to_mesh(eye_me)
gvals = [v[grp] for v in eye_bm.verts]; eye_bm.free()
# make sure the normals point away from each eye centre
eye_ob = bpy.data.objects.new("eyes", eye_me); scene.collection.objects.link(eye_ob)
eye_me.materials.append(mat); eye_me.materials.append(eye_mat)
for p in eye_me.polygons:
    side_i = 0 if p.center.y > 0 else 1
    if (p.center - eye_info[side_i][1]).dot(p.normal) < 0: p.flip()

# ------------------------------------------------------------------ face bones
bpy.context.view_layer.objects.active = arm
for o in bpy.data.objects: o.select_set(o == arm)
bpy.ops.object.mode_set(mode='EDIT')
eb = arm.data.edit_bones
head_b = eb["Bip01-Head"]
def add_bone(name, at, direction, up, length=1.2, parent=head_b):
    b = eb.new(name); b.head = at; b.tail = at + Vector(direction).normalized() * length
    b.align_roll(up); b.parent = parent; b.use_deform = True
    return b
FACE = {}   # name -> (centre, radius, strength) for the soft weights
for side, c0, n, s, u in eye_info:
    sg = 1 if side == "L" else -1
    add_bone("FX_Eye_" + side, c0, n, u, 1.0)
    add_bone("FX_LidUp_" + side, c0, n, u, 0.9)
    add_bone("FX_LidLow_" + side, c0, n, u, 0.8)
    cen = c0 + n * (EYE_R - EYE_OUT)
    FACE["FX_Brow_" + side] = (cen + u * 1.05 - s * 0.0 + n * 0.1, 1.5, 0.95)
    add_bone("FX_Brow_" + side, FACE["FX_Brow_" + side][0], FWD, UP, 1.0)
for side, sg in (("L", 1), ("R", -1)):
    FACE["FX_Lip_" + side] = (Vector((31.6, sg * 1.7, 23.6)), 2.3, 1.0)
    add_bone("FX_Lip_" + side, FACE["FX_Lip_" + side][0], FWD, UP, 1.2)
# the corners of the mouth, where the upper lip meets the jaw: pulled back, they open the roar up to the molars
CORNER = {}
for side, sg in (("L", 1), ("R", -1)):
    CORNER["FX_Corner_" + side] = FACE["FX_Corner_" + side] = (Vector((28.1, sg * 2.5, 22.0)), 2.3, 0.85)
    add_bone("FX_Corner_" + side, FACE["FX_Corner_" + side][0], FWD, UP, 1.0)
FACE["FX_Nose"] = (Vector((32.3, 0, 25.6)), 2.0, 0.9)
add_bone("FX_Nose", FACE["FX_Nose"][0], FWD, UP, 1.2)
ear_bones = {}
bpy.ops.object.mode_set(mode='OBJECT')

# ears: a bone from the base of each ear shell to its tip
ear_data = []
for o in (part,):
    bmp = bmesh.new(); bmp.from_mesh(me_p); bmp.verts.ensure_lookup_table()
    for c in islands(bmp):
        lo, hi = bbox(c)
        if lo.z > 27 and lo.x > 25 and hi.x < 28.6 and abs((lo.y + hi.y) / 2) > 2 and len(c) > 60:
            side = "L" if lo.y + hi.y > 0 else "R"
            zs = sorted(c, key=lambda v: v.co.z)
            base = sum((v.co for v in zs[:len(zs) // 4]), Vector()) / (len(zs) // 4)
            tip = sum((v.co for v in zs[-len(zs) // 6:]), Vector()) / (len(zs) // 6)
            ear_data.append((side, base.copy(), tip.copy(), [v.index for v in c], lo.z, hi.z))
    bmp.free()
assert len(ear_data) == 2, len(ear_data)
bpy.ops.object.mode_set(mode='EDIT')
eb = arm.data.edit_bones
for side, base, tip, idx, z0, z1 in ear_data:
    b = eb.new("FX_Ear_" + side); b.head = base; b.tail = tip; b.align_roll(FWD); b.parent = eb["Bip01-Head"]
bpy.ops.object.mode_set(mode='OBJECT')

# ------------------------------------------------------------------ weights
def vg(ob, name): return ob.vertex_groups.get(name) or ob.vertex_groups.new(name=name)
for side_i, side in enumerate(("L", "R")):
    sg = 1 if side == "L" else -1
    for g, bn in ((1, "FX_Eye_"), (2, "FX_LidUp_"), (3, "FX_LidLow_")):
        vg(eye_ob, bn + side).add([i for i, x in enumerate(gvals) if x == g * sg], 1.0, 'REPLACE')

def smoothstep(x): x = max(0.0, min(1.0, x)); return x * x * (3 - 2 * x)
def soften(ob, only_head_weighted=True):
    m = ob.data
    hg = ob.vertex_groups.get("Bip01-Head"); jg = ob.vertex_groups.get("BN_Mouth_01")
    for v in m.vertices:
        w = {g.group: g.weight for g in v.groups}
        hw = w.get(hg.index, 0.0) if hg else 0.0
        jw = w.get(jg.index, 0.0) if jg else 0.0
        if hw + jw < 0.5: continue
        tot = 0.0; adds = []
        for name, (c, r, k) in FACE.items():
            # the corners take skin from the head and the jaw alike; the rest of the face is the head's only
            if hw < 0.5 and name not in CORNER: continue
            if name in CORNER and (v.co.y > 0) != (c.y > 0): continue
            f = smoothstep(1 - (v.co - c).length / r) * k
            if f > 0.01: adds.append((name, f)); tot += f
        if not adds: continue
        scale = min(1.0, 0.97 / tot) if tot > 0.97 else 1.0
        tot2 = sum(f * scale for _, f in adds)
        for gi, gw in w.items(): ob.vertex_groups[gi].add([v.index], gw * (1 - tot2), 'REPLACE')
        for name, f in adds: vg(ob, name).add([v.index], f * scale, 'REPLACE')
soften(part)
# whisker cards sit on the lip pads: they follow the lips rigidly (the fangs and gums do not)
bmw = bmesh.new(); bmw.from_mesh(me); bmw.verts.ensure_lookup_table()
uvw = bmw.loops.layers.uv.active
whisk = []
for c in islands(bmw):
    lo, hi = bbox(c)
    if len(c) <= 8 and lo.x > 28.5 and hi.z < 26 and lo.z > 20.5:
        cen = (lo + hi) / 2
        whisk.append(([v.index for v in c], cen))
bmw.free()
print("whisker cards", len(whisk))
for idx, cen in whisk:
    side = "L" if cen.y > 0 else "R"
    for g in mesh.vertex_groups: g.remove(idx)
    vg(mesh, "FX_Lip_" + side).add(idx, 0.75, 'REPLACE'); vg(mesh, "Bip01-Head").add(idx, 0.25, 'REPLACE')
for side, base, tip, idx, z0, z1 in ear_data:
    for i in idx:
        v = me_p.vertices[i]
        f = smoothstep((v.co.z - z0) / max(0.01, (z1 - z0) * 0.45))
        for g in v.groups: part.vertex_groups[g.group].add([i], g.weight * (1 - f), 'REPLACE')
        vg(part, "FX_Ear_" + side).add([i], f, 'REPLACE')

# ------------------------------------------------------------------ join, tidy
for o in bpy.data.objects: o.select_set(o in (mesh, part, eye_ob))
bpy.context.view_layer.objects.active = mesh
eye_ob.parent = arm
md = eye_ob.modifiers.new("Armature", 'ARMATURE'); md.object = arm
bpy.ops.object.join()
me = mesh.data
if "smooth_set" in me.attributes: me.attributes.remove(me.attributes["smooth_set"])
if "grp" in me.attributes: me.attributes.remove(me.attributes["grp"])
bpy.ops.object.vertex_group_limit_total(group_select_mode='ALL', limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode='ALL', lock_active=False)
arm.animation_data.action = act
print("RESULT verts", len(me.vertices), "tris", sum(len(p.vertices) - 2 for p in me.polygons), "bones", len(arm.data.bones), "mats", [m.name for m in me.materials])
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(OUT))

if REVIEW:
    os.makedirs(REVIEW, exist_ok=True)
    arm.animation_data.action = None
    for pb in arm.pose.bones: pb.matrix_basis.identity()
    setup_review(scene)
    hc = Vector((29.5, 0, 25.5))
    shot(scene, REVIEW + "/01_body.png", (-4, 0, 17), (0.25, 1, 0.12), 82)
    shot(scene, REVIEW + "/01_head34.png", hc, (1, 0.8, 0.15), 15)
    shot(scene, REVIEW + "/01_headfront.png", hc, (1, 0, 0.0), 15)
    shot(scene, REVIEW + "/01_eye.png", (29.6, 1.7, 27), (1, 0.7, 0.1), 5)
