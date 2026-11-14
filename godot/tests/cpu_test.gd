extends RefCounted
func run(root: Node, _args):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"; main.lion.dormant = false
	main.player.reset({"f": 1, "x": 120.0, "z": 0.0, "yaw": PI / 2})
	var parts := {
		"update": func(): main.update(1.0 / 60),
		"pool": func(): main.pool.update(1.0 / 60, main.player.pos.x, main.player.pos.y + 1.5, main.player.pos.z, 1, main.world.litFloors),
		"lion": func(): main.lion.update(1.0 / 60, main.player, main.computeEnv()),
		"player": func(): main.player.update(1.0 / 60, main.input, main.floorColliders, 0.0022, main.onStep),
		"decor": func(): main.updateDecor(1.0 / 60),
		"interact": func(): main.currentInteraction(),
		"map": func(): main.hud.drawMap(main.player, main.markers(), null),
		"hudtick": func(): main.hud.tick(1.0 / 60),
		"rig": func(): main.rig.update(main.player, 1.0 / 60),
		"lights": func(): main.updateLights(1.0 / 60),
		"flash": func(): main.updateFlashlight(1.0 / 60),
	}
	for k in parts:
		var t0 := Time.get_ticks_usec()
		for i in 60: parts[k].call()
		print("CPU %-9s %.2f ms" % [k, (Time.get_ticks_usec() - t0) / 60000.0])
	return 0
