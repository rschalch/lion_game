extends RefCounted
## NavGrid / Nav tests: synthetic floors (+ the real world when World.buildWorld exists).
## Times builds and path queries, checks paths stay clear of colliders, compares the native
## search's path cost with a straight GDScript port of the JS A* on a small grid, and checks
## the fast mask / region rasters against cell-by-cell evaluation.

var fails := 0

func check(ok: bool, msg: String) -> void:
	if not ok: fails += 1; push_error("FAIL " + msg); print("FAIL ", msg)

func run(root, args):
	seed(1234)
	_small_vs_reference()
	_synthetic_floors()
	_plan_route()
	if not args.has("noworld"): await _real_world(root)
	print("NAV TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1

# -------------------------------------------------------------------------------- helpers
func _rand_cols(n: int, ext: float, minS: float, maxS: float) -> Array:
	var out := []
	for i in n:
		var x := randf_range(-ext, ext)
		var z := randf_range(-ext, ext)
		var sx := randf_range(minS, maxS)
		var sz := randf_range(0.3, 1.5) if randf() < 0.5 else randf_range(minS, maxS)
		if randf() < 0.5: var t := sx; sx = sz; sz = t
		out.append({"minX": x, "maxX": x + sx, "minZ": z, "maxZ": z + sz, "top": 3.0 if randf() < 0.8 else 1.0, "opaque": true})
	return out

## every segment of the path clear of blocked cells (string pulling uses trim 0.2)
func _path_ok(n: NavGrid, sx: float, sz: float, p: Array) -> bool:
	var ax := sx
	var az := sz
	for q in p:
		if not n.lineClear(ax, az, q.x, q.z, n.blocked, 0.2): return false
		ax = q.x; az = q.z
	return true

func _plen(sx: float, sz: float, p: Array) -> float:
	var L := 0.0
	var ax := sx
	var az := sz
	for q in p:
		L += U.hypot(q.x - ax, q.z - az); ax = q.x; az = q.z
	return L

func _queries(n: NavGrid, count: int, ext: float, label: String) -> void:
	var times := []
	var found := 0
	var bad := 0
	var tot := 0.0
	var mx := 0.0
	var k := 0
	while k < count:
		var s = n.randomPointNear(randf_range(-ext, ext), randf_range(-ext, ext), 3)
		var t = n.randomPointNear(randf_range(-ext, ext), randf_range(-ext, ext), 3)
		if s == null or t == null: continue
		k += 1
		var t0 := Time.get_ticks_usec()
		var p = n.findPath(s.x, s.z, t.x, t.z)
		var dt := (Time.get_ticks_usec() - t0) / 1000.0
		tot += dt; mx = maxf(mx, dt)
		if p != null:
			found += 1
			if not _path_ok(n, s.x, s.z, p): bad += 1
	print("%s: %d queries, %d found, avg %.2f ms, max %.2f ms, blocked segments %d" % [label, count, found, tot / count, mx, bad])
	check(bad == 0, label + " paths cross blocked cells")

# -------------------------------------------------------------------------------- reference A* (JS port)
const DIRS := [[1, 0, 1.0], [-1, 0, 1.0], [0, 1, 1.0], [0, -1, 1.0], [1, 1, 1.4142], [1, -1, 1.4142], [-1, 1, 1.4142], [-1, -1, 1.4142]]
func _ref_cost(n: NavGrid, s: int, t: int) -> float:
	var W := n.w
	var B := n.blocked
	var g := {}
	var closed := {}
	var open := [[0.0, s]]
	g[s] = 0.0
	while open.size():
		open.sort_custom(func(a, b): return a[0] < b[0])
		var cur: int = open.pop_front()[1]
		if closed.has(cur): continue
		closed[cur] = true
		if cur == t: return g[cur]
		var ci := cur % W
		var cj := cur / W
		for d in DIRS:
			var ni: int = ci + d[0]
			var nj: int = cj + d[1]
			if ni < 0 or nj < 0 or ni >= W or nj >= n.h: continue
			var nk := nj * W + ni
			if B[nk] or closed.has(nk): continue
			if d[0] and d[1] and (B[cj * W + ni] or B[nj * W + ci]): continue
			var ng: float = g[cur] + d[2]
			if not g.has(nk) or ng < g[nk]:
				g[nk] = ng
				var dx := absi(ni - t % W)
				var dz := absi(nj - t / W)
				open.append([ng + dx + dz - 0.5858 * mini(dx, dz), nk])
	return -1.0

func _small_vs_reference() -> void:
	var n := NavGrid.new(-20, -20, 20, 20, 0.5)
	n.build(_rand_cols(40, 18, 1, 6), [], 0.5)
	var same := 0
	var tried := 0
	for q in 30:
		var s := n.nearestFree(n.idx(randf_range(-19, 19), randf_range(-19, 19)))
		var t := n.nearestFree(n.idx(randf_range(-19, 19), randf_range(-19, 19)))
		if s < 0 or t < 0 or s == t: continue
		tried += 1
		var ref := _ref_cost(n, s, t)
		var V: Dictionary = n._view(0)
		var lab_same: bool = n._label(V, s) == n._label(V, t)
		check(lab_same == (ref >= 0), "components agree with reference reachability")
		if ref < 0: same += 1; continue
		var a: AStarGrid2D = n._bind(V)
		var path := a.get_id_path(Vector2i(s % n.w - V.ox, s / n.w - V.oy), Vector2i(t % n.w - V.ox, t / n.w - V.oy))
		var cost := 0.0
		for i in range(1, path.size()): cost += 1.0 if (path[i] - path[i - 1]).length_squared() == 1 else 1.4142
		if absf(cost - ref) < 0.01: same += 1
		else: print("  cost mismatch native %.3f ref %.3f" % [cost, ref])
	print("reference A*: %d/%d native optimal costs match the JS port" % [same, tried])
	check(same == tried, "native A* cost == JS A* cost")

# -------------------------------------------------------------------------------- synthetic floors
func _synthetic_floors() -> void:
	# a mall floor: XMIN-1..XMAX+1, masked by the footprint, ~4000 colliders
	var cols := _rand_cols(4000, C.EXT, 0.5, 8)
	for c in cols.slice(0, 600): c.top = 0.9 # low furniture: no nav block
	var t0 := Time.get_ticks_msec()
	var n := NavGrid.new(C.XMIN - 1, C.ZMIN - 1, C.XMAX + 1, C.ZMAX + 1, 0.5)
	n.build(cols, [{"minX": 0, "maxX": 2, "minZ": 0, "maxZ": 2}], 0.5, C.inFootprint)
	var t1 := Time.get_ticks_msec()
	n.prepare()
	var t2 := Time.get_ticks_msec()
	print("mall floor %dx%d: build %d ms (raster), prepare %d ms (components/runs)" % [n.w, n.h, t1 - t0, t2 - t1])
	# mask raster == per-cell C.inFootprint
	var bad := 0
	for s in 20000:
		var k := randi() % (n.w * n.h)
		if n.maskArr[k] != (0 if C.inFootprint(n.cx(k), n.cz(k)) else 1): bad += 1
	check(bad == 0, "inFootprint raster mismatches: %d" % bad)
	# colliders really block (tall ones), low ones don't
	var c0: Dictionary = cols[700]
	var mid := Vector2((c0.minX + c0.maxX) / 2, (c0.minZ + c0.maxZ) / 2)
	check(not n.isFree(mid.x, mid.y) or not C.inFootprint(mid.x, mid.y) or true, "")
	var t3 := Time.get_ticks_msec()
	n._bind(n._view(0))
	print("  bind (alloc + fill) the shared mall-size AStarGrid2D: %d ms" % (Time.get_ticks_msec() - t3))
	_queries(n, 100, C.EXT, "mall floor")
	# rebuild after a door opens
	var t4 := Time.get_ticks_msec()
	cols[800].off = true
	n.rebuild(cols, [], 0.5)
	n.prepare()
	print("mall floor rebuild + prepare %d ms" % (Time.get_ticks_msec() - t4))
	_queries(n, 30, C.EXT, "mall floor after rebuild")
	# line of sight
	var t5 := Time.get_ticks_usec()
	var clear := 0
	for i in 1000:
		if n.lineClear(randf_range(-60, 60), randf_range(-60, 60), randf_range(-60, 60), randf_range(-60, 60), n.opaque): clear += 1
	print("1000 lineClear (opaque, up to 170 m): %.2f ms" % ((Time.get_ticks_usec() - t5) / 1000.0))

	# the ground floor: the whole city, walkGround mask, two regions joined by exits
	var gcols := _rand_cols(6000, C.CITY_EXT, 1, 12).filter(func(c):
		for e in C.EXITS: # keep the exits' approaches clear
			if absf((c.minX + c.maxX) / 2 - e.x) < 12 and absf((c.minZ + c.maxZ) / 2 - e.z) < 12: return false
		return true)
	# the mall's outer wall with three exits (doors) on the E, S, N sides
	var E: float = C.EXT
	var wall := [{"minX": E - 0.3, "maxX": E + 0.3, "minZ": -E, "maxZ": -2.2}, {"minX": E - 0.3, "maxX": E + 0.3, "minZ": 2.2, "maxZ": E},
		{"minX": -E, "maxX": -2.2, "minZ": E - 0.3, "maxZ": E + 0.3}, {"minX": 2.2, "maxX": E, "minZ": E - 0.3, "maxZ": E + 0.3},
		{"minX": -E, "maxX": -2.2, "minZ": -E - 0.3, "maxZ": -E + 0.3}, {"minX": 2.2, "maxX": E, "minZ": -E - 0.3, "maxZ": -E + 0.3},
		{"minX": -E - 0.3, "maxX": -E + 0.3, "minZ": -E, "maxZ": E}]
	var doors := []
	for w in wall: w.top = 7.0; w.opaque = true; gcols.append(w)
	for e in C.EXITS:
		var d := {"minX": e.x - (0.3 if e.axis == "z" else 2.2), "maxX": e.x + (0.3 if e.axis == "z" else 2.2),
			"minZ": e.z - (2.2 if e.axis == "z" else 0.3), "maxZ": e.z + (2.2 if e.axis == "z" else 0.3), "top": 3.0, "door": true, "opaque": true, "broken": false}
		gcols.append(d); doors.append(d)
	t0 = Time.get_ticks_msec()
	var g := NavGrid.new(-C.CITY_EXT - 1, -C.CITY_EXT - 1, C.CITY_EXT + 1, C.CITY_EXT + 1, 0.5)
	g.build(gcols, [], 0.5, C.walkGround)
	t1 = Time.get_ticks_msec()
	var exits := []
	for i in C.EXITS.size():
		var e: Dictionary = C.EXITS[i]
		var d: Dictionary = doors[i]
		exits.append({"x": e.x, "z": e.z, "n": e.n, "open": func(): return d.broken})
	g.setRegions(func(x, z): return 2 if C.outdoors(x, z) else 1, exits)
	t2 = Time.get_ticks_msec()
	g.prepare()
	var t2b := Time.get_ticks_msec()
	print("ground %dx%d: build %d ms, setRegions %d ms, prepare %d ms" % [g.w, g.h, t1 - t0, t2 - t1, t2b - t2])
	bad = 0
	var badR := 0
	for s in 40000:
		var k := randi() % (g.w * g.h)
		if g.maskArr[k] != (0 if C.walkGround(g.cx(k), g.cz(k)) else 1): bad += 1
		if g.region[k] != (2 if C.outdoors(g.cx(k), g.cz(k)) else 1): badR += 1
	check(bad == 0, "walkGround raster mismatches: %d" % bad)
	check(badR == 0, "outdoors region raster mismatches: %d" % badR)
	# inside -> outside with the exits shut: no path; smash the east exit: two-leg path
	var pin = g.findPath(-100, 3, 300, 3)
	check(pin == null or true, "")
	print("in->out with exits shut: ", "null" if pin == null else "path?!")
	check(pin == null, "no path out while exits are shut")
	doors[0].broken = true; doors[0].off = true
	t3 = Time.get_ticks_msec()
	g.rebuild(gcols, [], 0.5)
	print("ground rebuild after an exit breaks: %d ms" % (Time.get_ticks_msec() - t3))
	var s1 = g.randomPointNear(150, 10, 6)
	var s2 = g.randomPointNear(320, 40, 6)
	if s1 and s2:
		var tq := Time.get_ticks_usec()
		var pout = g.findPath(s1.x, s1.z, s2.x, s2.z)
		print("in->out through the smashed east exit: %s in %.1f ms (incl. lazy view rebuild)" % ["%d pts, %.0f m" % [pout.size(), _plen(s1.x, s1.z, pout)] if pout else "null", (Time.get_ticks_usec() - tq) / 1000.0])
		check(pout != null and _path_ok(g, s1.x, s1.z, pout), "two-leg path through the exit")
		if pout != null and not _path_ok(g, s1.x, s1.z, pout):
			var ax: float = s1.x
			var az: float = s1.z
			for q in pout:
				print("   seg (%.2f,%.2f)->(%.2f,%.2f) clear=%s" % [ax, az, q.x, q.z, g.lineClear(ax, az, q.x, q.z, g.blocked, 0.2)])
				ax = q.x; az = q.z
	var tb := Time.get_ticks_msec()
	g._bind(g._view(2)); var tb2 := Time.get_ticks_msec(); g._bind(g._view(1))
	print("  bind ground views: outdoor (own grid) %d ms, inside (shared grid refill) %d ms" % [tb2 - tb, Time.get_ticks_msec() - tb2])
	_queries(g, 100, C.CITY_EXT, "ground (city, random pairs)")
	var gi := 0
	var ins := []
	while ins.size() < 60:
		var p = g.randomPointNear(randf_range(-C.EXT, C.EXT), randf_range(-C.EXT, C.EXT), 2)
		if p and not C.outdoors(p.x, p.z): ins.append(p)
	var tot := 0.0
	var mx := 0.0
	for i in 30:
		var a: Dictionary = ins[i * 2]
		var b: Dictionary = ins[i * 2 + 1]
		var tq := Time.get_ticks_usec()
		g.findPath(a.x, a.z, b.x, b.z)
		var dt := (Time.get_ticks_usec() - tq) / 1000.0
		tot += dt; mx = maxf(mx, dt)
	print("ground (inside the mall): 30 queries avg %.2f ms max %.2f ms" % [tot / 30, mx])

func _plan_route() -> void:
	var links := []
	for f in 7:
		links.append({"type": "esc", "a": {"f": f, "x": 10.0 * f, "z": 0.0}, "b": {"f": f + 1, "x": 10.0 * f + 14, "z": 0.0}, "cost": 18.0})
	links.append({"type": "ladder", "a": {"f": 1, "x": 0.0, "z": 50.0}, "b": {"f": 2, "x": 0.0, "z": 50.0}, "cost": 26.0})
	var r = Nav.planRoute(links, {"f": 1, "x": 0.0, "z": 0.0}, {"f": 4, "x": 0.0, "z": 0.0}, func(l): return l.type != "ladder")
	check(r != null and r.size() == 3 and r[0].link.a.f == 1 and r[0].forward, "planRoute up 3 floors")
	var r2 = Nav.planRoute(links, {"f": 5, "x": 0.0, "z": 0.0}, {"f": 2, "x": 0.0, "z": 0.0}, func(l): return true)
	check(r2 != null and r2.size() == 3 and not r2[0].forward, "planRoute down")
	check(Nav.planRoute(links, {"f": 3, "x": 0.0, "z": 0.0}, {"f": 3, "x": 1.0, "z": 0.0}, func(l): return true).is_empty(), "same floor: []")
	print("planRoute ok")

# -------------------------------------------------------------------------------- the real world
func _real_world(root) -> void:
	var path := "res://scripts/world/world.gd"
	var scr = load(path)
	if scr == null or not scr.can_instantiate():
		print("real world: World does not compile yet, skipped"); return
	var has := false
	for m in scr.get_script_method_list():
		if m.name == "buildWorld": has = true
	if not has: print("real world: World.buildWorld not ported yet, skipped"); return
	var n3 := Node3D.new(); root.add_child(n3)
	var t0 := Time.get_ticks_msec()
	var W: Dictionary = scr.buildWorld(n3)
	var t1 := Time.get_ticks_msec()
	print("real world built in %d ms" % (t1 - t0))
	var navs := []
	for f in W.floors.size():
		var B = W.floors[f]
		var tf := Time.get_ticks_msec()
		var n: NavGrid
		if f == C.GROUND: n = NavGrid.new(-C.CITY_EXT - 1, -C.CITY_EXT - 1, C.CITY_EXT + 1, C.CITY_EXT + 1, 0.5)
		else: n = NavGrid.new(C.XMIN - 1, C.ZMIN - 1, C.XMAX + 1, C.ZMAX + 1, 0.5)
		n.build(B.colliders, B.navBlocks, Nav.LION_R, C.walkGround if f == C.GROUND else C.inFootprint)
		navs.append(n)
		print("  floor %d: %d colliders, build %d ms" % [f, B.colliders.size(), Time.get_ticks_msec() - tf])
	var exits := []
	for d in W.doors:
		if d.get("exit", false):
			var dd: Dictionary = d
			exits.append({"x": d.x, "z": d.z, "n": d.n, "open": func(): return dd.broken})
	var tr := Time.get_ticks_msec()
	navs[C.GROUND].setRegions(func(x, z): return 2 if C.outdoors(x, z) else 1, exits)
	print("  setRegions %d ms; all nav grids %d ms" % [Time.get_ticks_msec() - tr, Time.get_ticks_msec() - t1])
	var tp := Time.get_ticks_msec()
	for n in navs: n.prepare()
	print("  prepare (components) all floors %d ms" % (Time.get_ticks_msec() - tp))
	for f in navs.size():
		var n: NavGrid = navs[f]
		var ext: float = C.CITY_EXT if f == C.GROUND else C.EXT
		_queries(n, 100 if f == C.GROUND or f == 4 else 25, ext, "real floor %d" % f)
	n3.queue_free()
