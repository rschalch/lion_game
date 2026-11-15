extends RefCounted
## Windowed: the lion locked in the show cage, glaring at you through the bars; then after the escape.
## godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/cage_shot.gd <out dir>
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
	main.hud.showEl("pause", false)
	main.quality.auto = false
	var c: Dictionary = main.world.cage
	main.G.pro.cage = true; main.G.pro.left = 999.0
	main.player.reset({"f": c.f, "x": c.x - 6.5, "z": c.z + 1.5, "yaw": -PI / 2 + 0.2}); main.player.pitch = -0.05
	main.player.flashlight = true; main.player.battery = 1.0
	for i in 90: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/cage_glare.png" % out)
	main.endPrologue()
	for i in 12: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/cage_escape.png" % out)
	for i in 60: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, "%s/cage_open.png" % out)
	return 0
