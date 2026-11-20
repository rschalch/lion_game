extends RefCounted
## Save and load: play part of a run, save, restart (everything back to closing time), load, and
## check the run came back: story, you, the lion's hunger and anger, puzzles, pickups, shutters,
## lights. Also the times you can't save. Headless; writes to user://save_test.dat, not the real slot.
var main
var fails := 0
func _check(ok: bool, what: String) -> void:
	if not ok: fails += 1; print("FAIL ", what)
	else: print("ok   ", what)

func run(root: Node, _args: Array):
	SaveGame.path = "user://save_test.dat"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.path))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	_check(not main.hud.el.loadBtn.visible, "no load button without a save")

	# play part of a run
	main.setStep(1)
	main.puzzleSolved("door")
	main.player.fuses = 2; main.installFuses()
	main.puzzles.readPlaque = true; main.puzzles.hintLevel.door = 2
	main.endPrologue()
	var shutter: Dictionary = main.world.doors.filter(func(d): return not d.get("exit", false))[5]
	main.breakDoor(shutter)
	main.world.litFloors[3] = true
	var taken: Dictionary = main.pickups.filter(func(p): return p.type == "battery")[0]
	main.takePickup(taken)
	main.player.reset({"f": 3, "x": -60.0, "z": 0.0, "yaw": 1.2})
	main.player.cans = 5; main.player.meat = 1; main.player.battery = 0.42
	main.lion.reset({"f": 6, "x": 120.0, "z": 0.0})
	main.lion.hunger = 0.93; main.lion.aggression = 0.71; main.lion.sated = 0.2; main.lion.knows = true
	main._remains({"f": 2, "x": 10.0, "z": 3.0, "big": true})
	main.G.time = 444.0
	var code: String = main.puzzles.data.date.code
	var lionName: String = main.puzzles.data.lion
	var nPick: int = main.pickups.filter(func(p): return not p.taken).size()

	# times you can't save
	main.lion.state = Lion.ST.STALK
	_check(SaveGame.canSave(main) != "", "can't save while it stalks you")
	main.lion.state = Lion.ST.WANDER
	main.player.scripted = {"t": 0}
	_check(SaveGame.canSave(main) != "", "can't save on a ladder")
	main.player.scripted = null
	main.G.step = main.ST_SURVIVE
	_check(SaveGame.canSave(main) != "", "can't save in the finale")
	main.refreshStep()   # not < 1 or >= ST_SURVIVE: back to the real step
	main.G.step = 1; main.refreshStep()
	var step: int = main.G.step

	main._timers.clear()   # the lines the puzzles and the break-out queued: a save waits for them (B57)
	main.G.phase = "paused"
	var msg: String = main.saveGame()
	print("save: ", msg)
	_check(msg.begins_with("Saved"), "save written")
	_check(main.hud.el.loadBtn.visible, "load button once saved")

	# restart: all of it gone
	main.restartGame()
	_check(main.G.step == 0 and not main.puzzles.solved.door and main.lion.cage != null, "restart cleared the run")
	_check(not shutter.broken, "restart closed the shutter")

	# load from the title screen
	_check(main.loadGame(), "loadGame")
	var ln = main.lion
	_check(main.G.phase == "playing", "playing after load")
	_check(main.G.step == step and main.G.inserted == 2 and is_equal_approx(main.G.time, 444.0), "story state (step %d inserted %d)" % [main.G.step, main.G.inserted])
	_check(main.puzzles.solved.door and main.puzzles.door.collider.off, "Ops door open")
	_check(main.puzzles.data.date.code == code and main.puzzles.data.lion == lionName, "same puzzle values")
	_check(main.puzzles._posterLabel.text == lionName, "poster repainted")
	_check(main.puzzles.readPlaque and main.puzzles.hintLevel.get("door", 0) == 2, "clues read and hints kept")
	_check(main.player.floor == 3 and absf(main.player.pos.x + 60.0) < 0.01 and is_equal_approx(main.player.yaw, 1.2), "your place")
	_check(main.player.cans == 5 and main.player.meat == 1 and is_equal_approx(main.player.battery, 0.42), "your inventory")
	_check(ln.cage == null and ln.floor == 6 and absf(ln.pos.x - 120.0) < 0.01, "lion loose where it was")
	_check(is_equal_approx(ln.hunger, 0.93) and is_equal_approx(ln.aggression, 0.71) and is_equal_approx(ln.sated, 0.2) and ln.knows, "lion hunger %.2f anger %.2f" % [ln.hunger, ln.aggression])
	_check(main.world.cage.col.off and main._gate == 1.0 and main._gateUnlocked, "cage gate open")
	_check(shutter.broken and shutter.collider.off, "forced shutter stays open")
	_check(main.world.litFloors[3], "lit floor")
	_check(main.pickups.size() == nPick and not main.pickups.any(func(p): return p.x == taken.x and p.z == taken.z and p.type == "battery"), "pickups (%d)" % main.pickups.size())
	_check(main._remainsData.size() == 1, "blood pool")
	_check(main.G.hasMap == main.hud.showMap, "map")
	main.sim(3.0)
	_check(main.G.phase == "playing", "runs on after load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.path))
	print("save_test: %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
	return 1 if fails else 0
