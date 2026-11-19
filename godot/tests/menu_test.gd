extends RefCounted
## Windowed, muted: the menus are vertical selectors driven by the arrow keys. Walks the title menu,
## opens Controls and Settings with Enter, changes a setting with Right and puts it back, goes back
## with Esc; screenshots of each screen. Uses a settings file of its own (your settings.cfg is never touched).
##   godot --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/menu_test.gd <out dir>
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func key(root: Node, k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
		Input.parse_input_event(e)
		await root.get_tree().process_frame
	await root.get_tree().process_frame

func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else OS.get_temp_dir()
	Settings.PATH = "user://settings_menu_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5: await root.get_tree().process_frame
	await Tex.finalize()
	var hud: Hud = main.hud
	main.settings.display = "windowed"
	for i in 3: await root.get_tree().process_frame
	var M: Dictionary = hud._menus.intro
	check(M.items[M.sel] == hud.el.startBtn, "title menu starts on 'Enter the dark'")
	await load("res://tests/shot.gd").save(root, out + "/menu_intro.png")
	await key(root, KEY_DOWN)
	var s1: int = M.sel
	check(M.items[s1].visible and M.items[s1] != hud.el.startBtn, "Down moves the selection (skipping hidden items)")
	# the recorded "hover" sound (assets/audio/ui), or the synthesized tick when that file is missing
	var hover = hud._uiStreams.get("hover")
	var played: bool = hud._tickPlayer != null if hover == null else hud._uiPlayers.any(func(q): return q.stream == hover)
	check(played, "a move plays the menu hover sound")
	await key(root, KEY_UP)
	check(M.items[M.sel] == hud.el.startBtn, "Up moves it back")
	await key(root, KEY_UP)
	check(M.sel != 0 or not M.items[M.items.size() - 1].visible, "Up from the top wraps to the bottom")
	# Controls
	while M.items[M.sel].text != "CONTROLS": await key(root, KEY_DOWN)
	await key(root, KEY_ENTER)
	check(hud.el.controls.visible and not hud.el.intro.visible, "Enter on Controls opens the keys screen")
	await load("res://tests/shot.gd").save(root, out + "/menu_controls.png")
	await key(root, KEY_ESCAPE)
	check(hud.el.intro.visible and not hud.el.controls.visible, "Esc goes back to the title menu")
	# Settings
	while M.items[M.sel].text != "SETTINGS": await key(root, KEY_DOWN)
	await key(root, KEY_ENTER)
	check(hud.el.settings.visible, "Enter on Settings opens settings")
	var S: Dictionary = hud._menus.settings
	check(S.items[S.sel].get_meta("key", "") == "difficulty", "settings start on Difficulty")
	var d0: String = main.settings.difficulty
	await key(root, KEY_RIGHT)
	check(main.settings.difficulty != d0, "Right changes it (%s -> %s)" % [d0, main.settings.difficulty])
	await load("res://tests/shot.gd").save(root, out + "/menu_settings.png")
	await key(root, KEY_LEFT)
	check(main.settings.difficulty == d0, "Left changes it back")
	await key(root, KEY_ESCAPE)
	check(hud.el.intro.visible and not hud.el.settings.visible, "Esc closes settings")
	# pause menu
	hud.showEl("intro", false); hud.showEl("pause", true)
	await root.get_tree().process_frame
	check(hud._menus.pause.items[hud._menus.pause.sel] == hud.el.resumeBtn, "pause menu starts on Resume")
	await load("res://tests/shot.gd").save(root, out + "/menu_pause.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("MENU TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
