extends RefCounted
## Screenshots of the hanging wayfinding signs (windowed run).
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
	var g: Dictionary = C.GALLERIES[0]
	var places := [
		["g_west", 1, -24.0, 2.0, PI / 2, 0.12],
		["l2_west", 3, -24.0, 2.0, PI / 2, 0.12],
		["l2_back", 3, -110.0, 2.0, -PI / 2, 0.12],
		["gallery", 2, g.armA.ox, g.armA.oz - 6.0, 0.0, 0.12],
	]
	for p in places:
		main.player.reset({"f": p[1], "x": p[2], "z": p[3], "yaw": p[4]}); main.player.pitch = p[5]
		for i in 40: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, p[0]])
