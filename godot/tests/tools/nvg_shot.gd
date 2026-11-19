extends RefCounted
## Windowed: the same dark views with and without the night-vision goggles, the goggles on the torch
## shop's display case, and a lightning strike seen through them.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/nvg_shot.gd <out dir>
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
	P.hasNvg = true; P.hasTorch = true
	# the goggles on the display case
	var t: Dictionary = main.world.torchShops.filter(func(s): return s.f == C.TOP)[0]
	var dx: float = t.door.x - t.x; var dz: float = t.door.z - t.z
	P.reset({"f": C.TOP, "x": t.x + dx * 0.35, "z": t.z + dz * 0.35, "yaw": atan2(dx, dz)}); P.pitch = -0.5
	P.flashlight = true
	for i in 60: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/nvg_case.png" % out)
	P.flashlight = false
	var views := [
		["corridor", {"f": C.GROUND + 2, "x": 90.0, "z": 0.0, "yaw": -PI / 2}, 0.0],
		["start", C.START, 0.05],
		["cage", {"f": C.GROUND + 1, "x": 7.0, "z": 13.0, "yaw": 0.0}, -0.75],
	]
	for v in views:
		P.reset(v[1]); P.pitch = v[2]
		P.nvg = false
		for i in 60: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/nvg_%s_off.png" % [out, v[0]])
		P.nvg = true
		for i in 60: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/nvg_%s_on.png" % [out, v[0]])
	main.weather.strike(true)
	for i in 2: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/nvg_cage_flash.png" % out)
	return 0
