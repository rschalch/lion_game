extends RefCounted
## Measurement (headless, ~1 min): the lion hunting a player who stands on objects of each
## climbable height and at three points on an escalator, 150 s each (BUGS.md B22, B23). Prints
## deaths per spot. bugs2_test.gd holds the short pass/fail version.
##   godot --headless --path godot res://tests/runner.tscn -- res://tests/tools/lion_safe_spots.gd
var main
const DT := 1.0 / 30
var setup: Callable
func hunt(tag: String, secs: float, lionAt: Dictionary) -> void:
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	main.endPrologue()
	setup.call()
	var L: Lion = main.lion
	L.reset(lionAt); L.knows = true; L.aggression = 0.8; L.hunger = 0.9
	L.forceHunt(main.player)
	var t := 0.0; var deaths := 0; var minD := INF; var minH := INF; var states := {}; var nextHunt := 20.0
	while t < secs:
		main.update(DT); main.input.pressed.clear(); t += DT
		L = main.lion
		states[L.state] = states.get(L.state, 0.0) + DT
		if main.G.phase == "dead":
			deaths += 1; main.respawn(); setup.call(); main.lion.reset(lionAt); main.lion.forceHunt(main.player); continue
		if main.G.phase != "playing": continue
		var h := Vector2(L.pos.x - main.player.pos.x, L.pos.z - main.player.pos.z).length()
		if L.floor == main.player.floor or absf(L.pos.y - main.player.pos.y) < 4: minH = minf(minH, h)
		if t > nextHunt and L.state in ["wander", "search"]: nextHunt = t + 20.0; L.forceHunt(main.player)
	var top := states.keys(); top.sort_custom(func(a, b): return states[a] > states[b])
	var ss := ""
	for k in top.slice(0, 7): ss += "%s %.0fs  " % [k, states[k]]
	print("%s: %.0f s hunted, deaths %d, closest horizontal approach %.2f m; player y-lift %.2f; %s" % [tag, secs, deaths, minH, main.player.pos.y - main.player.floor * C.H, ss])
## A start for the lion within r of (x, z) but at least 8 m away: a start inside its reach killed
## you again at every respawn and filled a run with instant deaths.
func _startNear(f: int, x: float, z: float, r: float):
	for i in 40:
		var q = main.navs[f].randomPointNear(x, z, r)
		if q != null and Vector2(q.x - x, q.z - z).length() >= 8.0: return q
	return main.navs[f].randomPointNear(x, z, r)

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	var f := 3
	# things you can climb onto, by height
	var cols: Array = main.world.floors[f].colliders
	var byH := {}
	for c in cols:
		if c.get("barrier", false) or c.get("off", false) or c.get("walk", false) or c.has("bot") or c.get("door", false): continue
		if c.maxX - c.minX < 0.9 or c.maxZ - c.minZ < 0.9: continue
		if absf((c.minZ + c.maxZ) / 2) > 40 or absf((c.minX + c.maxX) / 2) < 30: continue
		var key := snappedf(c.top, 0.05)
		if not byH.has(key): byH[key] = []
		byH[key].append(c)
	var hs := byH.keys(); hs.sort()
	var summary := ""
	for h in hs: summary += "%.2f:%d " % [h, byH[h].size()]
	print("climbable tops on floor %d (height:count): %s" % [f, summary])
	for h in hs:
		if h < 0.7 or h > 2.05: continue
		var c: Dictionary = byH[h][0]
		var px: float = (c.minX + c.maxX) / 2; var pz: float = (c.minZ + c.maxZ) / 2
		setup = func():
			main.player.reset({"f": f, "x": px, "z": pz, "yaw": 0.0})
			main.player.lift = c.top; main.player.pos.y = f * C.H + c.top
			main.G.checkpoint = {"f": f, "x": px, "z": pz, "yaw": 0.0}
		var q = _startNear(f, px, pz, 14)
		if q == null: q = {"x": px + 8, "z": 0.0}
		hunt("standing on a %.2f m high object at (%.0f, %.0f)" % [c.top, px, pz], 150, {"f": f, "x": q.x, "z": q.z})
	# half-way up an escalator
	var rp: Dictionary = C.RAMPS.filter(func(r): return r.f == f)[0]
	for frac in [0.3, 0.5, 0.9]:
		setup = func():
			var along: float = lerpf(rp.low, rp.high, frac)
			var ax: bool = rp.axis == "x"
			main.player.reset({"f": f, "x": along if ax else rp.c, "z": rp.c if ax else along, "yaw": 0.0})
			main.player.ramp = rp; main.player.pos.y = (f + frac) * C.H
			main.G.checkpoint = {"f": f, "x": main.player.pos.x, "z": main.player.pos.z, "yaw": 0.0}
		setup.call()
		var q = _startNear(f, main.player.pos.x, main.player.pos.z, 16)
		hunt("standing %d%% of the way up the escalator from floor %d, lion starts below" % [int(frac * 100), f], 150, {"f": f, "x": q.x, "z": q.z})
		var q2 = _startNear(f + 1, main.player.pos.x, main.player.pos.z, 16)
		hunt("standing %d%% of the way up the escalator from floor %d, lion starts above" % [int(frac * 100), f], 150, {"f": f + 1, "x": q2.x, "z": q2.z})
	# control: on the floor in the open
	setup = func(): main.player.reset({"f": f, "x": -80.0, "z": 0.0, "yaw": 0.0}); main.G.checkpoint = {"f": f, "x": -80.0, "z": 0.0, "yaw": 0.0}
	hunt("control: standing in the corridor", 150, {"f": f, "x": -60.0, "z": 0.0})
	return 0
