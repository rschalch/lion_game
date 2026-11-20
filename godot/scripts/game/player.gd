class_name Player
extends RefCounted
## Port of src/player.js: first-person movement, stamina, escalator ramps, stepping up stairs,
## jumping and climbing (mantling), scripted moves (ladders, elevator rides) and the body model
## shown in third-person / top-down view.

const P := {"walk": 4.3, "sprint": 7.4, "crouch": 2.0, "eye": 1.74, "eyeCrouch": 1.0, "radius": 0.35}
# Jumping and climbing: a ~1 m jump; you can pull yourself up onto anything up to ~2 m
# (counters, tables, benches, shelving, cars, kiosks). Railings, void edges and parapets can't be climbed.
const JUMP := {"v": 5.3, "g": 14.0, "reach": 1.05, "maxTop": 2.05, "stamina": 0.05}
# stairs, cinema tiers and raised floors: you walk up and down steps this high without jumping
const STEP := 0.38
# how far up an escalator's run you can still step onto it from the floor it starts on
const BOARD := 1.6
# Falls. Over a balustrade (Space while walking into it) you can drop through the atrium and court
# voids or onto an escalator. A drop of `hurt` metres or more (one floor) leaves you hurt: you can
# only crawl for `injury` seconds. `death` or more (two floors) kills you. Landing on an
# escalator's steps never hurts.
const FALL := {"hurt": 4.0, "death": 13.0, "injury": 90.0, "crawl": 1.0, "eyeCrawl": 0.55}

static func buildBody() -> PlayerBody:
	var g := PlayerBody.new()
	g.visible = false
	return g

var body: PlayerBody
var pos := Vector3()
var vel := Vector2()
var floor: int = 0
var yaw := 0.0
var pitch := 0.0
var stamina := 1.0
var exhausted := false
var staminaDelay := 0.0
var crouching := false
var eyeH: float = P.eye
var ramp = null      # a C.RAMPS entry while riding an escalator
var scripted = null  # JS `script` (a scripted move; `script` is taken by Object in Godot)
var lift := 0.0      # height of what you stand on, above the floor
var vy := 0.0
var air := false
var mantle = null
var speed := 0.0
var sprinting := false
var bobPhase := 0.0
var stepDist := 0.0
var frozen := false
var landDip := 0.0
var flashlight := false
var hasTorch := false   # you wake without one: the torch shop next to the cinema has them
var hasNvg := false     # night-vision goggles (the same torch shop): N
var nvg := false        # wearing them, switched on
var battery := 1.0
var cans := 2
var fuses := 0
var meat := 0
## Hunger, 0 (fed) to 1 (starving). It creeps up as you play (~25 min from fed to starving, faster
## while you sprint); past HUNGER_WEAK you get weak: a slower sprint that tires you sooner. Eat at a
## vending machine or from kitchen scraps (main.gd: eatAt).
const HUNGER_START := 0.2   # you slept through dinner
const HUNGER_TIME := 1500.0 # seconds from fed to starving
const HUNGER_WEAK := 0.35
var hunger := HUNGER_START
var injured := 0.0     # seconds left crawling after a bad fall
var fallTop := 0.0     # the highest y since you left the ground (the fall is measured from here)
var fallEvent := ""    # "hurt" or "dead" after a landing; main.gd reads and clears it
## How weak hunger has made you: 0 (fine) to 1 (starving).
func weakness() -> float: return clampf((hunger - HUNGER_WEAK) / (1.0 - HUNGER_WEAK), 0.0, 1.0)

func _init(spawn: Dictionary) -> void:
	body = buildBody()
	reset(spawn)
	flashlight = false; hasTorch = false; hasNvg = false; nvg = false; battery = 1.0; cans = 2; fuses = 0; meat = 0; hunger = HUNGER_START

func reset(spawn: Dictionary) -> void:
	floor = int(spawn.f); pos = Vector3(spawn.x, spawn.f * C.H, spawn.z)
	yaw = spawn.yaw; pitch = 0.0; vel = Vector2.ZERO
	stamina = 1.0; exhausted = false; staminaDelay = 0.0
	crouching = false; eyeH = P.eye; ramp = null; scripted = null
	lift = 0.0; vy = 0.0; air = false; mantle = null
	speed = 0.0; sprinting = false; bobPhase = 0.0; stepDist = 0.0; frozen = false
	injured = 0.0; fallTop = pos.y; fallEvent = ""

func lookDir() -> Vector3:
	var cp := cos(pitch)
	return Vector3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)

var bobY: float:
	get:
		var amp := minf(speed / P.sprint, 1.0) * (0.09 if sprinting else 0.06)
		return (absf(sin(bobPhase)) - 0.5) * amp

func eye() -> Vector3: return Vector3(pos.x, pos.y + eyeH + bobY, pos.z)

var surface: String:
	get:
		if ramp: return "metal"
		if floor == C.ROOF or (floor == C.GROUND and C.outdoors(pos.x, pos.z)): return "roof"
		return "store" if absf(pos.z) > C.COR + 0.2 else "tile"

## Scripted movement along a polyline (ladders, elevator rides). pts: Array of {x,y,z} (or Vector3).
## o: {onTick: Callable, tickEvery = 0.35, onDone: Callable}
func startScript(pts: Array, duration: float, endFloor: int, o: Dictionary = {}) -> void:
	var len := 0.0
	for i in range(1, pts.size()):
		len += U.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z)
	scripted = {"pts": pts, "len": len, "t": 0.0, "duration": duration, "endFloor": endFloor,
		"onTick": o.get("onTick", Callable()), "tickEvery": o.get("tickEvery", 0.35), "tickAcc": 0.0,
		"onDone": o.get("onDone", Callable())}
	ramp = null; vel = Vector2.ZERO; crouching = false
	lift = 0.0; vy = 0.0; air = false; mantle = null

func _updateScript(dt: float) -> void:
	var s: Dictionary = scripted
	s.t = minf(1.0, s.t + dt / s.duration)
	var target: float = s.t * s.len
	var pts: Array = s.pts
	for i in range(1, pts.size()):
		var a = pts[i - 1]
		var b = pts[i]
		var seg := U.hypot(b.x - a.x, b.y - a.y, b.z - a.z)
		if target <= seg or i == pts.size() - 1:
			var u := minf(1.0, target / seg) if seg > 0 else 1.0
			pos = Vector3(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.z + (b.z - a.z) * u)
			break
		target -= seg
	s.tickAcc += dt
	var onTick: Callable = s.onTick
	if onTick.is_valid() and s.tickAcc > s.tickEvery:
		s.tickAcc = 0.0; onTick.call()
	floor = int(round(pos.y / C.H))
	if s.t >= 1.0:
		floor = s.endFloor; pos.y = s.endFloor * C.H
		scripted = null
		var onDone: Callable = s.onDone
		if onDone.is_valid(): onDone.call()

## input: GameInput (or anything with dx, dy, down(), consume()). floorColliders: per-floor Array or
## ColliderSet. onStep: func(kind: String, surface: String).
func update(dt: float, input, floorColliders: Array, sens: float, onStep: Callable) -> void:
	yaw -= input.dx * sens
	pitch = clampf(pitch - input.dy * sens, -1.45, 1.45)
	# no F/C while a panel has the keyboard (typing a login must not toggle the torch or crouch)
	if not frozen and input.consume("KeyF") and hasTorch and battery > 0:
		flashlight = not flashlight
		if flashlight: nvg = false   # a flashlight in the goggles would blind you
	if not frozen and input.consume("KeyN") and hasNvg and battery > 0:
		nvg = not nvg
		if nvg: flashlight = false
	if flashlight:
		battery = maxf(0.0, battery - dt / 4500.0) # ~75 minutes on a full battery
		if battery <= 0: flashlight = false
	if nvg:
		battery = maxf(0.0, battery - dt / 9000.0) # the goggles sip it: ~150 minutes
		if battery <= 0: nvg = false
	if scripted: speed = 0.0; sprinting = false; _updateScript(dt); return
	if mantle: _updateMantle(dt, onStep); return
	if injured > 0:
		injured = maxf(0.0, injured - dt); crouching = true
		input.consume("KeyC")   # you can't get up yet
	elif not frozen and input.consume("KeyC"): crouching = not crouching

	var f := 0.0
	var r := 0.0
	if not frozen:
		if input.down("KeyW") or input.down("ArrowUp"): f += 1
		if input.down("KeyS") or input.down("ArrowDown"): f -= 1
		if input.down("KeyD") or input.down("ArrowRight"): r += 1
		if input.down("KeyA") or input.down("ArrowLeft"): r -= 1
	var wants := f != 0 or r != 0
	var sprint: bool = (input.down("ShiftLeft") or input.down("ShiftRight")) and wants and f >= 0 and not exhausted and injured <= 0
	if sprint and crouching: crouching = false
	# weak with hunger, your sprint drops from 7.4 to 5.6 m/s
	var target: float = FALL.crawl if injured > 0 else (P.crouch if crouching else ((P.sprint - 1.8 * weakness()) if sprint else P.walk))
	var fx := -sin(yaw)
	var fz := -cos(yaw)
	var rx := cos(yaw)
	var rz := -sin(yaw)
	var mx := fx * f + rx * r
	var mz := fz * f + rz * r
	var ml := U.hypot(mx, mz)
	if ml > 0: mx /= ml; mz /= ml
	var k := minf(1.0, (10.0 if wants else 12.0) * dt)
	vel.x += (mx * target - vel.x) * k
	vel.y += (mz * target - vel.y) * k

	var cols = floorColliders[floor]
	# jump / climb (Space). In front of something climbable you pull yourself up onto it.
	if input.consume("Space") and not ramp and not frozen and injured <= 0:
		var yawF := atan2(-mx, -mz) if ml > 0 else yaw
		# walking into a balustrade: over it (only on purpose: you must be moving into it)
		if ml > 0 and _tryVault(cols, yawF): return
		if not _tryMantle(cols, yawF, JUMP.reach if air else JUMP.reach + 0.25) and not air and stamina > JUMP.stamina:
			vy = JUMP.v; air = true; crouching = false; fallTop = pos.y
			stamina -= JUMP.stamina; staminaDelay = 0.6
			onStep.call("jump", surface)
	# in the air, pushing forward into a ledge you can reach: grab it and climb
	if air and f > 0 and injured <= 0 and _tryMantle(cols, atan2(-mx, -mz), JUMP.reach): return

	var ox := pos.x
	var oz := pos.z
	pos.x += vel.x * dt; pos.z += vel.y * dt
	if ramp:
		var rp: Dictionary = ramp
		var lim: float = C.ESC_W - P.radius
		var ax: bool = rp.axis == "x"
		if ax: pos.z = clampf(pos.z, rp.c - lim, rp.c + lim)
		else: pos.x = clampf(pos.x, rp.c - lim, rp.c + lim)
		var t: float = ((pos.x if ax else pos.z) - rp.low) / (rp.high - rp.low)
		if t <= 0: floor = rp.f; ramp = null; pos.y = rp.f * C.H
		elif t >= 1: floor = rp.f + 1; ramp = null; pos.y = (rp.f + 1) * C.H
		else: pos.y = (rp.f + t) * C.H
	else:
		var stepY := 0.05 if air else STEP
		# over a void (gone over its balustrade) or in the air over an escalator's steps, the rails
		# round it don't push you back out
		var passTop := -1.0
		if C.slabHole(floor, pos.x, pos.z): passTop = Phys.RAIL_TOP
		if air and not _stepsAt(pos.x, pos.z).is_empty(): passTop = 3.0
		pos = Phys.resolveCircle(pos, P.radius, cols, lift + stepY, lift, passTop)
		# walking onto an escalator from the top: the opening it comes up through is a hole in
		# the floor, but you step onto the steps, not into it
		if not air and lift <= 0.05: _board()
		# standing on things, stepping up and down stairs, walking off edges, falling and landing
		var sup := Phys.supportAt(pos.x, pos.z, lift + stepY, cols)
		if sup <= 0.0 and not ramp and C.slabHole(floor, pos.x, pos.z): sup = -INF   # no floor here: you fall
		if ramp: sup = lift
		elif not air and sup > lift + 0.01: eyeH -= sup - lift; lift = sup
		elif not air and sup < lift - 0.02 and lift - sup <= STEP: eyeH += lift - sup; lift = sup
		if not air and not ramp and sup < lift - 0.02: air = true; vy = 0.0
		if air:
			var y0 := floor * C.H + lift
			vy -= JUMP.g * dt; lift += vy * dt
			var st := _stepsAt(pos.x, pos.z)
			if not st.is_empty() and y0 >= st.y - 0.02 and floor * C.H + lift <= st.y:
				# onto an escalator's steps: they catch you, whatever the height
				ramp = st.ramp; floor = st.ramp.f; lift = 0.0; vy = 0.0; air = false; pos.y = st.y
				onStep.call("land", "metal"); landDip = 0.2
			elif lift <= sup:
				var hard := -vy
				lift = sup; vy = 0.0; air = false
				var drop := fallTop - (floor * C.H + lift)
				if drop >= FALL.death:
					fallEvent = "dead"; onStep.call("landHard", surface); landDip = 0.35
				elif drop >= FALL.hurt:
					fallEvent = "hurt"; injured = FALL.injury; crouching = true; sprinting = false
					onStep.call("landHard", surface); landDip = 0.35
				elif hard > 2.5:
					onStep.call("landHard" if hard > 5 else "land", surface); landDip = minf(0.35, hard * 0.05)
			elif lift < -0.4 and floor > 0:
				# through the hole, past the slab: now over the floor below
				floor -= 1; lift += C.H
		if not ramp and lift <= 0.05 and lift >= -0.05: _board()
		if ramp and air: air = false; vy = 0.0; lift = 0.0
		if not ramp: pos.y = floor * C.H + lift
	fallTop = maxf(fallTop, pos.y) if air else pos.y
	var moved := U.hypot(pos.x - ox, pos.z - oz)
	speed = moved / maxf(dt, 1e-4)
	sprinting = sprint and speed > 5.5

	hunger = minf(1.0, hunger + dt / HUNGER_TIME * (2.0 if sprinting else 1.0))
	var weak := weakness()
	if sprinting:
		stamina -= dt / 14.0 * (1.0 + 0.8 * weak); staminaDelay = 0.8 # ~14 s of sprinting (under 8 s starving)
		if stamina <= 0: stamina = 0.0; exhausted = true
	else:
		staminaDelay -= dt
		if staminaDelay <= 0: stamina = minf(1.0, stamina + dt / 6.0 * (1.0 - 0.5 * weak))
		if exhausted and stamina > 0.35: exhausted = false
	landDip = maxf(0.0, landDip - dt * 1.2)
	var eyeT: float = (FALL.eyeCrawl if injured > 0 else (P.eyeCrouch if crouching else P.eye)) - landDip
	eyeH += (eyeT - eyeH) * minf(1.0, dt * 8)

	# ~2 steps/s walking, ~2.8 sprinting: long, natural strides at game speed
	var stride := 1.2 if crouching else (2.6 if sprinting else 2.0)
	if air: moved = 0.0 # no footsteps in mid-air
	stepDist += moved
	bobPhase += (moved / stride) * PI
	if stepDist >= stride:
		stepDist -= stride
		onStep.call("crouch" if crouching else ("sprint" if sprinting else "walk"), surface)

## Step onto an escalator you're standing at the end of (sets `ramp`).
func _board() -> void:
	for rp in C.RAMPS:
		if rp.f != floor and rp.f + 1 != floor: continue
		var ax: bool = rp.axis == "x"
		var along: float = pos.x if ax else pos.z
		var across: float = pos.z if ax else pos.x
		if along > minf(rp.low, rp.high) and along < maxf(rp.low, rp.high) and absf(across - rp.c) < C.ESC_W:
			# downstairs you step on at the low end only: further along you are walking through
			# underneath it; upstairs at the top end only (further along is the opening it comes up
			# through: you'd have gone over its balustrade and fall onto it)
			if rp.f == floor and absf(along - rp.low) > BOARD: continue
			if rp.f + 1 == floor and absf(along - rp.high) > BOARD: continue
			ramp = rp; return

## The escalator steps at (x, z) on this floor or just below it: {ramp, y (world height of the
## tread there)}, or {} when there are none.
func _stepsAt(x: float, z: float) -> Dictionary:
	for rp in C.RAMPS:
		if rp.f != floor and rp.f + 1 != floor: continue
		var ax: bool = rp.axis == "x"
		var along: float = x if ax else z
		var across: float = z if ax else x
		if along > minf(rp.low, rp.high) and along < maxf(rp.low, rp.high) and absf(across - rp.c) < C.ESC_W:
			return {"ramp": rp, "y": (rp.f + (along - rp.low) / (rp.high - rp.low)) * C.H}
	return {}

## Over the balustrade just ahead (a waist-high barrier: round the atrium and court voids, along
## the escalators) when what's beyond it is a hole in the floor or an escalator's steps. Into a
## void you then fall; onto the steps you land on them.
func _tryVault(cols, yaw_: float) -> bool:
	var fx := -sin(yaw_)
	var fz := -cos(yaw_)
	for ahead in [P.radius + 0.08, P.radius + 0.2, P.radius + 0.45]:   # escalator rails are thin
		var x: float = pos.x + fx * ahead
		var z: float = pos.z + fz * ahead
		var o := Phys.obstacleAt(x, z, cols, lift)
		if not o.barrier or o.top - lift < 0.5: continue
		# land past the rail: far enough that you're clear of it
		var lx: float = x + fx * (0.25 + P.radius)
		var lz: float = z + fz * (0.25 + P.radius)
		var st := _stepsAt(lx, lz)
		var steps: float = 0.0 if st.is_empty() else st.y - floor * C.H   # the tread, above this floor
		var onSteps: bool = not st.is_empty() and steps >= 0.0
		# beside an escalator's low end the barrier is its boxed-in underside (2.1 m): the steps on it
		# are what you reach for
		if o.top > (WP.ESC_CLEAR + 0.1 if onSteps else Phys.RAIL_TOP): continue
		if onSteps and steps - lift > JUMP.maxTop: return false   # too high up the run to reach
		if not onSteps and not C.slabHole(floor, lx, lz): continue
		var y1: float = steps if onSteps else o.top + 0.15
		mantle = {"vault": true, "t": 0.0, "dur": 0.5, "y0": lift, "y1": y1, "apex": maxf(o.top + 0.2, y1),
			"x0": pos.x, "z0": pos.z, "x1": lx, "z1": lz, "ramp": st.ramp if onSteps else null}
		vel = Vector2(fx, fz) * 1.5; vy = 0.0; air = false; crouching = false
		stamina = maxf(0.0, stamina - JUMP.stamina); staminaDelay = 0.6
		return true
	return false

## Pull up onto the obstacle just ahead if it's low enough to reach and there's room on top.
func _tryMantle(cols, yaw_: float, reach: float) -> bool:
	var fx := -sin(yaw_)
	var fz := -cos(yaw_)
	for ahead in [P.radius + 0.25, P.radius + 0.55]:
		var x: float = pos.x + fx * ahead
		var z: float = pos.z + fz * ahead
		var o := Phys.obstacleAt(x, z, cols, lift)
		if o.barrier or o.top <= lift + 0.3 or o.top - lift > minf(reach, JUMP.maxTop): continue
		# land a bit further in so you're standing on it, not on its edge
		var tx: float = pos.x + fx * (ahead + 0.25)
		var tz: float = pos.z + fz * (ahead + 0.25)
		var onTop: bool = Phys.supportAt(tx, tz, o.top + 0.01, cols) >= o.top - 0.01
		var lx: float = tx if onTop else x
		var lz: float = tz if onTop else z
		var dh: float = o.top - lift
		mantle = {"t": 0.0, "dur": 0.3 + dh * 0.22, "y0": lift, "y1": o.top, "x0": pos.x, "z0": pos.z, "x1": lx, "z1": lz}
		vel = Vector2.ZERO; vy = 0.0; air = false; crouching = false
		return true
	return false

static func _e(u: float) -> float: return u * u * (3 - 2 * u)

func _updateMantle(dt: float, onStep: Callable) -> void:
	var m: Dictionary = mantle
	m.t = minf(1.0, m.t + dt / m.dur)
	if m.get("vault", false): _updateVault(m, dt, onStep); return
	var up := minf(1.0, m.t / 0.7)
	var fw := maxf(0.0, (m.t - 0.45) / 0.55) # up first, then over the edge
	lift = m.y0 + (m.y1 - m.y0) * _e(up)
	pos.x = m.x0 + (m.x1 - m.x0) * _e(fw); pos.z = m.z0 + (m.z1 - m.z0) * _e(fw)
	pos.y = floor * C.H + lift
	speed = 0.0; sprinting = false
	eyeH += (P.eye - 0.25 * sin(PI * m.t) - eyeH) * minf(1.0, dt * 10)
	if m.t >= 1:
		mantle = null; onStep.call("climb", surface)

## A hand on the rail and over: an arc from where you stand to past the rail, then you fall (or
## you are on the escalator steps).
func _updateVault(m: Dictionary, dt: float, onStep: Callable) -> void:
	var t: float = m.t
	var mid: float = (m.y0 + m.y1) / 2
	lift = m.y0 + (m.y1 - m.y0) * t + (m.apex - mid) * 4.0 * t * (1.0 - t)
	pos.x = m.x0 + (m.x1 - m.x0) * _e(t); pos.z = m.z0 + (m.z1 - m.z0) * _e(t)
	pos.y = floor * C.H + lift
	speed = 0.0; sprinting = false
	eyeH += (P.eye - 0.3 * sin(PI * t) - eyeH) * minf(1.0, dt * 10)
	if t < 1: return
	mantle = null
	if m.ramp:
		ramp = m.ramp; floor = m.ramp.f; lift = 0.0; air = false; vy = 0.0
		onStep.call("land", "metal")
	else:
		air = true; vy = 0.0; fallTop = pos.y
		onStep.call("climb", surface)

func syncBody(dt: float = 0.0) -> void:
	if body.visible: body.pose(self, dt)
