extends RefCounted
## Windowed, muted: a staff storeroom door open, then shut and locked, seen from the corridor.
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/lockdoor_shot.gd <out dir>
func run(root: Node, args: Array):
	var out: String = args[0]
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.input.unlock(); main.G.phase = "playing"; main.hud.showEl("pause", false)
	main.lion.dormant = true; main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0})
	var d: Dictionary = {}
	for e in main.world.lockDoors:
		if e.f == C.GROUND + 2 and is_equal_approx(e.width, 2.2): d = e; break
	main.world.litFloors[d.f] = true
	var P = main.player
	var px: float = d.x + d.n.x * 5.0 + d.t.x * 2.0
	var pz: float = d.z + d.n.z * 5.0 + d.t.z * 2.0
	P.reset({"f": d.f, "x": px, "z": pz, "yaw": atan2(-(d.x - px), -(d.z - pz))}); P.flashlight = true
	P.pitch = -0.08
	for i in 40: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out + "/door_open.png")
	main.toggleLockDoor(d)
	for i in 60: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out + "/door_locked.png")
	return 0
