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
## Indoors the fog leaves 5-8 % at this distance and the mall is 224 m across: nothing past it
## shows, so main lowers the range of every low chunk while you're inside (P3).
const VIS_END_INDOORS := 170.0
## Every node with a visibility range (low chunks, instanced cars), for setDrawDistance.
static var ranged: Array = []

## Sets the range on every ranged node, a slice a frame (P13: all ~14,000 at once took 6 ms on the
## frame you walked out of a door): stepDrawDistance() each frame does the work.
static var _drawD := VIS_END
static var _drawI := 0
static func setDrawDistance(d: float, now := false) -> void:
	_drawD = d; _drawI = 0
	if now: stepDrawDistance(ranged.size())

## Up to `budget` nodes towards the last setDrawDistance; false when there's nothing left to do.
static func stepDrawDistance(budget := 2500) -> bool:
	if _drawI >= ranged.size(): return false
	var end := mini(ranged.size(), _drawI + budget)
	for i in range(_drawI, end):
		var n = ranged[i]
		if is_instance_valid(n) and n.visibility_range_end != _drawD: (n as GeometryInstance3D).visibility_range_end = _drawD
	_drawI = end
	return true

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
## Instanced models (cars): [mesh, cast, chunk] -> transforms. Drawn as one MultiMesh per model per
## chunk instead of being merged vertex by vertex (P7: ~0.45 ms of GDScript per car, 2,500 cars).
var instances := {}

## root null: no groups are made (WorldBake fills in the baked ones).
func _init(floor_index: int, root: Node3D) -> void:
	f = floor_index
	y0 = f * C.H
	main = Batch.new(); ceil = Batch.new()
	if root == null: return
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
	# one piece per chunk (B25). The texture is laid in world space (u = x, v = -z), not from the
	# piece's corner: the floor is cut into many rects (footprints, around voids, ramps, the ladder)
	# and each starting its own grid broke the tiles into strips of odd widths at every cut.
	for p in chunkTiles(r):
		var w: float = p.maxX - p.minX
		var d: float = p.maxZ - p.minZ
		var g := Geo.plane(w, d).scaleUV(w / tile, d / tile)
		var off := Vector2(fposmod(p.minX / tile, 1.0), fposmod(-p.maxZ / tile, 1.0))
		if off != Vector2.ZERO:
			for i in g.uvs.size(): g.uvs[i] += off
		geo(g, mat, (p.minX + p.maxX) / 2, y, (p.minZ + p.maxZ) / 2, {"rx": -PI / 2, "cast": false})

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

## Render layer bit of floor f's geometry (layer 1 stays for dynamic things: lion, player, items).
## A floor's lit-floor fill lights reach only its own geometry (Gfx.setLitFloors).
static func layerBit(floor_index: int) -> int: return 1 << (floor_index + 1)

## Put everything built for this floor (both groups) on its render layer. Call after the world
## is built; nodes added later keep the default layer.
func applyLayer(bit: int = -1) -> void:
	if bit < 0: bit = layerBit(f)
	for g in [group, ceilGroup]: _setLayers(g, bit)

## Render layer of the city outside (layer 19): not layer 1, which gets the lit-floor fill while
## you stand on a lit floor; that fill lit every street (B26). Not layer 20 either: that is the
## lion's (Lion.LIGHT_LAYER), whose rules follow the lion's floor (B46). Floors use layers 2-10.
## The street's pool lights reach it: every lamp on your floor (LightPool, 0xFFFFF less the lion's
## layer) and the ground floor's lamps from any floor.
const CITY_BIT := 1 << 18

## r cut on the CHUNK grid. A ground plane in one piece is one batch, and its visibility range is
## measured from its centre, hundreds of metres away from its far corners: the ground vanished
## there (B25).
static func chunkTiles(r: Dictionary) -> Array:
	var out: Array = []
	var x0: float = r.minX
	while x0 < r.maxX - 0.01:
		var x1: float = minf(r.maxX, (floorf(x0 / CHUNK + 1e-4) + 1.0) * CHUNK)
		var z0: float = r.minZ
		while z0 < r.maxZ - 0.01:
			var z1: float = minf(r.maxZ, (floorf(z0 / CHUNK + 1e-4) + 1.0) * CHUNK)
			out.append({"minX": x0, "maxX": x1, "minZ": z0, "maxZ": z1})
			z0 = z1
		x0 = x1
	return out

static func _setLayers(n: Node, bit: int) -> void:
	if n is VisualInstance3D: (n as VisualInstance3D).layers = bit
	for c in n.get_children(): _setLayers(c, bit)

static func chunkCentre(ck: Vector2i, y: float) -> Vector3:
	return Vector3((ck.x + 0.5) * CHUNK, y, (ck.y + 0.5) * CHUNK)

func instance(mesh: Mesh, t: Transform3D, cast: bool) -> void:
	var ck := Vector2i(int(floor(t.origin.x / CHUNK)), int(floor(t.origin.z / CHUNK)))
	var key := [mesh, cast, ck]
	if not instances.has(key): instances[key] = []
	instances[key].append(t)

func finish() -> void:
	for key in instances:
		var ts: Array = instances[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = key[0]
		mm.instance_count = ts.size()
		var o := chunkCentre(key[2], (ts[0] as Transform3D).origin.y)   # see Batch.build
		for i in ts.size():
			var tt: Transform3D = ts[i]
			mm.set_instance_transform(i, Transform3D(tt.basis, tt.origin - o))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = o
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key[1] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = VIS_END
		mmi.visibility_range_end_margin = 20.0
		group.add_child(mmi)
		ranged.append(mmi)
	instances.clear()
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
		for key in groups:
			var e: Dictionary = groups[key]
			var g: Geo = e.geo
			if g.idx.size() == 0: continue
			var am := ArrayMesh.new()
			var needs_tan: bool = e.mat is BaseMaterial3D and (e.mat.normal_enabled or e.mat.roughness_texture != null)
			# the node sits at its chunk's centre with the vertices relative to it: a visibility range
			# is measured to the node, and with every batch at the world origin, low geometry more
			# than the range from the mall's centre vanished wherever you stood
			var o := FloorBuilder.chunkCentre(key[2], g.verts[0].y)
			var arr := g.to_arrays(needs_tan)
			arr[Mesh.ARRAY_VERTEX] = Transform3D(Basis(), -o) * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			mi.position = o
			mi.material_override = e.mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e.cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if am.get_aabb().size.y < 12.0:
				mi.visibility_range_end = FloorBuilder.VIS_END
				mi.visibility_range_end_margin = 20.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				FloorBuilder.ranged.append(mi)
			parent.add_child(mi)
		groups.clear()
