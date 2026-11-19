extends RefCounted
## Headless (Dummy driver) test for AudioEngine + Music: clip counts, every public method, CPU cost.
func run(root: Node, _args: Array):
	var fails := 0
	var audio := AudioEngine.new(); root.add_child(audio)
	var t0 := Time.get_ticks_usec()
	audio.init()
	var tInit := (Time.get_ticks_usec() - t0) / 1000.0
	var nSfx := 0; var nSteps := 0
	for k in audio.sfx: nSfx += audio.sfx[k].size()
	for k in audio.steps: nSteps += audio.steps[k].size()
	print("lion clips: %d  sfx: %d  steps: %d  (init %.0f ms)" % [audio.samples.size(), nSfx, nSteps, tInit])
	if audio.samples.size() != 43: print("FAIL lion clip count"); fails += 1
	# spoken lines: every clip in the index exists, and a subtitle finds its clip through tags,
	# ellipses and the per-game values (lion name, channel, door code)
	audio._loadVoiceIndex()
	var clips: Array = audio.voiceIndex.get("lines", {}).values() + audio.voiceIndex.get("pa", [])
	for p in audio.voiceIndex.get("patterns", []): clips.append(p.clip)
	var missing := clips.filter(func(c): return not ResourceLoader.exists(AudioEngine.VOICE_DIR + c + ".mp3"))
	print("voice clips: %d indexed, %d missing" % [clips.size(), missing.size()])
	if clips.size() < 170 or missing.size(): print("FAIL voice clips ", missing.slice(0, 5)); fails += 1
	for pair in [["It saw me. It <b>knows</b> I'm here.", "you/seen_1"],
			["…What was that?", "you/roar_1"],
			["Need… a second…", "you/winded_3"],
			["Kibwe… a lion. Here, tonight.", "you/poster_lion_kibwe"],
			["Tonight's headliner. That's the console password: <b>SEFU</b>.", "you/poster_pass_sefu"],
			["Get the helipad lights on and set the landing beacon to channel 11. Then fire a flare so he can see you.", "radio/r_pad_11"],
			["Maintenance log: spare fuse kits left in open stores on floors B1, G, 6.", "you/breaker_floors_B1_G_6"],
			["\"The day we opened, DD MM\" — that's the Ops door code. <b>1403</b>.", "you/door_code"],
			["New: floor lights, elevator and the radio are available at the console.", ""]]:
		var want: String = (AudioEngine.VOICE_DIR + pair[1] + ".mp3") if pair[1] != "" else ""
		if audio.voiceClip(pair[0]) != want: print("FAIL voiceClip(%s) = %s" % [pair[0], audio.voiceClip(pair[0])]); fails += 1
	var spoke := audio.speak("you", "Raw meat. Still cold.")
	if spoke < 0.5: print("FAIL speak returned %.2f" % spoke); fails += 1
	if audio.speak("sys", "Supervisor session open.") != 0.0: print("FAIL system lines must stay silent"); fails += 1
	if audio.paAnnounce(near0()) < 2.0: print("FAIL paAnnounce"); fails += 1
	if nSfx != 30: print("FAIL sfx count"); fails += 1
	if nSteps != 63: print("FAIL step count %d" % nSteps); fails += 1
	for k in AudioEngine.STEP_SETS:
		if audio.steps.get(k, []).is_empty(): print("FAIL no footsteps for %s" % k); fails += 1
	t0 = Time.get_ticks_usec()
	while not audio.synthReady: await root.get_tree().process_frame
	print("synth rendered in background: %.0f ms, %d sounds" % [(Time.get_ticks_usec() - t0) / 1000.0, audio.synth.size()])
	for k in audio.synth:
		var b: Dictionary = audio.synth[k][0]
		print("  synth %-10s x%d  len %.2fs  k %.3f" % [k, audio.synth[k].size(), b.len, b.k])
	var music := Music.new(audio)
	music.start()
	print("music layers: ", music.layers.keys(), " sting: ", music.sting != null)
	if music.layers.size() != 4 or music.sting == null: print("FAIL music"); fails += 1

	audio.setListener(Vector3(0, 1.6, 0), Vector3(0, 0, -1))
	var near := Vector3(3, 1.3, -4); var far := {"x": 60.0, "y": 1.3, "z": 10.0}
	audio.lionOccl = 0.3
	audio.roar(near, 1.0, true); audio.roar(far, 1.0, true); audio.roar(near, 1.5, false)
	audio.snarl(near, 0.8); audio.growl(near, 0.6, 1.8); audio.growl(far, 0.5, 3.0); audio.huff(near, 0.85)
	for m in 3: audio.roar(near, 1.0, false, m); audio.snarl(near, 0.8, m); audio.growl(near, 0.6, 3.0, m)
	# the moods must sound different: a calm lion and a furious one never share a growl or a snarl
	for k in ["growl", "growlLong", "snarl", "roar"]:
		var calm: Array = AudioEngine.LION[k][0]
		var rage: Array = AudioEngine.LION[k][2]
		var shared := calm.filter(func(n): return rage.has(n))
		if shared.size(): print("FAIL %s: calm and rage share %s" % [k, shared]); fails += 1
		for m in 3:
			for n in AudioEngine.LION[k][m]:
				if not audio.samples.has(n): print("FAIL %s mood %d: clip %s not loaded" % [k, m, n]); fails += 1
	audio.sniff(near, 0.5); audio.chain(near, 0.3); audio.pant(near, 0.4); audio.thump(near, 0.4)
	audio.scratch(near, 0.5); audio.crash(near, 0.5); audio.clank(near, 0.4); audio.canThrow(far)
	audio.thud(near, 0.5); audio.meatLand(near); audio.feeding(near, 1.0); audio.glassBreak(near)
	audio.shutterStrain(near, 0.6); audio.shutterOpen(near)
	var ft = audio.fountain(Vector3(10, 1, 0))
	for k in ["walk", "sprint", "crouch"]:
		for s in ["tile", "store", "metal", "roof"]: audio.footstep(k, s)
	audio.ladderRung(); audio.breath(0.2); audio.heartbeat(0.016, 0.8); audio.blip(true); audio.blip(false)
	audio.ding(near); audio.chime(near); audio.hum(near, 3.0); audio.powerUp(); audio.flare(near)
	var heli = audio.helicopter()
	audio.creak(far); audio.drip(far)
	music.setTarget({"dread": 0.75, "tension": 0.5, "stalk": 0.8, "chase": 1.0}); music.update(); music.stinger(); music.stinger("good")
	if music.stingGood == null: print("FAIL good stinger"); fails += 1
	for th in ["title", "death", "win"]:
		music.theme(th)
		if music.themeName != th or music._theme == null or not music._theme.playing: print("FAIL theme ", th); fails += 1
	music.update()
	if music.layers.values().any(func(L): return L.v > 0.0): print("FAIL layers must hold silent under a theme"); fails += 1
	music.stopTheme(0.1); music.update()
	if music.themeName != "" or music.layers.chase.v <= 0.0: print("FAIL stopTheme"); fails += 1
	if ft == null or heli == null: print("FAIL handles"); fails += 1
	heli.setPos(Vector3(0, 40, 0)); heli.setVol(0.9)
	print("active voices: ", audio._voices.size())
	audio.suspend(); await root.get_tree().process_frame; audio.resume(); audio.init()

	# CPU per frame of the engine with everything above playing
	var frames := 120; var us := 0; var mus := 0
	for i in frames:
		audio.setListener(Vector3(sin(i * 0.05) * 5, 1.6, 0), Vector3(cos(i * 0.05), 0, -1))
		var a := Time.get_ticks_usec()
		audio._process(1.0 / 60.0)
		var am := Time.get_ticks_usec(); music._process(1.0 / 60.0); music.update(); mus += Time.get_ticks_usec() - am
		us += Time.get_ticks_usec() - a
		await root.get_tree().process_frame
	print("update cost: %.1f us/frame (music part %.1f) with %d voices (avg over %d frames)" % [float(us) / frames, float(mus) / frames, audio._voices.size(), frames])
	ft.stop(); heli.stop()
	for i in 30: await root.get_tree().process_frame
	print("buses: ", AudioServer.bus_count, " free lion buses: ", audio._lionBusFree.size())
	audio.queue_free()
	await root.get_tree().process_frame
	print("RESULT ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	return 0 if fails == 0 else 1

func near0() -> Vector3: return Vector3(3, 4, -4)
