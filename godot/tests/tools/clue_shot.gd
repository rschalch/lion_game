extends RefCounted
## Windowed: the opening-date plaque and the show poster by the stage, seen from the west wing.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/clue_shot.gd <out dir>
func run(root: Node, args: Array):
	var out: String = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.hud.onStart.call()
	main.input.onLockChange = func(_l): pass
	main.input.unlock()
	main.G.phase = "playing"
	main.hud.showEl("pause", false)
	main.quality.auto = false
	main.G.time = 1500.0; main.G.step = 1
	main.G.pro.stage = 2; main.G.pro.second = true; main.G.pro.saw = true
	main.player.hasTorch = true; main.player.flashlight = true; main.player.battery = 1.0
	var pz = main.puzzles
	for v in [["wide", -24.0, 0.0], ["plaque", -18.5, pz.PLAQUE.z], ["poster", -18.5, pz.POSTER.z]]:
		var tgt: Dictionary = {"x": -17.4, "z": 0.0} if v[0] == "wide" else (pz.PLAQUE if v[0] == "plaque" else pz.POSTER)
		main.player.reset({"f": C.GROUND, "x": v[1], "z": v[2], "yaw": atan2(-(tgt.x - v[1]), -(tgt.z - v[2]))})
		main.hud.clearSubs()
		for i in 60: await root.get_tree().process_frame
		print(v[0], " prompt: ", pz.interaction())
		await load("res://tests/shot.gd").save(root, "%s/clue_%s.png" % [out, v[0]])
	return 0
