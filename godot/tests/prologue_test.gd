extends RefCounted
## The opening: you wake in the top-floor cinema, and you only wonder "what was that?" at the
## first roar if you haven't already seen the lion in its cage.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _said(main, text: String) -> bool:
	return main.hud.subQueue.any(func(l): return str(l[1]).contains(text))

## Runs the prologue up to the first roar's line, with the player held where it is.
func _toFirstRoar(main) -> void:
	main.G.pro = {"stage": 0, "t": 0.0, "cage": false, "total": 0.0, "left": 999.0, "lunges": 0, "second": false, "saw": false}
	main.hud.clearSubs()
	main.G.time = 71.0
	for i in 70:   # 7 s: stage 0 → 1, then the roar at 5 s
		main.updatePrologue(0.1)
	main._tickTimers(4.0)   # the line comes 3.5 s after the roar

func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.lion.dormant = true
	var P = main.player
	check(P.floor == C.TOP, "you wake on the top floor (floor %d)" % P.floor)
	check(C.areaName(P.pos.x, P.pos.z, P.floor) == "the cinema", "in the cinema (%s)" % C.areaName(P.pos.x, P.pos.z, P.floor))
	var y0: float = P.pos.y
	for i in 30: await root.get_tree().process_frame
	check(P.floor == C.TOP and absf(P.pos.y - y0) < 0.3, "standing on the cinema floor (y %.2f → %.2f)" % [y0, P.pos.y])
	# no flashlight yet: F does nothing
	check(not P.hasTorch and not P.flashlight, "you wake without a flashlight")
	# the torch shop is the store next door to the cinema, shut behind ordinary glass
	var shops: Array = main.world.torchShops.filter(func(t): return t.f == C.TOP)
	check(shops.size() == 1, "one torch shop on the top floor (%d)" % shops.size())
	var t: Dictionary = shops[0]
	var dd := U.hypot(t.door.x - C.START.x, t.door.z - C.START.z)
	check(dd < 30.0, "its door is close to where you wake (%.0f m)" % dd)
	var glass: Array = main.world.doors.filter(func(d): return d.f == C.TOP and d.get("smash", false) and U.hypot(d.x - t.door.x, d.z - t.door.z) < 2.0)
	check(glass.size() == 1, "its glass door is shut")
	var g: Dictionary = glass[0]
	P.reset({"f": C.TOP, "x": g.x + g.n.x * 1.0, "z": g.z + g.n.z * 1.0, "yaw": 0.0})
	var it = main.currentInteraction()
	check(it != null and str(it.text).contains("Smash"), "at the glass: E smashes it (%s)" % [it.text if it else "nothing"])
	it.e.call()
	check(g.broken and g.collider.get("off", false), "the glass is gone: you can walk in")
	var torches: Array = main.pickups.filter(func(p): return p.type == "torch" and p.f == C.TOP and U.hypot(p.x - t.torchTable.x, p.z - t.torchTable.z) < 1.0)
	check(torches.size() == 2, "two flashlights on one table")
	main.takePickup(torches[0])
	check(P.hasTorch and P.flashlight and is_equal_approx(P.battery, 1.0), "taking one: the flashlight is yours, and on")
	# the night-vision goggles, on the other table
	var goggles: Array = main.pickups.filter(func(p): return p.type == "nvg" and p.f == C.TOP and U.hypot(p.x - t.nvgTable.x, p.z - t.nvgTable.z) < 1.0)
	check(goggles.size() == 1, "night-vision goggles on the other table")
	check(U.hypot(t.torchTable.x - t.nvgTable.x, t.torchTable.z - t.nvgTable.z) > 5.0, "the two tables are apart")
	check(main.pickups.filter(func(p): return p.type == "nvg").size() == 1, "and only in that shop")
	main.takePickup(goggles[0])
	check(P.hasNvg and not P.nvg, "taking them: yours, still off")
	var inp: GameInput = main.input
	inp.pressed["KeyN"] = true
	P.update(0.02, inp, main.floorColliders, 0.0, func(_k, _s): pass)
	check(P.nvg and not P.flashlight, "N: goggles on, flashlight off")
	for i in 20: main.updateLights(0.05)
	check(main.gfx.nvgLayer.visible and main.gfx.irLight.light_energy > 0.0, "the goggles' view and the infrared illuminator")
	check(not main.computeEnv().flashOnLion, "infrared gives you away to no one")
	inp.pressed["KeyF"] = true
	P.update(0.02, inp, main.floorColliders, 0.0, func(_k, _s): pass)
	check(P.flashlight and not P.nvg, "F: flashlight on, goggles off")
	for i in 20: main.updateLights(0.05)
	check(not main.gfx.nvgLayer.visible, "and the normal view again")
	main.G.phase = "paused_for_test"   # from here the prologue is driven by hand

	# never saw it: the roar is a mystery
	_toFirstRoar(main)
	check(not main.G.pro.saw, "from the cinema the cage is out of sight")
	check(_said(main, "What was that"), "the first roar: \"What was that?\"")

	# looking down the West wing at the cage, 40 m off: no "what was that?"
	P.reset({"f": C.GROUND, "x": -40.0, "z": 3.0, "yaw": -PI / 2})
	main.G.pro.saw = false
	check(main._cageInView(), "the cage is in view from the West wing corridor")
	_toFirstRoar(main)
	check(main.G.pro.saw and not _said(main, "What was that"), "seen the lion: no \"What was that?\" at the roar")

	# over the atrium railing on floor 3: seen from above
	P.reset({"f": C.GROUND + 2, "x": -20.0, "z": 0.0, "yaw": -PI / 2})
	check(main._cageInView(), "seen from a gallery above the atrium")
	# deep in a shop on the ground floor: not in view
	P.reset(C.START.merged({"f": C.GROUND}, true))
	check(not main._cageInView(), "not in view from inside a store")
	print("PROLOGUE TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
