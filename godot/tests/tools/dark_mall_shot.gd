extends RefCounted
## Windowed: the mall with the power out, looking along the corridors and up at the ceilings.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/dark_mall_shot.gd <out dir>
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
	main.hud.showEl("pause", false); main.hud.showEl("hud", false)
	main.quality.auto = false
	main.lion.dormant = true
	main.weather._next = 1e9
	var P = main.player
	var views := [
		["corridor_up", {"f": C.GROUND + 2, "x": 90.0, "z": 0.0, "yaw": -PI / 2}, 0.35],
		["corridor_top", {"f": C.TOP, "x": 60.0, "z": 0.0, "yaw": -PI / 2}, 0.15],
		["start", C.START, 0.05],
		["atrium_up", {"f": C.GROUND + 1, "x": -14.0, "z": 12.0, "yaw": -0.8}, 0.45],
		["window", {"f": C.GROUND + 1, "x": -(C.EXT - 12.0), "z": 6.0, "yaw": PI / 2 - 0.2}, 0.05],
		["skylight_up", {"f": C.TOP, "x": -9.0, "z": 13.5, "yaw": 0.0}, 1.0],
		["skylight_roof", {"f": C.ROOF, "x": -9.0, "z": 16.0, "yaw": 0.0}, -0.45],
	]
	for v in views:
		P.reset(v[1]); P.pitch = v[2]
		for i in 60: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/dark_%s.png" % [out, v[0]])
	return 0
