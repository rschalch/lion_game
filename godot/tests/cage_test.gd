extends RefCounted
## The lion starts locked in the show cage: it paces, glares and lunges at the bars when you get
## close, nothing gets through the bars, and the door holds until the power grid comes back on.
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
	var L = main.lion
	var c: Dictionary = main.world.cage
	check(L.cage != null and L.state == Lion.ST.CAGED, "starts locked in the cage (%s)" % L.state)
	check(main._gate == 0.0 and not main._gateUnlocked and not c.col.get("off", false), "cage door shut and locked")
	# far away: it paces back and forth inside
	main.player.reset({"f": c.f, "x": 60.0, "z": 30.0, "yaw": 0.0})
	var xs: Array = []
	for i in 300: L.update(1.0 / 30, main.player, main.computeEnv()); xs.append(L.pos.x)
	var inside: bool = absf(L.pos.x - c.x) < c.hx + 1.2 and absf(L.pos.z - c.z) < c.hz + 1.1
	check(xs.max() - xs.min() > 1.0 and inside, "paces inside the cage (x %.1f..%.1f)" % [xs.min(), xs.max()])
	check(L.pos.y > c.f * C.H + 0.4, "stands on the stage (y %.2f)" % L.pos.y)
	check(not L.hearNoise(c.f, c.x + 3, c.z, 30), "doesn't chase noises from inside the cage")
	# the bars are solid
	var cols: ColliderSet = L._cols(c.f)
	check(Phys.supportAt(c.x - c.bx, c.z + 3.0, 3.0, cols, 0.25) > 3.5 or main.world.floors[c.f].colliders.has(c.col), "bars block the way")
	# a floor up at the atrium rail, flashlight on it: it freezes and stares up first, then paces
	# under you looking up and growling (no crouch at the bars: you're out of reach)
	var P = main.player
	var aim := func(px: float, pz: float) -> void:
		P.reset({"f": c.f + 1, "x": px, "z": pz, "yaw": 0.0})
		var to: Vector3 = L.headPos() - P.eye()
		P.yaw = atan2(-to.x, -to.z); P.pitch = asin(to.y / to.length())
	P.flashlight = true; main.flashlight.light_energy = 18.0
	aim.call(c.x + 8.0, c.z + 13.0)
	var env0: Dictionary = main.computeEnv()
	check(env0.flashOnLion, "flashlight from the balcony above reaches it through the atrium")
	var lunges0: int = main.G.pro.lunges
	for i in 30:
		aim.call(c.x + 8.0, c.z + 13.0)
		L.update(1.0 / 30, P, main.computeEnv())
	check(L.flashT > 0 and L.lightLookT > 0 and L.curSpeed < 0.3, "lit from above: it freezes and stares up first (speed %.2f)" % L.curSpeed)
	var cxs: Array = []
	var pitch := 0.0
	for i in 30 * 8:
		aim.call(c.x + 8.0, c.z + 13.0)
		L.update(1.0 / 30, P, main.computeEnv()); cxs.append(L.pos.x); pitch = maxf(pitch, L.lookPitchS)
	check(cxs.max() - cxs.min() > 0.6, "then paces under you (x %.1f..%.1f)" % [cxs.min(), cxs.max()])
	check(pitch > 0.3, "looking up at the balcony (pitch %.2f)" % pitch)
	check(L._mood() == AudioEngine.MOOD_HUNT, "its voice turns hostile (mood %d)" % L._mood())
	check(main.G.pro.lunges == lunges0 and L.cage != null, "no bar strikes at a man a floor up")
	P.flashlight = false
	for i in 30 * 5: L.update(1.0 / 30, P, main.computeEnv())
	check(L.flashT == 0 and L._mood() == AudioEngine.MOOD_CALM, "light off: it settles back")
	P.flashlight = true
	aim.call(c.x + 8.0, c.z + 20.0) # back from the rail: the slab is in the way
	check(not main.computeEnv().flashOnLion, "back from the rail the floor hides it")
	P.flashlight = false
	# walk up to the bars: it turns on you and throws itself at them, but the door holds
	main.player.reset({"f": c.f, "x": c.x - (c.hx + 3.2), "z": c.z, "yaw": 0.0})   # just outside the bars
	main.G.pro.cage = true
	print("  player f%d pos %s  lion f%d %s" % [main.player.floor, main.player.pos, L.floor, L.pos])
	var lunges := 0
	main.G.step = 2   # the fuse hunt: still dark
	var moves := {}
	var through := -INF   # how far its nose got past the bars (> 0: through them)
	var sk: Skeleton3D = L.gltf.skel if L.gltf != null else null
	var nb: int = sk.find_bone("FX_Nose") if sk != null else -1
	for i in 30 * 20:   # 14 s sometimes held only two lunges (random gaps and roars)
		L.update(1.0 / 30, main.player, main.computeEnv()); main.updatePrologue(1.0 / 30)
		if L.fury != "": moves[L.fury] = true
		if nb >= 0:
			var g: Vector3 = sk.global_transform * sk.get_bone_global_pose(nb).origin
			through = maxf(through, maxf(absf(g.x - c.x) - c.bx, absf(g.z - c.z) - c.bz))
		if L.cage == null or c.col.get("off", false): break
	check(main.G.pro.lunges >= 3, "throws itself at the bars when you're close (%d blows; %s)" % [main.G.pro.lunges, ", ".join(moves.keys())])
	check(moves.has("slam") and moves.size() >= 2, "slams them, and rears up or swipes through them too")
	check(nb < 0 or through < 0.05, "its head stays this side of the bars (nose %+.2f m)" % through)
	main._cageStrike("slam", 1.0)
	var lean := 0.0
	for i in 6:
		main.G.time += 1.0 / 30; main.updateCageShake(1.0 / 30)
		lean = maxf(lean, Vector2(c.bars.transform.basis.y.x, c.bars.transform.basis.y.z).length())
	main._cageShake = 0.0; main.updateCageShake(0.0)
	check(lean > 0.005 and c.bars.transform.basis.y.is_equal_approx(Vector3.UP), "a blow sets the bars swaying, then they stand straight again (lean %.3f)" % lean)
	check(main.G.pro.stage < 9 and L.cage != null and main._gate == 0.0 and not c.col.get("off", false), "in the dark the door holds, however hard it throws itself at it")
	main.powerOn()
	check(main.G.pro.stage == 9 and c.col.get("off", false) and main._gate == 1.0 and main._gateUnlocked and not main.cut.active, "the power comes back on: the lock lets go, the gate is open, it's out (no cutscene away from Operations)")
	main.player.reset({"f": c.f, "x": 80.0, "z": 60.0, "yaw": 0.0})
	for i in 30 * 6: L.update(1.0 / 30, main.player, main.computeEnv())
	var gone: bool = L.cage == null and (L.floor != c.f or U.hypot(L.pos.x - c.x, L.pos.z - c.z) > 6)
	check(gone, "bolts out of the cage into the mall (%s f%d %.1f,%.1f)" % [L.state, L.floor, L.pos.x, L.pos.z])
	# respawn before the escape puts it back in the cage
	main.G.pro.stage = 0
	main.respawn()
	check(L.cage != null, "respawn before the escape: back in the cage")
	# watch it break out from just outside the bars: it comes straight for you
	main.player.reset({"f": c.f, "x": c.x - (c.bx + 1.0), "z": c.z, "yaw": 0.0})
	main.G.pro.stage = 2; main.G.pro.cage = true
	main.endPrologue()
	var went := ""
	for i in 30 * 10:
		L.update(1.0 / 30, main.player, main.computeEnv()); main.updatePrologue(1.0 / 30)
		if L.state in [Lion.ST.CHARGE, Lion.ST.KILL, Lion.ST.FLEE]: went = L.state; break
	check(went == Lion.ST.CHARGE or went == Lion.ST.KILL, "you watched it break out: it comes for you (%s)" % went)
	# loose on the ground floor, lit from two floors up: it comes under the light, never up
	main.G.pro.stage = 0
	main.respawn()
	L.cage = null; L.reset({"f": c.f, "x": -14.5, "z": -11.0}); L.setState(Lion.ST.WANDER); L.pauseT = 0
	P.flashlight = true; main.flashlight.light_energy = 18.0
	P.reset({"f": c.f + 2, "x": -14.5, "z": 12.5, "yaw": 0.0})
	var aim2 := func() -> void:
		var to: Vector3 = L.headPos() - P.eye()
		P.yaw = atan2(-to.x, -to.z); P.pitch = asin(to.y / to.length())
	P.flashlight = false; L.update(1.0 / 30, P, main.computeEnv()); P.flashlight = true # pose the model where it now is
	aim2.call()
	check(main.computeEnv().flashOnLion, "loose: the beam reaches it from two floors up")
	var start: Vector3 = L.pos
	for i in 30:
		aim2.call(); L.update(1.0 / 30, P, main.computeEnv())
	check(L.lightLookT > 0 and U.hypot(L.pos.x - start.x, L.pos.z - start.z) < 0.4,
		"caught in the light: it stands and looks up first (%.2f m moved)" % U.hypot(L.pos.x - start.x, L.pos.z - start.z))
	var floors := {}
	var topSpeed := 0.0
	var minD := 999.0
	for i in 30 * 40:
		aim2.call()
		L.update(1.0 / 30, P, main.computeEnv())
		floors[L.floor] = true
		minD = minf(minD, U.hypot(L.pos.x - P.pos.x, L.pos.z - P.pos.z))
		topSpeed = maxf(topSpeed, L.curSpeed)
	check(floors.size() == 1 and L.floor == c.f and L.trav == null, "stays on its own floor (floors %s)" % [floors.keys()])
	check(topSpeed < 2.0, "then comes slowly, never rushing (top %.2f m/s)" % topSpeed)
	check(L.state == Lion.ST.INVESTIGATE and minD < 8.5, "comes to the spot under the light (%s, %.1f m)" % [L.state, minD])
	var px: Array = []
	var pp := 0.0
	# 15 s: a roar holds it still for 2.5 s or more, so 10 s from one start point was flaky (B34)
	# the torch only catches it now and then as it paces (it was like this before too), so its
	# interest comes and goes: count how much of the time it is hostile, not one frame (B34)
	var hostile := 0
	for i in 30 * 15:
		aim2.call(); L.update(1.0 / 30, P, main.computeEnv()); px.append(Vector2(L.pos.x, L.pos.z)); pp = maxf(pp, L.lookPitchS)
		if L._mood() == AudioEngine.MOOD_HUNT: hostile += 1
	var hk := hostile / float(30 * 15)
	var spread := 0.0
	for q in px:
		for r in px: spread = maxf(spread, q.distance_to(r))
	check(spread > 0.6 and spread < 6.0 and pp > 0.3 and hk > 0.3,   # 0.6 m as for the pacing in the cage; it sometimes paces only ~1 m
		"under the light: paces to and fro looking up, hostile (spread %.1f m, pitch %.2f, hostile %.0f%% of the time)" % [spread, pp, hk * 100])
	P.flashlight = false
	for i in 30 * 12: L.update(1.0 / 30, P, main.computeEnv()); floors[L.floor] = true
	check(L.lightT == 0 and floors.size() == 1 and L.state != Lion.ST.STALK, "light off: it loses interest, still downstairs (%s)" % L.state)
	P.flashlight = true
	P.reset({"f": c.f + 3, "x": -14.5, "z": 12.5, "yaw": 0.0}); aim2.call()
	check(not main.computeEnv().flashOnLion, "three floors up is too far")
	print("CAGE TEST OK" if fails == 0 else "CAGE TEST %d FAILURES" % fails)
