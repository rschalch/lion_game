extends Node3D
## Port of src/main.js: game loop, story, pickups, interactions, elevator, doors, console, finale.
## Rendering setup lives in Gfx; the HUD is a CanvasLayer (Hud). Texts keep the browser's HTML
## markup (<b>, <i>, <kbd>, <small>); the Hud converts it.

var world: Dictionary
var runId := 0               # bumped by every restart or load: late callbacks check it (B37)
var _heldSubs: Array = []   # radio lines cut off by a death, said again after the respawn
var _modeBeforeDeath := ""  # the camera view you had when it got you: put back on the respawn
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
var puzzles: Puzzles
var cctv: Cctv               # the atrium camera on the Operations monitor wall
var cut: PowerCut            # the cutscene when the power comes back

## Story steps. 1-12 walk through the ten puzzles (scripts/game/puzzles.gd); see refreshStep().
const ST_FUSES := 2
const ST_ROOF := 9
const ST_FLARE := 12
const ST_SURVIVE := 13
const ST_PAD := 14
# gasped when a sprint runs out of stamina (voiced: tools/elevenlabs/voice_lines.py, winded_*)
const WINDED := ["Can't… breathe…", "My legs… come on…", "Need… a second…", "Keep moving… keep moving…", "Too slow… it's faster than me…"]

const G0 := {
	"phase": "intro", "time": 0.0, "step": 0, "debug": false,
	"power": false, "elevatorOn": false, "radioDone": false, "inserted": 0,
	"camCooldown": 0.0, "paCooldown": 0.0, "windedT": 0.0, "wasWinded": false, "camInfo": "", "lionTrackT": 0.0,
	"surviveT": 0.0, "checkpoint": {}, "deathT": 0.0, "deaths": 0, "wonT": 0.0,
	"fuseFloors": [], "ambT": 8.0, "hasMap": false, "pro": {"stage": 0, "t": 0.0, "cage": false, "total": 0.0, "left": 110.0, "lunges": 0, "second": false, "saw": false},
	"consoleUnlock": false, "heliT": 0.0, "flareT": 0.0, "forceT": 0.0, "strainT": 0.0, "landT": 0.0,
	"heardFeed": false, "hungerSaid": 0, "yellT": 0.0, "yellN": 0, "triedEntrance": false, "meatHint": false, "opsSeen": false, "wentOut": false, "sawCordon": false, "inOps": false, "reachedRoof": false,
}
var G: Dictionary = G0.duplicate(true)   # the run's state (G0: how every run starts)
var pickups: Array = []
var _remainsNodes: Array = []            # blood pools left where it fed (freed on restart)
var _landedCans: Array = []              # thrown cans lying where they fell (freed on restart, B50)
var _remainsData: Array = []             # ...and where they are, for a save
var _hatchLid0 := 0.0                    # the hatch lid's closed angle
var _foodLeft: Array = []                # each food spot's scraps at closing time
## Lookups by floor and place, built once (P4: these used to scan every zone, door and pickup
## in the mall every frame).
var _zoneHash := SpatialHash.new(16.0)    # world.litZones, by reach
var _doorHash := SpatialHash.new(16.0)    # world.doors, by the reach of the "force it" prompt
var _pickupHash := SpatialHash.new(8.0)   # pickups, by the reach of "take it"
var _pickupsOn := {}                      # f -> pickups on that floor (the spin)
var _raising: Array = []                  # shutters still rolling up
var projectiles: Array = []
var rings: Array = []
var _ringMesh: Mesh = null
var _ringMat: Material = null
var thrownMeat: Array
var meatMats: Dictionary
var heli: Dictionary
var flare: Node3D
var flareLight: OmniLight3D
var stageLight: OmniLight3D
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
	rain = Rain.new()
	add_child(rain)
	rain.addSkylights(C.VOIDS, C.ROOF * C.H + 0.8)   # the glass top sits 0.77 m above the roof deck (WP)
	bolt = Lightning.new()
	add_child(bolt)
	quality.onChange = func(name): if hud: hud.toast("Graphics lowered to %s to keep the frame rate up (P to change)" % name)

	var t0 := Time.get_ticks_msec()
	FloorBuilder.ranged.clear(); FloorBuilder.setDrawDistance(FloorBuilder.VIS_END)   # static: the previous run's nodes are gone
	world = WorldBake.loadOrBuild(self)   # the baked mall (make bake), or built when that is stale
	# the escape puzzles' props: built now so their colliders go into the floors' collider sets
	puzzles = Puzzles.new(self)
	puzzles.buildProps(world)
	for B in world.floors: B.applyLayer()   # per-floor render layers for the lit-floor fill
	SaveGame.doorCount = world.doors.size()
	if world.get("city") != null: world.city.B.applyLayer(FloorBuilder.CITY_BIT)   # B26
	var t1 := Time.get_ticks_msec()
	world.litFloors = []
	for i in C.ROOF + 1: world.litFloors.append(false)
	world.hatchOpen = false
	for f in world.floors.size():
		var B: FloorBuilder = world.floors[f]
		var n: NavGrid
		if f == C.GROUND: n = NavGrid.new(-C.CITY_EXT - 1, -C.CITY_EXT - 1, C.CITY_EXT + 1, C.CITY_EXT + 1, 0.5)
		else: n = NavGrid.new(C.XMIN - 1, C.ZMIN - 1, C.XMAX + 1, C.ZMAX + 1, 0.5)
		# (colliders switched off, like the open lockable doors, don't block the way)
		n.build(B.colliders.filter(func(c): return not c.get("off", false)), B.navBlocks, Nav.LION_R, C.walkGround if f == C.GROUND else C.inFootprint)
		navs.append(n)
	for B in world.floors: floorColliders.append(ColliderSet.new(B.colliders))
	var exits: Array = []
	for d in world.doors:
		if d.get("exit", false):
			var dd: Dictionary = d
			exits.append({"x": d.x, "z": d.z, "n": d.n, "open": func(): return dd.broken})
	navs[C.GROUND].setRegions(func(x, z): return 2 if C.outdoors(x, z) else 1, exits)
	print("mall built in %d ms, nav grids in %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
	for z in world.litZones: _zoneHash.insert(z, z.f, z.x, z.z, z.r)
	for d in world.doors: _doorHash.insert(d, d.f, d.x, d.z, d.width / 2 + 1.9)
	for d in world.lockDoors: _lockHash.insert(d, d.f, d.x, d.z, d.width / 2 + 2.0)
	Geo._cache.clear()   # P15: ~18,000 primitives (14.5 MB) only the build looks up

	# ---------------------------------------------------------------- lights
	flashlight = gfx.flashlight
	spill = Gfx.point(0xffe8c8, 0, 5, 2); add_child(spill)
	heliSpot = Gfx.spot(0xffffff, 0, 80, 0.3, 0.4, 1); add_child(heliSpot)
	beam = gfx.beam
	pool = LightPool.new(self, world.lightSources)
	quality.pool = pool
	# the show stage's light, on its own circuit: the light pool lights it while you're on the ground
	# floor; from the galleries above, this lamp keeps the cage and the lion in view down the atrium
	for src in world.lightSources:
		if src.get("stage", false):
			stageLight = Gfx.point(src.color, src.intensity, src.distance)
			stageLight.position = Vector3(src.x, src.y, src.z)
			stageLight.light_cull_mask = FloorBuilder.layerBit(C.GROUND) | Lion.LIGHT_LAYER
			add_child(stageLight)
			# and the show's spotlight, hung high over the cage and pointing straight down into it, so
			# the lion stands out in its pool of light from the galleries above (and from below)
			var showSpot := Gfx.spot(0xffd8b0, 900.0, 40.0, 0.62, 0.5, 1.6)
			showSpot.light_cull_mask = FloorBuilder.layerBit(C.GROUND) | Lion.LIGHT_LAYER
			add_child(showSpot)
			Gfx.aim(showSpot, Vector3(src.x, C.GROUND * C.H + 17.0, src.z), Vector3(src.x, C.GROUND * C.H, src.z))

	# ---------------------------------------------------------------- systems
	input = GameInput.new(); add_child(input)
	audio = AudioEngine.new(); add_child(audio)
	music = Music.new(audio); add_child(music)
	hud = Hud.new(); add_child(hud)
	hud.speak = audio.speak; hud.stopSpeech = audio.stopSpeech
	# player settings (full screen, resolution, graphics, vsync); test runs keep their own window
	settings = Settings.new(quality); hud.settings = settings; settings.hud = hud
	if get_tree().current_scene == self:
		settings.apply()
		get_viewport().size_changed.connect(func(): settings.applyResolution())
	hud.buildMaps(world); hud.showMap = false
	player = Player.new(C.START)
	add_child(player.body)
	rig = CameraRig.new(camera, world)
	rig.colliderSets = floorColliders
	hud.mode(rig.mode)

	meatMats = {
		"tray": Mat.std({"color": 0xe8e4dc, "roughness": 0.8}),
		"meat": Mat.std({"color": 0x9a1e22, "roughness": 0.45, "emissive": 0x2a0000}),
		"fat": Mat.std({"color": 0xf0d8c8, "roughness": 0.6}),
	}
	lion = _newLion()
	_hatchLid0 = world.hatch.lid.rotation.x
	_foodLeft = world.foodSpots.map(func(sp): return sp.left)
	_placePickups()
	opsDoor = {"f": C.OPS.f, "x": C.OPS.door.x, "z": C.OPS.door.z}
	cctv = Cctv.new(); add_child(cctv); cctv.aim(world.cage)
	cut = PowerCut.new(self)
	heli = _makeHeli()
	flare = Node3D.new()
	flareLight = Gfx.point(0xff3020, 0, 26, 1.6); flare.add_child(flareLight)
	var fs := _glowSprite(0xff4020, 1.0); fs.pixel_size = 2.2 / 64.0; flare.add_child(fs)
	flare.visible = false; add_child(flare)

	input.onLockChange = func(locked): _onLockChange(locked)
	input.onFocusLost = func(): _onFocusLost()
	hud.onStart = func(): _start()
	hud.onResume = func(): input.lock()
	hud.onRetry = func(): respawn()
	hud.onRestart = func(): restartGame()
	music.theme("title")
	hud.onSave = func() -> String: return saveGame()
	hud.onLoad = func(): if not loadGame(): hud.toast("The saved game couldn't be loaded."); hud.refreshSaveButtons()
	# first frame: show the intro behind the overlay
	rig.update(player, 0.016)
	_finalize_textures.call_deferred()

## The lion (a new one on every restart: its hunt state, model and memory all start over).
func _newLion() -> Lion:
	var ln := Lion.new(self, world, navs, audio, music, {
		"onFirstSpotted": func():
			music.stinger()
			hud.say([["you", "It saw me. It <b>knows</b> I'm here."], ["you", "Break line of sight. Crouch. Stay out of the light."]]),
		"onKill": func(): startDeath(),
		"onMeatEaten": func(m): if is_instance_valid(m.mesh): m.mesh.queue_free(),
		"onRemains": func(o): _remains(o),
		"onCageStrike": func(kind, k): _cageStrike(kind, k),
		"onBatter": func(d): shakeLockDoor(d),
		"onFeed": func(l, _F):
			if G.heardFeed or player.floor != l.floor or l.dist > 45: return
			G.heardFeed = true
			later(2.5, func(): hud.say([["you", "That sound… tearing. Wet. It's <b>eating</b>."], ["you", "Whatever it found, it's busy with it. Now's my chance to slip past."]])),
	})
	ln.cageIn(world.cage)
	thrownMeat = ln.meats
	ln.lockDoors = world.lockDoors
	return ln

func _finalize_textures() -> void:
	for i in 3: await get_tree().process_frame
	await Tex.finalize()
	# relief maps are baked from the drawn textures, so only once they are all done
	if settings and settings.relief and is_inside_tree(): Gfx.enhanceMaterials(self)

## The nav search pool is static: drop this run's grids, or every restart leaks them.
func _exit_tree() -> void:
	NavGrid.releasePool()

## Delayed calls run on game time: they wait while paused and on the end screens, and a respawn
## drops the ones still pending (lines and sounds meant for the life that just ended).
var _timers: Array = []
func later(sec: float, fn: Callable) -> void:
	_timers.append({"t": sec, "sec": sec, "fn": fn})

## Something queued with later() that a save would lose: more than an echoing footstep or clank.
const SAVE_WAIT := 0.6
func pendingStory() -> bool:
	return _timers.any(func(tm): return tm.sec > SAVE_WAIT)

func _tickTimers(dt: float) -> void:
	if _timers.is_empty(): return
	var due: Array = []
	for i in range(_timers.size() - 1, -1, -1):
		var tm: Dictionary = _timers[i]
		tm.t -= dt
		if tm.t <= 0: due.append(tm.fn); _timers.remove_at(i)
	due.reverse()
	for fn in due:
		if fn.is_valid(): fn.call()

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

## Pickup materials, one of each for every pickup in the mall.
var _pickMats := {}
func _pickMat(name: String) -> StandardMaterial3D:
	if _pickMats.has(name): return _pickMats[name]
	var o := {}
	match name:
		"fuseGlass": o = {"color": 0x552200, "emissive": 0xff8a2a, "emissiveIntensity": 1.6, "roughness": 0.2}
		"fuseWire": o = {"color": 0xffe0a0, "emissive": 0xffc070, "emissiveIntensity": 2.5}
		"brass": o = {"color": 0xb08d57, "metalness": 0.9, "roughness": 0.3}
		"steel": o = {"color": 0xb8bcc2, "metalness": 0.9, "roughness": 0.3}
		"steelDark": o = {"color": 0x4a4d52, "metalness": 0.8, "roughness": 0.4}
		"cellSleeve": o = {"color": 0x0e2a14, "emissive": 0x4aff6a, "emissiveIntensity": 0.55, "roughness": 0.5}
		"cellBand": o = {"color": 0x101012, "roughness": 0.6}
		"torchBody": o = {"color": 0x202226, "metalness": 0.7, "roughness": 0.35}
		"torchGrip": o = {"color": 0x101114, "metalness": 0.4, "roughness": 0.7}
		"torchLens": o = {"color": 0xfff2c8, "emissive": 0xffe8a0, "emissiveIntensity": 1.2, "roughness": 0.1}
		"torchSwitch": o = {"color": 0xb03020, "roughness": 0.6}
		"nvgBody": o = {"color": 0x14160f, "roughness": 0.8}
		"nvgLens": o = {"color": 0x0a2a10, "emissive": 0x4aff6a, "emissiveIntensity": 0.9, "roughness": 0.1}
		"nvgStrap": o = {"color": 0x111111, "roughness": 0.9}
	_pickMats[name] = Mat.std(o)
	return _pickMats[name]

## A pickup's model: its parts merged into one mesh (a surface per material), built once per type.
var _pickMeshes := {}
func _pickupModel(type: String, parts: Array) -> MeshInstance3D:
	if not _pickMeshes.has(type):
		var byMat := {}
		for q in parts:
			# q[3]: a turn about z; q[4]: then about x (to point a cylinder forward)
			var t := Transform3D(Basis(Vector3(1, 0, 0), q[4] if q.size() > 4 else 0.0) * Basis(Vector3(0, 0, 1), q[3] if q.size() > 3 else 0.0), q[2])
			var g: Geo = (q[0] as Geo).transformed(t)
			if byMat.has(q[1]): (byMat[q[1]] as Geo).append_geo(g)
			else: byMat[q[1]] = g
		var am := ArrayMesh.new()
		for k in byMat:
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (byMat[k] as Geo).to_arrays(false))
			am.surface_set_material(am.get_surface_count() - 1, _pickMat(k))
		_pickMeshes[type] = am
	var m := MeshInstance3D.new()
	m.mesh = _pickMeshes[type]
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m

func makePickup(type: String, f: int, x: float, y: float, z: float) -> void:
	var g := Geo.group()
	var parts := []   # [geometry, material name, position, turn about z]: merged into one shared mesh per type
	if type == "fuse":   # a cartridge fuse: amber glass between brass caps with blade contacts
		parts.append([Geo.cylinder(0.04, 0.04, 0.15, 12), "fuseGlass", Vector3.ZERO, PI / 2])
		parts.append([Geo.cylinder(0.008, 0.008, 0.15, 6), "fuseWire", Vector3.ZERO, PI / 2])
		for sx in [-1.0, 1.0]:
			parts.append([Geo.cylinder(0.046, 0.046, 0.04, 12), "brass", Vector3(sx * 0.085, 0, 0), PI / 2])
			parts.append([Geo.cylinder(0.05, 0.05, 0.008, 12), "brass", Vector3(sx * 0.068, 0, 0), PI / 2])
			parts.append([Geo.box(0.045, 0.05, 0.006), "brass", Vector3(sx * 0.125, 0, 0)])
		var s := _glowSprite(0xff8a2a, 0.5); _sprite_scale(s, 0.8); g.add_child(s)
	elif type == "battery":   # a pair of cells in a green sleeve
		for sx in [-0.034, 0.034]:
			parts.append([Geo.cylinder(0.032, 0.032, 0.13, 12), "cellSleeve", Vector3(sx, 0, 0)])
			parts.append([Geo.cylinder(0.033, 0.033, 0.018, 12), "steelDark", Vector3(sx, -0.066, 0)])
			parts.append([Geo.cylinder(0.033, 0.033, 0.012, 12), "steel", Vector3(sx, 0.069, 0)])
			parts.append([Geo.cylinder(0.011, 0.011, 0.014, 8), "steel", Vector3(sx, 0.082, 0)])
		parts.append([Geo.box(0.138, 0.05, 0.068), "cellBand", Vector3(0, -0.01, 0)])
		var s := _glowSprite(0x6aff7a, 0.5); _sprite_scale(s, 0.5); g.add_child(s)
	elif type == "torch":   # a flashlight on its side: knurled body, flared head, lens, tail cap
		parts.append([Geo.cylinder(0.026, 0.026, 0.2, 12), "torchBody", Vector3(-0.03, 0, 0), PI / 2])
		parts.append([Geo.cylinder(0.028, 0.028, 0.07, 12), "torchGrip", Vector3(-0.04, 0, 0), PI / 2])
		parts.append([Geo.cylinder(0.026, 0.046, 0.06, 14), "torchBody", Vector3(0.1, 0, 0), PI / 2])
		parts.append([Geo.cylinder(0.048, 0.048, 0.04, 14), "torchGrip", Vector3(0.15, 0, 0), PI / 2])
		parts.append([Geo.cylinder(0.041, 0.041, 0.006, 14), "torchLens", Vector3(0.169, 0, 0), PI / 2])
		parts.append([Geo.cylinder(0.029, 0.029, 0.025, 12), "torchGrip", Vector3(-0.142, 0, 0), PI / 2])
		parts.append([Geo.box(0.03, 0.012, 0.014), "torchSwitch", Vector3(0.03, 0.028, 0)])
		var s := _glowSprite(0xffe8a0, 0.5); _sprite_scale(s, 0.7); s.position.x = 0.2; g.add_child(s)
	elif type == "nvg":   # night-vision goggles: a squat housing, two tubes with green-glinting lenses, a head strap
		parts.append([Geo.box(0.17, 0.06, 0.07), "nvgBody", Vector3(0, 0, -0.01)])
		for sx in [-0.045, 0.045]:
			parts.append([Geo.cylinder(0.028, 0.032, 0.09, 14), "nvgBody", Vector3(sx, 0, 0.07), 0.0, PI / 2])
			parts.append([Geo.cylinder(0.025, 0.025, 0.006, 14), "nvgLens", Vector3(sx, 0, 0.117), 0.0, PI / 2])
		parts.append([Geo.box(0.05, 0.03, 0.03), "nvgBody", Vector3(0, 0.04, -0.01)])
		parts.append([Geo.box(0.2, 0.012, 0.16), "nvgStrap", Vector3(0, -0.02, -0.11)])
		var s := _glowSprite(0x6aff7a, 0.45); _sprite_scale(s, 0.6); s.position.z = 0.12; g.add_child(s)
	elif type == "meat":
		var m := Models.node("food/meat-raw", {"w": 0.34}); m.position.y = -0.03; g.add_child(m)
		var s := _glowSprite(0xff6a5a, 0.22); _sprite_scale(s, 0.6); g.add_child(s)
	elif type == "note":
		var paper := Geo.mesh_node(Geo.box(0.16, 0.004, 0.11), Mat.std({"color": 0xe8e2d4, "roughness": 0.9, "emissive": 0x302a20}))
		paper.rotation.y = 0.4; g.add_child(paper)
		var s := _glowSprite(0xfff0c0, 0.3); _sprite_scale(s, 0.45); g.add_child(s)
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
	if not parts.is_empty(): g.add_child(_pickupModel(type, parts))
	g.position = Vector3(x, f * C.H + y + 0.1, z)
	add_child(g)
	var p := {"type": type, "f": f, "x": x, "z": z, "y": f * C.H + y + 0.1, "mesh": g, "taken": false}
	pickups.append(p)
	_pickupHash.insert(p, f, x, z, 1.6)
	if not _pickupsOn.has(f): _pickupsOn[f] = []
	if type != "map": _pickupsOn[f].append(p)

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
	# two flashlights on one table of every torch shop, along its length (into the shop)
	for t in world.torchShops:
		var tt: Dictionary = t.torchTable
		var inward := Vector2(t.x - t.door.x, t.z - t.door.z).normalized() * 0.4
		for k in [-1.0, 1.0]: makePickup("torch", t.f, tt.x + inward.x * k, tt.y, tt.z + inward.y * k)
		makePickup("battery", t.f, t.battery.x, t.battery.y, t.battery.z)
		# and the night-vision goggles on the other table, in the shop next to the cinema
		if t.f == C.TOP: makePickup("nvg", t.f, t.nvgTable.x, t.nvgTable.y, t.nvgTable.z)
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
	# the torn safe combination: three scraps on three floors (not the fuse floors when possible)
	puzzles.placeNotes(stores, G.fuseFloors)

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
	_remainsNodes.append(g)
	_remainsData.append({"f": o.f, "x": o.x, "z": o.z, "big": big})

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
## Y: you shout. As loud as anything you can do: it carries a long way and to the floors above and
## below (the lion may not work out which floor, Lion.hearNoise), so it's how you draw the lion away
## from where it is, toward you. Near the cage it works it up against the door, like any noise.
const YELL_RADIUS := 60.0
## The shout fits the moment (clips in assets/audio/voice/yell, from the audition): scared when it's
## threatening you (charging, circling you, stalking you close, or just right there); a hard "HEY!
## HEY!" when it's watching you from a distance, caged near you, or circling under you from another floor; a plain "HEY!" / "OI!" to call it from far off.
const YELLS := {"scared": ["scared_1", "scared_2", "scared_3", "scared_4"], "confront": ["confront_1", "confront_2", "confront_3"], "calm": ["calm_1", "calm_2"]}
func yellMood() -> String:
	var L = lion
	var same: bool = L.cage == null and L.floor == player.floor
	var d: float = U.hypot(L.pos.x - player.pos.x, L.pos.z - player.pos.z)
	if same and (L.state in [Lion.ST.CHARGE, Lion.ST.KILL, Lion.ST.MENACE] or d < 8.0 or (L.state == Lion.ST.STALK and d < 25.0)): return "scared"
	if (same and L.vis > 0 and d < 40.0) or (L.cage != null and d < 15.0) or \
		(L.state == Lion.ST.INVESTIGATE and L.investigate != null and L.investigate.get("circle", false)): return "confront"
	return "calm"
var _yellLast := {}
func yell() -> void:
	if G.time < G.yellT: return
	G.yellT = G.time + 3.0
	var mood := yellMood()
	var pool: Array = YELLS[mood]
	var k: int = (int(_yellLast.get(mood, -1)) + 1 + randi() % maxi(1, pool.size() - 1)) % pool.size()   # never the same twice running
	_yellLast[mood] = k; G.yellN += 1
	audio.yell(pool[k])
	rig.addShake(0.05)
	emitNoise(player.floor, player.pos.x, player.pos.z, YELL_RADIUS)

func emitNoise(f: int, x: float, z: float, radius: float) -> void:
	lion.hearNoise(f, x, z, radius)
	if rig.mode == "top" and f == player.floor:
		# one mesh and one material for every ring; each fades with its own transparency
		if _ringMesh == null:
			_ringMesh = Geo.ring(0.92, 1, 40).mesh()
			_ringMat = Mat.basic({"color": 0xffffff, "transparent": true, "opacity": 0.4, "depthWrite": false})
		var m := MeshInstance3D.new()
		m.mesh = _ringMesh; m.material_override = _ringMat; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	_throw(meatMesh(), true, 9, 8, 3, 14, 0.02, 0.35, 0.05)

func throwCan() -> void:
	if player.cans <= 0: hud.toast("No cans left. Look in the open stores."); return
	player.cans -= 1
	_throw(Geo.mesh_node(Geo.cylinder(0.035, 0.035, 0.12, 8), Mat.std({"color": 0xaa2222, "metalness": 0.7, "roughness": 0.4})), false, 11, 10, 4, 18, 0.06, 0.3, 0.045)

## Throw mesh where you look: reach metres, plus up for each unit you look upward (clamped to
## minD..maxD, cut short by a wall, _throwDist), landing y above your floor; the flight takes dur0 + dist * durK s.
func _throw(mesh: Node3D, meat: bool, reach: float, up: float, minD: float, maxD: float, y: float, dur0: float, durK: float) -> void:
	var dir := player.lookDir()
	var hl := Vector2(dir.x, dir.z).length()
	if hl == 0: hl = 1
	var dist := _throwDist(clampf(reach + dir.y * up, minD, maxD), dir, hl)
	var eye := player.eye()
	var end := Vector3(player.pos.x + (dir.x / hl) * dist, player.floor * C.H + y, player.pos.z + (dir.z / hl) * dist)
	mesh.position = eye; add_child(mesh)
	projectiles.append({"mesh": mesh, "start": eye, "end": end, "t": 0.0, "dur": dur0 + dist * durK, "dist": dist, "f": player.floor, "meat": meat})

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
			_landedCans.append(m)
			projectiles.remove_at(i)

# ------------------------------------------------------------------ helicopter (finale)
const HELI_SRC := "res://assets/models/vehicles/helicopter.glb"
const HELI_SCALE := 2.7   # the model is 4.6 long: a 12.5 m light rescue helicopter, 9.5 m rotor
## The rescue helicopter (CC0 model, assets/models/CREDITS.md): the group's origin is 1.8 m above
## the skids, its nose points to -x (it flies in from the east). The main and tail rotors turn.
func _makeHeli() -> Dictionary:
	var g := Geo.group()
	var dark := Mat.std({"color": 0x1c2026, "roughness": 0.6, "metalness": 0.4})
	var rotor: Node3D = null
	var res = load(HELI_SRC)
	if res:
		var m: Node3D = res.instantiate()
		m.scale = Vector3.ONE * HELI_SCALE
		m.rotation.y = -PI / 2                       # glTF nose is +z
		m.position = Vector3(0.8, -1.8 - 0.075 * HELI_SCALE, 0)   # skids on the pad, cabin over the centre
		g.add_child(m)
		rotor = m.find_child("Rotor", true, false)
		for n in m.find_children("*", "MeshInstance3D", true, false): Geo.set_cast(n)
		# tail rotor on the left of the fin, position lights, a lit cabin
		var tail := Geo.group(); tail.position = Vector3(0.12, 1.02, -2.95)
		for a in [0.0, PI / 2]:
			var bl := Geo.mesh_node(Geo.box(0.012, 0.62, 0.05), dark); bl.rotation.x = a; tail.add_child(bl)
		m.add_child(tail); g.set_meta("tail", tail)
		for q in [[0xff2a2a, Vector3(0.42, 0.62, 0.3)], [0x2aff5a, Vector3(-0.42, 0.62, 0.3)], [0xffffff, Vector3(0, 0.95, -3.1)]]:
			var sp := _glowSprite(q[0], 1.0); _sprite_scale(sp, 0.9); sp.position = q[1]; m.add_child(sp)
	else:   # the model is missing: the old stand-in, so the finale still plays
		var body := Geo.mesh_node(Geo.capsule(1.3, 3.2, 6, 12), dark); body.rotation.z = PI / 2; g.add_child(body)
	if rotor == null:
		rotor = Geo.mesh_node(Geo.box(11, 0.05, 0.3), dark); rotor.position.y = 1.6; g.add_child(rotor)
	var blink := _glowSprite(0xff3030, 1.0); _sprite_scale(blink, 2.5); blink.position = Vector3(8.6, 2.1, 0); g.add_child(blink)
	g.visible = false; add_child(g)
	return {"g": g, "rotor": rotor, "blink": blink, "sound": null}

# ------------------------------------------------------------------ story
func setStep(s: int) -> void:
	G.step = s
	if s == 1: G.checkpoint = C.START.duplicate()

func objectiveText() -> String:
	match G.step:
		0: return "Find a way out. Try the <b>main entrance</b> — Ground Floor, west end."
		2:
			var left: int = 3 - G.inserted - player.fuses
			if left > 0:
				var fl := ", ".join(G.fuseFloors.map(func(f): return C.FLOOR_SHORT[f]))
				return "Find <b>%d breaker fuse%s</b> in the open stores (kits logged on floors %s).%s" % [left, "s" if left > 1 else "", fl, " Then install them at the breaker box in Ops." if player.fuses else ""]
			return "Install the fuses in the <b>breaker box</b> — Operations Room, Level 2."
		ST_ROOF: return "Climb the <b>service ladder</b> to the roof — %s, east wing (north side), by the East Court." % C.FLOOR_NAME[C.TOP]
		ST_SURVIVE: return "Survive until the helicopter lands."
		ST_PAD: return "<b>Get to the helipad!</b>"
	return puzzles.objective(G.step)

## The step follows from what is solved, so puzzles done early (a login before the power is back,
## say) are simply skipped. Steps 0 (the main doors) and 13-14 (the finale) are set by events.
func refreshStep() -> void:
	if G.step < 1 or G.step >= ST_SURVIVE: return
	var s: Dictionary = puzzles.solved
	var n := ST_FLARE
	if not s.door: n = 1
	elif G.inserted < 3: n = ST_FUSES
	elif not s.breaker: n = 3
	elif not s.login: n = 4
	elif not s.radio: n = 5
	elif not s.safe: n = 6
	elif not s.pump: n = 7
	elif not s.hatch: n = 8
	elif not G.reachedRoof: n = ST_ROOF
	elif not s.wires: n = 10
	elif not s.beacon: n = 11
	G.step = n

func markers() -> Array:
	var m: Array = []
	match G.step:
		0: m.append({"f": C.GROUND, "x": C.ENTRANCE.x, "z": 0.0, "label": "Exit", "primary": true})
		2:
			for p in pickups:
				if p.type == "fuse" and not p.taken: m.append({"f": p.f, "x": p.x, "z": p.z, "label": "Fuse", "primary": not player.fuses})
			if player.fuses: m.append({"f": C.OPS.f, "x": C.OPS.breaker.x, "z": C.OPS.breaker.z, "label": "Breaker", "primary": true, "color": "#7fd0ff"})
		ST_SURVIVE, ST_PAD:
			m.append({"f": C.ROOF, "x": C.HELIPAD.x, "z": C.HELIPAD.z, "label": "Helipad", "primary": true})
		_: m.append_array(puzzles.markers(G.step))
	if G.step >= 7:   # the service ladder up to the roof
		for f in range(C.GROUND, C.FLOORS): m.append({"f": f, "x": C.LADDER.x, "z": C.LADDER.spotZ, "label": "Ladder", "primary": G.step == ST_ROOF and f == C.FLOORS - 1})
	for t in world.torchShops: m.append({"f": t.f, "x": t.door.x, "z": t.door.z, "label": "Torch", "color": "#ffe08a"})
	for p in pickups:
		if p.type == "meat" and not p.taken: m.append({"f": p.f, "x": p.x, "z": p.z, "label": "Meat", "color": "#ff7a6a"})
	return m

# ------------------------------------------------------------------ interactions
func nearXZ(f: int, x: float, z: float, r: float) -> bool:
	return player.floor == f and player.ramp == null and U.hypot(player.pos.x - x, player.pos.z - z) < r

func currentInteraction():
	if player.scripted: return null
	for p in _pickupHash.at(player.floor, player.pos.x, player.pos.z):
		if p.taken or p.f != player.floor: continue
		if U.hypot(player.pos.x - p.x, player.pos.z - p.z) < 1.6:
			var name: String = {"note": "the scrap of paper", "fuse": "breaker fuse", "battery": "flashlight battery", "can": "empty can", "map": "the evacuation map off the wall", "torch": "a new flashlight" if player.hasTorch else "a flashlight", "meat": "the raw meat", "nvg": "the night-vision goggles"}.get(p.type, p.type)
			var pp: Dictionary = p
			return {"text": "<kbd>E</kbd> Take %s" % name, "e": func(): takePickup(pp)}
	var pz = puzzles.interaction()
	if pz: return pz
	var food = nearFood()
	if food:
		if food.has("name"): return {"text": "<kbd>E</kbd> Eat the leftovers", "e": func(): eatAt(food)}
		return {"text": "<kbd>E</kbd> Smash the vending machine for a snack <small>(loud)</small>", "e": func(): eatAt(food)}
	var ld = nearLockDoor()
	if ld:
		var inside: bool = _lockSide(ld) < 0
		if ld.locked: return {"text": "<kbd>E</kbd> Unlock the door" if inside else "Locked from the inside", "e": (func(): toggleLockDoor(ld)) if inside else null}
		if inside: return {"text": "<kbd>E</kbd> Shut and lock the door", "e": func(): toggleLockDoor(ld)}
	var door = nearDoor()
	if door:
		if door.type == "glass" and door.get("smash", false): return {"text": "<kbd>E</kbd> Smash the shop window <small>(loud)</small>", "e": func(): smashGlass(door)}
		if door.type == "glass": return {"text": "<kbd>E</kbd> Try to break the glass door", "e": func(): tryExitGlass(door)}
		var pct := roundi(100 * G.forceT / FORCE_TIME)
		return {"text": ("Forcing the shutter… %d%%" % pct) if G.forceT > 0 else "Hold <kbd>E</kbd> to force the shutter up <small>(loud)</small>", "hold": door}
	if G.step == 0 and nearXZ(C.GROUND, C.ENTRANCE.x, 0, 2.6): return {"text": "<kbd>E</kbd> Try the main doors", "e": tryEntrance}
	if nearXZ(C.OPS.f, C.OPS.console.x, C.OPS.console.z, 1.7): return {"text": "<kbd>E</kbd> Use the operations console", "e": openConsole}
	if nearXZ(C.OPS.f, C.OPS.breaker.x, C.OPS.breaker.z, 1.7):
		if player.fuses > 0: return {"text": "<kbd>E</kbd> Install %d fuse%s" % [player.fuses, "s" if player.fuses > 1 else ""], "e": installFuses}
		if G.inserted >= 3 and not puzzles.solved.breaker: return {"text": "<kbd>E</kbd> Reset the tripped breakers", "e": func(): puzzles.openPuzzle("breaker")}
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
	if G.step == ST_FLARE and puzzles.hasFlare and nearXZ(C.ROOF, C.HELIPAD.x, C.HELIPAD.z, 3.5): return {"text": "<kbd>E</kbd> Fire the signal flare", "e": fireFlare}
	return null

# ------------------------------------------------------------------ hunger
## Food for you: vending machines (smash the glass: loud) and the scraps left in a few kitchens
## (world.foodSpots, which the lion forages too). Hungry, you get weak (Player.weakness).
const EAT := {"vending": 0.45, "scraps": 0.3}
func nearFood():
	if player.hunger < 0.08: return null
	for v in world.vendings:
		if v.left > 0 and v.f == player.floor and U.hypot(player.pos.x - v.x, player.pos.z - v.z) < 1.3: return v
	for sp in world.foodSpots:
		if sp.left > 0 and sp.f == player.floor and U.hypot(player.pos.x - sp.x, player.pos.z - sp.z) < 1.6: return sp
	return null

func eatAt(food: Dictionary) -> void:
	food.left -= 1
	var pos := {"x": food.x, "y": food.f * C.H + 1.1, "z": food.z}
	if food.has("name"):   # kitchen scraps: quiet
		player.hunger = maxf(0.0, player.hunger - EAT.scraps); emitNoise(food.f, food.x, food.z, 4)
		hud.toast("You ate what was left")
	else:
		audio.glassBreak(pos, true); emitNoise(food.f, food.x, food.z, 24); rig.addShake(0.12)
		player.hunger = maxf(0.0, player.hunger - EAT.vending)
		hud.toast("Chocolate, crisps, an energy drink")
	if player.hunger < 0.45: G.hungerSaid = 0   # fed: the lines can come again later

## Lines as hunger bites (once each, until you eat).
func updateHunger() -> void:
	var h: float = player.hunger
	if h >= 0.5 and G.hungerSaid < 1:
		G.hungerSaid = 1; hud.say([["you", "My stomach's in knots. I haven't eaten since lunch."], ["you", "There were vending machines along the corridors…"]])
	elif h >= 0.8 and G.hungerSaid < 2:
		G.hungerSaid = 2; hud.say([["you", "I'm shaking. I can barely run any more."], ["you", "I need to eat something. Anything."]])

# ------------------------------------------------------------------ doors you lock from inside
## Restrooms and staff storerooms have doors you can shut and lock from the inside (world.lockDoors,
## WP.lockDoor). Locked, the doorway is solid: the lion can't get in, can't reach you through it
## and can't see you; it can still smell you (less well) and hear you. It batters at the door for a
## while and gives up (Lion._batter).
var _lockHash := SpatialHash.new(16.0)
func _lockSide(d: Dictionary) -> float: return (player.pos.x - d.x) * d.n.x + (player.pos.z - d.z) * d.n.z   # > 0 corridor side
func nearLockDoor():
	for d in _lockHash.at(player.floor, player.pos.x, player.pos.z):
		if d.f != player.floor: continue
		var along: float = (player.pos.x - d.x) * d.t.x + (player.pos.z - d.z) * d.t.z
		var side := _lockSide(d)
		if absf(along) < d.width / 2 + 0.4 and absf(side) < 1.8 and absf(side) > 0.35: return d
	return null

func toggleLockDoor(d: Dictionary) -> void:
	if not d.locked and lion.cage == null and lion.floor == d.f and U.hypot(lion.pos.x - d.x, lion.pos.z - d.z) < 1.6:
		hud.toast("It's in the doorway!"); return
	d.locked = not d.locked
	d.col.off = not d.locked
	rebuildNav(d.f, d.col)
	var pos := {"x": d.x, "y": d.f * C.H + 1.1, "z": d.z}
	audio.clank(pos, 0.45 if d.locked else 0.3); emitNoise(d.f, d.x, d.z, 6)
	if d.locked: hud.toast("Door locked")
	if d.locked: lion.onDoorLocked(d)

func updateLockDoors(dt: float) -> void:
	for d in world.lockDoors:
		var want := 1.0 if d.locked else 0.0
		if is_equal_approx(d.k, want) and d.shake <= 0.0: continue
		d.k = U.approach(d.k, want, dt * 3.0)
		d.shake = maxf(0.0, d.shake - dt)
		var e: float = 1.0 - pow(1.0 - d.k, 3)
		d.hinge.rotation.y = lerpf(d.openYaw, d.closedYaw, e) + sin(G.time * 70.0) * 0.025 * d.shake

## The lion slams into a locked door: it shudders on its hinges.
func shakeLockDoor(d: Dictionary, k := 0.35) -> void:
	d.shake = maxf(d.shake, k)
	audio.thud({"x": d.x, "y": d.f * C.H + 1.2, "z": d.z}, 0.8); rig.addShake(0.15 if player.floor == d.f and U.hypot(player.pos.x - d.x, player.pos.z - d.z) < 8 else 0.0)

# ------------------------------------------------------------------ breaking into stores
func nearDoor():
	for d in _doorHash.at(player.floor, player.pos.x, player.pos.z):
		if d.broken or d.f != player.floor: continue
		var rx: float = player.pos.x - d.x
		var rz: float = player.pos.z - d.z
		if absf(rx * d.n.x + rz * d.n.z) < 1.7 and absf(rx * d.t.x + rz * d.t.z) < d.width / 2 + 0.2: return d
	return null

## The emergency exits are thick safety glass: no way out through them.
func tryExitGlass(d: Dictionary) -> void:
	audio.thud({"x": d.x, "y": d.f * C.H + 1.2, "z": d.z}, 0.7)
	emitNoise(d.f, d.x, d.z, 12)
	rig.addShake(0.12)
	hud.say([["you", "These door glasses are too thick to break."]])

## A torch shop's glass is ordinary shop glass: it shatters, loud, and you can step through.
func smashGlass(d: Dictionary) -> void:
	if d.broken: return
	d.broken = true; d.hidden = true; d.collider.off = true
	world.applyDoor.call(d)
	var pos := {"x": d.x, "y": d.f * C.H + 1.2, "z": d.z}
	audio.glassBreak(pos); emitNoise(d.f, d.x, d.z, 28); rig.addShake(0.2)
	rebuildNav(d.f, d.collider)
	if not player.hasTorch: hud.say([["you", "Sorry. Emergency."]])

## A collider on floor f was switched off: redo the nav cells around it (or the whole floor).
func rebuildNav(f: int, c: Dictionary = {}) -> void:
	if c.is_empty(): navs[f].rebuild(world.floors[f].colliders, world.floors[f].navBlocks, Nav.LION_R)
	else: navs[f].rebuildAround(floorColliders[f], world.floors[f].navBlocks, Nav.LION_R, c)

func breakDoor(d: Dictionary) -> void:
	if d.broken: return
	d.broken = true; d.collider.off = true
	# only shutters break (exit glass is too thick: tryExitGlass)
	var pos := {"x": d.x, "y": d.f * C.H + 1.5, "z": d.z}
	d.raise = 0.0; _raising.append(d); audio.shutterOpen(pos); emitNoise(d.f, d.x, d.z, 32)
	rebuildNav(d.f, d.collider)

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
	for i in range(_raising.size() - 1, -1, -1):
		var d: Dictionary = _raising[i]
		d.raise = minf(1, d.raise + dt * 1.8)
		d.lift = 2.4 * (1 - pow(1 - d.raise, 3)); world.applyDoor.call(d)
		if d.raise >= 1: _raising.remove_at(i)

func takePickup(p: Dictionary) -> void:
	p.taken = true; p.mesh.queue_free(); hud.ui("pickup")
	emitNoise(p.f, p.x, p.z, 4)
	match p.type:
		"fuse":
			player.fuses += 1
			hud.toast("Breaker fuse")
			if G.step < 2: hud.say([["you", "A breaker fuse… This could get the power back. The breakers must be in Operations."]])
		"battery": player.battery = minf(1, player.battery + 0.6); hud.toast("Flashlight battery +60%")
		"torch":
			var first: bool = not player.hasTorch
			player.hasTorch = true; player.battery = 1.0; player.flashlight = true
			if first:
				hud.toast("Flashlight — press F to switch it on and off")
				hud.say([["you", "Light. Thank God."], ["you", "Batteries don't last forever. Use it when I need it."]])
			else:
				hud.toast("New flashlight — battery 100%")
				hud.say([["you", "A fresh one. Full charge. Bright."]])
		"nvg":
			player.hasNvg = true
			hud.toast("Night-vision goggles — press N to put them on (they share the flashlight's battery)")
			hud.say([["you", "Night vision… Now I see it before it sees me."], ["you", "No light to give me away, either."]])
		"map":
			G.hasMap = true; hud.showMap = true; hud.mapMode = "mini"   # B38
			hud.toast("Now you can use the M key to use the map")
			hud.say([["you", "Evacuation plan. Every floor, every exit. Finally I know where I am."]])
		"meat":
			player.meat += 1
			hud.toast("Raw meat — press G to throw it")
			if not G.meatHint:
				G.meatHint = true
				hud.say([["you", "Raw meat. Still cold."], ["you", "If that thing is as hungry as it sounds, it would follow this smell anywhere. Throw it, then go the other way."]])
		"note": puzzles.takeNote(p.piece)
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
	if f == C.ROOF and not G.reachedRoof:
		G.reachedRoof = true; refreshStep()
		G.checkpoint = {"f": C.TOP, "x": C.LADDER.x, "z": C.LADDER.spotZ + 1, "yaw": PI}
		hud.say([["you", "Fresh air. City lights everywhere… and no one can hear me."], ["you", "The helipad is at the east end. Lights, beacon, flare."]])

# ---- the building's state on show: one place that turns world.hatchOpen, G.inserted and
# world.litFloors into lamps, lids and fixtures (the puzzles, a restart and a load all use it)
func _showHatch() -> void:
	_setLamp(world.hatch.lampMat, 0x22ff66 if world.hatchOpen else 0xff2a1a)
	world.hatch.lid.rotation.x = -1.9 if world.hatchOpen else _hatchLid0
func _showBreakers() -> void:
	for i in world.breakerLamps.size(): _setLamp(world.breakerLamps[i], 0x22ff66 if i < G.inserted else 0xff2a1a)
func _showFixtures(f: int) -> void:
	if f < world.M.fixtures.size(): world.M.fixtures[f].emission_energy_multiplier = 0.8 if world.litFloors[f] else 0.0
func _showWorldState() -> void:
	_showHatch(); _showBreakers()
	for f in world.litFloors.size(): _showFixtures(f)

func installFuses() -> void:
	G.inserted += player.fuses; player.fuses = 0
	audio.clank({"x": C.OPS.breaker.x, "y": 2 * C.H + 1.5, "z": C.OPS.breaker.z}, 0.6)
	_showBreakers()
	if G.inserted >= 3:
		refreshStep()
		hud.say([["you", "All three in. Still dark."], ["you", "The breakers have tripped all over the board. I have to reset them."]])
		later(0.2, func(): if G.phase == "playing" and not puzzles.solved.breaker and nearXZ(C.OPS.f, C.OPS.breaker.x, C.OPS.breaker.z, 1.7): puzzles.openPuzzle("breaker"))
	else: hud.say([["you", "%d of 3. Need %d more." % [G.inserted, 3 - G.inserted]]])

func powerOn() -> void:
	G.power = true; G.elevatorOn = true
	audio.powerUp(); music.stinger("good")
	rig.addShake(0.5)
	refreshStep(); G.checkpoint = {"f": C.OPS.f, "x": C.OPS.inside.x, "z": C.OPS.inside.z, "yaw": 0.0}
	lion.aggression = minf(1, lion.aggression + 0.25); lion.knows = true
	cctv.powered = true
	if cut.start(): return   # in Operations: you watch the cage open on the security monitor (power_cut.gd)
	endPrologue()
	later(2.6, func(): lion.roarCall(1.3, true))
	hud.say([["you", "Power's back! The console is fully online."], ["you", "…and that roar. It heard the generators kick in. It's angry now."], ["sys", "New: floor lights, elevator and the radio are available at the console."]])

# ------------------------------------------------------------------ console
func consoleState() -> Dictionary:
	return {"power": G.power, "camCooldown": G.camCooldown, "paCooldown": G.paCooldown, "camInfo": G.camInfo,
		"lit": world.litFloors, "elevator": G.elevatorOn, "hatch": world.hatchOpen, "radioDone": G.radioDone}

func openConsole() -> void:
	if not puzzles.solved.login: puzzles.openPuzzle("login"); return
	G.phase = "console"; G.consoleUnlock = true
	input.unlock(); player.frozen = true
	hud.openConsole(consoleState(), consoleAction)
	if G.step == 2 and G.inserted == 0 and not G.opsSeen: G.opsSeen = true

func closeConsole(relock: bool = true) -> void:
	hud.closeConsole(); hud.puzzle.close(); player.frozen = false
	G.phase = "playing"
	if relock: input.lock()

func consoleAction(act: String) -> void:
	hud.ui("select")
	if act == "cams":
		G.camCooldown = 40.0; G.lionTrackT = 18.0
		G.camInfo = "Movement: <b>%s</b>, %s. (Shown on your map for 18s.)" % [C.FLOOR_NAME[lion.floor], C.areaName(lion.pos.x, lion.pos.z)]
	elif act.begins_with("pa"):
		var f := int(act.substr(2))
		G.paCooldown = 35.0
		audio.paAnnounce({"x": 0.0, "y": f * C.H + 4, "z": 6.0})
		later(0.4, func(): emitNoise(f, 0, 6, 90))
		G.camInfo = "Announcement playing on %s." % C.FLOOR_NAME[f]
	elif act.begins_with("light"):
		var f := int(act.substr(5))
		world.litFloors[f] = not world.litFloors[f]
		_showFixtures(f)
		if world.litFloors[f]:
			audio.clank({"x": 0.0, "y": f * C.H + 5, "z": 0.0}, 0.4); lion.lightsOn(f, world.litFloors)
	elif act == "elev": G.elevatorOn = not G.elevatorOn
	elif act == "radio":
		if not puzzles.solved.radio: puzzles.openPuzzle("radio"); return
	hud.renderConsole(consoleState())

# ------------------------------------------------------------------ escape puzzles (scripts/game/puzzles.gd)
## Show a puzzle panel: the mouse is freed like at the console, and the lion keeps moving.
func openPuzzlePanel(d: Dictionary) -> void:
	if G.phase != "console":
		G.phase = "console"; G.consoleUnlock = true
		input.unlock(); player.frozen = true
	hud.closeConsole()
	hud.puzzle.open(d)

func puzzleSolved(id: String) -> void:
	if puzzles.solved[id]: return
	puzzles.solved[id] = true
	puzzles._setLamp(id, true)
	# the panel reports a solve 0.9 s late: by then you may have stepped away, been caught or
	# paused. The solve still counts; only close the panel if it is still this puzzle's.
	if hud.puzzleOpen and hud.puzzle.def.get("id", "") == id: closeConsole()
	if not audio.suspended: hud.ui("success"); music.stinger("good")   # not over the pause screen
	var n := puzzles.count()
	hud.toast("Puzzle %d of 10 solved" % n)
	match id:
		"door":
			puzzles.door.collider.off = true; rebuildNav(C.OPS.f, puzzles.door.collider)
			audio.clank({"x": puzzles.DOOR.x, "y": C.OPS.f * C.H + 1.2, "z": puzzles.DOOR.z}, 0.5)
			hud.say([["you", "Green light. The bolt slides back."]])
		"breaker": powerOn()
		"login":
			hud.say([["sys", "Supervisor session open."]])
			if G.phase == "playing" and nearXZ(C.OPS.f, C.OPS.console.x, C.OPS.console.z, 1.7): openConsole()
		"radio":
			G.radioDone = true
			hud.clearSubs()
			hud.say([
				["radio", "Emergency services, go ahead.", 2.5],
				["you", "I'm trapped inside the Halvorsen Galleria. Everything's locked. There's a lion loose in here. A real lion.", 4.5],
				["radio", "…Copy. We had a report from the show organizers. Ground units can't get through the lockdown shutters.", 4.5],
				["radio", "We're sending a helicopter, but the pilot won't put down on a dark roof.", 4],
				["radio", "Get the helipad lights on and set the landing beacon to channel %d. Then fire a flare so he can see you." % puzzles.data.channel, 5],
				["radio", "Your roof hatch is hydraulic, with a keycard lock. Security keeps the keycards in the safe in that room.", 5],
				["radio", "And keep moving. Do not let it corner you.", 3],
			])
		"safe":
			puzzles.hasCard = true
			audio.clank({"x": puzzles.SAFE.x, "y": C.OPS.f * C.H + 0.6, "z": puzzles.SAFE.z}, 0.4)
			hud.say([["you", "Cash bags, a logbook… and a keycard. ROOF ACCESS."], ["you", "The hatch is at the top of the service ladder, %s, east wing." % C.FLOOR_NAME[C.TOP]]])
		"pump":
			G.checkpoint = {"f": C.TOP, "x": C.LADDER.x, "z": C.LADDER.spotZ + 1.5, "yaw": PI}
			audio.hum({"x": puzzles.PUMP.x, "y": C.TOP * C.H + 1.5, "z": puzzles.PUMP.z}, 3.0)
			emitNoise(C.TOP, puzzles.PUMP.x, puzzles.PUMP.z, 14)
			hud.say([["you", "The pump's running. Pressure's up."], ["you", "Now the lock."] if not puzzles.solved.hatch else ["you", "Up the ladder."]])
		"hatch":
			world.hatchOpen = true; _showHatch()
			audio.clank({"x": C.LADDER.x, "y": C.ROOF * C.H, "z": C.LADDER.z}, 0.7)
			emitNoise(C.TOP, C.LADDER.x, C.LADDER.spotZ, 18)
			hud.say([["you", "Hydraulics hiss. The hatch swings open."], ["you", "The roof. Go."]])
		"wires":
			puzzles.padLightsOn = true
			hud.say([["you", "The pad lights come up. He'll see the roof now."], ["you", "The beacon next. Channel %d." % puzzles.data.channel]])
		"beacon":
			hud.say([["radio", "Beacon received, channel %d. We're inbound." % puzzles.data.channel, 3.5], ["radio", "Fire the flare when you're on the pad. The flares are in the red locker.", 4]])
		"flare":
			puzzles.hasFlare = true
			hud.say([["you", "Flares. Real ones."], ["you", "Onto the pad, and light it."]])
	refreshStep()

## A wrong try. Some are loud, and the lion hears loud.
func puzzleWrong(_id: String, kind: String) -> void:
	var pos := {"x": player.pos.x, "y": player.pos.y + 1.4, "z": player.pos.z}
	hud.ui("fail")
	match kind:
		"buzz":
			audio.clank(pos, 0.45); emitNoise(player.floor, player.pos.x, player.pos.z, 16)
		"alarm":
			audio.clank(pos, 0.9); later(0.25, func(): audio.clank(pos, 0.9)); later(0.5, func(): audio.clank(pos, 0.9))
			emitNoise(player.floor, player.pos.x, player.pos.z, 36)
			hud.say([["you", "No, no, no — that alarm. It heard that."]])
		"spark":
			audio.thud(pos, 0.5); rig.addShake(0.12); emitNoise(player.floor, player.pos.x, player.pos.z, 10)
		"clunk": audio.clank(pos, 0.2)
		_: pass   # the fail sound (hud.ui) is enough

# ------------------------------------------------------------------ finale
func fireFlare() -> void:
	setStep(ST_SURVIVE); G.surviveT = 100.0; G.flareT = 0.0
	G.checkpoint = {"f": C.ROOF, "x": C.HELIPAD.x - 8, "z": 0.0, "yaw": PI / 2}
	audio.flare({"x": C.HELIPAD.x, "y": C.ROOF * C.H + 1, "z": C.HELIPAD.z})
	_setLamp(world.helipadLamps, 0x33ff66)
	flare.visible = true; flare.position = Vector3(C.HELIPAD.x, C.ROOF * C.H + 0.3, C.HELIPAD.z)
	emitNoise(C.ROOF, C.HELIPAD.x, C.HELIPAD.z, 30)
	lion.allowRoof = true
	hud.say([["radio", "We see your flare! ETA a minute and a half. Hold on.", 3.5]])
	later(9.0, func():
		if G.step < ST_SURVIVE: return
		lion.forceHunt(player)
		audio.scratch({"x": C.XMAX, "y": C.ROOF * C.H - 3, "z": 0.0}, 0.8)
		hud.say([["you", "Scratching… on the outside wall. It's climbing."], ["you", "Lions can climb. Of course lions can climb."]]))

# ------------------------------------------------------------------ prologue
# The lion starts locked in the "Wild Nights" show cage in the atrium: pacing, starving, furious.
# The cage door is on the show's electric lock: it holds while the mall is dark, however hard the
# lion throws itself at the bars. It only lets go when the power grid comes back on (powerOn).
## watched: the power-on cutscene is showing it (the gate swings as the lion hits it, and the
## cutscene has your lines); otherwise the gate is simply open and you hear it from wherever you are.
func endPrologue(watched := false) -> void:
	if G.pro.stage >= 9: return
	G.pro.stage = 9
	var c: Dictionary = world.cage
	c.col.off = true; rebuildNav(c.f, c.col)
	var q := _gatePos()
	audio.lionOccl = minf(1, absi(player.floor - c.f) * 0.4)
	audio.crash(q, 1.0)
	_gateUnlocked = true
	if watched: _gateT = 1.0   # updateGate swings it and rings it against the bars
	else:
		_setGate(1.0, true)
		audio.clank(q, 1.0); later(0.2, func(): audio.clank(q, 0.8)); later(0.5, func(): audio.clank(q, 0.6))
	lion.roarCall(1.4, true)
	# if you're not right there it bolts for the dark: somewhere on this floor or the one above,
	# a different spot every time (the lion only runs for it ~15 s, then starts hunting)
	var f: int = c.f + (randi() % 2)
	var wps: Array = world.floors[f].wanderPoints
	var far := wps.filter(func(w): return U.hypot(w.x - c.x, w.z - c.z) > 25)
	var wp: Dictionary = U.pick(far) if far.size() else (U.pick(wps) if wps.size() else {"x": 60.0, "z": 0.0})
	lion.breakOut({"f": f, "x": wp.x, "z": wp.z})
	lion.roarT = U.rand(25, 40)
	if watched: return
	var d := U.hypot(player.pos.x - c.x, player.pos.z - c.z)
	if player.floor == c.f and d < 25:
		rig.addShake(0.6); music.stinger()
		hud.say([["you", "The door — it's <b>out</b>. IT'S OUT."], ["you", "Don't run. Don't run. Get out of its sight. Now."]])
	else:
		later(1.5, func(): hud.say([["you", "That crash… metal on stone. The cage."], ["you", "Oh God. It's out. It's loose in here with me."]]))

# ---- the cage gate: hinged at its north post, it swings out and right round against the bars
var _gate := 0.0             # 0 shut .. 1 wide open
var _gateT := 0.0            # where it is going
var _gateV := 0.0            # swings per second, on its way open
var _gateUnlocked := false   # the lock's lamp: red, green
const GATE_SWING := deg_to_rad(172.0)
const GATE_AJAR := 0.08      # off the lock: a hand's width
func _gatePos() -> Dictionary:
	var c: Dictionary = world.cage
	return {"x": c.x - c.bx, "y": c.f * C.H + 1.5, "z": c.z}

func _showGate() -> void:
	var c: Dictionary = world.cage
	var nd := c.door as Node3D
	if not nd.has_meta("pos0"): nd.set_meta("pos0", nd.position)
	var p0: Vector3 = nd.get_meta("pos0")
	var hinge := Vector3(c.x - c.bx, 0.0, c.z - 0.95)
	var b := Basis(Vector3.UP, -GATE_SWING * _gate)
	nd.transform = Transform3D(b, p0 + hinge - b * hinge)
	_setLamp(c.lamp, 0x22ff66 if _gateUnlocked else 0xff2a1a)

func _setGate(k: float, unlocked: bool) -> void:
	_gate = k; _gateT = k; _gateV = 0.0; _gateUnlocked = unlocked
	_showGate()

## The electric lock lets go: the lamp turns green, the bolt drops, the gate drifts off its latch.
func cageUnlock() -> void:
	if _gateUnlocked: return
	_gateUnlocked = true; _gateT = maxf(_gateT, GATE_AJAR)
	var q := _gatePos()
	audio.clank(q, 0.7); later(0.35, func(): audio.creak(q))
	lion.cageAjar()
	_showGate()

## Wide open, now (the cutscene skipped).
func openGate() -> void: _setGate(1.0, true)

func updateGate(dt: float) -> void:
	if _gate == _gateT and _gateV == 0.0: return
	if _gateT < 0.5:
		_gate += (_gateT - _gate) * minf(1.0, dt * 1.6)
		if absf(_gateT - _gate) < 0.001: _gate = _gateT
	else:
		# thrown open: it hits the bars, rings and bounces
		_gateV = minf(5.0, _gateV + 30.0 * dt)
		_gate += _gateV * dt
		if _gate >= 1.0:
			_gate = 1.0
			if _gateV > 0.8:
				var q := _gatePos()
				audio.clank(q, minf(1.0, 0.25 * _gateV))
				_gateV = -_gateV * 0.28
			else: _gateV = 0.0
	_showGate()

## The caged lion lands a blow on the bars (Lion._cageFury): "slam" (its whole weight), "rear" (its
## forepaws crashing onto them), "rake" (claws dragged down them), "claw" (a forepaw brought down on
## them from overhead), "swipe" (a paw through them).
## k: how hard, 0..1. The bars ring and shudder, the floor shakes under you if you're close.
func _cageStrike(kind: String, k: float) -> void:
	var c: Dictionary = world.cage
	# where it hits: the bars between it and you
	var bx := clampf(player.pos.x, c.x - c.bx, c.x + c.bx)
	var bz := clampf(player.pos.z, c.z - c.bz, c.z + c.bz)
	var q := {"x": bx, "y": c.f * C.H + (2.4 if kind in ["rear", "rake"] else (2.0 if kind == "claw" else 1.5)), "z": bz}
	if kind == "rake":
		audio.scratch(q, 0.5); audio.clank(q, 0.3)
	else:
		var t: float = audio.currentTime
		audio.clank(q, 0.6 + 0.5 * k); audio.clank(q, 0.35 * k, t + 0.12); audio.clank(q, 0.18 * k, t + 0.27)   # the bars ring on
		if kind != "swipe": audio.thud(q, 0.6 + 0.6 * k)
	var near := clampf(1.0 - U.hypot(player.pos.x - bx, player.pos.z - bz) / 10.0, 0.0, 1.0) if player.floor == c.f else 0.0
	rig.addShake((0.1 + 0.45 * k) * near)
	var out := Vector2(bx - lion.pos.x, bz - lion.pos.z)
	if out.length() > 0.01: _cageShakeDir = out.normalized()
	_cageShake = maxf(_cageShake, k)
	if kind == "rake": return
	G.pro.lunges += 1
	if G.pro.lunges == 1: hud.say([["you", "Jesus— it went for me. Right through the bars."], ["you", "That door rattled. It won't hold forever. Get away from it."]])

## The bars shudder after a blow: the whole cage leans out toward where it was hit and rings back,
## pivoting on the stage (a shear, so the bar feet stay put and the tops swing).
var _cageShake := 0.0
var _cageShakeDir := Vector2.RIGHT
var _cageShaking := false
func updateCageShake(dt: float) -> void:
	if _cageShake <= 0.0 and not _cageShaking: return
	var c: Dictionary = world.cage
	_cageShake = maxf(0.0, _cageShake - dt * 1.8)
	_cageShaking = _cageShake > 0.0
	var a := 0.016 * _cageShake * _cageShake * sin(G.time * 46.0)   # lean of the tops per metre of height
	var b := Basis(Vector3.RIGHT, Vector3(_cageShakeDir.x * a, 1.0, _cageShakeDir.y * a), Vector3.BACK)
	for n in ([c.bars, c.door] if _gate == 0.0 else [c.bars]):   # an open gate hangs on its hinge
		var nd := n as Node3D
		if not nd.has_meta("pos0"): nd.set_meta("pos0", nd.position)
		var p0: Vector3 = nd.get_meta("pos0")
		var pivot := Vector3(0.0, p0.y + 0.5, 0.0)   # the stage top
		nd.transform = Transform3D(b, pivot + b * (p0 - pivot))

## The caged lion is in plain view: across the ground floor with nothing solid in between (the
## bars don't block the view), or from a gallery above, over the atrium railing.
func _cageInView() -> bool:
	var c: Dictionary = world.cage
	var d := U.hypot(player.pos.x - c.x, player.pos.z - c.z)
	if player.floor > c.f: return absf(player.pos.x) < C.PLAZA and absf(player.pos.z) < C.PLAZA and d < 30.0
	if player.floor != c.f or d > 50.0: return false
	return navs[c.f].lineClear(player.pos.x, player.pos.z, c.x, c.z, navs[c.f].opaque)

func updatePrologue(dt: float) -> void:
	var P: Dictionary = G.pro
	if P.stage >= 9: return
	P.t += dt
	if P.stage > 0: P.total += dt
	# within ~9 m of the bars
	var atCage: bool = player.floor == C.GROUND and absf(player.pos.x - world.cage.x) < world.cage.bx + 9 and absf(player.pos.z - world.cage.z) < world.cage.bz + 9
	if atCage and not P.cage:
		P.cage = true
		hud.say([["you", "\"Wild Nights\"… there's a <b>lion</b> in there. A real one."], ["you", "Look at its ribs. It's starving. And it's staring right at me."], ["you", "That cage door is barely hanging on its latch. I need to get far away from here."]])
	if not P.get("saw", false) and (P.cage or _cageInView()): P.saw = true
	match P.stage:
		0:
			# you wake in the top-floor cinema: the first roar comes once you're up and moving
			if U.hypot(player.pos.x - C.START.x, player.pos.z - C.START.z) > 10 or player.floor != C.START.f or G.time > 70: P.stage = 1; P.t = 0.0
		1:
			if P.t > 5:
				lion.roarCall(1.2, true); P.stage = 2; P.t = 0.0
				# "what was that?" only if you haven't already seen the lion: checked again as the line comes
				if not P.get("saw", false): later(3.5, func(): if not G.pro.get("saw", false): hud.say([["you", "…What was that?"], ["you", "Thunder? No. That came from <i>inside</i> the building. The atrium."]]))
		2:
			if P.t > 45 and not P.second and not P.get("saw", false):
				P.second = true
				lion.roarCall(1.35, true)
				later(4.0, func(): if not G.pro.get("saw", false): hud.say([["you", "Again. That's an animal. Something <b>big</b>."], ["you", "There was a show in the atrium tonight… animals."]]))

# ------------------------------------------------------------------ death / win / respawn
func startDeath() -> void:
	if G.phase != "playing" and G.phase != "console": return
	if hud.consoleOpen or hud.puzzleOpen: closeConsole(false)
	cut.finish(true)
	G.phase = "dying"; G.deathT = 0.0; G.deaths += 1
	hud.prompt(null)   # no "E: open" over the death (B44)
	# no calm voice under the death theme (B35); radio lines still to come are kept for the respawn
	_heldSubs = hud.subQueue.filter(func(l): return l[0] == "radio")
	hud.clearSubs()
	player.nvg = false   # the goggles off: no green tube view behind the end screen (B54)
	_modeBeforeDeath = rig.mode
	if rig.mode != "first": rig.setMode("first"); hud.mode(rig.mode)
	audio.lionOccl = 0; audio.roar({"x": lion.pos.x, "y": lion.pos.y + 1.3, "z": lion.pos.z}, 1.5, false, AudioEngine.MOOD_RAGE)
	music.stinger(); hud.flash(); rig.addShake(1.2)

# ------------------------------------------------------------------ falls: your voice, your blood
## Chris's voice in a fall (tools/elevenlabs/fall_audition.json): a scream once you are really
## dropping, a cry of pain on a hurt landing (_fell), groans every few seconds while you crawl.
## The scream and the cry carry (the lion hears them); the groans only close by.
var _scream = null        # the scream playing, cut on impact
var _screamed := false    # this fall has had its scream
var _crawlT := 0.0
var _fallLast := {}
func _fallPick(kind: String) -> String:
	var k: int = (int(_fallLast.get(kind, -1)) + 1 + randi() % 3) % 4   # 1 of 4, never the same twice running
	_fallLast[kind] = k
	return "%s_%d" % [kind, k + 1]

func _fallVoice(dt: float) -> void:
	if player.air and not _screamed and player.fallTop - player.pos.y > 2.0:
		_screamed = true
		_scream = audio.fallVoice(_fallPick("fear"))
		emitNoise(player.floor, player.pos.x, player.pos.z, 30)
	elif not player.air and player.mantle == null and _screamed:
		_screamed = false
		if _scream: audio.cut(_scream, 0.25); _scream = null   # caught by the escalator: breath back
	if player.injured > 0 and G.phase == "playing":
		_crawlT -= dt
		if _crawlT <= 0:
			_crawlT = U.rand(7.0, 12.0)
			audio.fallVoice(_fallPick("crawl"))
			emitNoise(player.floor, player.pos.x, player.pos.z, 5)

## Bleeding (while hurt from a fall): smears where you crawl, every BLOOD_STEP metres, smaller as
## it stops; a drop now and then while you lie still. All in one MultiMesh, the oldest reused
## past BLOOD_MAX. Saved with the game.
const BLOOD_MAX := 800
const BLOOD_STEP := 0.55
var _bloodMM: MultiMeshInstance3D = null
var _bloodData: Array = []   # [f, x, y, z, ry, sx, sz] per mark, in order, for a save
var _bloodN := 0             # marks made (the next slot is _bloodN % BLOOD_MAX)
var _bloodDist := 0.0
var _bloodStill := 0.0
var _bloodAt := Vector3.ZERO

func _bloodMark(f: int, x: float, y: float, z: float, ry: float, sx: float, sz: float) -> void:
	if _bloodMM == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.WHITE; mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = _bloodTex()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; mat.alpha_scissor_threshold = 0.5
		mat.roughness = 0.55; mat.metallic = 0.0; mat.metallic_specular = 0.25
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
		var q := PlaneMesh.new(); q.size = Vector2(2, 2)   # flat, facing up; scaled per mark
		mm.mesh = q; mm.instance_count = BLOOD_MAX; mm.visible_instance_count = 0
		_bloodMM = MultiMeshInstance3D.new(); _bloodMM.multimesh = mm; _bloodMM.material_override = mat
		_bloodMM.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bloodMM.custom_aabb = AABB(Vector3(-2000, -50, -2000), Vector3(4000, 200, 4000))
		add_child(_bloodMM)
	var mm2: MultiMesh = _bloodMM.multimesh
	var i := _bloodN % BLOOD_MAX
	var b := Basis(Vector3.UP, ry) * Basis.from_scale(Vector3(sx, 1, sz))
	mm2.set_instance_transform(i, Transform3D(b, Vector3(x, y + 0.012 + (_bloodN % 7) * 0.0006, z)))
	var v := U.rand(0.7, 1.15)
	mm2.set_instance_color(i, Color(0.11 * v, 0.006 * v, 0.008 * v))   # near-black red: old blood under a torch
	_bloodN += 1
	mm2.visible_instance_count = mini(_bloodN, BLOOD_MAX)
	var rec := [f, x, y, z, ry, sx, sz]
	if _bloodData.size() < BLOOD_MAX: _bloodData.append(rec)
	else: _bloodData[i] = rec

## A splat with a ragged edge and a few flecks round it (alpha, white: tinted per mark).
func _bloodTex() -> ImageTexture:
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var nz := FastNoiseLite.new(); nz.seed = 7; nz.frequency = 0.9
	var flecks: Array = []
	for i in 9:
		var a := randf() * TAU
		var d := U.rand(0.55, 0.85)
		flecks.append([0.5 + cos(a) * d * 0.5, 0.5 + sin(a) * d * 0.5, U.rand(0.015, 0.04)])
	for y in N:
		for x in N:
			var u := (x + 0.5) / N - 0.5
			var w := (y + 0.5) / N - 0.5
			var ang := atan2(w, u)
			var rim := 0.34 * (1.0 + 0.28 * nz.get_noise_2d(cos(ang) * 2.0, sin(ang) * 2.0) + 0.08 * nz.get_noise_2d(cos(ang) * 7.0, sin(ang) * 7.0))
			var a := 1.0 if Vector2(u, w).length() < rim else 0.0
			for f in flecks:
				if Vector2((x + 0.5) / N - f[0], (y + 0.5) / N - f[1]).length() < f[2]: a = 1.0
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _bloodClear() -> void:
	_bloodData.clear(); _bloodN = 0
	if _bloodMM: _bloodMM.multimesh.visible_instance_count = 0

func _bleed(dt: float) -> void:
	if player.injured <= 0 or player.air or player.ramp != null or player.mantle != null:
		_bloodAt = player.pos; _bloodDist = 0.0; return
	var k: float = 0.45 + 0.55 * player.injured / Player.FALL.injury   # it slows as it clots
	var step := Vector2(player.pos.x - _bloodAt.x, player.pos.z - _bloodAt.z)
	_bloodDist += step.length()
	if step.length() > 0.001:
		_bloodStill = 0.0
		if _bloodDist >= BLOOD_STEP:
			_bloodDist = 0.0
			var ry := atan2(step.x, step.y)
			var side := U.rand(-0.08, 0.08)
			_bloodMark(player.floor, player.pos.x + cos(ry) * side, player.pos.y, player.pos.z - sin(ry) * side,
				ry + U.rand(-0.25, 0.25), U.rand(0.09, 0.13) * k, U.rand(0.22, 0.32) * k)
	else:
		_bloodStill += dt
		if _bloodStill > 2.5:
			_bloodStill = 0.0
			_bloodMark(player.floor, player.pos.x + U.rand(-0.2, 0.2), player.pos.y, player.pos.z + U.rand(-0.2, 0.2), randf() * TAU, 0.09 * k + 0.03, 0.09 * k + 0.03)
	_bloodAt = player.pos

## A bad landing (player.gd FALL): one floor down you are hurt and crawl; two floors kill you.
func _fell(ev: String) -> void:
	var pos := {"x": player.pos.x, "y": player.pos.y, "z": player.pos.z}
	audio.thud(pos, 1.0); rig.addShake(1.0 if ev == "dead" else 0.7)
	audio.cut(_scream); _scream = null   # the scream stops dead on the floor
	if ev == "hurt":
		hud.toast("You can't stand, and you're bleeding. Crawl (it will pass)")
		later(0.25, func(): if player.injured > 0: audio.fallVoice(_fallPick("pain")))
		emitNoise(player.floor, player.pos.x, player.pos.z, 30)   # the cry carries
		_crawlT = U.rand(5.0, 8.0)
		_bloodMark(player.floor, player.pos.x, player.pos.y, player.pos.z, randf() * TAU, 0.6, 0.5)   # where you hit
		for i in 5: _bloodMark(player.floor, player.pos.x + U.rand(-0.8, 0.8), player.pos.y, player.pos.z + U.rand(-0.8, 0.8), randf() * TAU, U.rand(0.05, 0.12), U.rand(0.05, 0.12))
		lion.bloodWaft(player)   # fresh blood: it smells you from far off and comes
		return
	if G.phase != "playing" and G.phase != "console": return
	if hud.consoleOpen or hud.puzzleOpen: closeConsole(false)
	cut.finish(true)
	G.deaths += 1
	hud.flash()
	hud.prompt(null)
	_heldSubs = hud.subQueue.filter(func(l): return l[0] == "radio")
	hud.clearSubs()
	player.nvg = false; player.flashlight = false
	_modeBeforeDeath = rig.mode
	G.phase = "dead"; input.unlock()
	music.theme("death")
	hud.setEnd("YOU FELL", "You fell two floors, down to <b>%s</b>.<br>A fall of one floor hurts; two is too far." % C.FLOOR_NAME[player.floor], true)
	hud.showEl("end", true); hud.showEl("hud", false)

func respawn() -> void:
	_timers.clear()
	player.reset(G.checkpoint)
	player.battery = maxf(player.battery, 0.35); player.flashlight = player.hasTorch
	var far: Dictionary
	if G.step >= ST_SURVIVE: far = {"f": C.GROUND + 3, "x": 80.0, "z": 4.0}
	else:
		var f: int = (G.checkpoint.f + 2) % C.FLOORS
		var wps: Array = world.floors[f].wanderPoints
		var cand := wps.filter(func(p): return absf(p.x - G.checkpoint.x) > 60)
		var wp: Dictionary = U.pick(cand) if cand.size() else wps[0]
		far = {"f": f, "x": wp.x, "z": wp.z}
	if G.pro.stage < 9: lion.cageIn(world.cage) # still locked up: back in the cage
	else: lion.reset(far)
	if G.step >= ST_SURVIVE: later(8.0, func(): if G.step >= ST_SURVIVE: lion.forceHunt(player))
	hud.showEl("end", false); hud.showEl("hud", true)
	if _modeBeforeDeath != "" and _modeBeforeDeath != rig.mode: rig.setMode(_modeBeforeDeath); hud.mode(rig.mode)
	_modeBeforeDeath = ""
	music.stopTheme()
	G.phase = "playing"
	input.lock()
	hud.say([["you", "Again. Slower this time. Use the dark." if G.deaths > 2 else "Not like that. Think. Stay hidden."]])
	if _heldSubs.size(): hud.say(_heldSubs); _heldSubs = []

## Restart from the beginning without rebuilding the mall (P7: reload_current_scene rebuilt
## everything, 4-6 s). The world is built from a fixed seed, so the mall is the same one a reload
## would make; this puts back everything play changes, rolls new puzzle values and pickups, and
## returns to the title screen.
func restartGame() -> void:
	_resetRun()
	# the screens
	rig.setMode("first"); rig.shake = 0.0; hud.mode(rig.mode)
	hud.clearSubs(); hud.timer(""); hud.showMap = false; hud.mapMode = "mini"; hud.resetObjective()
	for id in ["end", "pause", "hud"]: hud.showEl(id, false)
	hud.showEl("intro", true)
	hud.refreshSaveButtons()
	gfx.setDanger(0.0)
	music.setTarget({"dread": 0.0, "tension": 0.0, "stalk": 0.0, "chase": 0.0})
	music.theme("title")
	input.unlock()
	rig.update(player, 0.016)

## Everything play changes, back to closing time (restartGame, and loadGame before it applies
## the save). place: roll new pickups (a load puts back the saved ones instead).
func _resetRun(place := true) -> void:
	runId += 1; _heldSubs = []; _modeBeforeDeath = ""
	_timers.clear()
	closeConsole(false)
	audio.stopAll()   # nothing of the last run carries on into the next (B28)
	music.reset()     # nor its chase cue (B29)
	audio.suspend()   # quiet on the title screen; Start resumes it
	# the run's state
	G = G0.duplicate(true)
	G.checkpoint = C.START.duplicate()
	elev = {"floor": C.GROUND, "door": 0.0, "state": "idle", "target": C.GROUND, "t": 0.0, "openT": 0.0}
	# the building back to closing time
	var navDirty := {}
	for d in world.doors:
		if d.broken or d.hidden:
			d.broken = false; d.hidden = false; d.lift = 0.0; d.erase("raise")
			d.collider.off = false; world.applyDoor.call(d); navDirty[d.f] = true
	_raising.clear()
	for d in world.lockDoors:
		if d.locked: d.locked = false; d.col.off = true; navDirty[d.f] = true
		d.k = 0.0; d.shake = 0.0; d.hinge.rotation.y = d.openYaw
	var c: Dictionary = world.cage
	if c.col.get("off", false): navDirty[c.f] = true
	c.col.off = false; _setGate(0.0, false)
	cut.abort(); cctv.reset(false)
	if _cageShaking: _cageShake = 0.0; updateCageShake(0.0)   # the bars back upright
	if puzzles.solved.door: navDirty[C.OPS.f] = true
	for f in world.litFloors.size(): world.litFloors[f] = false
	for ft in world.fountains:
		ft.on = false; ft.jets.visible = false
		if ft.get("sound"): ft.sound.stop(); ft.sound = null
	world.hatchOpen = false
	_showWorldState()   # (G is back to G0 above: no fuses in)
	_setLamp(world.helipadLamps, 0x113311)
	for i in world.foodSpots.size(): world.foodSpots[i].left = _foodLeft[i]
	puzzles.reset()
	for f in navDirty: rebuildNav(f)
	# what the last run left lying around
	for p in pickups:
		if is_instance_valid(p.mesh): p.mesh.queue_free()
	pickups.clear(); _pickupHash = SpatialHash.new(8.0); _pickupsOn.clear()
	for m in thrownMeat:
		if is_instance_valid(m.get("mesh")): m.mesh.queue_free()
	for p in projectiles: p.mesh.queue_free()
	projectiles.clear()
	for m in _landedCans: if is_instance_valid(m): m.queue_free()
	_landedCans.clear()
	for r in rings: r.m.queue_free()
	rings.clear()
	for g in _remainsNodes: if is_instance_valid(g): g.queue_free()
	_remainsNodes.clear(); _remainsData.clear()
	_bloodClear()
	flare.visible = false; flareLight.light_energy = 0.0
	heli.g.visible = false; heliSpot.light_energy = 0.0
	if heli.sound: heli.sound.stop(); heli.sound = null
	# a new lion in its cage, you back where you woke up
	lion.m.root.queue_free()
	lion = _newLion()
	player.reset(C.START)
	player.flashlight = false; player.hasTorch = false; player.hasNvg = false; player.nvg = false; player.battery = 1.0; player.cans = 2; player.fuses = 0; player.meat = 0; player.hunger = Player.HUNGER_START
	for v in world.vendings: v.left = 1
	if place: _placePickups()

# ------------------------------------------------------------------ save / load (scripts/game/save_game.gd)
## Pause screen "Save game". Returns the message the pause screen shows.
func saveGame() -> String:
	var why := SaveGame.canSave(self)
	if why != "": return why
	if not SaveGame.save(self): return "Couldn't write the save file."
	hud.refreshSaveButtons()
	return "Saved. " + SaveGame.describe()

## Title, pause and end screens "Load saved game": the building back to closing time, then the
## save laid over it, and straight into play.
func loadGame() -> bool:
	var d = SaveGame.load_data(self)
	if d == null: return false
	var fromTitle: bool = G.phase == "intro"
	_resetRun(false)
	_applySave(d)
	# the screens
	rig.setMode("first"); rig.shake = 0.0; hud.mode(rig.mode)
	hud.clearSubs(); hud.timer(""); hud.showMap = G.hasMap; hud.mapMode = "mini"
	for id in ["end", "pause", "intro", "settings"]: hud.showEl(id, false)
	hud.showEl("hud", true)
	gfx.setDanger(0.0)
	music.stopTheme()
	if fromTitle: audio.init(); music.start()
	else: audio.resume()
	G.phase = "playing"
	input.lock()
	rig.update(player, 0.016)
	hud.say([["you", "Where was I… Right. Keep quiet."]])
	return true

func _applySave(d: Dictionary) -> void:
	var g: Dictionary = G0.duplicate(true)
	g.merge(d.G, true)
	G = g
	cctv.reset(G.power)
	var navDirty := {}
	# you
	var ps: Dictionary = d.player
	player.reset({"f": ps.f, "x": ps.x, "z": ps.z, "yaw": ps.yaw})
	# standing on something (a shelf, a counter): back on top of it, not inside it (B53)
	player.lift = ps.get("lift", 0.0); player.pos.y = ps.f * C.H + player.lift
	player.pitch = ps.pitch; player.stamina = ps.stamina
	player.hasTorch = ps.hasTorch
	player.flashlight = ps.flashlight and player.hasTorch; player.battery = ps.battery
	player.hasNvg = ps.get("hasNvg", false); player.nvg = ps.get("nvg", false) and player.hasNvg
	player.cans = ps.cans; player.fuses = ps.fuses; player.meat = ps.meat; player.hunger = ps.get("hunger", Player.HUNGER_START)
	var vl: Array = d.get("vendLeft", [])
	for i in mini(world.vendings.size(), vl.size()): world.vendings[i].left = vl[i]
	if ps.crouching: player.crouching = true; player.eyeH = Player.P.eyeCrouch
	player.injured = ps.get("injured", 0.0)
	# the puzzles
	var pz: Dictionary = d.puzzles
	puzzles.solved = pz.solved; puzzles.data = pz.data
	puzzles.notesFound = pz.notesFound; puzzles.noteFloors = pz.noteFloors
	puzzles.hasCard = pz.hasCard; puzzles.hasFlare = pz.hasFlare
	puzzles.readPlaque = pz.readPlaque; puzzles.readPoster = pz.readPoster
	puzzles.seen = pz.seen; puzzles.hintLevel = pz.hintLevel; puzzles.padLightsOn = pz.padLightsOn
	puzzles.refreshProps()
	if puzzles.solved.door: navDirty[C.OPS.f] = true
	world.hatchOpen = puzzles.solved.hatch
	# the building
	for i in d.get("lockedDoors", []):
		if i < world.lockDoors.size():
			var ld: Dictionary = world.lockDoors[i]
			ld.locked = true; ld.col.off = false; ld.k = 1.0; ld.hinge.rotation.y = ld.closedYaw; navDirty[ld.f] = true
	for i in d.brokenDoors:
		var dr: Dictionary = world.doors[i]
		dr.broken = true; dr.collider.off = true
		if dr.type == "glass": dr.hidden = true   # a smashed shop window
		else: dr.raise = 1.0; dr.lift = 2.4
		world.applyDoor.call(dr); navDirty[dr.f] = true
	for f in mini(world.litFloors.size(), d.litFloors.size()): world.litFloors[f] = d.litFloors[f]
	_showWorldState()
	for i in mini(world.foodSpots.size(), d.foodLeft.size()): world.foodSpots[i].left = d.foodLeft[i]
	elev = {"floor": d.elevFloor, "door": 0.0, "state": "idle", "target": d.elevFloor, "t": 0.0, "openT": 0.0}
	if playerInCar(): elev.door = 1.0; elev.state = "open"; elev.openT = 7.0   # saved in the car: not shut in (B30)
	for o in d.remains: _remains(o)
	_bloodClear()
	for m in d.get("blood", []): _bloodMark(int(m[0]), m[1], m[2], m[3], m[4], m[5], m[6])
	# what's lying around
	for q in d.pickups:
		makePickup(q.type, q.f, q.x, q.y, q.z)
		if q.has("piece"): pickups[-1].piece = q.piece
	# the lion: caged, or loose where it was, as hungry and as angry as it was
	var ls: Dictionary = d.lion
	if G.pro.stage >= 9:
		var c: Dictionary = world.cage
		c.col.off = true; _setGate(1.0, true); navDirty[c.f] = true
	if not ls.caged:
		lion.reset({"f": ls.f, "x": ls.x, "z": ls.z})
	for k in SaveGame.LION_KEYS:
		if ls.has(k): lion.set(k, ls[k])
	# a save from before the lion's memory was saved: it remembers roughly where it last had you
	if not ls.has("lastSeen") and lion.knows and lion.cage == null:
		var q = navs[player.floor].randomPointNear(player.pos.x + U.rand(-15, 15), player.pos.z + U.rand(-15, 15), 4)
		lion.lastSeen = {"f": player.floor, "x": q.x if q != null else player.pos.x, "z": q.z if q != null else player.pos.z}
	for m in d.thrownMeat:
		var mesh := meatMesh(); mesh.position = Vector3(m.x, m.f * C.H + 0.02, m.z); mesh.rotation.y = U.rand(0, 6); add_child(mesh)
		thrownMeat.append({"f": m.f, "x": m.x, "z": m.z, "mesh": mesh, "landed": true, "eaten": false})
	for f in navDirty: rebuildNav(f)

func win() -> void:
	G.phase = "won"; G.wonT = 0.0
	player.nvg = false   # B54
	music.theme("win")
	hud.say([["radio", "We've got you. Hold on!", 3]])

# ------------------------------------------------------------------ input bindings
func _onLockChange(locked: bool) -> void:
	if locked:
		if G.phase == "paused": G.phase = "playing"; hud.showEl("pause", false); audio.resume()
		return
	if G.consoleUnlock: G.consoleUnlock = false; return
	if G.phase == "playing": _pause()
	# Esc during the death or rescue sequence: keep the mouse until the end screen frees it
	# (only with focus: a focus loss must not grab the pointer back)
	elif (G.phase == "dying" or G.phase == "won") and get_window().has_focus(): input.lock.call_deferred()

func _start() -> void:
	audio.init(); music.start(); music.stopTheme()
	hud.showEl("intro", false); hud.showEl("hud", true)
	G.phase = "playing"
	input.lock()
	later(0.6, func(): hud.toast("00:07 · Halvorsen Galleria · closed"))
	hud.say([["you", "…How long was I out?", 3], ["you", "Damn, I have no signal…", 2.5],
		["you", "Wait. The screen, the seats… I'm still in the cinema. I'm still in the <b>mall</b>.", 4],
		["you", "The lights are off. Everything's closed. Hello? Anybody?", 3.5],
		["you", "I can't see a thing. My phone's on one percent — no light from that.", 3.5], ["you", "There's an outdoor shop right next to the cinema. Flashlights in the window.", 4]])

func _unhandled_input(e: InputEvent) -> void:
	if G.phase == "console" and e is InputEventKey and e.pressed and not e.echo:
		# a key the panel uses is spent: the game must not see it this frame too (GameInput._input
		# has already recorded it), or E reopens what it just closed and typed letters toggle F / C
		if hud.puzzleOpen and hud.puzzle.key(e):
			input.pressed.erase(GameInput.codeOf(e))
			get_viewport().set_input_as_handled(); return
		if e.physical_keycode == KEY_E or e.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			input.pressed.erase(GameInput.codeOf(e))
			closeConsole(e.physical_keycode == KEY_E)
			if e.physical_keycode == KEY_ESCAPE: _pause()

## Alt-tab with the console or a puzzle open: the mouse was already free, so no lock change
## paused the game and the lion hunted on while you were in another app (B40).
func _onFocusLost() -> void:
	if G.phase == "console": closeConsole(false); _pause()

func _pause() -> void:
	G.phase = "paused"; hud.showEl("pause", true); audio.suspend()

# ------------------------------------------------------------------ decor: floors in view, fountains, neon
## The car park is only visible from itself, its escalators, and the ground floor around their
## openings (P3: its ~1,500 cars were drawn from every floor up to Level 2).
## Standing by the atrium (on its galleries, within ATRIUM_SEE of the void's edge).
const ATRIUM_SEE := 14.0
func atAtrium() -> bool:
	var v: Dictionary = C.ATRIUM
	return player.floor > C.GROUND and player.floor < C.ROOF and player.pos.x > v.minX - ATRIUM_SEE and player.pos.x < v.maxX + ATRIUM_SEE \
		and player.pos.z > v.minZ - ATRIUM_SEE and player.pos.z < v.maxZ + ATRIUM_SEE

func showB1() -> bool:
	if player.floor == 0 or (player.ramp != null and player.ramp.f == 0): return true
	if player.floor != C.GROUND: return false
	for r in C.RAMPS:
		if r.f != 0: continue
		var q := WB.rampRect(r)
		if player.pos.x > q.minX - 30 and player.pos.x < q.maxX + 30 and player.pos.z > q.minZ - 30 and player.pos.z < q.maxZ + 30: return true
	return false

func updateDecor(dt: float) -> void:
	if rig.mode != "top":
		var b1 := showB1()
		var atrium := atAtrium()
		for f in world.floors.size():
			var B: FloorBuilder = world.floors[f]
			var vis: bool = (absi(f - player.floor) <= 2 or (f == C.ROOF and player.floor >= C.TOP - 1)) and (f != 0 or b1)
			# at the atrium you can look down the void to the stage and the cage: the floors below you
			# are drawn (their tops only; the ceilings face down, away from you)
			var down: bool = atrium and f >= C.GROUND and f < player.floor
			B.group.visible = vis or down; B.ceilGroup.visible = vis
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

# ------------------------------------------------------------------ main loop
func _process(delta: float) -> void:
	var dt := minf(0.05, delta)
	# the frame counter and the automatic quality drop see the real frame time, not the clamped
	# step (B56: the overlay never showed under 20 fps)
	_fpsAcc += delta; _fpsN += 1
	if _fpsAcc > 0.5: fps = roundi(_fpsN / _fpsAcc); _fpsAcc = 0; _fpsN = 0
	var active: bool = G.phase in ["playing", "console", "dying", "won"]
	if active:
		update(dt)
		if G.phase == "playing" and not cut.active: quality.tick(delta)   # (the monitor's camera is a second view)
	elif G.phase == "intro":
		rig.update(player, dt); updateLights(dt)
	hud.tick(0.0 if G.phase == "paused" else dt)
	input.endFrame()

func update(dt: float) -> void:
	G.time += dt
	# nothing queued for later lands while it mauls you (B44: a forceHunt took it out of KILL)
	if G.phase != "dying" and G.phase != "dead": _tickTimers(dt)
	if G.phase == "playing": cut.update(dt)
	cut.tick(dt)
	var playing: bool = G.phase == "playing" and not cut.active
	if playing:
		if input.consume("KeyV"): hud.mode(rig.cycle())
		if input.consume("KeyP"):
			hud.toast("Graphics: %s" % quality.cycle())
			if settings: settings.syncFromQuality()
		if input.consume("Backquote"): G.debug = not G.debug
		if input.consume("KeyM") or input.consume("Tab"):
			if G.hasMap: hud.cycleMap()
			else: hud.toast("You don't have a map of the mall yet")
		if input.consume("KeyQ"): throwCan()
		if input.consume("KeyG"): throwMeat()
		if input.consume("KeyY"): yell()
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
			music.theme("death")
			hud.setEnd("CAUGHT", "It found you on <b>%s</b>.<br>Lions hunt by sight and sound — the dark, the quiet and crouching behind cover are your friends." % C.FLOOR_NAME[player.floor], true)
			hud.showEl("end", true); hud.showEl("hud", false)
	else:
		player.update(dt, input, floorColliders, 0.0022 if playing else 0.0, onStep)
		_fallVoice(dt)
		if player.fallEvent != "": _fell(player.fallEvent); player.fallEvent = ""
		_bleed(dt)
	if playing:
		var it = currentInteraction()
		hud.prompt(it.text if it else null)
		updateDoors(dt, it)
		updateLockDoors(dt)
		updateCageShake(dt)
		updateHunger()
		if it and input.consume("KeyE") and it.get("e"): it.e.call()
		if it and input.consume("KeyR") and it.get("r"): it.r.call()
		if it and it.get("car", false) and G.power and G.elevatorOn:
			for k in range(1, C.FLOORS + 1):
				if input.consume("Digit%d" % k):
					var f := k - 1
					if f != elev.floor: elev.target = f; elev.state = "closing"; audio.blip()
					elif elev.state != "moving": elev.target = f; elev.state = "opening"; audio.blip()   # this floor: open up
		if G.step == 0 and G.time > 75:
			hud.say([["you", "The main doors would have been sealed anyway. Operations, Level 2 — that's where the controls are."]]); setStep(1)
		if not G.inOps and player.floor == C.OPS.f and U.inRect(player.pos.x, player.pos.z, C.OPS.rect):
			G.inOps = true; refreshStep(); G.checkpoint = {"f": C.OPS.f, "x": C.OPS.inside.x, "z": C.OPS.inside.z, "yaw": 0.0}
			hud.say([
				["sys", "OPERATIONS — running on emergency battery."],
				["you", "Main breaker's blown. Three fuse slots, all burnt out."],
				["you", "Maintenance log: spare fuse kits left in open stores on floors %s." % ", ".join(G.fuseFloors.map(func(f): return C.FLOOR_SHORT[f]))],
				["you", "The console still has cameras and the PA on battery. That could help."],
			])
	if G.step == 0 and player.fuses > 0: setStep(1)
	refreshStep()
	puzzles.update(dt)

	updateGate(dt)
	cctv.update(dt, player.floor == C.OPS.f and U.inRect(player.pos.x, player.pos.z, C.OPS.rect), G.time)
	rig.b1Shown = showB1()
	rig.update(player, dt)
	updateDecor(dt)
	elevUpdate(dt)
	updateFlashlight(dt)
	updateLights(dt)

	var env := computeEnv()
	if G.phase != "dying": lion.update(dt, player, env)
	else: lion.animateOnly(dt, player) # the pounce and the mauling play out while you die
	if G.phase == "playing": updatePrologue(dt)

	if G.step >= ST_SURVIVE: updateFinale(dt)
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
	if G.phase == "console" and hud.consoleOpen and floor(G.time * 2) != floor((G.time - dt) * 2): hud.renderConsole(consoleState())

	# audio + music + danger
	audio.setListener(player.eye(), player.lookDir())
	var chase: bool = lion.state == Lion.ST.CHARGE or lion.state == Lion.ST.TIRED
	var same: bool = lion.floor == player.floor
	var danger: float = clampf(1 - lion.dist / 28, 0, 1) if same else clampf(1 - lion.dist / 24, 0, 1) * 0.5
	if lion.state == Lion.ST.ALERT: danger = maxf(danger, 0.5)
	if lion.state == Lion.ST.STALK: danger = maxf(danger, 0.7)
	if lion.state == Lion.ST.MENACE: danger = maxf(danger, 0.95)
	if chase: danger = 1
	danger = maxf(danger, cut.fear)   # what you just saw on the monitor
	if G.phase == "won": danger = 0
	audio.heartbeat(dt, danger)
	# Before the escape you don't know there's a lion: only the dread (plus the tension layer once
	# you've stood at its cage). Once it's loose, being on its floor within earshot brings in the
	# stalk cue, rising from 45 m to full at 15 m: it pushes the dread back and silences the tension
	# layer (gone by 37.5 m), whose brass and percussion would muddy its strings.
	# While it is loose but far away (or on another floor) the tension layer never drops below 0.4:
	# it is out there somewhere.
	var loose: bool = G.pro.stage >= 9
	var near := 0.0
	if loose and same and not chase and G.phase != "won": near = clampf((45.0 - lion.dist) / 30.0, 0, 1)
	var tension := 0.0 if G.phase == "won" or not (loose or G.pro.cage) else clampf(maxf(0.4 if loose else 0.0, danger * 1.1) + (0.12 if lion.knows else 0.0) + (0.3 if G.step >= ST_SURVIVE else 0.0), 0, 1) * (0.35 if chase else 1.0)
	music.setTarget({"dread": 0.75 * (1.0 - 0.75 * near), "tension": tension * clampf(1.0 - 4.0 * near, 0, 1), "stalk": near, "chase": 1 if (chase and G.phase != "won") else 0})
	if G.phase != "dying": hud.danger(0.3 + 0.1 * sin(G.time * 12) if chase else danger * 0.14)
	gfx.setDanger(gfx.danger + ((1.0 if chase else danger) - gfx.danger) * minf(1, dt * 3))
	if player.stamina < 0.35 and floor(G.time / 0.9) != floor((G.time - dt) / 0.9): audio.breath(0.08 + (0.35 - player.stamina) * 0.5)
	# running out of breath: a gasped line the moment the sprint gives out (not over another line, and
	# at most every 25 s so it doesn't nag)
	G.windedT = maxf(0, G.windedT - dt)
	if player.exhausted and not G.wasWinded and playing and G.windedT <= 0 and hud.subQueue.is_empty() and hud.subT <= 0.0:
		G.windedT = 25.0
		hud.say([["you", WINDED[randi() % WINDED.size()]]])
	G.wasWinded = player.exhausted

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
		(r.m as GeometryInstance3D).transparency = clampf(r.t, 0.0, 1.0)
		if r.t >= 1: r.m.queue_free(); rings.remove_at(i)
	# only the pickups you could be looking at spin (this floor, within 40 m)
	for p in _pickupsOn.get(player.floor, []):
		if not p.taken and absf(p.x - player.pos.x) < 40 and absf(p.z - player.pos.z) < 40:
			p.mesh.rotation.y += dt * 1.5; p.mesh.position.y = p.y + sin(G.time * 2 + p.x) * 0.03
	if world.get("beacon"): world.beacon.albedo_color.a = 1.0 if sin(G.time * 3) > 0.6 else 0.05

	hud.objective(objectiveText())
	hud.bars(player.stamina, player.battery if (player.hasTorch or player.hasNvg) else 0.0, player.hunger)   # no flashlight yet: an empty bar
	hud.inventory(player, G.inserted, puzzles.count())
	hud.showFloor(player.floor)
	hud.drawMap(player, markers(), {"f": lion.floor, "x": lion.pos.x, "z": lion.pos.z} if G.lionTrackT > 0 else null)
	hud.debug(("fps %d\nlion %s f%d aware %.2f aggr %.2f hunger %.2f\ndist %.1f vis %.2f\nplayer f%d (%.1f, %.1f)" % [fps, lion.state, lion.floor, lion.awareness, lion.aggression, lion.hunger, lion.dist, lion.vis, player.floor, player.pos.x, player.pos.z]) if G.debug else "")

func computeEnv() -> Dictionary:
	var env := {"playerLit": false, "flashOnLion": false}
	var pf: int = player.floor
	if pf == C.ROOF or world.litFloors[pf]: env.playerLit = true
	else:
		# under a skylight only while lightning lights it (no moon on a storm night)
		for z in (_zoneHash.at(pf, player.pos.x, player.pos.z) if weather.flash > 0.2 else []):
			if U.hypot(z.x - player.pos.x, z.z - player.pos.z) < z.r: env.playerLit = true; break
		if not env.playerLit and pool.isLitAt(player.pos.x, player.pos.z, pf): env.playerLit = true
		if not env.playerLit and Vector2(player.pos.x, player.pos.z).length() < 4 and pf == C.GROUND: env.playerLit = true
	var shine := 0.0
	# it notices the beam from up to two floors above or below, through the atrium or a court well
	if player.flashlight and flashlight.light_energy > 0 and lion.trav == null and absi(pf - lion.floor) <= 2:
		var head: Vector3 = lion.headPos()
		var eye := player.eye()
		var to := head - eye
		var d := to.length()
		to /= d
		var dot := to.dot(player.lookDir())
		if d < 55 and dot > cos(0.4) and sightLine(eye, pf, head, lion.floor):
			env.flashOnLion = true
			var facing := -(sin(lion.heading) * to.x + cos(lion.heading) * to.z)
			shine = clampf((dot - cos(0.4)) / (1 - cos(0.4)), 0, 1) * maxf(0, facing)
	lion.eyeShine += (shine - lion.eyeShine) * 0.3
	return env

func sightLine(a: Vector3, fa: int, b: Vector3, fb: int) -> bool: return NavGrid.sightAcross(navs, a, fa, b, fb)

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

var _drawFar := true
var _ceilK: Array = []           # per floor, eased 0..1: how pale its ceiling is
const LIT_FOG := 0.006           # fog density there (dark floors: 0.017)
const LIT_FOG_COLOR := 0x24211c  # warm grey haze instead of night blue-black
const CEIL_DARK := 0x232325      # the ceiling material as world.gd builds it
const CEIL_LIT := 0xcfcac0       # and on a floor with its lights on
func updateLights(dt: float) -> void:
	var pf: int = player.floor
	applyBlackout()
	if stageLight: stageLight.visible = pf != C.GROUND
	pool.lionFloor = lion.floor
	pool.update(dt, player.pos.x, player.pos.y + 1.5, player.pos.z, pf, world.litFloors)
	var lit: bool = world.litFloors[pf]
	var roof := pf == C.ROOF
	var out: bool = pf == C.GROUND and C.outdoors(player.pos.x, player.pos.z)
	var far: bool = roof or out or rig.mode == "top"
	if far != _drawFar:
		_drawFar = far
		FloorBuilder.setDrawDistance(FloorBuilder.VIS_END if far else FloorBuilder.VIS_END_INDOORS)
	FloorBuilder.stepDrawDistance()
	# A floor with its lights on reads as a lit mall from anywhere, even seen across the atrium from
	# a dark floor: the fill lights reach the render layer of every lit floor (plus layer 1 - lion,
	# player, props - while you stand on one), and each floor's ceiling pales on its own.
	var mask := 0
	for f in world.litFloors.size():
		if world.litFloors[f]: mask |= FloorBuilder.layerBit(f)
		if _ceilK.size() <= f: _ceilK.append(0.0)
		_ceilK[f] += ((1.0 if world.litFloors[f] else 0.0) - _ceilK[f]) * minf(1.0, dt * 2)
		world.M.ceilings[f].albedo_color = Mat.col(CEIL_DARK).lerp(Mat.col(CEIL_LIT), _ceilK[f])
	if lit: mask |= 1
	if lion.floor >= 0 and lion.floor < world.litFloors.size() and world.litFloors[lion.floor]: mask |= Lion.LIGHT_LAYER
	gfx.setLitFloors(mask)
	# the fog belongs to where you stand: a thin pale haze on a lit floor instead of the night fog,
	# so the far end of the corridor stays visible
	var hemiT := 0.68 if out else (0.55 if roof else (0.6 if (lit or G.power) else BLACKOUT_AMBIENT))
	var fogD := 0.012 if rig.mode == "top" else (0.0105 if roof else (0.012 if out else (LIT_FOG if lit else 0.017)))
	var fogC := Mat.col(0x0d0b0c if (roof or out) else (LIT_FOG_COLOR if lit else 0x02040a))
	gfx.updateAmbient(dt, hemiT, roof or out, fogC, fogD, player.pos)
	updateWeather(dt, roof or out)
	gfx.setNightVision(player.nvg, weather.flash, dt)
	if flare.visible: flareLight.light_energy = Gfx.lightEnergy(30 + randf() * 15)

## The power cut. Until the generators are back on, what still burns inside (the few lit stores,
## the neon signs, the floor guide strips, a faulty fixture here and there) glows at BLACKOUT of
## its strength and the dark floors' ambient drops to BLACKOUT_AMBIENT. Exit signs stay as they are.
const BLACKOUT := 0.3
const BLACKOUT_AMBIENT := 0.4
var _neonK := 1.0
var _neonBase := {}   # material -> its full colour
func applyBlackout() -> void:
	var k := 1.0 if G.power else BLACKOUT
	pool.blackout = k
	if is_equal_approx(k, _neonK) and not _neonBase.is_empty(): return
	_neonK = k
	var mats: Array = []
	for n in world.neonMats: mats.append(n.mat)
	for pg in Tex._neonPages: mats.append(pg.mat)
	mats.append_array(World.neonCache.values())
	for m in mats:
		if not (m is StandardMaterial3D): continue
		if not _neonBase.has(m): _neonBase[m] = Mat.get_color(m)
		Mat.set_brightness(m, _neonBase[m], k)
	pool.refreshSigns()

## The storm (weather.gd): lightning through the skylights and windows, rain and thunder.
var weather := Weather.new()
var rain: Rain
var bolt: Lightning
func updateWeather(dt: float, outside: bool) -> void:
	weather.update(dt, func(close: bool, k: float): audio.thunder(close, not outside, k))
	var k: float = weather.flash
	gfx.setLightning(k, outside)
	rain.update(player.floor > 0 and rig.mode != "top", outside, camera.global_position, player.pos, k)
	pool.skyFlash = k
	bolt.update(weather)
	if WP.skyMat:
		WP.skyMat.set_shader_parameter("flash", k)
		WP.skyMat.set_shader_parameter("boltDir", Vector3(cos(weather.boltAz), 0.35, sin(weather.boltAz)).normalized())
	var win: StandardMaterial3D = world.M.window   # the curtain walls: the night outside goes white
	win.emission_enabled = k > 0.0
	if k > 0.0: win.emission = Color(0.85, 0.9, 1.0); win.emission_energy_multiplier = 1.0 * k
	# rain: on the roof far above you inside (louder near the top, faint underground), all around you outside
	var pf: int = player.floor
	var inK := 0.0 if outside else (0.15 if pf == 0 else 0.35 + 0.65 * float(pf - C.GROUND) / float(C.TOP - C.GROUND))
	audio.rain(inK, 1.0 if outside else 0.0, dt)

func updateFinale(dt: float) -> void:
	if G.step == ST_SURVIVE:
		G.surviveT -= dt
		var s := maxi(0, ceili(G.surviveT))
		hud.timer("HELICOPTER ETA %d:%02d" % [s / 60, s % 60])
		if G.surviveT < 35 and not heli.g.visible:
			heli.g.visible = true; heli.sound = audio.helicopter()
			hud.say([["you", "I hear it! Rotors!"]])
		if G.surviveT <= 0:
			setStep(ST_PAD); hud.timer("")
			hud.say([["radio", "We're down! Get on the pad, NOW!", 3]])
			if lion.floor == C.ROOF: lion.flee({"f": C.TOP - 2, "x": 60.0, "z": 0.0})
	if heli.g.visible:
		G.heliT += dt
		var k := 1.0 if G.step >= ST_PAD else clampf(1 - G.surviveT / 35, 0, 1)
		var hover := Vector3(C.HELIPAD.x + 8, C.ROOF * C.H + 16, C.HELIPAD.z)
		var from := Vector3(380, 140, -120)
		var e := 1 - pow(1 - k, 2)
		var x := lerpf(from.x, hover.x, e)
		var z := lerpf(from.z, hover.z, e)
		var y := lerpf(from.y, hover.y, e)
		if G.step >= ST_PAD:
			G.landT += dt; y = lerpf(hover.y, C.ROOF * C.H + 1.8, clampf(G.landT / 5, 0, 1))
		var hx := lerpf(hover.x, C.HELIPAD.x, clampf(G.landT / 5, 0, 1)) if G.step >= ST_PAD else x
		heli.g.position = Vector3(hx, y + sin(G.time * 1.3) * 0.3, z)
		heli.rotor.rotation.y += dt * 30
		if heli.g.has_meta("tail"): (heli.g.get_meta("tail") as Node3D).rotation.x += dt * 55
		(heli.blink.material_override as StandardMaterial3D).albedo_color.a = 1.0 if sin(G.time * 6) > 0.5 else 0.1
		if heli.sound:
			heli.sound.setPos({"x": heli.g.position.x, "y": heli.g.position.y, "z": heli.g.position.z})
			heli.sound.setVol(0.9)
		heliSpot.light_energy = Gfx.lightEnergy(400)
		heliSpot.position = heli.g.position + Vector3(-1.6, -1.35, 0)   # under the nose, clear of the hull
		var sweep: float = G.time * 0.7
		heliSpotTarget = Vector3(C.HELIPAD.x + cos(sweep) * 10, C.ROOF * C.H, C.HELIPAD.z + sin(sweep * 1.3) * 12)
		if heliSpot.position.distance_to(heliSpotTarget) > 0.01: heliSpot.look_at(heliSpotTarget)
		if lion.floor == C.ROOF and not (lion.state in [Lion.ST.FLEE, Lion.ST.KILL, Lion.ST.IDLE]):
			if U.hypot(lion.pos.x - heliSpotTarget.x, lion.pos.z - heliSpotTarget.z) < 5:
				lion.roarCall(0.9, false)
				lion.flee({"f": C.TOP - 2, "x": 60.0, "z": 0.0})
				hud.say([["you", "The searchlight — it's backing off!"]])
	if G.step == ST_PAD and G.phase == "playing" and player.floor == C.ROOF and U.hypot(player.pos.x - C.HELIPAD.x, player.pos.z - C.HELIPAD.z) < C.HELIPAD.r: win()

## test hook: advance the simulation without rendering
func sim(seconds: float, dt: float = 1.0 / 30) -> void:
	var t := 0.0
	while t < seconds:
		update(dt); input.pressed.clear(); t += dt
