class_name PowerCut
extends RefCounted
## The cutscene when the power comes back (main.powerOn): the monitor wall in Operations wakes up,
## you step over to it, and on the atrium camera (cctv.gd) you watch the cage's electric lock let
## go, the gate drift open and the lion come out. Then the fear: you back away from the screen,
## heart pounding, and look to the door.
## It only plays if you are standing in Operations with the lion still locked up; otherwise
## powerOn opens the cage at once, as before. Space or Enter skips it.
##
## Everything runs on game time from main.update (so it waits while paused, and tests can step it).

const T_TURN := 0.5     # you turn from the breakers to the monitor wall
const T_WALK := 1.3     # and step over to the console
const T_ZOOM := 2.3     # eyes on the one screen with a picture
const T_LOCK := 4.6     # the lock lamp goes green, the gate drifts off its latch
const T_BURST := 9.0    # it goes through the gate (your line about the lock takes 4 s)
const T_RECOIL := 10.1  # you've seen enough
const T_SAY := 12.6
const T_DOOR := 14.2    # you look to the door of the room
const T_END := 15.6
const SKIP_AFTER := 0.8
const ZOOM_TIME := 1.8
const WALK_SPEED := 3.2
const STAND_LD := C.DEPTH - 2.75   # where you stop: in front of the console, under the screen
const FILL := 0.66                 # how much of the view's height the screen takes at full zoom
const FOV := 60.0

const SAY_POWER := [["you", "Power's back! The console is fully online."]]
const SAY_LOCK := [["you", "No… the cage. That lock is <b>electric</b>."]]
const SAY_BURST := [["you", "No. No, no, no—"]]
const SAY_OUT := [["you", "It's out. I let it <b>out</b>."], ["you", "It's loose in here. With me."]]
const SAY_AFTER := [["sys", "New: floor lights, elevator and the radio are available at the console."]]

var main
var active := false
var t := 0.0
var fear := 0.0        # 0..1: your heart, your breath, the red at the edges (main reads it)
var _zoom := 0.0
var _mode0 := ""
var _breathT := 0.0

func _init(main_) -> void:
	main = main_

## True if the cutscene started. Called by main.powerOn once the power is on.
func start() -> bool:
	var P: Player = main.player
	var L = main.lion
	if active or main.G.phase != "playing" or main.G.pro.stage >= 9: return false
	if L.cage == null or L.cage.get("out", false): return false
	if P.floor != C.OPS.f or not U.inRect(P.pos.x, P.pos.z, C.OPS.rect): return false
	if P.scripted or P.ramp != null or P.mantle or P.air: return false
	active = true; t = 0.0; fear = 0.0; _zoom = 0.0; _breathT = 0.0
	P.frozen = true; P.nvg = false; P.vel = Vector2.ZERO
	_mode0 = main.rig.mode
	if _mode0 != "first": main.rig.setMode("first"); main.hud.mode("first")
	main.hud.prompt(null)
	main.hud.cinema(true)
	main.cctv.live = true
	L.cageMark()
	main.hud.clearSubs()   # nothing you were saying runs on over this
	main.hud.say(SAY_POWER)
	return true

func _cue(was: float, at: float) -> bool: return was < at and t >= at

static func _ease(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)

## Turns your eyes toward a point, `rate` per second.
func _look(at: Vector3, dt: float, rate: float) -> void:
	var P: Player = main.player
	var d: Vector3 = at - P.eye()
	var ty := atan2(-d.x, -d.z)
	var tp := atan2(d.y, Vector2(d.x, d.z).length())
	var k := minf(1.0, dt * rate)
	P.yaw += atan2(sin(ty - P.yaw), cos(ty - P.yaw)) * k
	P.pitch += (tp - P.pitch) * k

## A straight line across the floor with nothing in the way.
func _clear(a: Vector3, b: Vector3) -> bool:
	var cols = main.floorColliders[main.player.floor]
	var n := maxi(1, ceili(a.distance_to(b) / 0.2))
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		if Phys.pointBlocked(p.x, p.z, 0.45, cols, Player.P.radius): return false
	return true

func _walkTo(b: Vector3, speed: float) -> void:
	var P: Player = main.player
	var a := P.pos
	b.y = a.y
	var d := a.distance_to(b)
	if d < 0.3 or P.lift > 0.05 or not _clear(a, b): return
	P.startScript([a, b], d / speed, P.floor, {"tickEvery": 0.55, "onTick": func(): main.onStep("walk", P.surface)})

func update(dt: float) -> void:
	if not active: return
	var was := t
	t += dt
	var P: Player = main.player
	var cctv: Cctv = main.cctv
	if t > SKIP_AFTER and (main.input.consume("Space") or main.input.consume("Enter")):
		finish(true); return

	if _cue(was, T_WALK):
		var s: Dictionary = C.slotPt(C.OPS_SLOT, Cctv.SCREEN_LX, STAND_LD)
		_walkTo(Vector3(s.x, P.pos.y, s.z), WALK_SPEED)
	if _cue(was, T_LOCK):
		main.cageUnlock()
		main.later(0.3, func(): if active: main.hud.say(SAY_LOCK))
	if _cue(was, T_BURST):
		main.endPrologue(true)
		main.music.stinger()
		main.later(0.3, func(): if active: main.hud.clearSubs(); main.hud.say(SAY_BURST))
	if _cue(was, T_RECOIL):
		fear = 1.0
		main.rig.addShake(0.9)
		# a step back from the screen, if there is room behind you
		if P.scripted == null:
			var back: Vector3 = P.pos + cctv.normal * 0.9
			if _clear(P.pos, back): P.startScript([P.pos, back], 0.45, P.floor, {"tickEvery": 0.2, "onTick": func(): main.onStep("walk", P.surface)})
	if _cue(was, T_SAY): main.hud.say(SAY_OUT)

	# eyes: the screen, then the door
	if t >= T_DOOR:
		_look(Vector3(C.OPS.door.x, P.pos.y + 1.5, C.OPS.door.z), dt, 5.0)
	elif t >= T_TURN:
		var shake := Vector3(sin(t * 7.3), sin(t * 9.1), sin(t * 5.7)) * 0.02 * fear
		_look(cctv.centre + shake, dt, 3.5 if t < T_ZOOM else 7.0)
	# and how close you lean in: all the way while it happens, half-way once you've backed off
	var z := _ease((t - T_ZOOM) / ZOOM_TIME)
	if t >= T_DOOR: z = 0.0
	elif t >= T_RECOIL: z = 0.45
	_zoom += (z - _zoom) * minf(1.0, dt * (9.0 if t >= T_RECOIL else 6.0))
	var dist: float = maxf(0.5, (cctv.centre - P.eye()).length())
	var close := clampf(rad_to_deg(2.0 * atan(Cctv.SCREEN_H * 0.5 / dist)) / FILL, 12.0, 45.0)
	main.camera.fov = lerpf(FOV, close, _zoom)

	if t >= T_END: finish(false)

## Each frame, cutscene or not: the fear wears off slowly once it is over, and you breathe hard.
func tick(dt: float) -> void:
	if not active: fear = maxf(0.0, fear - dt / 9.0)
	if fear > 0.3:
		_breathT -= dt
		if _breathT <= 0.0:
			_breathT = lerpf(1.2, 0.55, fear)
			main.audio.breath(0.1 + 0.3 * fear)

## The end, or Space: whatever hasn't happened yet happens now, and you have control again.
func finish(skipped: bool) -> void:
	if not active: return
	main.cageUnlock()
	main.endPrologue(true)
	_restore()
	if skipped:
		main.openGate()
		main.player.scripted = null
		main.hud.clearSubs()
		main.hud.say([SAY_OUT[0]])
		fear = maxf(fear, 0.7)
	main.hud.say(SAY_AFTER)

## A restart or a load: out of the cutscene with nothing more happening.
func abort() -> void:
	fear = 0.0
	if active: _restore()

func _restore() -> void:
	active = false
	main.player.frozen = false
	main.cctv.live = false
	main.hud.cinema(false)
	if _mode0 != "" and _mode0 != main.rig.mode: main.rig.setMode(_mode0); main.hud.mode(_mode0)
	else: main.camera.fov = FOV
	_mode0 = ""
