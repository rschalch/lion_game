extends RefCounted
## The power-on cutscene (scripts/game/power_cut.gd): in Operations you watch the cage open on the
## security monitor; anywhere else the cage simply opens. Also: skipping it, and a restart during it.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _atBreaker(main) -> void:
	var at: Dictionary = C.slotPt(C.OPS_SLOT, 2.0, 5.0)   # a step out from the breaker box on the side wall
	main.player.reset({"f": C.OPS.f, "x": at.x, "z": at.z, "yaw": 0.0})

func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.set_process(false)   # the test steps the game itself (main.sim)
	var P = main.player
	var L = main.lion
	var c: Dictionary = main.world.cage
	var cut = main.cut

	check(not main.cctv.screen.visible, "before the power: the monitor is dark")
	_atBreaker(main)
	check(U.inRect(P.pos.x, P.pos.z, C.OPS.rect), "the breaker box is inside Operations")
	main.rig.setMode("third")
	main.powerOn()
	check(cut.active and main.G.power, "power on in Operations: the cutscene starts")
	check(main.G.pro.stage < 9 and L.cage != null and main._gate == 0.0, "the cage is still shut")
	check(P.frozen and main.rig.mode == "first" and main.cctv.live, "you have no control, first person, the camera is live")
	check(SaveGame.canSave(main) != "", "no saving during it")
	main.input.press("KeyW")
	var p0: Vector3 = P.pos
	main.sim(1.0)
	check(P.pos.distance_to(p0) < 0.01, "W does nothing")
	main.input.release("KeyW")
	main.sim(PowerCut.T_LOCK - 1.0 - 0.2)
	var stand: Dictionary = C.slotPt(C.OPS_SLOT, Cctv.SCREEN_LX, PowerCut.STAND_LD)
	check(U.hypot(P.pos.x - stand.x, P.pos.z - stand.z) < 0.1, "you have walked to the console (%.2f m off)" % U.hypot(P.pos.x - stand.x, P.pos.z - stand.z))
	var to: Vector3 = (main.cctv.centre - P.eye()).normalized()
	check(to.dot(P.lookDir()) > 0.995, "looking at the monitor (%.3f)" % to.dot(P.lookDir()))
	check(main.camera.fov < 40.0, "leaning in (fov %.1f)" % main.camera.fov)
	check(main.cctv.on == 1.0 and main.cctv.screen.visible, "the monitor has a picture")
	check(not main._gateUnlocked and main._gate == 0.0, "still locked just before the lock goes")
	main.sim(1.5)
	check(main._gateUnlocked and main._gate > 0.05 and main._gate < 0.2, "the lock lets go: the gate drifts ajar (%.2f)" % main._gate)
	check(main.G.pro.stage < 9 and L.cage != null and L.cage.get("ajar", false), "the lion is still inside, and has noticed")
	main.sim(PowerCut.T_BURST - cut.t - 0.1)
	var gx: float = c.x - c.bx
	check(L.pos.x - gx < 5.0 and absf(L.pos.z - c.z) < 1.0, "it has come up to the gate (%.1f m from it)" % (L.pos.x - gx))
	main.sim(1.2)
	check(main.G.pro.stage == 9 and c.col.get("off", false), "it goes through: the cage is open")
	check(main._gate > 0.9, "the gate is thrown open (%.2f)" % main._gate)
	check(cut.fear == 1.0, "and you are terrified")
	main.sim(PowerCut.T_END - cut.t + 0.2)
	check(not cut.active and not P.frozen and main.rig.mode == "third" and not main.cctv.live, "the end: control and your camera view back")
	check(main._gate == 1.0 and L.cage == null, "the gate wide open, the lion loose (%s)" % L.state)
	check(cut.fear > 0.5, "the fear lingers (%.2f)" % cut.fear)
	main.rig.setMode("first")
	check(is_equal_approx(main.camera.fov, 60.0), "the normal field of view")
	main.input.press("KeyW")
	p0 = P.pos
	main.sim(0.5)
	check(P.pos.distance_to(p0) > 0.5, "W walks again")
	main.input.release("KeyW")

	# skipped
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	L = main.lion
	check(main._gate == 0.0 and not main._gateUnlocked and not main.cctv.screen.visible and not main.G.power, "a restart: gate shut, monitor dark")
	_atBreaker(main)
	main.powerOn()
	main.sim(2.0)
	check(cut.active, "again: the cutscene")
	main.input.pressed["Space"] = true
	main.update(0.03)
	check(not cut.active and main.G.pro.stage == 9 and main._gate == 1.0 and not P.frozen and P.scripted == null, "Space skips it: cage open, control back")
	check(is_equal_approx(main.camera.fov, 60.0), "the normal field of view")
	main.input.pressed.clear()

	# a restart in the middle of it
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	L = main.lion
	_atBreaker(main)
	main.powerOn(); main.sim(6.0)
	check(cut.active and main._gateUnlocked, "a third time, up to the open lock")
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	L = main.lion
	check(not cut.active and cut.fear == 0.0 and main._gate == 0.0 and not main._gateUnlocked and L.cage != null and not L.cage.get("ajar", false) and main.G.pro.stage < 9,
		"restart during it: no cutscene, the lion locked up again")

	# away from Operations: no cutscene
	P.reset({"f": C.TOP, "x": C.START.x, "z": C.START.z, "yaw": 0.0})
	main.powerOn()
	check(not cut.active and main.G.pro.stage == 9 and main._gate == 1.0, "power on from elsewhere: the cage just opens")
	print("CUTSCENE TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
