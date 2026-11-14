extends RefCounted
## Windowed visual test for Gfx / LightPool / TorchBeam / Quality.
##   -- res://tests/gfx_visual_test.gd calib            prints calibration numbers (units, ACES)
##   -- res://tests/gfx_visual_test.gd scene <png> [fps]  a dim corridor; screenshot; fps per level
var root: Node

func frames(n: int) -> void:
	for i in n: await root.get_tree().process_frame

func px(at: Vector2 = Vector2(0.5, 0.5)) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	return img.get_pixel(int(img.get_width() * at.x), int(img.get_height() * at.y))

static func srgb8(v: float) -> int: return int(round(clampf(Color(v, v, v).linear_to_srgb().r, 0, 1) * 255))
static func threeAces(x: float, exposure: float) -> float:
	var v := x * exposure / 0.6
	return clampf((v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081), 0, 1)

func run(root_: Node, args: Array):
	root = root_
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if args.size() and args[0] == "calib": return await calib()
	return await scene(args[1] if args.size() > 1 else "/tmp/gfx.png", args.size() > 2 and args[2] == "fps")

func calib():
	var gfx := Gfx.new(); root.add_child(gfx)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	gfx.setup(root, cam)
	Gfx.setIntensity(gfx.moonShaft, 0.0); Gfx.setIntensity(gfx.flashlight, 0.0)
	gfx.gradeMat.set_shader_parameter("amount", 0.0); gfx.gradeMat.set_shader_parameter("aberration", 0.0)
	var e := gfx.env
	e.glow_enabled = false; e.fog_enabled = false; e.ssao_enabled = false
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR; e.tonemap_exposure = 1.0
	cam.position = Vector3(0, 0, 2); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 1.0
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.8, 0.8, 0.8).linear_to_srgb(); mat.roughness = 1.0; mat.metallic_specular = 0.0
	var q := MeshInstance3D.new(); q.mesh = QuadMesh.new(); q.mesh.size = Vector2(4, 4); q.material_override = mat; root.add_child(q)
	# 1) directional, three intensity 1, facing the quad
	gfx.hemi = 0.0
	await frames(4); var c0 := await px()
	print("BASE got ", int(round(c0.r8)))
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	await frames(4); c0 = await px()
	print("BASE no-reflection got ", int(round(c0.r8)))
	e.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	await frames(4); c0 = await px()
	print("BASE no-ambient got ", int(round(c0.r8)))
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var d := Gfx.directional(0xffffff, 1.0); root.add_child(d); Gfx.aim(d, Vector3(0, 0, 5), Vector3.ZERO)
	await frames(4); var c := await px()
	print("DIR  got ", int(round(c.r8)), " expect ", srgb8(0.8 / PI))
	Gfx.setIntensity(d, 0.0)
	# 2) point light, three intensity 10 at 2 m, decay 2, no cutoff
	var o := Gfx.point(0xffffff, 10.0, 0.0, 2.0); o.position = Vector3(0, 0, 2); root.add_child(o)
	await frames(4); c = await px()
	print("OMNI got ", int(round(c.r8)), " expect ", srgb8(0.8 / PI * 10 / 4))
	# point with cutoff 3 m and decay 1.6 (the pool's), at 2 m
	o.omni_range = 3.0; o.omni_attenuation = 1.6
	var win := pow(clampf(1 - pow(2.0 / 3.0, 4), 0, 1), 2)
	await frames(4); c = await px()
	print("POOL got ", int(round(c.r8)), " expect ", srgb8(0.8 / PI * 10 * pow(2, -1.6) * win))
	Gfx.setIntensity(o, 0.0)
	# 3) spot, three (I 10, angle 0.48, penumbra 0, decay 2), on axis at 2 m
	var s := Gfx.spot(0xffffff, 10.0, 0.0, 0.48, 0.0, 2.0); root.add_child(s); Gfx.aim(s, Vector3(0, 0, 2), Vector3.ZERO)
	await frames(4); c = await px()
	print("SPOT got ", int(round(c.r8)), " expect ", srgb8(0.8 / PI * 10 / 4))
	for a in [1.0, 0.5, 0.1]:
		s.spot_angle_attenuation = a
		await frames(4); c = await px()
		print("SPOT angle_att ", a, " got ", int(round(c.r8)))
	s.spot_angle = 80.0
	await frames(4); c = await px()
	print("SPOT angle 80 got ", int(round(c.r8)))
	Gfx.setIntensity(s, 0.0)
	# 3b) spot penumbra profile vs three (angle 0.48, penumbra 0.55, decay 0), across the quad
	Gfx.setIntensity(s, 1.0); s.spot_angle = rad_to_deg(0.48); s.spot_attenuation = 0.0; s.spot_angle_attenuation = Gfx.spotAttenuation(0.48, 0.55)
	cam.size = 2.4
	await frames(6)
	await RenderingServer.frame_post_draw
	var im := root.get_viewport().get_texture().get_image()
	var got := []
	var exp := []
	for k in 12:
		var x := k * 0.1
		var pxl := int(im.get_width() / 2.0 + x / (1.2 * im.get_width() / im.get_height()) * im.get_width() / 2.0)
		got.append(snappedf(Color(im.get_pixel(pxl, im.get_height() / 2).r, 0, 0).srgb_to_linear().r / (0.8 / PI), 0.01))
		var th := atan(x / 2.0)
		exp.append(snappedf(smoothstep(cos(0.48), cos(0.48 * 0.45), cos(th)) * cos(th) * pow(cos(th), 2) / pow(cos(th), 2), 0.01))
	print("SPOT profile got ", got, "\n             three ", exp)
	Gfx.setIntensity(s, 0.0); cam.size = 1.0
	# 4) hemisphere 1.0: quad facing up, sideways, down
	var sk := Mat.col(Gfx.HEMI_SKY).srgb_to_linear()
	var gr := Mat.col(Gfx.HEMI_GROUND).srgb_to_linear()
	gfx.hemi = 1.0
	for cfg in [["up", Vector3(-PI / 2, 0, 0), 1.0], ["side", Vector3(0, 0, 0), 0.5], ["down", Vector3(PI / 2, 0, 0), 0.0]]:
		q.rotation = cfg[1]
		var n: Vector3 = q.transform.basis.z
		cam.position = n * 2; cam.look_at(Vector3.ZERO, Vector3.FORWARD if absf(n.y) > 0.5 else Vector3.UP)
		await frames(6); c = await px()
		var w: float = cfg[2]
		var hc := gr.lerp(sk, w)
		print("HEMI ", cfg[0], " got ", [c.r8, c.g8, c.b8], " expect ", [srgb8(0.8 / PI * hc.r), srgb8(0.8 / PI * hc.g), srgb8(0.8 / PI * hc.b)], " (+ probe reflection)")
	# 5) ACES at exposure 1.3 on unshaded emissive values
	gfx.hemi = 0.0
	e.tonemap_mode = Environment.TONE_MAPPER_ACES; gfx.exposure = Gfx.EXPOSURE
	var um := StandardMaterial3D.new(); um.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; q.material_override = um
	var out := []
	for v in [0.02, 0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 4.0, 8.0]:
		um.albedo_color = Color(v, v, v)   # unshaded albedo is linear here past 1; set via linear
		um.albedo_color = Color(v, v, v).linear_to_srgb() if v <= 1.0 else Color(v, v, v)
		await frames(3); c = await px()
		out.append("%s: %d/%d" % [v, c.r8, srgb8(threeAces(v, 1.3))])
	print("ACES got/expect ", out)
	return 0

func scene(out: String, fps: bool):
	var gfx := Gfx.new(); root.add_child(gfx)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	gfx.setup(root, cam)
	Gfx.setIntensity(gfx.moonShaft, 0.0)   # it shines down the atrium at the origin, through floors
	var w := Node3D.new(); root.add_child(w)
	var B := FloorBuilder.new(2, w)
	# a tiled, fairly shiny floor (noise texture standing in for Tex.floorTexture)
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var g := 0.55 + randf() * 0.08 - (0.25 if (x % 32 < 2 or y % 32 < 2) else 0.0)
			img.set_pixel(x, y, Color(g * 0.95, g * 0.93, g * 0.9))
	img.generate_mipmaps()
	var ftex := ImageTexture.create_from_image(img)
	var floorM := Mat.std({"color": 0x9a948c, "roughness": 0.35, "map": ftex, "repeat": Vector2(1, 1)})
	var wallM := Mat.std({"color": 0x8c8780, "roughness": 0.9})
	var shelfM := Mat.std({"color": 0x5a4a3a, "roughness": 0.7})
	var metalM := Mat.std({"color": 0x9aa0a8, "roughness": 0.3, "metalness": 0.8})
	var ceilM := Mat.std({"color": 0x3a3a3e, "roughness": 0.95})
	B.floorPlane({"minX": -6, "maxX": 6, "minZ": -60, "maxZ": 4}, floorM)
	B.box(-6.2, 3, -28, 0.4, 6, 64, wallM); B.box(6.2, 3, -28, 0.4, 6, 64, wallM)
	B.box(0, 6.1, -28, 12.4, 0.2, 64, ceilM, {"ceil": true})
	B.box(0, 3, -60.2, 12.4, 6, 0.4, wallM)
	for i in 8:
		var z := -6.0 - i * 7
		B.box(-4.6, 1.0, z, 1.4, 2.0, 3.0, shelfM)
		B.box(4.4, 0.55, z - 2, 1.6, 1.1, 2.4, metalM)
		B.box(-2.0 if i % 2 else 2.2, 0.45, z - 3.5, 0.9, 0.9, 0.9, shelfM)
	# neon strip (World.neonMat: colour * 1.6, not tone-mapped)
	var nc := Mat.col(0xff3fa4)
	var neon := Mat.basic({"color": Color(nc.r * 1.6, nc.g * 1.6, nc.b * 1.6), "toneMapped": false})
	B.box(-5.95, 4.6, -20, 0.08, 0.1, 10, neon, {"collide": false})
	var cyan := Mat.col(0x3fe8ff)
	B.box(5.95, 4.2, -38, 0.08, 0.1, 8, Mat.basic({"color": Color(cyan.r * 1.6, cyan.g * 1.6, cyan.b * 1.6), "toneMapped": false}), {"collide": false})
	B.finish()
	Gfx.enhanceMaterials(w)
	# light sources like the world's: ceiling fixtures (some dying), a store light, a lamp pool
	var srcs := []
	for i in 9:
		srcs.append({"f": 2, "x": 0.0, "y": 2 * 7.0 + 5.4, "z": -4.0 - i * 7, "color": Mat.col(0xdfe8ff), "intensity": 9.0, "distance": 12.0, "on": i % 3 != 1, "flicker": "dying" if i == 5 else false})
	srcs.append({"f": 2, "x": -4.5, "y": 14 + 3.4, "z": -22.0, "color": Mat.col(0xff3fa4), "intensity": 7.0, "distance": 11.0, "on": true})
	srcs.append({"f": 2, "x": 4.0, "y": 14 + 3.4, "z": -40.0, "color": Mat.col(0x6f8cff), "intensity": 6.0, "distance": 22.0, "on": true})
	for i in 200: srcs.append({"f": i % 8, "x": randf_range(-300, 300), "y": 3.0, "z": randf_range(-300, 300), "color": Color(1, 1, 1), "intensity": 9.0, "distance": 12.0, "on": true, "flicker": "strobe"})
	var pool := LightPool.new(w, srcs, 32)
	var beam := gfx.beam
	var quality := gfx.quality
	quality.pool = pool
	var input := GameInput.new(); root.add_child(input)
	var player := Player.new({"f": 2, "x": 0.5, "z": 1.0, "yaw": 0.12})
	player.pitch = -0.08
	var rig := CameraRig.new(cam, {"floors": [B, B, B]})
	gfx.setFogDensity(0.017); gfx.hemi = 0.6; gfx.setDanger(0.0)
	var t := 0.0
	var flashDir := Vector3(0, 0, -1)
	var step := func(dt: float):
		t += dt
		pool.update(dt, player.pos.x, player.pos.y + 1.5, player.pos.z, 2, [false, false, false, false, false, false, false, false, false])
		rig.update(player, dt)
		var eye := player.eye()
		flashDir = flashDir.lerp(player.lookDir(), minf(1.0, dt * 14)).normalized()
		var fp := Vector3(eye.x + cos(player.yaw) * 0.18, eye.y - 0.16, eye.z - sin(player.yaw) * 0.18)
		gfx.updateAmbient(dt, 0.6, false, Mat.col(0x02040a), 0.017, player.pos, 2)
		gfx.setFlashlight(fp, flashDir, 1.0)
		beam.update(fp, flashDir, 1.0, cam.position, t, gfx.fogDensity())
	for i in 40:
		step.call(1.0 / 60); await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out)
	gfx.danger = 1.0
	for i in 3:
		step.call(1.0 / 60); await root.get_tree().process_frame
	await load("res://tests/shot.gd").save(root, out.replace(".png", "_danger.png"))
	gfx.danger = 0.0
	if fps:
		var vrid := root.get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vrid, true)
		for lv in 3:
			quality.level = lv; quality.apply()
			for i in 20:
				step.call(1.0 / 60); await root.get_tree().process_frame
			var t0 := Time.get_ticks_usec()
			var n := 0
			var gpu := 0.0
			while Time.get_ticks_usec() - t0 < 2000000:
				player.yaw = 0.12 + sin(n * 0.01) * 0.3
				step.call(1.0 / 60); await root.get_tree().process_frame; n += 1
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(vrid)
			print("GPU ms ", snappedf(gpu / n, 0.01))
			print("FPS ", Quality.QUALITY[lv].name, ": ", snappedf(n / ((Time.get_ticks_usec() - t0) / 1e6), 0.1), " (scale ", root.get_viewport().scaling_3d_scale, ", screen scale ", DisplayServer.screen_get_scale(), ", window ", DisplayServer.window_get_size(), ")")
	return 0
