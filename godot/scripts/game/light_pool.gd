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
var _byFloor := {}                    # f -> PackedInt32Array of source indices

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
	for i in sources.size():
		var s: Dictionary = sources[i]
		s.flick = 1.0; s.flickT = randf() * 5
		if _truthy(s.get("flicker", false)):
			if not _flickering.has(s.f): _flickering[s.f] = []
			_flickering[s.f].append(s)
		var f: int = s.f
		if not _byFloor.has(f): _byFloor[f] = PackedInt32Array()
		_byFloor[f].append(i)

static func _truthy(v) -> bool:
	return v is String or (v is bool and v)

## Three units -> Godot light energy (also used for the hemisphere/torch/moon lights in Gfx).
static func energy(threeIntensity: float) -> float: return threeIntensity * THREE_TO_GODOT

static func _isOn(s: Dictionary, powerFloors: Array) -> bool:
	return bool(powerFloors[s.f]) if s.get("power", false) else bool(s.on)

func update(dt: float, px: float, py: float, pz: float, floor_: int, powerFloors: Array) -> void:
	# flicker state for the sources on the floors that are drawn (two either side of yours)
	for ff in range(floor_ - 2, floor_ + 3):
		for s in _flickering.get(ff, []): _flick(s, dt)
	_assign(dt, px, py, pz, floor_, powerFloors)

func _flick(s: Dictionary, dt: float) -> void:
	s.flickT -= dt
	if s.flickT <= 0:
		var fl = s.flicker
		if fl is String and fl == "dying": # mostly dark; a stutter of flashes now and then, like a dying tube
			if s.flick > 0.5 or randf() < 0.55:
				s.flick = 0.05 if randf() < 0.2 else 0.0
				s.flickT = 0.05 + randf() * 0.1 if randf() < 0.3 else 1 + randf() * 5
			else:
				s.flick = 0.6 + randf() * 0.4; s.flickT = 0.03 + randf() * 0.12
		elif fl is String and fl == "strobe": # bursts of rapid blinking, then steady for a while
			var bn: int = s.get("burstN", 0)
			s.burstN = bn - 1 if bn > 0 else (4 + int(randf() * 10) if randf() < 0.35 else 0)
			if s.burstN > 0:
				s.flick = 0.0 if s.flick > 0.5 else 1.0; s.flickT = 0.04 + randf() * 0.07
			else:
				s.flick = 0.0 if randf() < 0.3 else 1.0; s.flickT = 0.5 + randf() * 3
		else:
			var burst := randf() < 0.25
			s.flick = randf() * 0.3 if burst else 0.8 + randf() * 0.2
			s.flickT = 0.04 + randf() * 0.12 if burst else 0.3 + randf() * 4
		var sm = s.get("signMat")
		if sm:
			if not s.has("signBase"): s.signBase = Mat.get_color(sm)
			Mat.set_brightness(sm, s.signBase, 0.12 + s.flick * 0.88)

func _assign(dt: float, px: float, py: float, pz: float, floor_: int, powerFloors: Array) -> void:
	timer -= dt
	var n := lights.size()
	if timer <= 0:
		timer = 0.2
		var cand: Array = []
		# your floor, plus the switched-on ceiling lights of the floors just above and below (seen
		# across the atrium); those rank behind your own floor's
		for ff in [floor_, floor_ - 1, floor_ + 1]:
			if ff != floor_ and (ff < 0 or ff >= powerFloors.size() or not powerFloors[ff]): continue
			var idxs: PackedInt32Array = _byFloor.get(ff, PackedInt32Array())
			for i in idxs:
				var s: Dictionary = sources[i]
				if ff != floor_ and not s.get("power", false): continue
				if not _isOn(s, powerFloors): continue
				var d := U.hypot(s.x - px, s.y - py, s.z - pz)
				if d > s.distance + (18 if s.get("power", false) else 34): continue
				cand.append(Vector2(d - s.intensity * 0.2 + (0.0 if ff == floor_ else OTHER_FLOOR_PENALTY), i))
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
			var m: int = 0xFFFFF if s.f == floor_ else FloorBuilder.layerBit(s.f)
			if l.light_cull_mask != m: l.light_cull_mask = m
			fade[li] = minf(1.0, fade[li] + dt * 3)
			intensity[li] = s.intensity * (POWER_BOOST if s.get("power", false) else 1.0) * (s.flick if _truthy(s.get("flicker", false)) else 1.0) * fade[li] if _isOn(s, powerFloors) else 0.0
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
