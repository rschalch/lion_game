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
	func roar(p, power = 1.0, grunts = true, mood = 0): _c("roar", p)
	func snarl(p, v = 1.0, mood = 1): _c("snarl", p)
	func growl(p, v = 1.0, d = 1.0, mood = 0): _c("growl", p)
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
	# its voice: calm when it can't see you, hostile when it can, furious when it's about to attack
	var P0 := {"pos": Vector3(0, 4 * C.H, 0), "floor": 4}
	lion.player = P0; lion.vis = 0.0; lion.dist = 40.0
	lion.state = Lion.ST.WANDER; check(lion._mood() == AudioEngine.MOOD_CALM, "voice: calm when it doesn't see you")
	lion.vis = 0.6; check(lion._mood() == AudioEngine.MOOD_HUNT, "voice: hostile when it sees you")
	lion.state = Lion.ST.STALK; lion.dist = 15.0; check(lion._mood() == AudioEngine.MOOD_HUNT, "voice: hostile while stalking at a distance")
	lion.dist = 4.0; check(lion._mood() == AudioEngine.MOOD_RAGE, "voice: furious when it's on top of you")
	lion.state = Lion.ST.CHARGE; lion.dist = 30.0; check(lion._mood() == AudioEngine.MOOD_RAGE, "voice: furious on the charge")
	lion.state = Lion.ST.WANDER; lion.vis = 0.0
	player = {"pos": Vector3(60, 4 * C.H, 40), "floor": 4, "scripted": null, "ramp": null, "crouching": false, "lift": 0.0,
		"flashlight": false, "speed": 0.0, "sprinting": false}

	# 1) wander, nothing around
	var tq := Time.get_ticks_usec()
	step(20)
	print("20 s of wandering: %.1f ms per update avg" % ((Time.get_ticks_usec() - tq) / 1000.0 / 600))
	check(lion.state in [Lion.ST.WANDER, Lion.ST.FORAGE, Lion.ST.SEARCH], "prowls when alone: roams or hunts for food (%s)" % [seen])
	check(lion.hunger > 0.6 and lion.aggression > 0.0, "hungrier and angrier by the minute (hunger %.2f, aggr %.2f)" % [lion.hunger, lion.aggression])
	var moved := Vector2(lion.pos.x + 30, lion.pos.z).length()
	print("  moved %.1f m from spawn, floor %d" % [moved, lion.floor])

	# 2) a noise -> investigate
	lion.reset({"f": 4, "x": -30.0, "z": 0.0}); seen.clear()
	lion.hearNoise(4, -15, 5, 17)
	check(lion.state == Lion.ST.INVESTIGATE and lion.path != null, "noise -> investigate with a path")
	step(40, {"playerLit": false, "flashOnLion": false}, Lion.ST.WANDER)
	print("  investigated around (%.1f, %.1f)" % [lion.pos.x, lion.pos.z])
	check(Lion.ST.WANDER in seen, "investigate -> looks around -> wander (%s)" % [seen])

	# 2b) going to look: a faint, far noise is worth a walk; a loud one close by makes it trot. Never a run
	var topSpeed := func(secs: float) -> float:
		var top := 0.0
		var tt := 0.0
		while tt < secs and lion.state == Lion.ST.INVESTIGATE:
			lion.update(1.0 / 30, player, {"playerLit": false, "flashOnLion": false}); tt += 1.0 / 30
			top = maxf(top, lion.curSpeed)
		return top
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); lion.farCool = 99.0
	lion.hearNoise(4, -10, -35, 32)
	var faint: float = topSpeed.call(6.0)
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); lion.farCool = 99.0
	lion.hearNoise(4, -18, -35, 60)
	var keen: float = topSpeed.call(6.0)
	check(faint < 2.7 and keen > 2.9 and keen <= Lion.TROT_SPEED + 0.01,
		"faint cue: walks over (%.2f m/s); curious: trots, doesn't run (%.2f m/s)" % [faint, keen])

	# 2c) its nose: you're 22 m off down a corridor, in the dark, out of sight. It catches your scent,
	# stops with its nose in the air, turns your way and walks over to roughly where you are
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); seen.clear(); lion.farCool = 0.0
	player.pos = Vector3(-18, 4 * C.H, -35); player.floor = 4
	var sniffs0: int = audio.calls.get("sniff", 0)
	var sawAir := false
	var tt2 := 0.0
	while tt2 < 20 and lion.state != Lion.ST.INVESTIGATE:
		lion.update(1.0 / 30, player, {"playerLit": false, "flashOnLion": false}); tt2 += 1.0 / 30
		if lion.airSniffT > 0: sawAir = true
	check(sawAir and audio.calls.get("sniff", 0) > sniffs0, "far scent at 22 m: stops and sniffs the air")
	check(lion.state == Lion.ST.INVESTIGATE and lion.investigate != null and lion.investigate.f == 4 \
		and U.hypot(lion.investigate.x + 18, lion.investigate.z + 35) < 15 and lion.awareness < 0.35,
		"...then heads for roughly where you are, without knowing it's you yet (%s)" % [lion.investigate])
	# out of range: a hundred metres away it smells nothing
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); lion.farCool = 0.0
	player.pos = Vector3(70, 4 * C.H, 45)
	sawAir = false
	for i in 300:
		lion.update(1.0 / 30, player, {"playerLit": false, "flashOnLion": false})
		if lion.airSniffT > 0: sawAir = true
	check(not sawAir, "no far scent beyond its range")
	player.pos = Vector3(60, 4 * C.H, 40)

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

	# 3b) it didn't know you were there: you're crouched in the dark 4 m ahead of it. A surprise
	# for it too: a stand-off in a crouch, snarling, not an instant kill
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); seen.clear(); lion.heading = PI / 2
	player.pos = Vector3(-36, 4 * C.H, -35); player.flashlight = false; player.crouching = true; player.speed = 0.0
	var k0 := killed
	var dark := {"playerLit": false, "flashOnLion": false}
	step(6, dark, Lion.ST.MENACE)
	check(lion.state == Lion.ST.MENACE and lion.men.startle > 0, "startled at 4 m: a stand-off (%s)" % [seen])
	var sn0: int = audio.calls.get("snarl", 0)
	step(1.0, dark)
	check(killed == k0 and lion.curSpeed < 0.3 and lion.posture > 0.7 and lion.state == Lion.ST.MENACE,
		"frozen in a crouch facing you, not attacking (speed %.2f posture %.2f)" % [lion.curSpeed, lion.posture])
	check(killed == k0 and audio.calls.get("snarl", 0) + audio.calls.get("roar", 0) > sn0, "snarls and roars at you during the stand-off")
	# step in on it during the stand-off: now it attacks
	var to := Vector3(lion.pos.x - player.pos.x, 0, lion.pos.z - player.pos.z)
	player.pos += to - to.normalized() * 2.3; player.speed = 1.0
	step(3.0, dark, Lion.ST.KILL)
	check(seen.has(Lion.ST.CHARGE) and lion.state == Lion.ST.KILL, "step in on it: now it attacks (%s)" % [seen])
	player.crouching = false; player.speed = 0.0
	# how the stand-off ends: crouched low you look like prey; upright with the light in its eyes
	# you're a threat it would rather avoid (and hunger tips it)
	var h0 := lion.hunger; var a0 := lion.aggression
	lion.hunger = 0.2; lion.aggression = 0.1
	var crouched: Vector2 = lion.standOffOdds({"crouching": true}, false)
	var upright: Vector2 = lion.standOffOdds({"crouching": false}, true)
	check(crouched.x > upright.x + 0.4 and upright.y > 0.5 and crouched.y == 0.0,
		"crouched reads as prey (attack %.2f), upright with the light as a threat (attack %.2f, gives way %.2f)" % [crouched.x, upright.x, upright.y])
	lion.hunger = 1.0; lion.aggression = 1.0
	check(lion.standOffOdds({"crouching": false}, true).x > upright.x, "a starving, furious lion is likelier to attack")
	lion.hunger = h0; lion.aggression = a0

	# 4) thrown meat -> forage -> feed -> straight back on the prowl
	lion.reset({"f": 4, "x": -30.0, "z": 0.0}); seen.clear(); player.flashlight = false
	player.pos = Vector3(70, 4 * C.H, 50); lion.awareness = 0
	lion.meats.append({"f": 4, "x": -20.0, "z": -15.0, "landed": true, "eaten": false, "mesh": null})
	step(40)
	print("  sequence: ", seen)
	check(seen.has(Lion.ST.FORAGE) and seen.has(Lion.ST.FEED) and fed == 1 and lion.meats[0].eaten, "meat: forage -> feed (onFeed, eaten)")
	check(lion.hunger >= 0.45 and lion.state != Lion.ST.FEED and lion.state != Lion.ST.IDLE, "never lies down after eating: back on the prowl (%s, hunger %.2f)" % [lion.state, lion.hunger])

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

	# 7) its wind: hard running spends it; a winded lion runs slower, for less time, and rests longer
	lion.reset({"f": 4, "x": -40.0, "z": -35.0}); player.floor = 4
	check(is_equal_approx(lion.stamina, 1.0) and is_equal_approx(lion._wind(), 1.0), "fresh: full wind")
	lion.curSpeed = 9.0
	for i in 300: lion.stamina = maxf(0.0, lion.stamina - (1.0 / 30) * lion.curSpeed / 9.0 / 12.0) # 10 s flat out
	check(lion.stamina < 0.25, "10 s of hard running nearly empties it (%.2f)" % lion.stamina)
	lion.setState(Lion.ST.CHARGE); var shortBurst: float = lion.burst
	lion.setState(Lion.ST.TIRED); var longRest: float = lion.tiredT
	lion.stamina = 1.0
	lion.setState(Lion.ST.CHARGE); var freshBurst: float = lion.burst
	lion.setState(Lion.ST.TIRED); var freshRest: float = lion.tiredT
	check(shortBurst < freshBurst * 0.6 and longRest > freshRest + 4.0,
		"winded: shorter charge (%.1f vs %.1f s), longer rest (%.1f vs %.1f s)" % [shortBurst, freshBurst, longRest, freshRest])
	lion.stamina = 0.0; lion.curSpeed = 0.0; lion.setState(Lion.ST.IDLE)
	step(20)
	check(lion.stamina > 0.4 and lion.stamina < 0.6, "gets its breath back slowly: half in 20 s at rest (%.2f)" % lion.stamina)

	# 8) difficulty: how far it sees you
	var pp := {"flashlight": false, "crouching": false, "speed": 3.0}
	var dk := {"playerLit": false, "flashOnLion": false}
	for dff in ["easy", "medium", "hard"]:
		Lion.difficulty = dff
		print("  sight %s: dark moving %.0f m, lit %.0f m, torch %.0f m" % [dff, Lion.sightRange(pp, dk), Lion.sightRange(pp, {"playerLit": true}), Lion.sightRange({"flashlight": true}, dk)])
	Lion.difficulty = "easy"; var e := Lion.sightRange(pp, dk)
	Lion.difficulty = "medium"; var m := Lion.sightRange(pp, dk)
	Lion.difficulty = "hard"; var h := Lion.sightRange(pp, dk)
	pp.speed = 0.0; var still := Lion.sightRange(pp, dk)
	pp.crouching = true; var crouchedR := Lion.sightRange(pp, dk)
	check(e < m and m < h and is_equal_approx(h, 20.0), "difficulty: easy < medium < hard (realistic, 20 m in the dark)")
	check(crouchedR < still and still < h, "moving gives you away, crouching hides you best")
	Lion.difficulty = "medium"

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
