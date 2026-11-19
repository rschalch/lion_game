extends RefCounted
## Windowed: the same views without and at the peak of a close lightning strike (atrium gallery,
## a court's curtain wall, the roof), and a dark corridor with only a few stores lit.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/weather_shot.gd <out dir>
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
	main.weather._next = 1e9   # no strikes but ours
	var P = main.player
	var views := [
		["atrium", {"f": C.GROUND + 3, "x": -16.0, "z": 14.0, "yaw": -0.9}, -0.35],
		["court", {"f": C.GROUND + 1, "x": -(C.EXT - 8.0), "z": 6.0, "yaw": PI / 2 - 0.2}, 0.05],
		["roof", {"f": C.ROOF, "x": 20.0, "z": 20.0, "yaw": 0.6}, -0.05],
		["corridor", {"f": C.GROUND + 2, "x": 90.0, "z": 0.0, "yaw": -PI / 2}, -0.02],
		["street", {"f": C.GROUND, "x": C.EXT + 14.0, "z": 10.0, "yaw": -PI / 2 + 0.3}, 0.08],
		["roofedge", {"f": C.ROOF, "x": 40.0, "z": 6.0, "yaw": -PI / 2}, -0.25],
	]
	for v in views:
		P.reset(v[1]); P.pitch = v[2]
		for i in 60: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/storm_%s_dark.png" % [out, v[0]])
		if v[0] == "corridor": continue
		main.weather.strike(true)
		# put the bolt in front of the camera, so the shot shows it
		var yaw: float = v[1].yaw
		main.weather.boltAz = atan2(-cos(yaw), -sin(yaw)) + 0.25
		for i in 2: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/storm_%s_flash.png" % [out, v[0]])
		for i in 90: await root.get_tree().process_frame
	return 0
