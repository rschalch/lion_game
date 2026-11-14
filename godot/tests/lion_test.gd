extends RefCounted
## Lion AI on a synthetic mall: stub player / audio / music, a few simulated minutes.
## Checks the state machine walks wander -> investigate -> alert -> stalk -> (menace) -> charge -> kill,
## forage -> feed -> rest on thrown meat, ladder -> frenzy -> search, and cross-floor travel.

class StubAudio:
	extends RefCounted
	var lionOccl := 0.0
	var calls := {}
	func _c(n: String, p) -> void:
		assert(p is Dictionary and p.has("x") and p.has("y") and p.has("z"))
		calls[n] = calls.get(n, 0) + 1
	func roar(p, power = 1.0, grunts = true): _c("roar", p)
	func snarl(p, v = 1.0): _c("snarl", p)
	func growl(p, v = 1.0, d = 1.0): _c("growl", p)
	func sniff(p, v = 1.0): _c("sniff", p)
	func scratch(p, v = 1.0): _c("scratch", p)
	func clank(p, v = 1.0): _c("clank", p)
	func thump(p, v = 1.0): _c("thump", p)
	func crash(p, v = 1.0): _c("crash", p)
	func chain(p, v = 1.0): _c("chain", p)
	func huff(p, v = 1.0): _c("huff", p)
	func pant(p, v = 1.0): _c("pant", p)
	func feeding(p, v = 1.0): _c("feeding", p)

class StubMusic:
	extends RefCounted
	var stingers := 0
	func stinger(): stingers += 1

var fails := 0
func check(ok: bool, msg: String) -> void:
	print(("ok   " if ok else "FAIL ") + msg)
	if not ok: fails += 1

var lion: Lion
var player: Dictionary
var seen: Array = []
var killed := 0
var spotted := 0
var fed := 0

func step(secs: float, env: Dictionary = {"playerLit": false, "flashOnLion": false}, until: String = "") -> float:
	var dt := 1.0 / 30
	var tt := 0.0
	while tt < secs:
		lion.update(dt, player, env)
		if seen.is_empty() or seen[seen.size() - 1] != lion.state: seen.append(lion.state)
		tt += dt
		if until != "" and lion.state == until: break
	return tt

func run(root, _args):
	seed(42)
	# ---- a synthetic mall: 9 floors, an open hall with some walls, escalators between floors
	var floors := []
	var navs := []
	for f in C.ROOF + 1:
		var cols := []
		for i in 12: # walls with gaps
			var x := -50.0 + i * 9
			cols.append({"minX": x, "maxX": x + 0.4, "minZ": -30.0 if i % 2 else -10.0, "maxZ": 10.0 if i % 2 else 30.0, "top": 5.0, "opaque": true})
		cols.append({"minX": 20.0, "maxX": 22.0, "minZ": 20.0, "maxZ": 21.0, "top": 0.9, "opaque": false}) # a bench
		var wps := []
		for i in 10: wps.append({"x": randf_range(-60, 60), "z": randf_range(-40, 40)})
		floors.append({"colliders": cols, "navBlocks": [], "wanderPoints": wps, "decks": []})
		var n := NavGrid.new(C.XMIN - 1, C.ZMIN - 1, C.XMAX + 1, C.ZMAX + 1, 0.5)
		n.build(cols, [], 0.5, func(x, z): return absf(x) < 80 and absf(z) < 60 or (absf(x - C.LADDER.x) < 6 and absf(z - C.LADDER.z) < 6))
		navs.append(n)
	var links := []
	for f in C.ROOF:
		var y0 := f * C.H
		links.append({"type": "esc", "a": {"f": f, "x": 60.0, "z": -40.0}, "b": {"f": f + 1, "x": 74.0, "z": -40.0}, "cost": 18.0, "speed": 1.0,
			"pts": [{"x": 60.0, "y": y0, "z": -40.0}, {"x": 62.0, "y": y0, "z": -40.0}, {"x": 72.0, "y": y0 + C.H, "z": -40.0}, {"x": 74.0, "y": y0 + C.H, "z": -40.0}]})
	var W := {"floors": floors, "links": links, "foodSpots": [{"f": 4, "x": -40.0, "z": 30.0, "name": "BUTCHER", "left": 2}], "litFloors": [], "doors": []}
	for i in C.ROOF + 1: W.litFloors.append(false)
	var audio := StubAudio.new()
	var music := StubMusic.new()
	var t0 := Time.get_ticks_msec()
	lion = Lion.new(root, W, navs, audio, music, {
		"onFirstSpotted": func(): spotted += 1,
		"onKill": func(): killed += 1,
		"onMeatEaten": func(mt): pass,
		"onRemains": func(o): pass,
		"onFeed": func(l, F): fed += 1,
	})
	print("Lion constructed (procedural model + GLB) in %d ms; gltf=%s headReach=%.2f" % [Time.get_ticks_msec() - t0, lion.gltf != null, lion.headReach])
	check(lion.gltf != null, "GLB lion loaded and bound")
	if lion.gltf: check(lion.gltf.joints.head != null and lion.gltf.joints.jaw != null and lion.gltf.joints.legs[3][2] != null and lion.gltf.joints.tail[3] != null, "all GLB joints mapped")
	lion.reset({"f": 4, "x": -30.0, "z": 0.0})
	player = {"pos": Vector3(60, 4 * C.H, 40), "floor": 4, "scripted": null, "ramp": null, "crouching": false, "lift": 0.0,
		"flashlight": false, "speed": 0.0, "sprinting": false}

	# 1) wander, nothing around
	var tq := Time.get_ticks_usec()
	step(20)
	print("20 s of wandering: %.1f ms per update avg" % ((Time.get_ticks_usec() - tq) / 1000.0 / 600))
	check(lion.state == Lion.ST.WANDER, "wanders when alone (%s)" % [seen])
	var moved := Vector2(lion.pos.x + 30, lion.pos.z).length()
	print("  moved %.1f m from spawn, floor %d" % [moved, lion.floor])

	# 2) a noise -> investigate
	lion.reset({"f": 4, "x": -30.0, "z": 0.0}); seen.clear()
	lion.hearNoise(4, -15, 5, 17)
	check(lion.state == Lion.ST.INVESTIGATE and lion.path != null, "noise -> investigate with a path")
	step(40, {"playerLit": false, "flashOnLion": false}, Lion.ST.WANDER)
	print("  investigated around (%.1f, %.1f)" % [lion.pos.x, lion.pos.z])
	check(Lion.ST.WANDER in seen, "investigate -> looks around -> wander (%s)" % [seen])

	# 3) the player in view with a torch -> alert -> stalk -> charge/menace -> kill (open corridor at z = -35)
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); seen.clear()
	lion.heading = PI / 2 # facing +x
	player.pos = Vector3(-8, 4 * C.H, -35); player.flashlight = true
	var tk := step(60, {"playerLit": true, "flashOnLion": false}, Lion.ST.KILL)
	print("  reached the kill after %.1f s" % tk)
	print("  sequence: ", seen)
	check(seen.has(Lion.ST.ALERT) or seen.has(Lion.ST.STALK), "sees the player -> alert/stalk")
	check(seen.has(Lion.ST.STALK) and spotted == 1, "stalk + onFirstSpotted once")
	check(seen.has(Lion.ST.CHARGE), "charges")
	check(lion.state == Lion.ST.KILL and killed == 1, "kills when it reaches him (onKill)")
	check(music.stingers >= 1 and audio.calls.get("roar", 0) >= 1, "charge roar + stinger")
	lion._animate(0.033, player) # the death camera keeps animating it

	# 4) thrown meat -> forage -> feed -> rest
	lion.reset({"f": 4, "x": -30.0, "z": 0.0}); seen.clear(); player.flashlight = false
	player.pos = Vector3(70, 4 * C.H, 50); lion.awareness = 0
	lion.meats.append({"f": 4, "x": -20.0, "z": -15.0, "landed": true, "eaten": false, "mesh": null})
	step(40)
	print("  sequence: ", seen)
	check(seen.has(Lion.ST.FORAGE) and seen.has(Lion.ST.FEED) and fed == 1 and lion.meats[0].eaten, "meat: forage -> feed (onFeed, eaten)")
	check(seen.has(Lion.ST.REST), "rests after eating (sated %.0f s)" % lion.sated)

	# 5) the player escapes up the ladder -> it tries, fails, frenzy, search
	var L: Dictionary = C.LADDER
	lion.reset({"f": 4, "x": L.x - 3, "z": L.spotZ + 3}); seen.clear()
	lion.setState(Lion.ST.STALK)
	player.pos = Vector3(L.x, 5 * C.H, L.spotZ); player.floor = 5
	lion.onPlayerLadder(4)
	step(40)
	print("  sequence: ", seen)
	check(seen[0] == Lion.ST.LADDER and seen.has(Lion.ST.FRENZY) and seen.has(Lion.ST.SEARCH), "ladder -> frenzy -> search")
	check(audio.calls.get("clank", 0) > 0 and audio.calls.get("scratch", 0) > 0, "claws at the rungs")
	check(lion.hearNoise(5, 0, 0, 30) == false, "confused: ignores noises upstairs")

	# 6) cross-floor travel by escalator
	lion.reset({"f": 4, "x": 40.0, "z": -30.0}); seen.clear(); player.floor = 0; player.pos = Vector3(0, 0, 50)
	lion.dormant = false
	lion.setState(Lion.ST.RELOCATE)
	var ok := lion.goTo({"f": 6, "x": 0.0, "z": 0.0})
	check(ok and lion.route.size() == 2, "planRoute: two escalators up")
	step(120, {"playerLit": false, "flashOnLion": false}, Lion.ST.WANDER)
	check(lion.floor == 6, "arrived on floor 6 (floor %d, state %s, pos %s)" % [lion.floor, lion.state, lion.pos])

	# timing: a busy update with repaths
	lion.reset({"f": 4, "x": -30.0, "z": 0.0}); player.floor = 4; player.pos = Vector3(-40, 4 * C.H, 30); player.flashlight = true
	lion.setState(Lion.ST.STALK); lion.lastSeen = {"f": 4, "x": 40.0, "z": 30.0}
	tq = Time.get_ticks_usec()
	var worst := 0.0
	for i in 150:
		var t1 := Time.get_ticks_usec()
		lion.update(1.0 / 30, player, {"playerLit": false, "flashOnLion": false})
		worst = maxf(worst, (Time.get_ticks_usec() - t1) / 1000.0)
	print("stalking updates: avg %.2f ms, worst %.2f ms" % [(Time.get_ticks_usec() - tq) / 1000.0 / 150, worst])
	print("audio calls: ", audio.calls)
	print("LION TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
