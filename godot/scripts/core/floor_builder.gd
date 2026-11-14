class_name FloorBuilder
extends RefCounted
## Port of the FloorBuilder in src/world.js: builds one floor's static geometry, merged per
## material (one draw call per material per 48 m chunk, so Godot can still cull by distance and
## frustum), plus the floor's gameplay colliders, nav blocks and wander points.
## Coordinates passed in are world x/z and floor-relative y (y0 = f * H is added).

const CHUNK := 96.0
## Low geometry (props, floors, shopfronts) isn't drawn past this distance: the fog has hidden it.
## Tall chunks (buildings, the skyline) are always drawn.
const VIS_END := 260.0

var f: int
var y0: float
var main: Batch
var ceil: Batch
var group: Node3D
var ceilGroup: Node3D
var colliders: Array = []
var navBlocks: Array = []
var wanderPoints: Array = []
var decks: Array = []
var doorSpecs: Array = []

func _init(floor_index: int, root: Node3D) -> void:
	f = floor_index
	y0 = f * C.H
	main = Batch.new(); ceil = Batch.new()
	group = Node3D.new(); group.name = "Floor%d" % f
	ceilGroup = Node3D.new(); ceilGroup.name = "Ceil%d" % f
	root.add_child(group); root.add_child(ceilGroup)

## Merge a geometry at (x, y, z) with Euler rotation (Three's YXZ order here, like the JS).
## Options: rx, ry, rz, ceil (goes into the ceiling group, hidden in top-down view), cast.
func geo(geometry: Geo, mat: Material, x: float, y: float, z: float, o: Dictionary = {}) -> void:
	var b := Basis.from_euler(Vector3(o.get("rx", 0.0), o.get("ry", 0.0), o.get("rz", 0.0)), EULER_ORDER_YXZ)
	var t := Transform3D(b, Vector3(x, y + y0, z))
	(ceil if o.get("ceil", false) else main).add(geometry, mat, t, o.get("cast", true))

## A box centred at (x, y, z). Options: collide (default true), opaque (true | false | "low"),
## ceil, cast (default true), visible (default true), rx, ry, rz. Returns the collider or null.
func box(x: float, y: float, z: float, w: float, h: float, d: float, mat: Material, o: Dictionary = {}):
	if o.get("visible", true):
		geo(Geo.box(w, h, d), mat, x, y, z, {"ceil": o.get("ceil", false), "cast": o.get("cast", true), "rx": o.get("rx", 0.0), "ry": o.get("ry", 0.0), "rz": o.get("rz", 0.0)})
	if o.get("collide", true):
		return collider(x - w / 2, x + w / 2, z - d / 2, z + d / 2, y + h / 2, o.get("opaque", true))
	return null

func collider(minX: float, maxX: float, minZ: float, maxZ: float, top: float = 3.0, opaque = true) -> Dictionary:
	var c := {"minX": minf(minX, maxX), "maxX": maxf(minX, maxX), "minZ": minf(minZ, maxZ), "maxZ": maxf(minZ, maxZ), "top": top, "opaque": opaque}
	colliders.append(c)
	return c

func floorPlane(r: Dictionary, mat: Material, y: float = 0.0, tile: float = 4.0) -> void:
	var w: float = r.maxX - r.minX
	var d: float = r.maxZ - r.minZ
	var g := Geo.plane(w, d).scaleUV(w / tile, d / tile)
	geo(g, mat, (r.minX + r.maxX) / 2, y, (r.minZ + r.maxZ) / 2, {"rx": -PI / 2, "cast": false})

func ceilPlane(r: Dictionary, mat: Material, y: float) -> void:
	var w: float = r.maxX - r.minX
	var d: float = r.maxZ - r.minZ
	geo(Geo.plane(w, d), mat, (r.minX + r.maxX) / 2, y, (r.minZ + r.maxZ) / 2, {"rx": PI / 2, "cast": false, "ceil": true})

## Static meshes (MeshInstance3D from Geo.mesh_node without meta "dynamic") are merged into the
## batches and freed; anything else (groups, labels, lights, dynamic meshes) is added as a node.
## The object's position is floor-relative (y0 is added). Returns obj (which may be freed if merged:
## don't keep references to static meshes).
func add(obj: Node3D, is_ceil: bool = false) -> Node3D:
	obj.position.y += y0
	if obj is MeshInstance3D and obj.has_meta("geo") and not obj.get_meta("dynamic", false) and obj.get_child_count() == 0 and obj.visible:
		var mi := obj as MeshInstance3D
		(ceil if is_ceil else main).add(obj.get_meta("geo"), mi.material_override, obj.transform, mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		obj.free()
		return null
	(ceilGroup if is_ceil else group).add_child(obj)
	return obj

func finish() -> void:
	main.build(group)
	ceil.build(ceilGroup)


class Batch:
	var groups := {}   # key -> {mat, cast, geo}

	func add(g: Geo, mat: Material, t: Transform3D, cast: bool) -> void:
		var ck := Vector2i(int(floor(t.origin.x / FloorBuilder.CHUNK)), int(floor(t.origin.z / FloorBuilder.CHUNK)))
		var key := [mat.get_instance_id(), cast, ck]
		var e = groups.get(key)
		if e == null:
			e = {"mat": mat, "cast": cast, "geo": Geo.new()}
			groups[key] = e
		var src := g
		if mat.has_meta("flat"): src = g.flat()
		e.geo.append_geo(src.transformed(t))

	func build(parent: Node3D) -> void:
		for e in groups.values():
			var g: Geo = e.geo
			if g.idx.size() == 0: continue
			var am := ArrayMesh.new()
			var needs_tan: bool = e.mat is BaseMaterial3D and (e.mat.normal_enabled or e.mat.roughness_texture != null)
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g.to_arrays(needs_tan))
			var mi := MeshInstance3D.new()
			mi.mesh = am
			mi.material_override = e.mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e.cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if am.get_aabb().size.y < 12.0:
				mi.visibility_range_end = FloorBuilder.VIS_END
				mi.visibility_range_end_margin = 20.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			parent.add_child(mi)
		groups.clear()
