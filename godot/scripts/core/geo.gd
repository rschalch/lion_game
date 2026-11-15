class_name Geo
extends RefCounted
## Geometry data with the same parameters and vertex layouts as the Three.js primitives the
## browser version uses (BoxGeometry, PlaneGeometry, CylinderGeometry, ...), so ported code
## keeps its numbers. Triangles are stored in Godot's winding (clockwise front faces).
## A Geo is immutable once built and may be shared; transformed()/merged copies are new Geos.

var verts := PackedVector3Array()
var norms := PackedVector3Array()
var uvs := PackedVector2Array()
var idx := PackedInt32Array()
var colors := PackedColorArray()   # optional, per vertex
var _mesh: ArrayMesh = null

# ----------------------------------------------------------------------------------- basics
## Add a triangle given in Three.js (counter-clockwise) order.
func tri3(a: int, b: int, c: int) -> void:
	idx.append(a); idx.append(c); idx.append(b)

func vcount() -> int: return verts.size()

func duplicate_geo() -> Geo:
	var g := Geo.new()
	g.verts = verts.duplicate(); g.norms = norms.duplicate(); g.uvs = uvs.duplicate()
	g.idx = idx.duplicate(); g.colors = colors.duplicate()
	return g

func scaleUV(su: float, sv: float) -> Geo:
	var g := duplicate_geo()
	for i in g.uvs.size(): g.uvs[i] = Vector2(g.uvs[i].x * su, g.uvs[i].y * sv)
	return g

func transformed(t: Transform3D) -> Geo:
	var g := Geo.new()
	g.verts = t * verts
	var nb := Transform3D(t.basis.inverse().transposed(), Vector3.ZERO)
	g.norms = nb * norms
	if not t.basis.is_conformal() or absf(t.basis.get_scale().x - 1.0) > 1e-4:
		for i in g.norms.size(): g.norms[i] = g.norms[i].normalized()
	g.uvs = uvs; g.idx = idx; g.colors = colors
	if t.basis.determinant() < 0:   # mirrored: flip winding
		g.idx = idx.duplicate()
		for i in range(0, g.idx.size(), 3):
			var tmp := g.idx[i + 1]; g.idx[i + 1] = g.idx[i + 2]; g.idx[i + 2] = tmp
	return g

## Face-normal (flat-shaded) copy: every triangle gets its own vertices.
func flat() -> Geo:
	var g := Geo.new()
	for i in range(0, idx.size(), 3):
		var a := verts[idx[i]]
		var b := verts[idx[i + 1]]
		var c := verts[idx[i + 2]]
		var n := (c - a).cross(b - a).normalized()   # clockwise front faces
		for k in 3:
			var vi := idx[i + k]
			g.verts.append(verts[vi]); g.norms.append(n)
			g.uvs.append(uvs[vi] if vi < uvs.size() else Vector2.ZERO)
			if colors.size(): g.colors.append(colors[vi])
			g.idx.append(g.verts.size() - 1)
	return g

func append_geo(o: Geo) -> void:
	var off := verts.size()
	verts.append_array(o.verts); norms.append_array(o.norms)
	if o.uvs.size() == o.verts.size(): uvs.append_array(o.uvs)
	else:
		for i in o.verts.size(): uvs.append(Vector2.ZERO)
	if colors.size() or o.colors.size():
		while colors.size() < off: colors.append(Color.WHITE)
		if o.colors.size(): colors.append_array(o.colors)
		else:
			for i in o.verts.size(): colors.append(Color.WHITE)
	var n := o.idx.size()
	var base := idx.size()
	idx.resize(base + n)
	for i in n: idx[base + i] = o.idx[i] + off

## Per-vertex tangents for normal mapping (Godot layout: 4 floats per vertex).
func tangents() -> PackedFloat32Array:
	var n := verts.size()
	var tan1 := PackedVector3Array(); tan1.resize(n)
	var tan2 := PackedVector3Array(); tan2.resize(n)
	for i in range(0, idx.size(), 3):
		var i1 := idx[i]; var i2 := idx[i + 1]; var i3 := idx[i + 2]
		var e1 := verts[i2] - verts[i1]
		var e2 := verts[i3] - verts[i1]
		var d1 := uvs[i2] - uvs[i1]
		var d2 := uvs[i3] - uvs[i1]
		var r := d1.x * d2.y - d2.x * d1.y
		if absf(r) < 1e-12: continue
		r = 1.0 / r
		var sd := (e1 * d2.y - e2 * d1.y) * r
		var td := (e2 * d1.x - e1 * d2.x) * r
		for k in [i1, i2, i3]:
			tan1[k] += sd; tan2[k] += td
	var out := PackedFloat32Array(); out.resize(n * 4)
	for i in n:
		var nn := norms[i]
		var t := tan1[i] - nn * nn.dot(tan1[i])
		if t.length_squared() < 1e-12: t = nn.cross(Vector3.UP if absf(nn.y) < 0.9 else Vector3.RIGHT)
		t = t.normalized()
		var w := -1.0 if nn.cross(t).dot(tan2[i]) < 0.0 else 1.0
		out[i * 4] = t.x; out[i * 4 + 1] = t.y; out[i * 4 + 2] = t.z; out[i * 4 + 3] = w
	return out

func to_arrays(with_tangents: bool = false) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = norms
	if uvs.size() == verts.size(): a[Mesh.ARRAY_TEX_UV] = uvs
	if colors.size() == verts.size(): a[Mesh.ARRAY_COLOR] = colors
	if with_tangents and uvs.size() == verts.size(): a[Mesh.ARRAY_TANGENT] = tangents()
	a[Mesh.ARRAY_INDEX] = idx
	return a

## Cached ArrayMesh (no material: set material_override on the instance).
func mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = ArrayMesh.new()
		if idx.size() > 0: _mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays(true))
	return _mesh

# ----------------------------------------------------------------------------------- nodes
## A MeshInstance3D like `new THREE.Mesh(geo, mat)`: Three's XYZ Euler order, no shadow casting
## (Three's default). FloorBuilder.add() merges it into the floor batches unless it has
## meta "dynamic" = true.
static func mesh_node(g: Geo, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.rotation_order = EULER_ORDER_XYZ
	# the GPU mesh is made when the node enters the tree: most of these are merged into the floor
	# batches by FloorBuilder.add() and freed first (P7: ~1,500 meshes built for nothing)
	m.tree_entered.connect(func(): if m.mesh == null: m.mesh = g.mesh(), CONNECT_ONE_SHOT)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_meta("geo", g)
	return m

static func group() -> Node3D:
	var n := Node3D.new()
	n.rotation_order = EULER_ORDER_XYZ
	return n

static func set_cast(m: GeometryInstance3D, on: bool = true) -> GeometryInstance3D:
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m

# ----------------------------------------------------------------------------------- primitives
static var _cache := {}
static func _cached(key: String, maker: Callable) -> Geo:
	if not _cache.has(key): _cache[key] = maker.call()
	return _cache[key]

static func box(w: float, h: float, d: float) -> Geo:
	return _cached("box|%.3f|%.3f|%.3f" % [w, h, d], func(): return _box(w, h, d))

static func _box(w: float, h: float, d: float) -> Geo:
	var g := Geo.new()
	# (u, v, w axes, udir, vdir, width, height, depth) exactly like Three's BoxGeometry.buildPlane
	_box_plane(g, 2, 1, 0, -1, -1, d, h, w)
	_box_plane(g, 2, 1, 0, 1, -1, d, h, -w)
	_box_plane(g, 0, 2, 1, 1, 1, w, d, h)
	_box_plane(g, 0, 2, 1, 1, -1, w, d, -h)
	_box_plane(g, 0, 1, 2, 1, -1, w, h, d)
	_box_plane(g, 0, 1, 2, -1, -1, w, h, -d)
	return g

static func _box_plane(g: Geo, u: int, v: int, ww: int, udir: float, vdir: float, width: float, height: float, depth: float) -> void:
	var off := g.verts.size()
	for iy in 2:
		var y := iy * height - height / 2.0
		for ix in 2:
			var x := ix * width - width / 2.0
			var p := Vector3.ZERO
			p[u] = x * udir; p[v] = y * vdir; p[ww] = depth / 2.0
			var n := Vector3.ZERO
			n[ww] = 1.0 if depth > 0 else -1.0
			g.verts.append(p); g.norms.append(n); g.uvs.append(Vector2(ix, 1 - iy))
	var a := off; var b := off + 2; var c := off + 3; var dd := off + 1
	g.tri3(a, b, dd); g.tri3(b, c, dd)

## PlaneGeometry: in the XY plane facing +Z.
static func plane(w: float, h: float, ws: int = 1, hs: int = 1) -> Geo:
	return _cached("plane|%.3f|%.3f|%d|%d" % [w, h, ws, hs], func():
		var g := Geo.new()
		for iy in hs + 1:
			var y := iy * h / hs - h / 2.0
			for ix in ws + 1:
				var x := ix * w / ws - w / 2.0
				g.verts.append(Vector3(x, -y, 0)); g.norms.append(Vector3(0, 0, 1)); g.uvs.append(Vector2(float(ix) / ws, 1.0 - float(iy) / hs))
		for iy in hs:
			for ix in ws:
				var a := ix + (ws + 1) * iy
				var b := ix + (ws + 1) * (iy + 1)
				var c := (ix + 1) + (ws + 1) * (iy + 1)
				var d := (ix + 1) + (ws + 1) * iy
				g.tri3(a, b, d); g.tri3(b, c, d)
		return g)

static func circle(r: float, seg: int = 32, ts: float = 0.0, tl: float = TAU) -> Geo:
	return _cached("circle|%.3f|%d|%.3f|%.3f" % [r, seg, ts, tl], func():
		var g := Geo.new()
		g.verts.append(Vector3.ZERO); g.norms.append(Vector3(0, 0, 1)); g.uvs.append(Vector2(0.5, 0.5))
		for s in seg + 1:
			var a := ts + float(s) / seg * tl
			var p := Vector3(r * cos(a), r * sin(a), 0)
			g.verts.append(p); g.norms.append(Vector3(0, 0, 1)); g.uvs.append(Vector2((p.x / r + 1) / 2, (p.y / r + 1) / 2))
		for i in range(1, seg + 1): g.tri3(i, i + 1, 0)
		return g)

static func ring(inner: float, outer: float, seg: int = 32, phiSeg: int = 1, ts: float = 0.0, tl: float = TAU) -> Geo:
	return _cached("ring|%.3f|%.3f|%d|%d|%.3f|%.3f" % [inner, outer, seg, phiSeg, ts, tl], func():
		var g := Geo.new()
		for j in phiSeg + 1:
			var radius := inner + j * (outer - inner) / phiSeg
			for i in seg + 1:
				var a := ts + float(i) / seg * tl
				var p := Vector3(radius * cos(a), radius * sin(a), 0)
				g.verts.append(p); g.norms.append(Vector3(0, 0, 1)); g.uvs.append(Vector2((p.x / outer + 1) / 2, (p.y / outer + 1) / 2))
		for j in phiSeg:
			var lvl := j * (seg + 1)
			for i in seg:
				var s := i + lvl
				var a := s; var b := s + seg + 1; var c := s + seg + 2; var d := s + 1
				g.tri3(a, b, d); g.tri3(b, c, d)
		return g)

static func cylinder(rt: float, rb: float, h: float, radial: int = 32, hseg: int = 1, openEnded: bool = false, ts: float = 0.0, tl: float = TAU) -> Geo:
	return _cached("cyl|%.4f|%.4f|%.4f|%d|%d|%s|%.3f|%.3f" % [rt, rb, h, radial, hseg, openEnded, ts, tl], func():
		var g := Geo.new()
		var slope := (rb - rt) / h
		var grid := []
		for y in hseg + 1:
			var row := []
			var v := float(y) / hseg
			var radius := v * (rb - rt) + rt
			for x in radial + 1:
				var u := float(x) / radial
				var th := u * tl + ts
				g.verts.append(Vector3(radius * sin(th), -v * h + h / 2.0, radius * cos(th)))
				g.norms.append(Vector3(sin(th), slope, cos(th)).normalized())
				g.uvs.append(Vector2(u, 1 - v))
				row.append(g.verts.size() - 1)
			grid.append(row)
		for x in radial:
			for y in hseg:
				var a: int = grid[y][x]; var b: int = grid[y + 1][x]; var c: int = grid[y + 1][x + 1]; var d: int = grid[y][x + 1]
				if rt > 0 or y != 0: g.tri3(a, b, d)
				if rb > 0 or y != hseg - 1: g.tri3(b, c, d)
		if not openEnded:
			if rt > 0: _cyl_cap(g, true, rt, h, radial, ts, tl)
			if rb > 0: _cyl_cap(g, false, rb, h, radial, ts, tl)
		return g)

static func _cyl_cap(g: Geo, top: bool, radius: float, h: float, radial: int, ts: float, tl: float) -> void:
	var sign := 1.0 if top else -1.0
	var cstart := g.verts.size()
	for x in range(1, radial + 1):
		g.verts.append(Vector3(0, h / 2.0 * sign, 0)); g.norms.append(Vector3(0, sign, 0)); g.uvs.append(Vector2(0.5, 0.5))
	var cend := g.verts.size()
	for x in radial + 1:
		var u := float(x) / radial
		var th := u * tl + ts
		g.verts.append(Vector3(radius * sin(th), h / 2.0 * sign, radius * cos(th))); g.norms.append(Vector3(0, sign, 0))
		g.uvs.append(Vector2(cos(th) * 0.5 + 0.5, sin(th) * 0.5 * sign + 0.5))
	for x in radial:
		var c := cstart + x
		var i := cend + x
		if top: g.tri3(i, i + 1, c)
		else: g.tri3(i + 1, i, c)

static func cone(r: float, h: float, radial: int = 32, hseg: int = 1, openEnded: bool = false, ts: float = 0.0, tl: float = TAU) -> Geo:
	return cylinder(0, r, h, radial, hseg, openEnded, ts, tl)

static func sphere(r: float, ws: int = 32, hs: int = 16, ps: float = 0.0, pl: float = TAU, ts: float = 0.0, tl: float = PI) -> Geo:
	return _cached("sph|%.4f|%d|%d|%.3f|%.3f|%.3f|%.3f" % [r, ws, hs, ps, pl, ts, tl], func():
		var g := Geo.new()
		var te := minf(ts + tl, PI)
		var grid := []
		for iy in hs + 1:
			var row := []
			var v := float(iy) / hs
			var uoff := 0.0
			if iy == 0 and ts == 0: uoff = 0.5 / ws
			elif iy == hs and te == PI: uoff = -0.5 / ws
			for ix in ws + 1:
				var u := float(ix) / ws
				var p := Vector3(-r * cos(ps + u * pl) * sin(ts + v * tl), r * cos(ts + v * tl), r * sin(ps + u * pl) * sin(ts + v * tl))
				g.verts.append(p); g.norms.append(p.normalized() if p.length() > 0 else Vector3.UP); g.uvs.append(Vector2(u + uoff, 1 - v))
				row.append(g.verts.size() - 1)
			grid.append(row)
		for iy in hs:
			for ix in ws:
				var a: int = grid[iy][ix + 1]; var b: int = grid[iy][ix]; var c: int = grid[iy + 1][ix]; var d: int = grid[iy + 1][ix + 1]
				if iy != 0 or ts > 0: g.tri3(a, b, d)
				if iy != hs - 1 or te < PI: g.tri3(b, c, d)
		return g)

static func torus(R: float, tube: float, radialSeg: int = 12, tubularSeg: int = 48, arc: float = TAU) -> Geo:
	return _cached("tor|%.4f|%.4f|%d|%d|%.3f" % [R, tube, radialSeg, tubularSeg, arc], func():
		var g := Geo.new()
		for j in radialSeg + 1:
			for i in tubularSeg + 1:
				var u := float(i) / tubularSeg * arc
				var v := float(j) / radialSeg * TAU
				var p := Vector3((R + tube * cos(v)) * cos(u), (R + tube * cos(v)) * sin(u), tube * sin(v))
				var c := Vector3(R * cos(u), R * sin(u), 0)
				g.verts.append(p); g.norms.append((p - c).normalized()); g.uvs.append(Vector2(float(i) / tubularSeg, float(j) / radialSeg))
		for j in range(1, radialSeg + 1):
			for i in range(1, tubularSeg + 1):
				var a := (tubularSeg + 1) * j + i - 1
				var b := (tubularSeg + 1) * (j - 1) + i - 1
				var c := (tubularSeg + 1) * (j - 1) + i
				var d := (tubularSeg + 1) * j + i
				g.tri3(a, b, d); g.tri3(b, c, d)
		return g)

## Revolve a profile (x = radius, y = height) around Y, like Three's LatheGeometry.
static func lathe(pts: PackedVector2Array, segments: int = 12, normals2: PackedVector2Array = PackedVector2Array()) -> Geo:
	var g := Geo.new()
	var n := pts.size()
	var nn := normals2
	if nn.size() != n:
		nn = PackedVector2Array(); nn.resize(n)
		for j in n:
			var a := pts[maxi(0, j - 1)]
			var b := pts[mini(n - 1, j + 1)]
			var t := (b - a).normalized()
			nn[j] = Vector2(t.y, -t.x)
	for i in segments + 1:
		var phi := float(i) / segments * TAU
		var s := sin(phi); var c := cos(phi)
		for j in n:
			g.verts.append(Vector3(pts[j].x * s, pts[j].y, pts[j].x * c))
			g.norms.append(Vector3(nn[j].x * s, nn[j].y, nn[j].x * c).normalized())
			g.uvs.append(Vector2(float(i) / segments, float(j) / (n - 1)))
	for i in segments:
		for j in n - 1:
			var base := j + i * n
			var a := base; var b := base + n; var c := base + n + 1; var d := base + 1
			g.tri3(a, b, d); g.tri3(c, d, b)
	return g

static func capsule(r: float, length: float, capSeg: int = 4, radialSeg: int = 8) -> Geo:
	return _cached("cap|%.4f|%.4f|%d|%d" % [r, length, capSeg, radialSeg], func():
		var pts := PackedVector2Array(); var nrm := PackedVector2Array()
		for i in capSeg + 1:
			var a := -PI / 2 + float(i) / capSeg * PI / 2
			pts.append(Vector2(r * cos(a), -length / 2 + r * sin(a))); nrm.append(Vector2(cos(a), sin(a)))
		for i in capSeg + 1:
			var a := float(i) / capSeg * PI / 2
			pts.append(Vector2(r * cos(a), length / 2 + r * sin(a))); nrm.append(Vector2(cos(a), sin(a)))
		return lathe(pts, radialSeg, nrm))

static func icosahedron(r: float, detail: int = 0) -> Geo:
	return _cached("ico|%.4f|%d" % [r, detail], func():
		var t := (1.0 + sqrt(5.0)) / 2.0
		var V := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
			Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
		var F := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
			3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
		var g := Geo.new()
		var cols := detail + 1
		for f in range(0, F.size(), 3):
			var a: Vector3 = V[F[f]]; var b: Vector3 = V[F[f + 1]]; var c: Vector3 = V[F[f + 2]]
			var vv := []
			for i in cols + 1:
				var aj := a.lerp(c, float(i) / cols)
				var bj := b.lerp(c, float(i) / cols)
				var rows := cols - i
				var row := []
				for j in rows + 1:
					row.append(aj if (j == 0 and i == cols) else aj.lerp(bj, float(j) / rows) if rows > 0 else aj)
				vv.append(row)
			for i in cols:
				for j in 2 * (cols - i) - 1:
					var k := j / 2
					var tri: Array
					if j % 2 == 0: tri = [vv[i][k + 1], vv[i + 1][k], vv[i][k]]
					else: tri = [vv[i][k + 1], vv[i + 1][k + 1], vv[i + 1][k]]
					var base := g.verts.size()
					var pts := []
					for p in tri: pts.append((p as Vector3).normalized() * r)
					var fn: Vector3 = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
					for p in pts:
						g.verts.append(p)
						g.norms.append(fn if detail == 0 else (p as Vector3).normalized())
						var u := 0.5 + atan2(p.z, -p.x) / TAU
						g.uvs.append(Vector2(u, 0.5 + asin(clampf(p.y / r, -1, 1)) / PI))
					g.tri3(base, base + 1, base + 2)
		return g)

## Extrude a 2D outline (XY, counter-clockwise) along +Z from 0 to depth, like Three's
## ExtrudeGeometry. A bevel (bevelSize/bevelThickness > 0) adds chamfered rims front and back.
static func extrude(outline: PackedVector2Array, depth: float, bevelThickness: float = 0.0, bevelSize: float = 0.0) -> Geo:
	var g := Geo.new()
	var pts := outline
	if Geometry2D.is_polygon_clockwise(pts):
		pts = pts.duplicate(); pts.reverse()
	var inner := pts
	if bevelSize > 0:
		var off := Geometry2D.offset_polygon(pts, -bevelSize, Geometry2D.JOIN_MITER)
		if off.size() > 0:
			inner = off[0]
			if Geometry2D.is_polygon_clockwise(inner): inner.reverse()
	var bt := bevelThickness if bevelSize > 0 else 0.0
	# caps (on the inset outline when bevelled)
	var tris := Geometry2D.triangulate_polygon(inner)
	for side in [0, 1]:
		var z := -bt if side == 0 else depth + bt
		var nz := -1.0 if side == 0 else 1.0
		var base := g.verts.size()
		for p in inner:
			g.verts.append(Vector3(p.x, p.y, z)); g.norms.append(Vector3(0, 0, nz)); g.uvs.append(p)
		for i in range(0, tris.size(), 3):
			if side == 1: g.tri3(base + tris[i], base + tris[i + 1], base + tris[i + 2])
			else: g.tri3(base + tris[i], base + tris[i + 2], base + tris[i + 1])
	# walls: a strip between consecutive rings (inner front -> outer front -> outer back -> inner back)
	var rings := []
	if bt > 0:
		rings = [[_resample(inner, pts), -bt], [pts, 0.0], [pts, depth], [_resample(inner, pts), depth + bt]]
	else:
		rings = [[pts, 0.0], [pts, depth]]
	for k in rings.size() - 1:
		var r0: PackedVector2Array = rings[k][0]; var z0: float = rings[k][1]
		var r1: PackedVector2Array = rings[k + 1][0]; var z1: float = rings[k + 1][1]
		var n := r0.size()
		for i in n:
			var j := (i + 1) % n
			var a := Vector3(r0[i].x, r0[i].y, z0); var b := Vector3(r0[j].x, r0[j].y, z0)
			var c := Vector3(r1[j].x, r1[j].y, z1); var d := Vector3(r1[i].x, r1[i].y, z1)
			var nrm := (b - a).cross(d - a).normalized()
			if nrm.length_squared() < 1e-9: nrm = (c - b).cross(d - b).normalized()
			var base := g.verts.size()
			for p in [a, b, c, d]:
				g.verts.append(p); g.norms.append(nrm)
			var L := (b - a).length()
			g.uvs.append(Vector2(0, z0)); g.uvs.append(Vector2(L, z0)); g.uvs.append(Vector2(L, z1)); g.uvs.append(Vector2(0, z1))
			g.tri3(base, base + 1, base + 2); g.tri3(base, base + 2, base + 3)
	return g

## Match an inset outline to the outer one point for point (nearest inset point per outer point).
static func _resample(inner: PackedVector2Array, outer: PackedVector2Array) -> PackedVector2Array:
	if inner.size() == outer.size(): return inner
	var out := PackedVector2Array()
	for p in outer:
		var best := inner[0]
		for q in inner:
			if q.distance_squared_to(p) < best.distance_squared_to(p): best = q
		out.append(best)
	return out

## Build from Three-style buffers (positions xyz..., optional normals/uvs, CCW index list or null).
static func from_three(pos: PackedFloat32Array, nrm: PackedFloat32Array = PackedFloat32Array(), uv: PackedFloat32Array = PackedFloat32Array(), index: PackedInt32Array = PackedInt32Array()) -> Geo:
	var g := Geo.new()
	var n := pos.size() / 3
	for i in n:
		g.verts.append(Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]))
		g.norms.append(Vector3(nrm[i * 3], nrm[i * 3 + 1], nrm[i * 3 + 2]) if nrm.size() == pos.size() else Vector3.UP)
		g.uvs.append(Vector2(uv[i * 2], uv[i * 2 + 1]) if uv.size() == n * 2 else Vector2.ZERO)
	if index.size():
		for i in range(0, index.size(), 3): g.tri3(index[i], index[i + 1], index[i + 2])
	else:
		for i in range(0, n, 3): g.tri3(i, i + 1, i + 2)
	if nrm.size() != pos.size(): g.compute_normals()
	return g

## Smooth vertex normals from the triangles.
func compute_normals() -> void:
	norms.resize(verts.size())
	norms.fill(Vector3.ZERO)
	for i in range(0, idx.size(), 3):
		var a := verts[idx[i]]; var b := verts[idx[i + 1]]; var c := verts[idx[i + 2]]
		var fn := (c - a).cross(b - a)
		norms[idx[i]] += fn; norms[idx[i + 1]] += fn; norms[idx[i + 2]] += fn
	for i in norms.size(): norms[i] = norms[i].normalized() if norms[i].length_squared() > 0 else Vector3.UP
