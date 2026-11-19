class_name LightPool
extends RefCounted
## Port of src/lights.js. A fixed pool of point lights that follows the player. The world records
## thousands of light sources as data ({f, x, y, z, color, intensity, distance, on, power?, flicker?,
## signMat?} in Three.js units); only the nearest ones on the player's floor are real OmniLight3Ds.
##
## Units: Three.js r160 (physically based) point light of intensity I (candela), cutoff distance D
## and decay k lights a Lambert surface with  albedo/PI * I * d^-k * (1 - (d/D)^4)^2 * N.L.
## Godot's omni light uses the same window function (omni_range = D, omni_attenuation = k) and
## its energy E gives  albedo * E * d^-k * ... * N.L, so E = I / PI reproduces the browser lighting.

const DECAY := 1.6
const THREE_TO_GODOT := 1.0 / PI
const OTHER_FLOOR_PENALTY := 12.0     # score added to a lit lamp on the floor above/below (m)
const POWER_BOOST := 1.8             # mains ceiling lights (power: true) once their floor is switched on

var sources: Array
var lights: Array[OmniLight3D] = []
var srcOf := PackedInt32Array()      # source index per light (-1 = free)
var fade := PackedFloat32Array()
var intensity := PackedFloat32Array() # current intensity per light, Three units (JS l.intensity)
var timer := 0.0
var limit := 0                        # how many pool lights may be used (Quality can lower it)
var _flickering := {}                 # f -> the sources on that floor that flicker
## the power cut: the lamps that still burn without mains power (lit stores, live fixtures, signs)
## glow at this share until the power comes back; power lamps, skylights and exit lights (keep) don't
var blackout := 1.0
var _skyWas := 0.0
var skyFlash := 0.0                   # lightning, 0..1: sources with sky: true (skylights) light up
const SKY_DECAY := 0.35   # the flash through a window: an almost even wash out to its range
const SKY_FLASH := 16.0   # skylight lamps: dark, then this many times their intensity at a full flash
var _byFloor := {}                    # f -> PackedInt32Array of source indices
var _seenAcross := {}                 # f -> the mains lamps of f near a void (seen from the floor above/below)
const VOID_REACH := 12.0              # how far from an atrium or light well a lamp still shows through it
const MAX_OTHER_FLOOR := 0.25         # share of the pool that may go to the floors above and below

func _init(parent: Node, sources_: Array, n: int = 32) -> void:
	sources = sources_
	for i in n:
		var l := OmniLight3D.new()
		l.omni_range = 12.0; l.omni_attenuation = DECAY
		l.light_energy = 0.0; l.shadow_enabled = false; l.visible = false
		l.light_specular = 1.0
		parent.add_child(l)
		lights.append(l)
	srcOf.resize(n); srcOf.fill(-1)
	fade.resize(n); intensity.resize(n)
	limit = n
	var pageMats := {}
	for pg in Tex._neonPages: pageMats[pg.mat] = true
	for i in sources.size():
		var s: Dictionary = sources[i]
		s.flick = 1.0; s.flickT = randf() * 5
		# never dim a shared neon atlas page (one light would dim 48 signs); take the base colour
		# now, before any flicker has touched the material
		var sm = s.get("signMat")
		if sm and pageMats.has(sm): s.erase("signMat")
		elif sm and not s.has("signBase"): s.signBase = Mat.get_color(sm)
		if _truthy(s.get("flicker", false)):
			if not _flickering.has(s.f): _flickering[s.f] = []
			_flickering[s.f].append(s)
		var f: int = s.f
		if not _byFloor.has(f): _byFloor[f] = PackedInt32Array()
		_byFloor[f].append(i)
		# P14: lamps of the floors above and below are only seen through the voids
		if s.get("power", false) and _nearVoid(s.x, s.z):
			if not _seenAcross.has(f): _seenAcross[f] = PackedInt32Array()
			_seenAcross[f].append(i)

static func _nearVoid(x: float, z: float) -> bool:
	for r in C.VOIDS:
		var dx := maxf(0.0, maxf(r.minX - x, x - r.maxX))
		var dz := maxf(0.0, maxf(r.minZ - z, z - r.maxZ))
		if dx * dx + dz * dz < VOID_REACH * VOID_REACH: return true
	return false

static func _truthy(v) -> bool:
	return v is String or (v is bool and v)

## Three units -> Godot light energy (also used for the hemisphere/torch/moon lights in Gfx).
static func energy(threeIntensity: float) -> float: return threeIntensity * THREE_TO_GODOT

static func _isOn(s: Dictionary, powerFloors: Array) -> bool:
	return bool(powerFloors[s.f]) if s.get("power", false) else bool(s.on)

var lionFloor := -1   # set by main each frame
func update(dt: float, px: float, py: float, pz: float, floor_: int, powerFloors: Array) -> void:
	# flicker state for the sources on the floors that are drawn (two either side of yours)
	for ff in range(floor_ - 2, floor_ + 3):
		for s in _flickering.get(ff, []): _flick(s, dt)
	# a strike: hand the lamps by the glass their lights at once (they're skipped while it's dark)
	if skyFlash > 0.0 and _skyWas <= 0.0: timer = 0.0
	_skyWas = skyFlash
	_assign(dt, px, py, pz, floor_, powerFloors)

## Faulty lamps no longer blink (fast strobing read as a broken render): a "dying" tube is dead,
## dark with a faint glow left in it, and every other faulty lamp burns steadily. Set once.
func _flick(s: Dictionary, _dt: float) -> void:
	if s.flickT > 1e8: return
	var fl = s.flicker
	s.flick = 0.0 if (fl is String and fl == "dying") else 1.0
	s.flickT = 1e9
	var sm = s.get("signMat")
	if sm: Mat.set_brightness(sm, s.signBase, (0.12 + s.flick * 0.88) * blackout)

## the power coming back or going (main.applyBlackout): the faulty lamps' glass follows
func refreshSigns() -> void:
	for ff in _flickering:
		for s in _flickering[ff]:
			var sm = s.get("signMat")
			if sm and s.flickT > 1e8: Mat.set_brightness(sm, s.signBase, (0.12 + s.flick * 0.88) * blackout)

func _assign(dt: float, px: float, py: float, pz: float, floor_: int, powerFloors: Array) -> void:
	timer -= dt
	var n := lights.size()
	if timer <= 0:
		timer = 0.2
		var cand: Array = []
		var other: Array = []
		# your floor, plus the switched-on ceiling lights of the floors just above and below (seen
		# across the atrium and light wells); those rank behind your own floor's
		for ff in [floor_, floor_ - 1, floor_ + 1]:
			if ff != floor_ and (ff < 0 or ff >= powerFloors.size() or not powerFloors[ff]): continue
			var idxs: PackedInt32Array = _byFloor.get(ff, PackedInt32Array()) if ff == floor_ else _seenAcross.get(ff, PackedInt32Array())
			for i in idxs:
				var s: Dictionary = sources[i]
				if not _isOn(s, powerFloors): continue
				if skyFlash <= 0.0 and s.get("sky", false): continue   # the glass is dark between strikes
				var d := U.hypot(s.x - px, s.y - py, s.z - pz)
				if d > s.distance + (18 if s.get("power", false) else 34): continue
				if ff == floor_: cand.append(Vector2(d - s.intensity * 0.2, i))
				else: other.append(Vector2(d - s.intensity * 0.2 + OTHER_FLOOR_PENALTY, i))
		other.sort()
		cand.append_array(other.slice(0, int(limit * MAX_OTHER_FLOOR)))
		cand.sort()   # by score (x), then index: a stable order like the JS sort
		var chosenList: Array = []
		var chosen := {}
		for c in cand.slice(0, limit):
			chosenList.append(int(c.y)); chosen[int(c.y)] = true
		var free: Array = []
		for li in n:
			if srcOf[li] >= 0 and li < limit and chosen.has(srcOf[li]): chosen.erase(srcOf[li])
			else: free.append(li)
		var k := 0
		for li in free:
			while k < chosenList.size() and not chosen.has(chosenList[k]): k += 1
			if k < chosenList.size() and li < limit:
				var si: int = chosenList[k]
				chosen.erase(si)
				var s: Dictionary = sources[si]
				srcOf[li] = si; fade[li] = 0.0
				var l := lights[li]
				l.position = Vector3(s.x, s.y, s.z); l.light_color = s.color; l.omni_range = s.distance
				# lightning through the glass is a broad wash from a whole window, not a bulb: no shiny
				# highlight in every surface, a soft wide falloff instead of a bright circle
				var sky: bool = s.get("sky", false)
				l.light_specular = 0.0 if sky else 0.5
				l.omni_attenuation = SKY_DECAY if sky else DECAY
				l.light_size = 4.0 if sky else 0.0
			else: srcOf[li] = -1
	for li in n:
		var l := lights[li]
		var si := srcOf[li]
		if si < 0:
			intensity[li] = maxf(0.0, intensity[li] - dt * 40)
		else:
			var s: Dictionary = sources[si]
			# a lamp on another floor lights only that floor (no shadows: it would shine through
			# the slab onto yours)
			var m: int = (0xFFFFF & ~Lion.LIGHT_LAYER) if s.f == floor_ else FloorBuilder.layerBit(s.f)
			if s.f == lionFloor: m |= Lion.LIGHT_LAYER   # the lion is lit by the lamps of its own floor
			if l.light_cull_mask != m: l.light_cull_mask = m
			fade[li] = minf(1.0, fade[li] + dt * 3)
			intensity[li] = s.intensity * (POWER_BOOST if s.get("power", false) else 1.0) * (s.flick if _truthy(s.get("flicker", false)) else 1.0) * fade[li] if _isOn(s, powerFloors) else 0.0
			if not (s.get("power", false) or s.get("sky", false) or s.get("keep", false)): intensity[li] *= blackout
			if s.get("sky", false): intensity[li] = s.intensity * SKY_FLASH * skyFlash   # no moon: lit only by lightning, at once (no fade)
		l.light_energy = intensity[li] * THREE_TO_GODOT
		l.visible = intensity[li] > 0.0

func isLitAt(x: float, z: float, floor_: int) -> bool:
	for li in lights.size():
		var si := srcOf[li]
		if si < 0 or intensity[li] < 1: continue
		var s: Dictionary = sources[si]
		if s.f != floor_: continue
		if U.hypot(s.x - x, s.z - z) < s.distance * 0.45: return true
	return false

## Lights currently assigned (debug / tests).
func activeCount() -> int:
	var c := 0
	for li in lights.size(): if srcOf[li] >= 0: c += 1
	return c
