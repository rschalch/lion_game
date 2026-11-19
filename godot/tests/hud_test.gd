extends RefCounted
## HUD test: builds the Hud, runs every JS method, and (windowed) saves screenshots of the states:
## title, in-game (objective/minimap/subs/prompt/bars), full map, ops console, pause, end.
## gd.sh 60 --resolution 1280x720 res://tests/runner.tscn -- res://tests/hud_test.gd <out_dir>
func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else "/tmp"
	var shots := DisplayServer.get_name() != "headless"
	# a dim backdrop standing in for the 3D view
	var bg := CanvasLayer.new(); bg.layer = -1; root.add_child(bg)
	var r := ColorRect.new(); r.set_anchors_preset(Control.PRESET_FULL_RECT); r.color = Color(0.13, 0.15, 0.2); bg.add_child(r)
	for i in 14:
		var b := ColorRect.new(); b.color = Color(0.25 + 0.04 * (i % 4), 0.22, 0.3 - 0.01 * i)
		b.position = Vector2(60 + i * 90, 300 - (i % 3) * 60); b.size = Vector2(70, 420 + (i % 3) * 60); bg.add_child(b)

	var hud := Hud.new(); root.add_child(hud)
	var acts: Array = []
	hud.onStart = func(): acts.append("start")
	# fake world for the floor plans
	var rng := U.mulberry32(5)
	var floors := []
	for f in C.ROOF + 1:
		var cols := []
		for k in 400:
			var x := (rng.next() - 0.5) * 2 * C.EXT; var z := (rng.next() - 0.5) * 2 * C.EXT
			var w := 2 + rng.next() * 14; var d := 2 + rng.next() * 6
			cols.append({"minX": x, "maxX": x + w, "minZ": z, "maxZ": z + d, "top": 3.0 if k % 3 else 1.0})
		floors.append({"colliders": cols})
	var city := {"mapRoads": [U.R(-C.CITY_EXT, C.CITY_EXT, C.EXT + 117, C.EXT + 135)], "mapPark": [U.R(-C.EXT - 100, C.EXT + 100, C.EXT + 10, C.EXT + 100)],
		"mapWalks": [U.R(-C.CITY_EXT, C.CITY_EXT, C.EXT + 110, C.EXT + 117)], "mapBlocks": [U.R(-200, -100, C.EXT + 140, C.EXT + 200)]}
	var t0 := Time.get_ticks_usec()
	hud.buildMaps({"floors": floors, "city": city})
	print("buildMaps: %.0f ms, %d maps, ground %dpx" % [(Time.get_ticks_usec() - t0) / 1000.0, hud.floorMaps.size(), hud.floorMapTexture(C.GROUND).get_width()])
	await _frames(root, 3)
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_title.png")
	hud.el.startBtn.emit_signal("pressed")
	print("start button -> ", acts)

	# in game
	hud.showEl("intro", false); hud.showEl("hud", true)
	var player := {"floor": C.GROUND + 2, "pos": Vector3(10, 0, 5), "yaw": 0.6, "fuses": 1, "cans": 2, "meat": 1}
	hud.objective("Find the <b>breaker fuses</b> — the security office lists three spares. Then restore power at <b>Operations</b>, Level 2.")
	hud.prompt("<kbd>E</kbd> Smash the glass door <small>(loud)</small>")
	hud.bars(0.62, 0.15)
	hud.inventory(player, 1)
	hud.showFloor(player.floor)
	hud.mode("first")
	hud.toast("Breaker fuse")
	hud.timer("HELICOPTER ETA 1:24")
	hud.say([["you", "That sound… tearing. Wet. It's <b>eating</b>.", 4]])
	hud.danger(0.5)
	hud.debug("fps 60\nlion stalk f3 aware 0.42")
	var markers := [{"f": player.floor, "x": 40.0, "z": -20.0, "label": "Fuse", "primary": true},
		{"f": player.floor, "x": -30.0, "z": 30.0, "label": "Breaker", "primary": true, "color": "#7fd0ff"},
		{"f": player.floor, "x": 150.0, "z": 0.0, "label": "Far", "primary": true},
		{"f": player.floor + 2, "x": 0.0, "z": 0.0, "label": "Ladder", "primary": true}]
	var lionMark := {"f": player.floor, "x": 25.0, "z": 18.0}
	hud.showMap = true
	var us := 0
	for i in 20:
		var a := Time.get_ticks_usec()
		hud.tick(1.0 / 60); hud.drawMap(player, markers, lionMark)
		hud.objective("Find the <b>breaker fuses</b> — the security office lists three spares. Then restore power at <b>Operations</b>, Level 2.")
		hud.bars(0.62, 0.15); hud.inventory(player, 1); hud.showFloor(player.floor)
		us += Time.get_ticks_usec() - a
		await root.get_tree().process_frame
	print("hud per-frame cost: %.0f us" % [us / 20.0])
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_game.png")
	hud.say([["radio", "We see your flare! ETA a minute and a half. Hold on.", 3.5], ["sys", "New: floor lights, elevator, roof hatch and the radio are available at the console.", 3]])
	hud.cycleMap()
	hud.drawMap(player, markers, {"f": 1, "x": 0.0, "z": 0.0})
	hud.flash()
	for i in 260: # play through the 4 s subtitle
		hud.tick(1.0 / 60)
		if i % 4 == 0: await root.get_tree().process_frame
	hud.tick(0.0); hud.drawMap(player, markers, {"f": 1, "x": 0.0, "z": 0.0})
	await _frames(root, 3)
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_fullmap.png")
	hud.cycleMap(); hud.drawMap(player, markers, null)

	# ops console
	var state := {"power": true, "camCooldown": 0.0, "paCooldown": 12.4, "camInfo": "Movement: <b>Level 3</b>, the West Court. (Shown on your map for 18s.)",
		"lit": [false, true, false, true, false, false, false, false], "elevator": true, "hatch": false, "radioDone": false}
	hud.openConsole(state, func(act): acts.append(act))
	hud._cons.cams.emit_signal("pressed"); hud._cons.light3.emit_signal("pressed")
	print("console open: ", hud.consoleOpen, " actions: ", acts)
	await _frames(root, 3)
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_console.png")
	state.power = false; hud.renderConsole(state)
	hud.closeConsole()
	print("console open after close: ", hud.consoleOpen)

	# pause + end
	hud.showEl("pause", true)
	await _frames(root, 3)
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_pause.png")
	hud.showEl("pause", false)
	hud.setEnd("CAUGHT", "It found you on <b>Level 3</b>.<br>Lions hunt by sight and sound — the dark, the quiet and crouching behind cover are your friends.", true)
	hud.showEl("end", true); hud.showEl("hud", false)
	await _frames(root, 3)
	if shots: await load("res://tests/shot.gd").save(root, out + "/hud_end.png")
	hud.clearSubs(); hud.prompt(null); hud.timer("")
	print("RESULT OK")
	return 0

func _frames(root: Node, n: int) -> void:
	for i in n: await root.get_tree().process_frame
