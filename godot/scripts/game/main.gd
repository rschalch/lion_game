extends Node3D
## Port of src/main.js: game loop, story, pickups, interactions, elevator, doors, console, finale.
## Rendering setup lives in Gfx; the HUD is a CanvasLayer (Hud). Texts keep the browser's HTML
## markup (<b>, <i>, <kbd>, <small>); the Hud converts it.

var world: Dictionary
var navs: Array = []
var floorColliders: Array = []
var gfx: Gfx
var quality: Quality
var camera: Camera3D
var flashlight: SpotLight3D
var spill: OmniLight3D
var heliSpot: SpotLight3D
var heliSpotTarget := Vector3.ZERO
var beam: TorchBeam
var pool: LightPool
var input: GameInput
var audio: AudioEngine
var music: Music
var hud: Hud
var settings: Settings
var player: Player
var rig: CameraRig
var lion: Lion

var G := {
	"phase": "intro", "time": 0.0, "step": 0, "debug": false,
	"power": false, "elevatorOn": false, "radioDone": false, "inserted": 0,
	"camCooldown": 0.0, "paCooldown": 0.0, "camInfo": "", "lionTrackT": 0.0,
	"surviveT": 0.0, "checkpoint": {}, "deathT": 0.0, "deaths": 0, "wonT": 0.0,
	"fuseFloors": [], "ambT": 8.0, "hasMap": false, "pro": {"stage": 0, "t": 0.0, "cage": false, "total": 0.0, "crash": false},
	"consoleUnlock": false, "heliT": 0.0, "flareT": 0.0, "forceT": 0.0, "strainT": 0.0, "landT": 0.0,
	"heardFeed": false, "triedEntrance": false, "meatHint": false, "opsSeen": false, "wentOut": false, "sawCordon": false,
}
var pickups: Array = []
var projectiles: Array = []
var shards: Array = []
var rings: Array = []
var thrownMeat: Array
var meatMats: Dictionary
var heli: Dictionary
var flare: Node3D
var flareLight: OmniLight3D
var elev := {"floor": C.GROUND, "door": 0.0, "state": "idle", "target": C.GROUND, "t": 0.0, "openT": 0.0}
var opsDoor: Dictionary
var fps := 0
var _fpsAcc := 0.0
var _fpsN := 0
var _flashDir := Vector3(0, 0, -1)
const FORCE_TIME := 2.6

func _ready() -> void:
	randomize()
	if get_tree().current_scene == self: Settings.applyDisplayEarly()
	G.checkpoint = C.START.duplicate()
	# ---------------------------------------------------------------- renderer / scene
	camera = Camera3D.new()
	add_child(camera)
	gfx = Gfx.new()
	add_child(gfx)
	gfx.setup(self, camera)
	quality = gfx.quality
	quality.onChange = func(name): if hud: hud.toast("Graphics lowered to %s to keep the frame rate up (P to change)" % name)

	var t0 := Time.get_ticks_msec()
	world = World.buildWorld(self)
	Gfx.enhanceMaterials(self)
	var t1 := Time.get_ticks_msec()
	world.litFloors = []
	for i in C.ROOF + 1: world.litFloors.append(false)
	world.hatchOpen = false
	for f in world.floors.size():
		var B: FloorBuilder = world.floors[f]
		var n: NavGrid
		if f == C.GROUND: n = NavGrid.new(-C.CITY_EXT - 1, -C.CITY_EXT - 1, C.CITY_EXT + 1, C.CITY_EXT + 1, 0.5)
		else: n = NavGrid.new(C.XMIN - 1, C.ZMIN - 1, C.XMAX + 1, C.ZMAX + 1, 0.5)
		n.build(B.colliders, B.navBlocks, 0.5, C.walkGround if f == C.GROUND else C.inFootprint)
		navs.append(n)
	for B in world.floors: floorColliders.append(ColliderSet.new(B.colliders))
	var exits: Array = []
	for d in world.doors:
		if d.get("exit", false):
			var dd: Dictionary = d
			exits.append({"x": d.x, "z": d.z, "n": d.n, "open": func(): return dd.broken})
	navs[C.GROUND].setRegions(func(x, z): return 2 if C.outdoors(x, z) else 1, exits)
	print("mall built in %d ms, nav grids in %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])

	# ---------------------------------------------------------------- lights
	flashlight = gfx.flashlight
	spill = Gfx.point(0xffe8c8, 0, 5, 2); add_child(spill)
	heliSpot = Gfx.spot(0xffffff, 0, 80, 0.3, 0.4, 1); add_child(heliSpot)
	beam = gfx.beam
	pool = LightPool.new(self, world.lightSources)
	quality.pool = pool
	# moonlight shafts through the atrium and every court light well (visual, additive)
	for i in C.VOIDS.size():
		var v: Dictionary = C.VOIDS[i]
		var w: float = v.maxX - v.minX
		var d: float = v.maxZ - v.minZ
		var r := minf(w, d) * 0.28
		var shaft := Geo.mesh_node(Geo.cylinder(r * 0.55, r * 1.25, C.ROOF * C.H, 24, 1, true),
			Mat.basic({"color": 0x6f8cff, "transparent": true, "opacity": 0.02 if i == 0 else 0.016, "blending": "additive", "depthWrite": false, "side": "double", "fog": false}))
		shaft.position = Vector3((v.minX + v.maxX) / 2 + 0.25, C.ROOF * C.H / 2, (v.minZ + v.maxZ) / 2 + 0.15)
		add_child(shaft)

	# ---------------------------------------------------------------- systems
	input = GameInput.new(); add_child(input)
	audio = AudioEngine.new(); add_child(audio)
	music = Music.new(audio); add_child(music)
	hud = Hud.new(); add_child(hud)
	# player settings (full screen, resolution, graphics, vsync); test runs keep their own window
	settings = Settings.new(quality); hud.settings = settings; settings.hud = hud
	if get_tree().current_scene == self:
		settings.apply()
		get_viewport().size_changed.connect(func(): settings.applyResolution())
	hud.buildMaps(world); hud.showMap = false
	player = Player.new(C.START)
	add_child(player.body)
	rig = CameraRig.new(camera, world)
	hud.mode(rig.mode)

	meatMats = {
		"tray": Mat.std({"color": 0xe8e4dc, "roughness": 0.8}),
		"meat": Mat.std({"color": 0x9a1e22, "roughness": 0.45, "emissive": 0x2a0000}),
		"fat": Mat.std({"color": 0xf0d8c8, "roughness": 0.6}),
	}
	lion = Lion.new(self, world, navs, audio, music, {
		"onFirstSpotted": func():
			music.stinger()
			hud.say([["you", "It saw me. It <b>knows</b> I'm here."], ["you", "Break line of sight. Crouch. Stay out of the light."]]),
		"onKill": func(): startDeath(),
		"onMeatEaten": func(m): if is_instance_valid(m.mesh): m.mesh.queue_free(),
		"onRemains": func(o): _remains(o),
		"onFeed": func(l, _F):
			if G.heardFeed or player.floor != l.floor or l.dist > 45: return
			G.heardFeed = true
			later(2.5, func(): hud.say([["you", "That sound… tearing. Wet. It's <b>eating</b>."], ["you", "Whatever it found, it's busy with it. Now's my chance to slip past."]])),
	})
	lion.dormant = true
	thrownMeat = lion.meats
	_placePickups()
	opsDoor = {"f": C.OPS.f, "x": C.OPS.door.x, "z": C.OPS.door.z}
	heli = _makeHeli()
	flare = Node3D.new()
	flareLight = Gfx.point(0xff3020, 0, 26, 1.6); flare.add_child(flareLight)
	var fs := _glowSprite(0xff4020, 1.0); fs.pixel_size = 2.2 / 64.0; flare.add_child(fs)
	flare.visible = false; add_child(flare)

	input.onLockChange = func(locked): _onLockChange(locked)
	hud.onStart = func(): _start()
	hud.onResume = func(): input.lock()
	hud.onRetry = func(): respawn()
	hud.onRestart = func(): get_tree().reload_current_scene()
	# first frame: show the intro behind the overlay
	rig.update(player, 0.016)
	_finalize_textures.call_deferred()

func _finalize_textures() -> void:
	for i in 3: await get_tree().process_frame
	Tex.finalize()

func later(sec: float, fn: Callable) -> void:
	get_tree().create_timer(sec, false).timeout.connect(fn)

# ------------------------------------------------------------------ pickups
func meatMesh() -> Node3D:
	var g := Geo.group()
	g.add_child(Geo.mesh_node(Geo.box(0.34, 0.03, 0.24), meatMats.tray))
	var m := Geo.mesh_node(Geo.sphere(0.13, 10, 6), meatMats.meat); m.scale = Vector3(1.15, 0.38, 0.8); m.position.y = 0.05; g.add_child(m)
	var fat := Geo.mesh_node(Geo.torus(0.1, 0.012, 4, 14, PI * 1.2), meatMats.fat); fat.rotation.x = PI / 2; fat.position.y = 0.075; g.add_child(fat)
	return g

func _glowSprite(c: int, opacity: float) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = Tex.glowTexture()
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.modulate = Mat.col(c); s.modulate.a = opacity
	s.transparent = true
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	s.render_priority = 1
	# additive, like the browser's sprites
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = s.texture
	mat.albedo_color = s.modulate
	mat.disable_fog = true
	s.material_override = mat
	return s

func _sprite_scale(s: Sprite3D, size: float) -> void:
	var tw := float(s.texture.get_width()) if s.texture else 64.0
	s.pixel_size = size / tw

func makePickup(type: String, f: int, x: float, y: float, z: float) -> void:
	var g := Geo.group()
	if type == "fuse":
		var body := Geo.mesh_node(Geo.cylinder(0.045, 0.045, 0.16, 10), Mat.std({"color": 0x552200, "emissive": 0xff8a2a, "emissiveIntensity": 1.6}))
		body.rotation.z = PI / 2; g.add_child(body)
		for sx in [-0.09, 0.09]:
			var cap := Geo.mesh_node(Geo.cylinder(0.05, 0.05, 0.03, 10), Mat.std({"color": 0xb0b0b0, "metalness": 0.9, "roughness": 0.3}))
			cap.rotation.z = PI / 2; cap.position.x = sx; g.add_child(cap)
		var s := _glowSprite(0xff8a2a, 0.5); _sprite_scale(s, 0.8); g.add_child(s)
	elif type == "battery":
		g.add_child(Geo.mesh_node(Geo.box(0.08, 0.16, 0.08), Mat.std({"color": 0x111111, "emissive": 0x4aff6a, "emissiveIntensity": 0.6})))
		var s := _glowSprite(0x6aff7a, 0.5); _sprite_scale(s, 0.5); g.add_child(s)
	elif type == "torch":
		var body := Geo.mesh_node(Geo.cylinder(0.045, 0.06, 0.36, 10), Mat.std({"color": 0x222222, "metalness": 0.6, "roughness": 0.4}))
		body.rotation.z = PI / 2; g.add_child(body)
		var s := _glowSprite(0xffe8a0, 0.5); _sprite_scale(s, 0.7); s.position.x = 0.2; g.add_child(s)
	elif type == "meat":
		var m := Models.node("food/meat-raw", {"w": 0.34}); m.position.y = -0.03; g.add_child(m)
		var s := _glowSprite(0xff6a5a, 0.22); _sprite_scale(s, 0.6); g.add_child(s)
	elif type == "map":
		var tex: Texture2D = hud.floorMapTexture(0)
		var board := Geo.mesh_node(Geo.plane(1.5, 0.62), Mat.std({"map": tex, "emissive": 0xffffff, "emissiveMap": tex, "emissiveIntensity": 0.25}))
		board.rotation.y = PI / 2; g.add_child(board)
		var fr := Geo.mesh_node(Geo.box(0.04, 0.78, 1.66), Mat.std({"color": 0x8a1c1c}))
		fr.position.x = -0.03; g.add_child(fr)
		var s := _glowSprite(0xffe0a0, 0.25); _sprite_scale(s, 1.6); s.position.x = 0.1; g.add_child(s)
	else:
		var c := Models.node("food/soda-can", {"h": 0.13}); c.position.y = -0.06; g.add_child(c)
		var s := _glowSprite(0xffffff, 0.18); _sprite_scale(s, 0.35); g.add_child(s)
	g.position = Vector3(x, f * C.H + y + 0.1, z)
	add_child(g)
	pickups.append({"type": type, "f": f, "x": x, "z": z, "y": f * C.H + y + 0.1, "mesh": g, "taken": false})

func _placePickups() -> void:
	var stores: Array = world.openStores.filter(func(s): return not s.get("start", false))
	var floorsWith: Array = []
	for f in C.FLOORS:
		if f == C.OPS.f: continue
		if stores.any(func(s): return s.f == f): floorsWith.append(f)
	G.fuseFloors = U.shuffle(floorsWith.duplicate()).slice(0, 3)
	G.fuseFloors.sort()
	var used := {}
	for f in G.fuseFloors:
		var st: Dictionary = U.pick(stores.filter(func(s): return s.f == f))
		used[st] = true
		makePickup("fuse", f, st.counter.x, st.counter.y, st.counter.z)
	var rest: Array = U.shuffle(stores.filter(func(s): return not used.has(s)))
	for st in rest.slice(0, 4): makePickup("battery", st.f, st.counter.x, st.counter.y, st.counter.z)
	var mp := C.wingPt("W", C.WING_SLOTS * C.SW + 6, 19.5)
	makePickup("map", C.GROUND, mp.x, 1.5, mp.z)
	# two flashlights on the display case of every torch shop
	for t in world.torchShops:
		var along := [1, 0] if absf(t.door.z - t.z) > absf(t.door.x - t.x) else [0, 1]
		for k in [-0.7, 0.7]: makePickup("torch", t.f, t.x + along[0] * k, 1.12, t.z + along[1] * k)
	# supplies behind locked doors: worth breaking in for (but breaking in is loud)
	var locked: Array = U.shuffle(world.closedStores.duplicate())
	for st in locked.slice(0, 7): makePickup("battery", st.f, st.counter.x, st.counter.y, st.counter.z)
	for st in locked.slice(7, 22): makePickup("can", st.f, st.counter.x, st.counter.y, st.counter.z)
	for st in world.openStores:
		if randf() < 0.7:
			var sp: Dictionary = U.pick(st.spots)
			makePickup("can", st.f, sp.x, 0, sp.z)
	# raw meat on the counters of butchers, grills, delis and food court kitchens
	var ms: Array = U.shuffle(world.meatStores.duplicate())
	var picks: Array = ms.filter(func(s): return s.f == C.GROUND).slice(0, 3) + ms.filter(func(s): return s.f != C.GROUND).slice(0, 3)
	for st in picks: makePickup("meat", st.f, st.counter.x + U.rand(-0.5, 0.5), st.counter.y, st.counter.z)

func _remains(o: Dictionary) -> void:
	# blood pool + torn meat: it stays, so you can tell where it has been feeding
	var big: bool = o.get("big", false)
	var g := Geo.group()
	var pm := Mat.std({"color": 0x1e0203, "roughness": 0.3, "metalness": 0.05})
	pm.render_priority = 1
	var pl := Geo.mesh_node(Geo.circle(0.9 if big else 0.5, 18), pm)
	pl.rotation.x = -PI / 2; pl.scale = Vector3(1, U.rand(0.6, 0.9), 1); pl.position.y = 0.012; g.add_child(pl)
	for i in (5 if big else 2):
		var c := Geo.mesh_node(Geo.sphere(U.rand(0.08, 0.16), 7, 5), meatMats.meat)
		c.scale = Vector3(U.rand(1, 1.8), U.rand(0.3, 0.5), U.rand(0.7, 1.1)); c.position = Vector3(U.rand(-0.5, 0.5), 0.04, U.rand(-0.4, 0.4)); c.rotation.y = U.rand(0, 6); g.add_child(c)
	if big:
		var bone := Geo.mesh_node(Geo.cylinder(0.03, 0.03, 0.5, 6), meatMats.fat)
		bone.rotation.z = PI / 2; bone.rotation.y = U.rand(0, 3); bone.position.y = 0.04; g.add_child(bone)
	g.position = Vector3(o.x, o.f * C.H, o.z); add_child(g)

# ------------------------------------------------------------------ elevator
func elevUpdate(dt: float) -> void:
	var doorTarget := 1.0 if (elev.state == "open" or elev.state == "opening") else 0.0
	elev.door += clampf(doorTarget - elev.door, -dt * 1.2, dt * 1.2)
	if elev.state == "opening" and elev.door >= 1: elev.state = "open"; elev.openT = 7.0
	if elev.state == "open":
		if not playerInCar(): elev.openT -= dt
		if elev.openT <= 0: elev.state = "closing"
	if elev.state == "closing" and elev.door <= 0:
		if elev.target != elev.floor:
			elev.state = "moving"
			var dur: float = 2 + absi(elev.target - elev.floor) * 1.6
			elev.t = dur
			audio.hum({"x": C.ELEV.call.x, "y": elev.floor * C.H + 2, "z": (C.ELEV.car.minZ + C.ELEV.car.maxZ) / 2}, dur)
			if playerInCar():
				var p := player.pos
				player.startScript([{"x": p.x, "y": p.y, "z": p.z}, {"x": p.x, "y": elev.target * C.H, "z": p.z}], dur, elev.target)
		else: elev.state = "idle"
	if elev.state == "moving":
		elev.t -= dt
		if elev.t <= 0:
			elev.floor = elev.target; elev.state = "opening"
			audio.ding({"x": C.ELEV.call.x, "y": elev.floor * C.H + 2.5, "z": C.ELEV.door.z - 0.5})
			emitNoise(elev.floor, C.ELEV.call.x, C.ELEV.call.z, 26)
	var doors: Array = world.elevator.doors
	for f in doors.size():
		var d = doors[f]
		if d == null: continue
		var o: float = elev.door if f == elev.floor else 0.0
		d.left.position.x = d.baseL - o * 1.3; d.right.position.x = d.baseR + o * 1.3
		d.collider.off = o > 0.85
		var lc := 0x331111 if (not G.power or not G.elevatorOn) else (0x22ff66 if f == elev.floor else 0xff8822)
		_setLamp(d.lampMat, lc)

func _setLamp(m: Material, hex: int) -> void:
	if m is StandardMaterial3D:
		var c := Mat.col(hex)
		if m.emission_enabled: m.emission = c
		else: m.albedo_color = Color(c.r, c.g, c.b, m.albedo_color.a)

func playerInCar() -> bool: return player.floor == elev.floor and U.inRect(player.pos.x, player.pos.z, C.ELEV.car)
func elevCall(f: int) -> void:
	if not G.power or not G.elevatorOn: hud.toast("No power to the elevator."); return
	if elev.state == "moving": return
	if elev.floor == f: elev.state = "opening"; elev.target = f; return
	elev.target = f; elev.state = "closing"
	audio.blip()

# ------------------------------------------------------------------ noise
func emitNoise(f: int, x: float, z: float, radius: float) -> void:
	lion.hearNoise(f, x, z, radius)
	if rig.mode == "top" and f == player.floor:
		var m := Geo.mesh_node(Geo.ring(0.92, 1, 40), Mat.basic({"color": 0xffffff, "transparent": true, "opacity": 0.4, "depthWrite": false}))
		m.rotation.x = -PI / 2; m.position = Vector3(x, f * C.H + 0.06, z); add_child(m)
		rings.append({"m": m, "t": 0.0, "r": radius})

func onStep(kind: String, surface: String) -> void:
	var pos := {"x": player.pos.x, "y": player.pos.y, "z": player.pos.z}
	if kind == "jump": audio.footstep("walk", surface)
	elif kind == "land" or kind == "landHard":
		audio.footstep("sprint", surface); later(0.06, func(): audio.footstep("walk", surface))
		audio.thud(pos, 0.9 if kind == "landHard" else 0.5)
		rig.addShake(0.25 if kind == "landHard" else 0.08)
	elif kind == "climb": audio.thud(pos, 0.35); audio.footstep("crouch", surface)
	else: audio.footstep(kind, surface)
	var radius: float = {"crouch": 1.5, "walk": 6, "sprint": 17, "jump": 4, "climb": 5, "land": 10, "landHard": 16}[kind] * (1.6 if surface == "metal" else (0.7 if surface == "store" else 1.0))
	emitNoise(player.floor, player.pos.x, player.pos.z, radius)

# ------------------------------------------------------------------ cans & meat
func _throwDist(maxD: float, dir: Vector3, hl: float) -> float:
	var dist := maxD
	var cols = floorColliders[player.floor]
	var nav: NavGrid = navs[player.floor]
	var s := 0.6
	while s <= maxD:
		var x := player.pos.x + (dir.x / hl) * s
		var z := player.pos.z + (dir.z / hl) * s
		if Phys.pointBlocked(x, z, 1.0, cols) or (not nav.isFree(x, z) and not nav.isFree(x + 0.3, z + 0.3)):
			dist = maxf(0.5, s - 0.4); break
		s += 0.25
	return dist

func throwMeat() -> void:
	if not player.meat: hud.toast("No meat. Butchers, grills and food court kitchens have some."); return
	player.meat -= 1
	var dir := player.lookDir()
	var hl := Vector2(dir.x, dir.z).length()
	if hl == 0: hl = 1
	var dist := _throwDist(clampf(9 + dir.y * 8, 3, 14), dir, hl)
	var eye := player.eye()
	var end := Vector3(player.pos.x + (dir.x / hl) * dist, player.floor * C.H + 0.02, player.pos.z + (dir.z / hl) * dist)
	var mesh := meatMesh(); mesh.position = eye; add_child(mesh)
	projectiles.append({"mesh": mesh, "start": eye, "end": end, "t": 0.0, "dur": 0.35 + dist * 0.05, "dist": dist, "f": player.floor, "meat": true})

func throwCan() -> void:
	if player.cans <= 0: hud.toast("No cans left. Look in the open stores."); return
	player.cans -= 1
	var dir := player.lookDir()
	var hl := Vector2(dir.x, dir.z).length()
	if hl == 0: hl = 1
	var dist := _throwDist(clampf(11 + dir.y * 10, 4, 18), dir, hl)
	var eye := player.eye()
	var end := Vector3(player.pos.x + (dir.x / hl) * dist, player.floor * C.H + 0.06, player.pos.z + (dir.z / hl) * dist)
	var mesh := Geo.mesh_node(Geo.cylinder(0.035, 0.035, 0.12, 8), Mat.std({"color": 0xaa2222, "metalness": 0.7, "roughness": 0.4}))
	mesh.position = eye; add_child(mesh)
	projectiles.append({"mesh": mesh, "start": eye, "end": end, "t": 0.0, "dur": 0.3 + dist * 0.045, "dist": dist, "f": player.floor, "meat": false})

func updateProjectiles(dt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var p: Dictionary = projectiles[i]
		p.t += dt / p.dur
		var t := minf(1.0, p.t)
		var m: Node3D = p.mesh
		m.position = (p.start as Vector3).lerp(p.end, t)
		m.position.y += sin(PI * t) * p.dist * 0.18
		m.rotation.x += dt * 14
		if p.t >= 1 and p.meat:
			m.rotation = Vector3(0, U.rand(0, 6), 0); m.position = p.end
			audio.meatLand({"x": p.end.x, "y": p.end.y + 0.2, "z": p.end.z})
			emitNoise(p.f, p.end.x, p.end.z, 5)
			thrownMeat.append({"f": p.f, "x": p.end.x, "z": p.end.z, "mesh": m, "landed": true, "eaten": false})
			projectiles.remove_at(i)
			continue
		if p.t >= 1:
			m.rotation = Vector3(PI / 2, U.rand(0, 6), 0)
			audio.canThrow({"x": p.end.x, "y": p.end.y + 0.2, "z": p.end.z})
			emitNoise(p.f, p.end.x, p.end.z, 26)
			projectiles.remove_at(i)

# ------------------------------------------------------------------ helicopter (finale)
func _makeHeli() -> Dictionary:
	var g := Geo.group()
	var dark := Mat.std({"color": 0x1c2026, "roughness": 0.6, "metalness": 0.4})
	var body := Geo.mesh_node(Geo.capsule(1.3, 3.2, 6, 12), dark); body.rotation.z = PI / 2; g.add_child(body)
	var tail := Geo.mesh_node(Geo.box(5, 0.4, 0.4), dark); tail.position = Vector3(4, 0.3, 0); g.add_child(tail)
	var rotor := Geo.mesh_node(Geo.box(11, 0.05, 0.3), dark); rotor.position.y = 1.6; g.add_child(rotor)
	var rotor2 := Geo.mesh_node(Geo.box(11, 0.05, 0.3), dark); rotor2.rotation.y = PI / 2; rotor.add_child(rotor2)
	for z in [-1, 1]:
		var sk := Geo.mesh_node(Geo.box(3.5, 0.1, 0.12), dark); sk.position = Vector3(0, -1.6, z); g.add_child(sk)
	var blink := _glowSprite(0xff3030, 1.0); _sprite_scale(blink, 2.5); blink.position = Vector3(6.5, 0.4, 0); g.add_child(blink)
	g.visible = false; add_child(g)
	return {"g": g, "rotor": rotor, "blink": blink, "sound": null}

# ------------------------------------------------------------------ story
func setStep(s: int) -> void:
	G.step = s
	if s == 1: G.checkpoint = C.START.duplicate()

func objectiveText() -> String:
	match G.step:
		0: return "Find a way out. Try the <b>main entrance</b> — Ground Floor, west end."
		1: return "Reach the <b>Operations Room</b> — Level 2, west wing (north side)."
		2:
			var left: int = 3 - G.inserted - player.fuses
			if left > 0:
				var fl := ", ".join(G.fuseFloors.map(func(f): return C.FLOOR_SHORT[f]))
				return "Find <b>%d breaker fuse%s</b> in the open stores (kits logged on floors %s).%s" % [left, "s" if left > 1 else "", fl, " Then install them at the breaker box in Ops." if player.fuses else ""]
			return "Install the fuses in the <b>breaker box</b> — Operations Room, Level 2."
		3: return "Call for help on the <b>emergency radio</b> — Ops console."
		4: return ("Climb the <b>service ladder</b> to the roof — %s, east wing (north side), by the East Court." % C.FLOOR_NAME[C.TOP]) if world.hatchOpen else "Release the <b>roof hatch</b> lock at the Ops console."
		5: return "Fire the <b>signal flare</b> at the helipad — east end of the roof."
		6: return "Survive until the helicopter lands."
		7: return "<b>Get to the helipad!</b>"
	return ""

func markers() -> Array:
	var m: Array = []
	match G.step:
		0: m.append({"f": C.GROUND, "x": C.ENTRANCE.x, "z": 0.0, "label": "Exit", "primary": true})
		1: m.append({"f": opsDoor.f, "x": opsDoor.x, "z": opsDoor.z, "label": "Ops", "primary": true})
		2:
			for p in pickups:
				if p.type == "fuse" and not p.taken: m.append({"f": p.f, "x": p.x, "z": p.z, "label": "Fuse", "primary": not player.fuses})
			if player.fuses: m.append({"f": C.OPS.f, "x": C.OPS.breaker.x, "z": C.OPS.breaker.z, "label": "Breaker", "primary": true, "color": "#7fd0ff"})
		3: m.append({"f": C.OPS.f, "x": C.OPS.console.x, "z": C.OPS.console.z, "label": "Radio", "primary": true})
		4:
			if not world.hatchOpen: m.append({"f": C.OPS.f, "x": C.OPS.console.x, "z": C.OPS.console.z, "label": "Console", "primary": true})
			else:
				for f in range(C.GROUND, C.FLOORS): m.append({"f": f, "x": C.LADDER.x, "z": C.LADDER.spotZ, "label": "Ladder", "primary": f == C.FLOORS - 1})
		_:
			m.append({"f": C.ROOF, "x": C.HELIPAD.x, "z": C.HELIPAD.z, "label": "Helipad", "primary": true})
			for f in range(C.GROUND, C.FLOORS): m.append({"f": f, "x": C.LADDER.x, "z": C.LADDER.spotZ, "label": "Ladder", "primary": false})
	for t in world.torchShops: m.append({"f": t.f, "x": t.door.x, "z": t.door.z, "label": "Torch", "color": "#ffe08a"})
	for p in pickups:
		if p.type == "meat" and not p.taken: m.append({"f": p.f, "x": p.x, "z": p.z, "label": "Meat", "color": "#ff7a6a"})
	return m

# ------------------------------------------------------------------ interactions
func nearXZ(f: int, x: float, z: float, r: float) -> bool:
	return player.floor == f and player.ramp == null and U.hypot(player.pos.x - x, player.pos.z - z) < r

func currentInteraction():
	if player.scripted: return null
	for p in pickups:
		if p.taken or p.f != player.floor: continue
		if U.hypot(player.pos.x - p.x, player.pos.z - p.z) < 1.6:
			var name: String = {"fuse": "breaker fuse", "battery": "flashlight battery", "can": "empty can", "map": "the evacuation map off the wall", "torch": "a new flashlight", "meat": "the raw meat"}.get(p.type, p.type)
			var pp: Dictionary = p
			return {"text": "<kbd>E</kbd> Take %s" % name, "e": func(): takePickup(pp)}
	var door = nearDoor()
	if door:
		if door.type == "glass": return {"text": "<kbd>E</kbd> Smash the glass door <small>(loud)</small>", "e": func(): breakDoor(door)}
		var pct := roundi(100 * G.forceT / FORCE_TIME)
		return {"text": ("Forcing the shutter… %d%%" % pct) if G.forceT > 0 else "Hold <kbd>E</kbd> to force the shutter up <small>(loud)</small>", "hold": door}
	if G.step == 0 and nearXZ(C.GROUND, C.ENTRANCE.x, 0, 2.6): return {"text": "<kbd>E</kbd> Try the main doors", "e": tryEntrance}
	if nearXZ(C.OPS.f, C.OPS.console.x, C.OPS.console.z, 1.7): return {"text": "<kbd>E</kbd> Use the operations console", "e": openConsole}
	if nearXZ(C.OPS.f, C.OPS.breaker.x, C.OPS.breaker.z, 1.7):
		if player.fuses > 0: return {"text": "<kbd>E</kbd> Install %d fuse%s" % [player.fuses, "s" if player.fuses > 1 else ""], "e": installFuses}
		return {"text": "Breaker box — all circuits closed" if G.power else "Breaker box — %d/3 fuses" % G.inserted, "e": null}
	if player.floor >= C.GROUND and player.floor < C.FLOORS and nearXZ(player.floor, C.LADDER.x, C.LADDER.spotZ, 1.3):
		var up: bool = player.floor < C.FLOORS - 1 or world.hatchOpen
		var parts := ["<kbd>E</kbd> Climb up" if up else "Roof hatch locked"]
		if player.floor > C.GROUND: parts.append("<kbd>R</kbd> Climb down")
		return {"text": "   ".join(parts), "e": (func(): climb(1)) if up else (func(): hud.toast("The roof hatch is locked electronically.")), "r": (func(): climb(-1)) if player.floor > C.GROUND else null}
	if player.floor == C.ROOF and nearXZ(C.ROOF, C.LADDER.x, C.LADDER.spotZ, 1.6): return {"text": "<kbd>R</kbd> Climb down the hatch", "e": null, "r": func(): climb(-1)}
	if player.floor < C.FLOORS and nearXZ(player.floor, C.ELEV.call.x, C.ELEV.call.z, 1.6) and not playerInCar():
		var pf: int = player.floor
		return {"text": "<kbd>E</kbd> Call the elevator" if (G.power and G.elevatorOn) else "Elevator — no power", "e": func(): elevCall(pf)}
	if playerInCar() and elev.state != "moving":
		var items: Array = []
		for i in C.FLOORS: items.append("<kbd>%d</kbd> %s" % [i + 1, C.FLOOR_SHORT[i]])
		return {"text": ("Elevator: " + " · ".join(items)) if (G.power and G.elevatorOn) else "Elevator — no power", "e": null, "car": true}
	if G.step == 5 and nearXZ(C.ROOF, C.HELIPAD.x, C.HELIPAD.z, 3.5): return {"text": "<kbd>E</kbd> Fire the signal flare", "e": fireFlare}
	return null

# ------------------------------------------------------------------ breaking into stores
func nearDoor():
	for d in world.doors:
		if d.broken or d.f != player.floor: continue
		var rx: float = player.pos.x - d.x
		var rz: float = player.pos.z - d.z
		if absf(rx * d.n.x + rz * d.n.z) < 1.7 and absf(rx * d.t.x + rz * d.t.z) < d.width / 2 + 0.2: return d
	return null

func rebuildNav(f: int) -> void: navs[f].rebuild(world.floors[f].colliders, world.floors[f].navBlocks, 0.5)

func breakDoor(d: Dictionary) -> void:
	if d.broken: return
	d.broken = true; d.collider.off = true
	var pos := {"x": d.x, "y": d.f * C.H + 1.5, "z": d.z}
	if d.type == "glass":
		d.hidden = true; world.applyDoor.call(d)
		audio.glassBreak(pos); emitNoise(d.f, d.x, d.z, 40)
		rig.addShake(0.25)
		var mat := Mat.std({"color": 0xbfe0ff, "transparent": true, "opacity": 0.5, "roughness": 0.05, "metalness": 0.6, "side": "double"})
		for i in 40:
			var m := Geo.mesh_node(Geo.plane(0.05 + randf() * 0.14, 0.05 + randf() * 0.18), mat)
			var a: float = (randf() - 0.5) * (d.width - 0.4)
			var o := (randf() - 0.5) * 0.2
			m.position = Vector3(d.x + d.t.x * a + d.n.x * o, d.f * C.H + 0.4 + randf() * 3.4, d.z + d.t.z * a + d.n.z * o)
			m.rotation = Vector3(randf() * 6, randf() * 6, randf() * 6)
			add_child(m)
			var side := (randf() - 0.5) * 2
			var fwd := -(0.5 + randf() * 2.5)
			shards.append({"m": m, "vy": randf() * 1.5, "vx": d.t.x * side + d.n.x * fwd, "vz": d.t.z * side + d.n.z * fwd, "floor": d.f * C.H + 0.012})
		hud.say([["you", U.pick(["That was loud. Too loud.", "If it didn't know where I was… it does now.", "Inside. Quickly."])]])
	else:
		d.raise = 0.0; audio.shutterOpen(pos); emitNoise(d.f, d.x, d.z, 32)
	rebuildNav(d.f)

func updateDoors(dt: float, it) -> void:
	if it and it.has("hold") and input.down("KeyE"):
		var d: Dictionary = it.hold
		G.forceT += dt; G.strainT -= dt
		if G.strainT <= 0:
			G.strainT = 0.55
			audio.shutterStrain({"x": d.x, "y": d.f * C.H + 1, "z": d.z}, 0.5 + 0.4 * G.forceT / FORCE_TIME)
			emitNoise(d.f, d.x, d.z, 18); rig.addShake(0.08)
		if G.forceT >= FORCE_TIME: G.forceT = 0.0; breakDoor(d)
	else: G.forceT = maxf(0, G.forceT - dt * 2)
	for d in world.doors:
		if d.type == "shutter" and d.broken and d.get("raise", 1.0) < 1:
			d.raise = minf(1, d.raise + dt * 1.8)
			d.lift = 2.4 * (1 - pow(1 - d.raise, 3)); world.applyDoor.call(d)
	for p in shards:
		var m: Node3D = p.m
		if m.position.y <= p.floor: continue
		p.vy -= 9.8 * dt
		m.position += Vector3(p.vx * dt, p.vy * dt, p.vz * dt)
		m.rotation.x += dt * 8; m.rotation.z += dt * 5
		if m.position.y <= p.floor: m.position.y = p.floor; m.rotation = Vector3(-PI / 2, 0, randf() * 6)

func takePickup(p: Dictionary) -> void:
	p.taken = true; p.mesh.queue_free(); audio.blip()
	emitNoise(p.f, p.x, p.z, 4)
	match p.type:
		"fuse":
			player.fuses += 1
			hud.toast("Breaker fuse")
			if G.step < 2: hud.say([["you", "A breaker fuse… This could get the power back. The breakers must be in Operations."]])
		"battery": player.battery = minf(1, player.battery + 0.6); hud.toast("Flashlight battery +60%")
		"torch":
			player.battery = 1.0; player.flashlight = true
			hud.toast("New flashlight — battery 100%")
			hud.say([["you", "A fresh one. Full charge. Bright."]])
		"map":
			G.hasMap = true; hud.showMap = true
			hud.toast("Now you can use the M key to use the map")
			hud.say([["you", "Evacuation plan. Every floor, every exit. Finally I know where I am."]])
		"meat":
			player.meat += 1
			hud.toast("Raw meat — press G to throw it")
			if not G.meatHint:
				G.meatHint = true
				hud.say([["you", "Raw meat. Still cold."], ["you", "If that thing is as hungry as it sounds, it would follow this smell anywhere. Throw it, then go the other way."]])
		_: player.cans += 1; hud.toast("Empty can — press Q to throw a distraction")

func tryEntrance() -> void:
	audio.clank({"x": C.ENTRANCE.x - 1.1, "y": 1.5, "z": 0.0}, 0.8)
	emitNoise(C.GROUND, C.ENTRANCE.x, 0, 18)
	G.triedEntrance = true
	var lines := [["you", "Locked down. Steel shutters, all the way."], ["you", "There's an operations room on Level 2. Security, power… a phone, maybe."]]
	if not G.hasMap: lines.append(["you", "I don't know this place at night. There's usually an evacuation plan by the main doors."])
	hud.say(lines)
	setStep(1)

func climb(dir: int) -> void:
	var f: int = player.floor
	var link = null
	for l in world.links:
		if l.type == "ladder" and l.a.f == (f if dir > 0 else f - 1): link = l; break
	if link == null: return
	var pts: Array = link.pts.duplicate()
	if dir < 0: pts.reverse()
	var endF := f + dir
	lion.onPlayerLadder(f)
	player.startScript(pts, 3.4, endF, {
		"tickEvery": 0.34,
		"onTick": func():
			audio.ladderRung(); emitNoise(f, C.LADDER.x, C.LADDER.spotZ, 9); emitNoise(endF, C.LADDER.x, C.LADDER.spotZ, 9),
		"onDone": func(): onArrive(endF),
	})

func onArrive(f: int) -> void:
	if f == C.ROOF and G.step == 4:
		setStep(5); G.checkpoint = {"f": 4, "x": C.LADDER.x, "z": C.LADDER.spotZ + 1, "yaw": PI}
		hud.say([["you", "Fresh air. City lights everywhere… and no one can hear me."], ["you", "The helipad is at the east end."]])

func installFuses() -> void:
	G.inserted += player.fuses; player.fuses = 0
	audio.clank({"x": C.OPS.breaker.x, "y": 2 * C.H + 1.5, "z": C.OPS.breaker.z}, 0.6)
	for i in world.breakerLamps.size(): _setLamp(world.breakerLamps[i], 0x22ff66 if i < G.inserted else 0xff2a1a)
	if G.inserted >= 3: powerOn()
	else: hud.say([["you", "%d of 3. Need %d more." % [G.inserted, 3 - G.inserted]]])

func powerOn() -> void:
	G.power = true; G.elevatorOn = true
	audio.powerUp(); music.stinger("good")
	rig.addShake(0.5)
	setStep(3); G.checkpoint = {"f": C.OPS.f, "x": C.OPS.inside.x, "z": C.OPS.inside.z, "yaw": 0.0}
	lion.aggression = minf(1, lion.aggression + 0.25); lion.knows = true
	endPrologue()
	later(2.6, func(): lion.roarCall(1.3, true))
	hud.say([["you", "Power's back! The console is fully online."], ["you", "…and that roar. It heard the generators kick in. It's angry now."], ["sys", "New: floor lights, elevator, roof hatch and the radio are available at the console."]])

# ------------------------------------------------------------------ console
func consoleState() -> Dictionary:
	return {"power": G.power, "camCooldown": G.camCooldown, "paCooldown": G.paCooldown, "camInfo": G.camInfo,
		"lit": world.litFloors, "elevator": G.elevatorOn, "hatch": world.hatchOpen, "radioDone": G.radioDone}

func openConsole() -> void:
	G.phase = "console"; G.consoleUnlock = true
	input.unlock(); player.frozen = true
	hud.openConsole(consoleState(), consoleAction)
	if G.step == 2 and G.inserted == 0 and not G.opsSeen: G.opsSeen = true

func closeConsole(relock: bool = true) -> void:
	hud.closeConsole(); player.frozen = false
	G.phase = "playing"
	if relock: input.lock()

func consoleAction(act: String) -> void:
	audio.blip()
	if act == "cams":
		G.camCooldown = 40.0; G.lionTrackT = 18.0
		G.camInfo = "Movement: <b>%s</b>, %s. (Shown on your map for 18s.)" % [C.FLOOR_NAME[lion.floor], C.areaName(lion.pos.x, lion.pos.z)]
	elif act.begins_with("pa"):
		var f := int(act.substr(2))
		G.paCooldown = 35.0
		audio.chime({"x": 0.0, "y": f * C.H + 4, "z": 6.0})
		later(0.4, func(): emitNoise(f, 0, 6, 90))
		G.camInfo = "Announcement playing on %s." % C.FLOOR_NAME[f]
	elif act.begins_with("light"):
		var f := int(act.substr(5))
		world.litFloors[f] = not world.litFloors[f]
		world.M.fixtures[f].emission_energy_multiplier = 0.8 if world.litFloors[f] else 0.0
		if world.litFloors[f]:
			audio.clank({"x": 0.0, "y": f * C.H + 5, "z": 0.0}, 0.4); lion.lightsOn(f, world.litFloors)
	elif act == "elev": G.elevatorOn = not G.elevatorOn
	elif act == "hatch":
		world.hatchOpen = true; _setLamp(world.hatch.lampMat, 0x22ff66); world.hatch.lid.rotation.x = -1.9
		if G.step == 4: hud.say([["you", "Hatch released. %s, east wing — the service ladder by the East Court." % C.FLOOR_NAME[C.TOP]]])
	elif act == "radio":
		G.radioDone = true; setStep(4)
		hud.clearSubs()
		hud.say([
			["radio", "Emergency services, go ahead.", 2.5],
			["you", "I'm trapped inside the Halvorsen Galleria. Everything's locked. There's a lion loose in here. A real lion.", 4.5],
			["radio", "…Copy. We had a report from the show organizers. Ground units can't get through the lockdown shutters.", 4.5],
			["radio", "We're sending a helicopter. Get to the roof and fire a flare from the helipad box so the pilot can find you.", 5],
			["radio", "Release the roof hatch from that console. And keep moving. Do not let it corner you.", 4],
		])
	hud.renderConsole(consoleState())

# ------------------------------------------------------------------ finale
func fireFlare() -> void:
	setStep(6); G.surviveT = 100.0; G.flareT = 0.0
	G.checkpoint = {"f": C.ROOF, "x": C.HELIPAD.x - 8, "z": 0.0, "yaw": PI / 2}
	audio.flare({"x": C.HELIPAD.x, "y": C.ROOF * C.H + 1, "z": C.HELIPAD.z})
	_setLamp(world.helipadLamps, 0x33ff66)
	flare.visible = true; flare.position = Vector3(C.HELIPAD.x, C.ROOF * C.H + 0.3, C.HELIPAD.z)
	emitNoise(C.ROOF, C.HELIPAD.x, C.HELIPAD.z, 30)
	lion.allowRoof = true
	hud.say([["radio", "We see your flare! ETA a minute and a half. Hold on.", 3.5]])
	later(9.0, func():
		if G.step < 6: return
		lion.forceHunt(player)
		audio.scratch({"x": C.XMAX, "y": C.ROOF * C.H - 3, "z": 0.0}, 0.8)
		hud.say([["you", "Scratching… on the outside wall. It's climbing."], ["you", "Lions can climb. Of course lions can climb."]]))

# ------------------------------------------------------------------ prologue
func endPrologue() -> void:
	if G.pro.stage >= 9: return
	G.pro.stage = 9; lion.dormant = false; lion.roarT = U.rand(25, 40)

func updatePrologue(dt: float) -> void:
	var P: Dictionary = G.pro
	if P.stage >= 9: return
	P.t += dt
	if P.stage > 0: P.total += dt
	var atCage: bool = player.floor == C.GROUND and Vector2(player.pos.x, player.pos.z).length() < 11
	if atCage and not P.cage:
		P.cage = true
		if P.stage >= 2: hud.say([["you", "The show cage… the bars are bent <i>outwards</i>."], ["you", "Claw marks. Blood on the floor. That roar was a <b>lion</b> — and it's loose in here with me."], ["you", "Quiet. Stay out of sight. Find a way out."]])
		else: hud.say([["you", "\"Wild Nights — exotic animal show\". The cage is empty."], ["you", "The bars are bent outwards. What the hell was in here?"]])
		if P.stage >= 2: P.stage = 8; P.t = 0.0
	match P.stage:
		0:
			if (player.floor == C.GROUND and absf(player.pos.z) < C.COR - 0.5) or G.time > 70: P.stage = 1; P.t = 0.0
		1:
			if P.t > 5:
				lion.roarCall(1.2, true); P.stage = 2; P.t = 0.0
				later(3.5, func(): hud.say([["you", "…What was that?"], ["you", "Thunder? No. That came from <i>inside</i> the building."]]))
		2:
			if P.t > 42 or (G.triedEntrance and P.t > 12):
				lion.roarCall(1.35, true); P.stage = 3; P.t = 0.0
				var cage: bool = P.cage
				later(4.0, func(): hud.say([["you", "That's it. That's what was in the cage."], ["you", "A lion. Somewhere upstairs. And it's hungry."]] if cage else [["you", "Again. That's an animal. Something <b>big</b>."], ["you", "There was a show in the atrium tonight… animals."]]))
				if P.cage: P.stage = 8; P.t = 0.0
		3:
			if P.t > 35 and not P.crash:
				P.crash = true
				var q := {"x": lion.pos.x, "y": lion.pos.y + 1, "z": lion.pos.z}
				audio.lionOccl = 0.5; audio.crash(q, 0.9); later(0.9, func(): audio.growl(q, 0.9, 2.2))
				hud.say([["you", "Something just knocked a display over. Up there. Heavy."]])
			if P.t > 80: endPrologue()
		8:
			if P.t > 20: endPrologue()
	if G.step >= 2 or P.total > 200: endPrologue()

# ------------------------------------------------------------------ death / win / respawn
func startDeath() -> void:
	if G.phase != "playing" and G.phase != "console": return
	if hud.consoleOpen: closeConsole(false)
	G.phase = "dying"; G.deathT = 0.0; G.deaths += 1
	if rig.mode != "first": rig.setMode("first")
	audio.lionOccl = 0; audio.roar({"x": lion.pos.x, "y": lion.pos.y + 1.3, "z": lion.pos.z}, 1.5, false)
	music.stinger(); hud.flash(); rig.addShake(1.2)

func respawn() -> void:
	player.reset(G.checkpoint)
	player.battery = maxf(player.battery, 0.35); player.flashlight = true
	var far: Dictionary
	if G.step >= 6: far = {"f": C.GROUND + 3, "x": 80.0, "z": 4.0}
	else:
		var f: int = (G.checkpoint.f + 2) % C.FLOORS
		var wps: Array = world.floors[f].wanderPoints
		var cand := wps.filter(func(p): return absf(p.x - G.checkpoint.x) > 60)
		var wp: Dictionary = U.pick(cand) if cand.size() else wps[0]
		far = {"f": f, "x": wp.x, "z": wp.z}
	lion.reset(far); lion.dormant = G.pro.stage < 9
	if G.step >= 6: later(8.0, func(): if G.step >= 6: lion.forceHunt(player))
	hud.showEl("end", false); hud.showEl("hud", true)
	G.phase = "playing"
	input.lock()
	hud.say([["you", "Again. Slower this time. Use the dark." if G.deaths > 2 else "Not like that. Think. Stay hidden."]])

func win() -> void:
	G.phase = "won"; G.wonT = 0.0
	music.setTarget({"dread": 0.3, "tension": 0, "chase": 0}); music.stinger("good")
	hud.say([["radio", "We've got you. Hold on!", 3]])

# ------------------------------------------------------------------ input bindings
func _onLockChange(locked: bool) -> void:
	if locked:
		if G.phase == "paused": G.phase = "playing"; hud.showEl("pause", false); audio.resume()
		return
	if G.consoleUnlock: G.consoleUnlock = false; return
	if G.phase == "playing": G.phase = "paused"; hud.showEl("pause", true); audio.suspend()

func _start() -> void:
	audio.init(); music.start()
	hud.showEl("intro", false); hud.showEl("hud", true)
	G.phase = "playing"
	input.lock()
	later(0.6, func(): hud.toast("00:07 · Halvorsen Galleria · closed"))
	hud.say([["you", "…How long was I out?", 3], ["you", "The lights are off. Everything's closed. Hello? Anybody?", 3.5]])

func _unhandled_input(e: InputEvent) -> void:
	if G.phase == "console" and e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode == KEY_E or e.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			closeConsole(e.physical_keycode == KEY_E)
			if e.physical_keycode == KEY_ESCAPE: G.phase = "paused"; hud.showEl("pause", true)

# ------------------------------------------------------------------ decor: floors in view, fountains, neon
func updateDecor(dt: float) -> void:
	if rig.mode != "top":
		for f in world.floors.size():
			var B: FloorBuilder = world.floors[f]
			var vis: bool = absi(f - player.floor) <= 2 or (f == C.ROOF and player.floor >= C.TOP - 1)
			B.group.visible = vis; B.ceilGroup.visible = vis
	var wm: StandardMaterial3D = world.M.water
	wm.uv1_offset.x += dt * 0.012; wm.uv1_offset.y += dt * 0.007
	for ft in world.fountains:
		var on: bool = world.litFloors[ft.f]
		if on != ft.on:
			ft.on = on; ft.jets.visible = on
			if on and audio.has_method("fountain"): ft.sound = audio.fountain({"x": ft.x, "y": ft.y + 1, "z": ft.z})
			elif ft.get("sound"): ft.sound.stop(); ft.sound = null
		if not on or absi(ft.f - player.floor) > 1: continue
		WP.updateFountain(ft, G.time)
	for b in world.city.blink:
		var on: bool = fmod(G.time + b.get("phase", 0.0), b.period) / b.period < b.duty
		if b.get("opacity", false):
			var a: float = b.on if on else b.off
			if b.mat is ShaderMaterial:
				var c: Color = b.mat.get_shader_parameter("color"); c.a = a
				b.mat.set_shader_parameter("color", c)
			else: b.mat.albedo_color.a = a
		else: _setLamp(b.mat, b.on if on else b.off)
	for n in world.neonMats:
		if not n.get("flicker", false): continue
		if not n.has("base"): n.base = Mat.get_color(n.mat)
		if n.get("off", 0.0) > 0:
			n.off -= dt
			if n.off <= 0: Mat.set_brightness(n.mat, n.base, 1.0)
			continue
		if randf() < dt * 0.25:
			n.off = 0.05 + randf() * 0.25; Mat.set_brightness(n.mat, n.base, 0.15)

# ------------------------------------------------------------------ main loop
func _process(delta: float) -> void:
	var dt := minf(0.05, delta)
	_fpsAcc += dt; _fpsN += 1
	if _fpsAcc > 0.5: fps = roundi(_fpsN / _fpsAcc); _fpsAcc = 0; _fpsN = 0
	var active: bool = G.phase in ["playing", "console", "dying", "won"]
	if active:
		update(dt)
		if G.phase == "playing": quality.tick(dt)
	elif G.phase == "intro":
		rig.update(player, dt); updateLights(dt)
	hud.tick(0.0 if G.phase == "paused" else dt)
	input.endFrame()

func update(dt: float) -> void:
	G.time += dt
	var playing: bool = G.phase == "playing"
	if playing:
		if input.consume("KeyV"): hud.mode(rig.cycle())
		if input.consume("KeyP"): hud.toast("Graphics: %s" % quality.cycle())
		if input.consume("Backquote"): G.debug = not G.debug
		if input.consume("KeyM") or input.consume("Tab"):
			if G.hasMap: hud.cycleMap()
			else: hud.toast("You don't have a map of the mall yet")
		if input.consume("KeyQ"): throwCan()
		if input.consume("KeyG"): throwMeat()
	if G.phase == "dying":
		var h: Vector3 = lion.headPos()
		var e := player.eye()
		var ty := atan2(-(h.x - e.x), -(h.z - e.z))
		var tp := atan2(h.y - e.y, Vector2(h.x - e.x, h.z - e.z).length())
		player.yaw += atan2(sin(ty - player.yaw), cos(ty - player.yaw)) * minf(1, dt * 8)
		player.pitch += (tp - player.pitch) * minf(1, dt * 8)
		G.deathT += dt
		hud.danger(0.6)
		if G.deathT > 1.9:
			G.phase = "dead"; input.unlock()
			hud.setEnd("CAUGHT", "It found you on <b>%s</b>.<br>Lions hunt by sight and sound — the dark, the quiet and crouching behind cover are your friends." % C.FLOOR_NAME[player.floor], true)
			hud.showEl("end", true); hud.showEl("hud", false)
	else:
		player.update(dt, input, floorColliders, 0.0022 if playing else 0.0, onStep)
	if playing:
		var it = currentInteraction()
		hud.prompt(it.text if it else null)
		updateDoors(dt, it)
		if it and input.consume("KeyE") and it.get("e"): it.e.call()
		if it and input.consume("KeyR") and it.get("r"): it.r.call()
		if it and it.get("car", false) and G.power and G.elevatorOn:
			for k in range(1, C.FLOORS + 1):
				if input.consume("Digit%d" % k):
					var f := k - 1
					if f != elev.floor: elev.target = f; elev.state = "closing"; audio.blip()
		if G.step == 0 and G.time > 75:
			hud.say([["you", "The main doors would have been sealed anyway. Operations, Level 2 — that's where the controls are."]]); setStep(1)
		if G.step <= 1 and player.floor == C.OPS.f and U.inRect(player.pos.x, player.pos.z, C.OPS.rect):
			setStep(2); G.checkpoint = {"f": C.OPS.f, "x": C.OPS.inside.x, "z": C.OPS.inside.z, "yaw": 0.0}
			hud.say([
				["sys", "OPERATIONS — running on emergency battery."],
				["you", "Main breaker's blown. Three fuse slots, all burnt out."],
				["you", "Maintenance log: spare fuse kits left in open stores on floors %s." % ", ".join(G.fuseFloors.map(func(f): return C.FLOOR_SHORT[f]))],
				["you", "The console still has cameras and the PA on battery. That could help."],
			])
	if G.step == 0 and player.fuses > 0: setStep(1)

	rig.update(player, dt)
	updateDecor(dt)
	elevUpdate(dt)
	updateFlashlight(dt)
	updateLights(dt)

	var env := computeEnv()
	if G.phase != "dying": lion.update(dt, player, env)
	else: lion._animate(dt, player)
	if G.phase == "playing": updatePrologue(dt)

	if G.step >= 6: updateFinale(dt)
	if G.phase == "won":
		G.wonT += dt
		if G.wonT > 4:
			G.phase = "over"; input.unlock()
			var m := int(G.time / 60)
			var s := int(fmod(G.time, 60))
			var calls := (" and %d close call%s" % [G.deaths, "s" if G.deaths > 1 else ""]) if G.deaths else ""
			hud.setEnd("YOU MADE IT", "Rescued from the roof of the Halvorsen Galleria after <b>%dm %ds</b>%s.<br>Animal control found the lion asleep in the cinema at dawn." % [m, s, calls], false)
			hud.showEl("end", true); hud.showEl("hud", false)

	G.camCooldown = maxf(0, G.camCooldown - dt); G.paCooldown = maxf(0, G.paCooldown - dt)
	G.lionTrackT = maxf(0, G.lionTrackT - dt)
	if G.phase == "console" and floor(G.time * 2) != floor((G.time - dt) * 2): hud.renderConsole(consoleState())

	# audio + music + danger
	audio.setListener(player.eye(), player.lookDir())
	var chase: bool = lion.state == Lion.ST.CHARGE or lion.state == Lion.ST.TIRED
	var same: bool = lion.floor == player.floor
	var danger: float = clampf(1 - lion.dist / 28, 0, 1) if same else clampf(1 - lion.dist / 24, 0, 1) * 0.5
	if lion.state == Lion.ST.ALERT: danger = maxf(danger, 0.5)
	if lion.state == Lion.ST.STALK: danger = maxf(danger, 0.7)
	if lion.state == Lion.ST.MENACE: danger = maxf(danger, 0.95)
	if chase: danger = 1
	if G.phase == "won": danger = 0
	audio.heartbeat(dt, danger)
	music.setTarget({"dread": 0.75, "tension": 0.0 if G.phase == "won" else clampf(danger * 1.1 + (0.12 if lion.knows else 0.0) + (0.3 if G.step >= 6 else 0.0), 0, 1) * (0.35 if chase else 1.0), "chase": 1 if (chase and G.phase != "won") else 0})
	music.update()
	if G.phase != "dying": hud.danger(0.3 + 0.1 * sin(G.time * 12) if chase else danger * 0.14)
	gfx.setDanger(gfx.danger + ((1.0 if chase else danger) - gfx.danger) * minf(1, dt * 3))
	if player.stamina < 0.35 and floor(G.time / 0.9) != floor((G.time - dt) / 0.9): audio.breath(0.08 + (0.35 - player.stamina) * 0.5)

	# outside: the first breath of air, and the police cordon at the edge of the district
	if playing and player.floor == C.GROUND and C.outdoors(player.pos.x, player.pos.z):
		if not G.wentOut:
			G.wentOut = true
			hud.say([["you", "Outside. Air. Streetlights."], ["you", "And nobody. Not a car moving, not a single person. Where did everyone go?"]])
		var c := maxf(absf(player.pos.x), absf(player.pos.z))
		if not G.sawCordon and c > C.CITY.oroad0 - 2:
			G.sawCordon = true
			hud.say([["you", "Police barricades across every street. Lights going, nobody behind them."], ["you", "They've sealed off the whole district… because of it. I'm not walking out of here."],
				["you", "The helicopter. The roof. That's the only way out."] if G.radioDone else ["you", "I need help from outside. The operations room on Level 2 — security has a radio."]])
	G.ambT -= dt
	if G.ambT <= 0 and player.floor == C.GROUND and C.outdoors(player.pos.x, player.pos.z): G.ambT = 6.0
	if G.ambT <= 0:
		G.ambT = U.rand(5, 14)
		var a := U.rand(0, TAU)
		var r := U.rand(8, 30)
		var pos := {"x": player.pos.x + cos(a) * r, "y": player.pos.y + U.rand(1, 5), "z": player.pos.z + sin(a) * r}
		if randf() < 0.6: audio.creak(pos)
		else: audio.drip(pos)

	updateProjectiles(dt)
	for i in range(rings.size() - 1, -1, -1):
		var r: Dictionary = rings[i]
		r.t += dt / 0.7
		var sc := maxf(0.01, r.r * r.t)
		r.m.scale = Vector3(sc, sc, sc)
		(r.m.material_override as StandardMaterial3D).albedo_color.a = 0.4 * (1 - r.t)
		if r.t >= 1: r.m.queue_free(); rings.remove_at(i)
	for p in pickups:
		if not p.taken and p.type != "map":
			p.mesh.rotation.y += dt * 1.5; p.mesh.position.y = p.y + sin(G.time * 2 + p.x) * 0.03
	if world.get("beacon"): world.beacon.albedo_color.a = 1.0 if sin(G.time * 3) > 0.6 else 0.05

	hud.objective(objectiveText())
	hud.bars(player.stamina, player.battery)
	hud.inventory(player, G.inserted)
	hud.floor(player.floor)
	hud.drawMap(player, markers(), {"f": lion.floor, "x": lion.pos.x, "z": lion.pos.z} if G.lionTrackT > 0 else null)
	hud.debug(("fps %d\nlion %s f%d aware %.2f aggr %.2f hunger %.2f\ndist %.1f vis %.2f\nplayer f%d (%.1f, %.1f)" % [fps, lion.state, lion.floor, lion.awareness, lion.aggression, lion.hunger, lion.dist, lion.vis, player.floor, player.pos.x, player.pos.z]) if G.debug else "")

func computeEnv() -> Dictionary:
	var env := {"playerLit": false, "flashOnLion": false}
	var pf: int = player.floor
	if pf == C.ROOF or world.litFloors[pf]: env.playerLit = true
	else:
		for z in world.litZones:
			if z.f == pf and U.hypot(z.x - player.pos.x, z.z - player.pos.z) < z.r: env.playerLit = true; break
		if not env.playerLit and pool.isLitAt(player.pos.x, player.pos.z, pf): env.playerLit = true
		if not env.playerLit and Vector2(player.pos.x, player.pos.z).length() < 4 and pf == C.GROUND: env.playerLit = true
	var shine := 0.0
	if player.flashlight and flashlight.light_energy > 0 and lion.floor == pf:
		var head: Vector3 = lion.headPos()
		var eye := player.eye()
		var to := head - eye
		var d := to.length()
		to /= d
		var dot := to.dot(player.lookDir())
		var nav: NavGrid = navs[pf]
		if d < 55 and dot > cos(0.4) and nav.lineClear(eye.x, eye.z, head.x, head.z, nav.opaque):
			env.flashOnLion = true
			var facing := -(sin(lion.heading) * to.x + cos(lion.heading) * to.z)
			shine = clampf((dot - cos(0.4)) / (1 - cos(0.4)), 0, 1) * maxf(0, facing)
	lion.eyeShine += (shine - lion.eyeShine) * 0.3
	return env

func updateFlashlight(dt: float) -> void:
	var eye := player.eye()
	var dir := player.lookDir()
	_flashDir = _flashDir.lerp(dir, minf(1, dt * 14)).normalized()
	var rx := cos(player.yaw)
	var rz := -sin(player.yaw)
	var fpos := Vector3(eye.x + rx * 0.18, eye.y - 0.16, eye.z + rz * 0.18)
	var I := 18.0 if player.flashlight else 0.0
	if player.flashlight and player.battery < 0.2:
		I *= 0.35 + player.battery * 3
		if randf() < (0.2 - player.battery) * 0.5: I *= randf() * 0.3
	gfx.setFlashlight(fpos, _flashDir, I / 18.0)
	spill.light_energy = Gfx.spillEnergy if I > 0 else 0.0
	spill.position = Vector3(eye.x + _flashDir.x * 1.2, eye.y, eye.z + _flashDir.z * 1.2)
	beam.update(fpos, _flashDir, I / 18.0, camera.global_position, G.time, gfx.fogDensity())

func updateLights(dt: float) -> void:
	var pf: int = player.floor
	pool.update(dt, player.pos.x, player.pos.y + 1.5, player.pos.z, pf, world.litFloors)
	var lit: bool = world.litFloors[pf]
	var roof := pf == C.ROOF
	var out: bool = pf == C.GROUND and C.outdoors(player.pos.x, player.pos.z)
	var hemiT := 0.85 if lit else (0.68 if out else (0.55 if roof else 0.6))
	var fogD := 0.012 if rig.mode == "top" else (0.007 if roof else (0.0085 if out else (0.014 if lit else 0.017)))
	var fogC := Mat.col(0x0d0b0c if (roof or out) else 0x02040a)
	gfx.updateAmbient(dt, hemiT, roof or out, fogC, fogD, player.pos, pf)
	if flare.visible: flareLight.light_energy = Gfx.lightEnergy(30 + randf() * 15)

func updateFinale(dt: float) -> void:
	if G.step == 6:
		G.surviveT -= dt
		var s := maxi(0, ceili(G.surviveT))
		hud.timer("HELICOPTER ETA %d:%02d" % [s / 60, s % 60])
		if G.surviveT < 35 and not heli.g.visible:
			heli.g.visible = true; heli.sound = audio.helicopter()
			hud.say([["you", "I hear it! Rotors!"]])
		if G.surviveT <= 0:
			setStep(7); hud.timer("")
			hud.say([["radio", "We're down! Get on the pad, NOW!", 3]])
			if lion.floor == C.ROOF: lion.flee({"f": C.TOP - 2, "x": 60.0, "z": 0.0})
	if heli.g.visible:
		G.heliT += dt
		var k := 1.0 if G.step >= 7 else clampf(1 - G.surviveT / 35, 0, 1)
		var hover := Vector3(C.HELIPAD.x + 8, C.ROOF * C.H + 16, C.HELIPAD.z)
		var from := Vector3(380, 140, -120)
		var e := 1 - pow(1 - k, 2)
		var x := lerpf(from.x, hover.x, e)
		var z := lerpf(from.z, hover.z, e)
		var y := lerpf(from.y, hover.y, e)
		if G.step >= 7:
			G.landT += dt; y = lerpf(hover.y, C.ROOF * C.H + 1.8, clampf(G.landT / 5, 0, 1))
		var hx := lerpf(hover.x, C.HELIPAD.x, clampf(G.landT / 5, 0, 1)) if G.step >= 7 else x
		heli.g.position = Vector3(hx, y + sin(G.time * 1.3) * 0.3, z)
		heli.rotor.rotation.y += dt * 30
		(heli.blink.material_override as StandardMaterial3D).albedo_color.a = 1.0 if sin(G.time * 6) > 0.5 else 0.1
		if heli.sound:
			heli.sound.setPos({"x": heli.g.position.x, "y": heli.g.position.y, "z": heli.g.position.z})
			heli.sound.setVol(0.9)
		heliSpot.light_energy = Gfx.lightEnergy(400)
		heliSpot.position = heli.g.position
		var sweep: float = G.time * 0.7
		heliSpotTarget = Vector3(C.HELIPAD.x + cos(sweep) * 10, C.ROOF * C.H, C.HELIPAD.z + sin(sweep * 1.3) * 12)
		if heliSpot.position.distance_to(heliSpotTarget) > 0.01: heliSpot.look_at(heliSpotTarget)
		if lion.floor == C.ROOF and not (lion.state in [Lion.ST.FLEE, Lion.ST.KILL, Lion.ST.IDLE]):
			if U.hypot(lion.pos.x - heliSpotTarget.x, lion.pos.z - heliSpotTarget.z) < 5:
				lion.roarCall(0.9, false)
				lion.flee({"f": C.TOP - 2, "x": 60.0, "z": 0.0})
				hud.say([["you", "The searchlight — it's backing off!"]])
	if G.step == 7 and G.phase == "playing" and player.floor == C.ROOF and U.hypot(player.pos.x - C.HELIPAD.x, player.pos.z - C.HELIPAD.z) < C.HELIPAD.r: win()

## test hook: advance the simulation without rendering
func sim(seconds: float, dt: float = 1.0 / 30) -> void:
	var t := 0.0
	while t < seconds:
		update(dt); input.pressed.clear(); t += dt
