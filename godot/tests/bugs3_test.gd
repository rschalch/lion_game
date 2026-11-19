extends RefCounted
## Regression checks for the audit of 2026-11-19 (BUGS.md) that have a headless check:
## B46 (the city on the lion's render layer), B47 (thunder queued on the title screen), B50 (thrown
## cans never removed), B52 (a torch in your hand before you have one), B53 (a save on furniture
## loads you inside it), B54 (night vision left on at a death), B55 (the first objective's sound),
## B57 (the camera view after a death; a save dropping a line still to come).
##   make test-bugs3
var main
var fails := 0
const DT := 1.0 / 30

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func sim(s: float) -> void:
	var t := 0.0
	while t < s: main.update(DT); main.input.pressed.clear(); t += DT

func newRun() -> void:
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"

func run(root: Node, _args: Array):
	SaveGame.path = "user://bugs3_test.dat"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"

	# ---------------------------------------------------------------- B46 · city layer
	check(FloorBuilder.CITY_BIT != Lion.LIGHT_LAYER, "B46 the city and the lion are on different render layers")
	var floorBits := 0
	for f in C.ROOF + 1: floorBits |= FloorBuilder.layerBit(f)
	check(FloorBuilder.CITY_BIT & (floorBits | 1) == 0, "B46 the city's layer is no floor's and not layer 1")
	# you at a ground-floor exit, the lion three floors up: the street lamps still light the street
	main.lion.reset({"f": C.GROUND + 3, "x": 60.0, "z": 0.0}); main.lion.dormant = true
	var P: LightPool = main.pool
	P.lionFloor = C.GROUND + 3
	var px := C.EXT + 6.0
	for i in 20: P.update(0.1, px, C.GROUND * C.H + 1.7, 0.0, C.GROUND, main.world.litFloors)
	var ground := 0; var reach := 0
	for li in P.lights.size():
		var si: int = P.srcOf[li]
		if si < 0 or not P.lights[li].visible: continue
		if P.sources[si].f != C.GROUND: continue
		ground += 1
		if P.lights[li].light_cull_mask & FloorBuilder.CITY_BIT: reach += 1
	check(ground > 0 and reach == ground, "B46 lion upstairs: %d of %d ground-floor lamps reach the city" % [reach, ground])

	# ---------------------------------------------------------------- B47 · thunder on the title screen
	main.restartGame()   # the title screen: audio suspended
	var before: int = main.audio._voices.size()
	for i in 6: main.audio.thunder(i % 2 == 0, false, 1.0)
	check(main.audio.suspended and main.audio._voices.size() == before, "B47 no thunder queued while the title screen has the audio suspended (%d -> %d voices)" % [before, main.audio._voices.size()])
	main.hud.onStart.call(); main.G.phase = "playing"
	var n0: int = main.audio._voices.size()
	main.audio.thunder(true, false, 1.0)
	check(main.audio._voices.size() == n0 + 1, "B47 (control) in play a thunderclap does make a voice")

	# ---------------------------------------------------------------- B50 · thrown cans
	main.endPrologue()
	main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0}); main.lion.dormant = true
	main.player.reset({"f": C.GROUND + 2, "x": -80.0, "z": 0.0, "yaw": 0.0}); main.player.cans = 2
	main.throwCan()
	var can: Node3D = main.projectiles[-1].mesh
	sim(3.0)
	check(main.projectiles.is_empty() and is_instance_valid(can), "B50 the can landed (and lies there)")
	main.restartGame()
	await root.get_tree().process_frame
	check(not is_instance_valid(can), "B50 a restart clears the cans thrown last run")
	main.hud.onStart.call(); main.G.phase = "playing"

	# ---------------------------------------------------------------- B52 · torch in the hand
	main.rig.setMode("third")
	main.player.hasTorch = false; main.player.flashlight = false
	main.rig.update(main.player, DT); main.player.syncBody(DT)
	var torch: Node3D = main.player.body.torch
	check(torch != null and not torch.visible, "B52 third person without a flashlight: no torch in the hand")
	main.player.hasTorch = true
	main.player.syncBody(DT)
	check(torch.visible, "B52 and once you have one, it's there")
	main.rig.setMode("first")

	# ---------------------------------------------------------------- B53 · saved on top of a shelf
	newRun()
	main.endPrologue()
	main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0}); main.lion.dormant = true
	var f := C.GROUND + 2
	var shelf = null
	for c in main.world.floors[f].colliders:
		if absf(c.get("top", 0.0) - 1.9) < 0.06 and not c.get("off", false) and not c.get("barrier", false) and c.maxX - c.minX > 0.8 and c.maxZ - c.minZ > 0.8: shelf = c; break
	if shelf == null: check(false, "B53 a 1.9 m shelf to stand on")
	else:
		var sx: float = (shelf.minX + shelf.maxX) / 2; var sz: float = (shelf.minZ + shelf.maxZ) / 2
		main.player.reset({"f": f, "x": sx, "z": sz, "yaw": 0.0})
		main.player.lift = shelf.top; main.player.pos.y = f * C.H + shelf.top
		main._timers.clear()
		check(SaveGame.save(main), "B53 saved standing on the shelf")
		check(main.loadGame(), "B53 loaded")
		check(absf(main.player.lift - shelf.top) < 0.01 and absf(main.player.pos.y - (f * C.H + shelf.top)) < 0.01, "B53 back on top of it (lift %.2f)" % main.player.lift)
		sim(1.0)
		var moved := Vector2(main.player.pos.x - sx, main.player.pos.z - sz).length()
		check(moved < 0.05 and main.player.lift > shelf.top - 0.05, "B53 and still there a second later (moved %.2f m, lift %.2f)" % [moved, main.player.lift])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.path))

	# ---------------------------------------------------------------- B54 / B57 · a death
	newRun()
	main.endPrologue()
	main.player.reset({"f": C.GROUND + 2, "x": -80.0, "z": 0.0, "yaw": 0.0})
	main.player.hasNvg = true; main.player.nvg = true
	main.rig.setMode("third"); main.hud.mode("third")
	main.lion.reset({"f": C.GROUND + 2, "x": -70.0, "z": 0.0}); main.lion.dormant = true
	main.startDeath()
	check(not main.player.nvg, "B54 the goggles come off at a death")
	check(main.rig.mode == "first" and main.hud.el.mode.text.begins_with("FIRST"), "B57 the death is seen in first person, and the HUD says so")
	main.respawn()
	check(main.rig.mode == "third" and main.hud.el.mode.text.begins_with("THIRD"), "B57 the respawn puts back the view you had")
	main.player.nvg = true
	main.win()
	check(not main.player.nvg, "B54 and at the rescue")

	# ---------------------------------------------------------------- B57 · a line still to come
	newRun()
	main.endPrologue()
	main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0}); main.lion.dormant = true
	main.player.reset({"f": C.GROUND + 2, "x": -80.0, "z": 0.0, "yaw": 0.0})
	main._timers.clear()
	main.later(3.0, func(): pass)
	check(SaveGame.canSave(main) != "", "B57 no save while a line is still to come")
	main.later(0.06, func(): pass)   # a footstep's echo: not worth waiting for
	sim(3.2)
	check(SaveGame.canSave(main) == "", "B57 saving is fine again once it has been said")

	# ---------------------------------------------------------------- B55 · first objective
	main.restartGame()
	check(main.hud._obj == "", "B55 after a restart the next objective is the first again (no sound)")

	print("BUGS3 TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 1 if fails else 0
