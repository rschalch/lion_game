extends RefCounted
## You on the floor just above it (then just below it): it doesn't head for an escalator. It goes to
## the spot under (over) you and circles it, staring up (down), for 25-45 s, staying on its floor.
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
	for dir in [1, -1]:
		var lf: int = C.GROUND + 2
		var pf: int = lf + dir
		L.cage = null; L.dormant = false; L.knows = true
		L.reset({"f": lf, "x": -6.0, "z": -14.0}); L.setState(Lion.ST.WANDER)   # across the atrium from you
		P.reset({"f": pf, "x": 8.0, "z": 13.4, "yaw": 0.0}); P.flashlight = true   # at the atrium railing
		var started := -1.0
		var floors := {}
		var near := 999.0
		var circling := 0.0
		for i in 30 * 40:
			L.update(1.0 / 30, P, main.computeEnv())
			floors[L.floor] = true
			if L.state == Lion.ST.INVESTIGATE and L.investigate != null and L.investigate.get("circle", false):
				if started < 0: started = i / 30.0
				circling += 1.0 / 30
				near = minf(near, U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z))
		var w := "above" if dir > 0 else "below"
		print("  you %s: circling from %.1f s for %.1f s, nearest %.1f m, floors %s" % [w, started, circling, near, floors.keys()])
		check(started >= 0 and started < 4.0, "you %s at the railing: it sees you and starts circling" % w)
		check(floors.size() == 1, "...stays on its own floor, no escalator (floors %s)" % [floors.keys()])
		check(near < 9.0, "...right under (over) you (%.1f m)" % near)
		check(circling > 20.0, "...and keeps at it while it sees you (%.0f s)" % circling)
	print("CIRCLE TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
