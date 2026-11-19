"""Builds the game's character/mannequin/helicopter models from the CC0 sources in models/src.

    blender -b --python tools/models/build_models.py        (or: make models)

Out (godot/assets/models):
  mannequins/*.glb   Quaternius characters frozen in a pose, skin/hair as one "Mannequin"
                     material, clothes as "Top" / "Bottom" / "Shoes" / "Trim" (tinted per placement)
  mannequins/dressform.glb   the tailor's dummy, upright, 1.6 m
  vehicles/helicopter.glb    nodes Body and Rotor (the rotor turns in game), nose to +Z
The player uses models/src/quaternius_casual.glb as it is (copied to characters/player.glb).
"""
import bpy, os, shutil, mathutils, math

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "models", "src")
OUT = os.path.join(ROOT, "godot", "assets", "models")

BODY = {"Skin", "Skin_Darker", "Hair", "Eye", "Eyes", "Eyebrows"}
# material name -> role, per source; anything in a "Feet" mesh that isn't body is a shoe
ROLES = {
    "quaternius_casual": {"LightBrown": "Top", "LightBlue": "Bottom"},
    "quaternius_hoodie": {"Purple": "Top", "LightBlue": "Bottom"},
    "quaternius_woman": {"LimeGreen": "Top", "Gold": "Trim", "Red": "Mannequin", "Brown": "Mannequin"},
}
COLORS = {"Mannequin": (0.80, 0.77, 0.72), "Top": (0.45, 0.45, 0.45), "Bottom": (0.10, 0.11, 0.13),
          "Shoes": (0.04, 0.04, 0.04), "Trim": (0.30, 0.25, 0.12)}
# name -> (source, action, frame, decimate ratio)
MANNEQUINS = {
    "man_a": ("quaternius_casual", "Idle_Neutral", 1, 1.0),
    "man_b": ("quaternius_casual", "Idle", 20, 1.0),
    "man_c": ("quaternius_hoodie", "Interact", 12, 1.0),
    "woman_a": ("quaternius_woman", "Idle_Neutral", 1, 1.0),
    "woman_b": ("quaternius_woman", "Interact", 12, 1.0),
    "woman_c": ("quaternius_woman", "Idle", 25, 1.0),
}

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name, col, rough=0.6, metal=0.0, emit=None):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1); b.inputs["Emission Strength"].default_value = 1.0
    return m

def export(path, objs, apply=True):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_apply=apply,
                              export_animations=False, export_yup=True)
    print("WROTE", os.path.relpath(path, ROOT), sum(len(o.data.polygons) for o in objs), "faces")

def mannequin(name, src, action, frame, ratio):
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, src + ".glb"))
    sc = bpy.context.scene
    arm = next(o for o in sc.objects if o.type == 'ARMATURE')
    act = next(a for a in bpy.data.actions if a.name.endswith("|" + action))
    arm.animation_data.action = act
    try: arm.animation_data.action_slot = act.slots[0]
    except Exception: pass
    sc.frame_set(frame)
    roles = ROLES[src]
    meshes = [o for o in sc.objects if o.type == 'MESH' and any(m.type == 'ARMATURE' for m in o.modifiers)]
    for o in meshes:
        feet = "Feet" in o.name
        for i, slot in enumerate(o.material_slots):
            n = slot.material.name.split(".")[0]
            role = "Mannequin" if n in BODY else ("Shoes" if feet else roles.get(n, "Mannequin"))
            slot.material = mat(role, COLORS[role], 0.35 if role == "Mannequin" else 0.8)
        bpy.context.view_layer.objects.active = o
        for m in list(o.modifiers):
            if m.type == 'ARMATURE': bpy.ops.object.modifier_apply(modifier=m.name)
        mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes: o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    o = meshes[0]; o.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if ratio < 1.0:   # collapsing tears the edges between clothes and skin: only if you must
        d = o.modifiers.new("d", 'DECIMATE'); d.ratio = ratio
        bpy.ops.object.modifier_apply(modifier="d")
    # stand on z = 0, centred
    zs = [v.co.z for v in o.data.vertices]; xs = [v.co.x for v in o.data.vertices]; ys = [v.co.y for v in o.data.vertices]
    off = mathutils.Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)))
    for v in o.data.vertices: v.co -= off
    bpy.ops.object.shade_smooth()
    export(os.path.join(OUT, "mannequins", name + ".glb"), [o])

def dressform():
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "reyshapes_mannequin.glb"))
    o = next(o for o in bpy.context.scene.objects if o.type == 'MESH')
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    zs = [v.co.z for v in o.data.vertices]
    h = max(zs) - min(zs); s = 1.6 / h
    z0 = min(zs)
    for v in o.data.vertices: v.co = mathutils.Vector((v.co.x * s, v.co.y * s, (v.co.z - z0) * s))
    # the torso is cloth ("Top", tinted in game), the stand below it brass
    top = mat("Top", (0.75, 0.72, 0.66), 0.9); stand = mat("Stand", (0.35, 0.27, 0.12), 0.35, 0.8)
    o.data.materials.clear(); o.data.materials.append(top); o.data.materials.append(stand)
    for p in o.data.polygons:
        p.material_index = 0 if p.center.z > 0.78 else 1
    bpy.ops.object.shade_smooth()
    o.name = "dressform"
    export(os.path.join(OUT, "mannequins", "dressform.glb"), [o])

def helicopter():
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "kazuma_helicopter.glb"))
    o = next(o for o in bpy.context.scene.objects if o.type == 'MESH')
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    o.parent = None
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=0.0005)   # the source faces aren't welded
    bpy.ops.mesh.separate(type='LOOSE'); bpy.ops.object.mode_set(mode='OBJECT')
    parts = [p for p in bpy.context.scene.objects if p.type == 'MESH']
    rotor, body = [], []
    for p in parts:
        ws = [p.matrix_world @ v.co for v in p.data.vertices]
        mn = mathutils.Vector((min(w.x for w in ws), min(w.y for w in ws), min(w.z for w in ws)))
        mx = mathutils.Vector((max(w.x for w in ws), max(w.y for w in ws), max(w.z for w in ws)))
        print("PART", p.name, len(p.data.polygons), [round(x, 2) for x in mn], [round(x, 2) for x in mx], [m.name for m in p.data.materials if m])
        # blades and hub: everything above the cabin roof that isn't the tail fin
        (rotor if mn.z > 1.2 and mx.y < 2.2 else body).append(p)
    def join(objs, name):
        bpy.ops.object.select_all(action='DESELECT')
        for q in objs: q.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1: bpy.ops.object.join()
        objs[0].name = name; return objs[0]
    B = join(body, "Body"); R = join(rotor, "Rotor")
    # the rotor turns about its own centre
    # the rotor turns about the mast (where the three blades meet)
    c = mathutils.Vector((0.0, 0.065, min(v.co.z for v in R.data.vertices)))
    print("ROTOR centre", [round(x, 3) for x in c])
    for v in R.data.vertices: v.co -= c
    R.location = c
    # rescue livery: white hull, red band, dark glass, grey metal
    look = {"Material.001": ("Hull", (0.82, 0.82, 0.80), 0.45, 0.2), "Material.003": ("Band", (0.55, 0.03, 0.03), 0.5, 0.1),
            "Material.004": ("Glass", (0.03, 0.05, 0.08), 0.1, 0.6), "Material.002": ("Metal", (0.06, 0.06, 0.07), 0.5, 0.6)}
    for ob in (B, R):
        for slot in ob.material_slots:
            n = slot.material.name
            if n in look:
                k = look[n]; slot.material = mat(k[0], k[1], k[2], k[3])
    export(os.path.join(OUT, "vehicles", "helicopter.glb"), [B, R], apply=False)

for n, a in MANNEQUINS.items(): mannequin(n, *a)
dressform()
helicopter()
os.makedirs(os.path.join(OUT, "characters"), exist_ok=True)
shutil.copyfile(os.path.join(SRC, "quaternius_casual.glb"), os.path.join(OUT, "characters", "player.glb"))
print("DONE")
