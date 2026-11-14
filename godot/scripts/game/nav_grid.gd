class_name NavGrid
extends RefCounted
## Grid navigation for one floor, ported from src/nav.js (class NavGrid).
## Same fields and methods as the JS: blocked / opaque / opaqueLow rasters (PackedByteArray,
## 1 = set), idx/cx/cz/free/lineClear/nearestFree/randomPointNear, build/rebuild, setRegions and
## findPath (A* + string pulling). Path points are Dictionaries {x, z}; findPath returns null
## when there is no path.
##
## Differences from the JS, for speed (GDScript is far slower than V8 on tight loops):
## - Rasters are filled with Image.fill_rect (native) instead of per-cell loops.
## - The A* runs in Godot's native AStarGrid2D (8 directions, no corner cutting, octile
##   heuristic, straight 1 / diagonal sqrt 2 costs, exactly like the JS). The JS's greedier
##   outdoor search (heuristic x 2.2) is done by scaling every outdoor cell's cost by 1 / 2.2,
##   which orders the search identically. Ties may break differently, so paths can differ by a
##   cell here and there; after string pulling they are the same shape.
## - A region search never leaves its region (as in the JS) because each search "view" marks
##   the other region solid.
## - Each view labels its connected components once (after every build), so an unreachable
##   target is answered at once instead of flooding the floor (the JS gave up after 700k nodes).
## - AStarGrid2D instances are big (~82 bytes a cell), so the mall floors share one from a
##   static pool; it is refilled from cached solid runs when the lion searches on another floor
##   (a few ms). The ground floor's outdoor view (the whole city) keeps its own.

const DIRS_NOTE := "8 directions, no corner cutting"

var minX: float
var minZ: float
var cell: float
var w: int
var h: int
var blocked := PackedByteArray()
var opaque := PackedByteArray()     # blocks sight of a standing player
var opaqueLow := PackedByteArray()  # blocks sight of a crouching player
var mask = null                     # Callable(x, z) -> bool (true = inside), or null
var maskArr := PackedByteArray()    # evaluated once: rebuilds (broken doors) reuse it
var regionOf = null                 # Callable(x, z) -> 1 | 2 (ground floor only)
var portals: Array = []
var region := PackedByteArray()
var gen := 0                        # bumped on every build: search views are rebuilt lazily

var _views := {}                    # mode (0 = no regions, 1, 2) -> view Dictionary
var _img1 := Color(1.0 / 255.0, 0, 0)  # writes byte 1 into an R8 image
var _img0 := Color(0, 0, 0)

func _init(minX_: float, minZ_: float, maxX: float, maxZ: float, cell_: float = 0.5) -> void:
	minX = minX_; minZ = minZ_; cell = cell_
	w = int(ceil((maxX - minX) / cell)); h = int(ceil((maxZ - minZ) / cell))
	var n := w * h
	blocked.resize(n); opaque.resize(n); opaqueLow.resize(n)

# ------------------------------------------------------------------------------------ build
## after a door is broken (or any collider switched off): recompute walkability and sight lines
func rebuild(colliders: Array, extraBlocks: Array, inflate: float) -> void:
	blocked.fill(0); opaque.fill(0); opaqueLow.fill(0)
	build(colliders.filter(func(c): return not c.get("off", false)), extraBlocks, inflate, mask)

func build(colliders: Array, extraBlocks: Array, inflate: float, mask_ = null) -> void:
	mask = mask_
	var bi: Image
	if mask != null:
		if maskArr.is_empty(): maskArr = _evalMask(mask)
		bi = Image.create_from_data(w, h, false, Image.FORMAT_R8, maskArr)
	else:
		bi = Image.create_from_data(w, h, false, Image.FORMAT_R8, blocked)
	var oi := Image.create_from_data(w, h, false, Image.FORMAT_R8, opaque)
	var li := Image.create_from_data(w, h, false, Image.FORMAT_R8, opaqueLow)
	for c in colliders:
		# the lion bounds over anything low (counters, tables, benches): only taller things and barriers block its paths
		# walkable surfaces (stairs, tiers, decks) and anything up on a deck don't block the floor's paths
		if not (c.top <= Nav.LION_LEAP and not c.get("barrier", false) and not c.get("door", false)) and not c.get("walk", false) and not c.has("bot"):
			_center(bi, c, inflate)
		var op = c.get("opaque", false)
		if typeof(op) == TYPE_BOOL and op: _overlap(oi, c, 0.02)
		if op: _overlap(li, c, 0.02)
	for b in extraBlocks: _center(bi, b, 0.3)
	blocked = bi.get_data(); opaque = oi.get_data(); opaqueLow = li.get_data()
	gen += 1

func _center(img: Image, c: Dictionary, pad: float) -> void:
	var cs := cell
	var i0 := maxi(0, int(ceil((c.minX - pad - minX) / cs - 0.5)))
	var i1 := mini(w - 1, int(floor((c.maxX + pad - minX) / cs - 0.5)))
	var j0 := maxi(0, int(ceil((c.minZ - pad - minZ) / cs - 0.5)))
	var j1 := mini(h - 1, int(floor((c.maxZ + pad - minZ) / cs - 0.5)))
	if i1 >= i0 and j1 >= j0: img.fill_rect(Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1), _img1)

func _overlap(img: Image, c: Dictionary, pad: float) -> void:
	var cs := cell
	var i0 := maxi(0, int(floor((c.minX - pad - minX) / cs)))
	var i1 := mini(w - 1, int(floor((c.maxX + pad - minX) / cs)))
	var j0 := maxi(0, int(floor((c.minZ - pad - minZ) / cs)))
	var j1 := mini(h - 1, int(floor((c.maxZ + pad - minZ) / cs)))
	if i1 >= i0 and j1 >= j0: img.fill_rect(Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1), _img1)

## Cells (in one axis) whose centre lies in [lo, hi]: returns [i0, i1] clamped to [0, n - 1].
func _span(lo: float, hi: float, origin: float, n: int) -> Vector2i:
	return Vector2i(maxi(0, int(ceil((lo - origin) / cell - 0.5))), mini(n - 1, int(floor((hi - origin) / cell - 0.5))))

func _fillCenters(img: Image, x0: float, x1: float, z0: float, z1: float, col: Color) -> void:
	var si := _span(x0, x1, minX, w)
	var sj := _span(z0, z1, minZ, h)
	if si.y >= si.x and sj.y >= sj.x: img.fill_rect(Rect2i(si.x, sj.x, si.y - si.x + 1, sj.y - sj.x + 1), col)

## mask(cx, cz) ? 0 : 1 for every cell. The two masks the game uses (C.walkGround, C.inFootprint)
## are rasterised directly from their rects / 1 m raster (cell centres never sit on their
## edges, so the result is identical); any other Callable is evaluated cell by cell.
func _evalMask(fn: Callable) -> PackedByteArray:
	if fn == Callable(C, "inFootprint"):
		var img := Image.create(w, h, false, Image.FORMAT_R8)
		img.fill(_img1)
		for r in C.FOOTPRINT: _fillCenters(img, r.minX, r.maxX, r.minZ, r.maxZ, _img0)
		return img.get_data()
	if fn == Callable(C, "walkGround"):
		# walkable: |x|,|z| <= CITY_EXT outside the 1 m raster; inside it GROUNDS 1 or 2 (0 = court)
		var img := Image.create(w, h, false, Image.FORMAT_R8)
		img.fill(_img1)
		_fillCenters(img, -C.CITY_EXT, C.CITY_EXT, -C.CITY_EXT, C.CITY_EXT, _img0)
		_fillGrounds(img, 0, _img1)
		return img.get_data()
	var out := PackedByteArray(); out.resize(w * h)
	for k in w * h: out[k] = 0 if fn.call(cx(k), cz(k)) else 1
	return out

## Paint every GROUNDS cell (1 m raster over the mall square) whose value is v.
func _fillGrounds(img: Image, v: int, col: Color) -> void:
	var GN: int = C.GN
	var E: float = C.EXT
	for b in GN:
		var row: PackedByteArray = C.GROUNDS.slice(b * GN, (b + 1) * GN)
		var a := row.find(v)
		while a >= 0:
			var e := a + 1
			while e < GN and row[e] == v: e += 1
			# cells whose centre falls in [a, e) - EXT (centres sit on quarter metres: never on an edge)
			_fillCenters(img, a - E, e - E, b - E, b + 1 - E, col)
			if e >= GN: break
			a = row.find(v, e)

# ------------------------------------------------------------------------------------ queries
func idx(x: float, z: float) -> int:
	var i := int(floor((x - minX) / cell))
	var j := int(floor((z - minZ) / cell))
	if i < 0 or j < 0 or i >= w or j >= h: return -1
	return j * w + i

func cx(k: int) -> float: return minX + ((k % w) + 0.5) * cell
func cz(k: int) -> float: return minZ + ((k / w) + 0.5) * cell
## JS free(x, z): renamed because Object.free() cannot be overridden in GDScript.
func isFree(x: float, z: float) -> bool:
	var k := idx(x, z)
	return k >= 0 and not blocked[k]

## Samples the segment; ignores `trim` meters at both ends (agents may stand right next to walls).
func lineClear(x0: float, z0: float, x1: float, z1: float, arr: PackedByteArray, trim: float = 0.45) -> bool:
	var dx := x1 - x0
	var dz := z1 - z0
	var d := sqrt(dx * dx + dz * dz)
	if d < trim * 2: return true
	var step := cell * 0.4
	var s := trim
	var end := d - trim
	var ux := dx / d
	var uz := dz / d
	var cs := cell
	while s <= end:
		var i := int(floor((x0 + ux * s - minX) / cs))
		var j := int(floor((z0 + uz * s - minZ) / cs))
		if i < 0 or j < 0 or i >= w or j >= h or arr[j * w + i]: return false
		s += step
	return true

func nearestFree(k: int) -> int: return _nearestIn(blocked, k)

func _nearestIn(arr: PackedByteArray, k: int) -> int:
	if k >= 0 and not arr[k]: return k
	if k < 0: return -1
	var ci := k % w
	var cj := k / w
	for r in range(1, 14):
		for dj in range(-r, r + 1):
			for di in range(-r, r + 1):
				if maxi(absi(di), absi(dj)) != r: continue
				var i := ci + di
				var j := cj + dj
				if i < 0 or j < 0 or i >= w or j >= h: continue
				var n := j * w + i
				if not arr[n]: return n
	return -1

# ------------------------------------------------------------------------------------ regions
## Regions (the ground floor only): 1 = inside the mall, 2 = outdoors, joined by portals (the
## emergency exits, once smashed). A path between regions is searched as two legs through the
## best open exit; a path within one region never leaves it. Portals: {x, z, n: {x, z}, open: Callable}.
## fn is evaluated for every cell like the JS; when it matches C.outdoors (2 outdoors, else 1)
## on a few thousand sample cells the raster is built directly from the 1 m grounds raster instead.
func setRegions(fn: Callable, portals_: Array) -> void:
	regionOf = fn; portals = portals_
	var fast := _outdoorsRaster()
	var ok := true
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var n := w * h
	for _s in 4000:
		var k := rng.randi_range(0, n - 1)
		if int(fn.call(cx(k), cz(k))) != fast[k]: ok = false; break
	if ok:
		# also probe right across the mall's outer wall and the exits, where the regions meet
		for e in C.EXITS:
			for o in range(-12, 13):
				var k := idx(e.x + e.n.x * o * 0.25 + e.t.x * o * 0.1, e.z + e.n.z * o * 0.25 + e.t.z * o * 0.1)
				if k >= 0 and int(fn.call(cx(k), cz(k))) != fast[k]: ok = false
	if ok: region = fast
	else:
		region = PackedByteArray(); region.resize(n)
		for k in n: region[k] = int(fn.call(cx(k), cz(k)))
	_views.clear()

## 2 where C.outdoors(cx, cz), else 1.
func _outdoorsRaster() -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_R8)
	var one := _img1
	var two := Color(2.0 / 255.0, 0, 0)
	img.fill(one)
	_fillCenters(img, -C.CITY_EXT, C.CITY_EXT, -C.CITY_EXT, C.CITY_EXT, two)
	_fillCenters(img, -C.EXT, C.EXT, -C.EXT, C.EXT, one)
	_fillGrounds(img, 2, two)
	return img.get_data()

func findPath(sx: float, sz: float, tx: float, tz: float):
	if region.is_empty(): return _astar(sx, sz, tx, tz, 0)
	var rs: int = regionOf.call(sx, sz)
	var rt: int = regionOf.call(tx, tz)
	if rs == rt: return _astar(sx, sz, tx, tz, rs)
	var best = null
	var bd := INF
	for p in portals:
		if not p.open.call(): continue
		var d := U.hypot(p.x - sx, p.z - sz) + U.hypot(p.x - tx, p.z - tz)
		if d < bd: bd = d; best = p
	if best == null: return null
	var inP := {"x": best.x + best.n.x * 1.3, "z": best.z + best.n.z * 1.3}
	var outP := {"x": best.x - best.n.x * 1.3, "z": best.z - best.n.z * 1.3}
	var a: Dictionary = inP if rs == 1 else outP
	var b: Dictionary = outP if rs == 1 else inP
	var p1 = _astar(sx, sz, a.x, a.z, rs)
	if p1 == null: return null
	var p2 = _astar(b.x, b.z, tx, tz, rt)
	if p2 == null: return null
	return p1 + [b] + p2

# ------------------------------------------------------------------------------------ search
func _astar(sx: float, sz: float, tx: float, tz: float, rgn: int):
	var s := nearestFree(idx(sx, sz))
	var t := nearestFree(idx(tx, tz))
	if s < 0 or t < 0: return null
	var V := _view(rgn)
	var solid: PackedByteArray = V.solid
	if solid[s]: # start cell just across the region line (the JS expands from it anyway)
		s = _nearestIn(solid, s)
		if s < 0: return null
	if solid[t]: return null
	var pts: Array = []
	if s != t:
		var ls := _label(V, s)
		if ls < 0 or ls != _label(V, t): return null
		var a: AStarGrid2D = _bind(V)
		var ox: int = V.ox
		var oy: int = V.oy
		var path := a.get_id_path(Vector2i(s % w - ox, s / w - oy), Vector2i(t % w - ox, t / w - oy))
		if path.is_empty(): return null
		pts.resize(path.size() - 1)
		for i in range(1, path.size()):
			var c: Vector2i = path[i]
			pts[i - 1] = {"x": minX + (c.x + ox + 0.5) * cell, "z": minZ + (c.y + oy + 0.5) * cell}
	if isFree(tx, tz) and pts.size(): pts[pts.size() - 1] = {"x": tx, "z": tz}
	# string-pulling
	var out: Array = []
	var ax := sx
	var az := sz
	var i := 0
	var B := blocked
	while i < pts.size():
		var j := mini(pts.size() - 1, i + 40)
		while j > i and not lineClear(ax, az, pts[j].x, pts[j].z, B, 0.2): j -= 1
		out.append(pts[j]); ax = pts[j].x; az = pts[j].z; i = j + 1
	return out

func randomPointNear(x: float, z: float, r: float, tries: int = 30):
	for _n in tries:
		var a := randf() * PI * 2
		var d := randf() * r
		var px := x + cos(a) * d
		var pz := z + sin(a) * d
		if isFree(px, pz): return {"x": px, "z": pz}
	return null

## Build (or reuse) everything a search in this mode needs: one-time work per build.
func prepare() -> void:
	if region.is_empty(): _view(0)
	else: _view(1); _view(2)

# ------------------------------------------------------------------------------------ views
## A view: the solid raster for one search mode, its free runs + connected components
## (4-connected, which equals 8-connected without corner cutting) and its solid runs (to fill
## an AStarGrid2D). Rebuilt lazily after every build.
func _view(rgn: int) -> Dictionary:
	var V = _views.get(rgn)
	if V != null and V.gen == gen: return V
	var solid := blocked
	if rgn != 0:
		var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, blocked)
		var other := 3 - rgn
		for j in h:
			var row := region.slice(j * w, (j + 1) * w)
			var a := row.find(other)
			while a >= 0:
				var e := a + 1
				var nxt := row.find(rgn, e)
				e = w if nxt < 0 else nxt
				img.fill_rect(Rect2i(a, j, e - a, 1), _img1)
				if nxt < 0: break
				a = row.find(other, e)
		solid = img.get_data()
	# runs per row: free runs (fa0/fa1, by row via frow) and solid runs (sa: j, i0, len)
	var frow := PackedInt32Array(); frow.resize(h + 1)
	var fa0 := PackedInt32Array()
	var fa1 := PackedInt32Array()
	var sa := PackedInt32Array()
	var bx0 := w
	var bx1 := -1
	var by0 := h
	var by1 := -1
	for j in h:
		var row := solid.slice(j * w, (j + 1) * w)
		var i := 0
		while i < w:
			var f0 := row.find(0, i)
			if f0 < 0:
				sa.append(j); sa.append(i); sa.append(w - i)
				break
			if f0 > i: sa.append(j); sa.append(i); sa.append(f0 - i)
			var f1 := row.find(1, f0)
			if f1 < 0: f1 = w
			fa0.append(f0); fa1.append(f1 - 1)
			if f0 < bx0: bx0 = f0
			if f1 - 1 > bx1: bx1 = f1 - 1
			if j < by0: by0 = j
			by1 = j
			i = f1
		frow[j + 1] = fa0.size()
	# union-find over free runs, joining runs that overlap in consecutive rows
	var nr := fa0.size()
	var par := PackedInt32Array(); par.resize(nr)
	for k in nr: par[k] = k
	for j in range(1, h):
		var p := frow[j - 1]
		var pe := frow[j]
		var c := frow[j]
		var ce := frow[j + 1]
		while p < pe and c < ce:
			if fa0[p] <= fa1[c] and fa0[c] <= fa1[p]:
				var ra := p
				while par[ra] != ra: ra = par[ra]
				var rb := c
				while par[rb] != rb: rb = par[rb]
				if ra != rb: par[maxi(ra, rb)] = mini(ra, rb)
				# path compression
				par[p] = mini(ra, rb); par[c] = mini(ra, rb)
			if fa1[p] < fa1[c]: p += 1
			else: c += 1
	for k in nr:
		var r := k
		while par[r] != r: r = par[r]
		par[k] = r
	if bx1 < 0: bx0 = 0; bx1 = 0; by0 = 0; by1 = 0
	V = {"gen": gen, "rgn": rgn, "solid": solid, "frow": frow, "fa0": fa0, "fa1": fa1, "lab": par, "sruns": sa,
		"ox": bx0, "oy": by0, "vw": bx1 - bx0 + 1, "vh": by1 - by0 + 1, "key": "%d:%d:%d" % [get_instance_id(), rgn, gen]}
	_views[rgn] = V
	return V

func _label(V: Dictionary, k: int) -> int:
	var i := k % w
	var j := k / w
	var frow: PackedInt32Array = V.frow
	var fa0: PackedInt32Array = V.fa0
	var fa1: PackedInt32Array = V.fa1
	var lo := frow[j]
	var hi := frow[j + 1] - 1
	while lo <= hi: # binary search for the run containing i
		var m := (lo + hi) >> 1
		if fa1[m] < i: lo = m + 1
		elif fa0[m] > i: hi = m - 1
		else: return V.lab[m]
	return -1

# ------------------------------------------------------------------------------------ AStarGrid2D pool
static var _pool: Array = [] # {a: AStarGrid2D, w, h, key (what it holds), owner ("" = shared)}

static func _acquire(vw: int, vh: int, owner: String) -> Dictionary:
	var best = null
	for e in _pool:
		if e.owner != owner or e.w < vw or e.h < vh: continue
		if owner == "" and e.w * e.h > vw * vh * 1.7 + 4096: continue
		if best == null or e.w * e.h < best.w * best.h: best = e
	if best != null: return best
	if owner != "": # an owned grid that has become too small: replace it
		_pool = _pool.filter(func(e): return e.owner != owner)
	# round up so views of slightly different sizes (the mall floors) share one grid
	var gw := ((vw + 63) / 64) * 64
	var gh := ((vh + 63) / 64) * 64
	var a := AStarGrid2D.new()
	a.region = Rect2i(0, 0, gw, gh)
	a.cell_size = Vector2(1, 1)
	a.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	a.default_compute_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	a.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	a.jumping_enabled = false
	a.update()
	var e := {"a": a, "w": gw, "h": gh, "key": "", "owner": owner}
	_pool.append(e)
	return e

## Free every pooled AStarGrid2D (e.g. when leaving the game scene).
static func releasePool() -> void: _pool.clear()

func _bind(V: Dictionary) -> AStarGrid2D:
	var e = V.get("entry")
	if e == null or e.key != V.key:
		if e == null:
			# the big outdoor (city) view keeps its own grid; mall-sized views share one
			e = _acquire(V.vw, V.vh, "%d:%d" % [get_instance_id(), V.rgn] if V.vw * V.vh > 1500000 else "")
			V.entry = e
		if e.key != V.key: _fill(e, V)
	return e.a

func _fill(e: Dictionary, V: Dictionary) -> void:
	var a: AStarGrid2D = e.a
	var all := Rect2i(0, 0, e.w, e.h)
	a.fill_solid_region(all, false)
	a.fill_weight_scale_region(all, 1.0 / 2.2 if V.rgn == 2 else 1.0)
	var vw: int = V.vw
	var vh: int = V.vh
	if e.w > vw: a.fill_solid_region(Rect2i(vw, 0, e.w - vw, e.h), true)
	if e.h > vh: a.fill_solid_region(Rect2i(0, vh, vw, e.h - vh), true)
	var ox: int = V.ox
	var oy: int = V.oy
	var sa: PackedInt32Array = V.sruns
	for q in range(0, sa.size(), 3):
		var j := sa[q] - oy
		if j < 0 or j >= vh: continue
		var i0 := maxi(sa[q + 1] - ox, 0)
		var i1 := mini(sa[q + 1] + sa[q + 2] - ox, vw)
		if i1 > i0: a.fill_solid_region(Rect2i(i0, j, i1 - i0, 1), true)
	e.key = V.key
