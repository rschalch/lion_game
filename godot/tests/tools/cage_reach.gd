extends RefCounted
## Headless: you stand at the south bars; for each of the lion's moves at them (Lion._cageFury) it
## prints how far its bones get past the bar line, worst bone first (> 0: through the bars).
## godot --headless --audio-driver Dummy --path godot res://tests/runner.tscn -- res://tests/tools/cage_reach.gd
func run(root: Node, _args: Array):
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.G.phase = "playing"
	var c: Dictionary = main.world.cage
	var P = main.player
	P.reset({"f": c.f, "x": c.x + 3.0, "z": c.z - (c.bz + 0.45), "yaw": PI}); P.lift = 0.5; P.pos.y += 0.5
	var L = main.lion
	var sk: Skeleton3D = L.gltf.skel
	var barZ: float = c.z - c.bz
	for move in ["slam", "rear", "claw", "swipe"]:
		# it walks over to you at the bars first
		for i in 30 * 12:
			L.update(1.0 / 30, P, main.computeEnv())
			if L.fury == "" and L.furyN > 0 and L.roarPose <= 0: break
		L._furyStop(); L.furyGap = 99.0; L.rear = 0.0; L.slamPush = 0.0
		for i in 30: L.update(1.0 / 30, P, main.computeEnv())
		L.furyN = 1; L.fury = move; L.furyT = 0.0; L.furyHits = 0; L.furySwipes = 2
		if move == "slam": L._play("lunge")
		if move == "swipe": L._play("swipe_l")
		if move == "claw": L._play("claw_l")
		var worst := -INF
		var worstBone := ""
		var worstT := 0.0
		var nose := -INF
		var paw := -INF
		var hold := Vector2(-INF, -INF)   # rear, up against the bars (0.5..1.6 s): nose, forepaws
		for i in 30 * 3:
			if L.fury == "": break
			L.update(1.0 / 30, P, main.computeEnv())
			for b in sk.get_bone_count():
				var g: Vector3 = sk.global_transform * sk.get_bone_global_pose(b).origin
				var past := barZ - g.z
				if past > worst: worst = past; worstBone = sk.get_bone_name(b); worstT = L.furyT
				if sk.get_bone_name(b) == "FX_Nose": nose = maxf(nose, past)
				if sk.get_bone_name(b).ends_with("Finger0"): paw = maxf(paw, past)
				if move == "rear" and L.furyT > 0.5 and L.furyT < 1.6:
					if sk.get_bone_name(b) == "FX_Nose": hold.x = maxf(hold.x, past)
					if sk.get_bone_name(b).ends_with("Finger0"): hold.y = maxf(hold.y, past)
		print("%-5s  lion z %.2f  nose %+.2f m, forepaws %+.2f m, furthest %+.2f m (%s at %.2f s)" % [move, L.pos.z, nose, paw, worst, worstBone, worstT])
		if move == "rear": print("       up against the bars: nose %+.2f m, forepaws %+.2f m" % [hold.x, hold.y])
		L.furyGap = 0.0
	return 0
