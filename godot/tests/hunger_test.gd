extends RefCounted
## Hunger: it creeps up, makes you weak (a slower sprint that tires you sooner), and eating at a
## vending machine (loud) or from kitchen scraps brings it down.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.lion.dormant = true
	var P = main.player
	check(is_equal_approx(P.hunger, Player.HUNGER_START) and P.weakness() == 0.0, "you start a little hungry, not weak")
	P.hunger = 1.0
	check(is_equal_approx(P.weakness(), 1.0), "starving: fully weak")
	var W: Dictionary = main.world
	print("  vending machines: ", W.vendings.size(), "  kitchens with scraps: ", W.foodSpots.filter(func(s): return s.left > 0).size())
	check(W.vendings.size() >= 10, "vending machines to eat from (%d)" % W.vendings.size())
	var v: Dictionary = W.vendings[0]
	P.reset({"f": v.f, "x": v.x, "z": v.z, "yaw": 0.0})
	var it = main.currentInteraction()
	check(it != null and str(it.text).contains("vending"), "at a machine: E smashes it for a snack (%s)" % [it.text if it else "nothing"])
	it.e.call()
	check(P.hunger < 0.6 and v.left == 0, "eating brings hunger down (%.2f)" % P.hunger)
	it = main.currentInteraction()
	check(it == null or not str(it.text).contains("vending"), "an empty machine has nothing left")
	# the HUD shows it
	for i in 30: await root.get_tree().process_frame   # the game loop feeds the HUD the player's hunger
	check(absf(main.hud.el.hunger.size.x - 130.0 * P.hunger) < 6.0, "hunger bar on the HUD (%.0f px for %.2f)" % [main.hud.el.hunger.size.x, P.hunger])
	print("HUNGER TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
