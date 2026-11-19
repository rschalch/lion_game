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
	main.hud.closeSettings()
	print("intro visible ", main.hud.el.intro.visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
