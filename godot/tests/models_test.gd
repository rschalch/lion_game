extends RefCounted
## Headless checks for the models: the escalators (you walk through under the upper part, the low
## part is boxed in, you board at the ends only, the lion can path underneath), the rigged player
## body (clips, crouch on planted feet), the mannequins and the helicopter.
##   make test-models
var main
var fails := 0
const DT := 1.0 / 60

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Walk the player from a towards b (same floor) for up to secs; returns {reached, ramp (ever on one), maxY}.
func walk(f: int, a: Vector2, b: Vector2, secs: float) -> Dictionary:
	var p: Player = main.player
	var d := (b - a).normalized()
	p.reset({"f": f, "x": a.x, "z": a.y, "yaw": atan2(-d.x, -d.y)})
	var I := GameInput.new()
	I.keys["KeyW"] = true
	var ramp := false
	var maxY := p.pos.y
	var t := 0.0
	var reached := false
	while t < secs:
		p.update(DT, I, main.floorColliders, 0.0, func(_k, _s): pass)
		I.pressed.clear(); t += DT
		if p.ramp != null: ramp = true
		maxY = maxf(maxY, p.pos.y)
		if Vector2(p.pos.x, p.pos.z).distance_to(b) < 0.5: reached = true; break
	I.free()
	return {"reached": reached, "ramp": ramp, "maxY": maxY, "floor": p.floor, "y": p.pos.y}

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.lion.dormant = true

	# ---------------------------------------------------------------- escalators
	var under := WP.escUnder()
	check(under < C.RUN * 0.6, "escalators: headroom from %.1f m of the %.0f m run" % [under, C.RUN])
	check(WP.escUnder(WP.ESC_LION_CLEAR) < C.RUN * 0.7, "escalators: room for the lion from %.1f m" % WP.escUnder(WP.ESC_LION_CLEAR))
	var n := 0; var through := 0; var boxed := 0; var up := 0; var down := 0; var lionUnder := 0
	for r in C.RAMPS:
		n += 1
		var ax: bool = r.axis == "x"
		var dir := signf(r.high - r.low)
		var P := func(along: float, across: float) -> Vector2: return Vector2(r.low + along * dir, r.c + across) if ax else Vector2(r.c + across, r.low + along * dir)
		var y0: float = r.f * C.H
		# across, under the upper part: through, never on the steps, never off the floor
		var w := walk(r.f, P.call(under + 2.2, -3.0), P.call(under + 2.2, 3.0), 4.0)
		if w.reached and not w.ramp and absf(w.maxY - y0) < 0.01: through += 1
		else: print("     no way under ramp ", r, " ", w)
		# across, under the low part: boxed in
		w = walk(r.f, P.call(under * 0.5, -3.0), P.call(under * 0.5, 3.0), 4.0)
		if not w.reached and not w.ramp: boxed += 1
		else: print("     low part open at ramp ", r, " ", w)
		# up from the low end, and back down
		w = walk(r.f, P.call(-2.0, 0.0), P.call(C.RUN + 2.0, 0.0), 8.0)
		if w.reached and w.floor == r.f + 1 and absf(w.y - (r.f + 1) * C.H) < 0.4: up += 1   # a landing may be a raised floor
		else: print("     can't ride up ramp ", r, " ", w)
		w = walk(r.f + 1, P.call(C.RUN + 2.0, 0.0), P.call(-2.0, 0.0), 8.0)
		if w.reached and w.floor == r.f and absf(w.y - y0) < 0.4: down += 1
		else: print("     can't ride down ramp ", r, " ", w)
		# the lion: a short path from one side to the other under the upper part
		var lu := WP.escUnder(WP.ESC_LION_CLEAR) + Nav.LION_R + 1.0
		var a: Vector2 = P.call(lu, -3.0)
		var b: Vector2 = P.call(lu, 3.0)
		var path = main.navs[r.f].findPath(a.x, a.y, b.x, b.y)
		var len := 0.0
		if path != null and path.size() > 0:
			var prev := a
			for q in path:
				var v := Vector2(q.x, q.z); len += prev.distance_to(v); prev = v
		if path != null and path.size() > 0 and len < 9.0: lionUnder += 1
		elif n <= 3: print("     lion path under ramp ", r, ": ", len)
	check(through == n, "escalators: you walk through under the upper part (%d of %d)" % [through, n])
	check(boxed == n, "escalators: the low part is boxed in (%d of %d)" % [boxed, n])
	check(up == n, "escalators: you ride up from the low end (%d of %d)" % [up, n])
	check(down == n, "escalators: you ride down from the top (%d of %d)" % [down, n])
	check(lionUnder == n, "escalators: the lion paths underneath (%d of %d)" % [lionUnder, n])
	var routed := 0
	for f in range(0, C.FLOORS - 1):
		if Nav.planRoute(main.world.links, {"f": f, "x": 60.0, "z": 0.0}, {"f": f + 1, "x": -60.0, "z": 0.0}, main.lion.canUse) != null: routed += 1
	check(routed == C.FLOORS - 1, "escalators: the lion still has a route between every pair of floors (%d of %d)" % [routed, C.FLOORS - 1])

	# ---------------------------------------------------------------- player body
	var p: Player = main.player
	var body := p.body as PlayerBody
	check(body != null and body.sk != null and body.ap != null, "player: rigged body with a skeleton and clips")
	if body != null and body.sk != null:
		for c in ["Idle", "Walk", "Run", "Run_Back", "Run_Left", "Run_Right"]: check(body.clips.has(c), "player: clip " + c)
		p.reset({"f": 1, "x": 30.0, "z": 0.0, "yaw": 0.0}); body.visible = true
		var head: int = body.bones["Head"]
		var foot: int = body.bones["Foot.L"]
		var m := 1.0 / body.unit
		p.eyeH = Player.P.eye; p.syncBody(0.0)
		var h0: float = (body.sk.get_bone_global_pose(head).origin.dot(body.upS)) * m
		var f0: Vector3 = body.sk.get_bone_global_pose(foot).origin * m
		check(h0 > 1.4 and h0 < 1.8, "player: head bone at %.2f m standing" % h0)
		p.eyeH = Player.P.eyeCrouch; p.syncBody(0.0)
		var h1: float = (body.sk.get_bone_global_pose(head).origin.dot(body.upS)) * m
		var f1: Vector3 = body.sk.get_bone_global_pose(foot).origin * m
		check(h0 - h1 > 0.4, "player: crouching lowers the head by %.2f m" % (h0 - h1))
		check(f0.distance_to(f1) < 0.02, "player: the feet stay planted in a crouch (moved %.3f m)" % f0.distance_to(f1))
		for s in body.legLen:
			var up2: int = body.bones["UpperLeg." + s]
			var lo2: int = body.bones["LowerLeg." + s]
			var thigh: float = body.sk.get_bone_global_pose(up2).origin.distance_to(body.sk.get_bone_global_pose(lo2).origin)
			check(absf(thigh - body.legLen[s][0]) < body.legLen[s][0] * 0.02, "player: %s thigh keeps its length in a crouch" % s)
		p.eyeH = Player.P.eye
		p.speed = 4.3; p.vel = Vector2(0, -4.3); p.syncBody(0.1); check(body.clip == "Run", "player: running forward plays Run (%s)" % body.clip)
		p.speed = 1.5; p.vel = Vector2(0, -1.5); p.syncBody(0.1); check(body.clip == "Walk", "player: walking plays Walk (%s)" % body.clip)
		p.speed = 0.0; p.vel = Vector2.ZERO; p.syncBody(0.1); check(body.clip == "Idle", "player: standing plays Idle (%s)" % body.clip)
		body.visible = false

	# ---------------------------------------------------------------- mannequins, helicopter
	check(WP.mannequinSpots.size() > 100, "mannequins: %d placed" % WP.mannequinSpots.size())
	for name in WP.MANNEQUINS:
		var sz := Models.size(name)
		check(sz.y > 1.7 and sz.y < 1.95 and Models.model(name).parts.size() >= 3, "mannequins: %s is %.2f m tall, %d materials" % [name, sz.y, Models.model(name).parts.size()])
	check(absf(Models.size("mannequins/dressform").y - 1.6) < 0.02, "mannequins: the dress form is 1.6 m")
	var inRamp := 0
	for s in WP.mannequinSpots:
		if not WP.clearOfRamps(s.f, s, 0.3): inRamp += 1
	check(inRamp == 0, "mannequins: none stands in an escalator (%d do)" % inRamp)
	check(main.heli.rotor != null and main.heli.rotor.name == "Rotor", "helicopter: model with a rotor that turns")
	check(main.heli.g.find_children("*", "MeshInstance3D", true, false).size() >= 2, "helicopter: body and rotor meshes")
	print("MODELS TEST %s" % ("OK" if fails == 0 else "FAILS: %d" % fails))
	return 1 if fails else 0
