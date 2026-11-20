class_name WP
extends RefCounted
## Port of src/world.js lines 1144-2062: decor, signs, storefronts and doors, store interiors,
## props, fountains, the plaza, stage and courts, the car park and cars, escalators, the elevator,
## the roof, the nav links and the sky outside. Static funcs keep the JS names and parameter order.
## F is a Frame (or a FloorBuilder where the JS passes one); W and M are the World dictionaries.

const DOOR_H := 4.3

# ---------------------------------------------------------------------------------- helpers
static func _rnd(rng, n: int) -> int: return int(floor(rng.next() * n))

## new THREE.Mesh(g, mat) at (x, y, z)
static func _mesh(g: Geo, mat: Material, x: float, y: float, z: float) -> MeshInstance3D:
	var m := Geo.mesh_node(g, mat)
	m.position = Vector3(x, y, z)
	return m

## F.add(mesh) for a plain static mesh with at most one rotation axis (or any rotation on a
## Frame, which re-reads the angles in YXZ order exactly like FloorBuilder.geo): merged straight
## into the batches without creating a node. Same result as building the mesh and adding it.
static func _put(F, g: Geo, mat: Material, x: float, y: float, z: float, rx: float = 0.0, ry: float = 0.0, rz: float = 0.0, cast: bool = false, is_ceil: bool = false) -> void:
	var axes := int(rx != 0.0) + int(ry != 0.0) + int(rz != 0.0)
	if F is Frame or axes <= 1:
		F.geo(g, mat, x, y, z, {"rx": rx, "ry": ry, "rz": rz, "cast": cast, "ceil": is_ceil})
	else:
		var m := _mesh(g, mat, x, y, z)
		m.rotation = Vector3(rx, ry, rz)
		if cast: Geo.set_cast(m)
		F.add(m, is_ceil)

# ---------------------------------------------------------------------------------- decor
static func decor(ctx: Dictionary, F, x: float, z: float, k: int) -> void:
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var kind: String = ctx.style.decor
	if kind == "market": # fruit & flower stalls with awnings
		F.box(x, 0.5, z, 4, 1.0, 2.2, M.wood, {"opaque": "low"})
		for i in 18:
			var fruit: String = FRUIT[_rnd(rng, M.fruit.size()) % FRUIT.size()]
			for j in 3:   # a little heap of each
				Models.put(F, fruit, x - 1.7 + (i % 6) * 0.68 + (j - 1) * 0.12, 1.0, z - 0.6 + floori(i / 6.0) * 0.6 + (0.06 if j == 1 else -0.04), j * 2.1, {"s": 0.75, "cast": false})
		for dx in [-1.9, 1.9]: F.box(x + dx, 1.4, z, 0.08, 2.8, 0.08, M.steel, {"collide": false})
		F.box(x, 2.85, z, 4.4, 0.12, 2.8, M.play[k % M.play.size()], {"collide": false})
	elif kind == "fashion": # mannequins on a round podium
		_put(F, Geo.cylinder(2, 2, 0.3, 24), M.marble, x, 0.15, z)
		F.collider(x - 2, x + 2, z - 2, z + 2, 0.3, "low")
		for i in 3:
			var a := i * 2.1 + k
			var mx := x + cos(a) * 1.1
			var mz := z + sin(a) * 1.1
			# two figures and a tailor's dummy, all looking out from the podium
			mannequin(F, mx, mz, 0.3, atan2(cos(a), sin(a)), rng.next(), "dressform" if i == 2 else "figure")
		F.collider(x - 1.4, x + 1.4, z - 1.4, z + 1.4, 2.2, true)
	elif kind == "tech": # video totems
		F.box(x, 2.0, z, 1.2, 4.0, 1.2, M.frame)
		for e in [[0, 0.61, 0], [0, -0.61, PI], [0.61, 0, PI / 2], [-0.61, 0, -PI / 2]]:
			_put(F, Geo.plane(1.0, 2.4), M.screen, x + e[0], 2.4, z + e[1], 0, e[2])
		F.box(x, 0.06, z, 3.2, 0.04, 3.2, World.neonMat(0x3fd8ff), {"collide": false, "cast": false})
	elif kind == "home": # furniture vignette: rug, sofa, lamp
		F.box(x, 0.01, z, 5, 0.02, 3.4, M.rug[k % M.rug.size()], {"collide": false, "cast": false})
		sofa(F, x, z - 1.0, M, rng, 0); sofa(F, x, z + 1.2, M, rng, PI)
		F.box(x + 2.1, 0.8, z, 0.08, 1.6, 0.08, M.brass, {"collide": false})
		_put(F, Geo.cylinder(0.22, 0.32, 0.4, 12), World.glowMat(0xffd8a0, false), x + 2.1, 1.7, z)
	elif kind == "wellness": # reflecting pool with plants
		F.box(x, 0.25, z, 6, 0.5, 2.6, M.stone, {"opaque": "low"})
		F.box(x, 0.51, z, 5.6, 0.02, 2.2, M.water, {"collide": false, "cast": false})
		for dx in [-3.6, 3.6]: planterTree(F, x + dx, z, M, rng)
	elif kind == "sports": # bikes, a hoop and a punch bag
		for i in 3:
			for dz in [-0.45, 0.45]:
				_put(F, Geo.torus(0.33, 0.04, 6, 16), M.tyre, x - 1.5 + i * 1.5, 0.37, z + dz, 0, PI / 2)
			F.box(x - 1.5 + i * 1.5, 0.6, z, 0.06, 0.06, 0.9, M.play[i], {"collide": false})
		F.collider(x - 2.2, x + 2.2, z - 0.8, z + 0.8, 1.0, "low")
		F.box(x + 3.4, 1.7, z, 0.12, 3.4, 0.12, M.steel)
		F.box(x + 3.4, 3.2, z + 0.5, 0.05, 1.0, 1.4, M.glass, {"collide": false})
		_put(F, Geo.torus(0.24, 0.02, 6, 16), Mat.std({"color": 0xff6a2a}), x + 3.4, 2.95, z + 0.9, PI / 2)
	else: # food: a food truck with an awning and a neon
		F.box(x, 1.4, z, 5.5, 2.4, 2.4, M.play[k % M.play.size()])
		var p = F.pt(x, z + 2.8)
		ctx.W.foodSpots.append({"f": ctx.f, "x": p.x, "z": p.z, "name": "food truck", "left": 1})
		F.box(x, 2.9, z, 5.6, 0.25, 2.5, M.frame, {"collide": false})
		F.box(x, 1.6, z + 1.22, 3, 0.9, 0.04, M.carGlass, {"collide": false})
		F.box(x, 2.35, z + 1.6, 3.4, 0.08, 0.9, M.play[(k + 2) % M.play.size()], {"collide": false})
		for dx in [-1.9, 1.9]: _put(F, Geo.cylinder(0.4, 0.4, 0.3, 12), M.tyre, x + dx, 0.4, z + 1.2, PI / 2)

## Outdoor & torch shop: shelves of flashlights and a lit display case you can see from the corridor.
static func torchShop(W: Dictionary, F, f: int, x0: float, s: float, M: Dictionary, name: String) -> void:
	var SC: float = World.SC
	var cx := x0 + 6
	var Z := func(d: float) -> float: return s * (SC + d)
	F.box(cx, 0.55, Z.call(2.2), 4.2, 1.1, 1.1, M.glass, {"opaque": false})
	F.box(cx, 0.5, Z.call(2.2), 4.0, 1.0, 1.0, M.frame, {"collide": false})
	# the display: one tidy row of flashlights along the back of the case, all pointing out at you
	# (the ones you can take lie on a table by the side wall, see below)
	for i in 7:
		var tx := cx - 1.5 + i * 0.5
		var d0 := 2.55   # depth of the body's centre; the head is towards the front (smaller depth)
		_put(F, Geo.cylinder(0.03, 0.03, 0.26, 10), M.frame, tx, 1.135, Z.call(d0), s * PI / 2, 0, 0)
		_put(F, Geo.cylinder(0.03, 0.055, 0.07, 12), M.frame, tx, 1.135, Z.call(d0 - 0.165), s * PI / 2, 0, 0)
		_put(F, Geo.cylinder(0.058, 0.058, 0.045, 12), M.metal, tx, 1.135, Z.call(d0 - 0.22), s * PI / 2, 0, 0)
		_put(F, Geo.circle(0.055, 12), M.torch, tx, 1.135, Z.call(d0 - 0.245), 0, PI if s > 0 else 0.0)
	var p = F.pt(cx, Z.call(2.2))
	var q = F.pt(cx, Z.call(1.0))
	W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + 1.6, "z": p.z, "color": Mat.col(0xfff0c0), "intensity": 10, "distance": 9, "on": true})
	outdoorGear(F, x0, s, M)
	var bp = F.pt(x0 + 6.47, Z.call(6.0))   # a spare battery on the middle shelf, aisle side
	# two cloth-covered tables by the side walls, either side of the case, long side along the wall:
	# the flashlights you can take lie on the left one, the night-vision goggles on the right one
	# (main.gd _placePickups)
	var tables := []
	for tx in [x0 + 0.72, x0 + 11.28]:
		var td: float = Z.call(2.3)
		Models.put(F, "furniture/tableCloth", tx, 0, td, PI / 2)
		F.collider(tx - 0.45, tx + 0.45, td - 0.85, td + 0.85, 0.65, "low")
		var tp = F.pt(tx, td)
		tables.append({"x": tp.x, "y": 0.75, "z": tp.z})
	W.torchShops.append({"f": f, "name": name, "x": p.x, "z": p.z, "door": q, "battery": {"x": bp.x, "y": 1.2, "z": bp.z},
			"torchTable": tables[0], "nvgTable": tables[1]})

static var _gear: Dictionary = {}
## The rest of an outdoor shop's stock, round the shelves furnish() put up (three 6.5 m shelf units
## at x0 + 2.6 / 6 / 9.4, 4.25..10.75 m deep; the counter at the back): a pitched dome tent with
## camp chairs by it, a kayak on the side wall, sleeping-bag rolls, rucksacks and lanterns on the
## shelf tops, rope coils and water bottles, gas canisters by the counter.
static func outdoorGear(F, x0: float, s: float, M: Dictionary) -> void:
	if _gear.is_empty():
		var cols := {"tent": 0x3f7a3a, "tent2": 0xd8762a, "bagA": 0x2a5a9a, "bagB": 0xb83a2a, "bagC": 0x4a6a2a, "pack": 0x5a4a3a,
				"pack2": 0x2a3a5a, "kayak": 0xe8a020, "rope": 0xd8c070, "bottle": 0x5ab0d8, "gas": 0x2a6ad8, "chair": 0x2a4a2a}
		for k in cols: _gear[k] = Mat.std({"color": cols[k], "roughness": 0.4 if k == "kayak" else 0.8})
	var G := _gear
	var Z := func(d: float) -> float: return s * (World.SC + d)
	# a dome tent pitched in the free strip behind the shelves, flysheet and a darker door flap
	var tz: float = Z.call(12.2)
	_put(F, Geo.sphere(1.25, 16, 8, 0, TAU, 0, PI / 2), G.tent, x0 + 2.4, 0.0, tz, 0, 0, 0, true)
	_put(F, Geo.box(0.9, 0.9, 0.03), G.tent2, x0 + 2.4, 0.45, tz - s * 1.2)
	F.collider(x0 + 1.15, x0 + 3.65, minf(tz - 1.25, tz + 1.25), maxf(tz - 1.25, tz + 1.25), 1.25, "low")
	for k in 2:   # folding camp chairs beside it
		var chx := x0 + 4.6 + k * 0.9
		F.box(chx, 0.45, tz, 0.55, 0.06, 0.5, G.chair, {"collide": false})
		F.box(chx, 0.75, tz + s * 0.25, 0.55, 0.6, 0.05, G.chair, {"collide": false})
		for lx in [-0.25, 0.25]: F.box(chx + lx, 0.22, tz, 0.03, 0.45, 0.45, M.steel, {"collide": false, "cast": false})
	# a kayak on brackets along the side wall, over the shelves' end
	F.box(x0 + 0.35, 2.3, Z.call(7.5), 0.1, 0.06, 0.06, M.steel, {"collide": false, "cast": false})
	_put(F, Geo.capsule(0.3, 3.6, 4, 10), G.kayak, x0 + 0.5, 2.55, Z.call(7.5), PI / 2, 0, 0, false)
	# shelf tops, one kind of stock each, set out in even rows the length of the unit (4.6..10.4 m deep):
	# sleeping-bag rolls packed side by side on the first, colours in turn
	for i in 13:
		_put(F, Geo.cylinder(0.2, 0.2, 0.7, 12), [G.bagA, G.bagB, G.bagC][i % 3], x0 + 2.6, 2.1, Z.call(4.75 + i * 0.45), 0, 0, PI / 2)
	# camping lanterns on the middle one: base, glass chimney, cap and wire handle, evenly spaced
	for i in 8:
		var lz: float = Z.call(4.75 + i * 0.8)
		_put(F, Geo.cylinder(0.08, 0.09, 0.05, 12), M.steel, x0 + 6.0, 1.925, lz)
		_put(F, Geo.cylinder(0.065, 0.065, 0.16, 12), M.glass, x0 + 6.0, 2.03, lz)
		_put(F, Geo.cylinder(0.04, 0.085, 0.06, 12), M.steel, x0 + 6.0, 2.14, lz)
		_put(F, Geo.torus(0.055, 0.007, 6, 14), M.steel, x0 + 6.0, 2.2, lz, 0, PI / 2 if s > 0 else -PI / 2, 0)
	# rucksacks standing in a row on the last
	for i in 6:
		_put(F, Geo.box(0.42, 0.55, 0.28), [G.pack, G.pack2][i % 2], x0 + 9.4, 2.18, Z.call(5.0 + i * 1.05))
	# a rope coil hung on each front shelf end; below it a crate of water bottles in two neat rows
	for rx in [x0 + 2.6, x0 + 9.4]:
		_put(F, Geo.torus(0.18, 0.04, 8, 16), G.rope, rx, 1.3, Z.call(4.18), PI / 2)
		F.box(rx, 0.15, Z.call(3.95), 0.62, 0.3, 0.36, M.frame, {"collide": false})
		for b in 6: _put(F, Geo.cylinder(0.04, 0.04, 0.24, 8), G.bottle, rx - 0.2 + (b % 3) * 0.2, 0.42, Z.call(3.87 + (b / 3) * 0.16))
	# gas canisters by the counter, a tidy pyramid: three, two on them, one on top
	for row in [3, 2, 1]:
		for k in row:
			var gl: float = 3 - row
			_put(F, Geo.cylinder(0.1, 0.1, 0.2, 10), G.gas, x0 + 9.6 + (k + gl * 0.5) * 0.22, 0.1 + gl * 0.2, Z.call(13.2))

static func railing(B, r: Dictionary, M: Dictionary, skip = null) -> void:
	var h := 1.05
	var sides := [
		["minZ", (r.minX + r.maxX) / 2, r.minZ, r.maxX - r.minX, 0.06],
		["maxZ", (r.minX + r.maxX) / 2, r.maxZ, r.maxX - r.minX, 0.06],
		["minX", r.minX, (r.minZ + r.maxZ) / 2, 0.06, r.maxZ - r.minZ],
		["maxX", r.maxX, (r.minZ + r.maxZ) / 2, 0.06, r.maxZ - r.minZ],
	]
	for sd in sides:
		if sd[0] == skip: continue
		var x: float = sd[1]; var z: float = sd[2]; var w: float = sd[3]; var d: float = sd[4]
		B.box(x, h / 2, z, w, h, d, M.railGlass, {"collide": false, "cast": false})
		B.box(x, h, z, maxf(w, 0.08), 0.07, maxf(d, 0.08), M.brass, {"collide": false})

# ---- signs ------------------------------------------------------------------------------------
static func signGeo() -> Geo: return Geo.plane(6.4, 0.9)

## A storefront sign: a neon sign when color != null (returns its material), else a plain sign
## from the shared atlas (returns null). icon: null = let neonSign pick (JS undefined).
static func sign(W: Dictionary, F, f: int, rng, cx: float, s: float, text: String, color, atlas, atlasMat, icon = null):
	var SC: float = World.SC
	var ry := 0.0 if s < 0 else PI
	var y := (C.STORE_CEIL + C.CEIL) / 2
	if color != null:
		var o := {"lazy": true}
		if icon != null: o.icon = icon
		var ns: Dictionary = World.neonSign(rng, f, text, color, o)
		var fl: bool = rng.next() < 0.25
		World.neonFlick(ns, fl)
		var mesh: MeshInstance3D = ns.mesh
		mesh.position = Vector3(cx, y, s * (SC - 0.17)); mesh.rotation.y = ry
		F.add(mesh, true)
		W.neonMats.append({"mat": ns.mat, "f": f, "flicker": fl})
		# a steady sign is on a shared atlas page (48 signs): the store light's flicker must not dim it
		return ns.mat if fl else null
	var uv: Dictionary = atlas.add(text)
	var g := signGeo().duplicate_geo()
	for i in g.uvs.size():
		var a := g.uvs[i]
		g.uvs[i] = Vector2(uv.u1 if a.x != 0 else uv.u0, uv.v1 if a.y != 0 else uv.v0)
	F.geo(g, atlasMat, cx, y, s * (SC - 0.17), {"ry": ry, "ceil": true, "cast": false})
	return null

static func plainSign(F, x: float, y: float, z: float, ry: float, text: String, color = null, w: float = 6.4, h: float = 0.9) -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if color != null:
		mat = Mat.basic({"map": Tex.signTexture(text, {"fg": color, "bg": "#0a0a0c", "glow": color}), "toneMapped": false})
	else:
		mat = Mat.std({"map": Tex.signTexture(text, {"fg": "#cfc6b4", "bg": "#18181a"}), "roughness": 0.7})
	mat = World.shared(mat)   # repeated names and corridor signs share one material, so they batch
	var m := _mesh(Geo.plane(w, h), mat, x, y, z)
	m.rotation.y = ry
	F.add(m, true)
	return mat

## neon tubes outlining a lit storefront
static func neonTrim(F, x0: float, s: float, color) -> void:
	var z: float = s * (World.SC - 0.22)
	var mat := World.neonMat(color)
	F.box(x0 + 6, C.STORE_CEIL + 0.04, z, 11.0, 0.05, 0.05, mat, {"collide": false, "cast": false, "ceil": true})
	F.box(x0 + 6, C.CEIL - 0.12, z, 11.0, 0.05, 0.05, mat, {"collide": false, "cast": false, "ceil": true})
	for x in [x0 + 0.55, x0 + 11.45]: F.box(x, C.STORE_CEIL / 2 + 0.2, z, 0.05, C.STORE_CEIL - 0.4, 0.05, mat, {"collide": false, "cast": false})

# ---- storefronts and doors --------------------------------------------------------------------
static func glassFront(W: Dictionary, F, f: int, x0: float, s: float, M: Dictionary, doorOpen: bool) -> void:
	var fz: float = s * World.SC
	var cx := x0 + 6
	F.box(cx, 0.1, fz, 11.1, 0.2, 0.3, M.frame, {"collide": false})
	F.box(cx, (DOOR_H + C.STORE_CEIL) / 2, fz, 11.1, C.STORE_CEIL - DOOR_H, 0.3, M.frame, {"collide": false})
	for gx in [x0 + 2.25, x0 + 9.75]: F.box(gx, DOOR_H / 2, fz, 3.6, DOOR_H - 0.2, 0.05, M.glass, {"opaque": false, "cast": false})
	for fx in [x0 + 4.05, x0 + 7.95]: F.box(fx, DOOR_H / 2, fz, 0.12, DOOR_H, 0.14, M.frame, {"collide": false})
	if doorOpen: F.box(cx, DOOR_H - 0.25, fz, 3.8, 0.5, 0.3, M.shutter, {"collide": false})
	else: addDoor(W, F, f, "glass", cx, s, 3.8)

## Closed store doors: instanced per floor (see buildDoors) so they can be smashed or forced.
static func addDoor(W: Dictionary, F, f: int, type: String, cx: float, s: float, width: float) -> void:
	var SC: float = World.SC
	var c = F.pt(cx, s * SC)
	var n = F.dir(0, -s)
	var t = F.dir(1, 0)
	var coll: Dictionary = F.collider(cx - width / 2, cx + width / 2, s * SC - 0.15, s * SC + 0.15, DOOR_H, false if type == "glass" else true)
	var d := {"type": type, "f": f, "x": c.x, "z": c.z, "n": n, "t": t, "s": s, "width": width, "collider": coll,
		"broken": false, "lift": 0.0, "hidden": false, "yaw": Frame.RY[F.rot]}
	F.B.doorSpecs.append(d); W.doors.append(d)

## One MultiMeshInstance3D per floor and door type (the JS InstancedMesh). Each door dictionary
## gets inst (the MultiMeshInstance3D) and idx (its instance index); applyDoor(d) re-poses it.
static func buildDoors(W: Dictionary, B: FloorBuilder, M: Dictionary) -> void:
	for type in ["glass", "shutter"]:
		var list := B.doorSpecs.filter(func(d): return d.type == type)
		if list.is_empty(): continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Geo.box(1, 1, 1).mesh()
		mm.instance_count = list.size()
		var inst := MultiMeshInstance3D.new()
		inst.name = "Doors_" + type
		inst.multimesh = mm
		inst.material_override = M.doorGlass if type == "glass" else M.shutter
		Geo.set_cast(inst, type != "glass")
		for i in list.size():
			var d: Dictionary = list[i]
			d.inst = inst; d.idx = i
			applyDoor(d)
		B.group.add_child(inst)

static func applyDoor(d: Dictionary) -> void:
	var glass: bool = d.type == "glass"
	var h := DOOR_H - 0.3 if glass else DOOR_H
	var p := Vector3(d.x, d.f * C.H + h / 2 + (0.1 if glass else 0.0) + d.lift, d.z)
	var sc := Vector3(0.0001 if d.hidden else (d.width - 0.1 if glass else d.width), 0.0001 if d.hidden else h, 0.04 if glass else 0.12)
	var b := Basis(Vector3.UP, d.yaw) * Basis.from_scale(sc)
	(d.inst as MultiMeshInstance3D).multimesh.set_instance_transform(d.idx, Transform3D(b, p))

## A door you can shut and lock from the inside (restrooms, staff storerooms): a hinged leaf in the
## doorway centred at local (cx, z), width wide; the room lies toward local +z if inZ > 0, else -z.
## It starts open (its collider off). main.gd locks and unlocks it (toggleLockDoor) and swings it.
static func lockDoor(W: Dictionary, F, f: int, cx: float, z: float, width: float, inZ: float, mat: Material) -> void:
	var col: Dictionary = F.collider(cx - width / 2, cx + width / 2, z - 0.15, z + 0.15, 2.4, true)
	col.off = true; col.door = true
	var hinge := Node3D.new(); hinge.name = "LockDoor"
	hinge.position = Vector3(cx - width / 2 + 0.03, 0, z)
	var leaf := Geo.mesh_node(Geo.box(width - 0.08, 2.34, 0.06), mat)
	leaf.position = Vector3((width - 0.06) / 2, 1.19, 0)
	hinge.add_child(leaf)
	var knob := Geo.mesh_node(Geo.box(0.12, 0.05, 0.16), World.shared(Mat.std({"color": 0xb8b8b0, "metalness": 0.8, "roughness": 0.3})))
	knob.position = Vector3(width - 0.22, 1.05, 0); hinge.add_child(knob)
	F.add(hinge)
	var closed: float = hinge.rotation.y
	# it swings into the room: the leaf turns from +x toward the room side
	var open: float = closed - signf(inZ) * 1.45
	hinge.rotation.y = open
	W.lockDoors.append({"f": f, "x": F.pt(cx, z).x, "z": F.pt(cx, z).z, "n": F.dir(0, -signf(inZ)), "t": F.dir(1, 0),
		"width": width, "col": col, "hinge": hinge, "closedYaw": closed, "openYaw": open, "locked": false, "k": 0.0, "shake": 0.0})

static func wallFront(F, x0: float, s: float, M: Dictionary, doorW: float = 2.2) -> void:
	var fz: float = s * World.SC
	var cx := x0 + 6
	var half := doorW / 2
	var lw := cx - half - (x0 + 0.45)
	F.box(x0 + 0.45 + lw / 2, C.STORE_CEIL / 2, fz, lw, C.STORE_CEIL, 0.3, M.concrete)
	F.box(cx + half + lw / 2, C.STORE_CEIL / 2, fz, lw, C.STORE_CEIL, 0.3, M.concrete)
	F.box(cx, (2.4 + C.STORE_CEIL) / 2, fz, doorW, C.STORE_CEIL - 2.4, 0.3, M.concrete, {"collide": false})
	F.box(cx, (C.STORE_CEIL + C.CEIL) / 2, fz, 11.1, C.CEIL - C.STORE_CEIL, 0.3, M.wallDark, {"collide": false, "ceil": true})

static func storeLight(W: Dictionary, F, f: int, cx: float, s: float, color, flicker, signMat) -> void:
	var SC: float = World.SC
	var p = F.pt(cx, s * (SC + 6))
	W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + C.STORE_CEIL - 0.7, "z": p.z, "color": Mat.col(color), "intensity": 16, "distance": 15, "flicker": flicker, "on": true, "signMat": signMat})
	F.box(cx, C.STORE_CEIL - 0.06, s * (SC + 6), 3, 0.06, 0.5, World.litMat(color), {"collide": false, "ceil": true, "cast": false})
	var a = F.pt(cx, s * (SC + 5))
	var b = F.pt(cx, s * (SC - 1.5))
	W.litZones.append({"f": f, "x": a.x, "z": a.z, "r": 6.5})
	W.litZones.append({"f": f, "x": b.x, "z": b.z, "r": 3.2})

static func furnish(W: Dictionary, F, f: int, x0: float, s: float, style: String, M: Dictionary, rng, open: bool, name: String = "") -> void:
	var SC: float = World.SC
	var SD: float = World.SD
	var cx := x0 + 6
	var Z := func(d: float) -> float: return s * (SC + d)
	var zr := func(a: float, b: float) -> Array:
		var za: float = Z.call(a); var zb: float = Z.call(b)
		return [minf(za, zb), maxf(za, zb)]
	var fr: Array = zr.call(0.15, SD - 0.15)
	F.floorPlane({"minX": x0 + 0.15, "maxX": x0 + 11.85, "minZ": fr[0], "maxZ": fr[1]}, M.storeFloor[_rnd(rng, 3)], 0.01)
	var pm := func() -> Material: return M.products[_rnd(rng, M.products.size())]
	var spots: Array = []
	if style == "start":
		for rx in [x0 + 2.2, x0 + 9.8]:
			var ab: Array = zr.call(4, 10)
			F.collider(rx - 0.35, rx + 0.35, ab[0], ab[1], 1.6, true)
			F.box(rx, 1.55, Z.call(7), 0.05, 0.05, 6, M.steel, {"collide": false})
			for e in [4, 10]: F.box(rx, 0.78, Z.call(e), 0.05, 1.56, 0.05, M.steel, {"collide": false})
			for k in 8: F.box(rx, 1.02, Z.call(4.4 + k * 0.7), 0.5, 0.95, 0.1, pm.call(), {"collide": false})
		var lp = F.pt(cx, Z.call(1.2))
		W.lightSources.append({"f": f, "x": lp.x, "y": f * C.H + 3.6, "z": lp.z, "color": Mat.col(0x6aff9a), "intensity": 5, "distance": 9, "on": true})
		_put(F, Geo.plane(1.0, 0.38), M.exit, cx, 3.6, Z.call(0.25), 0, PI if s < 0 else 0.0)
		spots.append({"x": x0 + 4.2, "z": Z.call(8)}); spots.append({"x": x0 + 7.8, "z": Z.call(6)})
	elif style == "racks":
		for rx in [x0 + 2.4, x0 + 6, x0 + 9.6]:
			var ab: Array = zr.call(4, 10.5)
			F.collider(rx - 0.35, rx + 0.35, ab[0], ab[1], 1.6, true)
			F.box(rx, 1.55, Z.call(7.25), 0.05, 0.05, 6.7, M.steel, {"collide": false})
			for e in [4, 10.5]: F.box(rx, 0.78, Z.call(e), 0.05, 1.56, 0.05, M.steel, {"collide": false})
			for k in 9: F.box(rx, 1.02, Z.call(4.4 + k * 0.7), 0.5, 0.95, 0.1, pm.call(), {"collide": false})
		F.box(cx, 0.4, Z.call(2.3), 2.4, 0.8, 1.2, M.wood, {"opaque": "low"})
		spots.append({"x": x0 + 4.2, "z": Z.call(8)}); spots.append({"x": x0 + 7.8, "z": Z.call(6)})
	elif style == "tables":
		for tx in [x0 + 3, x0 + 6, x0 + 9]:
			for td in [4.5, 8.5]:
				Models.put(F, "furniture/tableRound", tx, 0, Z.call(td), 0.0, {"w": 1.2})
				for cxo in [-0.85, 0.85]: Models.put(F, "furniture/chairCushion", tx + cxo, 0, Z.call(td), -PI / 2 if cxo < 0 else PI / 2, {"h": 0.92})
				var ab: Array = zr.call(td - 0.6, td + 0.6)
				F.collider(tx - 1.05, tx + 1.05, ab[0], ab[1], 0.8, "low")
		spots.append({"x": x0 + 4.5, "z": Z.call(6.5)}); spots.append({"x": x0 + 7.5, "z": Z.call(10.6)})
	else:
		for rx in [x0 + 2.6, x0 + 6, x0 + 9.4]:
			F.box(rx, 0.95, Z.call(7.5), 0.9, 1.9, 6.5, M.shelf)
			for lv in [0.45, 1.0, 1.55]:
				for sd in [-1, 1]:
					F.box(rx + sd * 0.47, lv + 0.17, Z.call(7.5), 0.05, 0.3, 6.2, pm.call(), {"collide": false, "cast": false})
		spots.append({"x": x0 + 4.3, "z": Z.call(8)}); spots.append({"x": x0 + 7.7, "z": Z.call(5.5)})
	var counter: Dictionary
	if style == "start":
		for px in [cx - 3.2, cx - 1.1, cx + 1.1, cx + 3.2]: F.box(px, 1.1, Z.call(SD - 1.25), 0.08, 2.2, 2.5, M.wood)
		for bx in [cx - 2.15, cx + 2.15]: F.box(bx, 1.2, Z.call(SD - 2.45), 1.95, 2.0, 0.03, M.fabric, {"collide": false})
		F.box(cx - 1.0, 2.25, Z.call(SD - 2.45), 0.25, 0.04, 0.04, M.steel, {"collide": false})
		F.box(cx - 0.95, 1.2, Z.call(SD - 2.4), 0.18, 2.0, 0.06, M.fabric, {"collide": false})
		F.box(x0 + 1.5, 0.55, Z.call(SD - 0.7), 1.8, 1.1, 0.9, M.counter, {"opaque": "low"})
		counter = {"lx": x0 + 1.5, "lz": Z.call(SD - 0.7)}
	else:
		F.box(cx, 0.55, Z.call(SD - 0.7), 6, 1.1, 0.9, M.counter, {"opaque": "low"})
		counter = {"lx": cx + (rng.next() - 0.5) * 3, "lz": Z.call(SD - 0.7)}
	# a till on the counter, facing the shop floor
	Models.put(F, "furniture/computerScreen", counter.lx, 1.1, counter.lz + s * 0.1, 0.0 if s > 0 else PI, {"w": 0.55, "cast": false})
	var cp = F.pt(counter.lx, counter.lz)
	var store := {"f": f, "cx": cx, "s": s, "counter": {"x": cp.x, "y": 1.12, "z": cp.z}, "spots": spots.map(func(p): return F.pt(p.x, p.z)), "start": style == "start", "name": name}
	if open:
		W.openStores.append(store)
		F.wander(cx, Z.call(6)); F.wander(x0 + 4.3, Z.call(11.5))
	else: W.closedStores.append(store)

static func buildService(W: Dictionary, F, B: FloorBuilder, f: int, x0: float, s: float, M: Dictionary, atlas, atlasMat, rng) -> void:
	var SC: float = World.SC
	var SD: float = World.SD
	var cx := x0 + 6
	var Z := func(d: float) -> float: return s * (SC + d)
	wallFront(F, x0, s, M, 2.2)
	WP.sign(W, F, f, rng, cx, s, "SERVICE · STAFF ONLY", null, atlas, atlasMat)
	F.floorPlane({"minX": x0 + 0.15, "maxX": x0 + 11.85, "minZ": minf(Z.call(0), Z.call(SD)), "maxZ": maxf(Z.call(0), Z.call(SD))}, M.concrete, 0.01, 3)
	# ladder through the floors (world coordinates)
	var L: Dictionary = C.LADDER
	var r: Dictionary = L.rect
	var lz: float = r.minZ + 0.2
	for dx in [-0.28, 0.28]: B.box(L.x + dx, C.H / 2, lz, 0.06, C.H, 0.06, M.steel, {"collide": false})
	var y := 0.3
	while y < C.H:
		B.box(L.x, y, lz, 0.56, 0.04, 0.04, M.steel, {"collide": false}); y += 0.32
	y = 1.4
	while y < C.H:
		B.box(L.x, y, r.maxZ - 0.05, 0.9, 0.05, 0.05, M.bars, {"collide": false}); y += 1.2
	B.collider(r.minX, r.maxX, r.minZ, r.maxZ, C.H, false)
	B.box(L.x, 0.05, r.maxZ + 0.6, 1.2, 0.02, 1.0, World.litMat(0xb8a028), {"collide": false, "cast": false})
	# clutter (kept away from the ladder end of the room)
	F.box(x0 + 1.4, 1.0, Z.call(2.5), 1.2, 2.0, 4.0, M.metal)
	F.box(x0 + 3.5, 0.5, Z.call(9), 1.2, 1.0, 1.2, M.wood)
	F.box(x0 + 3.6, 1.3, Z.call(9.2), 0.9, 0.6, 0.9, M.wood)
	F.box(x0 + 5.5, 0.9, Z.call(4), 2.4, 1.8, 2.6, M.hvac)
	F.box(cx, C.STORE_CEIL - 0.1, Z.call(7), 0.3, 0.12, 0.3, M.redLamp, {"collide": false, "ceil": true})
	var lp = F.pt(cx, Z.call(7))
	W.lightSources.append({"f": f, "x": lp.x, "y": f * C.H + C.STORE_CEIL - 0.5, "z": lp.z, "color": Mat.col(0xff2a1a), "intensity": 6, "distance": 11, "on": true, "flicker": true})
	F.wander(cx - 2, Z.call(7))

static func buildOps(W: Dictionary, F, f: int, x0: float, s: float, M: Dictionary, rng) -> void:
	var SC: float = World.SC
	var SD: float = World.SD
	var cx := x0 + 6
	var Z := func(d: float) -> float: return s * (SC + d)
	wallFront(F, x0, s, M, 2.2)
	var ry := 0.0 if s < 0 else PI
	plainSign(F, cx, (C.STORE_CEIL + C.CEIL) / 2, s * (SC - 0.17), ry, "OPERATIONS · SECURITY", "#4aa8ff")
	F.floorPlane({"minX": x0 + 0.15, "maxX": x0 + 11.85, "minZ": minf(Z.call(0), Z.call(SD)), "maxZ": maxf(Z.call(0), Z.call(SD))}, M.storeFloor[1], 0.01)
	F.box(cx, 0.4, Z.call(SD - 1.4), 8, 0.8, 1.2, M.kiosk, {"opaque": "low"})
	for k in 4: F.box(cx - 3 + k * 2, 1.45, Z.call(SD - 0.8), 1.7, 1.0, 0.08, M.screen, {"collide": false})
	for k in 3: F.box(cx - 2 + k * 2, 2.6, Z.call(SD - 0.4), 1.7, 1.0, 0.08, M.screen, {"collide": false})
	F.box(x0 + 10.6, 1.1, Z.call(6), 1.0, 2.2, 3.0, M.metal)
	F.box(x0 + 5, 0.4, Z.call(5), 2.4, 0.8, 1.0, M.wood, {"opaque": "low"})
	# breaker box on the side wall
	var bx := x0 + 0.4
	F.box(bx, 1.5, Z.call(5), 0.3, 1.4, 1.1, M.metal)
	for k in 3:
		var mat := Mat.basic({"color": 0xff2a1a})
		_put(F, Geo.box(0.04, 0.14, 0.14), mat, bx + 0.17, 1.75, Z.call(5) - 0.3 + k * 0.3)
		W.breakerLamps.append(mat)
	var lp = F.pt(cx, Z.call(11))
	var lz = F.pt(cx, Z.call(11.5))
	W.lightSources.append({"f": f, "x": lp.x, "y": f * C.H + 2, "z": lp.z, "color": Mat.col(0x4aa8ff), "intensity": 5, "distance": 9, "on": true})
	W.litZones.append({"f": f, "x": lz.x, "z": lz.z, "r": 2.5})
	F.wander(cx, Z.call(6))

# ---- props -------------------------------------------------------------------------------------
## Indoors: a Kenney lounge sofa facing the middle of the corridor (z = 0, or x = 0 when not
## along). Outdoors (city, park): the wooden bench built in code.
static func bench(F, x: float, z: float, M: Dictionary, along: bool = true, outdoor: bool = false) -> void:
	var w := 2.6 if along else 0.7
	var d := 0.7 if along else 2.6
	if outdoor:
		F.box(x, 0.45, z, w, 0.1, d, M.wood, {"collide": false})
		F.box(x, 0.2, z, 2.2 if along else 0.5, 0.4, 0.5 if along else 2.2, M.steel, {"collide": false})
	else:
		var ry := (0.0 if z <= 0 else PI) if along else (PI / 2 if x <= 0 else -PI / 2)
		var tint: int = SOFA_TINTS[absi(int(x * 7 + z * 13)) % SOFA_TINTS.size()]
		Models.put(F, "furniture/loungeSofa", x, 0, z, ry, {"w": 2.4, "tint": {"carpet": tint}})
	F.collider(x - w / 2, x + w / 2, z - d / 2, z + d / 2, 0.5, "low")

## Kenney models used by the props below
const SOFA_TINTS := [0x5a2a30, 0x2f4a5a, 0x4a4a2a, 0x3a2a4a]   # M.sofa's colours
const FRUIT := ["food/apple", "food/orange", "food/pear", "food/lemon", "food/tomato", "food/pineapple", "food/cabbage", "food/carrot", "food/banana"]
const CARS := ["cars/sedan", "cars/sedan-sports", "cars/suv", "cars/suv-luxury", "cars/hatchback-sports", "cars/van", "cars/taxi", "cars/sedan", "cars/suv", "cars/hatchback-sports"]
## Shop mannequins (assets/models/mannequins): figures in an off-white finish, their clothes tinted
## per figure from MANNEQUIN_OUTFITS ([top, bottom]). Instanced, so a store full of them is cheap.
const MANNEQUINS := ["mannequins/man_a", "mannequins/woman_a", "mannequins/man_b", "mannequins/woman_b", "mannequins/man_c", "mannequins/woman_c"]
const MANNEQUIN_OUTFITS := [[0x8a2f2f, 0x1c1e24], [0x2f5f8a, 0x2a2622], [0xdedede, 0x25324a], [0x222222, 0x6a6258],
	[0x3a8a55, 0x1c1e24], [0xb3a23a, 0x25324a], [0x7a4a8a, 0x222222], [0xcc7a33, 0x2a2622]]
## Every mannequin placed: {f, x, z, ry, kind} in world coordinates (tests and screenshots use it).
static var mannequinSpots: Array = []

## A mannequin standing on y at (x, z) of F, facing ry (0 = the frame's +z). r is one random
## number in [0, 1): it picks the figure, the outfit and a little turn, so a caller draws one
## number per mannequin, as the old capsule-and-ball ones did.
static func mannequin(F, x: float, z: float, y: float, ry: float, r: float, kind: String = "figure") -> void:
	var n := int(r * 4096)
	var name: String = "mannequins/dressform" if kind == "dressform" else MANNEQUINS[n % MANNEQUINS.size()]
	var fit: Array = MANNEQUIN_OUTFITS[(n / 7) % MANNEQUIN_OUTFITS.size()]
	var turn := ry + (float((n / 64) % 9) - 4.0) * 0.09
	var tint := {"Top": fit[0]} if kind == "dressform" else {"Top": fit[0], "Bottom": fit[1]}
	Models.putInstanced(F, name, x, y, z, turn, {"tint": tint})
	var B: FloorBuilder = F.B if F is Frame else F
	var p: Dictionary = F.pt(x, z) if F is Frame else {"x": x, "z": z}
	mannequinSpots.append({"f": B.f, "x": p.x, "z": p.z, "ry": turn + (Frame.RY[F.rot] if F is Frame else 0.0), "kind": kind, "y": y})

const TREES := ["nature/tree_default", "nature/tree_oak", "nature/tree_detailed", "nature/tree_fat"]

static func planterTree(F, x: float, z: float, M: Dictionary, rng, palm: bool = false, dy: float = 0.0) -> void:
	F.box(x, (0.9 + dy) / 2, z, 2.6, 0.9 + dy, 2.6, M.planter, {"opaque": "low"})
	if palm:
		var a := 0.0
		for i in 7: a += rng.next()   # same random draws as the old 7 hand-built leaves
		Models.put(F, "nature/tree_palmDetailedTall" if int(a * 10) % 2 == 0 else "nature/tree_palmTall", x, 0.9 + dy, z, a * 2.0, {"h": 6.6})
	else:
		Models.put(F, "nature/plant_bushDetailed", x, 0.9 + dy, z, x * 0.37 + z, {"w": 2.5, "cast": true})

## A low planter box of greenery (bush, broad leaves or flowers) for corridor edges and the atrium
## ring: lower and smaller than planterTree, so it doesn't block a view; the lion bounds over it.
const BORDER_PLANTS := ["nature/plant_bushLarge", "nature/plant_bushDetailed", "nature/plant_flatTall", "nature/plant_bush"]
static func borderPlanter(F, x: float, z: float, M: Dictionary, k: int) -> void:
	F.box(x, 0.35, z, 1.5, 0.7, 1.5, M.planter, {"opaque": "low"})
	var name: String = BORDER_PLANTS[absi(k) % BORDER_PLANTS.size()]
	Models.put(F, name, x, 0.7, z, x * 0.31 + z * 0.17, {"w": 1.4, "cast": true})
	if absi(k) % 3 == 0:   # and now and then flowers at its foot
		for i in 2: Models.put(F, ["nature/flower_redA", "nature/flower_yellowA", "nature/flower_purpleA"][(absi(k) + i) % 3], x - 0.4 + i * 0.8, 0.7, z + 0.45, i * 1.3, {"w": 0.45, "cast": false})

static func tree(F, x: float, z: float, M: Dictionary, rng) -> void:
	F.box(x, 0.3, z, 3.2, 0.6, 3.2, M.stone, {"opaque": "low"})
	var v := 0.0
	for i in 16: v += rng.next()   # same random draws as the old 4 leaf clumps
	Models.put(F, TREES[int(v * 5) % TREES.size()], x, 0.6, z, v * 3.0, {"h": 5.6 + fmod(v, 1.0) * 1.4})

static func kiosk(F, x: float, z: float, M: Dictionary) -> void:
	F.box(x, 1.2, z, 3.6, 2.4, 2.4, M.kiosk)
	F.box(x, 2.5, z, 4.0, 0.2, 2.8, M.frame, {"collide": false})

static func sofa(F, x: float, z: float, M: Dictionary, rng, ry: float = 0.0) -> void:
	var mat: Material = M.sofa[_rnd(rng, M.sofa.size())]
	var along := absf(sin(ry)) < 0.5
	var w := 2.4 if along else 0.95
	var d := 0.95 if along else 2.4
	F.box(x, 0.25, z, w, 0.5, d, mat, {"opaque": "low", "visible": false})
	Models.put(F, "furniture/loungeSofa", x, 0, z, ry, {"w": 2.4, "tint": {"carpet": (mat as StandardMaterial3D).albedo_color}})

static func cafeTable(F, x: float, z: float, M: Dictionary, rng) -> void:
	Models.put(F, "furniture/tableRound", x, 0, z, 0.0, {"w": 1.1})
	for e in [[0.8, 0], [-0.8, 0], [0, 0.8], [0, -0.8]]:
		if rng.next() < 0.8: Models.put(F, "furniture/chairCushion", x + e[0], 0, z + e[1], atan2(-e[0], -e[1]), {"h": 0.92})
	F.collider(x - 1.0, x + 1.0, z - 1.0, z + 1.0, 0.8, "low")

# ---- fountains ---------------------------------------------------------------------------------
## Fountain: basin, still water, tiered column. Jets and underwater lights start with the power.
## The jets are a point cloud (MeshInstance3D, PRIMITIVE_POINTS) animated on the GPU: each vertex
## holds its seed (phase, ring or spray, angle) and JETS_SHADER moves it; updateFountain only sets
## the time. (The JS moved all 700 points on the CPU every frame, ~0.24 ms per fountain here.)
static func fountain(W: Dictionary, F, f: int, x: float, z: float, r: float, M: Dictionary, rng) -> void:
	_put(F, Geo.cylinder(r + 0.35, r + 0.45, 0.7, 40, 1, true), M.stone, x, 0.35, z)
	_put(F, Geo.cylinder(r, r, 0.7, 40, 1, true), M.stone, x, 0.35, z)
	_put(F, Geo.ring(r, r + 0.45, 40), M.stone, x, 0.71, z, -PI / 2)
	_put(F, Geo.circle(r, 40), M.water, x, 0.55, z, -PI / 2)
	for k in 3:
		var rr := r * (0.42 - k * 0.12)
		var y := 1.2 + k * 1.15
		_put(F, Geo.cylinder(0.22 - k * 0.04, 0.3 - k * 0.05, 1.15, 12), M.stone, x, y - 0.55, z)
		_put(F, Geo.cylinder(rr, rr * 0.55, 0.3, 24), M.stone, x, y + 0.05, z)
		_put(F, Geo.circle(rr * 0.92, 24), M.water, x, y + 0.21, z, -PI / 2)
	var p = F.pt(x, z)
	F.B.collider(p.x - r - 0.45, p.x + r + 0.45, p.z - r - 0.45, p.z + r + 0.45, 0.7, "low")
	# water jets: points sprayed from the top bowl and a ring of arcs (animated in main)
	var N := 700
	var seeds: Array = []
	var verts := PackedVector3Array(); verts.resize(N)
	for i in N:
		var sd := {"ph": rng.next(), "ring": i % 3 != 0, "a": rng.next() * PI * 2}
		seeds.append(sd)
		verts[i] = Vector3(sd.ph, 1.0 if sd.ring else 0.0, sd.a)
	var top := 1.2 + 2 * 1.15 + 0.25
	var jm := ShaderMaterial.new()
	if _jetsShader == null: _jetsShader = Shader.new(); _jetsShader.code = JETS_SHADER
	jm.shader = _jetsShader
	var jc := Mat.col(0x9fd0f0); jc.a = 0.45
	jm.set_shader_parameter("color", jc); jm.set_shader_parameter("size", 0.05)
	jm.set_shader_parameter("center", Vector3(p.x, f * C.H, p.z)); jm.set_shader_parameter("r", r)
	jm.set_shader_parameter("top", top); jm.set_shader_parameter("t", 0.0)
	var jets := _points(verts, PackedColorArray(), jm)
	jets.name = "FountainJets"
	jets.visible = false
	jets.custom_aabb = AABB(Vector3(p.x - r - 2, f * C.H - 1, p.z - r - 2), Vector3(2 * r + 4, 10, 2 * r + 4))
	F.B.group.add_child(jets)
	W.fountains.append({"f": f, "x": p.x, "z": p.z, "r": r, "y": f * C.H, "jets": jets, "seeds": seeds, "top": top, "on": false})
	for a in [0.0, PI * 2 / 3, PI * 4 / 3]:
		W.lightSources.append({"f": f, "x": p.x + cos(a) * r * 0.6, "y": f * C.H + 0.35, "z": p.z + sin(a) * r * 0.6, "color": Mat.col(0x4fb8ff), "intensity": 1.6, "distance": 7, "on": false, "power": true})
	W.litZones.append({"f": f, "x": p.x, "z": p.z, "r": 2})

## One frame of the jets animation: the shader does the work, this sets its clock.
static func updateFountain(ft: Dictionary, T: float) -> void:
	((ft.jets as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("t", T)

## Where jet point i is at time T: the same motion as JETS_SHADER (tests).
static func jetPos(ft: Dictionary, i: int, T: float) -> Vector3:
	var sd: Dictionary = ft.seeds[i]
	var fx: float = ft.x; var fy: float = ft.y; var fz: float = ft.z; var r: float = ft.r; var top: float = ft.top
	var u := fmod(T * 0.55 + sd.ph, 1.0)
	var a: float = sd.a
	if sd.ring: # arcs from the basin rim toward the centre
		var r0 := r * 0.95
		var d := r0 * 0.75 * u
		return Vector3(fx + cos(a) * (r0 - d), fy + 0.6 + 4.2 * u * (1 - u) * 1.6, fz + sin(a) * (r0 - d))
	var t := u * 1.1   # spray up from the top bowl and fall back
	var spread := 0.35 * t
	return Vector3(fx + cos(a) * spread, maxf(fy + top + 5.2 * t - 4.9 * t * t, fy + 0.55), fz + sin(a) * spread)

static var _jetsShader: Shader = null
const JETS_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec4 color : source_color = vec4(1.0);
uniform float size = 0.05;
uniform vec3 center;
uniform float r = 1.0;
uniform float top = 3.75;
uniform float t = 0.0;
void vertex() {
	float u = fract(t * 0.55 + VERTEX.x);
	float a = VERTEX.z;
	vec3 p;
	if (VERTEX.y > 0.5) {   // arcs from the basin rim toward the centre
		float r0 = r * 0.95;
		float d = r0 * 0.75 * u;
		p = vec3(center.x + cos(a) * (r0 - d), center.y + 0.6 + 4.2 * u * (1.0 - u) * 1.6, center.z + sin(a) * (r0 - d));
	} else {                // spray up from the top bowl and fall back
		float tt = u * 1.1;
		float sp = 0.35 * tt;
		p = vec3(center.x + cos(a) * sp, max(center.y + top + 5.2 * tt - 4.9 * tt * tt, center.y + 0.55), center.z + sin(a) * sp);
	}
	VERTEX = p;
	vec4 mv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POINT_SIZE = size * VIEWPORT_SIZE.y * 0.5 / max(-mv.z, 0.001);
}
void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
"""

# ---- points (THREE.Points) ------------------------------------------------------------------------
static var _pointShaders := {}
## A Points material: {color, size, sizeAttenuation = true, opacity = 1, transparent, map,
## vertexColors, blending = "additive", fog = false}. Size follows Three: pixels, or with
## attenuation size * (viewport height / 2) / depth.
static func pointsMat(o: Dictionary) -> ShaderMaterial:
	var add: bool = o.get("blending", "") == "additive"
	var fog: bool = o.get("fog", true)
	var transp: bool = o.get("transparent", false) or o.get("opacity", 1.0) < 1.0 or add
	var key := "%s|%s|%s" % [add, fog, transp]
	if not _pointShaders.has(key):
		var sh := Shader.new()
		var modes := ["unshaded", "cull_disabled", "shadows_disabled"]
		if add: modes.append("blend_add")
		if not fog: modes.append("fog_disabled")
		if transp: modes.append("depth_draw_never")
		sh.code = """shader_type spatial;
render_mode %s;
uniform vec4 color : source_color = vec4(1.0);
uniform float size = 1.0;
uniform bool attenuate = true;
uniform bool use_map = false;
uniform bool use_vcol = false;
uniform sampler2D map : source_color, hint_default_white, filter_linear;
void vertex() {
	vec4 mv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POINT_SIZE = attenuate ? size * VIEWPORT_SIZE.y * 0.5 / max(-mv.z, 0.001) : size;
}
void fragment() {
	vec4 c = color;
	if (use_vcol) c.rgb *= COLOR.rgb;
	if (use_map) c *= texture(map, POINT_COORD);
	ALBEDO = c.rgb;
	%s
}
""" % [", ".join(modes), "ALPHA = c.a;" if transp else ""]
		_pointShaders[key] = sh
	var m := ShaderMaterial.new()
	m.shader = _pointShaders[key]
	var c := Mat.col(o.get("color", Color.WHITE))
	c.a = o.get("opacity", 1.0)
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("size", o.get("size", 1.0))
	m.set_shader_parameter("attenuate", o.get("sizeAttenuation", true))
	m.set_shader_parameter("use_vcol", o.get("vertexColors", false))
	if o.get("map") != null:
		m.set_shader_parameter("use_map", true)
		m.set_shader_parameter("map", o.map)
	return m

static func _points(pos: PackedVector3Array, cols: PackedColorArray, mat: Material) -> MeshInstance3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = pos
	if cols.size() == pos.size(): a[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, a)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## THREE.Sprite: a billboarded unit quad (scaled by the node) that keeps its size.
static func _sprite(mat: StandardMaterial3D, s: float) -> MeshInstance3D:
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	var m := Geo.mesh_node(Geo.plane(1, 1), mat)
	m.scale = Vector3(s, s, s)
	m.set_meta("dynamic", true)
	return m

# ---- Grand Atrium plaza --------------------------------------------------------------------------
static func buildPlaza(W: Dictionary, P, B: FloorBuilder, f: int, M: Dictionary, rng) -> void:
	# ceiling fixtures + power lights
	for e in [[-24, -24], [0, -24], [24, -24], [-24, 0], [24, 0], [-24, 24], [0, 26], [24, 24]]:
		P.box(e[0], C.CEIL - 0.05, e[1], 3, 0.08, 3, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
		W.lightSources.append({"f": f, "x": float(e[0]), "y": f * C.H + C.CEIL - 0.6, "z": float(e[1]), "color": Mat.col(0xfff1dd), "intensity": 34, "distance": 26, "on": false, "power": true})
	# benches around the void, palms in the corners
	for e in [[-10, -15], [10, -15], [-10, 15], [10, 15]]: bench(P, e[0], e[1], M, true)
	for e in [[-21, -6], [-21, 6], [21, -6], [21, 6]]: bench(P, e[0], e[1], M, false)
	for e in [[-31, -31], [31, -31], [-31, 31], [31, 31]]: planterTree(P, e[0], e[1], M, rng, true)
	# greenery round the void (round the stage on the ground floor): its corners, the middle of the
	# long sides and the south edge (the elevator stands at the north edge)
	var pk := 0
	for e in [[-19.8, -13.8], [19.8, -13.8], [-19.8, 13.8], [19.8, 13.8], [-19.8, 0.0], [19.8, 0.0], [-6.0, -13.8], [6.0, -13.8]]:
		borderPlanter(P, e[0], e[1], M, f + pk); pk += 1
	for e in [[-30, 0], [30, 0], [0, -30]]: P.wander(e[0], e[1])
	P.wander(-12, 20); P.wander(12, -20)
	# giant neon on the plaza corner walls (facing in)
	var neons := [
		["HALVORSEN", 0xff3fa4, -35.85, -31, PI / 2, '"Monoton"'], ["GALLERIA", 0x3fd8ff, 35.85, 31, -PI / 2, '"Monoton"'],
		["Since 1987", 0xffd27a, 35.85, -31, -PI / 2, '"Yellowtail"'], ["Open late", 0x9cff8a, -35.85, 31, PI / 2, '"Pacifico"'],
	]
	if f % 2 == 0:
		for n in neons:
			var x: float = n[2]; var z: float = n[3]
			var tex := Tex.neonSignTexture(n[0], "#" + Mat.col(n[1]).to_html(false), {"font": n[5], "frame": false})
			var mat := Mat.basic({"map": tex, "toneMapped": false, "color": Color(1.4, 1.4, 1.4)})
			var m := _mesh(Geo.plane(9, 2.25), mat, x, 3.6, z); m.rotation.y = n[4]; B.add(m)
			W.neonMats.append({"mat": mat, "f": f, "flicker": false})
			W.lightSources.append({"f": f, "x": x * 0.95, "y": f * C.H + 3.6, "z": z, "color": Mat.col(n[1]), "intensity": 10, "distance": 12, "on": true})

static func buildStage(W: Dictionary, B: FloorBuilder, M: Dictionary, rng) -> void:
	# "Wild Nights" show stage under the atrium, with the lion's cage. The lion starts locked in it;
	# the gate (W.cage.door) is on an electric lock (W.cage.lamp: red, green once it lets go) and main
	# swings it open at the escape (main._showGate).
	# a big show cage (24 x 19.2 m) for a ~5.2 m lion (lion_model.gd root scale 1.584), on a stage with
	# a walkway round it; it fits under the atrium void (36 x 24 m), so it's seen from the galleries
	const CX := 12.0   # cage half length (x) and half width (z), bar height
	const CZ := 9.6
	B.box(0, 0.25, 0, CX * 2 + 9.6, 0.5, CZ * 2 + 5.8, M.stage, {"opaque": "low"})
	const BH := 3.6
	var bars: Array = []
	var x := -CX
	while x <= CX + 0.01:
		bars.append([x, -CZ]); bars.append([x, CZ]); x += 0.3
	var z := -CZ + 0.3
	while z <= CZ - 0.29:
		if absf(z) > 0.95: bars.append([-CX, z])
		bars.append([CX, z]); z += 0.3
	var barGeo := Geo.cylinder(0.035, 0.035, BH, 6)
	var by := 0.5 + BH / 2
	# the bars, the top rails and the roof grid: one mesh of their own, not in the floor batches,
	# so the cage can shudder when the lion throws itself at it (main.updateCageShake)
	var cageGeo := Geo.new()
	var at := func(g: Geo, x0: float, y0: float, z0: float) -> void: cageGeo.append_geo(g.transformed(Transform3D(Basis(), Vector3(x0, y0, z0))))
	for b in bars: at.call(barGeo, b[0], by, b[1])
	# bars are see-through but solid: you can't walk in, it can't walk out (until it does)
	var ct := 0.5 + BH + 0.5
	B.collider(-CX - 0.1, CX + 0.1, -CZ - 0.1, -CZ + 0.1, ct, false); B.collider(-CX - 0.1, CX + 0.1, CZ - 0.1, CZ + 0.1, ct, false)
	B.collider(CX - 0.1, CX + 0.1, -CZ - 0.1, CZ + 0.1, ct, false)
	B.collider(-CX - 0.1, -CX + 0.1, -CZ - 0.1, -1.0, ct, false); B.collider(-CX - 0.1, -CX + 0.1, 1.0, CZ + 0.1, ct, false)
	var doorCol: Dictionary = B.collider(-CX - 0.1, -CX + 0.1, -1.0, 1.0, ct, false)
	# the cage door: a barred gate on the west side, hinged at its north post, with a latch
	var door := Node3D.new(); door.name = "CageDoor"
	var dz := -0.9
	while dz <= 0.91:
		door.add_child(_mesh(barGeo, M.bars, -CX, by, dz)); dz += 0.3
	for yy in [0.9, 2.5, 3.9]: door.add_child(_mesh(Geo.box(0.08, 0.08, 1.9), M.bars, -CX, yy, 0))
	door.add_child(_mesh(Geo.box(0.12, 0.16, 0.1), M.bars, -CX - 0.1, 1.8, 0.74)) # latch
	B.add(door)
	# the electric lock on the post beside the latch, with its lamp
	B.add(_mesh(Geo.box(0.16, 0.34, 0.2), M.metal, -CX - 0.1, 1.8, 1.02))
	var lockLamp := Mat.basic({"color": 0xff2a1a})
	B.add(_mesh(Geo.box(0.06, 0.14, 0.14), lockLamp, -CX - 0.2, 1.86, 1.02))
	var top := 0.5 + BH
	for zz in [-CZ, CZ]: at.call(Geo.box(CX * 2 + 0.2, 0.2, 0.2), 0, top, zz)
	for xx in [-CX, CX]: at.call(Geo.box(0.2, 0.2, CZ * 2 + 0.2), xx, top, 0)
	# an open roof of bars (no plate): from the galleries above you look down through it at the lion
	var gx := -CX + 1.2
	while gx < CX - 0.1:
		at.call(Geo.box(0.09, 0.09, CZ * 2), gx, top + 0.05, 0); gx += 1.2
	var gz := -CZ + 1.2
	while gz < CZ - 0.1:
		at.call(Geo.box(CX * 2, 0.06, 0.06), 0, top + 0.12, gz); gz += 2.4
	var cageBars := Node3D.new(); cageBars.name = "CageBars"
	cageBars.add_child(Geo.set_cast(Geo.mesh_node(cageGeo, M.bars)))
	B.add(cageBars)
	for i in 6: rng.next()   # the draws of the torn-off bars that used to lie here: what follows stays where it was
	# hx, hz: how far its body centre gets inside the bars; ex, ez: where it makes for out of the gate
	W.cage = {"f": C.GROUND, "x": 0.0, "z": 0.0, "bx": CX, "bz": CZ, "hx": CX - 1.9, "hz": CZ - 1.7, "ex": -CX - 4.2, "ez": 0.0, "door": door, "lamp": lockLamp, "col": doorCol, "bars": cageBars}
	for i in 8:
		var r: float = 0.5 + rng.next() * 0.6
		var hx: float = -(CX + 4) + rng.next() * (CX + 4) * 2
		var hz: float = -(CZ + 2) + rng.next() * (CZ + 2) * 2
		_put(B, Geo.circle(r, 10), M.hay, hx, 0.015, hz, -PI / 2)
	for ry in [-PI / 2, PI / 2]:
		var tex := Tex.neonSignTexture("Wild Nights", "#ff5a2a", {"font": '"Kaushan Script"', "icon": "star"})
		var mat := Mat.basic({"map": tex, "toneMapped": false, "color": Color(1.3, 1.3, 1.3)})
		var ban := _mesh(Geo.plane(8, 2), mat, -(CX + 1.6) if ry < 0 else CX + 1.6, 5.0, 0)
		ban.rotation.y = ry; B.add(ban)
		W.neonMats.append({"mat": mat, "f": C.GROUND, "flicker": true})
	W.lightSources.append({"f": C.GROUND, "x": 0.0, "y": C.GROUND * C.H + 5, "z": 0.0, "color": Mat.col(0xff8a5a), "intensity": 30, "distance": 26, "on": true, "flicker": true, "keep": true, "stage": true})
	B.wanderPoints.append({"x": -(CX + 5), "z": CZ + 5}); B.wanderPoints.append({"x": CX + 5, "z": -(CZ + 5)})

# ---- courts ------------------------------------------------------------------------------------
## Built in the wing's frame: local x from WL (wing end) to WL + COURT_D, local z across (-30..30).
static func buildCourt(W: Dictionary, F, B: FloorBuilder, f: int, wk: String, M: Dictionary, rng, atlas, atlasMat) -> void:
	var WL := C.WING_SLOTS * C.SW
	var cx := WL + C.COURT_D / 2
	var x1 := WL + C.COURT_D
	# lights
	for e in [[WL + 6, -18], [WL + 6, 18], [x1 - 6, -18], [x1 - 6, 18], [WL + 4, 0], [x1 - 4, 0]]:
		F.box(e[0], C.CEIL - 0.05, e[1], 2.4, 0.08, 2.4, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
		var p = F.pt(e[0], e[1])
		W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + C.CEIL - 0.6, "z": p.z, "color": Mat.col(0xfff1dd), "intensity": 30, "distance": 24, "on": false, "power": true})
	for e in [[WL + 6, -22], [WL + 6, 22], [x1 - 6, -22], [x1 - 6, 22], [cx, -20], [cx, 20]]: F.wander(e[0], e[1])
	var top := f == C.TOP
	var ground := f == C.GROUND
	if wk == "W":
		if ground:
			fountain(W, F, f, cx, 0, 5.5, M, rng)
			F.box(WL + 8, 0.55, 16, 5, 1.1, 1.6, M.counter, {"opaque": "low"}) # information desk
			plainSign(F, WL + 8, 2.4, 16.85, PI, "INFORMATION", "#7fd0ff", 3.6, 0.6)
			for z in [-24, 24]: bench(F, cx - 6, z, M); bench(F, cx + 6, z, M)
			for z in [-26, 26]: planterTree(F, x1 - 4, z, M, rng, true)
		else:
			for z in [-20, 20]:
				sofa(F, cx - 6, z, M, rng, PI if z > 0 else 0.0); sofa(F, cx + 6, z, M, rng, PI if z > 0 else 0.0)
			for z in [-26, 26]: planterTree(F, WL + 4, z, M, rng)
	elif wk == "E":
		if top: buildFoodCourt(W, F, f, WL, x1, M, rng)
		elif ground:
			fountain(W, F, f, cx, 0, 4.5, M, rng)
			for e in [[WL + 6, -22], [WL + 6, 22], [x1 - 7, -22], [x1 - 7, 22], [x1 - 6, -6], [x1 - 6, 6]]: tree(F, e[0], e[1], M, rng)
			for z in [-11, 11]: bench(F, cx - 7, z, M); bench(F, cx + 7, z, M)
		else:
			for z in [-24, 24]: bench(F, cx - 8, z, M); planterTree(F, x1 - 5, z, M, rng)
	elif wk == "S":
		if top: buildCinema(W, F, f, WL, x1, M, rng)
		elif ground:
			fountain(W, F, f, cx, 0, 7, M, rng)
			for k in 8:
				var a := (k / 8.0) * PI * 2 + PI / 8
				bench(F, cx + cos(a) * 11.5, sin(a) * 11.5, M, absf(cos(a)) < 0.7)
			for e in [[WL + 5, -25], [WL + 5, 25], [x1 - 5, -25], [x1 - 5, 25]]: planterTree(F, e[0], e[1], M, rng, true)
		else:
			for e in [[WL + 7, -16], [WL + 7, 16], [x1 - 7, -16], [x1 - 7, 16], [cx, -23], [cx, 23]]: cafeTable(F, e[0], e[1], M, rng)
	elif wk == "N":
		if ground: buildPlayZone(W, F, f, WL, x1, M, rng)
		else:
			for z in [-21, 21]:
				for dx in [-8, 0, 8]: sofa(F, cx + dx, z, M, rng, PI if z > 0 else 0.0)
			for z in [-27, 27]: planterTree(F, x1 - 4, z, M, rng)

static func buildFoodCourt(W: Dictionary, F, f: int, WL: float, x1: float, M: Dictionary, rng) -> void:
	var stalls := [["NOODLE BAR", 0xff3fa4, "fork"], ["TACO LOCO", 0xffb36b, "star"], ["BURGER BAY", 0xffd27a, "fork"], ["PIZZA FORNO", 0xff6a3d, "heart"],
		["BUBBLE TEA", 0x8ff0ff, "cup"], ["SWEET SPOT", 0xff3fa4, "cone"], ["WOK & ROLL", 0x9cff8a, "fork"], ["DONUT DEN", 0xa070ff, "heart"], ["COCKTAILS", 0x3fd8ff, "glass"]]
	# stalls along the far wall and both side walls
	var slots: Array = []
	for z in [-21, -7, 7, 21]: slots.append([x1 - 2.2, float(z), -PI / 2, true])
	for x in [WL + 9, WL + 21, WL + 33]:
		slots.append([x, -28.2, 0.0, false]); slots.append([x, 28.2, PI, false])
	var use := slots.slice(0, stalls.size() + 1)
	for i in use.size():
		var x: float = use[i][0]; var z: float = use[i][1]; var ry: float = use[i][2]; var far: bool = use[i][3]
		var st: Array = stalls[i % stalls.size()]
		var name: String = st[0]; var color: int = st[1]; var icon: String = st[2]
		var w := 1.4 if far else 9.0
		var d := 9.0 if far else 1.4
		# a stall across the top of an escalator would box in whoever steps off it: that pitch
		# stays empty (its three random draws are still made, so the rest of the floor is unchanged)
		if not clearOfRamps(f, F.pt(x, z), 2.0):
			rng.next(); rng.next(); rng.next()   # the sign's font, its flicker, the light's flicker
			continue
		F.box(x, 0.55, z, w, 1.1, d, M.counter, {"opaque": "low"})
		F.box(x + (1.0 if far else 0.0), 2.6, z + (0.0 if far else (1.0 if z > 0 else -1.0)), 0.3 if far else 9.0, 5.2, 9.0 if far else 0.3, M.wallDark, {"collide": false})
		var ns: Dictionary = World.neonSign(rng, f, name, color, {"w": 6, "h": 1.5, "icon": icon, "lazy": true})
		var fl: bool = rng.next() < 0.3
		World.neonFlick(ns, fl)
		var mesh: MeshInstance3D = ns.mesh
		mesh.position = Vector3(x + (0.6 if far else 0.0), 3.6, z + (0.0 if far else (0.6 if z > 0 else -0.6))); mesh.rotation.y = ry; F.add(mesh)
		W.neonMats.append({"mat": ns.mat, "f": f, "flicker": fl})
		var lp = F.pt(x - (2.0 if far else 0.0), z + (0.0 if far else (-2.0 if z > 0 else 2.0)))
		W.lightSources.append({"f": f, "x": lp.x, "y": f * C.H + 3.2, "z": lp.z, "color": Mat.col(color), "intensity": 9, "distance": 10, "on": true, "flicker": rng.next() < 0.3})
		if World.MEAT_RE.search(name):
			var cp = F.pt(x, z)
			W.foodSpots.append({"f": f, "x": lp.x, "z": lp.z, "name": name, "left": 2})
			W.meatStores.append({"f": f, "name": name, "counter": {"x": cp.x, "y": 1.12, "z": cp.z}})
	var big: Dictionary = World.neonSign(rng, f, "Food Court", 0xffcc55, {"w": 12, "h": 3, "icon": "fork"})
	big.mesh.position = Vector3(WL + 0.6, 5.2, 0); big.mesh.rotation.y = PI / 2 # hangs over the wing mouth, facing the court
	F.add(big.mesh, true); W.neonMats.append({"mat": big.mat, "f": f, "flicker": false})
	# tables in the open area around the light well (well: local x WL+10..WL+30, z -9..9)
	var x := WL + 6
	while x <= x1 - 8:
		var z := -24.0
		while z <= 24:
			if not (absf(z) < 11.5 and x > WL + 7.5 and x < WL + 32.5):
				if not (rng.next() < 0.15 or not clearOfRamps(f, F.pt(x, z), 2.2)):
					cafeTable(F, x, z, M, rng)
			z += 4.5
		x += 4.5

static func clearOfRamps(f: int, p: Dictionary, pad: float) -> bool:
	for r in C.RAMPS:
		if r.f != f and r.f != f - 1: continue
		var q := WB.rampRect(r)
		if p.x > q.minX - pad and p.x < q.maxX + pad and p.z > q.minZ - pad and p.z < q.maxZ + pad: return false
	return true

static func buildCinema(W: Dictionary, F, f: int, WL: float, x1: float, M: Dictionary, rng) -> void:
	# marquee on the far wall
	F.box(x1 - 0.6, 3.0, 0, 0.6, 6.0, 24, M.wallDark, {"collide": false})
	var t: Dictionary = World.neonSign(rng, f, "Starlight Cinema", 0xff3fa4, {"w": 16, "h": 3.2, "icon": "star"})
	t.mesh.position = Vector3(x1 - 0.95, 4.6, 0); t.mesh.rotation.y = -PI / 2; F.add(t.mesh); W.neonMats.append({"mat": t.mat, "f": f, "flicker": false})
	# marquee bulbs
	var bulb := World.neonMat(0xffe6a0)
	var z := -11.5
	while z <= 11.5:
		for y in [2.6, 6.4]: F.box(x1 - 0.95, y, z, 0.08, 0.12, 0.12, bulb, {"collide": false, "cast": false})
		z += 0.7
	# posters + ticket booth + rope lines
	for e in [[-18, 0], [-14, 1], [14, 2], [18, 3]]:
		F.box(x1 - 0.7, 2.4, e[0], 0.1, 3.0, 2.2, M.poster[e[1]], {"collide": false})
		F.box(x1 - 0.66, 2.4, e[0], 0.06, 3.2, 2.4, World.neonMat(0xffd27a), {"collide": false, "cast": false})
	F.box(x1 - 6, 1.3, 0, 3, 2.6, 5, M.kiosk)
	plainSign(F, x1 - 7.55, 2.9, 0, -PI / 2, "TICKETS", "#ffcc55", 3, 0.5)
	for zz in [-5, 5]:
		var x := WL + 12
		while x < x1 - 9:
			F.box(x, 0.5, zz, 0.12, 1.0, 0.12, M.brass, {"collide": false}); x += 2.4
	var lp = F.pt(x1 - 4, 0)
	W.lightSources.append({"f": f, "x": lp.x, "z": lp.z, "y": f * C.H + 4, "color": Mat.col(0xff6aa8), "intensity": 12, "distance": 16, "on": true, "flicker": true})
	var zp = F.pt(x1 - 5, 0)
	W.litZones.append({"f": f, "x": zp.x, "z": zp.z, "r": 6})

static func buildPlayZone(W: Dictionary, F, f: int, WL: float, x1: float, M: Dictionary, rng) -> void:
	var P: Array = M.play
	var cx := WL + C.COURT_D / 2
	# soft floor
	F.floorPlane({"minX": cx - 12, "maxX": cx + 12, "minZ": -12.0, "maxZ": 12.0}, P[1], 0.012, 2)
	# climbing tower + slide
	F.box(cx - 4, 1.5, -4, 3, 3, 3, P[0])
	F.box(cx - 4, 3.2, -4, 3.4, 0.3, 3.4, P[2], {"collide": false})
	_put(F, Geo.box(1.2, 0.15, 5.4), P[2], cx - 4, 1.6, 0.4, 0.55)
	# tunnels, blocks, swings frame
	for e in [[cx + 4, -6, 3], [cx + 7, 4, 4], [cx - 8, 6, 0], [cx + 2, 7, 1]]:
		var x: float = e[0]; var z: float = e[1]
		_put(F, Geo.cylinder(0.9, 0.9, 3, 16, 1, true), P[e[2]], x, 0.9, z, 0, 0, PI / 2)
		F.collider(x - 1.5, x + 1.5, z - 0.9, z + 0.9, 1.8, "low")
	for x in [cx + 6, cx + 10]: F.box(x, 1.6, -10, 0.15, 3.2, 0.15, M.steel)
	F.box(cx + 8, 3.2, -10, 4.3, 0.15, 0.15, M.steel, {"collide": false})
	for i in 26:
		var bx: float = cx - 9 + rng.next() * 4
		var bz: float = -10 + rng.next() * 4
		_put(F, Geo.sphere(0.18, 8, 6), P[i % P.size()], bx, 0.18, bz)
	var s: Dictionary = World.neonSign(rng, f, "Play Zone", 0x9cff8a, {"w": 9, "h": 2.25, "icon": "star"})
	s.mesh.position = Vector3(x1 - 0.4, 4.0, 0); s.mesh.rotation.y = -PI / 2; F.add(s.mesh); W.neonMats.append({"mat": s.mat, "f": f, "flicker": true})
	var lp = F.pt(x1 - 3, 0)
	# y is world height like every other light source (the JS had a bare 4, which put it in the car park)
	W.lightSources.append({"f": f, "x": lp.x, "z": lp.z, "y": f * C.H + 4.0, "color": Mat.col(0x9cff8a), "intensity": 7, "distance": 12, "on": true})

# ---- B1: underground car park -------------------------------------------------------------------
## It runs under the whole mall: a forest of pillars, rows of parked cars, dead tubes with a few
## still stuttering on emergency power, one car with its hazard lights blinking.
static func buildParking(W: Dictionary, M: Dictionary, rng, edges: Array) -> void:
	var B: FloorBuilder = W.floors[0]
	var CEIL := C.CEIL
	var EXT := C.EXT
	for r in C.PARK_FOOTPRINT: B.floorPlane(r, M.park, 0.002, 6)
	for s in edges:
		var ln: float = s.b - s.a
		var mid: float = (s.a + s.b) / 2
		var ax: bool = s.axis == "x"
		var wx: float = mid if ax else s.at - 0.15 * s.inside
		var wz: float = s.at - 0.15 * s.inside if ax else mid
		B.box(wx, CEIL / 2, wz, ln + 0.3 if ax else 0.3, CEIL, 0.3 if ax else ln + 0.3, M.concrete)
		var yx: float = mid if ax else s.at + 0.02 * s.inside
		var yz: float = s.at + 0.02 * s.inside if ax else mid
		B.box(yx, 0.5, yz, ln if ax else 0.04, 0.3, 0.04 if ax else ln, M.yellow, {"collide": false, "cast": false})
	var EXIT := {"x": EXT - 9, "z": 0.0}
	var ramps0 := C.RAMPS.filter(func(q): return q.f == 0)
	var keep := func(x: float, z: float, pad: float) -> bool:
		if not C.inPark(x - pad, z - pad) or not C.inPark(x + pad, z + pad) or not C.inPark(x - pad, z + pad) or not C.inPark(x + pad, z - pad): return false
		for r in ramps0:
			var q := WB.rampRect(r)
			if x > q.minX - pad - 3 and x < q.maxX + pad + 3 and z > q.minZ - pad - 1 and z < q.maxZ + pad + 1: return false
		var c: Dictionary = C.ELEV.car
		if x > c.minX - pad - 2 and x < c.maxX + pad + 2 and z > c.minZ - pad - 2 and z < c.maxZ + pad + 3: return false
		if absf(x - EXIT.x) < 9 + pad and absf(z - EXIT.z) < 6 + pad: return false
		return true
	var G := 12.0
	var LIM := floorf(EXT / G) * G
	var pillarAt := func(x: float, z: float) -> bool: return keep.call(x, z, 0.6) and not (absf(x) < 8 and absf(z) < 8)
	var ZONES := "ABCDEFGH"
	var zoneOf := func(x: float, z: float) -> String: return ZONES[int(floor(((atan2(z, x) + PI) / (PI * 2)) * 8)) % 8]
	var x := -LIM
	while x <= LIM:
		var z := -LIM
		while z <= LIM:
			if pillarAt.call(x, z):
				B.box(x, CEIL / 2, z, 0.8, CEIL, 0.8, M.concrete)
				B.box(x, 1.0, z, 0.84, 0.5, 0.84, M.yellow, {"collide": false})
				var gx := int(round(x / G))
				var gz := int(round(z / G))
				if gx % 4 == 0 and gz % 4 == 0 and U.hypot(x, z) > 20:
					var t: String = zoneOf.call(x, z) + str(absi(gx) + absi(gz))
					for e in [[0.43, 0, PI / 2], [-0.43, 0, -PI / 2]]: plainSign(Frame.new(B), x + e[0], 2.6, z + e[1], e[2], t, "#ffd27a", 0.8, 0.5)
			z += G
		x += G
	# ducts, and a fluorescent tube in every bay of the grid
	for r in C.PARK_FOOTPRINT:
		var w: float = r.maxX - r.minX
		var d: float = r.maxZ - r.minZ
		var along := w > d
		if maxf(w, d) < 20: continue
		B.box((r.minX + r.maxX) / 2, CEIL - 0.5, (r.minZ + r.maxZ) / 2 + (3.0 if along else 0.0), w - 1 if along else 0.6, 0.6, 0.6 if along else d - 1, M.metal, {"collide": false, "cast": false, "ceil": true})
	x = -LIM
	while x < LIM:
		var z := -LIM
		while z < LIM:
			var lx := x + 6
			var lz := z + 6
			if C.inPark(lx, lz):
				var r: float = rng.next()
				var em := r < 0.1
				var bad := r > 0.95
				if em or bad:
					var flicker
					if bad: flicker = "dying"
					elif rng.next() < 0.4: flicker = "strobe"
					else: flicker = rng.next() < 0.5
					var mat := World.glowMat(0xd8ffe8, LightPool._truthy(flicker))
					B.box(lx, CEIL - 1.2, lz, 2.2, 0.08, 0.3, mat, {"collide": false, "ceil": true, "cast": false})
					W.lightSources.append({"f": 0, "x": lx, "y": CEIL - 1.3, "z": lz, "color": Mat.col(0xc8ffd8), "intensity": 14, "distance": 15, "on": true, "flicker": flicker, "signMat": mat})
					W.litZones.append({"f": 0, "x": lx, "z": lz, "r": 4})
				else:
					B.box(lx, CEIL - 1.2, lz, 2.2, 0.08, 0.3, M.fixtures[0], {"collide": false, "ceil": true, "cast": false})
					W.lightSources.append({"f": 0, "x": lx, "y": CEIL - 1.3, "z": lz, "color": Mat.col(0xf0fff4), "intensity": 30, "distance": 22, "on": false, "power": true})
			z += G
		x += G
	# parking bays: double rows across each footprint rectangle, cars nose-in
	var nearPillar := func(px0: float, pz0: float, alongX: bool) -> bool:
		var px := roundf(px0 / G) * G
		var pz := roundf(pz0 / G) * G
		return absf(px0 - px) < (1.4 if alongX else 2.7) and absf(pz0 - pz) < (2.7 if alongX else 1.4)
	var hazard := 0
	var parked: Array = []   # every bay that would have had a car: only three are kept (the mall is closed)
	for r in C.PARK_FOOTPRINT:
		var w: float = r.maxX - r.minX
		var d: float = r.maxZ - r.minZ
		var alongX := w >= d
		var l0: float = r.minX if alongX else r.minZ
		var l1: float = r.maxX if alongX else r.maxZ
		var a0: float = r.minZ if alongX else r.minX
		var a1: float = r.maxZ if alongX else r.maxX
		var base := a0 + 3.2
		while base + 2.5 < a1:
			for t in [base, base + 5.4]:
				if t + 2.5 > a1: continue
				var u := l0 + 2
				while u <= l1 - 2:
					var cx: float = u if alongX else t
					var cz: float = t if alongX else u
					if not (not keep.call(cx, cz, 2.4) or nearPillar.call(cx, cz, alongX) or (absf(cx) < 8 and absf(cz) < 8)):
						if alongX: B.box(cx - 1.35, 0.012, cz, 0.08, 0.02, 5, M.paint, {"collide": false, "cast": false})
						else: B.box(cx, 0.012, cz - 1.35, 5, 0.02, 0.08, M.paint, {"collide": false, "cast": false})
						if rng.next() < 0.3:
							# the same random draws as when every one of them was built, so the rest of
							# the mall (built after this, from the same rng) comes out unchanged
							var ci: int = _rnd(rng, M.cars.size())
							var flip: bool = rng.next() < 0.5
							if hazard < 3 and rng.next() < 0.004: hazard += 1 # was the hazard-light roll
							parked.append({"x": cx, "z": cz, "ry": 0.0 if alongX else PI / 2, "ci": ci, "flip": flip})
					u += 2.7
			base += 13
	# three cars left overnight: one by the doors up into the mall, two out in the far rows
	if parked.size():
		parked.sort_custom(func(p, q): return U.hypot(p.x, p.z - 22.0) < U.hypot(q.x, q.z - 22.0))
		var keepCars: Array = [parked[0]]
		if parked.size() > 2: keepCars.append_array([parked[int(parked.size() * 0.45)], parked[int(parked.size() * 0.85)]])
		for k in keepCars.size():
			var pc: Dictionary = keepCars[k]
			car(B, pc.x, pc.z, pc.ry, M, null, pc.ci, pc.flip)
			if k == 1: # hazard lights still blinking
				W.lightSources.append({"f": 0, "x": pc.x, "y": 0.9, "z": pc.z, "color": Mat.col(0xffa030), "intensity": 6, "distance": 9, "on": true, "flicker": "strobe"})
	# the car exit: a ramp up to a locked shutter at the far end of the East Court
	_put(B, Geo.box(14, 0.3, 8), M.park, EXIT.x, 1.0, EXIT.z, 0, 0, 0.16)
	B.collider(EXIT.x - 7, EXIT.x + 7, -4, 4, 1.2, "low")
	B.box(EXT - 0.4, 2.6, 0, 0.1, 5.2, 8.4, M.shutter, {"collide": false})
	plainSign(Frame.new(B), EXT - 0.5, 5.6, 0, -PI / 2, "EXIT · STREET", "#7dff9a", 4, 0.6)
	plainSign(Frame.new(B), 0, 5.4, 22.4, PI, "P · B1  ›  MALL", "#ffd27a", 5, 0.7)
	x = -LIM + 11
	while x <= LIM:
		var z := -LIM + 11
		while z <= LIM:
			if keep.call(x, z, 2): B.wanderPoints.append({"x": x, "z": z})
			z += 22
		x += 22

# ---- cars ---------------------------------------------------------------------------------------
## `ci` and `flip` (colour and which way it faces) are drawn from rng unless given (ci >= 0).
static func car(B: FloorBuilder, x: float, z: float, ry: float, M: Dictionary, rng, ci := -1, flip := false) -> void:
	if ci < 0:
		ci = _rnd(rng, M.cars.size())
		flip = rng.next() < 0.5
	var mat: Material = M.cars[ci]
	var F := Frame.new(B, x, z, (1 if ry != 0.0 else 0) + (2 if flip else 0))
	# ~2000 triangles each and there are hundreds: no shadow pass for them
	Models.putInstanced(F, CARS[(ci * 3 + absi(int(x * 0.7 + z * 1.3))) % CARS.size()], 0, 0, 0, 0.0, {"d": 4.3, "cast": false})
	# colliders as before: the body, and the cabin you can climb onto
	F.box(0, 0.62, 0, 1.8, 0.7, 4.3, mat, {"opaque": "low", "visible": false})
	F.box(0, 1.2, -0.2, 1.6, 0.55, 2.3, M.carGlass, {"opaque": "low", "visible": false})

# ---- escalators ---------------------------------------------------------------------------------
## How far in from the low end the space under an escalator is closed off (m along the run): past
## this point there is ESC_CLEAR of headroom under the truss and you walk through beneath it.
const ESC_CLEAR := 2.1
const ESC_TRUSS := 0.72        # truss depth below the tread line, measured square to the slope
## The lion (lion_model.gd, ~2.4 m to the top of its head) needs more: it keeps out from under the
## escalator until there is this much headroom.
const ESC_LION_CLEAR := 2.7
static func escUnder(clear: float = ESC_CLEAR) -> float:
	var slope := C.H / C.RUN
	return (clear + ESC_TRUSS * sqrt(1 + slope * slope)) / slope
static var _escRubber: StandardMaterial3D = null

## Stopped escalators: real steps between glass balustrades with rubber handrails, on a clad truss
## that spans from floor to floor. The low third is boxed in underneath; beyond that the floor
## under the escalator is open (two slim columns carry the top end) and you can walk through.
static func buildEscalators(W: Dictionary, M: Dictionary) -> void:
	var H := C.H
	var ESC_W := C.ESC_W
	if _escRubber == null: _escRubber = Mat.std({"color": 0x0b0b0d, "roughness": 0.55})
	var under := escUnder()
	for r in C.RAMPS:
		var B: FloorBuilder = W.floors[r.f]
		var Up: FloorBuilder = W.floors[r.f + 1]
		var run: float = absf(r.high - r.low)
		var L := U.hypot(run, H)
		var ang := atan2(H, run)
		var dir := signf(r.high - r.low)
		var ax: bool = r.axis == "x"
		var c0: float = r.c
		var rect := WB.rampRect(r)
		# local frame: origin at the low end on the centre line, +x up the run, +y up, +z across
		var base := Transform3D(Basis(Vector3.UP, (0.0 if dir > 0 else PI) if ax else (-PI / 2 if dir > 0 else PI / 2)),
			Vector3(r.low, 0, c0) if ax else Vector3(c0, 0, r.low))
		var put := func(g: Geo, mat: Material, x: float, y: float, z: float, slope := 0.0, cast := true) -> void:
			# placed at its own spot, not baked in at the origin: batches are cut into chunks by the
			# position given here, and each chunk is culled by its distance to you. At (0, 0, 0) every
			# escalator went into the chunk by the mall's centre and the ones out at the courts and
			# department stores vanished when you stood next to them
			var T: Transform3D = base * Transform3D(Basis(Vector3(0, 0, 1), slope), Vector3(x, y, z))
			B.geo(g.transformed(Transform3D(T.basis, Vector3.ZERO)), mat, T.origin.x, T.origin.y, T.origin.z, {"cast": cast})
		# a point on the slope: `along` metres up the incline, `off` square to it
		var on := func(along: float, off: float) -> Vector2: return Vector2(cos(ang) * along - sin(ang) * off, sin(ang) * along + cos(ang) * off)
		var W2 := ESC_W * 2
		# steps
		var n := int(roundf(H / 0.2))
		var rise := H / n
		var tread := run / n
		var stepG := Geo.box(tread, rise + 0.12, W2)
		for i in n: put.call(stepG, M.steps, (i + 0.5) * tread, (i + 0.5) * rise + 0.03 - (rise + 0.12) / 2, 0.0, 0.0, false)
		# truss under the steps, landing plates at both ends
		var q: Vector2 = on.call(L / 2, -(0.2 + ESC_TRUSS) / 2)
		put.call(Geo.box(L, ESC_TRUSS - 0.2, W2 + 0.3), M.metal, q.x, q.y, 0.0, ang)
		put.call(Geo.box(1.5, 0.03, W2), M.steel, -0.6, 0.015, 0.0)
		put.call(Geo.box(1.5, 0.03, W2), M.steel, run + 0.6, H + 0.015, 0.0)
		for sd in [-1.0, 1.0]:
			var z: float = sd * (ESC_W + 0.07)
			# outer cladding, inner skirt, glass, handrail
			q = on.call(L / 2, (0.14 - ESC_TRUSS) / 2)
			put.call(Geo.box(L, 0.14 + ESC_TRUSS, 0.1), M.frame, q.x, q.y, z + sd * 0.03, ang)
			q = on.call(L / 2, 0.21)
			put.call(Geo.box(L, 0.16, 0.03), M.steel, q.x, q.y, sd * (ESC_W - 0.02), ang, false)
			q = on.call(L / 2, 0.55)
			put.call(Geo.box(L, 0.82, 0.03), M.railGlass, q.x, q.y, z, ang, false)
			q = on.call(L / 2, 1.0)
			put.call(Geo.box(L, 0.09, 0.11), _escRubber, q.x, q.y, z, ang)
			# newels: the handrail turns round a glass disc at each end
			for e in [[0.0, 0.0], [run, H]]:
				put.call(Geo.cylinder(0.5, 0.5, 0.03, 20).transformed(Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)), M.railGlass, e[0], e[1] + 0.55, z, 0.0, false)
				put.call(Geo.torus(0.5, 0.05, 6, 20).transformed(Transform3D(Basis(Vector3.RIGHT, 0.0), Vector3.ZERO)), _escRubber, e[0], e[1] + 0.55, z)
				put.call(Geo.box(0.9, 0.14, 0.12), M.frame, e[0], e[1] + 0.07, z)
			# colliders: beside the boxed-in low part downstairs, the whole opening upstairs
			var a0: float = r.low - 0.5 * dir
			var a1: float = r.low + under * dir
			var cz0 := c0 + z - 0.08
			var cz1 := c0 + z + 0.08
			WB.bar(B.collider(a0, a1, cz0, cz1, 1.1, false) if ax else B.collider(cz0, cz1, a0, a1, 1.1, false))
			var u1: float = r.high + 0.5 * dir
			WB.bar(Up.collider(r.low, u1, cz0, cz1, 1.1, false) if ax else Up.collider(cz0, cz1, r.low, u1, 1.1, false))
			# column under the upper landing
			var colX := run * 0.78
			var colH := colX * H / run - ESC_TRUSS / cos(ang)
			put.call(Geo.cylinder(0.13, 0.13, colH, 12), M.steel, colX, colH / 2, sd * 0.8)
			var cp := base * Vector3(colX, 0, sd * 0.8)
			B.collider(cp.x - 0.14, cp.x + 0.14, cp.z - 0.14, cp.z + 0.14, colH, false)
		# boxed in under the low part: a clad wedge up to where there is headroom
		var x0 := ESC_TRUSS / sin(ang) + 0.05
		var uy := under * H / run - ESC_TRUSS / cos(ang)
		var wedge := Geo.extrude(PackedVector2Array([Vector2(x0, 0), Vector2(under, 0), Vector2(under, uy)]), W2 + 0.3)
		put.call(wedge, M.metal, 0.0, 0.0, -(W2 + 0.3) / 2)
		var b0: float = r.low + 1.0 * dir
		var b1: float = r.low + under * dir
		WB.bar(B.collider(b0, b1, rect.minZ, rect.maxZ, ESC_CLEAR, false) if ax else B.collider(rect.minX, rect.maxX, b0, b1, ESC_CLEAR, false))
		# upstairs: closed at the low end of the opening, railings round the rest
		var cap: Array = [r.low - 0.3, r.low + 0.3, rect.minZ, rect.maxZ] if ax else [rect.minX, rect.maxX, r.low - 0.3, r.low + 0.3]
		WB.bar(Up.collider(cap[0], cap[1], cap[2], cap[3], 1.1, false))
		var skip: String = ("maxX" if dir > 0 else "minX") if ax else ("maxZ" if dir > 0 else "minZ")
		railing(Up, rect, M, skip)
		# the lion keeps off the boxed-in part downstairs and the opening upstairs
		var lowRect := rect.duplicate()
		var n0: float = r.low - 0.5 * dir
		var n1: float = r.low + escUnder(ESC_LION_CLEAR) * dir
		if ax: lowRect.minX = minf(n0, n1); lowRect.maxX = maxf(n0, n1)
		else: lowRect.minZ = minf(n0, n1); lowRect.maxZ = maxf(n0, n1)
		B.navBlocks.append(lowRect); Up.navBlocks.append(rect)

# ---- panoramic glass elevator beside the atrium void ----------------------------------------------
## W.elevator.doors[f] = {left, right (MeshInstance3D nodes, world x), collider, lampMat, baseL, baseR}
static func buildElevator(W: Dictionary, M: Dictionary) -> void:
	var c: Dictionary = C.ELEV.car
	var d: Dictionary = C.ELEV.door
	var CEIL := C.CEIL
	var doors: Array = W.elevator.doors
	for f in C.FLOORS:
		var B: FloorBuilder = W.floors[f]
		B.floorPlane(c, M.metal, 0.02, 2)
		# glass on three sides, frame posts
		B.box(c.minX - 0.12, CEIL / 2, (c.minZ + c.maxZ) / 2, 0.06, CEIL, c.maxZ - c.minZ, M.railGlass, {"opaque": false, "cast": false})
		B.box(c.maxX + 0.12, CEIL / 2, (c.minZ + c.maxZ) / 2, 0.06, CEIL, c.maxZ - c.minZ, M.railGlass, {"opaque": false, "cast": false})
		B.box((c.minX + c.maxX) / 2, CEIL / 2, c.minZ - 0.12, c.maxX - c.minX + 0.3, CEIL, 0.06, M.railGlass, {"opaque": false, "cast": false})
		for e in [[c.minX - 0.15, c.minZ - 0.15], [c.maxX + 0.15, c.minZ - 0.15], [c.minX - 0.15, d.z], [c.maxX + 0.15, d.z]]:
			B.box(e[0], CEIL / 2, e[1], 0.2, CEIL, 0.2, M.brass, {"collide": false})
		B.box((c.minX + c.maxX) / 2, 0.1, (c.minZ + c.maxZ) / 2, c.maxX - c.minX, 0.06, c.maxZ - c.minZ, M.metal, {"collide": false})
		# door wall
		var lw: float = d.minX - (c.minX - 0.15)
		var rw: float = c.maxX + 0.15 - d.maxX
		B.box(c.minX - 0.15 + lw / 2, CEIL / 2, d.z, lw, CEIL, 0.2, M.brass)
		B.box(d.maxX + rw / 2, CEIL / 2, d.z, rw, CEIL, 0.2, M.brass)
		B.box((d.minX + d.maxX) / 2, (2.8 + CEIL) / 2, d.z, d.maxX - d.minX, CEIL - 2.8, 0.2, M.brass, {"collide": false})
		var left := _mesh(Geo.box(1.4, 2.8, 0.06), M.steel, d.minX + 0.7, 1.4, d.z + 0.15)
		var right := _mesh(Geo.box(1.4, 2.8, 0.06), M.steel, d.maxX - 0.7, 1.4, d.z + 0.15)
		left.name = "ElevDoorL"; right.name = "ElevDoorR"
		for m in [left, right]:
			Geo.set_cast(m); m.set_meta("dynamic", true); B.add(m)
		# a stainless frame round the doorway, an indicator panel over it, the call plate beside it
		for jx in [d.minX - 0.09, d.maxX + 0.09]: B.box(jx, 1.45, d.z + 0.12, 0.18, 2.9, 0.12, M.steel, {"collide": false})
		B.box((d.minX + d.maxX) / 2, 2.95, d.z + 0.12, d.maxX - d.minX + 0.36, 0.18, 0.12, M.steel, {"collide": false})
		B.box((d.minX + d.maxX) / 2, 3.35, d.z + 0.11, 1.1, 0.34, 0.06, M.frame, {"collide": false})
		B.box(d.maxX + 0.45, 1.3, d.z + 0.105, 0.2, 0.46, 0.02, M.steel, {"collide": false})
		B.box((d.minX + d.maxX) / 2, 0.012, d.z + 0.18, d.maxX - d.minX, 0.02, 0.3, M.steel, {"collide": false})
		var collider := B.collider(d.minX, d.maxX, d.z - 0.1, d.z + 0.25, 2.8, true); collider.door = true
		var lampMat := Mat.basic({"color": 0x441111})
		_put(B, Geo.box(0.1, 0.1, 0.03), lampMat, d.maxX + 0.45, 1.35, d.z + 0.12)
		if doors.size() <= f: doors.resize(f + 1)
		doors[f] = {"left": left, "right": right, "collider": collider, "lampMat": lampMat, "baseL": left.position.x, "baseR": right.position.x}
		B.navBlocks.append(c.duplicate())

# ---- roof ----------------------------------------------------------------------------------------
static func buildRoof(W: Dictionary, M: Dictionary, rng, edges: Array) -> void:
	var B: FloorBuilder = W.floors[C.ROOF]
	var EXT := C.EXT
	var LADDER: Dictionary = C.LADDER
	for fr in C.FOOTPRINT:
		for r in WB.rectMinus(fr, C.VOIDS + [LADDER.rect]):
			World.slab(W, C.ROOF, r, M)
			B.floorPlane(r, M.roof, 0.002, 6)
	# parapet around the outline, with a gap at the East Court where the lion climbs over
	var ph := 1.1
	for s in edges:
		var wall := func(a: float, b: float) -> void:
			var l := b - a
			var m := (a + b) / 2
			if l < 0.2: return
			if s.axis == "x": WB.bar(B.box(m, ph / 2, s.at - 0.15 * s.inside, l + 0.3, ph, 0.3, M.concrete, {"opaque": "low"}))
			else: WB.bar(B.box(s.at - 0.15 * s.inside, ph / 2, m, 0.3, ph, l + 0.3, M.concrete, {"opaque": "low"}))
		if s.axis == "z" and s.at == EXT:
			wall.call(s.a, -1.8); wall.call(1.8, s.b); WB.bar(B.collider(EXT - 0.3, EXT, -1.8, 1.8, ph, false))
		else: wall.call(s.a, s.b)
	# skylights over every void
	for v in C.VOIDS:
		WB.bar(B.collider(v.minX, v.maxX, v.minZ, v.maxZ, 1.0, false))
		var cx: float = (v.minX + v.maxX) / 2
		var cz: float = (v.minZ + v.maxZ) / 2
		var w: float = v.maxX - v.minX
		var d: float = v.maxZ - v.minZ
		for z in [v.minZ, v.maxZ]: B.box(cx, 0.35, z, w, 0.7, 0.2, M.metal, {"collide": false})
		for x in [v.minX, v.maxX]: B.box(x, 0.35, cz, 0.2, 0.7, d, M.metal, {"collide": false})
		B.box(cx, 0.75, cz, w, 0.04, d, M.railGlass, {"collide": false, "cast": false})
		var x: float = v.minX + 2.5
		while x < v.maxX:
			B.box(x, 0.77, cz, 0.06, 0.06, d, M.frame, {"collide": false}); x += 2.5
	# hatch over the ladder
	var r: Dictionary = LADDER.rect
	B.box(LADDER.x, 0.25, (r.minZ + r.maxZ) / 2, r.maxX - r.minX + 0.2, 0.5, r.maxZ - r.minZ + 0.2, M.metal, {"collide": false})
	B.collider(r.minX, r.maxX, r.minZ, r.maxZ, 0.6, false)
	var lidGeo := Geo.box(1.3, 0.06, 1.1).transformed(Transform3D(Basis(), Vector3(0, 0, -0.55)))
	var lid := _mesh(lidGeo, M.steel, LADDER.x, 0.53, r.maxZ + 0.05)
	lid.name = "HatchLid"
	Geo.set_cast(lid); lid.set_meta("dynamic", true)
	B.add(lid)
	var hatchLamp := Mat.basic({"color": 0xff2a1a})
	_put(B, Geo.box(0.1, 0.1, 0.1), hatchLamp, LADDER.x + 0.8, 0.6, r.maxZ + 0.1)
	W.hatch = {"lid": lid, "lampMat": hatchLamp}
	# elevator machine room on top of the shaft
	var c: Dictionary = C.ELEV.car
	B.box((c.minX + c.maxX) / 2, 1.5, (c.minZ + c.maxZ) / 2, c.maxX - c.minX + 0.6, 3, c.maxZ - c.minZ + 0.6, M.hvac)
	# HVAC units along the wings, water tanks, antenna mast
	for wk in C.WINGS:
		var wf: Dictionary = C.WINGS[wk]
		for lx in [10, 30, 62, 78, 102, 126, 150, 170]:
			for lz in [-17, 17]:
				if wk == "E" and lx == 62: continue # helipad area
				if rng.next() < 0.35: continue
				var ab := C.rotPt(wf.rot, lx, lz)
				var x: float = wf.ox + ab[0]
				var z: float = wf.oz + ab[1]
				B.box(x, 1.1, z, 4, 2.2, 2.6, M.hvac)
				for fx in [-1, 1]: _put(B, Geo.cylinder(0.7, 0.7, 0.15, 16), M.frame, x + fx, 2.25, z)
	for x in [-70, -64]:
		_put(B, Geo.cylinder(1.5, 1.5, 3, 16), M.metal, x, 1.5, 10, 0, 0, 0, true)
		B.collider(x - 1.5, x + 1.5, 8.5, 11.5, 3, true)
	var MX := -EXT + 8
	var MZ := -18.0
	_put(B, Geo.cylinder(0.08, 0.15, 14, 6), M.steel, MX, 7, MZ)
	B.collider(MX - 0.3, MX + 0.3, MZ - 0.3, MZ + 0.3, 14, false)
	# W.beacon: the sprite's material (main blinks it through albedo_color.a, the JS opacity)
	var beaconMat := Mat.basic({"map": Tex.glowTexture(), "color": 0xff2020, "transparent": true, "depthWrite": false, "blending": "additive", "fog": false})
	var beacon := _sprite(beaconMat, 1.6)
	beacon.name = "Beacon"
	beacon.position = Vector3(MX, 14.1, MZ); B.add(beacon)
	W.beacon = beaconMat
	# helipad on the East wing roof
	var HP: Dictionary = C.HELIPAD
	_put(B, Geo.circle(HP.r, 40), M.helipad, HP.x, 0.02, HP.z, -PI / 2)
	W.helipadLamps = Mat.basic({"color": 0x113311})
	for i in 16:
		var a := (i / 16.0) * PI * 2
		B.geo(Geo.box(0.25, 0.12, 0.25), W.helipadLamps, HP.x + cos(a) * (HP.r + 0.4), 0.06, HP.z + sin(a) * (HP.r + 0.4), {"cast": false})
	var x := -EXT + 14
	while x < EXT:
		var z := -EXT + 14
		while z < EXT:
			var ok := C.inFootprint(x - 3, z - 3) and C.inFootprint(x + 3, z + 3)
			if ok:
				for v in C.VOIDS:
					if x > v.minX - 3 and x < v.maxX + 3 and z > v.minZ - 3 and z < v.maxZ + 3: ok = false; break
			if ok:
				for cc in B.colliders:
					if x > cc.minX - 2 and x < cc.maxX + 2 and z > cc.minZ - 2 and z < cc.maxZ + 2: ok = false; break
			if ok: B.wanderPoints.append({"x": x, "z": z})
			z += 26
		x += 26

# ---- nav links -----------------------------------------------------------------------------------
static func buildLinks(W: Dictionary) -> void:
	var H := C.H
	for r in C.RAMPS:
		var dir := signf(r.high - r.low)
		var a: float = r.low - 1.5 * dir
		var b: float = r.high + 1.5 * dir
		var P := func(along: float, y: float) -> Dictionary: return {"x": along, "y": y, "z": r.c} if r.axis == "x" else {"x": r.c, "y": y, "z": along}
		var pa: Dictionary = P.call(a, r.f * H)
		var pb: Dictionary = P.call(b, (r.f + 1) * H)
		W.links.append({
			"type": "esc", "a": {"f": r.f, "x": pa.x, "z": pa.z}, "b": {"f": r.f + 1, "x": pb.x, "z": pb.z}, "cost": 18, "speed": 1,
			"pts": [pa, P.call(r.low, r.f * H), P.call(r.high, (r.f + 1) * H), pb],
		})
	var LADDER: Dictionary = C.LADDER
	for f in range(C.GROUND, C.FLOORS):
		var z0: float = LADDER.spotZ
		var z1: float = LADDER.rect.maxZ + 0.35
		var lx: float = LADDER.x
		W.links.append({
			"type": "ladder", "toRoof": f == C.FLOORS - 1, "a": {"f": f, "x": lx, "z": z0}, "b": {"f": f + 1, "x": lx, "z": z0}, "cost": 26, "speed": 0.4,
			"pts": [{"x": lx, "y": f * H, "z": z0}, {"x": lx, "y": f * H, "z": z1}, {"x": lx, "y": (f + 1) * H, "z": z1}, {"x": lx, "y": (f + 1) * H, "z": z0}],
		})
	var EXT := C.EXT
	var TOP := C.TOP
	W.links.append({
		"type": "climb", "lionOnly": true, "a": {"f": TOP, "x": C.CLIMB.x, "z": C.CLIMB.z}, "b": {"f": C.ROOF, "x": EXT - 4.5, "z": 0.0}, "cost": 40, "speed": 0.5,
		"pts": [{"x": C.CLIMB.x, "y": TOP * H, "z": 0.0}, {"x": EXT - 0.3, "y": TOP * H, "z": 0.0}, {"x": EXT + 0.6, "y": TOP * H + 2, "z": 0.0}, {"x": EXT + 0.6, "y": C.ROOF * H + 0.3, "z": 0.0}, {"x": EXT - 4.5, "y": C.ROOF * H, "z": 0.0}],
	})

# ---- outside: sky, distant city lights, stars, moon ------------------------------------------------
const SKY_SHADER := """shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled, shadows_disabled;
uniform float flash = 0.0;   // lightning, 0..1 (main.gd updateWeather)
uniform vec3 boltDir = vec3(1.0, 0.3, 0.0);   // where the bolt is: the clouds there light up most
varying vec3 vp;
void vertex() { vp = VERTEX; }
float skyHash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float skyNoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(skyHash(i), skyHash(i + vec2(1, 0)), f.x), mix(skyHash(i + vec2(0, 1)), skyHash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float s = 0.0, a = 0.5;
	for (int i = 0; i < 5; i++) { s += a * skyNoise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
	return s;
}
void fragment() {
	vec3 d = normalize(vp);
	float h = d.y;
	// a heavy storm deck right over the city: thick, low, near-black billows rolling past on the wind,
	// their rounded undersides picked out in cold dark grey. No glow on the horizon: out there the
	// cloud base comes down into walls of rain and everything ends in darkness.
	vec2 wind = vec2(TIME * 0.012, TIME * 0.005);   // a slow, heavy drift
	vec2 uv = d.xz / max(h + 0.22, 0.08) * 0.85;
	vec2 q = vec2(fbm(uv + wind), fbm(uv + vec2(5.2, 1.3) - wind * 0.7));
	float cl = fbm(uv * 1.5 + q * 1.6 + wind * 1.4);
	// billows: rounded lobes, dark in their middle, lighter at the rims where they bulge down
	float lobe = fbm(uv * 4.0 + q * 2.0 - wind * 2.0);
	float rim = smoothstep(0.42, 0.55, lobe) * (1.0 - smoothstep(0.55, 0.75, lobe));
	float dens = smoothstep(0.25, 0.6, cl);
	vec3 c = mix(vec3(0.022, 0.024, 0.03), vec3(0.003, 0.0035, 0.005), dens);
	c += vec3(0.016, 0.018, 0.022) * rim * (1.0 - 0.5 * dens);
	c *= 1.0 - 0.6 * smoothstep(0.05, 0.6, h);   // overhead, the thickest part of the storm: black
	// the horizon: rain walls, a flat dark grey that swallows the deck's detail
	float hz = 1.0 - smoothstep(-0.05, 0.16, h);
	float az = atan(d.z, d.x);
	float cur = skyNoise(vec2(az * 22.0 + TIME * 0.02, 0.5)) * skyNoise(vec2(az * 6.0 - TIME * 0.008, 3.0));
	c = mix(c, vec3(0.008, 0.009, 0.011) + vec3(0.006) * smoothstep(0.2, 0.7, cur), hz * 0.85);
	// lightning: the whole deck flickers, the clouds around the bolt blaze, thin cloud brightest
	float near = pow(max(dot(d, normalize(boltDir)), 0.0), 5.0);
	float lift = 0.035 + near * 1.3;
	c += vec3(0.6, 0.66, 0.85) * flash * lift * (0.35 + 0.65 * (1.0 - dens * 0.7)) * smoothstep(-0.05, 0.12, h);
	ALBEDO = c;
}
"""
static var skyMat: ShaderMaterial = null   # the sky sphere's material (its flash uniform)

## Adds the sky sphere (r 1900: the camera's far plane must reach it), 5000 distant city lights,
## under an overcast stormy sky to `scene`. Nodes are named Sky and CityLights.
static func buildOutside(scene: Node3D) -> void:
	# the storm sky: a near-black cloud deck, no glow on the horizon
	var sh := Shader.new(); sh.code = SKY_SHADER
	skyMat = ShaderMaterial.new(); skyMat.shader = sh
	skyMat.render_priority = -1
	var sky := Geo.mesh_node(Geo.sphere(1900, 32, 16), skyMat)
	sky.name = "Sky"
	sky.extra_cull_margin = 16384
	scene.add_child(sky)
	# city lights far away, stars and the moon
	var N := 5000
	var pos := PackedVector3Array(); pos.resize(N)
	var col := PackedColorArray(); col.resize(N)
	for i in N:
		var a := randf() * PI * 2
		var r := 1150 + pow(randf(), 0.6) * 700
		var y := C.H + (randf() * 90 if randf() < 0.3 else 0.0)
		pos[i] = Vector3(cos(a) * r, y, sin(a) * r)
		var warm := randf() < 0.7
		col[i] = Color(1, 0.75, 0.45) if warm else Color(0.6, 0.8, 1)
	var lights := _points(pos, col, pointsMat({"size": 2.4, "vertexColors": true, "sizeAttenuation": true, "fog": false, "transparent": true, "opacity": 0.85, "map": Tex.glowTexture(), "blending": "additive"}))
	lights.name = "CityLights"
	scene.add_child(lights)
	# a stormy night: no stars, no moon, just the cloud deck (the sky shader)
