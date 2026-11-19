extends RefCounted
## Full-screen frame rate at several render resolutions (run with -- res://tests/fs_test.gd out --fullscreen).
func _fps(root: Node, secs: float) -> float:
	var t0 := Time.get_ticks_usec(); var n := 0
	while Time.get_ticks_usec() - t0 < secs * 1e6:
		await root.get_tree().process_frame; n += 1
	return n / ((Time.get_ticks_usec() - t0) / 1e6)
func run(root: Node, args: Array):
	# the screenshot folder: args[0], else the Makefile's default (B51: crashed without one)
	var out: String = args[0] if args.size() else OS.get_temp_dir().path_join("closing-time-shots")
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	for i in 30: await root.get_tree().process_frame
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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("window ", DisplayServer.window_get_size(), " ui ", root.get_viewport().get_visible_rect().size)
	var places := [["start", C.START.f, C.START.x, C.START.z, C.START.yaw], ["wing", 1, 120.0, 0.0, PI / 2], ["park", 1, 0.0, -290.0, PI], ["street", 1, 60.0, -350.0, PI / 2]]
	var vp: Viewport = root.get_viewport()
	for res in [["High", 0, 0], ["Medium", 1, 0], ["Low", 2, 0], ["High at 1440", 0, 1440], ["High native", 0, 9999]]:
		main.quality.level = res[1]
		main.quality.renderScale = 0.0 if res[2] == 0 else minf(1.0, float(res[2]) / DisplayServer.window_get_size().y)
		main.quality.apply()
		var line := "%s (render %dp):" % [res[0], roundi(DisplayServer.window_get_size().y * vp.scaling_3d_scale)]
		for p in places:
			main.player.reset({"f": p[1], "x": p[2], "z": p[3], "yaw": p[4]}); main.player.pitch = 0.0
			for i in 20: await root.get_tree().process_frame
			line += "  %s %.0f" % [p[0], await _fps(root, 1.5)]
		print(line)
	main.hud.visible = true
	main.hud.openSettings("pause")
	for i in 5: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out + "/settings_fs.png")
