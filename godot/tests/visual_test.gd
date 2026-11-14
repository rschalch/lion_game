extends RefCounted
func run(root: Node, args):
	var out: String = args[0] if args.size() else "/tmp/vt.png"
	var w := Node3D.new(); root.add_child(w)
	var B := FloorBuilder.new(0, w)
	var red := Mat.std({"color": 0xb03030, "roughness": 0.5})
	var blue := Mat.std({"color": 0x3050c0, "roughness": 0.3, "metalness": 0.5})
	var green := Mat.std({"color": 0x30a040, "flatShading": true})
	var floor_m := Mat.std({"color": 0x707070})
	B.floorPlane({"minX": -10, "maxX": 10, "minZ": -10, "maxZ": 10}, floor_m)
	B.box(-4, 1, 0, 2, 2, 2, red)
	B.geo(Geo.cylinder(0.5, 1, 2, 16), blue, -1, 1, 0)
	B.geo(Geo.sphere(1, 24, 12), blue, 2, 1, 0)
	B.geo(Geo.icosahedron(1, 1), green, 5, 1, 0)
	B.geo(Geo.cone(1, 2, 12), red, -4, 1, 3)
	B.geo(Geo.torus(0.8, 0.25, 12, 32), red, -1, 1, 3)
	B.geo(Geo.capsule(0.4, 1.0, 4, 12), green, 2, 1.2, 3)
	B.geo(Geo.extrude(PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 0.6), Vector2(1.2, 1.1), Vector2(0, 1.1)]), 1.0, 0.07, 0.07), blue, 4, 0.5, 3)
	var sign := Geo.mesh_node(Geo.plane(2, 1), Mat.basic({"color": 0xff3fa4, "glow": 3.0}))
	sign.position = Vector3(0, 3.5, -3); B.add(sign)
	var circ := Geo.mesh_node(Geo.circle(1, 24), red); circ.position = Vector3(-6, 3, -3); B.add(circ)
	B.finish()
	var cam := Camera3D.new(); root.add_child(cam)
	cam.position = Vector3(0, 5, 11); cam.look_at(Vector3(0, 1, 0))
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.rotation = Vector3(-0.9, 0.6, 0); sun.shadow_enabled = true
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.12, 0.15); env.environment.ambient_light_color = Color(0.3, 0.3, 0.35); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.glow_enabled = true
	root.add_child(env)
	for i in 5: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out)
	return 0
