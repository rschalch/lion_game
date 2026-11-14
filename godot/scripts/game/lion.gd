class_name Lion
extends RefCounted
## The lion: procedural model + multi-floor hunting AI. Ported from src/lion.js.
## new Lion(scene, world, navs, audio, music, hooks) / update(dt, player, env) as in the JS.
## hooks: Dictionary of Callables {onFirstSpotted(), onKill(), onMeatEaten(m), onRemains({f,x,z,big}), onFeed(lion, F)}.
## Points passed to the audio engine are Dictionaries {x, y, z}; headPos() returns a Vector3.

const ST := {
	"WANDER": "wander", "INVESTIGATE": "investigate", "ALERT": "alert", "STALK": "stalk", "CHARGE": "charge",
	"TIRED": "tired", "SEARCH": "search", "MENACE": "menace", "LADDER": "ladder", "FRENZY": "frenzy", "KILL": "kill", "RELOCATE": "relocate", "FLEE": "flee", "IDLE": "idle",
	"FORAGE": "forage", "FEED": "feed", "REST": "rest",
}
const LION_LEAP := Nav.LION_LEAP
const GLB_PATH := "res://assets/lion.glb"

var world: Dictionary
var navs: Array
var audio
var music
var hooks: Dictionary
var m: Dictionary
var gltf = null # {model, wrap, ap, skel, joints, ...} once the GLB is in
var sheenMats: Array = []
var gltfFlip := false
var eyeOffset = null
var headReach := 0.0 # 0 = unknown (JS undefined): falls back to 1.3

var pos := Vector3()
var t := 0.0
var gait := 0.0
var ampS := 0.0
var posture := 0.0
var jawT := 0.0
var headDown := 0.0
var hunger := 0.3
var aggression := 0.0
var sated := 0.0
var feed = null
var meats: Array = []
var foodT := 2.0
var knows := false
var allowRoof := false
var eyeShine := 0.0
var dormant := false
var trail: Array = []
var trailT := 0.0
var sniffT := 4.0
var chainT := 0.0
var roarPose := 0.0
var smell := 0.0
var snarlT := 3.0

var floor := 0
var heading := 0.0
var curSpeed := 0.0
var path = null
var route: Array = []
var trav = null
var goal = null
var awareness := 0.0
var lastSeen = null
var lostTime := 99.0
var vis := 0.0
var pauseT := 3.0
var roarT := 9.0
var ambT := 6.0
var breathT := 2.0
var growlT := 3.0
var stepAcc := 0.0
var huntT := 45.0
var repathT := 0.0
var searchLeft := 0
var state: String = "wander"
var stateTime := 0.0

# fields the JS creates on first use
var player = null
var dist := 0.0
var looking := 0.0
var investigate = null
var burst := 0.0
var lastMenace := -99.0
var men: Dictionary = {}
var tiredT := 0.0
var confusedT := 0.0
var beamT := 0.0
var lad: Dictionary = {}
var rear := 0.0
var rearS := 0.0
var fz = null
var hopY := 0.0
var walkY := 0.0
var headUpT := 0.0
var feedT := 0.0
var chewT := 0.0
var restT := 0.0
var huffT := 0.0
var rageS := 0.0
var _colSets := {} # floor -> ColliderSet over world.floors[f].colliders

func _init(scene: Node, world_: Dictionary, navs_: Array, audio_, music_, hooks_: Dictionary = {}) -> void:
	world = world_; navs = navs_; audio = audio_; music = music_; hooks = hooks_
	m = LionModel.buildLionModel(); scene.add_child(m.root)
	_loadGltf()
	reset({"f": 4, "x": 92.0, "z": 4.0}) # Level 3, East wing

func reset(spawn: Dictionary) -> void:
	floor = spawn.f; pos = Vector3(spawn.x, spawn.f * C.H, spawn.z)
	heading = -PI / 2; curSpeed = 0
	path = null; route = []; trav = null; goal = null
	awareness = 0; lastSeen = null; lostTime = 99; vis = 0
	pauseT = 3; roarT = 9; ambT = 6; breathT = 2; growlT = 3; stepAcc = 0
	huntT = 45; repathT = 0; searchLeft = 0
	state = ST.WANDER; stateTime = 0; feed = null

# ------------------------------------------------------------------------------------ helpers
func _hook(name: String, args: Array = []) -> void:
	var h = hooks.get(name)
	if h is Callable and h.is_valid(): h.callv(args)

static func _P(v) -> Dictionary: return {"x": v.x, "y": v.y, "z": v.z}

## The player's scripted-move flag: JS player.script is player.scripted in the Godot port
## (every Godot Object already has a `script` property).
static func _pscript(p) -> bool:
	var v = p.get("scripted") if p is Dictionary else p.scripted
	return true if v else false

static func _or(p, fallback: Dictionary) -> Dictionary: return p if p != null else fallback

static func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var o := a.duplicate()
	o.merge(b, true)
	return o

static func _pick(arr: Array):
	return null if arr.is_empty() else U.pick(arr)

func _cols(f: int) -> ColliderSet:
	var arr: Array = world.floors[f].colliders
	var cs = _colSets.get(f)
	if cs == null or cs.all.size() != arr.size() or not is_same(cs.all, arr):
		cs = ColliderSet.new(arr); _colSets[f] = cs
	return cs

var nav: NavGrid:
	get: return navs[floor]

func headPos() -> Vector3:
	if gltf != null and gltf.joints.head != null:
		var sk: Skeleton3D = gltf.skel
		var o: Vector3 = sk.get_bone_global_pose(gltf.joints.head.b).origin
		if sk.is_inside_tree(): return sk.global_transform * o
		return m.root.transform * (_rel(sk, m.root) * o)
	return Vector3(pos.x + sin(heading) * 1.38, pos.y + 1.48, pos.z + cos(heading) * 1.38)

## sounds from the lion get quieter (but never silent) through floors
func _vol(v: float, p) -> float: return v * pow(0.55, absi(floor - p.floor))

func roarCall(power: float = 1.0, grunts: bool = true) -> void:
	audio.roar(_P(headPos()), power, grunts); jawT = 2.6; roarPose = 2.8
	if trav == null: pauseT = maxf(pauseT, 3)

func setState(s: String) -> void:
	state = s; stateTime = 0; looking = 0; headDown = 0
	path = null; route = []; goal = null
	if s != ST.FORAGE and s != ST.FEED: feed = null
	match s:
		ST.CHARGE:
			burst = 4.5 + 2.5 * hunger + 2 * aggression
			roarCall(1.2, false)
			aggression = minf(1, aggression + 0.06)
			music.stinger()
		ST.MENACE:
			lastMenace = t
			men = {"t": 0.0, "dur": U.rand(7, 12) * (1 - 0.3 * aggression), "dir": 1 if randf() < 0.5 else -1, "r": U.rand(5.5, 7),
				"lunge": 0.0, "lungeT": U.rand(2.5, 4), "growlT": 3.0, "nerve": 0.0, "lost": 0.0, "decided": false, "blockT": 0.0}
			roarCall(1.3, false); music.stinger()
			aggression = minf(1, aggression + 0.03)
		ST.ALERT: audio.snarl(_P(headPos()), 0.8); jawT = 1.0
		ST.SEARCH: searchLeft = 3 + roundi(aggression * 2); pauseT = 0
		ST.TIRED: tiredT = 3.5 - aggression * 1.5
		ST.STALK:
			if not knows:
				knows = true; aggression = maxf(aggression, 0.35)
				_hook("onFirstSpotted")

# ------------------------------------------------------------------------------------ movement
# Speeds: it walks everywhere (1.3-2.8 m/s). It only runs to attack: the charge and the bluff lunge.
func canUse(link: Dictionary) -> bool:
	if link.type == "climb": return allowRoof
	if link.type == "ladder": return false # lions don't climb ladders: escalators, or the facade to the roof
	return true

func goTo(target: Dictionary) -> bool:
	goal = target; trav = null
	if target.f == floor: route = []; path = _find(pos.x, pos.z, target.x, target.z, target.get("y")); return path != null
	var r = Nav.planRoute(world.links, {"f": floor, "x": pos.x, "z": pos.z}, target, canUse)
	if r == null or r.is_empty(): route = []; path = null; return false
	route = r; _pathToEntry()
	return path != null

# Mezzanines: the nav grid is flat, so a deck and the floor under it share cells. Paths
# between the two levels go by the deck's stairs; on the deck it walks straight.
func _deckAt(x: float, z: float, y: float):
	for k in world.floors[floor].decks:
		var r: Dictionary = k.rect
		if x > r.minX and x < r.maxX and z > r.minZ and z < r.maxZ and y > k.top - 0.7: return k
	return null

func _stairAt(x: float, z: float):
	for k in world.floors[floor].decks:
		var r: Dictionary = k.stair
		if x > r.minX - 0.3 and x < r.maxX + 0.3 and z > r.minZ - 0.3 and z < r.maxZ + 0.3: return k
	return null

func _find(sx: float, sz: float, tx: float, tz: float, ty = null):
	var decks: Array = world.floors[floor].decks
	if decks.is_empty(): return nav.findPath(sx, sz, tx, tz)
	var P = player
	var L = _deckAt(sx, sz, hopY)
	var T = _deckAt(tx, tz, ty) if ty != null else null
	if ty == null and P != null and P.floor == floor and U.hypot(P.pos.x - tx, P.pos.z - tz) < 8: T = _deckAt(tx, tz, P.lift)
	var S = null if L != null else _stairAt(sx, sz)
	if S != null: # on a flight of stairs: carry on up or down it, whichever way the target lies
		if is_same(S, T): return [S.head.duplicate(), {"x": tx, "z": tz}]
		var g = null if T != null else nav.findPath(S.foot.x, S.foot.z, tx, tz)
		if T == null: return [S.foot.duplicate()] + (g if g != null else [])
	if is_same(L, T): return [{"x": tx, "z": tz}] if L != null else nav.findPath(sx, sz, tx, tz)
	var out: Array = []
	var x := sx
	var z := sz
	if L != null or S != null:
		var k = L if L != null else S
		if L != null: out.append(k.head.duplicate())
		out.append(k.foot.duplicate()); x = k.foot.x; z = k.foot.z
	var gx: float = T.foot.x if T != null else tx
	var gz: float = T.foot.z if T != null else tz
	var g = nav.findPath(x, z, gx, gz)
	if g == null: return null
	out.append_array(g)
	if T != null: out.append_array([T.foot.duplicate(), T.head.duplicate(), {"x": tx, "z": tz}])
	return out

func _pathToEntry() -> void:
	var step: Dictionary = route[0]
	var entry: Dictionary = step.link.a if step.forward else step.link.b
	path = _find(pos.x, pos.z, entry.x, entry.z)
	if path == null: path = [{"x": entry.x, "z": entry.z}]

func turnToward(want: float, dt: float, rate: float) -> float:
	var diff := U.wrapAngle(want - heading)
	heading = U.wrapAngle(heading + clampf(diff, -rate * dt, rate * dt))
	return U.wrapAngle(want - heading)

## returns true when the final destination has been reached
func follow(dt: float, speed: float, accel: float = 4) -> bool:
	if trav != null: _traverse(dt, speed); return false
	if path == null or path.is_empty():
		if route.size():
			var step: Dictionary = route.pop_front()
			var pts: Array = step.link.pts.duplicate()
			if not step.forward: pts.reverse()
			var endF: int = step.link.b.f if step.forward else step.link.a.f
			var len := 0.0
			for i in range(1, pts.size()): len += U.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z)
			trav = {"pts": pts, "len": len, "d": 0.0, "endF": endF, "link": step.link}
			if step.link.type != "esc": audio.scratch(_P(pos), 0.5)
			return false
		curSpeed = U.approach(curSpeed, 0, dt * 8)
		return true
	var p: Dictionary = path[0]
	var dx: float = p.x - pos.x
	var dz: float = p.z - pos.z
	var d := sqrt(dx * dx + dz * dz)
	if d < 0.35: path.pop_front(); return false
	var diff := turnToward(atan2(dx, dz), dt, 6.0 if speed > 5 else 3.4)
	var align := maxf(0.15, cos(diff))
	curSpeed = U.approach(curSpeed, speed * align, dt * accel * (2.5 if speed > 5 else 1.0))
	var stp := minf(d, curSpeed * dt)
	pos.x += (dx / d) * stp; pos.z += (dz / d) * stp
	pos = Phys.resolveCircle(pos, 0.5, _cols(floor), walkY + LION_LEAP, hopY)
	pos.y = floor * C.H + hopY
	return false

func _traverse(dt: float, speed: float) -> void:
	var tr: Dictionary = trav
	var v := maxf(1.3, speed * tr.link.speed)
	curSpeed = v
	tr.d = minf(tr.len, tr.d + v * dt)
	var rem: float = tr.d
	var pts: Array = tr.pts
	for i in range(1, pts.size()):
		var a: Dictionary = pts[i - 1]
		var b: Dictionary = pts[i]
		var seg := U.hypot(b.x - a.x, b.y - a.y, b.z - a.z)
		if rem <= seg or i == pts.size() - 1:
			var u := minf(1, rem / seg) if seg > 0 else 1.0
			pos = Vector3(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.z + (b.z - a.z) * u)
			if U.hypot(b.x - a.x, b.z - a.z) > 0.2: turnToward(atan2(b.x - a.x, b.z - a.z), dt, 6)
			break
		rem -= seg
	floor = clampi(roundi(pos.y / C.H), 0, C.ROOF)
	if tr.d >= tr.len:
		floor = tr.endF; pos.y = floor * C.H; trav = null
		if route.size(): _pathToEntry()
		elif goal != null:
			path = _find(pos.x, pos.z, goal.x, goal.z, goal.get("y"))
			if path == null: path = []

# ------------------------------------------------------------------------------------ perception
func visibility(p, d: float, env: Dictionary, dx: float, dz: float) -> float:
	if trav != null or _pscript(p) or p.floor != floor or (p.ramp and floor != p.floor): return 0.0
	# in the dark with the torch off it only makes you out up close; smell does the rest (_scent)
	var range_ := 60.0 if env.get("flashOnLion", false) else 45.0 if p.flashlight else 24.0 if env.get("playerLit", false) else 6.0
	var dull := 0.45 if state == ST.FEED else 0.7 if state == ST.REST else 1.0 # head down in its meal
	if d > range_ * dull * (1 + 0.3 * aggression): return 0.0
	if d > 3 and state != ST.MENACE:
		var fx := sin(heading)
		var fzz := cos(heading)
		if (dx * fx + dz * fzz) / d < cos(1.25): return 0.0 # ~145 degree field of view
	var grid: PackedByteArray = nav.opaqueLow if (p.crouching and not (p.lift > 0.4)) else nav.opaque
	if not nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, grid): return 0.0
	var v := 0.25
	if env.get("playerLit", false): v = 0.8
	if p.flashlight: v = maxf(v, 1.0)
	if env.get("flashOnLion", false): v = 1.7
	if p.crouching: v *= 0.45
	if p.speed > 0.5: v *= 1.25
	return v

func hearNoise(f: int, x: float, z: float, radius: float) -> bool:
	if state in [ST.CHARGE, ST.KILL, ST.FLEE, ST.TIRED, ST.RELOCATE, ST.MENACE, ST.LADDER, ST.FRENZY]: return false
	if f == C.ROOF and not allowRoof: return false
	if dormant and f != floor: return false
	if confusedT > 0 and f != floor: return false # lost you up a ladder: doesn't know how to follow
	var ax: float = (C.ATRIUM.minX + C.ATRIUM.maxX) / 2
	var nearA := func(px: float, pz: float) -> bool: return U.hypot(px - ax, pz) < 18
	var floorPen := absi(f - floor) * (5 if (nearA.call(x, z) and nearA.call(pos.x, pos.z)) else 11)
	var d := U.hypot(x - pos.x, z - pos.z) + floorPen
	if d > radius * (1 + 0.8 * aggression + 0.3 * hunger) * (0.4 if state == ST.FEED else 0.7 if state == ST.REST else 1.0): return false
	if state == ST.FEED: # lifts its head, growls toward the sound, keeps eating
		if headUpT > 0: awareness = minf(0.9, awareness + 0.05); return true
		turnToward(atan2(x - pos.x, z - pos.z), 1, 1.5)
		audio.growl(_P(headPos()), 0.6, 1.4); jawT = 0.8; headUpT = 2.5
		awareness = minf(0.9, awareness + 0.15)
		return true
	if state == ST.STALK or state == ST.ALERT:
		lastSeen = {"f": f, "x": x, "z": z}; lostTime = minf(lostTime, 1)
		if state == ST.ALERT: awareness += 0.2
		return true
	var err := minf(4, d * 0.1 * (1 - 0.5 * aggression))
	var wasInvestigating := state == ST.INVESTIGATE
	setState(ST.INVESTIGATE)
	var g := _or(navs[f].randomPointNear(x + U.rand(-err, err), z + U.rand(-err, err), 1.5), {"x": x, "z": z})
	investigate = {"f": f, "x": g.x, "z": g.z}
	goTo(investigate)
	if d < 9: awareness = maxf(awareness, 0.45)
	if not wasInvestigating and randf() < 0.5: audio.growl(_P(headPos()), 0.45, 1.3)
	return true

## Ops room switched the lights on: a nervous animal bolts for the dark.
func lightsOn(f: int, litFloors: Array) -> void:
	if floor != f or state in [ST.CHARGE, ST.KILL, ST.FLEE]: return
	roarCall(1.0, false)
	var dark := []
	for k in C.FLOORS:
		if not litFloors[k] and k != f: dark.append(k)
	var tf: int = U.pick(dark) if dark.size() else (f + 2) % C.FLOORS
	setState(ST.RELOCATE)
	var wp: Dictionary = U.pick(world.floors[tf].wanderPoints)
	goTo({"f": tf, "x": wp.x, "z": wp.z, "y": wp.get("y")})

func forceHunt(p) -> void:
	knows = true
	lastSeen = {"f": p.floor, "x": p.pos.x, "z": p.pos.z}
	setState(ST.INVESTIGATE)
	investigate = lastSeen.duplicate()
	goTo(investigate)

# ------------------------------------------------------------------------------------ main update
func update(dt: float, p, env: Dictionary) -> void:
	t += dt; stateTime += dt
	if confusedT > 0: confusedT -= dt
	if not dormant and state != ST.FEED: hunger = minf(1, hunger + dt / 600)
	if sated > 0: sated -= dt
	# speed multiplier: the hunt grows wilder; a full belly makes it lazy
	var sm := (1 + 0.25 * aggression + 0.1 * hunger) * (0.85 if sated > 0 else 1.0)
	var dx: float = p.pos.x - pos.x
	var dz: float = p.pos.z - pos.z
	player = p
	var same: bool = p.floor == floor and trav == null
	# on a mezzanine above it (or below it) you're not "right there", even straight overhead
	var dy: float = absf(p.pos.y - pos.y)
	var d := U.hypot(dx, dz) + (dy * 1.5 if (same and dy > 1.6) else 0.0)
	dist = d if same else d + absf(p.pos.y - pos.y) * 2
	var v := 0.0 if state in [ST.FLEE, ST.KILL, ST.RELOCATE] else visibility(p, d, env, dx, dz)
	vis = v
	if v > 0:
		lastSeen = {"f": p.floor, "x": p.pos.x, "z": p.pos.z}; lostTime = 0
		var rate := v * (1.5 - minf(1.2, d / 25)) * (2.0 if state == ST.SEARCH else 1.0) * (1 + aggression)
		awareness = minf(1.5, awareness + rate * dt)
		if d < 2.8: awareness = 1.5
	else:
		lostTime += dt
		var hot := state == ST.CHARGE or state == ST.STALK or state == ST.MENACE
		awareness = maxf(0, awareness - dt * (0.05 if hot else 0.1))

	# sound through floors: quieter and muffled
	var fd := absi(p.floor - floor)
	audio.lionOccl = minf(1, fd * 0.4 + (0.15 if dist > 60 else 0.0))
	_scent(dt, p, same, d)
	_beamCue(dt, p, same, d, env, v)

	# perception-driven transitions
	_foodCheck(dt)
	if state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.FORAGE, ST.REST]:
		if awareness >= 1 and (v > 0 or smell > 0.55): setState(ST.STALK)
		elif v > 0 and awareness > 0.35: setState(ST.ALERT)
	elif state == ST.FEED:
		# busy eating: it only drops its meal when it is sure you're there
		if awareness >= 1 and (v > 0 or smell > 0.7): audio.snarl(_P(headPos()), 0.9); setState(ST.STALK)
		elif v > 0 and awareness > 0.7: setState(ST.ALERT)
	if same and state != ST.FLEE and state != ST.KILL and not _pscript(p) and d < (headReach if headReach > 0 else 1.3) + (0.9 if state == ST.CHARGE else 0.5):
		setState(ST.KILL)
		_hook("onKill")

	match state:
		ST.WANDER: _wander(dt, sm, p)
		ST.INVESTIGATE: _investigate(dt, sm)
		ST.ALERT: _alert(dt, p, v, d)
		ST.STALK: _stalk(dt, sm, p, v, d, env)
		ST.MENACE: _menace(dt, sm, p, v, d, env)
		ST.LADDER: _ladder(dt, sm, p, v, d)
		ST.FRENZY: _frenzy(dt, sm, p, v, d)
		ST.CHARGE: _charge(dt, sm, p, v)
		ST.TIRED: _tired(dt, v)
		ST.SEARCH: _search(dt, sm)
		ST.RELOCATE:
			if follow(dt, 2.6): setState(ST.WANDER); pauseT = 2
		ST.KILL: _kill(dt, p, dx, dz, d)
		ST.FLEE:
			if follow(dt, 2.8): setState(ST.IDLE)
		ST.IDLE: curSpeed = U.approach(curSpeed, 0, dt * 6); posture = U.approach(posture, 1, dt)
		ST.FORAGE: _forageStep(dt, sm)
		ST.FEED: _feedStep(dt)
		ST.REST: _restStep(dt)
	if state != ST.KILL and state != ST.FLEE and state != ST.IDLE: _ambient(dt, p)
	_hop(dt, p, same, d)
	_animate(dt, p)

# Smell + close-range hearing. The closer it is, the surer it gets — darkness and crouching
# don't hide your scent or your breathing. It also follows the trail you leave behind.
func _scent(dt: float, p, same: bool, d: float) -> void:
	trailT -= dt
	if trailT <= 0 and not _pscript(p):
		trailT = 1.5
		var last = trail[trail.size() - 1] if trail.size() else null
		if last == null or last.f != p.floor or U.hypot(last.x - p.pos.x, last.z - p.pos.z) > 1.5:
			trail.append({"f": p.floor, "x": p.pos.x, "z": p.pos.z, "t": t})
			if trail.size() > 50: trail.pop_front()
	smell = 0
	if dormant or trav != null or state in [ST.KILL, ST.FLEE, ST.RELOCATE]: return
	# smell + breathing: ~10 m (the meat in its jaws masks your scent while it eats)
	var range_ := (10 + 3 * hunger + 2 * aggression) * (0.5 if state == ST.FEED else 1.0)
	if same and d < range_:
		var prox := 1 - d / range_
		smell = prox
		var moving := (1.2 if p.crouching else 2.0) if p.speed > 0.5 else 1.0
		awareness = minf(1.5, awareness + (0.35 + 0.65 * prox) * 0.45 * moving * (1 + aggression) * dt)
		if prox > 0.35:
			var err := (1 - prox) * 4
			lastSeen = {"f": p.floor, "x": p.pos.x + U.rand(-err, err) * dt * 10, "z": p.pos.z + U.rand(-err, err) * dt * 10}
			if state != ST.STALK and state != ST.CHARGE: lostTime = minf(lostTime, 1.5)
			else: lostTime = 0
		sniffT -= dt * (1 + prox * 2)
		if sniffT <= 0: sniffT = U.rand(2.5, 4.5); audio.sniff(_P(headPos()), 0.35 + 0.4 * prox); headDown = 1
		if (state == ST.WANDER or state == ST.SEARCH or state == ST.REST) and awareness > 0.3 and stateTime > 1.5:
			setState(ST.INVESTIGATE)
			var err2 := (1 - prox) * 7
			var g := _or(nav.randomPointNear(p.pos.x + U.rand(-err2, err2), p.pos.z + U.rand(-err2, err2), 1.5), {"x": p.pos.x, "z": p.pos.z})
			investigate = {"f": p.floor, "x": g.x, "z": g.z}; goTo(investigate)
		return
	# trail: crossing a fresh scent line makes it follow toward the newest point it can find
	if (state == ST.WANDER or state == ST.SEARCH) and stateTime > 2:
		for i in range(trail.size() - 1, -1, -1):
			var q: Dictionary = trail[i]
			if t - q.t > 50 + 40 * hunger: break
			if q.f == floor and U.hypot(q.x - pos.x, q.z - pos.z) < 2.5:
				var newer: Array = trail.slice(i).filter(func(r): return r.f == floor)
				var tgt: Dictionary = newer[mini(newer.size() - 1, 4)]
				audio.sniff(_P(headPos()), 0.45)
				setState(ST.INVESTIGATE); investigate = {"f": tgt.f, "x": tgt.x, "z": tgt.z}; goTo(investigate)
				break

# A flashlight in a dark mall is a beacon: even facing away, it notices the light moving on
# walls and floor and comes to see what it is. Shining it right at it is faster.
func _beamCue(dt: float, p, same: bool, d: float, env: Dictionary, v: float) -> void:
	var calm: bool = state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE]
	if not p.flashlight or not same or dormant or not calm or v > 0 or d > 50 + 15 * aggression: beamT = maxf(0, beamT - dt); return
	if not nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, nav.opaque): beamT = maxf(0, beamT - dt); return
	beamT = beamT + dt * (3.0 if env.get("flashOnLion", false) else 1.0) * (1 + aggression)
	if beamT < 1.4: return
	beamT = 0
	if state == ST.INVESTIGATE and investigate != null and U.hypot(investigate.x - p.pos.x, investigate.z - p.pos.z) < 6: return
	var err := minf(8, d * 0.15)
	var g := _or(nav.randomPointNear(p.pos.x + U.rand(-err, err), p.pos.z + U.rand(-err, err), 2), {"x": p.pos.x, "z": p.pos.z})
	setState(ST.INVESTIGATE)
	heading = atan2(p.pos.x - pos.x, p.pos.z - pos.z) * 0.5 + heading * 0.5
	investigate = {"f": p.floor, "x": g.x, "z": g.z}; goTo(investigate)
	awareness = maxf(awareness, 0.25)
	if randf() < 0.6: audio.growl(_P(headPos()), 0.6, 1.6); jawT = 0.8

# The man went up (or down) the service ladder. A lion can't climb a ladder and doesn't know
# the building, so it can't simply take the escalators to where he went: it tries the
# ladder, fails, and loses it.
func onPlayerLadder(f: int) -> void:
	if dormant or floor != f or trav != null: return
	var hunting: bool = state in [ST.STALK, ST.CHARGE, ST.MENACE, ST.ALERT, ST.TIRED] or \
		(knows and state in [ST.INVESTIGATE, ST.SEARCH] and dist < 35)
	confusedT = 35
	if not hunting: return
	var LADDER: Dictionary = C.LADDER
	var base := _or(nav.randomPointNear(LADDER.x, LADDER.spotZ + 1.4, 0.6), {"x": LADDER.x, "z": LADDER.spotZ + 1.4})
	setState(ST.LADDER)
	lad = {"phase": "run", "base": base, "tries": 0, "tryT": 0.0, "sndT": 0.0}
	lastSeen = {"f": floor, "x": base.x, "z": base.z}
	if not goTo(_merge({"f": floor}, base)): setState(ST.FRENZY)

func _ladder(dt: float, sm: float, p, v: float, d: float) -> void:
	var Lr := lad
	var LADDER: Dictionary = C.LADDER
	if v > 0 and p.floor == floor: awareness = 1.2; setState(ST.STALK); return
	if Lr.phase == "run":
		var arrived := follow(dt, 7.2 * sm, 6)
		if arrived or U.hypot(pos.x - Lr.base.x, pos.z - Lr.base.z) < 0.8 or stateTime > 25: Lr.phase = "try"; Lr.tryT = 0.0; curSpeed = 0
		return
	# trying to climb: rear up against the ladder, claw at the rungs, slide back down
	curSpeed = U.approach(curSpeed, 0, dt * 10)
	turnToward(atan2(LADDER.x - pos.x, LADDER.z - pos.z), dt, 6)
	Lr.tryT += dt
	var T := 1.7
	var ph: float = Lr.tryT / T
	if ph < 0.3: rear = ph / 0.3
	elif ph < 0.75: rear = 1
	else: rear = maxf(0.15, 1 - (ph - 0.75) / 0.25)
	Lr.sndT -= dt
	if ph > 0.3 and ph < 0.75 and Lr.sndT <= 0:
		Lr.sndT = 0.35
		var lp := {"x": LADDER.x, "y": floor * C.H + 2.2, "z": LADDER.z}
		audio.scratch(lp, 0.8); audio.clank(lp, 0.5)
	if Lr.tryT >= T:
		Lr.tryT = 0.0; Lr.tries += 1
		audio.thump(_P(pos), 0.7)
		if Lr.tries == 1 or Lr.tries == 3: audio.snarl(_P(headPos()), 0.95); jawT = 1.2
		if Lr.tries >= 3 + (1 if randf() < 0.5 else 0):
			rear = 0; roarCall(1.25, false)
			setState(ST.FRENZY)

# Frustrated: tears around the floor blindly, roaring and knocking things over, then gives up.
func _frenzy(dt: float, sm: float, p, v: float, d: float) -> void:
	if fz == null: fz = {}
	if stateTime < dt * 1.5: fz.dur = U.rand(9, 14); fz.sndT = 1.5; path = null
	if v > 0 and p.floor == floor and d < 15: awareness = 1.3; setState(ST.CHARGE); return
	rear = 0
	if path == null or path.is_empty():
		var q = nav.randomPointNear(pos.x + U.rand(-22, 22), pos.z + U.rand(-10, 10), 6)
		if q != null: path = _find(pos.x, pos.z, q.x, q.z)
		route = []
	if follow(dt, 6.2 * sm, 5): path = null
	fz.sndT -= dt
	if fz.sndT <= 0:
		fz.sndT = U.rand(1.4, 2.6)
		var r := randf()
		var ps := {"x": pos.x, "y": pos.y + 1, "z": pos.z}
		if r < 0.3: roarCall(1.0, false)
		elif r < 0.6: audio.snarl(_P(headPos()), 0.9); jawT = 1.1
		else: audio.crash(ps, 0.7)
	if stateTime > fz.dur:
		# lost him: search this floor around the ladder, and don't pick up his trail upstairs for a while
		lastSeen = {"f": floor, "x": C.LADDER.x, "z": C.LADDER.spotZ + 4}
		huntT = maxf(huntT, 60)
		awareness = 0.3
		setState(ST.SEARCH); searchLeft = 2

func _pickWander(p) -> Dictionary:
	var huntBias := (0.3 + 0.45 * aggression) * (0.3 if sated > 0 else 1.0) if knows else 0.0
	var f := floor
	if dormant:
		var wps: Array = world.floors[f].wanderPoints
		var wp = _pick(wps.filter(func(w): return w.x > 10))
		if wp == null: wp = _pick(wps)
		return {"f": f, "x": wp.x, "z": wp.z}
	var playerFloorOk: bool = p.floor < C.ROOF or allowRoof
	if randf() < huntBias and playerFloorOk:
		f = p.floor
		var q = navs[f].randomPointNear(p.pos.x, p.pos.z, U.lerp(22, 8, aggression))
		if q != null: return _merge({"f": f}, q)
	elif randf() < 0.35:
		f = int(floor_rand())
		if world.litFloors[f]: f = floor
	if f == C.ROOF and not allowRoof: f = C.FLOORS - 1
	var wp: Dictionary = U.pick(world.floors[f].wanderPoints)
	return {"f": f, "x": wp.x, "z": wp.z, "y": wp.get("y")}

static func floor_rand() -> float: return floorf(randf() * C.FLOORS)

func _wander(dt: float, sm: float, p) -> void:
	posture = U.approach(posture, 0, dt)
	roarT -= dt
	if roarT <= 0:
		roarT = U.rand(28, 50) * (1 - 0.5 * aggression) * (1.6 if sated > 0 else 1.0)
		if not dormant: roarCall(1.1, true); pauseT = 4; path = null; route = []; trav = null
	if knows and trav == null:
		huntT -= dt * (0.4 if sated > 0 else 1.0)
		if huntT <= 0: # picks up the scent
			huntT = U.lerp(70, 22, aggression)
			if p.floor < C.ROOF or allowRoof:
				var err := U.lerp(16, 4, aggression)
				var q = navs[p.floor].randomPointNear(p.pos.x + U.rand(-err, err), p.pos.z + U.rand(-err, err), 3)
				if q != null: setState(ST.INVESTIGATE); investigate = _merge({"f": p.floor}, q); goTo(investigate); return
	if pauseT > 0 and trav == null:
		pauseT -= dt; curSpeed = U.approach(curSpeed, 0, dt * 6); headDown = 1
		return
	headDown = 0
	if path == null and trav == null and route.is_empty():
		if not goTo(_pickWander(p)): pauseT = 1
		return
	if follow(dt, 1.6 * sm): path = null; route = []; pauseT = U.rand(1.5, 5) * (1 - 0.5 * aggression)

func _investigate(dt: float, sm: float) -> void:
	posture = U.approach(posture, 0.3, dt)
	if not looking:
		if path == null and trav == null and route.is_empty() and investigate != null: goTo(investigate)
		# in the finale it's coming for you on the roof: a fast hunting lope; otherwise it walks
		var hunting: bool = allowRoof and investigate != null and investigate.f == C.ROOF
		if follow(dt, (4.2 if hunting else 2.1) * sm): looking = 4
	else:
		looking -= dt; headDown = 1
		curSpeed = U.approach(curSpeed, 0, dt * 6)
		heading = U.wrapAngle(heading + sin(t * 1.3) * dt * 1.4)
		if looking <= 0: looking = 0; setState(ST.WANDER); pauseT = 1

func _alert(dt: float, p, v: float, d: float) -> void:
	looking = 0
	curSpeed = U.approach(curSpeed, 0, dt * 6)
	posture = U.approach(posture, 0.5, dt * 2)
	if lastSeen != null: turnToward(atan2(lastSeen.x - pos.x, lastSeen.z - pos.z), dt, 2.5)
	if awareness >= 1: setState(ST.STALK)
	elif v > 0 and p.sprinting and d < 16: setState(ST.CHARGE)
	elif lostTime > 2.5 and lastSeen != null: setState(ST.INVESTIGATE); investigate = lastSeen; goTo(lastSeen)
	elif v > 0 and awareness < 0.15: setState(ST.WANDER)

func _stalk(dt: float, sm: float, p, v: float, d: float, env: Dictionary) -> void:
	looking = 0
	posture = U.approach(posture, 1, dt * 2)
	repathT -= dt
	if lastSeen != null and (repathT <= 0 or (path == null and trav == null)): goTo(lastSeen); repathT = 1.6 if dist > 80 else 0.6
	follow(dt, (1.3 + 0.6 * aggression) * sm)
	growlT -= dt
	if growlT <= 0:
		growlT = U.rand(3, 6)
		if d < 12 and randf() < 0.5: audio.snarl(_P(headPos()), 0.7); jawT = 1.1
		else: audio.growl(_P(headPos()), 0.6, U.rand(1.4, 2.4)); jawT = 0.7
	var chargeDist := 10 + 6 * aggression
	if v > 0 and (d < chargeDist or p.sprinting or (env.get("flashOnLion", false) and d < 18)):
		# it doesn't always attack at once: often it circles you first, roaring with rage
		var pMenace := 0.8 - 0.45 * aggression - 0.2 * hunger + (0.2 if sated > 0 else 0.0)
		if not p.sprinting and d > 4 and t - lastMenace > 25 and randf() < pMenace: setState(ST.MENACE)
		else: setState(ST.CHARGE)
	elif lostTime > 3.5: setState(ST.SEARCH)

# Menace: pace a circle around the man, head low, eyes on him, snarling; bluff lunges.
# Running or stepping in -> real charge. Holding your ground with the light in its eyes may
# make it back off (less likely as the hunt grows wilder).
func _menace(dt: float, sm: float, p, v: float, d: float, env: Dictionary) -> void:
	var M := men
	posture = U.approach(posture, 0.6, dt * 2)
	M.t += dt
	if v > 0: M.lost = 0.0
	else: M.lost += dt
	if env.get("flashOnLion", false) and not p.sprinting and d < 9: M.nerve += dt
	else: M.nerve = maxf(0, M.nerve - dt * 0.5)
	# exits
	if p.sprinting and v > 0: setState(ST.CHARGE); return
	if d < 3.2 and not M.lunge: setState(ST.CHARGE); return
	if M.lost > 2.5: setState(ST.SEARCH); return
	if M.nerve > 1.5: M.dur = maxf(M.dur, M.t + 1.5) # a stare-down holds it in place
	if M.nerve > 5 and not M.decided:
		M.decided = true
		if randf() >= 0.6 - 0.5 * aggression - 0.3 * hunger + (0.3 if sated > 0 else 0.0): setState(ST.CHARGE); return
	if M.decided and M.nerve > 5:
		audio.growl(_P(headPos()), 0.8, 2.2); jawT = 1.2
		# cowed: slinks away out of sight (ignores you while retreating), then resumes hunting
		var ax: float = pos.x - p.pos.x
		var az: float = pos.z - p.pos.z
		var al := U.hypot(ax, az)
		if al == 0: al = 1
		var away = navs[floor].randomPointNear(pos.x + ax / al * 18, pos.z + az / al * 18, 6)
		setState(ST.RELOCATE)
		if away == null or not goTo(_merge({"f": floor}, away)):
			var wp = _pick(world.floors[floor].wanderPoints)
			if wp != null: goTo(_merge({"f": floor}, wp))
		awareness = 0.3; lastMenace = t; return
	if M.t > M.dur: setState(ST.CHARGE); return
	# bluff lunge: a few fast steps at you, then stop dead and snarl
	if M.lunge:
		M.lunge -= dt
		var ddx: float = p.pos.x - pos.x
		var ddz: float = p.pos.z - pos.z
		turnToward(atan2(ddx, ddz), dt, 8)
		if d > 3.6: path = [{"x": p.pos.x, "z": p.pos.z}]; route = []; follow(dt, 6.5 * sm, 8)
		else: curSpeed = U.approach(curSpeed, 0, dt * 14)
		if M.lunge <= 0: M.lunge = 0.0; audio.snarl(_P(headPos()), 0.95); jawT = 1.3; M.growlT = 2.0
		return
	M.lungeT -= dt
	if M.lungeT <= 0 and d > 4.5 and d < 9: M.lunge = 0.55; M.lungeT = U.rand(3.5, 6); return
	# circle: aim for a point on the ring a little ahead of the current angle
	var ang: float = atan2(pos.z - p.pos.z, pos.x - p.pos.x) + M.dir * 0.55
	var tx: float = p.pos.x + cos(ang) * M.r
	var tz: float = p.pos.z + sin(ang) * M.r
	if not nav.isFree(tx, tz) or not nav.lineClear(pos.x, pos.z, tx, tz, nav.blocked, 0.5):
		M.dir = -M.dir; M.blockT += dt
		ang = atan2(pos.z - p.pos.z, pos.x - p.pos.x) + M.dir * 0.55
		tx = p.pos.x + cos(ang) * M.r; tz = p.pos.z + sin(ang) * M.r
	path = [{"x": tx, "z": tz}]; route = []
	follow(dt, 1.5 * sm, 3)
	M.growlT -= dt
	if M.growlT <= 0:
		M.growlT = U.rand(2.2, 4)
		var r := randf()
		if r < 0.45: audio.snarl(_P(headPos()), 0.85); jawT = 1.2
		elif r < 0.85: audio.growl(_P(headPos()), 0.8, U.rand(1.6, 2.6)); jawT = 0.9
		else: roarCall(1.1, false)

func _charge(dt: float, sm: float, p, v: float) -> void:
	posture = U.approach(posture, 0, dt * 4)
	repathT -= dt
	var tgt = {"f": p.floor, "x": p.pos.x, "z": p.pos.z} if v > 0 else lastSeen
	if tgt != null and (repathT <= 0 or (path == null and trav == null)): goTo(tgt); repathT = 1.0 if dist > 60 else 0.25
	if v > 0 and trav == null and nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, nav.blocked, 0.3):
		route = []; path = [{"x": p.pos.x, "z": p.pos.z}]
	var arrived := follow(dt, 8.6 * sm, 6)
	burst -= dt
	if burst <= 0: setState(ST.TIRED)
	elif v == 0 and arrived: setState(ST.SEARCH)

func _tired(dt: float, v: float) -> void:
	tiredT -= dt
	if lastSeen != null and path == null and trav == null: goTo(lastSeen)
	follow(dt, 1.6)
	if tiredT <= 0:
		if v > 0: awareness = 1.2; setState(ST.STALK)
		else: setState(ST.SEARCH)

func _search(dt: float, sm: float) -> void:
	posture = U.approach(posture, 0.3, dt)
	if pauseT > 0: pauseT -= dt; curSpeed = U.approach(curSpeed, 0, dt * 6); headDown = 1; return
	headDown = 0
	if path == null and trav == null and route.is_empty():
		if searchLeft <= 0: awareness = minf(awareness, 0.3); setState(ST.WANDER); pauseT = 1; return
		var c: Dictionary = lastSeen if lastSeen != null else {"f": floor, "x": pos.x, "z": pos.z}
		var q := _or(navs[c.f].randomPointNear(c.x, c.z, 8), c)
		goTo({"f": c.f, "x": q.x, "z": q.z}); searchLeft -= 1
		if path == null and route.is_empty(): pauseT = 1
		return
	if follow(dt, 1.9 * sm): path = null; route = []; pauseT = U.rand(0.8, 2)

func _kill(dt: float, p, dx: float, dz: float, d: float) -> void:
	turnToward(atan2(dx, dz), dt, 10)
	var stop := (headReach if headReach > 0 else 1.3) + 0.45
	if d > stop:
		var s := minf(d - stop, 5 * dt)
		pos.x += (dx / d) * s; pos.z += (dz / d) * s; curSpeed = 5
	else: curSpeed = U.approach(curSpeed, 0, dt * 10)
	jawT = 1

func flee(target: Dictionary) -> void: setState(ST.FLEE); goTo(target)

# It bounds onto low furniture in its way, and if you climb onto something to get away it
# simply jumps up after you (a lion clears 2 m without trying).
func _hop(dt: float, p, same: bool, d: float) -> void:
	if trav != null: hopY = 0; walkY = 0; return
	var cols := _cols(floor)
	# the walkable level it's on (stairs, cinema tiers, a mezzanine deck); it leaps from there
	walkY = Phys.supportAt(pos.x, pos.z, hopY + 0.45, cols, 0.25, true)
	var target := Phys.supportAt(pos.x, pos.z, walkY + LION_LEAP + 0.05, cols, 0.25)
	if same and p.lift > 0.3 and d < 2.4 and (state == ST.CHARGE or state == ST.KILL): target = maxf(target, minf(p.lift, 2.1))
	var prev := hopY
	hopY = minf(target, prev + dt * 7) if target > prev else maxf(target, prev - dt * 6)
	if hopY - prev > 0.02 and prev < 0.05 and dist < 30: audio.thump(_P(pos), 0.4)
	pos.y = floor * C.H + hopY

# ------------------------------------------------------------------------------------ hunger & food
# It escaped from the show hungry. Hunger builds slowly (it never goes down on its own); when
# it's hungry enough and not busy with you it goes looking for food: butchers and grills, the
# food court kitchens, the food trucks... or the raw meat you throw. While it eats its senses
# are dulled (head down, mouth full); after a real meal it's sated for a few minutes: lazier,
# less curious, more likely to bluff than to charge.
func _foodCheck(dt: float) -> void:
	foodT -= dt
	if foodT > 0: return
	foodT = 1
	if dormant or trav != null: return
	var calm: bool = state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.REST]
	# thrown meat: a strong, fresh smell that carries between floors
	var best = null
	var bd := INF
	for mt in meats:
		if mt.get("eaten", false) or not mt.get("landed", false) or (mt.f == C.ROOF and not allowRoof): continue
		var d := U.hypot(mt.x - pos.x, mt.z - pos.z) + absi(mt.f - floor) * 12
		if d < (30 + 30 * hunger) * (0.5 if sated > 0 else 1.0) and d < bd: best = mt; bd = d
	var feedMeat = feed.get("meat") if feed != null else null
	if best != null and not is_same(feedMeat, best):
		# even mid-hunt a hungry lion can be bought off with meat, if you're not right in front of it
		var tempted: bool = calm or state == ST.FORAGE or \
			(state in [ST.ALERT, ST.STALK, ST.SEARCH] and hunger > 0.45 and dist > 7)
		if tempted and (state != ST.FORAGE or feedMeat == null): _forage({"f": best.f, "x": best.x, "z": best.z, "meat": best, "dur": U.rand(12, 18), "meal": 0.45}); return
	if state == ST.WANDER and hunger > 0.5 and sated <= 0 and stateTime > 3 and randf() < 0.12:
		var sp = null
		var sd := INF
		for s in world.foodSpots:
			if s.left <= 0 or s.f == C.ROOF: continue
			var d := (U.hypot(s.x - pos.x, s.z - pos.z) + absi(s.f - floor) * 40) * U.rand(0.6, 1.4)
			if d < sd: sd = d; sp = s
		if sp != null: _forage({"f": sp.f, "x": sp.x, "z": sp.z, "spot": sp, "dur": U.rand(25, 40), "meal": 0.75})

func _forage(target: Dictionary) -> void:
	var q = navs[target.f].randomPointNear(target.x, target.z, 1.5) if target.f >= 0 and target.f < navs.size() else null
	if q != null: target.ex = q.x; target.ez = q.z
	else: target.ex = target.x; target.ez = target.z
	setState(ST.FORAGE); feed = target
	if not goTo({"f": target.f, "x": target.ex, "z": target.ez}): feed = null; setState(ST.WANDER); pauseT = 1; return
	audio.sniff(_P(headPos()), 0.5); headDown = 1

func _forageStep(dt: float, sm: float) -> void:
	var F = feed
	if F == null or (F.get("meat") != null and F.meat.get("eaten", false)): feed = null; setState(ST.WANDER); return
	posture = U.approach(posture, 0.2, dt)
	if stateTime > 1.5: headDown = 0
	if path == null and trav == null and route.is_empty(): goTo({"f": F.f, "x": F.ex, "z": F.ez})
	var near: bool = floor == F.f and trav == null and U.hypot(F.ex - pos.x, F.ez - pos.z) < 1.2
	# it trots to fresh meat; it strolls to the kitchens
	if follow(dt, (2.8 if F.get("meat") != null else 2.1) * sm) or near:
		setState(ST.FEED); feed = F; feedT = F.dur; chewT = 0.6; headUpT = 0
		_hook("onFeed", [self, F])
		return
	if stateTime > 150: feed = null; setState(ST.WANDER)

func _feedStep(dt: float) -> void:
	var F = feed
	curSpeed = U.approach(curSpeed, 0, dt * 8)
	posture = U.approach(posture, 0.85, dt * 2)
	headUpT = headUpT - dt
	headDown = 0 if headUpT > 0 else 1
	if F == null: setState(ST.WANDER); return
	if stateTime < 1: turnToward(atan2(F.x - pos.x, F.z - pos.z), dt, 3)
	var meat = F.get("meat")
	if meat != null and not meat.get("eaten", false) and stateTime > 0.8: meat.eaten = true; _hook("onMeatEaten", [meat])
	if not F.get("placed", false) and stateTime > 1: # what it's tearing at ends up on the floor under its jaws
		F.placed = true
		_hook("onRemains", [{"f": floor, "x": pos.x + sin(heading) * 1.2, "z": pos.z + cos(heading) * 1.2, "big": meat == null}])
	chewT -= dt
	if chewT <= 0 and headUpT <= 0:
		chewT = U.rand(1.0, 2.4)
		audio.feeding(_P(headPos()), 1.0 if dist < 50 else 0.6); jawT = 0.45
		if randf() < 0.25: audio.growl(_P(headPos()), 0.35, 1.2)
	hunger = maxf(0, hunger - (F.meal / F.dur) * dt)
	feedT -= dt
	if feedT <= 0:
		if F.get("spot") != null: F.spot.left -= 1
		sated = 60.0 if meat != null else U.rand(150, 210)
		feed = null
		setState(ST.REST); restT = U.rand(3, 6) if meat != null else U.rand(15, 25)
		if meat == null and randf() < 0.6: audio.growl(_P(headPos()), 0.5, 3) # a long contented rumble

func _restStep(dt: float) -> void:
	curSpeed = U.approach(curSpeed, 0, dt * 6)
	posture = U.approach(posture, 1, dt)
	restT -= dt
	if restT <= 0: setState(ST.WANDER); pauseT = 2

# The lion is never silent for long: breathing, growls, claws on shutters, things knocked over.
func _ambient(dt: float, p) -> void:
	var ps := {"x": pos.x, "y": pos.y + 1, "z": pos.z}
	if curSpeed > 0.3:
		stepAcc += curSpeed * dt
		var stride := 1.6 if curSpeed > 4.5 else 0.9
		if stepAcc > stride:
			stepAcc = 0
			if dist < 40: audio.thump({"x": pos.x, "y": pos.y, "z": pos.z}, _vol(0.9 if curSpeed > 4.5 else 0.22, p))
			if dist < 30 and randf() < (0.8 if curSpeed > 4.5 else 0.3): audio.chain(ps, _vol(0.35 if curSpeed > 4.5 else 0.16, p))
	# charging: hard, rasping huffs between the roars
	huffT = huffT - dt
	if state == ST.CHARGE and stateTime > 1.6 and huffT <= 0 and dist < 45:
		huffT = U.rand(3.2, 4.5); audio.huff(_P(headPos()), _vol(0.85, p)); jawT = 0.9
	breathT -= dt
	if breathT <= 0:
		breathT = 0.9 if state == ST.TIRED else U.rand(2.2, 3.6)
		if dist < 16 or state == ST.TIRED: audio.pant(_P(headPos()), 0.6 if state == ST.TIRED else 0.3)
	ambT -= dt
	if ambT <= 0 and (dormant or state == ST.FEED or state == ST.REST): ambT = U.rand(10, 20); return
	if ambT <= 0:
		ambT = U.rand(6, 14) * (1 - 0.5 * aggression)
		var r := randf()
		var v := _vol(1, p)
		if r < 0.3: audio.growl(_P(headPos()), 0.55 * v + 0.05, U.rand(1.2, 2.2)); jawT = 0.8
		elif r < 0.5: audio.scratch(ps, 0.45 * v + 0.05)
		elif r < 0.65: audio.crash(ps, 0.5 * v + 0.05)
		elif r < 0.85: audio.pant(_P(headPos()), 0.4 * v + 0.05)
		else: audio.thump(ps, 0.5 * v + 0.05)

# ------------------------------------------------------------------------------------ animation
func _animate(dt: float, p) -> void:
	var root: Node3D = m.root
	root.position = pos
	root.rotation.y = heading
	var sp := curSpeed
	var st := state
	var gallop := sp > 4.5
	# stride frequency: walk ~0.9 Hz, gallop ~2.3 Hz
	gait += dt * ((2.3 + sp * 0.08) if gallop else (0.35 + sp * 0.33) if sp > 0.05 else 0.0) * PI * 2
	var amp := minf(0.95 if gallop else 0.55, 0.15 + sp * 0.17) if sp > 0.05 else 0.0
	ampS = U.approach(ampS, amp, dt * 4)
	var c := posture                         # 0 upright .. 1 crouched stalk
	var kill := st == ST.KILL
	var killT := minf(1, stateTime * 4) if kill else 0.0
	var off := [0.5, 0.6, 0, 0.1] if gallop else [0.25, 0.75, 0, 0.5] # LF RF LH RH (cycle fractions)
	var legs: Array = m.legs
	for i in legs.size():
		var leg: Dictionary = legs[i]
		var ph: float = gait + off[i] * PI * 2
		var sw := sin(ph) * ampS            # + = foot back
		var lift := maxf(0, -cos(ph)) * ampS # swing phase lift
		if leg.front:
			leg.hip.rotation.x = sw + 0.45 * c - 1.3 * killT
			leg.knee.rotation.x = lift * 1.4 - 0.9 * c + 0.2 * killT
			leg.ankle.rotation.x = -lift * 0.8 + 0.45 * c - 0.6 * killT
		else:
			leg.hip.rotation.x = sw * 0.9 - 0.35 * c - 0.25 * killT
			leg.knee.rotation.x = -lift * 0.8 + 0.7 * c - 0.3 * killT
			leg.ankle.rotation.x = lift * 1.2 - 0.35 * c + 0.4 * killT
	for cg in m.claws: cg.scale = Vector3.ONE * U.approach(cg.scale.x, 1.0 if (kill or st == ST.CHARGE) else 0.4, dt * 6)
	# body: lowered in the stalk, rocking spine in the gallop, rearing in the pounce
	var bob := sin(gait * 2) * 0.06 if gallop else absf(sin(gait)) * 0.025 * (1.0 if sp > 0.05 else 0.0)
	var breathe := sin(t * (9.0 if st == ST.TIRED else 2.0))
	rearS = U.approach(rearS, rear if st == ST.LADDER else 0.0, dt * 5)
	var rr := rearS
	var scrab := sin(t * 22) * 0.25 if rr > 0.6 else 0.0
	var torso: Node3D = m.torso
	torso.position.y = 0.98 - 0.28 * c + bob + 0.25 * killT + 0.55 * rr
	torso.position.z = 0.4 * killT
	torso.rotation.x = sin(gait) * 0.09 if gallop else -0.55 * killT + 0.04 * c - 1.0 * rr
	torso.rotation.z = 0.0 if gallop else sin(gait) * 0.025 * ampS
	torso.scale = Vector3(1 + breathe * 0.012, 1 + breathe * 0.018, 1)
	# head + neck
	roarPose -= dt
	var look := 0.0
	if st in [ST.ALERT, ST.STALK, ST.CHARGE, ST.KILL, ST.MENACE] and p.floor == floor:
		var lim := 1.5 if st == ST.MENACE else 0.9
		look = clampf(U.wrapAngle(atan2(p.pos.x - pos.x, p.pos.z - pos.z) - heading), -lim, lim)
	elif sp < 0.3: look = sin(t * 0.4) * 0.6 # scanning
	var neckX := 0.12 + sin(gait) * 0.04 * (1.0 if sp > 0.05 else 0.0)
	if headDown: neckX = 0.55 + sin(t * 7) * 0.05        # sniffing the floor
	if st == ST.FEED and not (headUpT > 0): neckX = 0.7 + maxf(0, sin(t * 3.1)) * 0.14 + sin(t * 11) * 0.03 # tearing at the meat
	if c > 0.3: neckX = U.lerp(neckX, 0.42, c)              # head low, level with the shoulders
	if gallop: neckX = 0.25
	if roarPose > 0: neckX = -0.35                          # head thrown up to roar
	if kill: neckX = 0.1
	var neck: Node3D = m.neck
	var head: Node3D = m.head
	neck.rotation.x = U.approach(neck.rotation.x, neckX, dt * 3)
	neck.rotation.y = U.approach(neck.rotation.y, look * 0.5, dt * 3)
	head.rotation.y = U.approach(head.rotation.y, look * 0.5, dt * 4)
	head.rotation.x = U.approach(head.rotation.x, -0.1 if roarPose > 0 else c * 0.1, dt * 3)
	jawT -= dt
	var jawOpen := (0.75 if (roarPose > 0 or kill) else 0.5) if jawT > 0 else (0.12 + 0.05 * sin(t * 3)) if (st == ST.STALK or st == ST.CHARGE) else 0.03
	m.jaw.rotation.x = U.approach(m.jaw.rotation.x, jawOpen, dt * 7)
	var flat := 1.0 if st in [ST.STALK, ST.CHARGE, ST.KILL, ST.ALERT, ST.MENACE, ST.LADDER, ST.FRENZY] else 0.0
	for i in m.ears.size():
		var e: Node3D = m.ears[i]
		e.rotation.x = U.approach(e.rotation.x, flat * 0.9, dt * 5)
		e.rotation.z = U.approach(e.rotation.z, (-1.0 if i else 1.0) * (flat * 0.6 + 0.1 * sin(t * 0.7 + i)), dt * 5)
	# tail: lazy sway, lashing when agitated, tip flicks
	var agit := 1.0 if st in [ST.STALK, ST.CHARGE, ST.ALERT, ST.MENACE, ST.LADDER, ST.FRENZY] else 0.0
	var tail: Array = m.tail
	for i in tail.size():
		var sg: Node3D = tail[i]
		var k := float(i) / tail.size()
		sg.rotation.x = ((-0.2 if gallop else -0.75 + 0.3 * agit) if i == 0 else 0.12 + 0.05 * sin(t * 2 + i) + (-0.15 if i > 7 else 0.0))
		sg.rotation.y = sin(t * (1.2 + agit * 4) - i * 0.5) * (0.06 + 0.12 * agit) * (0.5 + k)
	# the chain swings with the stride
	var links: Array = m.chainLinks
	for i in links.size():
		var l: Node3D = links[i]
		l.rotation.x = sin(gait * 2 + i * 0.6) * 0.25 * ampS - (sp * 0.05) * (1.0 if i == 0 else 0.0)
		l.rotation.z = sin(gait + i) * 0.15 * ampS
	if gltf != null:
		var gl: Dictionary = gltf
		# moonlit sheen grows with distance so its silhouette reads far down a dark corridor
		var sheen := 0.06 + 0.3 * clampf((dist - 10) / 35, 0, 1) * (1.0 if p.floor == floor else 0.0)
		for sm2 in sheenMats: sm2.emission_energy_multiplier = sheen
		if gl.ap != null: gl.ap.advance(dt)
		var J: Dictionary = gl.joints
		var sk: Skeleton3D = gl.skel
		var turn := func(j, side: float, up: float = 0.0, roll: float = 0.0) -> void:
			if j == null: return
			var q: Quaternion = sk.get_bone_pose_rotation(j.b) if j.animated else j.rest
			if side: q = q * Quaternion(j.side, side)
			if up: q = q * Quaternion(j.up, up)
			if roll: q = q * Quaternion(j.fwd, roll)
			sk.set_bone_pose_rotation(j.b, q)
		# legs order in the procedural rig: LF, RF, LH, RH (same as J.legs)
		for i in legs.size():
			var leg: Dictionary = legs[i]
			var a = J.legs[i][0]
			var b = J.legs[i][1]
			var cc = J.legs[i][2]
			if rr > 0.05: # reared up on the ladder: forepaws high on the rungs, scrabbling
				if leg.front: turn.call(a, -1.5 * rr + scrab * (1.0 if leg.side > 0 else -1.0)); turn.call(b, 0.5 * rr); turn.call(cc, -0.4 * rr)
				else: turn.call(a, 0.5 * rr); turn.call(b, -0.2 * rr); turn.call(cc, 0.3 * rr)
				continue
			if kill: # forelegs reach out to the sides, claws first; hind legs bunched to spring
				var kt := killT
				if leg.front: turn.call(a, -0.75 * kt, 0.0, leg.side * 0.35 * kt); turn.call(b, 0.25 * kt); turn.call(cc, -0.5 * kt)
				else: turn.call(a, -0.35 * kt); turn.call(b, 0.55 * kt); turn.call(cc, -0.3 * kt)
				continue
			turn.call(a, leg.hip.rotation.x); turn.call(b, leg.knee.rotation.x); turn.call(cc, leg.ankle.rotation.x)
		turn.call(J.spine, 0.0 if kill else torso.rotation.x * 0.5)
		turn.call(J.neck, (neck.rotation.x - 0.12) * 0.6, neck.rotation.y * 0.6)
		turn.call(J.neck1, (neck.rotation.x - 0.12) * 0.4, neck.rotation.y * 0.4)
		# attack face: snarling jaw on the charge; on the kill a wide gape, then snapping bites,
		# head cocked and thrashing
		var jaw: float = m.jaw.rotation.x * 0.9
		var hx := head.rotation.x
		var hy := head.rotation.y
		var roll := 0.0
		if st == ST.CHARGE:
			jaw = maxf(jaw, 0.4 + 0.12 * sin(t * 11) + 0.08 * sin(t * 23))
			hx -= 0.12; roll = sin(t * 1.7) * 0.08 # head up, face to you
		elif kill:
			var kt := stateTime
			jaw = minf(1.05, kt * 3) if kt < 0.75 else 0.25 + 0.8 * absf(sin((kt - 0.75) * 9))
			hx += -0.3 * minf(1, kt * 2)
			roll = 0.3 * minf(1, kt * 3) + (sin(kt * 31) * 0.12 if kt > 0.75 else 0.0)
			hy += sin(kt * 23) * 0.1 if kt > 0.75 else 0.0
		elif st == ST.LADDER and rr > 0.05:
			hx -= 0.35 * rr; jaw = maxf(jaw, 0.35 + 0.15 * sin(t * 9))
		elif st == ST.FRENZY:
			jaw = maxf(jaw, 0.3 + 0.1 * sin(t * 7))
		elif st == ST.MENACE:
			jaw = maxf(jaw, 0.28 + 0.1 * sin(t * 5)); hx -= 0.05
		elif st == ST.STALK and dist < 10:
			jaw = maxf(jaw, 0.18 + 0.06 * sin(t * 4)) # lips parted, fangs showing
		turn.call(J.head, hx, hy, roll)
		turn.call(J.jaw, jaw)
		for i in J.tail.size():
			var sg: Node3D = tail[mini(tail.size() - 1, i * 2 + 1)]
			turn.call(J.tail[i], (sg.rotation.x - 0.12) * 0.5, sg.rotation.y * 1.6)
		# rearing pivots about the hind feet (~1 m behind centre): lift and pull back to keep them planted
		var ra := 0.95 * rr
		var wrap: Node3D = gl.wrap
		wrap.position.y = -0.22 * c + bob * 0.5 + 0.12 * killT + 1.0 * sin(ra)
		wrap.rotation.x = -0.12 * killT - ra
		wrap.position.z = -1.0 * (1 - cos(ra))
	m.eyeMat.emission_energy_multiplier = 0.3 + 6 * eyeShine
	var rage := 1.0 if (st == ST.CHARGE or kill or st == ST.MENACE) else 0.35 if st == ST.STALK else 0.0
	rageS = U.approach(rageS, rage, dt * 3)
	var facing := clampf((sin(heading) * (p.pos.x - pos.x) + cos(heading) * (p.pos.z - pos.z)) / maxf(0.1, dist), 0, 1)
	var em: StandardMaterial3D = m.eyeSpriteMat
	em.no_depth_test = gltf != null
	var op := minf(1, 0.06 * (1.0 if p.floor == floor else 0.0) + eyeShine + 0.75 * rageS) * (facing if gltf != null else 1.0)
	var ec := Color(0.85 + 0.15 * rageS, 1 - 0.6 * rageS, 0.48 - 0.4 * rageS).linear_to_srgb() # Three's setRGB is linear
	em.albedo_color = Color(ec.r, ec.g, ec.b, op)

# ------------------------------------------------------------------------------------ the GLB lion
## The rigged lion (assets/lion.glb) replaces the procedural meshes when present. The procedural
## rig keeps driving posture; the GLB plays its clip (looped) and the AI's joint angles are added
## on top of the skeleton's bones, like the JS's GLTFLoader + AnimationMixer path.
func _loadGltf() -> void:
	if not ResourceLoader.exists(GLB_PATH): return
	var ps = load(GLB_PATH)
	if ps is PackedScene: _useGltf(ps.instantiate())

static func _rel(node: Node, ancestor: Node) -> Transform3D:
	var tr := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D: tr = (n as Node3D).transform * tr
		n = n.get_parent()
	return tr

static func _meshBox(model: Node, space: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = _rel(mi, space) * (mi as MeshInstance3D).get_aabb()
		if first: box = b; first = false
		else: box = box.merge(b)
	return box

func _useGltf(model: Node3D) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var o := mi as MeshInstance3D
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		o.extra_cull_margin = 16384 # frustumCulled = false (skinned bounds don't follow the pose)
		for si in o.mesh.get_surface_count():
			var src = o.get_active_material(si)
			if not (src is StandardMaterial3D): continue
			var mt: StandardMaterial3D = src.duplicate()
			# mane/fur cards: cut-out instead of blended so they sort correctly in the dark
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mt.alpha_scissor_threshold = 0.45
			mt.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			mt.cull_mode = BaseMaterial3D.CULL_DISABLED
			if mt.albedo_texture:
				mt.emission_enabled = true
				mt.emission = Mat.col(0x8fa0c0)
				mt.emission_texture = mt.albedo_texture
				mt.emission_energy_multiplier = 0.07
				sheenMats.append(mt)
			o.set_surface_override_material(si, mt)
	# normalise: longest horizontal axis -> 3.3 m nose to tail tip, feet on the floor, facing +z
	var size := _meshBox(model, model).size
	var wrap := Node3D.new(); wrap.name = "GltfWrap"
	var inner := Node3D.new(); inner.name = "GltfInner"
	inner.add_child(model); wrap.add_child(inner)
	if size.x > size.z: inner.rotation.y = -PI / 2
	var k := 3.3 / maxf(size.x, size.z) # nose to tail tip (the whole rig is then scaled by the root's 1.1)
	inner.scale = Vector3.ONE * k
	var b2 := _meshBox(model, wrap)
	var cen := b2.get_center()
	inner.position = Vector3(-cen.x, -b2.position.y, -cen.z)
	if gltfFlip: wrap.rotation.y = PI
	# hide the procedural meshes, keep its groups (and the eye glow) for the AI's posture logic
	var root: Node3D = m.root
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if not (mi in m.eyeSprites): mi.visible = false
	root.add_child(wrap)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0] if model.find_children("*", "AnimationPlayer", true, false).size() else null
	gltf = {"model": model, "wrap": wrap, "skel": sk, "ap": null, "clips": []}
	var animated := {}
	if ap != null and ap.get_animation_list().size():
		var names := ap.get_animation_list()
		gltf.clips = names
		var anim: Animation = ap.get_animation(names[0])
		anim.loop_mode = Animation.LOOP_LINEAR # Three's clipAction loops by default
		for ti in anim.get_track_count(): animated[str(anim.track_get_path(ti).get_concatenated_subnames())] = true
		ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		ap.play(names[0])
		gltf.ap = ap
	# Map the AI's procedural joints onto the skeleton. For each bone we precompute the lion's
	# side axis (x) and up axis (y) in the bone's own frame, so the same angles work on any rig.
	var toRoot := _rel(sk, root) # skeleton space -> lion root space (root's own transform excluded)
	var re := RegEx.new(); re.compile("_\\d+$")
	var bones := {}
	for bi in sk.get_bone_count(): bones[re.sub(sk.get_bone_name(bi), "")] = bi
	var bind := func(name: String):
		if not bones.has(name): return null
		var bi: int = bones[name]
		var q := (toRoot.basis * sk.get_bone_global_pose(bi).basis).orthonormalized().get_rotation_quaternion().inverse()
		return {"b": bi, "rest": sk.get_bone_pose_rotation(bi), "animated": animated.has(sk.get_bone_name(bi)),
			"side": q * Vector3(1, 0, 0), "up": q * Vector3(0, 1, 0), "fwd": q * Vector3(0, 0, 1)}
	var P := "Bip01-"
	var legNames := [[P + "L-UpperArm", P + "L-Forearm", P + "L-Hand"], [P + "R-UpperArm", P + "R-Forearm", P + "R-Hand"],
		[P + "L-Thigh", P + "L-Calf", P + "L-HorseLink"], [P + "R-Thigh", P + "R-Calf", P + "R-HorseLink"]]
	var jl := []
	for l in legNames: jl.append(l.map(func(n): return bind.call(n)))
	gltf.joints = {
		"legs": jl, "neck": bind.call(P + "Neck"), "neck1": bind.call(P + "Neck1"), "head": bind.call(P + "Head"), "jaw": bind.call("BN_Mouth_01"),
		"spine": bind.call(P + "Spine1"), "tail": ["BN_Tail_01", "BN_Tail_02", "BN_Tail_03", "BN_Tail_04"].map(func(n): return bind.call(n)),
	}
	_bloodyMuzzle(model, sk)
	var hj = gltf.joints.head
	if hj != null:
		var rs: float = root.scale.x
		var hpL: Vector3 = toRoot * sk.get_bone_global_pose(hj.b).origin
		headReach = U.hypot(hpL.x * rs, hpL.z * rs) + 0.25
		# move the eye-shine sprites onto the real head bone
		var att := BoneAttachment3D.new(); att.name = "EyeAttach"
		sk.add_child(att); att.bone_idx = hj.b
		var bonePose := sk.get_bone_global_pose(hj.b) # skeleton space
		var eo: Array = eyeOffset if eyeOffset != null else [0.27, 0.075, 0.07]
		var ws: float = (Transform3D(Basis.from_scale(root.scale), Vector3.ZERO) * toRoot * bonePose).basis.get_scale().x
		var toSkel := toRoot.affine_inverse()
		for i in m.eyeSprites.size():
			var spr: Node3D = m.eyeSprites[i]
			var sgn := 1.0 if i else -1.0
			# world-metre offsets (forward, up, side) from the head bone, expressed in root space
			var wp := hpL + Vector3(sgn * eo[2], eo[1], eo[0]) / rs
			spr.get_parent().remove_child(spr)
			att.add_child(spr)
			spr.position = bonePose.affine_inverse() * (toSkel * wp)
			spr.rotation = Vector3.ZERO
			spr.scale = Vector3.ONE * (0.18 / ws)
	print("lion GLB loaded ", size, " ", gltf.clips)

func _bloodyMuzzle(model: Node, sk: Skeleton3D) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var o := mi as MeshInstance3D
		if o.skin == null or o.mesh.get_surface_count() == 0: continue
		var mt = o.get_surface_override_material(0)
		if mt == null or not (mt is StandardMaterial3D) or mt.albedo_texture == null: continue
		var skin: Skin = o.skin
		var names := []
		for b in skin.get_bind_count():
			var bi := skin.get_bind_bone(b)
			names.append(sk.get_bone_name(bi) if bi >= 0 else String(skin.get_bind_name(b)))
		var jawI := -1
		var headI := -1
		var reHead := RegEx.new(); reHead.compile("Head$|Head_\\d+$")
		for b in names.size():
			if jawI < 0 and names[b].contains("Mouth"): jawI = b
			if headI < 0 and reHead.search(names[b]) and not names[b].contains("Nub"): headI = b
		if jawI < 0: continue
		var img: Image = mt.albedo_texture.get_image()
		if img == null: continue
		if img.is_compressed(): img.decompress()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		var W := img.get_width()
		var Hh := img.get_height()
		var arr := o.mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var bonesA = arr[Mesh.ARRAY_BONES]
		var weights = arr[Mesh.ARRAY_WEIGHTS]
		var per: int = bonesA.size() / uv.size() # 4 (or 8) influences per vertex
		var pts := []
		for i in uv.size():
			var wj := 0.0
			var wh := 0.0
			for kk in per:
				var bi := int(bonesA[i * per + kk])
				var w: float = weights[i * per + kk]
				if bi == jawI: wj += w
				elif bi == headI: wh += w
			if wj > 0.25 or (wj > 0.05 and wh > 0.3): pts.append(Vector3(uv[i].x * W, uv[i].y * Hh, wj))
		var data := img.get_data()
		var rnd := Mulberry.new(11)
		for q in pts:
			if rnd.next() > 0.55: continue
			var r := (6 + rnd.next() * 14) * (W / 1024.0)
			var a := 0.35 + 0.4 * minf(1, q.z)
			# multiply by a radial gradient rgba(95,8,6,a) -> transparent white
			var x0 := maxi(0, int(q.x - r))
			var x1 := mini(W - 1, int(q.x + r))
			var y0 := maxi(0, int(q.y - r))
			var y1 := mini(Hh - 1, int(q.y + r))
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					var dd := U.hypot(x + 0.5 - q.x, y + 0.5 - q.y) / r
					if dd >= 1: continue
					var al := a * (1 - dd)
					var o4 := (y * W + x) * 4
					var cr := lerpf(95.0 / 255, 1, dd)
					var cg := lerpf(8.0 / 255, 1, dd)
					var cb := lerpf(6.0 / 255, 1, dd)
					data[o4] = int(data[o4] * (1 - al + al * cr))
					data[o4 + 1] = int(data[o4 + 1] * (1 - al + al * cg))
					data[o4 + 2] = int(data[o4 + 2] * (1 - al + al * cb))
		var out := Image.create_from_data(W, Hh, false, Image.FORMAT_RGBA8, data)
		out.generate_mipmaps()
		mt.albedo_texture = ImageTexture.create_from_image(out)
		print("blood painted on ", pts.size(), " muzzle vertices")
