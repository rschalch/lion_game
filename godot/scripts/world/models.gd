class_name Models
extends RefCounted
## Low-poly props from the Kenney packs (CC0, assets/models/kenney). A model is loaded once,
## flattened into (Geo, Material) parts and then merged into the floor batches wherever it's
## placed, exactly like the boxes built in code: a thousand benches cost no extra draw calls.
## Materials are shared across models by colour/texture, so they batch together too.
##
##   Models.put(F, "furniture/bench", x, y, z, ry, {"w": 2.4})
## F is a Frame or a FloorBuilder (anything with geo(geometry, mat, x, y, z, o)). The model sits
## on y with its footprint centred on (x, z). Size: "h" (height), "w" (longest horizontal side),
## "d" (depth, the model's local z), or "s" (plain scale); default: the pack's real size.
## Options: cast (default true), ceil, tint ({material name: colour}, e.g. {"carpet": 0x3a5a7a}).

const ROOT := "res://assets/models/kenney/"
## Packs that aren't Kenney's (built by tools/models/build_models.py; see assets/models/CREDITS.md)
const OWN := "res://assets/models/"
const OWN_PACKS := ["mannequins", "vehicles", "characters"]
## Looks by material name, for the models above (Kenney's all get the same matte finish)
const LOOKS := {"Mannequin": {"roughness": 0.32}, "Stand": {"roughness": 0.35, "metallic": 0.85}}
## Metres per model unit for each pack, so that with no size option a model has its real size
## (a Kenney chair is ~0.9 m tall, a sedan ~4.5 m long, an apple ~8 cm).
const PACK_SCALE := {"furniture": 0.2, "cars": 1.75, "food": 0.42, "nature": 4.0, "mannequins": 1.0, "vehicles": 1.0}

static var _models := {}   # name -> {parts: [[Geo, Material]], aabb: AABB}
static var _mats := {}     # look key -> shared StandardMaterial3D
static var _scaled := {}   # "name|scale" -> parts placed on the floor, centred

static func path(name: String) -> String:
	if name.get_slice("/", 0) in OWN_PACKS: return OWN + name + ".glb"
	return ROOT + name + (".obj" if name.begins_with("furniture/") else ".glb")

static func model(name: String) -> Dictionary:
	if _models.has(name): return _models[name]
	var res = load(path(name))
	var byMat := {}   # Material -> Geo
	if res is Mesh: _addMesh(res, null, Transform3D.IDENTITY, byMat)
	elif res is PackedScene:
		var n: Node = res.instantiate()
		_walk(n, Transform3D.IDENTITY, byMat)
		n.free()
	else: push_error("Models: can't load " + name)
	var parts := []
	var box := AABB()
	var first := true
	for m in byMat:
		var g: Geo = byMat[m]
		parts.append([g, m])
		for v in g.verts:
			if first: box = AABB(v, Vector3.ZERO); first = false
			else: box = box.expand(v)
	var d := {"parts": parts, "aabb": box}
	_models[name] = d
	return d

static func size(name: String) -> Vector3: return model(name).aabb.size

static func _walk(n: Node, xf: Transform3D, byMat: Dictionary) -> void:
	var t := xf
	if n is Node3D: t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		_addMesh((n as MeshInstance3D).mesh, n, t, byMat)
	for c in n.get_children(): _walk(c, t, byMat)

static func _addMesh(mesh: Mesh, mi, t: Transform3D, byMat: Dictionary) -> void:
	for i in mesh.get_surface_count():
		var src: Material = null
		if mi: src = mi.get_surface_override_material(i)
		if src == null: src = mesh.surface_get_material(i)
		var mat := _shared(src)
		var a := mesh.surface_get_arrays(i)
		var g := Geo.new()
		g.verts = a[Mesh.ARRAY_VERTEX]
		var nv := g.verts.size()
		if a[Mesh.ARRAY_NORMAL] != null: g.norms = a[Mesh.ARRAY_NORMAL]
		if a[Mesh.ARRAY_TEX_UV] != null: g.uvs = a[Mesh.ARRAY_TEX_UV]
		if a[Mesh.ARRAY_COLOR] != null: g.colors = a[Mesh.ARRAY_COLOR]
		if a[Mesh.ARRAY_INDEX] != null: g.idx = a[Mesh.ARRAY_INDEX]
		else:
			g.idx.resize(nv)
			for k in nv: g.idx[k] = k
		if g.norms.size() != nv: g.compute_normals()
		g = g.transformed(t)
		if byMat.has(mat): byMat[mat].append_geo(g)
		else: byMat[mat] = g

## One material per look (colour + texture + transparency), shared by every model.
static func _shared(src: Material) -> StandardMaterial3D:
	var col := Color.WHITE
	var tex: Texture2D = null
	if src is BaseMaterial3D:
		col = src.albedo_color; tex = src.albedo_texture
	var mname := src.resource_name if src else ""
	var key := "%s|%s|%s" % [mname, col.to_html(), tex.resource_path if tex else ""]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.resource_name = mname
	m.albedo_color = col
	if tex:
		m.albedo_texture = tex
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS   # palette textures: no bleeding
	m.roughness = 0.75
	if LOOKS.has(mname):
		m.roughness = LOOKS[mname].get("roughness", 0.75); m.metallic = LOOKS[mname].get("metallic", 0.0)
	if col.a < 0.99:   # glass
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.1
	_mats[key] = m
	return m

static var _tints := {}
## A copy of a shared material in another colour (tint = {material name: Color or 0xRRGGBB}).
static func _tinted(m: StandardMaterial3D, c) -> StandardMaterial3D:
	var col := Mat.col(c)
	var key := "%d|%s" % [m.get_instance_id(), col.to_html()]
	if not _tints.has(key):
		var t: StandardMaterial3D = m.duplicate()
		t.albedo_color = Color(col.r, col.g, col.b, m.albedo_color.a)
		_tints[key] = t
	return _tints[key]

## The model's parts scaled by s, standing on y = 0 with its footprint centred on the origin.
static func parts(name: String, s: float, tint: Dictionary = {}) -> Array:
	var key := "%s|%.4f|%s" % [name, s, str(tint)]
	if _scaled.has(key): return _scaled[key]
	var md := model(name)
	var b: AABB = md.aabb
	var c := b.position + b.size / 2
	var t := Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(-c.x * s, -b.position.y * s, -c.z * s))
	var out := []
	for p in md.parts:
		var m: StandardMaterial3D = p[1]
		if tint.has(m.resource_name): m = _tinted(m, tint[m.resource_name])
		out.append([(p[0] as Geo).transformed(t), m])
	_scaled[key] = out
	return out

static func scaleFor(name: String, o: Dictionary) -> float:
	var sz := size(name)
	if o.has("s"): return o.s
	if o.has("h"): return o.h / maxf(sz.y, 1e-4)
	if o.has("d"): return o.d / maxf(sz.z, 1e-4)
	if o.has("w"): return o.w / maxf(maxf(sz.x, sz.z), 1e-4)
	return PACK_SCALE.get(name.get_slice("/", 0), 1.0)

static func put(F, name: String, x: float, y: float, z: float, ry: float = 0.0, o: Dictionary = {}) -> void:
	var gopt := {"ry": ry, "cast": o.get("cast", true), "ceil": o.get("ceil", false)}
	for p in parts(name, scaleFor(name, o), o.get("tint", {})):
		F.geo(p[0], p[1], x, y, z, gopt)

static var _instMeshes := {}
## The model as one ArrayMesh (a surface per material), for MultiMesh instancing.
static func instMesh(name: String, s: float, tint: Dictionary = {}) -> ArrayMesh:
	var key := "%s|%.4f|%s" % [name, s, str(tint)]
	if _instMeshes.has(key): return _instMeshes[key]
	var am := ArrayMesh.new()
	for p in parts(name, s, tint):
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (p[0] as Geo).to_arrays(false))
		am.surface_set_material(am.get_surface_count() - 1, p[1])
	_instMeshes[key] = am
	return am

## Like put(), but drawn as an instance (FloorBuilder.instance): for models placed by the hundred.
static func putInstanced(F, name: String, x: float, y: float, z: float, ry: float = 0.0, o: Dictionary = {}) -> void:
	var B: FloorBuilder = F.B if F is Frame else F
	var px := x
	var pz := z
	if F is Frame:
		var p: Dictionary = F.pt(x, z); px = p.x; pz = p.z
		ry += Frame.RY[F.rot]
	var t := Transform3D(Basis.from_euler(Vector3(0, ry, 0), EULER_ORDER_YXZ), Vector3(px, y + B.y0, pz))
	B.instance(instMesh(name, scaleFor(name, o), o.get("tint", {})), t, o.get("cast", true))

## A standalone node (for things that move or get removed: pickups, cars that get hit).
static func node(name: String, o: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	for p in parts(name, scaleFor(name, o), o.get("tint", {})):
		var mi := MeshInstance3D.new()
		mi.mesh = (p[0] as Geo).mesh()
		mi.material_override = p[1]
		root.add_child(mi)
	return root
