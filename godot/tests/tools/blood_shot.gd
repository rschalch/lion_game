extends RefCounted
## Windowed: a fall down the East Court well from Level 1, a crawl, and the blood trail behind you, looked
## at from where you lie and from the camera's top view.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/blood_shot.gd <out dir>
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
	main.lion.dormant = true
	main.world.litFloors[C.GROUND] = true
	var P = main.player
	P.hasTorch = true; P.flashlight = true; P.battery = 1.0
	main.lion.reset({"f": 6, "x": -120.0, "z": 0.0}); main.lion.dormant = true
	P.reset({"f": 2, "x": C.CC + 4.0, "z": -9.6, "yaw": PI})
	main.input.keys["KeyW"] = true
	for i in 6: await root.get_tree().process_frame
	main.input.pressed["Space"] = true
	for i in 150: await root.get_tree().process_frame
	# crawl away from the void, curving
	for i in 360:
		P.yaw += 0.006
		await root.get_tree().process_frame
	main.input.keys.clear()
	print("f", P.floor, " injured ", P.injured, " marks ", main._bloodN)
	# turn round and look down at the trail
	P.yaw += PI; P.pitch = -0.75
	main.hud.clearSubs()
	for i in 20: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/blood_trail.png" % out)
	return 0
