"""lion_v2 step 3: export the game file.

  blender --background --python build/03_export.py -- <master.blend> <out.glb>

Writes the mesh, the skeleton and one glTF animation per NLA track (clip).
"""
import bpy, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
argv = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=os.path.abspath(argv[0]))
arm, mesh = bpy.data.objects[ARM], bpy.data.objects[MESH]
for o in bpy.data.objects: o.select_set(o in (arm, mesh))
bpy.context.view_layer.objects.active = arm
arm.animation_data.action = None
for tr in arm.animation_data.nla_tracks: tr.mute = False
for pb in arm.pose.bones: pb.matrix_basis.identity()
bpy.ops.export_scene.gltf(filepath=os.path.abspath(argv[1]), export_format='GLB', use_selection=True,
    export_animations=True, export_animation_mode='NLA_TRACKS', export_force_sampling=True,
    export_skins=True, export_def_bones=False, export_tangents=True, export_yup=True, export_apply=False)
print("EXPORTED", argv[1], os.path.getsize(argv[1]))
