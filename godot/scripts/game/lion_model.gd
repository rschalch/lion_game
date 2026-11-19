class_name LionModel
extends RefCounted
## Procedural male lion, ported from src/lionModel.js: sculpted body, strand mane, fangs,
## claws, broken collar chain. Facing +z, feet on y = 0. Returns the joints the AI animates:
## {root, torso, neck, head, jaw, ears, legs: [{hip, knee, ankle, front, side}], tail, claws,
##  chain, chainLinks, eyeMat, eyeSpriteMat, eyeSprites}. All joints are Node3D groups with
## Three's XYZ Euler order, so the lion's procedural animation sets the same rotations.

static var rng: Mulberry = null
static func R(a: float, b: float) -> float: return a + rng.next() * (b - a)

static func furTexture() -> Texture2D:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color8(0xd8, 0xd0, 0xc4))
	for i in 5000:
		var x := randf() * 256
		var y := randf() * 256
		var l := 3 + randf() * 7
		var v := 150 + randf() * 105
		var col := Color(v / 255.0, v * 0.95 / 255.0, v * 0.88 / 255.0)
		var lw := 0.6 + randf()
		var a := 0.55 * minf(1.0, lw)
		var ex := x + (randf() - 0.5) * 2
		var steps := int(ceil(l))
		for s in steps + 1:
			var t := float(s) / steps
			var px := int(x + (ex - x) * t)
			var py := int(y + l * t)
			if px < 0 or py < 0 or px >= 256 or py >= 256: continue
			img.set_pixel(px, py, img.get_pixel(px, py).lerp(col, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## piecewise-linear curve through [u, v] keys (smoothstepped between keys)
static func curve(keys: Array) -> Callable:
	return func(u: float) -> float:
		if u <= keys[0][0]: return keys[0][1]
		for i in range(1, keys.size()):
			if u <= keys[i][0]:
				var u0: float = keys[i - 1][0]
				var v0: float = keys[i - 1][1]
				var u1: float = keys[i][0]
				var v1: float = keys[i][1]
				var k := (u - u0) / (u1 - u0)
				var s := k * k * (3 - 2 * k)
				return v0 + (v1 - v0) * s
		return keys[keys.size() - 1][1]

## linear-space colour, like THREE.Color with colour management
static func lin(hex: int) -> Color: return Mat.col(hex).srgb_to_linear()

## colour each vertex: darker on top, pale belly, optional tint function extra(c, x, y, z) -> Color
static func paint(g: Geo, base: int, belly: int, back: int, extra = null) -> Geo:
	var cb := lin(belly)
	var ck := lin(back)
	var c0 := lin(base)
	var n := g.verts.size()
	g.colors.resize(n)
	for i in n:
		var ny := g.norms[i].y
		var c := c0
		if ny < 0: c = c.lerp(cb, minf(1, -ny * 1.3))
		else: c = c.lerp(ck, ny * 0.6)
		var j := 0.92 + rng.next() * 0.16
		c = Color(c.r * j, c.g * j, c.b * j)
		if extra != null:
			var p := g.verts[i]
			c = extra.call(c, p.x, p.y, p.z)
		g.colors[i] = c
	return g

static func colorAll(g: Geo, color: int) -> Geo:
	var c := lin(color)
	g.colors.resize(g.verts.size())
	g.colors.fill(c)
	return g

# Three geometry ops as transforms (applied in order: later ops multiply on the left)
static func S(x: float, y: float, z: float) -> Transform3D: return Transform3D(Basis.from_scale(Vector3(x, y, z)), Vector3.ZERO)
static func T(x: float, y: float, z: float) -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(x, y, z))
static func RX(a: float) -> Transform3D: return Transform3D(Basis(Vector3.RIGHT, a), Vector3.ZERO)
static func RY(a: float) -> Transform3D: return Transform3D(Basis(Vector3.UP, a), Vector3.ZERO)
static func RZ(a: float) -> Transform3D: return Transform3D(Basis(Vector3.BACK, a), Vector3.ZERO)

static func ellipsoid(rx: float, ry: float, rz: float, w: int = 20, h: int = 14) -> Geo:
	return Geo.sphere(1, w, h).transformed(S(rx, ry, rz))

## ConeGeometry(r, len, radial, 1) as a scaled unit cone (keeps Geo's cache small)
static func cone(r: float, len: float, radial: int) -> Geo:
	return Geo.cone(1, 1, radial, 1).transformed(S(r, len, r))

static func _arc(dir: Vector3) -> Basis:
	var d := dir.normalized()
	if d.dot(Vector3.UP) < -0.999999: return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(Vector3.UP, d))

## cone strand from base point along dir
static func strand(base: Vector3, dir: Vector3, len: float, r: float) -> Geo:
	var t := T(base.x, base.y, base.z) * Transform3D(_arc(dir), Vector3.ZERO) * T(0, len / 2, 0)
	return cone(r, len, 5).transformed(t)

static func buildLionModel() -> Dictionary:
	if rng == null: rng = Mulberry.new(7)
	var fur := furTexture()
	var furMat := Mat.std({"map": fur, "vertexColors": true, "roughness": 0.95, "repeat": Vector2(3, 3)})
	var maneMat := Mat.std({"vertexColors": true, "roughness": 1, "flatShading": true})
	for m in [furMat, maneMat]: m.vertex_color_is_srgb = false # colours are computed in linear space
	var dark := Mat.std({"color": 0x150d09, "roughness": 0.7})
	var mouthMat := Mat.std({"color": 0x4a0d0d, "roughness": 0.6})
	var tongueMat := Mat.std({"color": 0x5a181c, "roughness": 0.45})
	var ivory := Mat.std({"color": 0xe8dcc0, "roughness": 0.35})
	var clawMat := Mat.std({"color": 0x2a2420, "roughness": 0.4})
	var eyeMat := Mat.std({"color": 0x4a3008, "emissive": 0xb0d040, "emissiveIntensity": 0.3, "roughness": 0.15})
	var steel := Mat.std({"color": 0x5c5f66, "metalness": 0.85, "roughness": 0.35})
	var leather := Mat.std({"color": 0x24170f, "roughness": 0.8})

	var parts := {} # group -> {mat -> Geo}
	var order := [] # groups in insertion order
	var add := func(group: Node3D, mat: Material, g: Geo) -> void:
		if not parts.has(group): parts[group] = {}; order.append(group)
		var m: Dictionary = parts[group]
		if not m.has(mat): m[mat] = Geo.new()
		m[mat].append_geo(g)
	var TAWNY := 0x86643f
	var BELLY := 0xb39a74
	var BACK := 0x5e4429

	var root := Geo.group(); root.scale = Vector3.ONE * 1.584 # ~58% bigger than a real lion: ~5.2 m nose to tail tip
	root.name = "Lion"
	var torso := Geo.group(); torso.position.y = 0.98; root.add_child(torso)

	# ---- body: sculpted ellipsoid (heavy shoulders, deep chest, tucked waist)
	if true:
		var L := 0.92
		var W := curve([[-1, 0.12], [-0.7, 0.28], [-0.15, 0.24], [0.45, 0.33], [0.85, 0.28], [1, 0.12]])
		var TT := curve([[-1, 0.1], [-0.65, 0.3], [-0.1, 0.27], [0.5, 0.37], [0.9, 0.3], [1, 0.1]])
		var Bc := curve([[-1, 0.12], [-0.65, 0.3], [-0.15, 0.19], [0.45, 0.46], [0.9, 0.36], [1, 0.1]])
		var g := Geo.sphere(1, 32, 22).duplicate_geo()
		for i in g.verts.size():
			var p := g.verts[i]
			var x := p.x
			var y := p.y
			var z := p.z
			var yy: float = y * TT.call(z) if y >= 0 else y * Bc.call(z)
			# spine ridge + shoulder blades
			if y > 0.6: yy += 0.025 * maxf(0, 1 - absf(x) * 6)
			var sb := exp(-pow(z - 0.5, 2) / 0.012) * exp(-pow(absf(x) - 0.45, 2) / 0.03)
			if y > 0.2: yy += 0.06 * sb
			g.verts[i] = Vector3(x * W.call(z), yy, z * L)
		g.compute_normals()
		add.call(torso, furMat, paint(g, TAWNY, BELLY, BACK))

	# ---- neck + head
	var neck := Geo.group(); neck.position = Vector3(0, 0.16, 0.72); torso.add_child(neck)
	add.call(neck, furMat, paint(ellipsoid(0.23, 0.27, 0.36).transformed(T(0, 0.07, 0.22)), TAWNY, BELLY, BACK))
	var head := Geo.group(); head.position = Vector3(0, 0.16, 0.56); neck.add_child(head)
	if true:
		# skull: broad, flat-topped
		var g := Geo.sphere(1, 24, 18).duplicate_geo()
		for i in g.verts.size():
			var p := g.verts[i]
			var y := p.y
			if y > 0.5: y = 0.5 + (y - 0.5) * 0.5
			g.verts[i] = Vector3(p.x * 0.2, y * 0.175, p.z * 0.25 + (0.0 if p.z > 0 else p.z * 0.03))
		g.compute_normals()
		add.call(head, furMat, paint(g, TAWNY, BELLY, BACK))
		# heavy brow ridges -> permanent frown
		for sx in [-1, 1]:
			var b := ellipsoid(0.08, 0.022, 0.05).transformed(T(sx * 0.085, 0.07, 0.2) * RX(-0.3) * RZ(sx * 0.4))
			add.call(head, furMat, paint(b, BACK, TAWNY, 0x4d3218))
			var ch := ellipsoid(0.05, 0.075, 0.11).transformed(T(sx * 0.12, -0.07, 0.15)) # cheeks
			add.call(head, furMat, paint(ch, TAWNY, BELLY, TAWNY))
		# muzzle with blood stains around the mouth
		var bloodC := lin(0x3a0806)
		var blood := func(c: Color, x: float, y: float, z: float) -> Color:
			if y < -0.07 and z > 0.25: return c.lerp(bloodC, 0.55 * randf() + 0.2)
			return c
		var mz := ellipsoid(0.125, 0.115, 0.15).transformed(T(0, -0.065, 0.26))
		add.call(head, furMat, paint(mz, 0xb48c5a, BELLY, 0x8a6236, blood))
		for sx in [-1, 1]:
			var wp := ellipsoid(0.055, 0.05, 0.05).transformed(T(sx * 0.045, -0.095, 0.365))
			add.call(head, furMat, paint(wp, 0xb8a07c, 0xb09878, 0xa88e6a, blood))
		# nose leather + bridge
		add.call(head, dark, ellipsoid(0.05, 0.028, 0.03).transformed(T(0, -0.03, 0.418)))
		var br := ellipsoid(0.05, 0.035, 0.16).transformed(T(0, 0.02, 0.31))
		add.call(head, furMat, paint(br, 0x7a5228, 0x7a5228, 0x6a4420))
		# upper fangs + teeth row
		for sx in [-1, 1]:
			add.call(head, ivory, cone(0.014, 0.085, 6).transformed(T(sx * 0.05, -0.17, 0.37) * RX(PI)))
			for k in 3:
				add.call(head, ivory, cone(0.008, 0.03, 4).transformed(T(sx * (0.06 + k * 0.012), -0.155, 0.33 - k * 0.04) * RX(PI)))
		add.call(head, mouthMat, ellipsoid(0.095, 0.04, 0.14).transformed(T(0, -0.13, 0.25)))
		# eye sockets (dark) + whisker dots
		for sx in [-1, 1]:
			add.call(head, dark, ellipsoid(0.04, 0.024, 0.02).transformed(T(sx * 0.092, 0.035, 0.212)))
			# scar across the left eye
			if sx < 0: add.call(head, mouthMat, Geo.box(0.012, 0.13, 0.01).transformed(T(-0.1, 0.04, 0.232) * RZ(0.4)))
	# ears as separate groups so they can flatten
	var ears := []
	for sx in [-1, 1]:
		var eg := Geo.group(); eg.position = Vector3(sx * 0.13, 0.12, -0.06); head.add_child(eg)
		var e := Geo.cylinder(0.04, 0.04, 0.02, 12, 1, false, -PI / 2, PI).transformed(S(1, 0.75 if sx < 0 else 1.0, 1) * RX(-PI / 2))
		add.call(eg, furMat, paint(e, 0x3a2614, 0x6a4a2a, 0x24170c))
		ears.append(eg)
	# jaw
	var jaw := Geo.group(); jaw.position = Vector3(0, -0.12, 0.1); head.add_child(jaw)
	if true:
		var jawBlood := lin(0x3a0806)
		var lj := ellipsoid(0.1, 0.045, 0.17).transformed(T(0, -0.03, 0.15))
		add.call(jaw, furMat, paint(lj, 0xcab48e, 0xd8c6a4, 0xb08a5a, func(c: Color, x: float, y: float, z: float) -> Color:
			return c.lerp(jawBlood, 0.4) if z > 0.15 else c))
		add.call(jaw, tongueMat, ellipsoid(0.055, 0.012, 0.11).transformed(T(0, 0.0, 0.13)))
		for sx in [-1, 1]:
			add.call(jaw, ivory, cone(0.012, 0.065, 6).transformed(T(sx * 0.045, 0.03, 0.27)))
			for k in 3: add.call(jaw, ivory, cone(0.007, 0.025, 4).transformed(T(sx * (0.055 + k * 0.008), 0.02, 0.23 - k * 0.04)))
	# eyes
	for sx in [-1, 1]:
		add.call(head, eyeMat, Geo.sphere(0.019, 10, 8).transformed(T(sx * 0.092, 0.035, 0.218) * S(1.2, 0.75, 0.6)))
		add.call(head, dark, Geo.sphere(0.012, 8, 6).transformed(T(sx * 0.092, 0.035, 0.229) * S(0.6, 1, 0.5)))
	var eyeSprites := []
	var eyeSpriteMat := StandardMaterial3D.new()
	eyeSpriteMat.albedo_texture = Tex.glowTexture()
	eyeSpriteMat.albedo_color = Color(Mat.col(0xd8ff7a), 0.0)
	eyeSpriteMat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	eyeSpriteMat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	eyeSpriteMat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eyeSpriteMat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	eyeSpriteMat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	eyeSpriteMat.billboard_keep_scale = true
	eyeSpriteMat.disable_fog = true
	var quad := QuadMesh.new(); quad.size = Vector2(1, 1)
	for sx in [-1, 1]:
		var s := MeshInstance3D.new()
		s.mesh = quad; s.material_override = eyeSpriteMat
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.position = Vector3(sx * 0.095, 0.03, 0.26); s.scale = Vector3.ONE * 0.2
		head.add_child(s); eyeSprites.append(s)

	# ---- mane: hundreds of strands, dark core, shaggy and ragged
	var maneCols := [0x2a170b, 0x3a2210, 0x1a0f08, 0x4a2c14, 0x5c3a1c, 0x231409]
	var maneStrand := func(group: Node3D, base: Vector3, dir: Vector3, len: float, r: float, tint = null) -> void:
		var col: int = tint if tint != null else maneCols[int(floor(rng.next() * maneCols.size()))]
		add.call(group, maneMat, colorAll(strand(base, dir, len, r), col))
	# solid shaggy mass under the strands so the mane reads as a volume, not spikes
	if true:
		var g := Geo.icosahedron(1, 4).duplicate_geo()
		for i in g.verts.size():
			var p := g.verts[i]
			var x := p.x
			var y := p.y
			var z := p.z
			var k := 1 + 0.16 * sin(x * 11 + y * 7) * cos(z * 9 - y * 5) + 0.08 * sin(x * 23 + z * 19)
			g.verts[i] = Vector3(x * 0.4 * k, y * 0.43 * k + (y * 0.08 if y < 0 else 0.0), z * 0.42 * k)
		g.compute_normals()
		g = g.transformed(T(0, 0.08, 0.2))
		g.colors.resize(g.verts.size())
		for i in g.verts.size(): g.colors[i] = lin(maneCols[int(floor(rng.next() * 4))])
		add.call(neck, maneMat, g)
	# layered tufts lying back over the mass (outward + backward + down), dark core, lighter tips
	for i in 520:
		var a := rng.next() * PI * 2
		var zz := R(-0.12, 0.5)
		var rr := 0.36 + 0.04 * sin(a * 3) - maxf(0, zz - 0.35) * 0.6
		var bx := cos(a) * rr
		var by := 0.08 + sin(a) * rr * 1.08
		var out := Vector3(cos(a), sin(a), 0)
		var dir := out * 0.55 + Vector3(0, -0.3, -1) + Vector3(R(-0.2, 0.2), R(-0.2, 0.2), R(-0.1, 0.1))
		if sin(a) < -0.4: dir = Vector3(R(-0.2, 0.2), -1, R(-0.4, 0)) # throat/chest fringe hangs
		var len := R(0.14, 0.3) * (1.4 if sin(a) < -0.4 else 1.0)
		var rad := R(0.06, 0.095)
		maneStrand.call(neck, Vector3(bx, by, zz), dir, len, rad, 0x6a4422 if rng.next() < 0.25 else null)
	# ruff framing the face: short, swept back
	for i in 160:
		var a := rng.next() * PI * 2
		var rr := R(0.2, 0.24)
		var bx := cos(a) * rr * 1.1
		var by := sin(a) * rr - 0.03
		if by < -0.13 and absf(bx) < 0.13: continue # keep the chin clear
		var dir := Vector3(cos(a) * 0.6, sin(a) * 0.5 - 0.15, -1)
		var bz := R(-0.04, 0.06)
		var len := R(0.1, 0.2)
		var rad := R(0.045, 0.07)
		maneStrand.call(head, Vector3(bx, by, bz), dir, len, rad, 0x7a5028 if i % 3 == 0 else null)
	# chest + belly fringe
	for i in 70:
		var z := R(0.35, 0.9)
		var x := R(-0.22, 0.22)
		var d := Vector3(R(-0.2, 0.2), -1, R(-0.4, 0.1))
		var len := R(0.15, 0.32)
		var rad := R(0.04, 0.06)
		maneStrand.call(torso, Vector3(x, -0.3 - (z - 0.35) * 0.12, z), d, len, rad)
	for i in 40:
		var z := R(-0.5, 0.3)
		var x := R(-0.16, 0.16)
		var d := Vector3(R(-0.3, 0.3), -1, -0.3)
		var len := R(0.08, 0.18)
		var rad := R(0.03, 0.045)
		maneStrand.call(torso, Vector3(x, -0.2 - (z + 0.5) * 0.05, z), d, len, rad, 0x5c3a1c)

	# ---- broken collar + dangling chain from the cage
	add.call(neck, leather, Geo.torus(0.27, 0.025, 6, 20).transformed(T(0, 0.06, 0.25) * S(1, 1.15, 1)))
	var chain := Geo.group(); chain.position = Vector3(0, -0.24, 0.3); neck.add_child(chain)
	var chainLinks := []
	var par: Node3D = chain
	for i in 6:
		var lg := Geo.group(); lg.position.y = 0.0 if i == 0 else -0.07; par.add_child(lg)
		var l := Geo.torus(0.03, 0.009, 5, 10).transformed(S(1, 1.4, 1))
		if i % 2: l = l.transformed(RY(PI / 2))
		add.call(lg, steel, l.transformed(T(0, -0.035, 0)))
		chainLinks.append(lg); par = lg

	# ---- legs: shoulder/hip -> elbow/stifle -> wrist/hock -> paw (with claws)
	var limb := func(group: Node3D, a: Vector3, b: Vector3, r0: float, r1: float, mat: Material = furMat, color: int = TAWNY) -> void:
		var d := b - a
		var len := d.length()
		var g := Geo.cylinder(r1, r0, len, 12, 1).transformed(T(a.x, a.y, a.z) * Transform3D(_arc(d), Vector3.ZERO) * T(0, len / 2, 0))
		add.call(group, mat, paint(g, color, BELLY, BACK))
	var claws := []
	var paw := func(group: Node3D) -> void:
		var p := ellipsoid(0.105, 0.06, 0.14).transformed(T(0, -0.005, 0.05))
		add.call(group, furMat, paint(p, 0x7a5c3a, 0x8a6c48, 0x6a4e30))
		var cg := Geo.group(); cg.position = Vector3(0, -0.03, 0.15); group.add_child(cg)
		for k in 4:
			var x := (k - 1.5) * 0.045
			var toe := ellipsoid(0.026, 0.026, 0.03).transformed(T(x, -0.02, 0.13))
			add.call(group, furMat, paint(toe, 0x6e5234, 0x7a5c3a, 0x5e4429))
			add.call(cg, clawMat, cone(0.01, 0.06, 5).transformed(T(x, -0.015, 0.035) * RX(PI / 2 + 0.6)))
		cg.scale = Vector3.ONE * 0.4; claws.append(cg)
	var legs := []
	for sx in [-1, 1]:
		# front
		var hip := Geo.group(); hip.position = Vector3(sx * 0.2, 0.1, 0.56); torso.add_child(hip)
		add.call(hip, furMat, paint(ellipsoid(0.15, 0.32, 0.19).transformed(T(0, -0.2, 0.02)), TAWNY, BELLY, BACK))
		var knee := Geo.group(); knee.position = Vector3(0, -0.5, -0.03); hip.add_child(knee)
		limb.call(knee, Vector3(0, 0.05, 0), Vector3(0, -0.42, 0.01), 0.11, 0.08)
		var ankle := Geo.group(); ankle.position = Vector3(0, -0.44, 0.01); knee.add_child(ankle)
		paw.call(ankle)
		legs.append({"hip": hip, "knee": knee, "ankle": ankle, "front": true, "side": sx})
	for sx in [-1, 1]:
		# rear: big haunch, stifle forward, hock back
		var hip := Geo.group(); hip.position = Vector3(sx * 0.19, 0.08, -0.6); torso.add_child(hip)
		add.call(hip, furMat, paint(ellipsoid(0.16, 0.34, 0.25).transformed(T(0, -0.16, 0.04) * RX(-0.25)), TAWNY, BELLY, BACK))
		var knee := Geo.group(); knee.position = Vector3(0, -0.42, 0.13); hip.add_child(knee)
		limb.call(knee, Vector3(0, 0.04, 0.02), Vector3(0, -0.36, -0.2), 0.1, 0.065)
		var ankle := Geo.group(); ankle.position = Vector3(0, -0.36, -0.2); knee.add_child(ankle)
		limb.call(ankle, Vector3(0, 0.02, 0), Vector3(0, -0.26, 0.03), 0.06, 0.055)
		var foot := Geo.group(); foot.position = Vector3(0, -0.28, 0.03); ankle.add_child(foot)
		paw.call(foot)
		legs.append({"hip": hip, "knee": knee, "ankle": ankle, "front": false, "side": sx})

	# ---- tail: long, tapering, black tuft
	var tail := []
	par = torso
	for i in 11:
		var seg := Geo.group(); seg.position = Vector3(0, 0.18 if i == 0 else 0.0, -0.86 if i == 0 else -0.1); par.add_child(seg)
		var r := 0.05 - i * 0.0028
		limb.call(seg, Vector3.ZERO, Vector3(0, 0, -0.11), r, r - 0.003, furMat, 0x5a3a1a if i > 8 else TAWNY)
		tail.append(seg); par = seg
	for i in 26:
		var d := Vector3(R(-0.5, 0.5), R(-0.5, 0.5), -1)
		var len := R(0.09, 0.17)
		var rad := R(0.025, 0.04)
		maneStrand.call(par, Vector3(0, 0, -0.08), d, len, rad, 0x120a05)

	# ---- merge per group/material
	for group in order:
		var mats: Dictionary = parts[group]
		for mat in mats:
			var g: Geo = mats[mat]
			if mat == maneMat: g = g.flat() # flatShading
			var mesh := Geo.mesh_node(g, mat)
			Geo.set_cast(mesh)
			group.add_child(mesh)
	return {"root": root, "torso": torso, "neck": neck, "head": head, "jaw": jaw, "ears": ears, "legs": legs, "tail": tail,
		"claws": claws, "chain": chain, "chainLinks": chainLinks, "eyeMat": eyeMat, "eyeSpriteMat": eyeSpriteMat, "eyeSprites": eyeSprites}
