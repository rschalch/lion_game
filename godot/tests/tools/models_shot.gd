extends RefCounted
## Windowed, muted: screenshots of the player, the escalators, the mannequins and the helicopter.
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/models_shot.gd <out dir>
var main
var cam: Camera3D
func look(root: Node, out: String, name: String, f: int, px: float, pz: float, from: Vector3, to: Vector3, wait := 30) -> void:
	main.player.reset({"f": f, "x": px, "z": pz, "yaw": main.player.yaw})
	cam.position = from; cam.look_at(to, Vector3.UP); cam.current = true
	for i in wait: await root.get_tree().process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("LOOK ", name)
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
	cam = Camera3D.new(); cam.fov = 50; main.add_child(cam)
	for f in main.world.litFloors.size():
		if not main.world.litFloors[f]: main.toggleLights(f) if main.has_method("toggleLights") else null
		main.world.litFloors[f] = true
	main.rig.setMode("third")
	var H: float = C.H
	# player, third person, ground floor atrium
	main.player.yaw = 0.6
	await look(root, out, "player_front", 1, 30.0, 0.0, Vector3(31.5, H + 1.5, -2.6), Vector3(30, H + 1.0, 0))
	await look(root, out, "player_side", 1, 30.0, 0.0, Vector3(33.2, H + 1.2, 0.5), Vector3(30, H + 1.0, 0))
	# escalator f1: axis x, c=-24, low -4 -> high -18 (f odd: e=-1)
	for r in C.RAMPS:
		if r.f == 1 and not r.has("anchor"):
			print("RAMP ", r)
	await look(root, out, "esc_side", 1, -11.0, -18.0, Vector3(-11, H + 1.7, -15), Vector3(-11, H + 2.0, -24))
	await look(root, out, "esc_under", 1, -14.0, -20.0, Vector3(-14, H + 1.7, -20.5), Vector3(-10, H + 1.5, -24))
	await look(root, out, "esc_low", 1, -2.0, -21.0, Vector3(0.5, H + 1.7, -21.5), Vector3(-6, H + 1.0, -24))
	main.rig.setMode("first")
	await look(root, out, "esc_top", 2, -20.0, -24.0, Vector3(-21.5, 2 * H + 1.7, -24.0), Vector3(-14, 2 * H - 1.0, -24))
	main.rig.setMode("third")
	# mannequins
	print("MANNEQUINS ", WP.mannequinSpots.size())
	var seen := {}
	for m in WP.mannequinSpots:
		var key: String = m.kind + ("_pod" if m.y > 0.2 else "")
		if seen.has(key) or m.f != 2: continue
		seen[key] = true
		var a: float = m.ry
		await look(root, out, "mannequin_" + key, m.f, m.x + sin(a) * 4.5, m.z + cos(a) * 4.5, Vector3(m.x + sin(a) * 4.6 + cos(a) * 1.5, m.f * H + 1.7, m.z + cos(a) * 4.6 - sin(a) * 1.5), Vector3(m.x, m.f * H + 1.0, m.z))
		await look(root, out, "mannequin_close_" + key, m.f, m.x + sin(a) * 4.5, m.z + cos(a) * 4.5, Vector3(m.x + sin(a) * 2.2, m.f * H + 1.6, m.z + cos(a) * 2.2), Vector3(m.x, m.f * H + 1.2, m.z))
	# helicopter
	main.rig.setMode("first")
	var hp := Vector3(C.HELIPAD.x, C.ROOF * H + 1.8, C.HELIPAD.z)
	main.heli.g.visible = true; main.heli.g.position = hp
	await look(root, out, "heli_side", C.ROOF, C.HELIPAD.x, C.HELIPAD.z + 14, hp + Vector3(3, 1.5, 15), hp)
	await look(root, out, "heli_34", C.ROOF, C.HELIPAD.x + 10, C.HELIPAD.z + 10, hp + Vector3(-11, 3, 9), hp)
	return 0
