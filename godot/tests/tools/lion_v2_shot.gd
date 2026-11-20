extends RefCounted
## Windowed: poses of the lion_v2 model, one PNG each: <out dir>/v2_<name>.png
## godot --path . res://tests/runner.tscn -- res://tests/tools/lion_v2_shot.gd <out dir> [name,name]
func run(root, args):
	var out: String = args[0] if args.size() else "/tmp"
	var only: Array = Array(args[1].split(",")) if args.size() > 1 else []
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 40
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.7, 2.6, 0); sun.shadow_enabled = true; root.add_child(sun)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.1, 0.11, 0.14)
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var ground := Geo.mesh_node(Geo.plane(30, 30), Mat.std({"color": 0x555048})); ground.rotation.x = -PI / 2; root.add_child(ground)
	var W := {"floors": [], "links": [], "foodSpots": [], "litFloors": []}
	var lion := Lion.new(root, W, [], null, null, {})
	# name: [state, speed, posture, seconds, face close-up, extras]
	var shots := {
		"calm": [Lion.ST.WANDER, 0.0, 0.0, 2.0, true, {}], "walk": [Lion.ST.WANDER, 1.6, 0.0, 2.3, false, {}],
		"stalk": [Lion.ST.STALK, 1.5, 1.0, 2.6, false, {}], "stalk_face": [Lion.ST.STALK, 1.5, 1.0, 2.6, true, {}],
		"gallop": [Lion.ST.CHARGE, 8.5, 0.0, 1.45, false, {}], "menace_face": [Lion.ST.MENACE, 0.0, 0.6, 2.0, true, {}],
		"charge_face": [Lion.ST.CHARGE, 8.5, 0.0, 1.5, true, {}],
		"roar": [Lion.ST.WANDER, 0.0, 0.0, 1.3, false, {"roar": true}], "roar_face": [Lion.ST.WANDER, 0.0, 0.0, 1.3, true, {"roar": true}],
		"swipe": [Lion.ST.MENACE, 0.0, 0.3, 0.31, false, {"act": "swipe_r", "pre": 1.5}], "lunge": [Lion.ST.CAGED, 0.0, 0.0, 0.38, false, {"act": "lunge", "pre": 1.5}],
		"claw_up": [Lion.ST.MENACE, 0.0, 0.3, 0.31, false, {"act": "claw_r", "pre": 1.5}], "claw_hit": [Lion.ST.MENACE, 0.0, 0.3, 0.42, false, {"act": "claw_r", "pre": 1.5}],
		"claw_rip": [Lion.ST.MENACE, 0.0, 0.3, 0.54, false, {"act": "claw_r", "pre": 1.5}],
		"rake": [Lion.ST.LADDER, 0.0, 0.0, 1.5, false, {"rear": 1.0, "rake": true}],
		"maul": [Lion.ST.KILL, 0.0, 0.0, 1.35, false, {"leap": 4.3, "pre": 0.5}], "kill_claw": [Lion.ST.KILL, 0.0, 0.0, 0.33, false, {"leap": 2.6, "pre": 0.5, "slow": true}],
		"kill": [Lion.ST.KILL, 0.0, 0.0, 0.3, false, {"leap": 4.3, "pre": 0.5}], "kill_victim": [Lion.ST.KILL, 0.0, 0.0, 0.22, false, {"leap": 4.3, "pre": 0.5, "victim": true}],
		"kill_land": [Lion.ST.KILL, 0.0, 0.0, 1.0, false, {"leap": 4.3, "pre": 0.5}],
		"feed": [Lion.ST.FEED, 0.0, 0.85, 2.5, false, {}], "rear": [Lion.ST.LADDER, 0.0, 0.0, 1.5, false, {"rear": 1.0}],
		"blink": [Lion.ST.WANDER, 0.0, 0.0, 2.0, true, {"blink": true}],
		# reactions: the roar from the front and the side of the mouth, a growl, the startle, your light in its eyes
		"roar_front": [Lion.ST.WANDER, 0.0, 0.0, 1.3, true, {"roar": true, "cam": Vector3(0.35, 0.45, 1.3)}],
		"roar_mouth": [Lion.ST.WANDER, 0.0, 0.0, 1.3, true, {"roar": true, "cam": Vector3(0.75, -0.05, 0.75), "fov": 28}],
		"growl_face": [Lion.ST.WANDER, 0.0, 0.0, 0.6, true, {"growl": true, "pre": 1.5}],
		"startle_face": [Lion.ST.ALERT, 0.0, 0.0, 0.15, true, {"pre": 1.5}],
		"light_face": [Lion.ST.WANDER, 0.0, 0.0, 2.0, true, {"shine": 1.0}],
		"listen_face": [Lion.ST.INVESTIGATE, 0.0, 0.0, 2.0, true, {}],
		"flee_face": [Lion.ST.FLEE, 0.0, 0.0, 2.0, true, {}],
	}
	for name in shots:
		if only.size() and not (name in only): continue
		var s: Array = shots[name]
		var X: Dictionary = s[5]
		lion.pos = Vector3.ZERO; lion.heading = 0.0; lion.floor = 0
		var player := {"pos": Vector3(1.2, 0, 4.5), "floor": 0}
		if X.get("victim", false): player.pos = Vector3(0, 0, 2.2)
		if X.has("leap"): player.pos = Vector3(0, 0, X.leap)
		lion.setState(Lion.ST.WANDER); lion.curSpeed = 0.0; lion.posture = 0.0; lion.act = ""; lion.roarPose = 0.0; lion.jawT = 0.0; lion.rear = 0.0
		lion.blinkT = 99.0
		var pre: float = X.get("pre", 0.0)
		var n := int((s[3] + pre) * 60)
		for i in n:
			if i == int(pre * 60):
				if X.has("leap"): lion.player = player; lion.curSpeed = 0.0 if X.get("slow", false) else 8.0; lion.setState(s[0])
				else: lion.state = s[0]; lion.stateTime = 0.0
				if X.has("act"): lion._play(X.act)
				if X.get("roar", false): lion.roarPose = 2.8; lion.jawT = 2.6
				if X.get("growl", false): lion.jawT = 1.0
			lion.eyeShine = X.get("shine", 0.0)
			if i >= int(pre * 60) and not X.has("leap"): lion.curSpeed = s[1]; lion.posture = s[2]
			elif i < int(pre * 60) and X.has("leap"): lion.curSpeed = 0.0 if X.get("slow", false) else 8.0
			if X.has("rear"): lion.rear = X.rear
			lion.raking = X.get("rake", false)
			if X.get("blink", false) and i == n - 5: lion.blinkT = 0.0
			lion.dist = lion.pos.distance_to(player.pos); lion.player = player
			lion.animateOnly(1.0 / 60, player)
		var hp := lion.headPos()
		if X.get("victim", false): cam.position = player.pos + Vector3(0, 1.55, 0); cam.fov = 75; cam.look_at(hp + Vector3(0, -0.1, 0))
		elif X.has("leap"): cam.fov = 40; cam.position = Vector3(6.5, 1.4, 2.4); cam.look_at(Vector3(0, 1.0, 2.2))
		elif X.has("cam"): cam.fov = X.get("fov", 40); cam.position = hp + X.cam; cam.look_at(hp + Vector3(0, -0.05, 0.22))
		elif s[4]: cam.fov = 40; cam.position = hp + Vector3(0.75, 0.12, 1.25); cam.look_at(hp + Vector3(0, -0.05, 0.22))
		else: cam.fov = 40; cam.position = Vector3(4.6, 1.5, 3.2); cam.look_at(Vector3(0, 0.95, 0.2))
		for i in 3: await root.get_tree().process_frame
		await load("res://tests/shot.gd").save(root, out + "/v2_" + name + ".png")
	return 0
