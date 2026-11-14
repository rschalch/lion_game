extends RefCounted
## Builds the world (which builds the city), prints counts and timings; windowed, saves screenshots
## of the street and the park to args[0] (a directory).
func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else ""
	var scene := Node3D.new(); root.add_child(scene)
	var t0 := Time.get_ticks_msec()
	var W: Dictionary = World.buildWorld(scene)
	var city = W.city
	print("world+city built in %d ms; Tex record %.0f ms, %d textures queued" % [Time.get_ticks_msec() - t0, Tex.stats.record_ms, Tex.pending()])
	if city == null: push_error("no city"); return 1
	var gl := 0
	for s in W.lightSources: gl += 1
	print("city: glows %d, blink %d, police %d, roads %d, walks %d, blocks %d, park %d; lightSources %d, litZones %d, ground colliders %d" % [
		city.glows.size(), city.blink.size(), city.get("police", []).size(), city.mapRoads.size(), city.mapWalks.size(), city.mapBlocks.size(), city.mapPark.size(),
		W.lightSources.size(), W.litZones.size(), W.floors[C.GROUND].colliders.size()])
	print(Tex.stats.sizes, " atlas max slots used ", Tex.stats.get("atlasMax", 0))
	var t1 := Time.get_ticks_msec()
	await Tex.finalize()
	print("textures drawn in %d ms (render/readback %.0f ms, %d rounds): %d textures, %.1f MB with mipmaps" % [Time.get_ticks_msec() - t1, Tex.stats.render_ms, Tex.stats.rounds, Tex.stats.textures, Tex.stats.bytes / 1048576.0])
	print("work %s ms, compress wait %s ms, _draw %s ms" % [Tex.stats.get("work_ms"), Tex.stats.get("compress_wait_ms"), Tex.stats.get("draw_ms")])
	if out == "" or DisplayServer.get_name() == "headless": return 0
	DirAccess.make_dir_recursive_absolute(out)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	var e := env.environment
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.02, 0.03, 0.06)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.35, 0.38, 0.5); e.ambient_light_energy = 0.6
	e.glow_enabled = true; e.tonemap_mode = Environment.TONE_MAPPER_ACES
	root.add_child(env)
	var cam := Camera3D.new(); cam.far = 3000; root.add_child(cam)
	# a few real lights from the nearest light sources, so the shots aren't flat
	var lights: Array = []
	for i in 24:
		var l := OmniLight3D.new(); root.add_child(l); lights.append(l)
	var CITY: Dictionary = C.CITY
	var views := [
		["street", Vector3(-CITY.road1 + 4, C.GROUND * C.H + 3.0, 60), Vector3(-CITY.road1 + 8, C.GROUND * C.H + 4, 0)],
		["park", Vector3(-C.EXT - 40, C.GROUND * C.H + 6, 30), Vector3(-C.EXT - 60, C.GROUND * C.H + 1, 0)],
		["mall", Vector3(-CITY.road1, C.GROUND * C.H + 30, 90), Vector3(-C.EXT, C.GROUND * C.H + 20, 0)],
		["entrance", Vector3(-C.EXT - 30, C.GROUND * C.H + 8, 0), Vector3(-C.EXT, C.GROUND * C.H + 8, 0)],
	]
	for v in views:
		cam.position = v[1]; cam.look_at(v[2])
		var srcs: Array = W.lightSources.filter(func(s): return s.on)
		srcs.sort_custom(func(a, b): return Vector3(a.x, a.y, a.z).distance_to(cam.position) < Vector3(b.x, b.y, b.z).distance_to(cam.position))
		for i in lights.size():
			var l: OmniLight3D = lights[i]
			if i >= srcs.size(): l.visible = false; continue
			var s = srcs[i]
			l.visible = true; l.position = Vector3(s.x, s.y, s.z); l.light_color = s.color; l.omni_range = s.distance; l.light_energy = s.intensity / 8.0
		for i in 4: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, out.path_join("city_%s.png" % v[0]))
	return 0
