extends RefCounted
## Y: you yell. The lion, wandering 50 m off, comes to see; from the floor below it comes too (to the
## spot under you, or up to you). Yelling has a short cooldown.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"; main.G.pro.stage = 9
	var L = main.lion
	var P = main.player
	var f: int = C.GROUND + 2
	P.reset({"f": f, "x": -60.0, "z": 0.0, "yaw": 0.0}); P.flashlight = false
	L.cage = null; L.dormant = false; L.knows = true
	L.reset({"f": f, "x": -110.0, "z": 0.0}); L.setState(Lion.ST.WANDER); L.farCool = 999.0
	var d0 := U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z)
	main.yell()
	check(L.state == Lion.ST.INVESTIGATE, "it hears you yell from %.0f m and comes to look (%s)" % [d0, L.state])
	var n0: int = main.G.yellN
	main.yell()
	check(main.G.yellN == n0, "a short breather between yells")
	for i in 30 * 25: L.update(1.0 / 30, P, main.computeEnv())
	var d1 := U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z)
	check(d1 < d0 - 20.0, "it came your way (%.0f m -> %.0f m)" % [d0, d1])
	# from the floor below
	L.reset({"f": f - 1, "x": -100.0, "z": 0.0}); L.setState(Lion.ST.WANDER); L.farCool = 999.0
	main.G.yellT = 0.0
	main.yell()
	for i in 30 * 30: L.update(1.0 / 30, P, main.computeEnv())
	var d2 := U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z)
	print("  from below: f%d, %.0f m off (horizontal), %s" % [L.floor, d2, L.state])
	check(d2 < 30.0, "from the floor below it comes too (%.0f m)" % d2)
	# the shout fits the moment
	L.reset({"f": f, "x": -130.0, "z": 0.0}); L.setState(Lion.ST.WANDER)
	check(main.yellMood() == "calm", "far off and not after you: a plain HEY! (%s)" % main.yellMood())
	L.reset({"f": f, "x": -66.0, "z": 0.0}); L.setState(Lion.ST.MENACE)
	check(main.yellMood() == "scared", "circling you, 6 m off: a scared yell (%s)" % main.yellMood())
	L.reset({"f": f, "x": -90.0, "z": 0.0}); L.setState(Lion.ST.ALERT); L.vis = 1.0
	check(main.yellMood() == "confront", "watching you from 30 m: HEY! HEY! (%s)" % main.yellMood())
	L.reset({"f": f, "x": -75.0, "z": 0.0}); L.setState(Lion.ST.CHARGE)
	check(main.yellMood() == "scared", "charging you: a scared yell (%s)" % main.yellMood())
	for mood in main.YELLS:
		for clip in main.YELLS[mood]: check(main.audio.yell(clip) > 0.5, "clip %s plays" % clip)
	print("YELL TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
