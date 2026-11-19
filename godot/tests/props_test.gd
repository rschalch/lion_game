extends RefCounted
## Screenshots of the Kenney props in the mall, car park and city.
var main
func run(root: Node, args: Array):
	# the screenshot folder: args[0], else the Makefile's default (B51: crashed without one)
	var out: String = args[0] if args.size() else OS.get_temp_dir().path_join("closing-time-shots")
	DirAccess.make_dir_recursive_absolute(out)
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
	
	if args.size() > 1 and args[1] == "lit":
		main.setStep(2); main.player.fuses = 3; main.installFuses(); main.puzzleSolved("breaker")
		for f in range(0, 8): main.consoleAction("light%d" % f)
	# free camera: [name, floor, eye x, eye y (above the floor), eye z, look-at x, y, z]
	var shots := [
		["p_sofas", 1, -56.0, 2.6, 0.0, -64.0, 0.4, -8.0],
		["p_market", 1, -70.0, 2.4, 4.0, -74.0, 0.8, 0.0],
		["p_cafe", 1, -140.0, 3.0, -42.0, -148.0, 0.5, -50.0],
		["p_atrium", 1, 0.0, 3.0, 26.0, 0.0, 0.5, 10.0],
		["p_parking", 0, 60.0, 2.4, 30.0, 70.0, 0.5, 40.0],
		["p_street", 1, 60.0, 3.0, -350.0, 40.0, 0.5, -350.0],
		["p_court", 1, -160.0, 3.0, 0.0, -190.0, 2.0, 0.0],
		["p_store", 3, -60.0, 2.4, 6.0, -60.0, 0.8, 20.0],
	]
	# the camera is set after the game's own camera update, just before each frame is drawn
	var cam := {"t": null}
	RenderingServer.frame_pre_draw.connect(func(): if cam.t != null: main.camera.global_transform = cam.t)
	for p in shots:
		var y0: float = p[1] * C.H
		main.player.reset({"f": p[1], "x": p[2], "z": p[4], "yaw": 0.0})   # lights and floors follow the player
		var t := Transform3D(Basis(), Vector3(p[2], y0 + p[3], p[4]))
		cam.t = t.looking_at(Vector3(p[5], y0 + p[6], p[7]), Vector3.UP)
		for i in 40: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, p[0]])
