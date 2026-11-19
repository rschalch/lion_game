extends Node
## Test/tool runner: godot --headless res://tests/runner.tscn -- res://tests/xxx.gd [args]
## The script's run(runner, args) may be a coroutine; the runner quits when it returns.
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- res://tests/script.gd"); get_tree().quit(2); return
	# the game starts full screen; tests run in a 1600 x 900 window unless asked otherwise
	if not args.has("--fullscreen") and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		for i in 60:   # leaving full screen is animated on macOS
			await get_tree().process_frame
			if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED: break
		for i in 10: await get_tree().process_frame
		DisplayServer.window_set_size(Vector2i(1600, 900))
	args.erase("--fullscreen")
	# a script that doesn't load (a parse error) must end the run, not leave the game running
	var scr = load(args[0]) if ResourceLoader.exists(args[0]) else null
	if scr == null or not (scr is Script) or not scr.can_instantiate():
		push_error("runner: can't load %s" % args[0]); print("FAIL can't load ", args[0]); get_tree().quit(3); return
	var s = scr.new()
	if s is Node: add_child(s)
	var code = await s.run(self, args.slice(1))
	get_tree().quit(code if code is int else 0)
