extends RefCounted
## Soak (headless, ~4 min): long hunts looking for a stuck lion (BUGS.md B2). Prints, per run, the
## seconds it stood still beyond a 20 s grace, where, deaths, and its time per state. Not a
## pass/fail test: read the numbers.
##   godot --headless --path godot res://tests/runner.tscn -- res://tests/tools/lion_soak.gd
var main
const DT := 1.0 / 30
func simRun(tag: String, minutes: float, pl: Dictionary) -> void:
	main.restartGame()
	main.hud.onStart.call(); main.G.phase = "playing"
	main.endPrologue()
	main.player.reset(pl)
	main.G.checkpoint = pl
	var L: Lion = main.lion
	var still := 0.0; var total := 0.0; var worst := 0.0; var worstAt := ""
	var ref: Vector3 = L.pos; var refT := 0.0
	var deaths := 0; var states := {}
	var t := 0.0
	var errs := 0
	while t < minutes * 60:
		main.update(DT); main.input.pressed.clear(); t += DT
		L = main.lion
		states[L.state] = states.get(L.state, 0.0) + DT
		if main.G.phase == "dead": deaths += 1; main.respawn(); ref = main.lion.pos; refT = 0.0; continue
		if main.G.phase != "playing": continue
		if L.pos.distance_to(ref) > 1.0 or L.trav != null:
			if refT > 20.0:
				total += refT - 20.0
				if refT > worst: worst = refT; worstAt = "f%d (%.1f, %.1f) %s path=%s blockedCell=%s" % [L.floor, ref.x, ref.z, L.state, "null" if L.path == null else str(L.path.size()), str(not L.nav.isFree(ref.x, ref.z))]
			ref = L.pos; refT = 0.0
		else: refT += DT
	if refT > 20.0:
		total += refT - 20.0
		if refT > worst: worst = refT; worstAt = "f%d (%.1f, %.1f) %s (still there at the end) path=%s blockedCell=%s goal=%s" % [L.floor, ref.x, ref.z, L.state, "null" if L.path == null else str(L.path.size()), str(not L.nav.isFree(ref.x, ref.z)), str(L.goal)]
	var top := states.keys(); top.sort_custom(func(a, b): return states[a] > states[b])
	var ss := ""
	for k in top.slice(0, 6): ss += "%s %.0fs  " % [k, states[k]]
	print("%s: %d min, motionless beyond 20 s grace: %.0f s (longest %.0f s at %s); deaths %d; %s" % [tag, int(minutes), total, worst, worstAt, deaths, ss])
func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	for i in 4: simRun("undisturbed %d (player in the car park corner)" % i, 20, {"f": 0, "x": -150.0, "z": -150.0, "yaw": 0.0})
	simRun("hunted A (player stands in a Level 3 corridor)", 20, {"f": 4, "x": -90.0, "z": 0.0, "yaw": 0.0})
	simRun("hunted B (player stands outside on the street)", 20, {"f": 1, "x": 60.0, "z": -350.0, "yaw": 0.0})
	var st: Dictionary = main.world.openStores.filter(func(s): return s.f == 3 and not s.has("k"))[4]
	simRun("hunted C (player at the back of an open store, Level 2: %s)" % st.name, 20, {"f": 3, "x": st.spots[0].x, "z": st.spots[0].z, "yaw": 0.0})
	simRun("hunted D (player on the roof before the hatch)", 15, {"f": 8, "x": 100.0, "z": 0.0, "yaw": 0.0})
	return 0
