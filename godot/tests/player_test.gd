extends RefCounted
## Player port vs the JS logic: the same scripted scenarios run through src/player.js in node
## (three.js stubbed) gave REF below (with 7 m floors; y is checked as f * C.H + lift, so the
## reference holds for any floor height). Also checks GameInput key naming and LightPool selection.
const REF := {
	"S1wall": {"x": 300, "z": 297.35, "f": 2, "lift": 0, "eyeH": 1.74, "stamina": 1, "speed": 0, "ramp": false, "air": false, "steps": "walk"},
	"S2stairs": {"x": 400, "z": 287.4583, "f": 2, "lift": 0, "eyeH": 1.5947, "stamina": 1, "speed": 4.3, "ramp": false, "air": false, "steps": "walk,walk,walk,walk,walk,landHard"},
	"S3mantle": {"x": 500, "z": 295.9207, "f": 2, "lift": 0.8911, "eyeH": 1.7382, "stamina": 1, "speed": 4.2687, "ramp": false, "air": true, "steps": "climb,walk"},
	"S4ramp": {"x": 23.1417, "z": -24, "f": 3, "lift": 0, "eyeH": 1.74, "stamina": 1, "speed": 4.3, "ramp": false, "air": false, "steps": "walk,walk,walk,walk,walk,walk,walk,walk,walk,walk"},
	"S5sprint": {"x": 593.6217, "z": 279.3807, "f": 2, "lift": 0, "eyeH": 1.74, "stamina": 0.794, "speed": 7.4, "ramp": false, "air": false, "steps": "sprint,sprint,sprint,sprint,sprint,sprint,sprint,sprint"},
	"S6jump": {"x": 700, "z": 300, "f": 2, "lift": 0.9394, "eyeH": 1.74, "stamina": 0.95, "speed": 0, "ramp": false, "air": true, "steps": "jump"},
	"S7tooHigh": {"x": 800, "z": 298.35, "f": 2, "lift": 0, "eyeH": 1.6949, "stamina": 1, "speed": 0, "ramp": false, "air": false, "steps": "jump,landHard"},
}
var fails := 0

func check(name: String, got: Dictionary) -> void:
	var ref: Dictionary = REF[name]
	var bad := []
	for k in ref:
		var a = ref[k]
		var b = got[k]
		if a is float or a is int:
			if absf(float(a) - float(b)) > 5e-3: bad.append("%s %s!=%s" % [k, b, a])
		elif a != b: bad.append("%s %s!=%s" % [k, b, a])
	var wantY: float = got.f * C.H + got.lift
	if absf(got.y - wantY) > 5e-3: bad.append("y %s!=%s" % [got.y, wantY])
	if bad.is_empty(): print("OK   ", name, " ", got)
	else:
		fails += 1; print("FAIL ", name, " ", bad, " ", got)

func scen(name: String, spawn: Dictionary, cols: Array, plan: Callable, secs: float, useSet: bool) -> void:
	var p := Player.new(spawn)
	var I := GameInput.new()
	var fc := []
	for k in 10: fc.append(ColliderSet.new([]) if useSet else [])
	fc[spawn.f] = ColliderSet.new(cols) if useSet else cols
	var steps := []
	var dt := 1.0 / 60
	var N := int(round(secs / dt))
	for i in N:
		plan.call(I, i)
		p.update(dt, I, fc, 0.002, func(k, _s): steps.append(k))
		I.pressed.clear()
	var r := func(v): return snappedf(v, 0.0001)
	check(name, {"x": r.call(p.pos.x), "y": r.call(p.pos.y), "z": r.call(p.pos.z), "f": p.floor, "lift": r.call(p.lift),
		"eyeH": r.call(p.eyeH), "stamina": r.call(p.stamina), "speed": r.call(p.speed), "ramp": p.ramp != null,
		"air": p.air, "steps": ",".join(steps)})
	I.free(); p.body.free()

func hold(ks: Array) -> Callable:
	return func(I, _i): for k in ks: I.keys[k] = true

func run(_root: Node, _args: Array):
	for useSet in [false, true]:
		print("--- colliders as ", "ColliderSet" if useSet else "Array")
		scen("S1wall", {"f": 2, "x": 300.0, "z": 300.0, "yaw": 0.0}, [{"minX": 295.0, "maxX": 305.0, "minZ": 296.0, "maxZ": 297.0, "top": 3.0, "opaque": true}], hold(["KeyW"]), 2, useSet)
		var st := []
		for i in 6: st.append({"minX": 395.0, "maxX": 405.0, "minZ": 290.0, "maxZ": 299 - 0.5 * i, "top": 0.3 * (i + 1), "opaque": true, "walk": true})
		scen("S2stairs", {"f": 2, "x": 400.0, "z": 300.0, "yaw": 0.0}, st, hold(["KeyW"]), 3, useSet)
		scen("S3mantle", {"f": 2, "x": 500.0, "z": 300.0, "yaw": 0.0}, [{"minX": 495.0, "maxX": 505.0, "minZ": 296.5, "maxZ": 298.0, "top": 1.0, "opaque": "low"}],
			func(I, i): I.keys["KeyW"] = true; if i == 30: I.pressed["Space"] = true, 1.5, useSet)
		scen("S4ramp", {"f": 2, "x": 2.0, "z": -24.0, "yaw": -PI / 2}, [], hold(["KeyW"]), 5, useSet)
		scen("S5sprint", {"f": 2, "x": 600.0, "z": 300.0, "yaw": 0.3}, [], hold(["KeyW", "ShiftLeft"]), 3, useSet)
		scen("S6jump", {"f": 2, "x": 700.0, "z": 300.0, "yaw": 0.0}, [], func(I, i): if i == 5: I.pressed["Space"] = true, 0.4, useSet)
		scen("S7tooHigh", {"f": 2, "x": 800.0, "z": 300.0, "yaw": 0.0}, [{"minX": 795.0, "maxX": 805.0, "minZ": 296.5, "maxZ": 298.0, "top": 2.5, "opaque": true}],
			func(I, i): I.keys["KeyW"] = true; if i == 30: I.pressed["Space"] = true, 1.5, useSet)
	# scripted move (elevator ride): ends on the end floor
	var p := Player.new({"f": 1, "x": 0.0, "z": 0.0, "yaw": 0.0})
	var done := [false]
	p.startScript([{"x": 0.0, "y": C.H, "z": 0.0}, {"x": 0.0, "y": 3 * C.H, "z": 0.0}], 2.0, 3, {"onDone": func(): done[0] = true})
	var I := GameInput.new()
	for i in 130: p.update(1.0 / 60, I, [[], [], [], []], 0.002, func(_k, _s): pass)
	print("script: floor ", p.floor, " y ", p.pos.y, " done ", done[0])
	if p.floor != 3 or p.pos.y != 3 * C.H or not done[0] or p.scripted != null: fails += 1; print("FAIL script")
	# GameInput key names
	var e := InputEventKey.new(); e.physical_keycode = KEY_W
	var e2 := InputEventKey.new(); e2.physical_keycode = KEY_SHIFT; e2.location = KEY_LOCATION_RIGHT
	var e3 := InputEventKey.new(); e3.physical_keycode = KEY_QUOTELEFT
	var e4 := InputEventKey.new(); e4.physical_keycode = KEY_1
	var names := [GameInput.codeOf(e), GameInput.codeOf(e2), GameInput.codeOf(e3), GameInput.codeOf(e4)]
	print("codes ", names)
	if names != ["KeyW", "ShiftRight", "Backquote", "Digit1"]: fails += 1; print("FAIL codes")
	I.free(); p.body.free()
	# LightPool: nearest sources on the floor become lights; isLitAt
	var holder := Node3D.new(); _root.add_child(holder)
	var srcs := []
	for i in 6000: srcs.append({"f": i % 8, "x": randf_range(-200, 200), "y": (i % 8) * C.H + 3.4, "z": randf_range(-200, 200), "color": Color(1, 0.9, 0.8), "intensity": 9.0, "distance": 16.0, "on": true, "flicker": ["dying", "strobe", true, false, false][i % 5]})
	srcs.append({"f": 2, "x": 0.0, "y": 2 * C.H + 3.4, "z": 0.0, "color": Color(1, 1, 1), "intensity": 13.0, "distance": 20.0, "on": true})
	var pool := LightPool.new(holder, srcs, 32)
	var t0 := Time.get_ticks_usec()
	for i in 60: pool.update(1.0 / 60, 0.0, 15.5, 0.0, 2, [false, false, false, false, false, false, false, false, false])
	var us := (Time.get_ticks_usec() - t0) / 60.0
	print("pool: active ", pool.activeCount(), " avg update ", snappedf(us, 1), " us, litAt(0,0) ", pool.isLitAt(0, 0, 2), " litAt(500,500) ", pool.isLitAt(500, 500, 2))
	if pool.activeCount() < 20 or not pool.isLitAt(0, 0, 2) or pool.isLitAt(500, 500, 2): fails += 1; print("FAIL pool")
	var srcsOnFloor := 0
	for li in pool.lights.size():
		if pool.srcOf[li] >= 0 and srcs[pool.srcOf[li]].f != 2: srcsOnFloor += 1
	if srcsOnFloor: fails += 1; print("FAIL pool floor")
	# CameraRig: modes, third-person pull-in against a wall, top-down floor visibility
	var cam := Camera3D.new(); _root.add_child(cam)
	var floors := []
	for f in 4:
		var g := Node3D.new(); var cg := Node3D.new(); _root.add_child(g); _root.add_child(cg)
		floors.append({"group": g, "ceilGroup": cg, "colliders": []})
	floors[2].colliders = [{"minX": -5.0, "maxX": 5.0, "minZ": 1.0, "maxZ": 2.0, "top": 5.0, "opaque": true}]
	var pl := Player.new({"f": 2, "x": 0.0, "z": 0.0, "yaw": 0.0})
	_root.add_child(pl.body)
	var rig := CameraRig.new(cam, {"floors": floors})
	rig.colliderSets = floors.map(func(fl): return ColliderSet.new(fl.colliders))
	rig.update(pl, 0.016)
	var okFirst := cam.position.is_equal_approx(pl.eye())
	rig.cycle(); rig.update(pl, 0.016)
	var thirdZ := cam.position.z   # wall 1 m behind: the camera is pulled in to ~0.75 m back
	rig.cycle(); rig.update(pl, 0.016)
	var topOk: bool = rig.mode == "top" and cam.fov == 55.0 and absf(cam.position.y - (2 * C.H + 24)) < 1e-3 and floors[2].group.visible and not floors[2].ceilGroup.visible and not floors[3].group.visible and floors[1].ceilGroup.visible
	print("rig: first ", okFirst, " third z ", snappedf(thirdZ, 0.001), " top ", topOk, " body visible ", pl.body.visible)
	if not okFirst or thirdZ > 0.8 or thirdZ < 0.5 or not topOk: fails += 1; print("FAIL rig")
	print("fails: ", fails)
	return 1 if fails else 0
