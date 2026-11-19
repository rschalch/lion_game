extends RefCounted
## Windowed, muted (~1 min): real frame time with v-sync off at seven places, dark and lit, the
## three cameras and the three quality levels, plus a run down the Level 2 wings counting hitches.
## On this Mac the frame time is capped near 10 ms even for an empty frame (see frame_ablate.gd).
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/frame_bench.gd <out dir>
## Windowed, muted: real frame time (v-sync off) at a few places, dark and lit, three camera modes.
var main
func _ms(root: Node, secs := 1.5) -> Array:
	var t0 := Time.get_ticks_usec(); var n := 0; var worst := 0.0; var last := t0
	while Time.get_ticks_usec() - t0 < secs * 1e6:
		await root.get_tree().process_frame; n += 1
		var now := Time.get_ticks_usec(); worst = maxf(worst, (now - last) / 1000.0); last = now
	return [(Time.get_ticks_usec() - t0) / 1000.0 / n, worst]
func run(root: Node, args: Array):
	var out: String = args[0]
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("GPU window %s, quality %s, renderer %s" % [str(DisplayServer.window_get_size()), str(main.quality.get("level")), RenderingServer.get_video_adapter_name()])
	var ft: Dictionary = main.world.fountains[1]
	var shots := [
		["corridor L2", 3, -60.0, 0.0, -160.0, 1.5, 0.0],
		["wing end to end L2", 3, -200.0, 0.0, 200.0, 2.0, 0.0],
		["atrium G", 1, 0.0, 30.0, 0.0, 3.0, 0.0],
		["fountain G", 1, ft.x + ft.r + 7.0, ft.z + 3.0, ft.x, 2.0, ft.z],
		["car park", 0, 60.0, 30.0, 90.0, 0.5, 40.0],
		["street", 1, 60.0, -350.0, 0.0, 1.0, -350.0],
		["roof", 8, 60.0, 0.0, 120.0, 1.0, 0.0],
	]
	for p in shots:
		var f: int = p[1]
		for lit in [false, true]:
			if lit and (f == 8): continue
			for k in main.world.litFloors.size(): main.world.litFloors[k] = false
			if lit: main.world.litFloors[f] = true
			var ex: float = p[2]; var ez: float = p[3]
			main.player.reset({"f": f, "x": ex, "z": ez, "yaw": atan2(-(p[4] - ex), -(p[6] - ez))}); main.player.flashlight = true
			main.player.pitch = atan2(p[5] - 1.7, Vector2(p[4] - ex, p[6] - ez).length())
			for i in 60: await root.get_tree().process_frame
			var r: Array = await _ms(root)
			print("GPU %-20s %-5s frame %6.2f ms (%4.0f fps, worst %5.1f ms)  draw calls %5d  objects %5d  primitives %5.2f M" % [p[0], "lit" if lit else "dark", r[0], 1000.0 / r[0], r[1],
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6])
			if p[0] == "corridor L2" or p[0] == "atrium G":
				var img := root.get_viewport().get_texture().get_image()
				img.save_png("%s/%s_%s.png" % [out, p[0].replace(" ", "_"), "lit" if lit else "dark"])
	# camera modes at the atrium, dark
	for k in main.world.litFloors.size(): main.world.litFloors[k] = false
	main.player.reset({"f": 1, "x": 0.0, "z": 30.0, "yaw": 0.0})
	for m in 3:
		for i in 60: await root.get_tree().process_frame
		var r: Array = await _ms(root)
		print("GPU camera %-6s frame %6.2f ms (%4.0f fps, worst %5.1f ms)  draw calls %5d  primitives %5.2f M" % [main.rig.mode, r[0], 1000.0 / r[0], r[1], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6])
		main.hud.mode(main.rig.cycle())
	# quality levels in the corridor
	main.rig.setMode("first")
	main.player.reset({"f": 3, "x": -200.0, "z": 0.0, "yaw": -PI / 2})
	for q in 3:
		var nm = main.quality.cycle()
		for i in 60: await root.get_tree().process_frame
		var r: Array = await _ms(root)
		print("GPU quality %-8s frame %6.2f ms (%4.0f fps)" % [str(nm), r[0], 1000.0 / r[0]])
	# a hitch test: walk the length of a wing at sprint speed, and ride floors
	main.player.reset({"f": 3, "x": -200.0, "z": 0.0, "yaw": -PI / 2})
	var worst := 0.0; var over := 0; var n := 0; var last := Time.get_ticks_usec(); var sum := 0.0
	while main.player.pos.x < 200.0 and n < 20000:
		main.player.pos.x += 7.4 * 0.016
		await root.get_tree().process_frame
		var now := Time.get_ticks_usec(); var ms := (now - last) / 1000.0; last = now
		n += 1; sum += ms; worst = maxf(worst, ms)
		if ms > 33.0: over += 1
	print("GPU moving through the Level 2 wings: %d frames, avg %.2f ms, worst %.1f ms, frames over 33 ms: %d" % [n, sum / n, worst, over])
	print("GPU video memory %.0f MB (textures %.0f MB, buffers %.0f MB), static memory %.0f MB" % [
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, OS.get_static_memory_usage() / 1048576.0])
	return 0
