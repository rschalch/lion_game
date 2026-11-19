extends RefCounted
## Windowed, muted (~1 min): frame time with one thing switched off at a time (HUD, game update,
## render scale, MSAA, glow, SSAO, shadows, lights, everything) to see what a frame is spent on.
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/frame_ablate.gd
var main
var vp: RID
func _ms(root: Node, secs := 1.2) -> float:
	for i in 30: await root.get_tree().process_frame
	var t0 := Time.get_ticks_usec(); var n := 0
	while Time.get_ticks_usec() - t0 < secs * 1e6:
		await root.get_tree().process_frame; n += 1
	return (Time.get_ticks_usec() - t0) / 1000.0 / n
func rep(root: Node, what: String) -> void:
	var ms: float = await _ms(root)
	print("ABL %-46s frame %6.2f ms  (process %.2f ms, render cpu %.2f ms, setup cpu %.2f ms, draw calls %d)" % [what, ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(vp), RenderingServer.get_frame_setup_time_cpu(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
func run(root: Node, _args: Array):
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
	var v: Viewport = root.get_viewport()
	vp = v.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	print("ABL vsync mode %d, max_fps %d, low processor %s, window %s focused %s, viewport %s scale %.2f msaa %d" % [DisplayServer.window_get_vsync_mode(), Engine.max_fps, OS.low_processor_usage_mode, str(DisplayServer.window_get_size()), DisplayServer.window_is_focused(), str(v.size), v.scaling_3d_scale, v.msaa_3d])
	main.player.reset({"f": 3, "x": -200.0, "z": 0.0, "yaw": -PI / 2})
	await rep(root, "baseline: wing end to end, Level 2")
	var env: Environment = main.gfx.worldEnv.environment
	print("ABL env: glow %s ssao %s ssil %s sdfgi %s volfog %s fog %s tonemap %d adjust %s" % [env.glow_enabled, env.ssao_enabled, env.ssil_enabled, env.sdfgi_enabled, env.volumetric_fog_enabled, env.fog_enabled, env.tonemap_mode, env.adjustment_enabled])
	main.hud.visible = false; await rep(root, "HUD hidden"); main.hud.visible = true
	main.set_process(false); await rep(root, "main._process off (no game update)"); main.set_process(true)
	var s0 := v.scaling_3d_scale
	v.scaling_3d_scale = 0.5; await rep(root, "3D render scale 0.5"); v.scaling_3d_scale = s0
	var m0 := v.msaa_3d
	v.msaa_3d = Viewport.MSAA_DISABLED; await rep(root, "MSAA off"); v.msaa_3d = m0
	var g := env.glow_enabled; env.glow_enabled = false; await rep(root, "glow off"); env.glow_enabled = g
	var vf := env.volumetric_fog_enabled; env.volumetric_fog_enabled = false; await rep(root, "volumetric fog off"); env.volumetric_fog_enabled = vf
	var ao := env.ssao_enabled; env.ssao_enabled = false; await rep(root, "SSAO off"); env.ssao_enabled = ao
	var lights: Array = main.find_children("*", "Light3D", true, false)
	var sh := []
	var nsh := 0
	for l in lights:
		sh.append(l.shadow_enabled)
		if l.shadow_enabled and l.visible: nsh += 1
		l.shadow_enabled = false
	await rep(root, "all shadows off (%d of %d lights cast)" % [nsh, lights.size()])
	for i in lights.size(): lights[i].shadow_enabled = sh[i]
	var vis := []
	for l in lights: vis.append(l.visible); l.visible = false
	await rep(root, "all lights hidden")
	for i in lights.size(): lights[i].visible = vis[i]
	for f in main.world.floors.size(): pass
	var hidden := []
	for c in main.get_children():
		if c is Node3D and c.visible and not (c is Camera3D): hidden.append(c); c.visible = false
	main.set_process(false)
	await rep(root, "every 3D node hidden, no game update")
	main.hud.visible = false
	await rep(root, "…and the HUD hidden too (empty frame)")
	main.hud.visible = true; main.set_process(true)
	for c in hidden: c.visible = true
	# particles / multimesh / other processing nodes
	var kinds := {}
	var stack: Array[Node] = [root]
	var n := 0
	while stack.size():
		var x: Node = stack.pop_back(); n += 1
		for c in x.get_children(): stack.append(c)
		kinds[x.get_class()] = kinds.get(x.get_class(), 0) + 1
	var ks := kinds.keys(); ks.sort_custom(func(a, b): return kinds[a] > kinds[b])
	var s := ""
	for k in ks.slice(0, 14): s += "%s %d  " % [k, kinds[k]]
	print("ABL nodes %d: %s" % [n, s])
	return 0
