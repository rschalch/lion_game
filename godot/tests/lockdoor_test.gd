extends RefCounted
## Doors you lock from inside (restrooms, staff storerooms): you shut yourself in, the doorway turns
## solid for you, the lion and its paths; the lion, hunting you, batters the door, can't get at you
## through it, gives up and searches; you unlock and walk out.
var main
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	var W: Dictionary = main.world
	var n: int = W.lockDoors.size()
	var fl := {}
	for d in W.lockDoors: fl[d.f] = true
	check(n >= 20 and fl.size() >= 6, "lockable doors on most floors (%d doors on %d floors)" % [n, fl.size()])
	# a staff storeroom's front door on Level 2 (2.2 m wide: the lion fits through it open; the 1.6 m
	# restroom doors are too narrow for it anyway)
	var d: Dictionary = {}
	for e in W.lockDoors:
		if e.f == C.GROUND + 2 and is_equal_approx(e.width, 2.2): d = e; break
	check(not d.is_empty() and d.col.off and not d.locked, "doors start open")
	check(main.navs[d.f].isFree(d.x, d.z), "open, the lion can walk through")
	var P = main.player
	var inside := Vector3(d.x - d.n.x * 1.2, d.f * C.H, d.z - d.n.z * 1.2)
	P.reset({"f": d.f, "x": inside.x, "z": inside.z, "yaw": 0.0})
	var it = main.currentInteraction()
	check(it != null and str(it.text).contains("lock"), "inside: E shuts and locks it (%s)" % [it.text if it else "nothing"])
	# the lion, hunting you, in the corridor
	var L = main.lion
	L.cage = null; L.dormant = false
	L.reset({"f": d.f, "x": d.x + d.n.x * 14.0, "z": d.z + d.n.z * 14.0})
	L.knows = true; L.awareness = 1.2; L.setState(Lion.ST.STALK)
	L.lastSeen = {"f": d.f, "x": inside.x, "z": inside.z}
	main.toggleLockDoor(d)
	check(d.locked and not d.col.off, "locked: the doorway is solid")
	# a storeroom may have a back door into the staff corridor too: lock that one as well
	var others: Array = W.lockDoors.filter(func(e): return e != d and e.f == d.f and U.hypot(e.x - d.x, e.z - d.z) < 14.0 and absf((e.x - d.x) * d.t.x + (e.z - d.z) * d.t.z) < 3.0)
	for e in others: e.locked = true; e.col.off = false; main.rebuildNav(e.f, e.col)
	print("  back doors locked too: ", others.size())
	check(not main.navs[d.f].isFree(d.x, d.z), "...and closed to the lion's paths")
	var outside := Vector3(d.x + d.n.x * 1.2, 0, d.z + d.n.z * 1.2)
	var batters := [0]
	L.hooks["onBatter"] = func(dd): batters[0] += 1; main.shakeLockDoor(dd)
	var killed := [0]
	L.hooks["onKill"] = func(): killed[0] += 1
	var seen := {}
	var minD := 999.0
	for i in 30 * 60:
		L.update(1.0 / 30, P, main.computeEnv()); main.updateLockDoors(1.0 / 30)
		seen[L.state] = true
		minD = minf(minD, U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z))
		if seen.has(Lion.ST.SEARCH) and batters[0] > 0: break
	print("  states ", seen.keys(), "  batters ", batters[0], "  closest %.1f m" % minD, "  killed ", killed[0])
	check(seen.has(Lion.ST.LADDER) and batters[0] >= 2, "it batters the door (%d slams)" % batters[0])
	check(killed[0] == 0 and L.state != Lion.ST.KILL, "it can't get at you through it")
	check(seen.has(Lion.ST.SEARCH), "then gives up and searches")
	check(main._lockSide(d) < 0 and U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z) > 1.0, "you're still inside, it's still outside")
	# unlock and out
	it = main.currentInteraction()
	check(it != null and str(it.text).contains("Unlock"), "E unlocks it again")
	main.toggleLockDoor(d)
	check(not d.locked and d.col.off and main.navs[d.f].isFree(d.x, d.z), "unlocked: open again")
	# from outside a locked door you can't do anything
	main.toggleLockDoor(d)
	P.reset({"f": d.f, "x": outside.x, "z": outside.z, "yaw": 0.0})
	it = main.currentInteraction()
	check(it != null and it.e == null, "from outside it's just locked (%s)" % [it.text if it else "nothing"])
	print("LOCKDOOR TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
