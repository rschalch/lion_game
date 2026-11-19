extends RefCounted
## Regression checks for the bugs in BUGS.md (audit of 2026-11-16) that have a headless
## reproduction: B22 (safe on a tall shelf), B23 (safe on an escalator), B24 (store lights dim a
## shared neon atlas page), B28 (old sounds play into the next run), B30 (a save made in the
## elevator shuts you in), plus two things that were fine and should stay fine: every open store
## is reachable for the lion, and a hunted player in the open gets caught.
## These FAIL until the bugs are fixed, so the suite is not in the Makefile's default TESTS yet.
##   make test-bugs2
var main
var fails := 0
const DT := 1.0 / 30
const HUNT := 60.0   # seconds of hunting per spot (in the open it kills within ~10 s)

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func sim(s: float) -> void:
	var t := 0.0
	while t < s: main.update(DT); main.input.pressed.clear(); t += DT

func newRun() -> void:
	main.restartGame(); main.hud.onStart.call(); main.G.phase = "playing"
	main.endPrologue()

## A hungry, angry lion that knows about you hunts for `secs`. place puts the player on the spot
## (called again if needed); returns [seconds until the kill or -1, seconds the lion spent in STALK].
func hunt(place: Callable, lionAt: Dictionary, secs := HUNT) -> Array:
	newRun()
	place.call()
	var L: Lion = main.lion
	L.reset(lionAt); L.knows = true; L.aggression = 0.8; L.hunger = 0.9
	L.forceHunt(main.player)
	var t := 0.0; var stalk := 0.0; var nextHunt := 20.0
	while t < secs:
		main.update(DT); main.input.pressed.clear(); t += DT
		if main.G.phase in ["dying", "dead"]: return [t, stalk]
		if L.state == Lion.ST.STALK: stalk += DT
		if t > nextHunt and L.state in [Lion.ST.WANDER, Lion.ST.SEARCH]: nextHunt = t + 20.0; L.forceHunt(main.player)
	return [-1.0, stalk]

func run(root: Node, _args: Array):
	SaveGame.path = "user://bugs2_test.dat"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	var f := 3

	# ---------------------------------------------------------------- B24 · steady signs on a shared page
	var pageMats := {}
	for pg in Tex._neonPages: pageMats[pg.mat] = true
	var drivers := 0
	for s in main.world.lightSources:
		if s.get("flicker") and pageMats.has(s.get("signMat")): drivers += 1
	check(drivers == 0, "B24 no flickering store light dims a shared neon atlas page (%d do, over %d pages)" % [drivers, pageMats.size()])
	var base := {}
	for m in pageMats: base[m] = Mat.get_color(m)
	main.endPrologue(); main.lion.reset({"f": C.TOP, "x": 90.0, "z": 0.0}); main.lion.dormant = true
	main.player.reset({"f": 1, "x": 120.0, "z": 0.0, "yaw": 0.0})
	var changed := {}
	for i in 600:
		main.update(DT); main.input.pressed.clear()
		for m in pageMats:
			if Mat.get_color(m) != base[m]: changed[m] = true
	check(changed.is_empty(), "B24 atlas pages keep their brightness over 20 s on the ground floor (%d of %d changed)" % [changed.size(), pageMats.size()])

	# ---------------------------------------------------------------- the lion's reach
	var unreachable := 0
	for st in main.world.openStores:
		var nav: NavGrid = main.navs[st.f]
		var rg := 1 if st.f == C.GROUND else 0
		var V: Dictionary = nav._view(rg)
		var cnt := {}
		for w in main.world.floors[st.f].wanderPoints:
			var k := nav.nearestFree(nav.idx(w.x, w.z))
			if k >= 0 and not V.solid[k]:
				var l := nav._label(V, k); cnt[l] = cnt.get(l, 0) + 1
		var ml := -1; var bn := 0
		for l in cnt:
			if cnt[l] > bn: bn = cnt[l]; ml = l
		var ok := false
		for sp in st.spots:
			var k := nav.nearestFree(nav.idx(sp.x, sp.z))
			if k >= 0 and not V.solid[k] and nav._label(V, k) == ml: ok = true
		if not ok: unreachable += 1
	check(unreachable == 0, "every open store is reachable on the lion's nav grid (%d of %d are not)" % [unreachable, main.world.openStores.size()])

	# ---------------------------------------------------------------- control · in the open
	var open := func(): main.player.reset({"f": f, "x": -80.0, "z": 0.0, "yaw": 0.0})
	var r := hunt(open, {"f": f, "x": -60.0, "z": 0.0})
	check(r[0] >= 0, "control: hunted in an open corridor, it catches you (%s)" % (("after %.0f s" % r[0]) if r[0] >= 0 else "not in %.0f s" % HUNT))

	# ---------------------------------------------------------------- B22 · on a tall shelf
	var tall = null
	for c in main.world.floors[f].colliders:
		if c.get("barrier", false) or c.get("off", false) or c.get("walk", false) or c.has("bot") or c.get("door", false): continue
		if c.maxX - c.minX < 0.9 or c.maxZ - c.minZ < 0.9 or c.top < 1.85 or c.top > 2.0: continue
		if absf((c.minZ + c.maxZ) / 2) > 40 or absf((c.minX + c.maxX) / 2) < 30: continue
		tall = c; break
	check(tall != null, "B22 setup: something 1.85-2.0 m high to stand on")
	if tall != null:
		var px: float = (tall.minX + tall.maxX) / 2; var pz: float = (tall.minZ + tall.maxZ) / 2
		var onTop := func():
			main.player.reset({"f": f, "x": px, "z": pz, "yaw": 0.0})
			main.player.lift = tall.top; main.player.pos.y = f * C.H + tall.top
		var q = main.navs[f].randomPointNear(px, pz, 14)
		if q == null: q = {"x": px + 8, "z": 0.0}
		r = hunt(onTop, {"f": f, "x": q.x, "z": q.z})
		check(r[0] >= 0, "B22 standing on a %.2f m high object doesn't save you (%s; lion in STALK %.0f s)" % [tall.top, ("caught after %.0f s" % r[0]) if r[0] >= 0 else "not caught in %.0f s" % HUNT, r[1]])

	# ---------------------------------------------------------------- B23 · on an escalator
	var rp: Dictionary = C.RAMPS.filter(func(x): return x.f == f)[0]
	var onRamp := func():
		var along: float = lerpf(rp.low, rp.high, 0.5)
		var ax: bool = rp.axis == "x"
		main.player.reset({"f": f, "x": along if ax else rp.c, "z": rp.c if ax else along, "yaw": 0.0})
		main.player.ramp = rp; main.player.pos.y = (f + 0.5) * C.H
	for side in [0, 1]:
		onRamp.call()
		var q = main.navs[f + side].randomPointNear(main.player.pos.x, main.player.pos.z, 16)
		if q == null: q = {"x": main.player.pos.x + 10, "z": 0.0}
		r = hunt(onRamp, {"f": f + side, "x": q.x, "z": q.z})
		check(r[0] >= 0, "B23 standing half-way up an escalator doesn't save you, lion starts %s (%s)" % ["above" if side else "below", ("caught after %.0f s" % r[0]) if r[0] >= 0 else "not caught in %.0f s" % HUNT])

	# ---------------------------------------------------------------- B28 · old sounds after a restart
	newRun()
	main.lion.dormant = true
	main.audio.init()
	var sp := {"x": main.player.pos.x + 3, "y": main.player.pos.y + 1, "z": main.player.pos.z}
	main.audio.roar(sp, 1.0, true, 0); main.audio.growl(sp, 0.8, 2.0, 0)
	var before: int = main.audio._voices.size()
	main.restartGame(); main.hud.onStart.call()
	var alive := 0
	for v in main.audio._voices:
		if not v.dead: alive += 1
	check(before > 0 and alive == 0, "B28 a restart drops the old run's sounds (%d playing before, %d resume on Start)" % [before, alive])

	# ---------------------------------------------------------------- B30 · a save made in the elevator
	main.G.phase = "playing"; main.endPrologue(); main.lion.reset({"f": 7, "x": 150.0, "z": 0.0}); main.lion.dormant = true
	main.G.power = true; main.G.elevatorOn = true
	main.player.reset({"f": 3, "x": C.ELEV.call.x, "z": C.ELEV.call.z, "yaw": 0.0})
	main.elevCall(3); sim(12.0); main.elevCall(3); sim(2.0)
	var car: Dictionary = C.ELEV.car
	main.player.reset({"f": 3, "x": (car.minX + car.maxX) / 2, "z": (car.minZ + car.maxZ) / 2, "yaw": 0.0})
	sim(0.2)
	check(main.playerInCar() and main.elev.state == "open", "B30 setup: standing in the open car (state %s)" % main.elev.state)
	main.G.phase = "paused"
	var msg: String = main.saveGame()
	if not msg.begins_with("Saved"): check(true, "B30 no saving inside the elevator (%s)" % msg)
	else:
		main.loadGame(); main.lion.dormant = true
		main.player.yaw = PI if C.ELEV.door.z > car.maxZ else 0.0   # face the doors
		main.input.keys["KeyW"] = true; sim(4.0); main.input.keys.erase("KeyW")
		var out: bool = not main.playerInCar()
		if not out:   # or the current floor's button opens the doors
			main.input.press("Digit%d" % (main.elev.floor + 1)); main.update(DT); main.input.pressed.clear()
			out = main.elev.state in ["opening", "open"]
		check(out, "B30 after loading a save made in the elevator you can get out on that floor (doors %.2f, state %s)" % [main.elev.door, main.elev.state])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.path))

	print("BUGS2 TEST %s" % ("OK" if fails == 0 else "%d FAILURES" % fails))
	return 1 if fails else 0
