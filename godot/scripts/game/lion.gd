class_name Lion
extends RefCounted
## The lion: procedural model + multi-floor hunting AI. Ported from src/lion.js.
## new Lion(scene, world, navs, audio, music, hooks) / update(dt, player, env) as in the JS.
## hooks: Dictionary of Callables {onFirstSpotted(), onKill(), onMeatEaten(m), onRemains({f,x,z,big}), onFeed(lion, F)}.
## Points passed to the audio engine are Dictionaries {x, y, z}; headPos() returns a Vector3.

const ST := {
	"WANDER": "wander", "INVESTIGATE": "investigate", "ALERT": "alert", "STALK": "stalk", "CHARGE": "charge",
	"TIRED": "tired", "SEARCH": "search", "MENACE": "menace", "LADDER": "ladder", "FRENZY": "frenzy", "KILL": "kill", "RELOCATE": "relocate", "FLEE": "flee", "IDLE": "idle",
	"FORAGE": "forage", "FEED": "feed", "CAGED": "caged",
}
const LION_LEAP := Nav.LION_LEAP
const GLB_PATH := "res://assets/lion.glb"
const GLB_PATH_V2 := "res://assets/lion_v2.glb" # the upgraded copy: face bones, eyelids, clips (see LionRig)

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
var headReach := 0.0 # 0 = unknown (JS undefined): falls back to 1.56

var pos := Vector3()
var t := 0.0
var gait := 0.0
var ampS := 0.0
var posture := 0.0
var jawT := 0.0
var headDown := 0.0
var hunger := 0.6 # escaped from the show starving: it never gets much below hungry
var aggression := 0.0
var sated := 0.0
var feed = null
var meats: Array = []
var foodT := 2.0
var knows := false
var allowRoof := false
var eyeShine := 0.0
var dormant := false
var cage = null # while locked in the show cage: {f, x, z, hx, hz, ex, ez}; see cageIn() / breakOut()
var paceDir := 1.0
var lungeT := 0.0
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
var lightT := 0.0           # your flashlight on it from another floor: seconds left of that
var lightRoarT := 0.0       # under that light: time to its next roar up at you
var lightLookT := 0.0       # just caught the light: it freezes and stares up at it before it moves
var creepT := 0.0           # coming to the light: seconds of this slow, low walk before the next stop
var creepStopT := 0.0       # ...and how long it stands at that stop, looking up
var paceA := Vector2.ZERO   # under a light it can't reach: the spot it paces to and fro about
var paceSide := 1.0
var paceStopT := 0.0
var _startleNext := false   # the next MENACE starts as a startled stand-off (it didn't know you were there)
var lad: Dictionary = {}
var rear := 0.0
var rearS := 0.0
var fz = null
var hopY := 0.0
var walkY := 0.0
var headUpT := 0.0
var feedT := 0.0
var chewT := 0.0
var huffT := 0.0
var rageS := 0.0
var _colSets := {} # floor -> ColliderSet over world.floors[f].colliders
var _travMoved := false   # _traverse ran this update (states that stand still must not freeze a link)
var _stuckT := 0.0        # seconds without progress while it means to move (watchdog)
var _stuckRef := Vector3()
var _stalkFails := 0      # failed goTo(lastSeen) in a row while stalking: no way to you
var _noRouteT := 0.0
var leapFrom := Vector3()   # the kill is always a leap: from here...
var leapTo := Vector3()     # ...to here (head at the man's chest)
var leapDur := 0.4
var leapH := 0.4
var leapY := 0.0            # height of the arc right now (added to the model, not to pos)
const LEAP_GATHER := 0.12   # the crouch before it springs from a standstill
var leapGather := LEAP_GATHER # 0 when it springs straight out of a run
const LEAP_RANGE := 5.4     # how far out a charging lion springs from (metres)
var cageRoarT := 2.0        # caged, with you right there: time to its next roar at you
var flashT := 0.0           # caged: seconds left of 'that light is on me' (from any floor)
var fleeMax := 0.0         # > 0: a flee that gives up after this many seconds and goes back on the prowl
# Going to see what something is, it walks; the more curious it is, the quicker the pace, up to a
# brisk trot. It never runs for curiosity: it only runs to attack (charge, lunge, ladder dash).
const WALK_SPEED := 1.9
const TROT_SPEED := 3.4
var curiosity := 0.0        # 0 = a faint cue, worth a walk over; 1 = it must know what that was: trots
# Its nose is its best sense: past the ~10 m where it can place you (_scent) it still catches your
# scent from far off, and comes over to find the source (_farScent)
var farT := 1.0             # next sniff of the air
var farCool := 15.0         # after following a far scent: a while before the next one turns it
var airSniffT := 0.0        # > 0: stopped, nose up into the air, turning toward the scent
var airDir := 0.0
var farGoal = null          # where it'll go once it has its bearing
# lion_v2 only: the clip blender and the state of the layers the AI adds on top
var rig: LionRig = null
var eyeMats: Array = []
var galS := 0.0
var gaitPh := 0.0
var idleT := 0.0
var killW := 0.0
var feedW := 0.0
var act := ""      # one-shot clip playing over the rest: roar, swipe_l, swipe_r, lunge
var actT := 0.0
var lookS := 0.0
var lookPitchS := 0.0
var neckXS := 0.0
var eyeYawS := 0.0
var snarlS := 0.0
var angerS := 0.0
var wideS := 0.0
var flatS := 0.0
var blinkT := 2.0
var blinkPh := 0.0
var earTwT := 3.0
var earTwPh := 0.0
var earTwSide := 0
var squintS := 0.0
var cornerS := 0.0
var prickS := 0.0
var pupilS := 0.25
var dartT := 1.0
var dartYaw := 0.0
var dartPitch := 0.0
var eyePitchS := 0.0
var _roarPrev := 0.0      # after that: smell alone doesn't put it back on the stalk for a while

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
	_stuckT = 0.0; _stuckRef = pos; _stalkFails = 0; _noRouteT = 0.0
	curiosity = 0.0; farT = 1.0; farCool = 15.0; airSniffT = 0.0; farGoal = null
	state = ST.WANDER; stateTime = 0; feed = null; cage = null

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
	_roar(power, grunts); jawT = 2.6; roarPose = 2.8
	if trav == null: pauseT = maxf(pauseT, 3)

## Its voice: calm when it doesn't see you, hostile when it does, furious when it's about to attack.
func _mood() -> int:
	var st := state
	if st == ST.CHARGE or st == ST.KILL or st == ST.FRENZY: return AudioEngine.MOOD_RAGE
	if act == "lunge" or act == "swipe_l" or act == "swipe_r": return AudioEngine.MOOD_RAGE
	var seen: bool = player != null and player.floor == floor
	var close: bool = seen and dist < 6.0
	if st == ST.CAGED:
		if flashT > 0 and not (seen and dist < 13): return AudioEngine.MOOD_HUNT
		if not (seen and dist < 13): return AudioEngine.MOOD_CALM
		return AudioEngine.MOOD_RAGE if dist < 4.5 else AudioEngine.MOOD_HUNT
	if st == ST.MENACE: return AudioEngine.MOOD_RAGE if (close or men.get("lunge", 0.0) > 0) else AudioEngine.MOOD_HUNT
	if st in [ST.STALK, ST.ALERT, ST.LADDER]: return AudioEngine.MOOD_RAGE if close else AudioEngine.MOOD_HUNT
	return AudioEngine.MOOD_HUNT if (vis > 0 or lightT > 0) else AudioEngine.MOOD_CALM

func _roar(power: float, grunts: bool, mood: int = -1) -> void: audio.roar(_P(headPos()), power, grunts, _mood() if mood < 0 else mood)
func _snarl(power: float, mood: int = -1) -> void: audio.snarl(_P(headPos()), power, _mood() if mood < 0 else mood)
func _growl(power: float, dur: float, mood: int = -1) -> void: audio.growl(_P(headPos()), power, dur, _mood() if mood < 0 else mood)

func setState(s: String) -> void:
	state = s; stateTime = 0; looking = 0; headDown = 0
	path = null; route = []; goal = null
	if s != ST.FORAGE and s != ST.FEED: feed = null
	if s == ST.WANDER: curiosity = 0.0
	airSniffT = 0.0; farGoal = null
	match s:
		ST.CHARGE:
			burst = 4.5 + 2.5 * hunger + 2 * aggression
			roarCall(1.2, false); growlT = 1.5 # the furious snarls start once the roar is out
			aggression = minf(1, aggression + 0.06)
			music.stinger()
		ST.MENACE:
			lastMenace = t
			men = {"t": 0.0, "dur": U.rand(7, 12) * (1 - 0.3 * aggression), "dir": 1 if randf() < 0.5 else -1, "r": U.rand(5.5, 7),
				"lunge": 0.0, "lungeT": U.rand(2.5, 4), "growlT": 3.0, "nerve": 0.0, "lost": 0.0, "decided": false, "blockT": 0.0,
				"startle": 0.0, "d0": dist, "roared": false}
			if _startleNext:
				# caught by surprise: a sharp snarl, frozen low, then the roar
				_startleNext = false
				men.startle = U.rand(2.5, 4.5); men.growlT = U.rand(0.9, 1.3); men.lungeT = U.rand(3.5, 5)
				men.dur += men.startle
				_snarl(1.0, AudioEngine.MOOD_RAGE); jawT = 1.3; music.stinger()
				if not knows:
					knows = true; aggression = maxf(aggression, 0.35)
					_hook("onFirstSpotted")
			else:
				roarCall(1.3, false); music.stinger()
			aggression = minf(1, aggression + 0.03)
		ST.ALERT: _snarl(0.8); jawT = 1.0
		ST.KILL: _startLeap()
		ST.SEARCH: searchLeft = 3 + roundi(aggression * 2); pauseT = 0
		ST.TIRED: tiredT = 3.5 - aggression * 1.5
		ST.STALK:
			if not knows:
				knows = true; aggression = maxf(aggression, 0.35)
				_hook("onFirstSpotted")

# ------------------------------------------------------------------------------------ movement
# Speeds: it walks everywhere (1.3-2.8 m/s), trotting up to ~3.4 m/s when something has made it
# curious. It only runs to attack: the charge and the bluff lunge.
func _curious(c: float) -> void: curiosity = maxf(curiosity, clampf(c, 0.0, 1.0))
func _lookSpeed(sm: float) -> float: return minf(TROT_SPEED, lerpf(WALK_SPEED, TROT_SPEED, curiosity) * sm)

func canUse(link: Dictionary) -> bool:
	if link.type == "climb": return allowRoof
	if link.type == "ladder": return false # lions don't climb ladders: escalators, or the facade to the roof
	return true

func goTo(target: Dictionary) -> bool:
	goal = target
	# on an escalator or the facade climb: finish the link first (dropping it mid-way left the lion
	# inside the railings, boxed in), then _traverse plans from where it comes off
	if trav != null: route = []; path = null; return true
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
	pos = Phys.resolveCircle(pos, Nav.LION_R, _cols(floor), walkY + LION_LEAP, hopY)
	pos.y = floor * C.H + hopY
	return false

func _traverse(dt: float, speed: float) -> void:
	_travMoved = true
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
		elif goal != null and goal.f != floor: goTo(goal)   # the goal changed while it was on the link
		elif goal != null:
			path = _find(pos.x, pos.z, goal.x, goal.z, goal.get("y"))
			if path == null: path = []

## Something it can't reach over between two points: a wall, a closed shutter, door glass. Low
## things (counters, benches) don't count, as on the nav grid: it bounds over those; nor does
## anything you're standing on (x1, z1 inside it, or no taller than your lift).
func _wallBetween(x0: float, z0: float, x1: float, z1: float, lift: float = 0.0) -> bool:
	for c in Phys._near(_cols(floor), minf(x0, x1), maxf(x0, x1), minf(z0, z1), maxf(z0, z1)):
		if c.get("off", false) or c.get("walk", false) or c.has("bot"): continue
		if c.top <= LION_LEAP and not c.get("barrier", false) and not c.get("door", false): continue
		if c.top <= lift + 0.05: continue
		if x1 > c.minX and x1 < c.maxX and z1 > c.minZ and z1 < c.maxZ: continue
		if x0 > c.minX and x0 < c.maxX and z0 > c.minZ and z0 < c.maxZ: continue
		if _segHitsRect(x0, z0, x1, z1, c): return true
	return false

static func _segHitsRect(x0: float, z0: float, x1: float, z1: float, c: Dictionary) -> bool:
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var p0: float = x0 if axis == 0 else z0
		var dd: float = (x1 - x0) if axis == 0 else (z1 - z0)
		var lo: float = c.minX if axis == 0 else c.minZ
		var hi: float = c.maxX if axis == 0 else c.maxZ
		if absf(dd) < 1e-9:
			if p0 < lo or p0 > hi: return false
			continue
		var a := (lo - p0) / dd
		var b := (hi - p0) / dd
		t0 = maxf(t0, minf(a, b)); t1 = minf(t1, maxf(a, b))
		if t0 > t1: return false
	return true

# ------------------------------------------------------------------------------------ perception
func visibility(p, d: float, env: Dictionary, dx: float, dz: float) -> float:
	if trav != null or _pscript(p) or p.floor != floor or (p.ramp and floor != p.floor): return 0.0
	# in the dark with the torch off it only makes you out up close; smell does the rest (_scent)
	var range_ := 60.0 if env.get("flashOnLion", false) else 45.0 if p.flashlight else 24.0 if env.get("playerLit", false) else 6.0
	var dull := 0.45 if state == ST.FEED else 1.0 # head down in its meal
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
	if cage != null: return false
	if state in [ST.CHARGE, ST.KILL, ST.FLEE, ST.TIRED, ST.RELOCATE, ST.MENACE, ST.LADDER, ST.FRENZY]: return false
	if f == C.ROOF and not allowRoof: return false
	if dormant and f != floor: return false
	if confusedT > 0 and f != floor: return false # lost you up a ladder: doesn't know how to follow
	var ax: float = (C.ATRIUM.minX + C.ATRIUM.maxX) / 2
	var nearA := func(px: float, pz: float) -> bool: return U.hypot(px - ax, pz) < 18
	var floorPen := absi(f - floor) * (5 if (nearA.call(x, z) and nearA.call(pos.x, pos.z)) else 11)
	var d := U.hypot(x - pos.x, z - pos.z) + floorPen
	if d > radius * (1 + 0.8 * aggression + 0.3 * hunger) * (0.4 if state == ST.FEED else 1.0): return false
	if state == ST.FEED: # lifts its head, growls toward the sound, keeps eating
		if headUpT > 0: awareness = minf(0.9, awareness + 0.05); return true
		turnToward(atan2(x - pos.x, z - pos.z), 1, 1.5)
		_growl(0.6, 1.4, AudioEngine.MOOD_HUNT); jawT = 0.8; headUpT = 2.5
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
	_curious(0.3 + 0.6 * clampf(1 - d / radius, 0, 1)) # a loud bang close by: it trots over
	if d < 9: awareness = maxf(awareness, 0.45)
	if not wasInvestigating and randf() < 0.5: _growl(0.45, 1.3)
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
	_curious(1.0)

# ------------------------------------------------------------------------------------ main update
func update(dt: float, p, env: Dictionary) -> void:
	t += dt; stateTime += dt
	if confusedT > 0: confusedT -= dt
	if not dormant:
		# starving, and angrier by the minute: hunger climbs ~0.17 a minute (a meal barely dents it),
		# and the empty belly feeds its rage: from calm to fully wild in about ten minutes
		if state != ST.FEED: hunger = minf(1, hunger + dt / 360)
		aggression = minf(1, aggression + dt * (0.4 + 0.6 * hunger) / 600)
	if cage != null: _caged(dt, p, env); return
	if sated > 0: sated -= dt
	if _noRouteT > 0: _noRouteT -= dt
	# speed multiplier: the hunt grows wilder; a full belly makes it lazy
	var sm := 1 + 0.25 * aggression + 0.1 * hunger # no lazy full belly: it never slows down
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
	curiosity = maxf(0.0, curiosity - dt * 0.03)
	_scent(dt, p, same, d)
	_farScent(dt, p, same, d)
	_beamCue(dt, p, same, d, env, v)
	_lightCue(dt, p, same, env)

	# perception-driven transitions
	_foodCheck(dt)
	# it didn't know you were there and suddenly you're a few metres away: that's a shock for it
	# too. It freezes in a crouch and threatens you rather than attacking at once (see _menace)
	# (within arm's length there's no stand-off: a startled lion lashes out)
	var startled: bool = v > 0 and d > 1.6 and d < 8 and dy < 1.6 and (awareness > 0.35 or d < 3.5) and not _pscript(p)
	if startled and state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.FORAGE, ST.FEED]:
		_startleNext = true; setState(ST.MENACE)
	elif state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.FORAGE]:
		if awareness >= 1 and (v > 0 or (smell > 0.55 and _noRouteT <= 0)): setState(ST.STALK)
		elif v > 0 and awareness > 0.35: setState(ST.ALERT)
	elif state == ST.FEED:
		# busy eating: it only drops its meal when it is sure you're there
		if awareness >= 1 and (v > 0 or (smell > 0.7 and _noRouteT <= 0)): _snarl(0.9); setState(ST.STALK)
		elif v > 0 and awareness > 0.7: setState(ST.ALERT)
	# within reach, and nothing solid between you (a shutter or a wall doesn't stop a distance
	# check); not while it slinks off cowed (RELOCATE ignores you)
	var reachK := (headReach if headReach > 0 else 1.56) + (0.9 if state == ST.CHARGE else 0.5)
	# on the charge it doesn't run into you: it springs from a few metres out, if nothing is in the way
	if state == ST.CHARGE and v > 0 and trav == null and dy < 1.0 and nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, nav.blocked, 0.3):
		reachK = maxf(reachK, LEAP_RANGE)
	var standOff: bool = state == ST.MENACE and men.get("startle", 0.0) > 0 and d > 1.0
	if same and not standOff and not (state in [ST.FLEE, ST.KILL, ST.RELOCATE]) and not _pscript(p) and d < reachK \
			and not _wallBetween(pos.x, pos.z, p.pos.x, p.pos.z, p.lift):
		setState(ST.KILL)
		_hook("onKill")

	_travMoved = false
	if airSniffT > 0 and not (state in FAR_SCENT_STATES): airSniffT = 0.0; farGoal = null
	if airSniffT > 0: _airSniff(dt)
	else:
		match state:
			ST.WANDER: _wander(dt, sm, p)
			ST.INVESTIGATE: _investigate(dt, sm)
			ST.ALERT: _alert(dt, sm, p, v, d)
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
				if follow(dt, 2.8) or (fleeMax > 0 and stateTime > fleeMax): fleeMax = 0.0; setState(ST.WANDER); pauseT = 1 # backs off, then straight back on the prowl
			ST.IDLE: curSpeed = U.approach(curSpeed, 0, dt * 6); posture = U.approach(posture, 1, dt)
			ST.FORAGE: _forageStep(dt, sm)
			ST.FEED: _feedStep(dt)
	# a state that stands still (alert, tired, feeding...) still rides an escalator off
	if trav != null and not _travMoved: _traverse(dt, 2.0)
	_watchdog(dt)
	if state != ST.KILL and state != ST.FLEE and state != ST.IDLE: _ambient(dt, p)
	_hop(dt, p, same, d)
	_animateIfSeen(dt, p)

## Watchdog: it means to walk somewhere but hasn't got anywhere for a while (boxed in by railings,
## pressed against a corner the path cuts): step out to the nearest free nav cell and plan again.
func _watchdog(dt: float) -> void:
	var moving: bool = trav == null and path != null and not path.is_empty() and \
		state in [ST.WANDER, ST.INVESTIGATE, ST.ALERT, ST.SEARCH, ST.STALK, ST.CHARGE, ST.RELOCATE, ST.FLEE, ST.FORAGE, ST.FRENZY, ST.TIRED]
	if not moving or Vector2(pos.x - _stuckRef.x, pos.z - _stuckRef.z).length() > 1.0:
		_stuckT = 0.0; _stuckRef = pos; return
	_stuckT += dt
	if _stuckT < 6.0: return
	_stuckT = 0.0
	var k := nav.idx(pos.x, pos.z)
	if k >= 0 and not nav.isFree(pos.x, pos.z):
		var fk := nav.nearestFree(k)
		if fk >= 0: pos.x = nav.cx(fk); pos.z = nav.cz(fk)
	_stuckRef = pos
	if goal != null and not goTo(goal): path = null; route = []
	elif goal == null: path = null; route = []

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
		if (state == ST.WANDER or state == ST.SEARCH) and awareness > 0.3 and stateTime > 1.5:
			setState(ST.INVESTIGATE)
			var err2 := (1 - prox) * 7
			var g := _or(nav.randomPointNear(p.pos.x + U.rand(-err2, err2), p.pos.z + U.rand(-err2, err2), 1.5), {"x": p.pos.x, "z": p.pos.z})
			investigate = {"f": p.floor, "x": g.x, "z": g.z}; goTo(investigate)
			_curious(0.5 + 0.5 * prox) # fresh scent right here: it hurries to it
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
				_curious(0.55)
				break

# Far scent. A lion's nose is far better than its eyes: well past the ~10 m where it can place you,
# it catches your smell drifting through the mall from 40-80 m (more the hungrier it is). From out
# there it only gets a bearing, not a place: it stops, lifts its nose into the air, sniffs, turns
# that way and walks over, unhurried, to where the smell seems to come from. Walls and shutters
# cut it down; a floor between you more so (it rises up the open wells better than it sinks).
# Each waft it follows brings it closer, until the close-range nose (_scent) takes over.
const FAR_SCENT_STATES := [ST.WANDER, ST.SEARCH, ST.IDLE]
func farScentRange(p, same: bool) -> float:
	var r := 40.0 + 25.0 * hunger + 15.0 * aggression
	if p.speed > 3.0: r *= 1.15 # running hard, sweating: a stronger smell
	if not same: r *= 0.6 if p.floor > floor else 0.4
	return r

func _farScent(dt: float, p, same: bool, d: float) -> void:
	farCool -= dt
	if farCool > 0 or airSniffT > 0 or dormant or cage != null or trav != null or _pscript(p): return
	if not (state in FAR_SCENT_STATES) or stateTime < 2.0: return
	if absi(p.floor - floor) > 1 or (p.floor == C.ROOF and not allowRoof): return
	if confusedT > 0 and p.floor != floor: return # lost you up a ladder: it doesn't know the way
	farT -= dt
	if farT > 0: return
	farT = 1.0
	var dd: float = d if same else U.hypot(p.pos.x - pos.x, p.pos.z - pos.z)
	var r := farScentRange(p, same)
	if same and _wallBetween(pos.x, pos.z, p.pos.x, p.pos.z, p.lift): r *= 0.6
	if dd > r: return
	var k := 1.0 - dd / r
	if randf() > 0.25 + 0.5 * k: return # it catches a waft now and then, more often up close
	var err := clampf(dd * 0.2, 4.0, 14.0) * (1.0 - 0.4 * k)
	var g = navs[p.floor].randomPointNear(p.pos.x + U.rand(-err, err), p.pos.z + U.rand(-err, err), 3)
	if g == null: return
	farGoal = {"f": p.floor, "x": g.x, "z": g.z, "k": k}
	airDir = atan2(p.pos.x - pos.x, p.pos.z - pos.z) + U.rand(-0.3, 0.3)
	airSniffT = U.rand(1.6, 2.6); sniffT = 0.0
	path = null; route = []
	awareness = maxf(awareness, 0.15 + 0.15 * k) # it doesn't know it's you yet: something to look into
	farCool = U.rand(14.0, 24.0) * (1.0 - 0.4 * hunger)

## Nose up into the air, turning to the smell, then off it goes.
func _airSniff(dt: float) -> void:
	airSniffT -= dt
	curSpeed = U.approach(curSpeed, 0, dt * 6)
	headDown = 0
	turnToward(airDir, dt, 1.8)
	sniffT -= dt
	if sniffT <= 0: sniffT = U.rand(0.6, 0.9); audio.sniff(_P(headPos()), 0.55)
	if airSniffT > 0: return
	var g: Dictionary = farGoal
	setState(ST.INVESTIGATE)
	investigate = {"f": g.f, "x": g.x, "z": g.z}; goTo(investigate)
	_curious(0.15 + 0.3 * g.k) # a faint smell: a walk, quickening as it gets stronger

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
	_curious(0.95 if env.get("flashOnLion", false) else 0.75) # a light moving in the dark: it trots to it
	investigate = {"f": p.floor, "x": g.x, "z": g.z}; goTo(investigate)
	awareness = maxf(awareness, 0.25)
	if randf() < 0.6: _growl(0.6, 1.6); jawT = 0.8

# Your flashlight on it from up to two floors above or below, through the atrium or a court
# well. Like any big cat with something strange overhead, it freezes first and stares up at it,
# then comes in stop-and-go: a few slow steps low to the ground, a pause to look again. It can't
# reach you and doesn't know the building, so it never takes the escalators for it. Under the
# light it paces to and fro, looking up, growling; now and then a roar. When the light goes it
# carries on to where it saw it, noses around there, and moves on.
func _lightCue(dt: float, p, same: bool, env: Dictionary) -> void:
	var calm: bool = state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE, ST.FORAGE, ST.FEED, ST.ALERT]
	if same or dormant or trav != null or not calm or absi(p.floor - floor) > 2 or not env.get("flashOnLion", false):
		lightT = maxf(0.0, lightT - dt); return
	var first: bool = lightT <= 0 and not (state == ST.INVESTIGATE and investigate != null and investigate.get("light", false))
	lightT = 3.0
	# as close under you as it can get while it still sees the light: straight under the
	# balcony the floor above is in the way, so it stops out in the open under the well
	var eye: Vector3 = p.eye()
	var hy: float = headPos().y - pos.y
	var g = null
	for i in 11:
		var k := i / 10.0
		var x: float = lerpf(p.pos.x, pos.x, k)
		var z: float = lerpf(p.pos.z, pos.z, k)
		if not nav.isFree(x, z): continue
		if NavGrid.sightAcross(navs, eye, p.floor, Vector3(x, pos.y + hy, z), floor): g = {"x": x, "z": z}; break
	if g == null: return
	var lit: bool = state == ST.INVESTIGATE and investigate != null and investigate.get("light", false)
	var moved: bool = not lit or investigate.f != floor or U.hypot(investigate.x - g.x, investigate.z - g.z) > 4
	if first or moved:
		if first: lightLookT = U.rand(1.5, 2.8); creepT = 0.0; creepStopT = 0.0
		var keepLook := lightLookT
		setState(ST.INVESTIGATE); looking = 0; lightLookT = keepLook
		investigate = {"f": floor, "x": g.x, "z": g.z, "light": true}; goTo(investigate)
		paceA = Vector2(g.x, g.z)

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
		if Lr.tries == 1 or Lr.tries == 3: _snarl(0.95); jawT = 1.2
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
		elif r < 0.6: _snarl(0.9); jawT = 1.1
		else: audio.crash(ps, 0.7)
	if stateTime > fz.dur:
		# lost him: search this floor around the ladder, and don't pick up his trail upstairs for a while
		lastSeen = {"f": floor, "x": C.LADDER.x, "z": C.LADDER.spotZ + 4}
		huntT = maxf(huntT, 60)
		awareness = 0.3
		setState(ST.SEARCH); searchLeft = 2

func _pickWander(p) -> Dictionary:
	# once it's starving it follows the smell of the only meat left in the mall, even before it has seen you
	var huntBias := 0.3 + 0.45 * aggression if knows else maxf(0, hunger - 0.7) * 0.8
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
		roarT = U.rand(28, 50) * (1 - 0.5 * aggression)
		if not dormant: roarCall(1.1, true); pauseT = 2; path = null; route = []
	if knows and trav == null:
		huntT -= dt
		if huntT <= 0: # picks up the scent
			huntT = U.lerp(70, 22, aggression)
			if p.floor < C.ROOF or allowRoof:
				var err := U.lerp(16, 4, aggression)
				var q = navs[p.floor].randomPointNear(p.pos.x + U.rand(-err, err), p.pos.z + U.rand(-err, err), 3)
				if q != null: setState(ST.INVESTIGATE); investigate = _merge({"f": p.floor}, q); goTo(investigate); _curious(0.3 + 0.4 * aggression); return
	if pauseT > 0 and trav == null:
		pauseT -= dt; curSpeed = U.approach(curSpeed, 0, dt * 6); headDown = 1
		return
	headDown = 0
	if path == null and trav == null and route.is_empty():
		if not goTo(_pickWander(p)): pauseT = 1
		return
	if follow(dt, 1.6 * sm): path = null; route = []; pauseT = U.rand(0.4, 1.4) * (1 - 0.5 * aggression) # a quick sniff, then on

func _investigate(dt: float, sm: float) -> void:
	posture = U.approach(posture, lerpf(0.3, 0.1, curiosity), dt) # curious: head up, ears forward
	if investigate != null and investigate.get("light", false) and player != null and player.floor != floor:
		_underLight(dt, sm); return
	if not looking:
		if path == null and trav == null and route.is_empty() and investigate != null: goTo(investigate)
		# in the finale it's coming for you on the roof: a fast hunting lope; otherwise it walks,
		# or trots when it's curious
		var hunting: bool = allowRoof and investigate != null and investigate.f == C.ROOF
		if follow(dt, 5.0 * sm if hunting else _lookSpeed(sm)): looking = 4
	else:
		looking -= dt; headDown = 1
		curSpeed = U.approach(curSpeed, 0, dt * 6)
		heading = U.wrapAngle(heading + sin(t * 1.3) * dt * 1.4)
		if looking <= 0: looking = 0; setState(ST.WANDER); pauseT = 1

# Coming to a light shone on it from another floor (see _lightCue).
func _underLight(dt: float, sm: float) -> void:
	var p = player
	var lit := lightT > 0
	var up := atan2(p.pos.x - pos.x, p.pos.z - pos.z)
	headDown = 0
	if lightLookT > 0:
		# orienting: frozen, head up, ears forward, staring into the light; silent
		lightLookT -= dt
		curSpeed = U.approach(curSpeed, 0, dt * 6)
		turnToward(up, dt, 1.5)
		posture = U.approach(posture, 0.2, dt)
		if lightLookT <= 0: creepT = U.rand(1.8, 3.2)
		return
	var spot := Vector2(investigate.x, investigate.z)
	var arrived := looking > 0 or Vector2(pos.x, pos.z).distance_to(spot) < 1.5
	if not arrived:
		# stop-and-go: a few slow steps low to the ground, then a stop to look up again
		if creepStopT > 0:
			creepStopT -= dt
			curSpeed = U.approach(curSpeed, 0, dt * 5)
			turnToward(up, dt, 2)
			posture = U.approach(posture, 0.5, dt * 2)
			if creepStopT <= 0: creepT = U.rand(1.8, 3.2)
			return
		creepT -= dt
		if creepT <= 0 and lit:
			creepStopT = U.rand(0.9, 1.8)
			if randf() < 0.3: _growl(0.45, U.rand(1.2, 2.0), AudioEngine.MOOD_CALM); jawT = 0.5
		if path == null and trav == null and route.is_empty(): goTo(investigate)
		posture = U.approach(posture, 0.75, dt * 2)
		if follow(dt, minf(1.25, 0.95 * sm)):
			looking = 0.01; paceA = spot; paceStopT = U.rand(1.0, 2.0); growlT = U.rand(1.5, 3.0); lightRoarT = U.rand(8.0, 14.0)
		return
	if not lit:
		# the light's gone: it sniffs about where it was, then back to its round
		investigate.erase("light"); looking = 4.0
		return
	# under a light it can't reach: to and fro, stopping to look up, growling, a roar now and then
	looking = maxf(looking, 0.01)
	if paceStopT > 0:
		paceStopT -= dt
		curSpeed = U.approach(curSpeed, 0, dt * 6)
		turnToward(up, dt, 3)
		posture = U.approach(posture, 0.35, dt * 2)
		lightRoarT -= dt
		if lightRoarT <= 0 and roarPose <= 0 and act == "":
			lightRoarT = U.rand(14.0, 24.0); growlT = maxf(growlT, 3.0)
			_roar(1.0, false); jawT = 2.6; roarPose = 2.8; paceStopT = maxf(paceStopT, 2.5)
	else:
		var side := Vector2(cos(up), -sin(up))
		var tgt := paceA + side * paceSide * 2.0
		if not nav.isFree(tgt.x, tgt.y): paceSide = -paceSide; tgt = paceA + side * paceSide * 2.0
		path = [{"x": tgt.x, "z": tgt.y}]; route = []
		posture = U.approach(posture, 0.35, dt * 2)
		if follow(dt, minf(1.3, 1.0 * sm)) or Vector2(pos.x, pos.z).distance_to(tgt) < 0.4:
			paceSide = -paceSide; paceStopT = U.rand(0.8, 2.5)
	growlT -= dt
	if growlT <= 0 and roarPose <= 0:
		growlT = U.rand(2.5, 5.0)
		if randf() < 0.7: _growl(0.7, U.rand(1.4, 2.4)); jawT = 0.8
		else: _snarl(0.75); jawT = 1.0

# Something moved out there. It freezes for a moment and stares, then walks over to see what it
# is, head up; the more it wants to know, the quicker it goes, up to a trot. Not a run.
func _alert(dt: float, sm: float, p, v: float, d: float) -> void:
	looking = 0
	if v > 0: _curious(0.5 + 0.5 * minf(1.0, v))
	if stateTime < 1.1 or lastSeen == null:
		curSpeed = U.approach(curSpeed, 0, dt * 6)
		posture = U.approach(posture, 0.5, dt * 2)
		if lastSeen != null: turnToward(atan2(lastSeen.x - pos.x, lastSeen.z - pos.z), dt, 2.5)
	else:
		posture = U.approach(posture, 0.15, dt * 2)
		repathT -= dt
		if repathT <= 0 or (path == null and trav == null and route.is_empty()):
			repathT = 1.0
			if U.hypot(lastSeen.x - pos.x, lastSeen.z - pos.z) > 2.0: goTo(lastSeen)
		if path != null or trav != null or not route.is_empty():
			if follow(dt, _lookSpeed(sm)): path = null; route = []
		else:
			curSpeed = U.approach(curSpeed, 0, dt * 6)
			turnToward(atan2(lastSeen.x - pos.x, lastSeen.z - pos.z), dt, 2.5)
	if awareness >= 1: setState(ST.STALK)
	elif v > 0 and p.sprinting and d < 16: setState(ST.CHARGE)
	elif lostTime > 2.5 and lastSeen != null: setState(ST.INVESTIGATE); investigate = lastSeen; goTo(lastSeen)
	elif v > 0 and awareness < 0.15: setState(ST.WANDER)

func _stalk(dt: float, sm: float, p, v: float, d: float, env: Dictionary) -> void:
	looking = 0
	posture = U.approach(posture, 1, dt * 2)
	repathT -= dt
	if lastSeen != null and (repathT <= 0 or (path == null and trav == null)):
		repathT = 1.6 if dist > 80 else 0.6
		# no way through (you behind a locked shutter, say): smell keeps lostTime at 0, so
		# without this it would stand there in STALK for ever
		if goTo(lastSeen): _stalkFails = 0
		else:
			_stalkFails += 1
			if _stalkFails >= 5: _stalkFails = 0; _noRouteT = 30.0; setState(ST.SEARCH); return
	follow(dt, (1.3 + 0.6 * aggression) * sm)
	growlT -= dt
	if growlT <= 0:
		growlT = U.rand(1.2, 2.2) if d < 6 else U.rand(3, 6)
		if d < 12 and randf() < (0.8 if d < 6 else 0.5): _snarl(0.7); jawT = 1.1
		else: _growl(0.6, U.rand(1.4, 2.4)); jawT = 0.7
	var chargeDist := 10 + 6 * aggression
	if v > 0 and (d < chargeDist or p.sprinting or (env.get("flashOnLion", false) and d < 18)):
		# it doesn't always attack at once: often it circles you first, roaring with rage
		var pMenace := 0.8 - 0.45 * aggression - 0.2 * hunger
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
	if M.startle > 0:
		# the stand-off: dropped into a crouch, facing you, ears back, snarling. Step in and it
		# goes for you; what it does when the moment passes depends on you (_standOffEnd)
		M.startle -= dt
		if d < M.d0 - 0.8 or d < 1.6: setState(ST.CHARGE); return
		if M.lost > 2.5: setState(ST.SEARCH); return
		turnToward(atan2(p.pos.x - pos.x, p.pos.z - pos.z), dt, 6)
		curSpeed = U.approach(curSpeed, 0, dt * 14)
		posture = U.approach(posture, 1.0, dt * 6)
		if not M.roared and M.t > 1.1: M.roared = true; _roar(1.2, false, AudioEngine.MOOD_RAGE); jawT = 2.6; roarPose = 2.8; M.growlT = 2.2
		M.growlT -= dt
		if M.growlT <= 0 and roarPose <= 0:
			M.growlT = U.rand(0.9, 1.5)
			if randf() < 0.6: _snarl(0.9); jawT = 1.2
			else: _growl(0.85, U.rand(1.0, 1.6)); jawT = 1.0
		if M.startle <= 0: _standOffEnd(p, env)
		return
	# stepping in on it (or right on top of it) brings the real charge; standing still close by doesn't
	if (d < 1.6 or (d < 3.2 and p.speed > 0.6)) and not M.lunge: setState(ST.CHARGE); return
	if M.lost > 2.5: setState(ST.SEARCH); return
	if M.nerve > 1.5: M.dur = maxf(M.dur, M.t + 1.5) # a stare-down holds it in place
	if M.nerve > 5 and not M.decided:
		M.decided = true
		if randf() >= 0.6 - 0.5 * aggression - 0.3 * hunger: setState(ST.CHARGE); return
	if M.decided and M.nerve > 5: _slinkOff(p); return
	if M.t > M.dur: setState(ST.CHARGE); return
	# bluff lunge: a few fast steps at you, then stop dead and snarl
	if M.lunge:
		M.lunge -= dt
		var ddx: float = p.pos.x - pos.x
		var ddz: float = p.pos.z - pos.z
		turnToward(atan2(ddx, ddz), dt, 8)
		if d > 3.6: path = [{"x": p.pos.x, "z": p.pos.z}]; route = []; follow(dt, 6.5 * sm, 8)
		else: curSpeed = U.approach(curSpeed, 0, dt * 14)
		if M.lunge <= 0: M.lunge = 0.0; _snarl(1.0, AudioEngine.MOOD_RAGE); jawT = 1.3; M.growlT = 2.0; _play("swipe_r" if randf() < 0.5 else "swipe_l")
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
		M.growlT = U.rand(1.0, 1.8) if d < 6 else U.rand(2.2, 4)
		var r := randf()
		if r < 0.45: _snarl(0.85); jawT = 1.2
		elif r < 0.85: _growl(0.8, U.rand(1.6, 2.6)); jawT = 0.9
		else: roarCall(1.1, false)

# Cowed: a last growl, then it slinks away out of sight (ignoring you while it goes) and
# resumes hunting later.
func _slinkOff(p) -> void:
	_growl(0.8, 2.2); jawT = 1.2
	var ax: float = pos.x - p.pos.x
	var az: float = pos.z - p.pos.z
	var al := U.hypot(ax, az)
	if al == 0: al = 1
	var away = navs[floor].randomPointNear(pos.x + ax / al * 18, pos.z + az / al * 18, 6)
	setState(ST.RELOCATE)
	if away == null or not goTo(_merge({"f": floor}, away)):
		var wp = _pick(world.floors[floor].wanderPoints)
		if wp != null: goTo(_merge({"f": floor}, wp))
	awareness = 0.3; lastMenace = t

## The startled stand-off is over: attack, give way, or circle you (the bluff). A man crouched
## low reads as prey; one upright, facing it with the light in its eyes, as a threat it would
## rather not take on. Hunger and rage tip it the other way.
func standOffOdds(p, flashed: bool) -> Vector2:
	var attack := clampf(0.15 + 0.35 * hunger + 0.25 * aggression + (0.3 if p.crouching else 0.0) - (0.3 if flashed else 0.0), 0.05, 0.9)
	var yieldP := 0.0 if p.crouching else clampf(0.6 - 0.45 * hunger - 0.2 * aggression + (0.2 if flashed else 0.0), 0.0, 1.0 - attack)
	return Vector2(attack, yieldP)

func _standOffEnd(p, env: Dictionary) -> void:
	var o := standOffOdds(p, env.get("flashOnLion", false))
	var r := randf()
	if r < o.x: setState(ST.CHARGE)
	elif r < o.x + o.y: _slinkOff(p)
	else: men.startle = 0.0 # into the circle: pacing round you, bluff lunges

func _charge(dt: float, sm: float, p, v: float) -> void:
	posture = U.approach(posture, 0, dt * 4)
	repathT -= dt
	var tgt = {"f": p.floor, "x": p.pos.x, "z": p.pos.z} if v > 0 else lastSeen
	if tgt != null and (repathT <= 0 or (path == null and trav == null)): goTo(tgt); repathT = 1.0 if dist > 60 else 0.25
	if v > 0 and trav == null and nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, nav.blocked, 0.3):
		route = []; path = [{"x": p.pos.x, "z": p.pos.z}]
	var arrived := follow(dt, 8.6 * sm, 6)
	growlT -= dt
	if growlT <= 0 and dist < 40 and (huffT > 0.6 or stateTime < 1.6):
		growlT = U.rand(1.1, 1.9); _snarl(1.0, AudioEngine.MOOD_RAGE); jawT = 1.0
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
	if follow(dt, 1.9 * sm): path = null; route = []; pauseT = U.rand(0.5, 1.2)

func _kill(dt: float, p, dx: float, dz: float, d: float) -> void:
	if stateTime < leapGather: turnToward(atan2(dx, dz), dt, 10)
	_leapStep()
	jawT = 1

## The kill: a short crouch, then a leap at the man (an arc, forepaws out), and it lands on him.
func _startLeap() -> void:
	var P = player
	leapGather = LEAP_GATHER * (1.0 - clampf((curSpeed - 1.0) / 3.0, 0, 1))
	var v0 := maxf(6.5, curSpeed) # it keeps the speed of its run through the air
	leapFrom = pos; leapTo = pos; leapY = 0.0; curSpeed = 0.0
	if P == null: leapDur = 0.35; leapH = 0.3; return
	var dir := Vector3(P.pos.x - pos.x, 0, P.pos.z - pos.z)
	var dd := dir.length()
	if dd > 0.01:
		dir /= dd
		heading = atan2(dir.x, dir.z)
		var travel := maxf(0.0, dd - ((headReach if headReach > 0 else 1.56) - 0.15))
		leapTo = pos + dir * travel
		leapDur = clampf(travel / v0, 0.32, 0.7)
		leapH = clampf(0.3 + 0.12 * travel, 0.3, 0.8)
	else: leapDur = 0.32; leapH = 0.3

func _leapStep() -> void:
	var kt := stateTime
	if kt < leapGather: pos = leapFrom; leapY = 0.0
	elif kt < leapGather + leapDur:
		var u := (kt - leapGather) / leapDur
		pos = leapFrom.lerp(leapTo, u); leapY = leapH * 4.0 * u * (1.0 - u)
	else: pos = leapTo; leapY = 0.0

## pounce clip: 0 stand, 0.15 crouched, 0.40 in the air, 0.60 landed on the prey; then the maul loop
func _killClip() -> Array:
	var kt := stateTime
	if kt < leapGather: return ["pounce", 0.15 * kt / leapGather]
	if kt < leapGather + leapDur: return ["pounce", 0.15 + 0.25 * (kt - leapGather) / leapDur]
	var after := kt - leapGather - leapDur
	if after < 0.2: return ["pounce", 0.40 + after]
	return ["maul", after - 0.2]

func flee(target: Dictionary, maxT: float = 0.0) -> void: setState(ST.FLEE); fleeMax = maxT; goTo(target)

# ------------------------------------------------------------------------------------ the cage
## Locks it in the show cage: it paces the bars, and when you come near it stops, stares and snarls.
func cageIn(c: Dictionary) -> void:
	reset({"f": c.f, "x": c.x, "z": c.z})
	cage = c.duplicate(); cage.erase("out")
	dormant = false; heading = PI / 2; setState(ST.CAGED)
	roarT = U.rand(20, 35); growlT = 2; lungeT = 0; cageRoarT = 1.5; flashT = 0.0

## The door gives: it bursts out through the gate and bolts for `away` (then the normal hunt).
func breakOut(away: Dictionary) -> void:
	if cage == null: return
	cage.out = true; cage.away = away; jawT = 2.6; roarPose = 2.8

func _caged(dt: float, p, env := {}) -> void:
	var c: Dictionary = cage
	var dx: float = p.pos.x - pos.x
	var dz: float = p.pos.z - pos.z
	player = p
	var same: bool = p.floor == floor
	var d := U.hypot(dx, dz)
	dist = d if same else d + absf(p.pos.y - pos.y) * 2
	vis = 0
	audio.lionOccl = minf(1, absi(p.floor - floor) * 0.4 + (0.15 if dist > 60 else 0.0))
	lungeT -= dt; roarT -= dt; growlT -= dt
	# your flashlight on it, even from a balcony above: it knows you're there and turns on you
	if env.get("flashOnLion", false) and not c.get("out", false):
		if flashT <= 0 and not (same and d < 13): # caught in the beam: it looks up at it first
			lightLookT = U.rand(1.5, 2.8); growlT = lightLookT + U.rand(1.0, 2.0); cageRoarT = maxf(cageRoarT, lightLookT + U.rand(6.0, 10.0))
		flashT = 3.0
	else: flashT = maxf(0.0, flashT - dt)
	var lo := Vector2(c.x - c.hx, c.z - c.hz)
	var hi := Vector2(c.x + c.hx, c.z + c.hz)
	if c.get("out", false):
		# out through the gate at a full gallop, then off into the mall
		turnToward(atan2(c.ex - pos.x, c.ez - pos.z), dt, 9)
		curSpeed = U.approach(curSpeed, 7.5, dt * 12); posture = U.approach(posture, 0.2, dt * 3)
		lo = Vector2(-INF, -INF); hi = Vector2(INF, INF)
		# you're standing right outside the gate: it springs at you straight through it
		var gateD := U.hypot(c.ex - pos.x, c.ez - pos.z)
		var outside: bool = U.hypot(p.pos.x - c.x, p.pos.z - c.z) > U.hypot(c.ex - c.x, c.ez - c.z)
		if same and not _pscript(p) and d < LEAP_RANGE and gateD < 2.5 and outside \
				and absf(U.wrapAngle(atan2(dx, dz) - atan2(c.ex - pos.x, c.ez - pos.z))) < 0.6:
			cage = null
			if not knows: knows = true; _hook("onFirstSpotted")
			awareness = 1.5; lastSeen = {"f": p.floor, "x": p.pos.x, "z": p.pos.z}
			setState(ST.KILL); _hook("onKill")
			_animate(dt, p); return
		if gateD < 0.8:
			cage = null
			if same and d < 30 and not _pscript(p):
				# you stood there and watched it break out: it comes straight for you
				if not knows: knows = true; _hook("onFirstSpotted")
				awareness = 1.5; lostTime = 0.0
				lastSeen = {"f": p.floor, "x": p.pos.x, "z": p.pos.z}
				setState(ST.CHARGE)
			else:
				# nobody in sight: a short bolt for the dark, then it starts hunting
				flee(c.away, 15.0)
				if path == null and route.is_empty(): setState(ST.WANDER)
	elif flashT > 0 and lightLookT > 0 and not (same and d < 13):
		lightLookT -= dt
		turnToward(atan2(dx, dz), dt, 1.5)
		curSpeed = U.approach(curSpeed, 0.0, dt * 6); posture = U.approach(posture, 0.25, dt)
	elif same and d < 13:
		# it has seen you: stops pacing and goes to the bars nearest you; it knows they're there, so
		# it doesn't walk into them: it holds there, crouched to spring, eyes locked on you, roaring
		knows = true
		var tx := clampf(p.pos.x, lo.x + 0.25, hi.x - 0.25)
		var tz := clampf(p.pos.z, lo.y + 0.25, hi.y - 0.25)
		var atBars := U.hypot(tx - pos.x, tz - pos.z) < 0.5
		if not atBars:
			var off := absf(turnToward(atan2(tx - pos.x, tz - pos.z), dt, 5))
			curSpeed = U.approach(curSpeed, 1.8 if off < 0.6 else 0.3, dt * 6); posture = U.approach(posture, 0.5, dt * 2)
		else:
			turnToward(atan2(dx, dz), dt, 5)
			curSpeed = U.approach(curSpeed, 0.0, dt * 8); posture = U.approach(posture, 1.0, dt * 2.5)
		cageRoarT -= dt
		if atBars and cageRoarT <= 0 and act == "":
			cageRoarT = U.rand(5.0, 9.0); growlT = maxf(growlT, 2.5)
			_roar(1.0, false); jawT = 2.6; roarPose = 2.8
		elif growlT <= 0 and roarPose <= 0:
			growlT = U.rand(1.6, 3.2)
			if randf() < 0.5: _snarl(0.8); jawT = 1.0
			else: _growl(0.75, 1.4); jawT = 0.9
		if same and atBars and d < 3.8 and lungeT <= 0 and roarPose <= 0: # too close: it strikes at the bars
			lungeT = U.rand(2.4, 3.4); _snarl(1.05, AudioEngine.MOOD_RAGE); jawT = 1.3; _play("lunge")
			_hook("onCageLunge", [d])
	else:
		# pacing the length of the cage, turning at the bars, back and forth, back and forth
		var tx: float = c.x + paceDir * c.hx
		var want := atan2(tx - pos.x, c.z + sin(t * 0.3) * c.hz * 0.5 - pos.z)
		var off := absf(turnToward(want, dt, 3))
		curSpeed = U.approach(curSpeed, 1.5 if off < 0.5 else 0.3, dt * 3); posture = U.approach(posture, 0.15, dt)
		if absf(tx - pos.x) < 0.25: paceDir = -paceDir
		if flashT > 0:
			# lit from a balcony it can't reach: it paces under you with its eyes on you, growling,
			# and now and then roars up at you
			cageRoarT -= dt
			if cageRoarT <= 0 and roarPose <= 0 and act == "":
				cageRoarT = U.rand(14.0, 22.0); growlT = maxf(growlT, 3.0)
				_roar(1.0, false); jawT = 2.6; roarPose = 2.8
			elif growlT <= 0 and roarPose <= 0:
				growlT = U.rand(2.5, 5.0)
				if randf() < 0.7: _growl(0.7, U.rand(1.4, 2.4)); jawT = 0.8
				else: _snarl(0.75); jawT = 1.0
		elif growlT <= 0 and dist < 40: growlT = U.rand(4, 8); _growl(0.4, 1.0)
	if roarT <= 0 and c.get("out") != true:
		roarT = U.rand(28, 50) * (1 - 0.4 * aggression); _roar(1.1, true); jawT = 2.6; roarPose = 2.8
	var was := pos
	pos.x = clampf(pos.x + sin(heading) * curSpeed * dt, lo.x, hi.x)
	pos.z = clampf(pos.z + cos(heading) * curSpeed * dt, lo.y, hi.y)
	# against the bars it can't go on: the legs stop too (no walking on the spot)
	var moved := Vector2(pos.x - was.x, pos.z - was.z).length()
	if dt > 0 and moved < curSpeed * dt * 0.6: curSpeed = moved / dt
	_hop(dt, p, false, d)
	_ambient(dt, p)
	_animate(dt, p)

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
# It escaped from the show starving, and it gets hungrier and angrier by the minute. When
# it's hungry enough and not busy with you it goes looking for food: butchers and grills, the
# food court kitchens, the food trucks... mostly cleaned out at closing, a few scraps at best;
# the raw meat you throw is the only real meal. While it eats its senses
# are dulled (head down, mouth full). It never lies down and never gets lazy: a meal only takes
# the edge off its hunger, and it goes straight back on the prowl.
func _foodCheck(dt: float) -> void:
	foodT -= dt
	if foodT > 0: return
	foodT = 1
	if dormant or trav != null: return
	var calm: bool = state in [ST.WANDER, ST.INVESTIGATE, ST.SEARCH, ST.IDLE]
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
		# most kitchens were cleaned out at closing; what's left is scraps
		if sp != null: _forage({"f": sp.f, "x": sp.x, "z": sp.z, "spot": sp, "dur": U.rand(8, 14), "meal": 0.15, "empty": randf() < 0.65})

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
		if F.get("empty", false): # an empty mall: the kitchen was cleaned out at closing. It sniffs, snarls, gets angrier
			F.spot.left = 0; feed = null
			audio.sniff(_P(headPos()), 0.6); _snarl(0.8); jawT = 1.0
			aggression = minf(1, aggression + 0.06)
			setState(ST.SEARCH if knows else ST.WANDER); pauseT = 0.6
			return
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
		if randf() < 0.25: _growl(0.35, 1.2)
	hunger = maxf(0.45, hunger - (F.meal / F.dur) * dt) # a meal takes the edge off, never the hunger
	feedT -= dt
	if feedT <= 0:
		if F.get("spot") != null: F.spot.left = 0 # scraps: once licked clean there's nothing left
		# it doesn't lie down to digest: it licks its chops and is straight back on the hunt
		sated = 20.0 if meat != null else U.rand(45, 70) # only keeps it off the kitchens for a bit
		feed = null
		awareness = maxf(awareness, 0.3)
		setState(ST.SEARCH if knows else ST.WANDER); pauseT = 0.5
		if randf() < 0.6: _growl(0.5, 1.2)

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
	if ambT <= 0 and (dormant or state == ST.FEED): ambT = U.rand(10, 20); return
	if ambT <= 0:
		ambT = U.rand(6, 14) * (1 - 0.5 * aggression)
		var r := randf()
		var v := _vol(1, p)
		if r < 0.3: _growl(0.55 * v + 0.05, U.rand(1.2, 2.2)); jawT = 0.8
		elif r < 0.5: audio.scratch(ps, 0.45 * v + 0.05)
		elif r < 0.65: audio.crash(ps, 0.5 * v + 0.05)
		elif r < 0.85: audio.pant(_P(headPos()), 0.4 * v + 0.05)
		else: audio.thump(ps, 0.5 * v + 0.05)

# ------------------------------------------------------------------------------------ animation
## P9: the skeleton is posed only when you could see it: on a floor that is drawn (two either side
## of yours) and within 150 m. Otherwise the model is hidden and only its timers run.
## Pose only, no AI (the death sequence): the clocks the clips and the face run on still advance.
func animateOnly(dt: float, p) -> void:
	t += dt; stateTime += dt
	if state == ST.KILL: _leapStep()
	_animate(dt, p)

func _animateIfSeen(dt: float, p) -> void:
	var seen: bool = absi(floor - p.floor) <= 2 and dist < 150
	var root: Node3D = m.root
	if root.visible != seen: root.visible = seen
	if seen: _animate(dt, p); return
	root.position = pos; root.rotation.y = heading
	jawT -= dt; roarPose -= dt

func _animate(dt: float, p) -> void:
	var root: Node3D = m.root
	if state != ST.KILL: leapY = 0.0
	root.position = pos + Vector3(0, leapY, 0)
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
	if airSniffT > 0: neckX = -0.25 + sin(t * 7) * 0.04   # nose up, scenting the air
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
		for em2 in eyeMats: em2.set_shader_parameter("glow", 0.12 + 0.6 * eyeShine + 0.5 * rageS); em2.set_shader_parameter("shine", 2.5 * eyeShine)
		if rig != null: _poseV2(dt, p, sp, c, rr)
		else:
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
			if st == ST.CHARGE or (st == ST.CAGED and player != null and dist < 13 and player.floor == floor):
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

# ------------------------------------------------------------------------------------ lion_v2
func _play(name: String) -> void:
	if rig != null and rig.has(name) and state != ST.KILL: act = name; actT = 0.0

func _turn(j, side: float, up: float = 0.0, roll: float = 0.0) -> void:
	if j == null: return
	var sk: Skeleton3D = gltf.skel
	var q: Quaternion = sk.get_bone_pose_rotation(j.b) if j.animated else j.rest
	if side: q = q * Quaternion(j.side, side)
	if up: q = q * Quaternion(j.up, up)
	if roll: q = q * Quaternion(j.fwd, roll)
	sk.set_bone_pose_rotation(j.b, q)

## moves a face bone by an offset given in lion space (x left, y up, z forward; about metres)
func _shift(j, off: Vector3) -> void:
	if j != null: gltf.skel.set_bone_pose_position(j.b, j.pos + j.pinv * off)

## lion_v2: body from the clips (gait synced to the ground speed, attacks as overrides), then the
## AI's own layer: head and eyes on you, sniffing, jaw, snarl, brows, eyelids and blinking, ears, tail.
func _poseV2(dt: float, p, sp: float, c: float, rr: float) -> void:
	var J: Dictionary = gltf.joints
	var st := state
	var kill := st == ST.KILL
	var wrap: Node3D = gltf.wrap
	wrap.position = Vector3.ZERO; wrap.rotation.x = 0.0
	var same: bool = p.floor == floor
	var caged := st == ST.CAGED and player != null and ((dist < 13 and same) or flashT > 0)
	# ---- body: locomotion
	var mv := clampf(sp / 0.6, 0, 1)
	# up to ~3.4 m/s (a curious trot) it stays on the walk clip, just a quicker step; the gallop is for attacks
	galS = clampf((sp - 3.8) / 1.4, 0, 1)
	var g := galS * galS * (3 - 2 * galS)
	var wWalk := mv * (1 - g) * (1 - c)
	var wStalk := mv * (1 - g) * c
	var wGal := mv * g
	if mv > 0:
		var stride: float = (wWalk * LionRig.STRIDE.walk + wStalk * LionRig.STRIDE.stalk + wGal * LionRig.STRIDE.gallop) / mv
		gaitPh = fposmod(gaitPh + sp * dt / stride, 1.0)
	idleT += dt * (3.2 if st == ST.TIRED else 1.0)
	# ---- body: overrides, strongest first
	if roarPose > 2.0 and roarPose > _roarPrev + 0.5 and sp < 1.5 and not kill and rr < 0.05: _play("roar")
	_roarPrev = roarPose
	killW = 1.0 if kill else U.approach(killW, 0.0, dt * 9)
	feedW = U.approach(feedW, 1.0 if (st == ST.FEED and not (headUpT > 0)) else 0.0, dt * 2.5)
	var actW := 0.0
	if act != "":
		actT += dt
		var L := rig.length(act)
		if actT >= L: act = ""
		else: actW = minf(1.0, minf(actT / 0.1, (L - actT) / 0.22))
		if act != "lunge": # roar and swipes are done standing: if it starts running, the run wins
			actW *= 1.0 - clampf((sp - 0.6) / 0.9, 0, 1)
			if sp > 1.5: act = ""
	var layers := []
	var rem := 1.0
	if killW > 0:
		var kc := _killClip()
		layers.append([kc[0], kc[1], killW]); rem -= killW
	var w := rr * rem
	if w > 0: layers.append(["rear", t, w]); rem -= w
	w = actW * rem
	if w > 0: layers.append([act, actT, w]); rem -= w
	w = feedW * rem
	if w > 0: layers.append(["feed", t, w]); rem -= w
	layers.append(["idle", idleT, rem * (1 - mv) * (1 - c)])
	layers.append(["crouch", t, rem * (1 - mv) * c])
	layers.append(["walk", gaitPh * rig.length("walk"), rem * wWalk])
	layers.append(["stalk", gaitPh * rig.length("stalk"), rem * wStalk])
	layers.append(["gallop", gaitPh * rig.length("gallop"), rem * wGal])
	rig.apply(layers)
	# ---- head and eyes: locked on you whenever it knows where you are
	var busy := maxf(feedW, rr)
	var lookT := 0.0
	var pitchT := 0.0
	var lit := lightT > 0 and player != null and not same # glaring up (or down) into your beam
	var staring: bool = (st in [ST.ALERT, ST.STALK, ST.CHARGE, ST.KILL, ST.MENACE, ST.FRENZY, ST.LADDER] and same) or caged or lit
	if staring:
		var lim := 1.7 if (st == ST.MENACE or caged) else 1.25
		lookT = clampf(U.wrapAngle(atan2(p.pos.x - pos.x, p.pos.z - pos.z) - heading), -lim, lim)
		# up at a balcony it measures the real horizontal gap (dist adds the height for sound)
		var hd: float = U.hypot(p.pos.x - pos.x, p.pos.z - pos.z) if not same else dist
		pitchT = clampf(atan2((p.pos.y + 1.5) - headPos().y, maxf(0.6, hd - headReach)), -0.75, 0.85 if (caged or lit) else 0.5)
	elif sp < 0.3: lookT = sin(t * 0.4) * 0.7 + sin(t * 1.3) * 0.12 # scanning the dark
	lookS = U.approach(lookS, lookT * (1 - busy), dt * (3.5 if staring else 1.6))
	lookPitchS = U.approach(lookPitchS, pitchT * (1 - busy), dt * 2.5)
	var nx := 0.0
	if headDown and feedW < 0.5: nx = (0.5 - 0.25 * c) + sin(t * 7) * 0.04 # nose to the floor, sniffing
	if airSniffT > 0: nx = -0.35 + sin(t * 7) * 0.04                        # nose up, scenting the air
	if roarPose > 0 and act != "roar" and not kill: nx = -0.4                # roaring on the move
	neckXS = U.approach(neckXS, nx, dt * 3)
	_turn(J.neck, neckXS * 0.6 - lookPitchS * 0.3, lookS * 0.3)
	_turn(J.neck1, neckXS * 0.4 - lookPitchS * 0.3, lookS * 0.3)
	var jaw: float = m.jaw.rotation.x * 0.9
	var hx := -lookPitchS * 0.4 + neckXS * 0.15
	var hy := lookS * 0.4
	var roll := lookS * -0.12 # a slight cock of the head into the turn
	if roarPose > 0 and not kill: jaw = maxf(jaw, 0.95 * clampf(roarPose / 0.4, 0, 1) * clampf((2.8 - roarPose) / 0.35, 0, 1) + 0.04 * sin(t * 38))
	elif st == ST.CHARGE or caged:
		jaw = maxf(jaw, 0.4 + 0.12 * sin(t * 11) + 0.08 * sin(t * 23)); hx -= 0.1; roll += sin(t * 1.7) * 0.08
	elif kill:
		var kt := stateTime
		jaw = minf(1.05, kt * 3) if kt < 0.75 else 0.25 + 0.8 * absf(sin((kt - 0.75) * 9))
	elif st == ST.LADDER and rr > 0.05: jaw = maxf(jaw, 0.35 + 0.15 * sin(t * 9))
	elif st == ST.FRENZY: jaw = maxf(jaw, 0.3 + 0.1 * sin(t * 7))
	elif st == ST.MENACE: jaw = maxf(jaw, 0.28 + 0.1 * sin(t * 5))
	elif st == ST.STALK and dist < 10: jaw = maxf(jaw, 0.18 + 0.06 * sin(t * 4))
	elif st == ST.TIRED: jaw = maxf(jaw, 0.22 + 0.06 * sin(t * 9)) # panting
	if act == "swipe_l" or act == "swipe_r" or act == "lunge": jaw = maxf(jaw, 0.75 * actW)
	_turn(J.jaw, jaw)
	# ---- eyes: locked on you when it stares; otherwise they dart from one thing to the next
	var roarK := clampf(roarPose / 0.4, 0, 1) * clampf((2.8 - roarPose) / 0.35, 0, 1) if (roarPose > 0 and not kill) else 0.0
	var striking := act == "swipe_l" or act == "swipe_r" or act == "lunge"
	var blinkNow := false
	dartT -= dt
	if dartT <= 0:
		dartT = U.rand(0.5, 2.4)
		var nd := U.rand(-0.32, 0.32)
		if absf(nd - dartYaw) > 0.3 and randf() < 0.5: blinkNow = true # a blink covers a big shift of the gaze
		dartYaw = nd; dartPitch = U.rand(-0.1, 0.08)
	var fixed := staring or roarK > 0 # a roaring lion looks straight ahead
	var eyeT := clampf(lookT - lookS, -0.4, 0.4) + (0.0 if fixed else dartYaw)
	eyeYawS = U.approach(eyeYawS, eyeT, dt * (9.0 if staring else 22.0))
	eyePitchS = U.approach(eyePitchS, 0.0 if fixed else dartPitch, dt * 14)
	for e in [J.FX_Eye_L, J.FX_Eye_R]: _turn(e, -lookPitchS * 0.3 + eyePitchS, eyeYawS)
	# ---- face. snarl: lips up off the teeth, nose wrinkled. anger: brows down and in. wide: eyes open.
	var snarl := 0.0
	var anger := 0.0
	var wide := 0.0
	var prick := 0.0 # ears up and forward: listening
	if kill: snarl = 1.0; anger = 1.0; wide = 1.0
	elif st == ST.CHARGE: snarl = 0.9 + 0.1 * sin(t * 13); anger = 1.0; wide = 0.9
	elif caged: snarl = 0.75 + 0.2 * sin(t * 6); anger = 1.0; wide = 0.65
	elif st == ST.MENACE: snarl = 0.6 + 0.25 * sin(t * 5); anger = 1.0; wide = 0.7
	elif st == ST.LADDER or st == ST.FRENZY: snarl = 0.7; anger = 0.9; wide = 0.7
	elif st == ST.STALK: snarl = 0.4 if dist < 10 else 0.1; anger = 0.8; wide = 0.35
	elif st == ST.ALERT: anger = 0.6; wide = 0.6; prick = 1.0
	elif st == ST.FEED: snarl = 0.35; anger = 0.3
	elif st == ST.FLEE: wide = 0.8 # frightened: eyes wide, ears flat
	elif st == ST.INVESTIGATE or st == ST.SEARCH: prick = 0.8; wide = 0.25
	if lightLookT > 0: prick = 1.0; wide = maxf(wide, 0.5)
	# startled: for a moment the eyes go round and the head pulls back, before the anger comes
	var startle := 0.0
	if st == ST.ALERT: startle = clampf(1 - stateTime / 0.7, 0, 1)
	elif st == ST.MENACE and men.get("startle", 0.0) > 0: startle = clampf(1 - men.t / 0.9, 0, 1)
	if startle > 0: wide = maxf(wide, startle); anger *= 1 - 0.7 * startle
	if roarK > 0: snarl = maxf(snarl, 0.55 + 0.75 * roarK); anger = maxf(anger, 0.8); wide = maxf(wide, 0.85 * roarK)
	elif roarPose > 0: snarl = maxf(snarl, 0.55); anger = maxf(anger, 0.7)
	elif jawT > 0: snarl = maxf(snarl, 0.8); anger = maxf(anger, 0.7); wide = maxf(wide, 0.4) # every growl and snarl bares the teeth
	if striking: snarl = maxf(snarl, 1.15 * actW); anger = 1.0; wide = maxf(wide, actW)
	# your light full in its eyes: it narrows them (unless it's already coming for you)
	var squint := eyeShine * (1 - wide) * (0.0 if kill else 1.0)
	snarlS = U.approach(snarlS, snarl, dt * 7)
	angerS = U.approach(angerS, anger, dt * 3)
	wideS = U.approach(wideS, wide, dt * (12.0 if wide > wideS else 3.0)) # eyes fly open, and ease back
	squintS = U.approach(squintS, squint, dt * 5)
	prickS = U.approach(prickS, prick, dt * 8)
	# the corners of the mouth draw back with the gape: all the way in the roar, the bite and the kill
	var corner := 0.35 * snarl
	if kill: corner = 1.0
	elif roarK > 0: corner = maxf(corner, roarK)
	elif st == ST.CHARGE: corner = 0.6
	if striking: corner = maxf(corner, actW)
	cornerS = U.approach(cornerS, corner, dt * 7)
	# pupils: big in the dark, huge in the attack, pinched down by your flashlight
	var pup := 0.25 + 0.11 * maxf(wide, rageS) + 0.05 * prick
	pup = lerpf(pup, 0.11, clampf(eyeShine * 1.3, 0, 1))
	pupilS = U.approach(pupilS, pup, dt * (1.6 if pup < pupilS else 0.9))
	for em2 in eyeMats: em2.set_shader_parameter("pupil", pupilS)
	# blinking: slow and regular when calm; a hunting lion hardly blinks at all
	blinkT -= dt
	if blinkNow and not staring: blinkT = 0.0
	if blinkT <= 0: blinkT = U.rand(2.5, 6.0) * (3.0 if staring else 1.0) * (0.4 if squintS > 0.4 else 1.0); blinkPh = 0.17
	var blink := 0.0
	if blinkPh > 0: blinkPh -= dt; blink = sin(PI * clampf(blinkPh / 0.17, 0, 1))
	if kill: blink = 0.0
	var sleepy := 0.25 if st == ST.TIRED else 0.12 * feedW
	# the snarl is never even: one side of the lip curls higher, and the lips quiver while it growls
	var lop := sin(t * 0.9) * 0.6 + sin(t * 2.3) * 0.4
	var quiver := (sin(t * 34) * 0.05 + sin(t * 21) * 0.04) * (1.0 if (jawT > 0 or roarK > 0 or st == ST.CHARGE) else 0.3)
	var narrow := 1 - wideS
	for i in 2:
		var sg := -1.0 if i else 1.0 # L, R
		var sfx := "_R" if i else "_L"
		var sn := snarlS * (1 + sg * 0.14 * lop * clampf(1.3 - snarlS, 0, 1) + quiver)
		_turn(J["FX_LidUp" + sfx], -0.3 * wideS + (0.13 * angerS + 0.08 * snarlS) * narrow + sleepy + 0.2 * squintS + 0.75 * blink, 0.0, sg * 0.3 * angerS * (1 - 0.5 * wideS))
		_turn(J["FX_LidLow" + sfx], -((0.09 * snarlS + 0.06 * angerS) * narrow + 0.1 * squintS + 0.14 * blink) + 0.07 * wideS)
		_shift(J["FX_Brow" + sfx], Vector3(-sg * 0.012 * angerS, (-0.022 * angerS - 0.006 * snarlS) * (1 - 0.55 * wideS) + 0.009 * wideS, 0.004 * angerS))
		_shift(J["FX_Lip" + sfx], Vector3(sg * 0.009 * sn, 0.048 * sn, -0.016 * sn))
		_shift(J.get("FX_Corner" + sfx), Vector3(sg * 0.008 * cornerS, 0.012 * cornerS, -0.035 * cornerS * (1 + quiver)))
	# the head shudders with the roar, and jerks back when it's startled
	_turn(J.head, hx - 0.16 * startle, hy, roll + sin(t * 29) * 0.02 * roarK)
	# nose: wrinkled up in the snarl; twitching when it works a scent; nostrils flare as it pants
	var tw2 := 0.0
	if headDown and feedW < 0.5: tw2 = maxf(0, sin(t * 7)) * 0.35
	elif st == ST.TIRED: tw2 = maxf(0, sin(t * 9)) * 0.2
	var ns := snarlS * (1 + quiver) + tw2
	_shift(J.FX_Nose, Vector3(0, 0.017 * ns, -0.016 * ns))
	_turn(J.FX_Nose, -0.22 * ns)
	# ears: laid back when it means it (and to roar), pricked forward to listen; now and then one flicks
	var flat := 1.0 if (st in [ST.STALK, ST.CHARGE, ST.KILL, ST.MENACE, ST.LADDER, ST.FRENZY, ST.FLEE] or caged) else 0.0
	flat = maxf(flat, roarK)
	if startle > 0: flat *= 1 - startle
	flatS = U.approach(flatS, flat, dt * 5)
	earTwT -= dt
	if earTwT <= 0: earTwT = U.rand(1.2, 5.0); earTwPh = 0.16; earTwSide = randi() % 2
	var tw := 0.0
	if earTwPh > 0: earTwPh -= dt; tw = sin(PI * clampf(earTwPh / 0.16, 0, 1)) * 0.4
	var pk := prickS * (1 - flatS)
	# one ear leads towards whatever the eyes went to
	_turn(J.FX_Ear_L, -0.6 * flatS + 0.22 * pk, 0.3 * pk * clampf(eyeYawS * 2, -1, 1), 0.4 * flatS - 0.12 * pk + (tw if earTwSide == 0 else 0.0))
	_turn(J.FX_Ear_R, -0.6 * flatS + 0.22 * pk, 0.3 * pk * clampf(eyeYawS * 2, -1, 1), -0.4 * flatS + 0.12 * pk - (tw if earTwSide == 1 else 0.0))
	# ---- tail
	var tail: Array = m.tail
	for i in J.tail.size():
		var sgm: Node3D = tail[mini(tail.size() - 1, i * 2 + 1)]
		_turn(J.tail[i], (sgm.rotation.x - 0.12) * 0.5, sgm.rotation.y * 1.6)
	# crouched and watching you, the tip of the tail twitches on its own
	if (st == ST.STALK or st == ST.MENACE or caged) and J.tail.size() > 0:
		_turn(J.tail[J.tail.size() - 1], 0.0, sin(t * 11) * 0.45 * pow(maxf(0, sin(t * 1.7)), 3))

# ------------------------------------------------------------------------------------ the GLB lion
## The rigged lion (assets/lion.glb) replaces the procedural meshes when present. The procedural
## rig keeps driving posture; the GLB plays its clip (looped) and the AI's joint angles are added
## on top of the skeleton's bones, like the JS's GLTFLoader + AnimationMixer path.
func _loadGltf() -> void:
	var path := GLB_PATH_V2 if ResourceLoader.exists(GLB_PATH_V2) else GLB_PATH
	if not ResourceLoader.exists(path): return
	var ps = load(path)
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
		# the bind-pose bounds don't follow the pose (rearing, the pounce): a few metres of margin
		# covers every pose, without the old 16 km that kept it from ever being culled
		o.extra_cull_margin = 4.0
		for si in o.mesh.get_surface_count():
			var src = o.get_active_material(si)
			if not (src is StandardMaterial3D): continue
			var mt: StandardMaterial3D = src.duplicate()
			# mane/fur cards: cut-out instead of blended so they sort correctly in the dark
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mt.alpha_scissor_threshold = 0.45
			mt.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			mt.cull_mode = BaseMaterial3D.CULL_DISABLED
			if mt.albedo_texture and String(src.resource_name).contains("Eye"):
				var es := ShaderMaterial.new(); es.shader = _eyeShader()
				es.set_shader_parameter("tex", mt.albedo_texture)
				eyeMats.append(es); o.set_surface_override_material(si, es)
				continue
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
	var k := 3.3 / maxf(size.x, size.z) # nose to tail tip (the whole rig is then scaled by the root's 1.32)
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
	if ap != null and ap.has_animation("walk") and ap.has_animation("idle"):
		# lion_v2: the clips are blended by LionRig, the AnimationPlayer only holds them
		rig = LionRig.new(sk, ap); gltf.clips = ap.get_animation_list(); ap.active = false
		for bi in rig.bones: animated[sk.get_bone_name(bi)] = true
	elif ap != null and ap.get_animation_list().size():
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
	for bi in sk.get_bone_count(): bones[re.sub(sk.get_bone_name(bi), "")] = bi # the old file: Bip01-Head_9
	for bi in sk.get_bone_count(): bones[sk.get_bone_name(bi)] = bi               # lion_v2: clean names (BN_Tail_04 is a name, not a suffix)
	var bind := func(name: String):
		if not bones.has(name): return null
		var bi: int = bones[name]
		var q := (toRoot.basis * sk.get_bone_global_pose(bi).basis).orthonormalized().get_rotation_quaternion().inverse()
		var par := sk.get_bone_parent(bi)
		var pb := (toRoot.basis * sk.get_bone_global_pose(par).basis) if par >= 0 else toRoot.basis
		return {"b": bi, "rest": sk.get_bone_pose_rotation(bi), "animated": animated.has(sk.get_bone_name(bi)),
			"side": q * Vector3(1, 0, 0), "up": q * Vector3(0, 1, 0), "fwd": q * Vector3(0, 0, 1),
			"pos": sk.get_bone_pose_position(bi), "pinv": pb.inverse()} # pinv: lion space -> the parent bone's space
	var P := "Bip01-"
	var legNames := [[P + "L-UpperArm", P + "L-Forearm", P + "L-Hand"], [P + "R-UpperArm", P + "R-Forearm", P + "R-Hand"],
		[P + "L-Thigh", P + "L-Calf", P + "L-HorseLink"], [P + "R-Thigh", P + "R-Calf", P + "R-HorseLink"]]
	var jl := []
	for l in legNames: jl.append(l.map(func(n): return bind.call(n)))
	gltf.joints = {
		"legs": jl, "neck": bind.call(P + "Neck"), "neck1": bind.call(P + "Neck1"), "head": bind.call(P + "Head"), "jaw": bind.call("BN_Mouth_01"),
		"spine": bind.call(P + "Spine1"), "tail": ["BN_Tail_01", "BN_Tail_02", "BN_Tail_03", "BN_Tail_04"].map(func(n): return bind.call(n)),
	}
	for n in ["FX_Eye_L", "FX_Eye_R", "FX_LidUp_L", "FX_LidUp_R", "FX_LidLow_L", "FX_LidLow_R", "FX_Brow_L", "FX_Brow_R",
			"FX_Lip_L", "FX_Lip_R", "FX_Corner_L", "FX_Corner_R", "FX_Ear_L", "FX_Ear_R", "FX_Nose"]:
		gltf.joints[n] = bind.call(n)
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
	if rig != null and gltf.joints.FX_Eye_L != null:
		# real eyeballs: the eye-shine sits on each pupil and turns with the eye
		for i in m.eyeSprites.size():
			var spr: Node3D = m.eyeSprites[i]
			var ej: Dictionary = gltf.joints.FX_Eye_L if i else gltf.joints.FX_Eye_R
			var att := BoneAttachment3D.new(); att.name = "EyeAttach" + str(i)
			sk.add_child(att); att.bone_idx = ej.b
			spr.get_parent().remove_child(spr); att.add_child(spr)
			var ws: float = (Transform3D(Basis.from_scale(root.scale), Vector3.ZERO) * toRoot * sk.get_bone_global_pose(ej.b)).basis.get_scale().x
			spr.position = ej.fwd * 0.8; spr.rotation = Vector3.ZERO; spr.scale = Vector3.ONE * (0.05 / ws)
	print("lion GLB loaded ", size, " ", gltf.clips)

## The eyeball: the painted iris with a pupil that opens and closes (the texture's own pupil is
## 0.20 of the eyeball's radius, its iris 0.62; see models/lion_v2/build/01_model.py), and the
## eye-shine in the pupil when your light is on it.
static var _eyeSh: Shader = null
static func _eyeShader() -> Shader:
	if _eyeSh == null:
		_eyeSh = Shader.new()
		_eyeSh.code = """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_linear, repeat_disable;
uniform float pupil = 0.27;
uniform float glow = 0.12;
uniform float shine = 0.0;
uniform vec3 glow_col : source_color = vec3(1.0, 0.7, 0.32);
uniform vec3 shine_col : source_color = vec3(0.8, 1.0, 0.55);
const float PR = 0.2;
const float IR = 0.62;
void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float r = length(d);
	float p = clamp(pupil, 0.05, IR - 0.08);
	float rs = r < p ? r * PR / p : (r < IR ? PR + (r - p) * (IR - PR) / (IR - p) : r);
	vec3 c = texture(tex, 0.5 + (r > 0.0001 ? d / r : vec2(0.0)) * rs * 0.5).rgb;
	ALBEDO = c;
	ROUGHNESS = 0.16;
	// the iris keeps a little light of its own; the eye-shine comes back out through the pupil
	EMISSION = c * (glow_col + 1.0) * glow + shine_col * shine * (1.0 - smoothstep(p - 0.03, p + 0.01, r));
}
"""
	return _eyeSh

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
