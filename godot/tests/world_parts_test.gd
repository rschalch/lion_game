extends RefCounted
## WP (world_parts.gd) sanity: builds the escalators, elevator, a car row, fountains, the roof,
## links and the sky on bare FloorBuilders with stand-in materials, and checks counts.
## Args: [png path] -> windowed visual check (cars, escalator, fountain) saved to that PNG.

func _mats() -> Dictionary:
	var std := func(c): return Mat.std({"color": c, "roughness": 0.6})
	var M := {}
	for k in ["floor", "marble", "wall", "wallDark", "stone", "concrete", "pillar", "ceiling", "shutter", "glass", "doorGlass", "railGlass", "frame", "brass", "shelf", "counter",
			"planter", "plant", "palm", "trunk", "wood", "kiosk", "metal", "steel", "steps", "stage", "bars", "hay", "roof", "hvac", "water", "screen", "window", "exit", "helipad",
			"redLamp", "fabric", "park", "paint", "yellow", "carGlass", "tyre", "torch", "mannequin", "tile", "mirror", "bin", "paper", "carpet", "seat"]:
		M[k] = std.call(0x808080)
	M.steel = Mat.std({"color": 0x8d949c, "roughness": 0.3, "metalness": 0.85})
	M.water = Mat.std({"color": 0x6a8a9a, "roughness": 0.05, "metalness": 0.5, "transparent": true, "opacity": 0.92})
	M.stone = Mat.std({"color": 0xb8ad9c, "roughness": 0.7})
	M.railGlass = Mat.std({"color": 0xa8c8e0, "transparent": true, "opacity": 0.2, "depthWrite": false})
	M.steps = Mat.std({"color": 0x333333, "metalness": 0.6, "roughness": 0.5})
	M.tyre = Mat.std({"color": 0x111111, "roughness": 0.9})
	M.carGlass = Mat.std({"color": 0x0c1218, "roughness": 0.1, "metalness": 0.8})
	M.plant = Mat.std({"color": 0x1f3a22, "flatShading": true})
	M.palm = Mat.std({"color": 0x2a4a26, "flatShading": true, "side": "double"})
	M.cars = [0x8a1c1c, 0x1c3a6a, 0x2a2a2a, 0xb8b8b8, 0xe0e0e0, 0x2a4a2a, 0x5a4a2a, 0x3a3a5a].map(func(c): return Mat.std({"color": c, "roughness": 0.35, "metalness": 0.6}))
	for k in ["storeFloor", "products", "sofa", "play", "fruit", "rug", "poster", "vend", "cabinet"]:
		M[k] = [0xd8423a, 0x2f8fd8, 0xf2c230, 0x3ab05a, 0xa050d0].map(func(c): return Mat.std({"color": c}))
	M.fixtures = []; M.ceilings = []
	for f in C.ROOF + 1:
		M.fixtures.append(Mat.std({"color": 0x3a3a3a}))
		M.ceilings.append(Mat.std({"color": 0x232325}))
	return M

func _W(root: Node3D) -> Dictionary:
	var W := {"root": root, "floors": [], "links": [], "lightSources": [], "litZones": [], "openStores": [], "closedStores": [], "doors": [], "fountains": [],
		"elevator": {"doors": []}, "breakerLamps": [], "hatch": null, "helipadLamps": null, "beacon": null, "neonMats": [], "torchShops": [], "foodSpots": [], "meatStores": []}
	for f in C.ROOF + 1: W.floors.append(FloorBuilder.new(f, root))
	return W

var fails := 0
func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond: fails += 1

func run(root: Node, args: Array):
	var visual: bool = args.size() > 0
	var world := Node3D.new(); root.add_child(world)
	var M := _mats()
	var W := _W(world)
	var rng := Mulberry.new(20261112)
	var t := Time.get_ticks_msec()
	WP.buildEscalators(W, M)
	WP.buildElevator(W, M)
	WP.buildRoof(W, M, rng, WB.footprintEdges())
	WP.buildLinks(W)
	print("structures in ", Time.get_ticks_msec() - t, " ms")
	check(W.floors[1].navBlocks.size() > 0, "escalator nav blocks")
	var nesc := C.RAMPS.size()
	check(W.links.filter(func(l): return l.type == "esc").size() == nesc, "esc links = RAMPS (%d)" % nesc)
	check(W.links.filter(func(l): return l.type == "ladder").size() == C.FLOORS - C.GROUND, "ladder links")
	check(W.links.back().type == "climb", "climb link")
	check(W.elevator.doors.size() == C.FLOORS, "elevator doors per floor (%d)" % W.elevator.doors.size())
	check(W.elevator.doors[3].left is MeshInstance3D and W.elevator.doors[3].left.is_inside_tree(), "elevator door node")
	check(is_equal_approx(W.elevator.doors[3].left.position.y, 3 * C.H + 1.4), "elevator door y")
	check(W.hatch.lid is MeshInstance3D and W.beacon is StandardMaterial3D and W.helipadLamps is StandardMaterial3D, "roof hatch/beacon/helipad")
	check(W.floors[C.ROOF].wanderPoints.size() > 0, "roof wander points %d" % W.floors[C.ROOF].wanderPoints.size())

	# a car row, fountain and props on the ground floor near the origin
	var B: FloorBuilder = W.floors[1]
	var n0: int = B.colliders.size()
	t = Time.get_ticks_msec()
	for i in 8: WP.car(B, -40 + i * 2.7, 30, 0.0, M, rng)
	print("8 cars in ", Time.get_ticks_msec() - t, " ms")
	check(B.colliders.size() == n0 + 16, "car colliders")
	var F := Frame.new(B, 0, 0, 0)
	WP.fountain(W, F, 1, -20, 40, 4.5, M, rng)
	check(W.fountains.size() == 1 and W.fountains[0].seeds.size() == 700, "fountain + seeds")
	var ft: Dictionary = W.fountains[0]
	ft.jets.visible = true
	WP.updateFountain(ft, 1.3)
	check(WP.jetPos(ft, 1, 1.3).y > ft.y + 0.5 and (ft.jets.material_override as ShaderMaterial).get_shader_parameter("t") == 1.3, "jets moved")
	WP.bench(F, -12, 34, M); WP.planterTree(F, -6, 34, M, rng, true); WP.planterTree(F, -2, 34, M, rng); WP.tree(F, 3, 34, M, rng)
	WP.cafeTable(F, -12, 38, M, rng); WP.sofa(F, -8, 38, M, rng, PI)
	# doors
	World.SC = C.COR; World.SD = C.DEPTH
	var FW := Frame.new(B, C.PLAZA, 0, 0)
	WP.addDoor(W, FW, 1, "glass", 6, -1, 3.8)
	WP.addDoor(W, FW, 1, "shutter", 18, -1, 11.1)
	WP.addDoor(W, FW, 1, "glass", 30, 1, 3.8)
	WP.furnish(W, FW, 1, 24, 1, "racks", M, rng, true, "TEST")
	check(W.openStores.size() == 1 and W.openStores[0].spots.size() == 2, "furnish store")
	# exercise everything else once (runtime errors only show when the code runs)
	t = Time.get_ticks_msec()
	var atlas = Tex.SignAtlas.new()
	var atlasMat := Mat.std({"map": atlas.tex})
	for kind in ["market", "fashion", "tech", "home", "wellness", "sports", "food"]:
		var ctx := {"M": M, "rng": rng, "style": {"decor": kind}, "W": W, "f": 2}
		WP.decor(ctx, Frame.new(W.floors[2], C.PLAZA, 0, 0), 30, 0, 3)
	var F2 := Frame.new(W.floors[2], 0, C.PLAZA, 1)
	WP.glassFront(W, F2, 2, 0, -1, M, true); WP.glassFront(W, F2, 2, 12, -1, M, false)
	var sm = WP.sign(W, F2, 2, rng, 6, -1, "NEON TEST", 0xff3fa4, atlas, atlasMat)
	# a steady sign is on a shared atlas page and returns no material, so its store light can't dim
	# the page (BUGS.md B24); a flickering one returns its own
	var nm: Dictionary = W.neonMats.back()
	check(nm.mat is StandardMaterial3D and (sm == nm.mat if nm.flicker else sm == null), "neon sign mat (flicker %s)" % nm.flicker)
	check(WP.sign(W, F2, 2, rng, 18, -1, "PLAIN", null, atlas, atlasMat) == null, "atlas sign")
	WP.sign(W, F2, 2, rng, 30, -1, "VOLT", 0x3fd8ff, atlas, atlasMat, "bolt")
	WP.storeLight(W, F2, 2, 6, -1, 0xff3fa4, true, sm); WP.neonTrim(F2, 0, -1, 0xff3fa4)
	WP.torchShop(W, F2, 2, 24, 1, M, "TORCH & TRAIL")
	WP.furnish(W, F2, 2, 0, 1, "start", M, rng, true, "START")
	WP.furnish(W, F2, 2, 12, 1, "tables", M, rng, false, "CAFE")
	WP.furnish(W, F2, 2, 36, 1, "shelves", M, rng, false)
	WP.buildService(W, F2, W.floors[2], 2, 48, -1, M, atlas, atlasMat, rng)
	WP.buildOps(W, F2, 2, 60, 1, M, rng)
	WP.kiosk(F2, 70, 0, M); WP.wallFront(F2, 72, 1, M)
	WP.plainSign(F2, 0, 3, 0, 0, "PLAIN NO COLOUR")
	check(W.breakerLamps.size() == 3 and W.torchShops.size() == 1 and W.closedStores.size() == 2, "ops/torch/closed stores")
	for f in [C.GROUND, 3, C.TOP]:
		var Bf: FloorBuilder = W.floors[f]
		WP.buildPlaza(W, Frame.new(Bf), Bf, f, M, rng)
		for wk in C.WINGS:
			var wf: Dictionary = C.WINGS[wk]
			WP.buildCourt(W, Frame.new(Bf, wf.ox, wf.oz, wf.rot), Bf, f, wk, M, rng, atlas, atlasMat)
	WP.buildStage(W, W.floors[C.GROUND], M, rng)
	check(W.fountains.size() == 4, "court fountains (%d)" % W.fountains.size())
	check(W.meatStores.size() >= 3, "food court meat stalls (%d)" % W.meatStores.size())
	var parkT := Time.get_ticks_msec()
	WP.buildParking(W, M, rng, WB.footprintEdges(C.inPark))
	print("parking in ", Time.get_ticks_msec() - parkT, " ms, B1 colliders ", W.floors[0].colliders.size(), " wander ", W.floors[0].wanderPoints.size())
	print("everything else in ", Time.get_ticks_msec() - t, " ms")
	for b in W.floors:
		b.finish(); WP.buildDoors(W, b, M)
	check(W.doors.size() == 4 and W.doors[0].inst is MultiMeshInstance3D, "doors instanced")
	var d0: Dictionary = W.doors[1]
	d0.lift = 2.4; WP.applyDoor(d0)
	var tr: Transform3D = (d0.inst as MultiMeshInstance3D).multimesh.get_instance_transform(d0.idx)
	if DisplayServer.get_name() != "headless": # the dummy renderer keeps no instance transforms
		check(is_equal_approx(tr.origin.y, C.H + WP.DOOR_H / 2 + 2.4) and is_equal_approx(tr.basis.get_scale().x, 11.1), "shutter lift/scale")
	WP.buildOutside(world)
	check(world.get_node_or_null("Sky") != null and world.get_node_or_null("CityLights") != null, "outside nodes")
	var meshes := 0
	for b in W.floors: meshes += b.group.get_child_count() + b.ceilGroup.get_child_count()
	print("lights ", W.lightSources.size(), " nodes ", meshes)
	if not visual:
		print("FAILS ", fails)
		return 1 if fails else 0
	# ---- visual: escalator, cars, fountain
	var cam := Camera3D.new(); cam.far = 2500; root.add_child(cam)
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.rotation = Vector3(-0.9, 0.6, 0); sun.shadow_enabled = true; sun.light_energy = 0.8
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0, 0, 0); env.environment.ambient_light_color = Color(0.35, 0.35, 0.4); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.glow_enabled = true
	root.add_child(env)
	for b in W.floors: b.group.visible = b.f <= 2; b.ceilGroup.visible = false
	var shots := [[Vector3(-26, 1 * C.H + 6, 24), Vector3(-24, 1 * C.H + 0.5, 34)], [Vector3(-20, 1 * C.H + 5, 52), Vector3(-20, 1 * C.H + 2, 40)]]
	# an escalator
	var r: Dictionary = C.RAMPS[2]
	var ec := Vector3(((r.low + r.high) / 2) if r.axis == "x" else r.c, r.f * C.H + 3, r.c if r.axis == "x" else (r.low + r.high) / 2)
	shots.append([ec + Vector3(14, 6, 10), ec])
	shots.append([Vector3(0, 30, 0), Vector3(-600, 300, -500)])
	var base: String = args[0]
	for i in shots.size():
		cam.position = shots[i][0]; cam.look_at(shots[i][1])
		for k in 4: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, base.replace(".png", "_%d.png" % i))
	return 1 if fails else 0
