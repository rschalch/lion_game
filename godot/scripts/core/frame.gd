class_name Frame
extends RefCounted
## Port of Frame in src/world.js: a rotated/translated view of a FloorBuilder. Build in local
## coordinates (wing along +x); everything lands in world space. Rotations are 90-degree steps,
## so boxes and colliders stay axis-aligned.

const RY := [0.0, -PI / 2, PI, PI / 2]

var B: FloorBuilder
var f: int
var ox: float
var oz: float
var rot: int

func _init(builder: FloorBuilder, origin_x: float = 0.0, origin_z: float = 0.0, rotation: int = 0) -> void:
	B = builder; f = builder.f; ox = origin_x; oz = origin_z; rot = rotation

func pt(x: float, z: float) -> Dictionary:
	var p := C.rotPt(rot, x, z)
	return {"x": ox + p[0], "z": oz + p[1]}
func dir(x: float, z: float) -> Dictionary:
	var p := C.rotPt(rot, x, z)
	return {"x": p[0], "z": p[1]}
func rect(minX: float, maxX: float, minZ: float, maxZ: float) -> Dictionary:
	var p := pt(minX, minZ)
	var q := pt(maxX, maxZ)
	return {"minX": minf(p.x, q.x), "maxX": maxf(p.x, q.x), "minZ": minf(p.z, q.z), "maxZ": maxf(p.z, q.z)}
func box(x: float, y: float, z: float, w: float, h: float, d: float, mat: Material, o: Dictionary = {}):
	var p := pt(x, z)
	var odd := rot % 2 == 1
	return B.box(p.x, y, p.z, d if odd else w, h, w if odd else d, mat, o)
func collider(minX: float, maxX: float, minZ: float, maxZ: float, top: float = 3.0, opaque = true) -> Dictionary:
	var r := rect(minX, maxX, minZ, maxZ)
	return B.collider(r.minX, r.maxX, r.minZ, r.maxZ, top, opaque)
func floorPlane(r: Dictionary, mat: Material, y: float = 0.0, tile: float = 4.0) -> void:
	B.floorPlane(rect(r.minX, r.maxX, r.minZ, r.maxZ), mat, y, tile)
func ceilPlane(r: Dictionary, mat: Material, y: float) -> void:
	B.ceilPlane(rect(r.minX, r.maxX, r.minZ, r.maxZ), mat, y)
func geo(geometry: Geo, mat: Material, x: float, y: float, z: float, o: Dictionary = {}) -> void:
	var p := pt(x, z)
	var o2 := o.duplicate()
	o2.ry = o.get("ry", 0.0) + RY[rot]
	B.geo(geometry, mat, p.x, y, p.z, o2)
func add(obj: Node3D, is_ceil: bool = false) -> Node3D:
	var p := pt(obj.position.x, obj.position.z)
	obj.position.x = p.x; obj.position.z = p.z
	# Three keeps the Euler angles when the order changes; Godot would keep the orientation
	var e := obj.rotation
	obj.rotation_order = EULER_ORDER_YXZ
	obj.rotation = Vector3(e.x, e.y + RY[rot], e.z)
	return B.add(obj, is_ceil)
func wander(x: float, z: float) -> void: B.wanderPoints.append(pt(x, z))
func navBlock(minX: float, maxX: float, minZ: float, maxZ: float) -> void: B.navBlocks.append(rect(minX, maxX, minZ, maxZ))
