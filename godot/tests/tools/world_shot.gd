extends RefCounted
## Windowed look at a few spots of World.buildWorld (ambient light + omni lights from W.lightSources).
## args: <out prefix>
func run(root: Node, args):
	var out: String = args[0] if args.size() else "/tmp/world"
	var scene := Node3D.new(); root.add_child(scene)
	var W: Dictionary = World.buildWorld(scene)
	await Tex.finalize()
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	var e := env.environment
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.02, 0.03, 0.06)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.55, 0.55, 0.6); e.ambient_light_energy = 0.6
	e.glow_enabled = true; e.tonemap_mode = Environment.TONE_MAPPER_ACES
	root.add_child(env)
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 70; cam.current = true
	var lights := Node3D.new(); root.add_child(lights)
	var spots := [
		["wingE_G", Vector3(42, 7 + 1.7, -4), Vector3(110, 7 + 2.0, 2)],
		["anchor_dept_G", Vector3(104, 7 + 2.2, 13), Vector3(110, 7 + 1.5, 50)],
		["gallery_f3", Vector3(78, 21 + 1.7, -30), Vector3(78, 21 + 2.0, -80)],
	]
	for sp in spots:
		for c in lights.get_children(): c.free()
		var p: Vector3 = sp[1]
		var n := 0
		for l in W.lightSources:
			var lp := Vector3(l.x, l.y, l.z)
			if lp.distance_to(p) > 40: continue
			var o := OmniLight3D.new(); o.position = lp; o.light_color = l.color
			o.omni_range = l.distance; o.light_energy = l.intensity / 12.0; lights.add_child(o); n += 1
		cam.position = p; cam.look_at(sp[2])
		for i in 4: await root.get_tree().process_frame
		print(sp[0], " lights ", n)
		await load("res://tests/shot.gd").save(root, out + "_" + sp[0] + ".png")
	return 0
