extends RefCounted
## Windowed: the power-on cutscene (scripts/game/power_cut.gd) from the breaker box, a frame saved
## at each beat (named by its time), plus the monitor's own picture (cctv_*.png).
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/cutscene_shot.gd <out dir> [t,t,...]
const TIMES := [0.4, 1.6, 3.0, 4.4, 5.6, 8.6, 9.6, 9.9, 10.3, 11.5, 14.8, 16.5]
func run(root: Node, args: Array):
	var out: String = args[0]
	var times: Array = TIMES
	if args.size() > 1: times = Array(str(args[1]).split(",")).map(func(s): return float(s))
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
	main.G.time = 1500.0; main.G.step = 3; main.G.inOps = true; main.G.inserted = 3; main._showBreakers()
	main.G.pro.stage = 2; main.G.pro.second = true; main.G.pro.saw = true
	var at: Dictionary = C.slotPt(C.OPS_SLOT, 2.0, 5.0)
	var b: Dictionary = C.OPS.breaker
	main.player.reset({"f": C.OPS.f, "x": at.x, "z": at.z, "yaw": atan2(-(b.x - at.x), -(b.z - at.z))})
	main.player.hasTorch = true; main.player.flashlight = true; main.player.battery = 1.0
	main.hud.clearSubs()
	for i in 90: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/cut_before.png" % out)
	main.puzzleSolved("breaker")
	var next := 0
	while next < times.size():
		await root.get_tree().process_frame
		var t: float = main.cut.t if main.cut.active else main.cut.t + 99.0
		if not main.cut.active and next < times.size() and times[next] <= PowerCut.T_END: next = times.size() - 1
		if t >= times[next] or not main.cut.active:
			if not main.cut.active:
				for i in 50: await root.get_tree().process_frame
			await load("res://tests/shot.gd").save(root, "%s/cut_%04.1f.png" % [out, times[next]])
			await RenderingServer.frame_post_draw
			main.cctv.vp.get_texture().get_image().save_png("%s/cctv_%04.1f.png" % [out, times[next]])
			print("t %.1f lion %s (%.1f, %.1f) gate %.2f fov %.1f dist %.1f" % [main.cut.t, main.lion.state, main.lion.pos.x, main.lion.pos.z, main._gate, main.camera.fov, main.lion.dist])
			next += 1
	return 0
