extends RefCounted
## Windowed: the lion's motion as a contact sheet, one PNG per scenario: <out dir>/motion_<name>.png
## Each sheet is a grid of frames taken at even intervals while a scripted move plays (turns, stops,
## a charge), so the body bend, the lean, the steps on the spot and the tail can be judged.
## godot --path . res://tests/runner.tscn -- res://tests/tools/lion_motion_shot.gd <out dir> [name,name] [--bones]
func run(root, args):
	var out: String = args[0] if args.size() else "/tmp"
	var only: Array = Array(args[1].split(",")) if args.size() > 1 and args[1] != "" and not args[1].begins_with("--") else []
	var cam := Camera3D.new(); root.add_child(cam); cam.fov = 40
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.9, 2.6, 0); sun.shadow_enabled = true; root.add_child(sun)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.1, 0.11, 0.14)
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var ground := Geo.mesh_node(Geo.plane(80, 80), Mat.std({"color": 0x555048})); ground.rotation.x = -PI / 2; root.add_child(ground)
	var W := {"floors": [], "links": [], "foodSpots": [], "litFloors": []}
	var lion := Lion.new(root, W, [], null, null, {})
	if args.has("--bones"):
		var sk: Skeleton3D = lion.gltf.skel
		for bi in sk.get_bone_count(): print(bi, " ", sk.get_bone_name(bi), " <- ", sk.get_bone_name(sk.get_bone_parent(bi)) if sk.get_bone_parent(bi) >= 0 else "-")
	# name: [state, seconds, frames, camera (side|top|front|chase), fn(lion, time) sets speed/heading/posture]
	var shots := {
		# walking, then a 90 degree turn to the left and one to the right
		"walk_turn": [Lion.ST.WANDER, 4.0, 12, "top", func(L, s):
			L.curSpeed = 1.6; L.posture = 0.0
			if s > 1.0 and s < 1.6: L.heading += 3.4 / 60.0 * signf(sin(1.0))
			if s > 2.6 and s < 3.2: L.heading -= 3.4 / 60.0],
		# turning on the spot
		"spin": [Lion.ST.WANDER, 2.0, 12, "top", func(L, s):
			L.curSpeed = 0.0; L.posture = 0.0
			if s > 0.4 and s < 1.4: L.heading += 2.5 / 60.0],
		# stalking, then a stop: it holds the step, then lowers the paw
		"stalk_stop": [Lion.ST.STALK, 4.0, 12, "side", func(L, s):
			L.posture = 1.0; L.curSpeed = 1.5 if s < 1.7 else maxf(0.0, L.curSpeed - 6.0 / 60.0)],
		# a charge with a hard swerve
		"charge_swerve": [Lion.ST.CHARGE, 2.0, 12, "top", func(L, s):
			L.curSpeed = 8.5; L.posture = 0.0
			if s > 0.7 and s < 1.1: L.heading += 6.0 / 60.0],
		# the tail: calm, then agitated (menace on the spot)
		"tail_calm": [Lion.ST.WANDER, 3.0, 12, "side", func(L, s): L.curSpeed = 0.0; L.posture = 0.0],
		"tail_menace": [Lion.ST.MENACE, 3.0, 12, "back", func(L, s): L.curSpeed = 0.0; L.posture = 0.6],
		"tail_stalk": [Lion.ST.STALK, 3.0, 12, "side", func(L, s): L.curSpeed = 1.5; L.posture = 1.0],
		"tail_gallop": [Lion.ST.CHARGE, 1.5, 12, "side", func(L, s): L.curSpeed = 8.5; L.posture = 0.0],
	}
	var vp: Viewport = root.get_viewport()
	for name in shots:
		if only.size() and not (name in only): continue
		var s: Array = shots[name]
		var fn: Callable = s[4]
		lion.pos = Vector3.ZERO; lion.heading = 0.0; lion.floor = 0
		lion.setState(Lion.ST.WANDER); lion.curSpeed = 0.0; lion.posture = 0.0; lion.act = ""; lion.roarPose = 0.0; lion.jawT = 0.0; lion.rear = 0.0
		lion.state = s[0]; lion.stateTime = 0.0
		lion.men = {"t": 0.0, "startle": 0.0}
		var player := {"pos": Vector3(0, 0, 30), "floor": 0}
		var n := int(s[1] * 60)
		var frames: int = s[2]
		var every := maxi(1, n / frames)
		var imgs := []
		for i in n:
			var tm := i / 60.0
			fn.call(lion, tm)
			var fwd := Vector3(sin(lion.heading), 0, cos(lion.heading))
			lion.pos += fwd * lion.curSpeed / 60.0
			player.pos = lion.pos + fwd * 12.0
			lion.dist = 12.0; lion.player = player
			lion.animateOnly(1.0 / 60, player)
			if i % every == every - 1 and imgs.size() < frames:
				var c := lion.pos + Vector3(0, 0.9, 0)
				match s[3]:
					"top": cam.fov = 40; cam.position = c + Vector3(0.01, 7.5, 0); cam.look_at(c)
					"side": cam.fov = 40; cam.position = c + Vector3(5.2, 0.4, 0.2); cam.look_at(c)
					"back": cam.fov = 40; cam.position = c + Vector3(1.8, 0.8, -4.6); cam.look_at(c + Vector3(0, 0, -0.6))
					_: cam.fov = 40; cam.position = c + Vector3(1.0, 0.6, 5.0); cam.look_at(c)
				for k in 2: await root.get_tree().process_frame
				var im: Image = vp.get_texture().get_image()
				im.resize(im.get_width() / 4, im.get_height() / 4)
				imgs.append(im)
		# grid, 4 across
		var w: int = imgs[0].get_width()
		var h: int = imgs[0].get_height()
		var cols := 4
		var rows := ceili(imgs.size() / float(cols))
		var sheet := Image.create(w * cols, h * rows, false, imgs[0].get_format())
		for k in imgs.size(): sheet.blit_rect(imgs[k], Rect2i(0, 0, w, h), Vector2i((k % cols) * w, (k / cols) * h))
		sheet.save_png(out + "/motion_" + name + ".png")
		print("wrote ", out + "/motion_" + name + ".png")
	return 0
