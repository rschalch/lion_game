extends RefCounted
## Windowed (needs a GPU): the same spots with different floors' lights on, to judge how a lit
## floor reads, from itself and from across the atrium.
##   godot --path godot res://tests/runner.tscn -- res://tests/tools/lights_shot.gd <out dir>
var main

func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else "user://"
	AudioServer.set_bus_mute(0, true)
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
	main.lion.dormant = true
	main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0})
	# [name, floor, eye x, eye z, look x, look y (floor-relative), look z, lights]
	# lights: "off" (none), "on" (only this floor), "others" (every floor but this one)
	var spots := [
		["corridor", 3, -60.0, 0.0, -160.0, 1.5, 0.0, ["off", "on"]],
		["wing", 2, -200.0, 0.0, 200.0, 2.0, 0.0, ["off", "on"]],
		["atrium_up", 3, 0.0, 15.0, 0.0, 10.0, -14.0, ["on", "others"]],
		["atrium_down", 3, 0.0, 15.0, 0.0, -6.0, -14.0, ["on", "others"]],
	]
	for p in spots:
		for mode in p[7]:
			var f: int = p[1]
			for k in main.world.litFloors.size():
				main.world.litFloors[k] = (mode == "on" and k == f) or (mode == "others" and k != f)
				main.world.M.fixtures[k].emission_energy_multiplier = 0.8 if main.world.litFloors[k] else 0.0
			var ex: float = p[2]; var ez: float = p[3]
			main.player.reset({"f": f, "x": ex, "z": ez, "yaw": atan2(-(p[4] - ex), -(p[6] - ez))}); main.player.flashlight = false
			main.player.pitch = atan2(p[5] - 1.7, Vector2(p[4] - ex, p[6] - ez).length())
			for i in 120: await root.get_tree().process_frame
			await load("res://tests/shot.gd").save(root, "%s/%s_%s.png" % [out, p[0], mode])
	return 0
