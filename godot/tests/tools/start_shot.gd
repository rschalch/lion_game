extends RefCounted
## Windowed: where you wake (the top-floor cinema, screen off), the cage seen down the West wing,
## and the cage from a gallery above the atrium.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/start_shot.gd <out dir>
var main
func _shot(root: Node, out: String, name: String, frames := 60) -> void:
	for i in frames: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, name])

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
	var P = main.player
	await _shot(root, out, "start_cinema_dark", 90)
	# the torch shop next door, from the corridor: shut, lit display case behind the glass
	var t: Dictionary = main.world.torchShops.filter(func(s): return s.f == C.TOP)[0]
	var face := func(x: float, z: float, tx: float, tz: float, pitch: float) -> void:
		P.reset({"f": C.TOP, "x": x, "z": z, "yaw": atan2(-(tx - x), -(tz - z))}); P.pitch = pitch
	var ox: float = t.door.x + (t.door.x - t.x) * 3.0
	var oz: float = t.door.z + (t.door.z - t.z) * 3.0
	face.call(ox, oz, t.x, t.z, -0.08)
	await _shot(root, out, "torch_shop_front")
	var g: Dictionary = main.world.doors.filter(func(d): return d.get("smash", false) and d.f == C.TOP)[0]
	main.smashGlass(g)
	P.hasTorch = true; P.flashlight = true; P.battery = 1.0
	face.call(t.door.x, t.door.z, t.x + (t.x - t.door.x) * 8.0, t.z + (t.z - t.door.z) * 8.0, -0.1)
	await _shot(root, out, "torch_shop_inside")
	P.flashlight = true; P.battery = 1.0
	await _shot(root, out, "start_cinema", 10)
	P.reset({"f": C.GROUND, "x": -40.0, "z": 3.0, "yaw": -PI / 2}); P.pitch = -0.05
	await _shot(root, out, "start_wing_view")
	P.reset({"f": C.GROUND + 2, "x": -14.0, "z": 13.0, "yaw": -PI / 2 + 0.6}); P.pitch = -0.7
	await _shot(root, out, "start_gallery_view")
	return 0
