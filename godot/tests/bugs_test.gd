extends RefCounted
## Regression checks for the bugs in BUGS.md (audit of 2026-11-15) that had a headless
## reproduction: B1 (E reopens the console), B2 (the lion drops an escalator ride half-way),
## B3 (kills through shutters), B4 (looping sounds stop), B5 (restart leaks the nav pool),
## B6 (typing F / C in a panel), B10 (stalks for ever when it can't reach you), B11 (Esc pause
## leaves the audio on) and B12 (a late solve reopens the console during the death sequence).
var main
var fails := 0
const DT := 1.0 / 30

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code; e.keycode = code; e.pressed = true
	return e

## what the engine does with one key press: GameInput._input, then main._unhandled_input, then a frame
func press(code: int) -> void:
	var e := key(code)
	main.input._input(e)
	main._unhandled_input(e)
	main.update(DT)
	main.input.endFrame()

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.endPrologue()   # the lion out of its cage
	var L: Lion = main.lion
	var far := {"f": C.GROUND + 6, "x": 60.0, "z": 0.0}
	L.reset(far)

	# ---------------------------------------------------------------- B1 · E closes the console
	main.puzzles.solved.login = true
	main.player.reset({"f": C.OPS.f, "x": C.OPS.console.x, "z": C.OPS.console.z, "yaw": 0.0})
	var it = main.currentInteraction()
	check(it != null and "console" in it.text, "B1 setup: console prompt (%s)" % (it.text if it else "none"))
	main.openConsole()
	check(main.G.phase == "console" and main.hud.consoleOpen, "B1 console opens")
	press(KEY_E)
	check(main.G.phase == "playing" and not main.hud.consoleOpen, "B1 E closes the console and it stays closed (phase %s)" % main.G.phase)
	main.update(DT); main.input.endFrame()
	check(not main.hud.consoleOpen, "B1 still closed a frame later")

	# ---------------------------------------------------------------- B6 · typing in the login panel
	main.puzzles.solved.login = false
	main.player.flashlight = true; main.player.crouching = false
	main.openConsole()   # login not solved: opens the login panel
	check(main.hud.puzzleOpen and main.G.phase == "console", "B6 login panel open")
	press(KEY_F); press(KEY_C)
	check(main.player.flashlight and not main.player.crouching, "B6 F and C typed into the panel leave torch and crouch alone")
	check(main.hud.puzzleOpen, "B6 the panel is still open")

	# ---------------------------------------------------------------- B11 · Esc pauses the audio too
	press(KEY_ESCAPE)
	check(main.G.phase == "paused" and main.audio.suspended, "B11 Esc from a panel pauses with the audio suspended (phase %s, suspended %s)" % [main.G.phase, main.audio.suspended])
	main.input.lock()
	main._onLockChange(true)
	check(main.G.phase == "playing" and not main.audio.suspended, "B11 resume restores the audio")

	# ---------------------------------------------------------------- B12 · a late solve after death
	main.G.phase = "dying"
	main.puzzleSolved("login")
	check(main.G.phase == "dying" and not main.hud.consoleOpen, "B12 login solved during the death sequence doesn't reopen the console (phase %s)" % main.G.phase)
	main.G.phase = "playing"

	# ---------------------------------------------------------------- B3 · no kill through a closed shutter
	var shutters: Array = main.world.doors.filter(func(d): return d.type == "shutter" and not d.broken and d.f == C.GROUND + 2)
	var kills := 0
	var tried := 0
	for d in shutters.slice(0, 40):
		main.player.reset({"f": d.f, "x": d.x - d.n.x * 0.75, "z": d.z - d.n.z * 0.75, "yaw": 0.0})
		L.reset({"f": d.f, "x": d.x + d.n.x * 0.95, "z": d.z + d.n.z * 0.95})
		L.pauseT = 5
		main.G.phase = "playing"
		L.update(DT, main.player, main.computeEnv())
		tried += 1
		if L.state == Lion.ST.KILL: kills += 1
	check(tried > 10 and kills == 0, "B3 no kills through %d closed shutters (%d)" % [tried, kills])
	# control: in the open, in reach, it still kills
	var wp: Dictionary = {}
	var cs: ColliderSet = main.floorColliders[C.GROUND + 2]
	for w in main.world.floors[C.GROUND + 2].wanderPoints:   # a clear spot: nothing at either end or between
		if not Phys.pointBlocked(w.x, w.z, 1.0, cs, 0.4) and not Phys.pointBlocked(w.x + 1.2, w.z, 1.0, cs, 0.6) and not Phys.pointBlocked(w.x + 0.6, w.z, 1.0, cs, 0.3):
			wp = w; break
	main.player.reset({"f": C.GROUND + 2, "x": wp.x, "z": wp.z, "yaw": 0.0})
	L.reset({"f": C.GROUND + 2, "x": wp.x + 1.2, "z": wp.z})
	main.G.phase = "playing"
	L.update(DT, main.player, main.computeEnv())
	check(L.state == Lion.ST.KILL, "B3 control: still kills in the open (%s)" % L.state)
	# RELOCATE (cowed, slinking off) ignores you
	main.G.phase = "playing"
	L.reset({"f": C.GROUND + 2, "x": wp.x + 1.2, "z": wp.z})
	L.setState(Lion.ST.RELOCATE)
	L.update(DT, main.player, main.computeEnv())
	check(L.state != Lion.ST.KILL, "B3 no kill while retreating (%s)" % L.state)
	main.G.phase = "playing"

	# ---------------------------------------------------------------- B2 · an escalator ride is finished
	main.player.reset({"f": C.GROUND, "x": -60.0, "z": 0.0, "yaw": 0.0})
	var esc: Array = main.world.links.filter(func(l): return l.type == "esc" and l.a.f == C.GROUND + 5)
	check(esc.size() > 0, "B2 setup: an escalator from Level 5")
	if esc.size():
		var l: Dictionary = esc[0]
		L.reset({"f": l.a.f, "x": l.a.x, "z": l.a.z})
		L.route = [{"link": l, "forward": true}]; L.path = []
		for i in 300:
			L.follow(DT, 2.0)
			if L.trav != null and L.trav.d > L.trav.len * 0.5: break
		check(L.trav != null, "B2 half-way up the escalator")
		var y0 := L.pos.y
		L.hearNoise(L.floor, L.pos.x + 5, L.pos.z, 40)   # used to cancel the ride on the spot
		check(L.trav != null and absf(L.pos.y - y0) < 0.01, "B2 a noise doesn't drop it off the escalator")
		var endF: int = l.b.f
		for i in 30 * 30:
			L.update(DT, main.player, main.computeEnv())
			if L.trav == null: break
		check(L.trav == null and L.floor == endF and U.hypot(L.pos.x - l.b.x, L.pos.z - l.b.z) < 1.0, "B2 rides off at the top (f%d, %.1f m from the end)" % [L.floor, U.hypot(L.pos.x - l.b.x, L.pos.z - l.b.z)])
		# and then actually goes somewhere
		var p0 := L.pos
		var moved := 0.0
		for i in 30 * 40:
			L.update(DT, main.player, main.computeEnv())
			moved = maxf(moved, Vector2(L.pos.x - p0.x, L.pos.z - p0.z).length())
		check(moved > 4.0, "B2 walks off after the ride (%.1f m, %s)" % [moved, L.state])

	# ---------------------------------------------------------------- B10 · gives up a stalk it can't finish
	var f := C.GROUND + 2
	var nav: NavGrid = main.navs[f]
	var spot = null
	for d in main.world.doors.filter(func(d): return d.type == "shutter" and not d.broken and d.f == f):
		for sgn in [-1.0, 1.0]:
			var px: float = d.x + d.n.x * 3.0 * sgn
			var pz: float = d.z + d.n.z * 3.0 * sgn
			var lx: float = d.x - d.n.x * 3.5 * sgn
			var lz: float = d.z - d.n.z * 3.5 * sgn
			if nav.isFree(px, pz) and nav.isFree(lx, lz) and nav.findPath(lx, lz, px, pz) == null:
				spot = {"px": px, "pz": pz, "lx": lx, "lz": lz}; break
		if spot != null: break
	check(spot != null, "B10 setup: a locked store the lion can't get into")
	if spot != null:
		main.player.reset({"f": f, "x": spot.px, "z": spot.pz, "yaw": 0.0})
		main.player.flashlight = false
		L.reset({"f": f, "x": spot.lx, "z": spot.lz})
		L.awareness = 1.2; L.lastSeen = {"f": f, "x": spot.px, "z": spot.pz}
		L.setState(Lion.ST.STALK)
		var left := false
		for i in 30 * 60:
			main.G.phase = "playing"
			L.update(DT, main.player, main.computeEnv())
			if L.state != Lion.ST.STALK: left = true; break
		check(left, "B10 leaves STALK when there's no way to you (%s)" % L.state)

	# ---------------------------------------------------------------- P6 · patched nav == full rebuild
	for pf in [C.GROUND, C.GROUND + 2]:
		var pn: NavGrid = main.navs[pf]
		var ds: Array = main.world.doors.filter(func(d): return d.type == "shutter" and not d.broken and d.f == pf).slice(0, 4)
		var probes: Array = []
		for d in ds:   # inside the store and out in the corridor, 3 m either side of the shutter
			probes.append([d.x + d.n.x * 3.0, d.z + d.n.z * 3.0, d.x - d.n.x * 3.0, d.z - d.n.z * 3.0])
		pn.findPath(probes[0][0], probes[0][1], probes[0][2], probes[0][3])   # a view to patch
		if pf == C.GROUND: pn.findPath(0, 300, 200, 300)
		for d in ds: main.breakDoor(d)
		var got: Array = []
		for q in probes: got.append(pn.findPath(q[0], q[1], q[2], q[3]) != null)
		var outdoor = pn.findPath(0, 300, 200, 300) if pf == C.GROUND else null
		var pb := pn.blocked.duplicate(); var po := pn.opaque.duplicate(); var pl := pn.opaqueLow.duplicate()
		main.navs[pf].rebuild(main.world.floors[pf].colliders, main.world.floors[pf].navBlocks, Nav.LION_R)
		check(pb == pn.blocked and po == pn.opaque and pl == pn.opaqueLow, "P6 f%d: patched rasters equal a full rebuild" % pf)
		var want: Array = []
		for q in probes: want.append(pn.findPath(q[0], q[1], q[2], q[3]) != null)
		check(got == want and want.has(true), "P6 f%d: same reachability through the opened shutters (%s vs %s)" % [pf, got, want])
		if pf == C.GROUND: check(outdoor != null and pn.findPath(0, 300, 200, 300) != null, "P6 outdoor search still works after a patch")

	# ---------------------------------------------------------------- B4 · looping voices keep going
	while not main.audio.synthReady: await root.get_tree().process_frame
	main.audio.resume()
	var h = main.audio.fountain({"x": 0.0, "y": 1.0, "z": 0.0})
	var heli = main.audio.helicopter()
	for i in 30 * 15: main.audio._process(DT)
	check(h != null and h.v != null and not h.v.dead, "B4 fountain still running after 15 s")
	check(heli != null and heli.v != null and not heli.v.dead, "B4 helicopter still running after 15 s")
	h.stop(); heli.stop()

	# ---------------------------------------------------------------- P7 · restart in place == a fresh start
	main.G.phase = "playing"
	for d in main.world.doors.filter(func(d): return d.type == "shutter" and not d.broken).slice(0, 6): main.breakDoor(d)
	main.endPrologue()
	main.puzzleSolved("door"); main.G.inserted = 3; main.puzzleSolved("breaker"); main.consoleAction("light3")
	for p in main.pickups.slice(0, 10): if not p.taken: main.takePickup(p)
	main.throwMeat(); main.player.meat = 1; main.throwMeat()
	for i in 60: main.update(DT); main.input.endFrame()
	var oldLion = main.lion
	var tr0 := Time.get_ticks_usec()
	main.restartGame()
	var tr: float = (Time.get_ticks_usec() - tr0) / 1000.0
	await root.get_tree().process_frame
	var ok7: bool = main.G.phase == "intro" and main.G.step == 0 and not main.G.power and main.G.inserted == 0
	check(ok7, "P7 restart: run state back to the start (phase %s step %d)" % [main.G.phase, main.G.step])
	check(main.world.doors.all(func(d): return not d.broken and not d.collider.get("off", false)), "P7 restart: every shutter closed again")
	check(main.world.cage.door.visible and not main.world.cage.col.get("off", false) and main.lion.cage != null and main.lion != oldLion, "P7 restart: a new lion, locked in the cage")
	check(not main.world.litFloors.has(true) and not main.puzzles.solved.values().has(true) and not main.puzzles.door.collider.get("off", false), "P7 restart: lights off, puzzles locked")
	check(main.pickups.size() > 50 and not main.pickups.any(func(p): return p.taken), "P7 restart: fresh pickups (%d)" % main.pickups.size())
	check(main.player.floor == C.START.f and main.player.cans == 2 and main.player.meat == 0, "P7 restart: you're back where you woke up")
	var navSame := true
	for fi in main.navs.size():
		var n: NavGrid = main.navs[fi]
		var b0 := n.blocked.duplicate()
		n.rebuild(main.world.floors[fi].colliders, main.world.floors[fi].navBlocks, Nav.LION_R)
		if b0 != n.blocked: navSame = false
	check(navSame, "P7 restart: navigation matches a clean build")
	check(tr < 500, "P7 restart takes %.0f ms" % tr)
	main.hud.onStart.call(); main.G.phase = "playing"
	for i in 30: main.update(DT); main.input.endFrame()
	check(main.G.phase == "playing", "P7 restart: plays again after Start")

	# ---------------------------------------------------------------- B5 · restart releases the nav pool
	check(NavGrid._pool.size() > 0, "B5 setup: the nav pool is in use (%d)" % NavGrid._pool.size())
	main.queue_free()
	await root.get_tree().process_frame
	check(NavGrid._pool.size() == 0, "B5 the pool is released with the scene (%d)" % NavGrid._pool.size())

	print("BUGS TEST OK" if fails == 0 else "BUGS TEST %d FAILURES" % fails)
	return 1 if fails else 0
