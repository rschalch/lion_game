extends RefCounted
## Screenshots of the escape puzzles: the props and clues in the world, then every puzzle panel.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/puzzle_shots.gd <out dir>
var main
func run(root: Node, args: Array):
	var out: String = args[0]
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
	main.lion.dormant = true; main.lion.reset({"f": 0, "x": 60.0, "z": 30.0})
	var P = main.puzzles
	var views := [
		["plaque", C.GROUND, P.PLAQUE.x - 2.2, P.PLAQUE.z - 0.3, -PI / 2, -0.12],
		["poster", C.GROUND, P.POSTER.x - 2.4, P.POSTER.z + 0.3, -PI / 2, -0.08],
		["opsdoor", P.DOOR.f, P.DOOR.x + 0.8, P.DOOR.z + 2.6, 0.0, -0.1],
		["safe", P.SAFE.f, P.SAFE.x + 2.2, P.SAFE.z + 0.4, PI / 2, -0.2],
		["pump", C.TOP, P.PUMP.x - 2.4, (P.PUMP.z + P.HATCHLOCK.z) / 2, -PI / 2, -0.05],
		["roof", C.ROOF, C.HELIPAD.x - 16, 0.0, -PI / 2, -0.12],
	]
	for v in views:
		main.player.reset({"f": v[1], "x": v[2], "z": v[3], "yaw": v[4]}); main.player.pitch = v[5]
		main.player.flashlight = true; main.player.battery = 1.0
		for i in 30: await root.get_tree().process_frame
		var it = main.currentInteraction()
		print("VIEW %s prompt: %s" % [v[0], it.text if it else "-"])
		await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, v[0]])
	main.G.power = true
	for i in 3: P.notesFound[i] = i != 1
	for id in P.ORDER:
		P.openPuzzle(id)
		for i in 20: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/panel_%s.png" % [out, id])
		main.closeConsole(false)
	return 0
