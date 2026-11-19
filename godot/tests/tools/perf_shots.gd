extends RefCounted
## Windowed (needs a GPU): VRAM after every texture is drawn, then draw calls, objects, triangles
## and GPU time at a few places, with a screenshot of each.
##   godot --path godot res://tests/runner.tscn -- res://tests/tools/perf_shots.gd <out dir>
var main

func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else "user://"
	var t0 := Time.get_ticks_msec()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	print("PERF textures drawn %.1f s after start, %d textures" % [(Time.get_ticks_msec() - t0) / 1000.0, Tex.stats.textures])
	main.hud.onStart.call()
	main.input.onLockChange = func(_l): pass
	main.input.unlock()
	main.G.phase = "playing"
	main.hud.showEl("pause", false)
	main.quality.auto = false
	main.lion.dormant = true
	main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0})
	var vp := root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	# [name, floor, eye x, eye z, look x, look y, look z, lights on]: the player turns to look
	var ft: Dictionary = main.world.fountains[1]
	var shots := [
		["s_corridor", 3, -60.0, 0.0, -160.0, 1.5, 0.0, false],
		["s_wing", 3, -200.0, 0.0, 200.0, 2.0, 0.0, false],
		["s_atrium", 1, 0.0, 30.0, 0.0, 3.0, 0.0, false],
		["s_fountain", 1, ft.x + ft.r + 7.0, ft.z + 3.0, ft.x, 2.0, ft.z, true],
		["s_parking", 0, 60.0, 30.0, 90.0, 0.5, 40.0, false],
		["s_street", 1, 60.0, -350.0, 0.0, 1.0, -350.0, false],
		["s_roof", 8, 60.0, 0.0, 120.0, 1.0, 0.0, false],
	]
	for p in shots:
		var f: int = p[1]
		for k in main.world.litFloors.size(): main.world.litFloors[k] = false
		if p[7]: main.world.litFloors[f] = true
		var ex: float = p[2]; var ez: float = p[3]
		main.player.reset({"f": f, "x": ex, "z": ez, "yaw": atan2(-(p[4] - ex), -(p[6] - ez))}); main.player.flashlight = false
		main.player.pitch = atan2(p[5] - 1.7, Vector2(p[4] - ex, p[6] - ez).length())
		for i in 40: await root.get_tree().process_frame
		var gpu := 0.0
		for i in 20:
			await root.get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		print("PERF %-11s draw calls %5d  objects %5d  primitives %6.2f M  gpu %.2f ms" % [p[0],
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, gpu / 20.0])
		await load("res://tests/shot.gd").save(root, "%s/%s.png" % [out, p[0]])
	print("PERF video memory %.0f MB (textures %.0f MB, buffers %.0f MB), static memory %.0f MB" % [
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, OS.get_static_memory_usage() / 1048576.0])
	return 0
