extends RefCounted
## Windowed, muted (~1 min): screenshots for BUGS.md B24 (neon signs at 0 and 25 s), B25 (the
## street, the district corners, the south edge) and B26 (the street with the ground-floor lights on).
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/audit_shots.gd <out dir>
var main
func shot(root: Node, out: String, name: String, f: int, x: float, z: float, lx: float, ly: float, lz: float, wait := 40) -> void:
	main.player.reset({"f": f, "x": x, "z": z, "yaw": atan2(-(lx - x), -(lz - z))}); main.player.flashlight = true
	main.player.pitch = atan2(ly - 1.7, Vector2(lx - x, lz - z).length())
	for i in wait: await root.get_tree().process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("LOOK %s saved (player %.0f, %.0f f%d)" % [name, x, z, f])
func run(root: Node, args: Array):
	var out: String = args[0]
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
	# neon signs: a Level 1 wing right after start, then after 25 s of play
	await shot(root, out, "neon_t0", 2, -60.0, 0.0, -160.0, 3.0, 0.0, 30)
	for i in 1500: await root.get_tree().process_frame
	await shot(root, out, "neon_t25", 2, -60.0, 0.0, -160.0, 3.0, 0.0, 5)
	# the street: torch on, looking along the road and down at it
	await shot(root, out, "street_road", 1, 60.0, -350.0, 0.0, 0.0, -350.0)
	await shot(root, out, "street_down", 1, 60.0, -350.0, 62.0, 0.0, -352.0)
	var E: float = C.CITY_EXT
	await shot(root, out, "corner_in", 1, E - 15, -(E - 15), 0.0, 0.5, 0.0)
	await shot(root, out, "corner_down", 1, E - 15, -(E - 15), E - 18, 0.0, -(E - 18))
	await shot(root, out, "edge_mid", 1, 0.0, -(E - 10), 100.0, 0.5, -(E - 10))
	# ground floor lit, standing outside
	main.world.litFloors[1] = true
	await shot(root, out, "street_ground_lit", 1, 60.0, -350.0, 0.0, 1.0, -350.0)
	main.world.litFloors[1] = false
	# third person on an escalator
	return 0
