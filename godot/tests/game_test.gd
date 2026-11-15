extends RefCounted
## End-to-end: load main.tscn, start, visit places (screenshot + fps), run the story hooks.
var main
func _place(f: int, x: float, z: float, yaw: float, pitch := 0.0) -> void:
	main.player.reset({"f": f, "x": x, "z": z, "yaw": yaw}); main.player.pitch = pitch
func _fps(root: Node, secs: float) -> float:
	var t0 := Time.get_ticks_usec(); var n := 0
	while Time.get_ticks_usec() - t0 < secs * 1e6:
		await root.get_tree().process_frame; n += 1
	return n / ((Time.get_ticks_usec() - t0) / 1e6)
func run(root: Node, args: Array):
	var out: String = args[0]
	var shots: bool = args.size() < 2 or args[1] != "noshots"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.hud.onStart.call()
	main.input.onLockChange = func(_l): pass
	main.input.unlock()
	main.G.phase = "playing"
	main.hud.showEl("pause", false)
	main.quality.auto = false
	var places := [
		["start", C.START.f, C.START.x, C.START.z, C.START.yaw, 0.0],
		["wing", 1, 120.0, 0.0, PI / 2, 0.0],
		["atrium", 1, 0.0, 28.0, 0.0, 0.15],
		["dept", 3, 75.0, 40.0, PI, 0.0],
		["park", 1, 0.0, -290.0, PI, 0.05],
		["street", 1, 60.0, -350.0, PI / 2, 0.0],
		["roof", 8, 120.0, 10.0, -PI / 2, 0.0],
		["parking", 0, 60.0, 30.0, PI / 2, 0.0],
	]
	for p in places:
		_place(p[1], p[2], p[3], p[4], p[5])
		for i in 20: await root.get_tree().process_frame
		var fps: float = await _fps(root, 2.0)
		var M := Performance
		print("PLACE %s fps %.0f  draws %d objs %d prims %dk  cpu %.1f ms" % [p[0], fps, M.get_monitor(M.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), M.get_monitor(M.RENDER_TOTAL_OBJECTS_IN_FRAME), M.get_monitor(M.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000, M.get_monitor(M.TIME_PROCESS) * 1000])
		if shots: await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, p[0]])
	# story: the exit glass holds, then the ten puzzles in order
	var exitDoor = main.world.doors.filter(func(d): return d.get("exit", false))[0]
	main.tryExitGlass(exitDoor)
	print("EXIT GLASS broken=", exitDoor.broken)
	_place(C.START.f, C.START.x, C.START.z, C.START.yaw)
	main.setStep(1); main.refreshStep()
	print("STEP start ", main.G.step, " objective: ", main.objectiveText())
	main.puzzleSolved("door")
	print("STEP door ", main.G.step, " door collider off ", main.puzzles.door.collider.off)
	main.player.fuses = 3
	main.installFuses()
	print("STEP fuses ", main.G.step, " power ", main.G.power)
	for id in ["breaker", "login", "radio", "safe", "pump", "hatch"]:
		main.puzzleSolved(id)
		if main.hud.consoleOpen: main.closeConsole(false)
		print("STEP %s %d power %s hatch %s | %s" % [id, main.G.step, main.G.power, main.world.hatchOpen, main.objectiveText()])
	main.consoleAction("light3"); main.consoleAction("cams"); main.consoleAction("pa2")
	main.onArrive(C.ROOF)
	for id in ["wires", "beacon", "flare"]:
		main.puzzleSolved(id)
		print("STEP %s %d | %s" % [id, main.G.step, main.objectiveText()])
	print("SOLVED ", main.puzzles.count(), "/10")
	main.sim(20)
	print("LION ", main.lion.state, " f", main.lion.floor, " pos ", main.lion.pos)
	_place(8, C.HELIPAD.x, C.HELIPAD.z, 0)
	main.fireFlare()
	main.sim(105)
	print("FINALE step ", main.G.step, " phase ", main.G.phase, " lion ", main.lion.state, " f", main.lion.floor)
	main.sim(8)
	print("END phase ", main.G.phase)
	return 0
