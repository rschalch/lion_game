extends RefCounted
## Windowed: the torch shop next to the cinema from several spots inside (lit by its own lamps and
## a flash fill so the layout reads): the display case, the shelves, the tent corner, the counter.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/shop_shot.gd <out dir>
var main
func run(root: Node, args: Array):
	var out: String = args[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.hud.onStart.call()
	main.input.onLockChange = func(_l): pass
	main.input.unlock()
	main.G.phase = "playing"
	main.hud.showEl("pause", false); main.hud.showEl("hud", false)
	main.quality.auto = false
	main.lion.dormant = true
	main.weather._next = 1e9
	main.G.power = true   # the shop lit up, so the layout shows
	main.world.litFloors[C.TOP] = true
	var P = main.player
	var t: Dictionary = main.world.torchShops.filter(func(s): return s.f == C.TOP)[0]
	var ix: float = t.x - t.door.x; var iz: float = t.z - t.door.z   # into the shop
	var n := Vector2(ix, iz).normalized()
	var side := Vector2(-n.y, n.x)
	var at := func(d: float, sd: float) -> Dictionary:
		return {"x": t.door.x + n.x * d + side.x * sd, "z": t.door.z + n.y * d + side.y * sd}
	var face := func(dx: float, dz: float) -> float: return atan2(-dx, -dz)
	var views := [
		["door", at.call(-0.6, 0.0), face.call(n.x, n.y), -0.25],
		["case_top", at.call(0.2, 0.0), face.call(n.x, n.y), -0.75],
		["aisle_left", at.call(3.0, 1.7), face.call(n.x, n.y), -0.05],
		["aisle_right", at.call(3.0, -1.7), face.call(n.x, n.y), -0.05],
		["back", at.call(10.5, 0.0), face.call(-n.x, -n.y), -0.1],
		# the two tables by the side walls (flashlights on one, night-vision goggles on the other)
		["table_a", at.call(1.0, 2.6), face.call(side.x - n.x * 0.3, side.y - n.y * 0.3), -0.45],
		["table_b", at.call(1.0, -2.6), face.call(-side.x - n.x * 0.3, -side.y - n.y * 0.3), -0.45],
	]
	for v in views:
		var p: Dictionary = v[1]
		P.reset({"f": C.TOP, "x": p.x, "z": p.z, "yaw": v[2]}); P.pitch = v[3]
		for i in 60: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, "%s/shop_%s.png" % [out, v[0]])
	return 0
