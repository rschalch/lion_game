extends RefCounted
## Lays every Kenney model out in a grid (1.6 m tall each) and takes screenshots.
func run(root: Node, args: Array):
	var out: String = args[0]
	var s := Node3D.new(); root.add_child(s)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.25, 0.27, 0.3)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	s.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.9, 0.6, 0); s.add_child(sun)
	var names := []
	for dir in (args.slice(1) if args.size() > 1 else ["furniture", "nature", "cars", "food"]):
		var files := DirAccess.get_files_at(Models.ROOT + dir)
		for f in files:
			if f.ends_with(".obj") or f.ends_with(".glb"): names.append(dir + "/" + f.get_basename())
	var cols := 8
	for i in names.size():
		var n: String = names[i]
		var nd := Models.node(n, {"s": Models.scaleFor(n, {}) * (4.0 if n.begins_with("food/") else 1.0)})
		nd.position = Vector3((i % cols) * 3.0, 0, (i / cols) * 4.5)
		s.add_child(nd)
		var l := Label3D.new(); l.text = n.get_file(); l.pixel_size = 0.004; l.position = nd.position + Vector3(0, -0.15, 1.2); l.rotation.x = -0.6
		s.add_child(l)
		print("%s size %s" % [n, Models.size(n)])
	var cam := Camera3D.new(); s.add_child(cam)
	var rows := ceili(names.size() / float(cols))
	for half in 2:
		var z0 := half * rows * 4.5 / 2.0
		cam.position = Vector3(13.5, 9, z0 + rows * 4.5 / 2.0 + 8); cam.look_at(Vector3(13.5, 0.5, z0 + rows * 4.5 / 4.0), Vector3.UP)
		for k in 10: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/models_%d.png" % [out, half])
