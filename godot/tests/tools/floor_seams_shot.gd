extends RefCounted
## Windowed, muted: floor tile seams on a few levels, lights on.
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/floor_seams_shot.gd <out dir> [tag]
var main
func shot(root: Node, out: String, name: String, f: int, x: float, z: float, lx: float, ly: float, lz: float, wait := 40) -> void:
	main.player.reset({"f": f, "x": x, "z": z, "yaw": atan2(-(lx - x), -(lz - z))}); main.player.flashlight = false
	main.player.pitch = atan2(ly - 1.7, Vector2(lx - x, lz - z).length())
	for i in wait: await root.get_tree().process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("LOOK %s saved" % name)
func run(root: Node, args: Array):
	var out: String = args[0]
	var tag: String = args[1] if args.size() > 1 else ""
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.hud.onStart.call()
	main.input.onLockChange = func(_l): pass
	main.input.unlock()
	main.G.phase = "playing"; main.hud.showEl("pause", false)
	main.quality.auto = false
	main.lion.dormant = true; main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0})
	for f in [2, 3, 4]:
		main.world.litFloors[f] = true
		await shot(root, out, "floor%d%s" % [f, tag], f, -60.0, 0.0, -75.0, 0.0, 0.0)
	# marble: the atrium on the ground floor, an outer court on Level 1
	main.world.litFloors[C.GROUND] = true
	await shot(root, out, "atrium%s" % tag, C.GROUND, 24.0, 14.0, 6.0, 0.0, 4.0)
	await shot(root, out, "court%s" % tag, 2, C.CC - 12.0, 12.0, C.CC, 0.0, 2.0)
	# a corner palm of the atrium, under the floor above
	await shot(root, out, "palm%s" % tag, C.GROUND, 20.0, 20.0, 31.0, 5.0, 31.0)
	# an escalator in an outer court (they vanished up close when their batches sat in the centre chunk)
	main.world.litFloors[2] = true
	await shot(root, out, "court_esc%s" % tag, 2, C.CC - 9.0, 8.0, C.CC, 3.0, 22.0)
	return 0
