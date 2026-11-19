extends RefCounted
## The rainy night: lightning flickers and its thunder (sooner for a close strike), the flash
## reaching the skylight lights and the window glass; and only a few stores with their lights on.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _run(w: Weather, secs: float, claps: Array) -> float:
	var peak := 0.0
	var t := 0.0
	while t < secs:
		w.update(0.02, func(close, k): claps.append([t, close, k])); t += 0.02
		peak = maxf(peak, w.flash)
	return peak

func run(root: Node, _args: Array):
	# the storm on its own
	var w := Weather.new(7)
	var claps: Array = []
	w.strike(true)
	var peak := _run(w, 1.5, claps)
	check(peak > 0.95, "a close strike: a full flash (%.2f)" % peak)
	check(claps.size() == 1 and claps[0][1] and claps[0][0] < 0.12, "its thunder with the flash %s" % [claps])
	check(w.flash < 0.05, "and the flash is gone in a moment (%.2f)" % w.flash)
	claps.clear()
	w.strike(false)
	peak = _run(w, 7.0, claps)
	check(peak > 0.25 and peak < 0.6, "a far strike: a dimmer flash (%.2f)" % peak)
	check(claps.size() == 1 and not claps[0][1] and claps[0][0] > 0.05 and claps[0][0] < 0.45, "its thunder a moment later %s" % [claps])
	claps.clear()
	var w2 := Weather.new(3)
	_run(w2, 300.0, claps)
	check(claps.size() >= 8 and claps.size() <= 25, "a storm overhead: %d strikes in five minutes" % claps.size())

	# in the game
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"; main.lion.dormant = true
	main.weather.strike(true)
	main.updateWeather(0.02, false)
	check(main.pool.skyFlash > 0.9 and main.world.M.window.emission_enabled, "the flash reaches the skylight lamps and the window glass")
	for i in 100: main.updateWeather(0.02, false)
	check(main.pool.skyFlash == 0.0 and not main.world.M.window.emission_enabled, "and goes again")
	main.player.reset({"f": C.GROUND + 2, "x": 90.0, "z": 0.0, "yaw": 0.0})
	main.updateWeather(0.02, false)
	check(main.rain.visible and not main.rain.splashes.emitting, "inside: rain beyond the windows, no splashes at your feet")
	main.updateWeather(0.02, true)
	check(main.rain.visible and main.rain.splashes.emitting, "out in it: rain and splashes")
	main.player.reset({"f": 0, "x": 20.0, "z": 20.0, "yaw": 0.0})
	main.updateWeather(0.02, false)
	check(not main.rain.visible, "none in the car park")
	# only a few stores with their lights on
	var perFloor := {}
	for s in main.world.lightSources:
		if s.get("signMat") != null and is_equal_approx(s.intensity, 16.0) and is_equal_approx(s.distance, 15.0):
			perFloor[s.f] = perFloor.get(s.f, 0) + 1
	var most := 0
	for f in perFloor: most = maxi(most, perFloor[f])
	print("  stores with lights on, per floor: ", perFloor)
	check(most <= 12, "just a few stores lit per floor (at most %d)" % most)
	# the power cut: what still burns inside is turned down until the generators are back
	main.applyBlackout()
	var neon: StandardMaterial3D = World.neonCache.values()[0]
	var dim: Color = Mat.get_color(neon)
	check(main.pool.blackout < 0.5, "power out: the lit stores and live fixtures turned down (%.2f)" % main.pool.blackout)
	main.G.power = true; main.applyBlackout()
	var full: Color = Mat.get_color(neon)
	check(main.pool.blackout == 1.0 and full.r > dim.r * 2.5, "power back: full light and full neon (%.2f -> %.2f)" % [dim.r, full.r])
	main.G.power = false; main.applyBlackout()
	check(Mat.get_color(neon).is_equal_approx(dim), "and down again after a restart")
	print("WEATHER TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
