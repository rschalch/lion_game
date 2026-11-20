extends RefCounted
## Falls in the real mall: over the atrium balustrade one floor down hurts (you crawl), two floors
## kill you; over an escalator's balustrade, from above or beside it, you land on the steps unhurt.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

var main
var P

## Stand at (x, z) on floor f facing yaw, walk forward and press Space once, then let it play out.
func vault(f: int, x: float, z: float, yaw: float, secs := 4.0) -> void:
	main.G.phase = "playing"
	P.reset({"f": f, "x": x, "z": z, "yaw": yaw})
	main.input.keys["KeyW"] = true
	main.sim(0.1)
	main.input.pressed["Space"] = true
	main.sim(0.6)
	main.input.keys.erase("KeyW")
	main.sim(secs)

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.lion.dormant = true
	P = main.player
	var H := C.H

	# Level 2 (floor 3: its atrium voids are x 2.2..18) over the rail: through floor 2's void too,
	# down to the ground floor. Two floors: dead.
	vault(3, 8.0, -12.5, PI)
	check(P.floor == C.GROUND and main.G.phase == "dead", "two floors down the atrium: dead (f%d, %s)" % [P.floor, main.G.phase])

	# Level 1 (floor 2) over the rail: one floor down, hurt, crawling
	vault(2, 8.0, -12.5, PI)
	check(P.floor == C.GROUND and main.G.phase == "playing", "one floor down the atrium: alive (f%d, %s)" % [P.floor, main.G.phase])
	check(P.injured > 0 and P.crouching, "hurt: crawling (%.0f s)" % P.injured)
	var x0: float = P.pos.x
	var z0: float = P.pos.z
	main.input.keys["KeyW"] = true; main.input.keys["ShiftLeft"] = true
	main.input.pressed["KeyC"] = true
	main.sim(2.0)
	main.input.keys.clear()
	var sp := U.hypot(P.pos.x - x0, P.pos.z - z0) / 2.0
	check(sp < Player.FALL.crawl + 0.2 and P.crouching, "crawling: no getting up, no sprint (%.2f m/s)" % sp)
	check(main._bloodN >= 4 and main._bloodData.size() == main._bloodN, "a pool where you hit and a blood trail where you crawl (%d marks)" % main._bloodN)
	check(SaveGame.snapshot(main).blood.size() == main._bloodN, "the blood is saved")
	main.input.pressed["Space"] = true; main.sim(0.2)
	check(not P.air and P.mantle == null, "hurt: no jumping")
	P.injured = 0.5; main.sim(1.0)
	check(P.injured == 0.0, "it passes")

	# the blood: a lion wandering two floors up, 60 m off, catches it and comes
	main.lion.dormant = false
	main.lion.reset({"f": 3, "x": 60.0, "z": 0.0})
	main.lion.setState(main.lion.ST.WANDER); main.lion.stateTime = 5.0
	vault(2, 8.0, -12.5, PI, 1.5)
	var lg = main.lion.farGoal if main.lion.farGoal != null else main.lion.investigate
	check(P.injured > 0 and lg != null and lg.f == P.floor and U.hypot(lg.x - P.pos.x, lg.z - P.pos.z) < 8, "bleeding: the lion smells it and comes (%s)" % [lg])
	check(main.lion.farScentRange(P, true) > 60.0, "bleeding: your scent carries far (%.0f m)" % main.lion.farScentRange(P, true))
	main.lion.dormant = true

	# a court well (East Court, floor 2): one floor down too
	vault(2, C.CC, -9.6, 0.0 + PI)
	check(P.floor == C.GROUND and P.injured > 0 and main.G.phase == "playing", "one floor down a court well: hurt (f%d)" % P.floor)

	# escalator: floor 1 -> 2 at z -24 runs x -4 -> -19.6. From beside its opening on floor 2, over
	# the balustrade: down onto the steps, unhurt
	var rp: Dictionary = C.RAMPS.filter(func(r): return r.f == 1 and r.axis == "x" and r.c == -24.0)[0]
	vault(2, -9.0, rp.c + C.ESC_W + 0.6, 0.0, 1.5)
	check(P.ramp == rp and P.injured == 0.0 and main.G.phase == "playing", "over the escalator rail from above: on the steps, unhurt (ramp %s)" % [P.ramp != null])
	main.input.keys["KeyW"] = true
	P.yaw = -PI / 2 if rp.high > rp.low else PI / 2   # up the run
	main.sim(4.0); main.input.keys.clear()
	check(P.ramp == null and P.floor == 2, "and off it at the top (f%d)" % P.floor)

	# from beside its low end on floor 1: up onto the steps
	vault(1, rp.low + 2.0 * signf(rp.high - rp.low), rp.c + C.ESC_W + 0.45, 0.0, 0.2)
	check(P.ramp == rp and P.injured == 0.0, "over the escalator rail from beside it: on the steps (ramp %s)" % [P.ramp != null])

	# walking onto an escalator from the top still works (its opening is a hole in the floor)
	main.G.phase = "playing"
	var d := signf(rp.high - rp.low)
	P.reset({"f": 2, "x": rp.high + 2.0 * d, "z": rp.c, "yaw": -PI / 2 if d < 0 else PI / 2})
	main.input.keys["KeyW"] = true; main.sim(3.0); main.input.keys.clear()
	check(P.ramp == rp and not P.air and P.injured == 0.0, "walking onto an escalator from the top (ramp %s, air %s)" % [P.ramp != null, P.air])
	main.sim(5.0)

	print("fall_test: %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
	return 1 if fails else 0
