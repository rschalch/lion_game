extends RefCounted
## Windowed: frames a few apart from a still camera, to find what blinks (compare them), and the
## frame time looking down the atrium from the top floor (the floors below drawn).
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/blink_probe.gd <out dir>
var main
func run(root: Node, args: Array):
	var out: String = args[0]
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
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
		["atrium_top", {"f": C.TOP, "x": -9.0, "z": 12.9, "yaw": 0.0}, -1.25],
		["atrium_down", {"f": C.TOP, "x": -9.0, "z": 12.4, "yaw": 0.0}, -1.55],
		["atrium_mid", {"f": C.GROUND + 2, "x": 0.0, "z": 16.0, "yaw": 0.0}, -0.3],
		["gallery1", {"f": C.GROUND + 1, "x": 7.0, "z": 13.0, "yaw": 0.0}, -0.75],
		["gallery4", {"f": C.GROUND + 4, "x": 7.0, "z": 12.8, "yaw": 0.0}, -1.2],
		["corridor", {"f": C.GROUND + 2, "x": 90.0, "z": 0.0, "yaw": -PI / 2}, 0.0],
		["topcorr", {"f": C.TOP, "x": 60.0, "z": 0.0, "yaw": -PI / 2}, 0.0],
	]
	for v in views:
		P.reset(v[1]); P.pitch = v[2]
		for i in 90: await root.get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for i in 60: await root.get_tree().process_frame
		print("%s: %.1f ms/frame  atrium=%s" % [v[0], (Time.get_ticks_usec() - t0) / 60000.0, main.atAtrium()])
		if v[0] == "gallery1": print("lion at f%d %s state %s" % [main.lion.floor, main.lion.pos, main.lion.state])
		for k in 4:
			await load("res://tests/shot.gd").save(root, "%s/blink_%s_%d.png" % [out, v[0], k])
			for i in 3: await root.get_tree().process_frame
		if v[0].begins_with("atrium_") or v[0].begins_with("gallery"):
			main.weather.strike(true)
			for i in 2: await root.get_tree().process_frame
			await load("res://tests/shot.gd").save(root, "%s/blink_%s_flash.png" % [out, v[0]])
			for i in 90: await root.get_tree().process_frame
	return 0
