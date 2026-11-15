"""Shared helpers for the lion_v2 build scripts (run inside Blender)."""
import bpy, bmesh, math
from mathutils import Vector, Matrix, Quaternion

ARM, MESH = "LionRig", "Lion"
FWD, UP, SIDE = Vector((1, 0, 0)), Vector((0, 0, 1)), Vector((0, 1, 0))  # lion axes in Blender (left = +Y)

def islands(bm):
    seen, out = set(), []
    for v in bm.verts:
        if v.index in seen: continue
        st, comp = [v], []; seen.add(v.index)
        while st:
            a = st.pop(); comp.append(a)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in seen: seen.add(b.index); st.append(b)
        out.append(comp)
    return out

def bbox(vs):
    cs = [v.co if hasattr(v, "co") else v for v in vs]
    return Vector([min(c[i] for c in cs) for i in range(3)]), Vector([max(c[i] for c in cs) for i in range(3)])

def setup_review(scene, res=(1100, 800)):
    scene.render.engine = 'BLENDER_WORKBENCH'
    sh = scene.display.shading; sh.light = 'STUDIO'; sh.color_type = 'TEXTURE'
    scene.render.resolution_x, scene.render.resolution_y = res
    cam = bpy.data.objects.get("ReviewCam")
    if cam is None:
        cam = bpy.data.objects.new("ReviewCam", bpy.data.cameras.new("ReviewCam")); scene.collection.objects.link(cam)
    scene.camera = cam
    if scene.world is None: scene.world = bpy.data.worlds.new("w")
    return cam

def shot(scene, path, target, direction, ortho, dist=200):
    cam = scene.camera
    d = Vector(direction).normalized()
    cam.location = Vector(target) + d * dist
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    cam.data.type = 'ORTHO'; cam.data.ortho_scale = ortho
    cam.data.clip_start, cam.data.clip_end = 0.1, 5000
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
