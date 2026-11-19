extends RefCounted
## The car park under the mall is empty at night: only three cars are left in it.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	# each parked car leaves a 1.8 x 4.3 m body collider (either way round) on floor 0
	var n := 0
	for c in main.world.floors[0].colliders:
		var w: float = c.maxX - c.minX
		var d: float = c.maxZ - c.minZ
		if (is_equal_approx(w, 1.8) and is_equal_approx(d, 4.3)) or (is_equal_approx(w, 4.3) and is_equal_approx(d, 1.8)): n += 1
	check(n >= 2 and n <= 3, "two or three cars left in the car park (%d)" % n)
	print("PARKING TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
