extends RefCounted
## Measurement (headless, ~1 min): how much of 30 minutes the lion spends foraging, with a player
## standing in the open, before and after it has seen you (BUGS.md B27). Prints; no pass/fail.
##   godot --headless --path godot res://tests/runner.tscn -- res://tests/tools/lion_forage_stats.gd
var main
const DT := 1.0 / 30
func simRun(tag: String, minutes: float, pl: Dictionary, knows: bool) -> void:
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	main.endPrologue()
	main.player.reset(pl); main.G.checkpoint = pl
	main.lion.knows = knows
	var states := {}; var enter := {}; var prev := ""; var deaths := 0; var t := 0.0
	var per5 := []
	var acc := 0.0
	while t < minutes * 60:
		main.update(DT); main.input.pressed.clear(); t += DT
		var L: Lion = main.lion
		if main.G.phase == "dead": deaths += 1; main.respawn(); main.lion.knows = true; continue
		states[L.state] = states.get(L.state, 0.0) + DT
		if L.state == "forage": acc += DT
		if L.state != prev: enter[L.state] = enter.get(L.state, 0) + 1; prev = L.state
		if int(t / 300) > per5.size(): per5.append(int(acc)); acc = 0.0
	var left := 0
	for s in main.world.foodSpots: if s.left > 0: left += 1
	var top := states.keys(); top.sort_custom(func(a, b): return states[a] > states[b])
	var ss := ""
	for k in top.slice(0, 8): ss += "%s %.0fs/%dx  " % [k, states[k], enter.get(k, 0)]
	print("%s: %d min, deaths %d, forage seconds per 5 min %s, kitchens with food left %d/%d; %s" % [tag, int(minutes), deaths, str(per5), left, main.world.foodSpots.size(), ss])
func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	var pl := {"f": 4, "x": -90.0, "z": 0.0, "yaw": 0.0}
	simRun("it has NOT seen you; you stand in a Level 3 corridor, torch on", 30, pl, false)
	simRun("it HAS seen you (knows); you stand in a Level 3 corridor, torch on", 30, pl, true)
	return 0
