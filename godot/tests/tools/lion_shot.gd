extends RefCounted
## Windowed: the GLB lion walking (left) and the procedural fallback model (right). Saves a PNG.
func run(root, args):
	var out: String = args[0] if args.size() else "/tmp/lion_shot.png"
	var cam := Camera3D.new(); root.add_child(cam)
	cam.position = Vector3(1.2, 1.6, 5.2); cam.look_at(Vector3(1.2, 0.9, 0))
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.8, 0.6, 0); sun.shadow_enabled = true; root.add_child(sun)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.1, 0.11, 0.14)
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var ground := Geo.mesh_node(Geo.plane(30, 30), Mat.std({"color": 0x555048})); ground.rotation.x = -PI / 2; root.add_child(ground)
	var W := {"floors": [], "links": [], "foodSpots": [], "litFloors": []}
	var lion := Lion.new(root, W, [], null, null, {})
	lion.pos = Vector3(-0.4, 0, 0); lion.heading = PI / 2; lion.state = Lion.ST.STALK; lion.curSpeed = 1.6; lion.posture = 0.6
	var proc := LionModel.buildLionModel(); root.add_child(proc.root)
	proc.root.position = Vector3(2.8, 0, 0); proc.root.rotation.y = PI / 2
	var player := {"pos": Vector3(6, 0, 4), "floor": 0}
	for i in 40:
		lion.t += 1.0 / 30; lion.dist = 8
		lion._animate(1.0 / 30, player)
		await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out)
	return 0
