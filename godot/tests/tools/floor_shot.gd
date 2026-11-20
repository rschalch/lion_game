extends RefCounted
## Windowed: top-down, unshaded views of the floor tiling (texture only, no lighting) on a few floors,
## to check the tile grid runs on unbroken across the floor pieces.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/floor_shot.gd <out dir>
func run(root: Node, args: Array):
	var out: String = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.G.phase = "playing"
	main.hud.visible = false
	for c in main.hud.get_children(): if c is CanvasItem: c.visible = false
	root.get_viewport().debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(cam)
	# [name, floor, x, z, size (m)]
	for v in [["atrium_edge", 1, -26.0, 0.0, 30.0], ["west_wing", 1, -60.0, 0.0, 40.0], ["ground_west", 0, -30.0, 6.0, 30.0], ["top_east", C.TOP, 40.0, 0.0, 40.0]]:
		main.player.reset({"f": v[1], "x": v[2], "z": v[3] + 200.0, "yaw": 0.0})
		cam.size = v[4]
		cam.near = 0.05; cam.far = 3.0
		cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)), Vector3(v[2], v[1] * C.H + 2.5, v[3]))
		cam.make_current()
		for i in 30: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/floor_%s.png" % [out, v[0]])
	return 0
