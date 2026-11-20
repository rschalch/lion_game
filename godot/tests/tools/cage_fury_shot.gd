extends RefCounted
## Windowed: you stand right at the bars of the show cage and the lion goes for you through them
## (Lion._cageFury): frames of the slam, the rearing and the swipes, named by move and time.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/cage_fury_shot.gd <out dir> [first|third]
var main
func run(root: Node, args: Array):
	var out: String = args[0]
	var mode: String = args[1] if args.size() > 1 else "third"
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
	var c: Dictionary = main.world.cage
	main.G.pro.cage = true
	# outside the south bars, facing in
	main.player.reset({"f": c.f, "x": c.x + 3.0, "z": c.z - (c.bz + 0.45), "yaw": PI}); main.player.pitch = 0.25 if mode == "first" else -0.05
	main.player.lift = 0.5; main.player.pos.y += 0.5   # up on the stage
	main.player.flashlight = true; main.player.battery = 1.0
	main.rig.setMode(mode)
	var L = main.lion
	var shots := 0
	var seen := {}
	for i in 60 * 16:
		await root.get_tree().process_frame
		if i % 60 == 0: print("t%d player %s %s pos %s dist %.2f fury '%s' act '%s' roarPose %.1f" % [i / 60, main.player.pos, L.state, L.pos, L.dist, L.fury, L.act, L.roarPose])
		var key := "%s_%d" % [L.fury, int(L.furyT / 0.2)]
		if L.fury != "" and not seen.has(key) and shots < 40:
			seen[key] = true; shots += 1
			await load("res://tests/shot.gd").save(root, "%s/fury_%02d_%s_%.1f.png" % [out, shots, L.fury, L.furyT])
	print("strikes: %d" % main.G.pro.lunges)
	return 0
