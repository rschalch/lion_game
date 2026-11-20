extends RefCounted
## Settings screen: open it from the intro, change the resolution and graphics, screenshot.
func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else OS.get_temp_dir()
	Settings.PATH = "user://settings_test.cfg"   # never the player's own settings file
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	var s: Settings = main.settings
	s.display = "windowed"   # keep the test in its window
	print("choices ", s.resolutionChoices())
	main.hud.openSettings("intro")
	for i in 10: await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out + "/settings.png")
	s.set_value("resolution", 720)
	print("720 -> scale ", root.get_viewport().scaling_3d_scale, " win ", DisplayServer.window_get_size())
	s.set_value("graphics", 2)
	print("low -> level ", main.quality.level, " auto ", main.quality.auto)
	s.set_value("resolution", 0); s.set_value("graphics", "auto")
	print("auto -> scale ", root.get_viewport().scaling_3d_scale, " level ", main.quality.level, " auto ", main.quality.auto)
	# volumes: each scales its own bus on top of the designed level, 0 mutes, and they're saved
	main.audio.init()
	var bus := func(n): return AudioServer.get_bus_index(n)
	print("voice send ", AudioServer.get_bus_send(bus.call("Voice")))
	s.set_value("music", 50); s.set_value("voices", 0); s.set_value("effects", 30)
	print("music db ", snappedf(AudioServer.get_bus_volume_db(bus.call("Music")), 0.1), " (want ", snappedf(linear_to_db(0.4), 0.1), ")",
		" voice muted ", AudioServer.is_bus_mute(bus.call("Voice")),
		" fx db ", snappedf(AudioServer.get_bus_volume_db(bus.call("Fx")), 0.1), " (want ", snappedf(linear_to_db(0.27), 0.1), ")")
	var s2 := Settings.new(main.quality)
	print("reloaded ", Settings.volume)
	for k in Settings.VOLUME_BUS: s2.set_value(k, 100)
	print("voice unmuted ", not AudioServer.is_bus_mute(bus.call("Voice")))
	main.hud.closeSettings()
	print("intro visible ", main.hud.el.intro.visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
