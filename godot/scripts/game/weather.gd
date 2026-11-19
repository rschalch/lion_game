class_name Weather
extends RefCounted
## A rainy night with a storm passing over. Rain all the time: a wash on the roof far above you
## inside (louder the higher you are, faint in the car park), loud out in it on the roof or the
## street. Every 12 to 35 s lightning, a bolt you can see coming down over the city: two to four flickers through the skylights and the curtain
## walls, and its thunder after it, a sharp crack at once for a close strike, a low roll a
## moment later for a far one. main.gd feeds the flash to the lights (setLightning, the light
## pool's sky sources, the window glass) and the levels to the audio.

const GAP := [12.0, 35.0]          # seconds between strikes: a storm right over the mall
const CLOSE_ODDS := 0.35
var flash := 0.0                   # the lightning right now, 0..1
var lastClose := false
var strikes := 0                   # counts strikes: a new one means a new bolt to draw
var boltAz := 0.0                  # where the last bolt came down: its bearing from the mall
var boltDist := 1000.0             # and how far out (m)
var _t := 0.0
var _next := 0.0
var _pulses: Array = []            # [[t, amp]] flickers still to come
var _thunder: Array = []           # [[t, close, k]] claps still to come
var _rng := RandomNumberGenerator.new()

func _init(seed_ := -1) -> void:
	if seed_ >= 0: _rng.seed = seed_
	else: _rng.randomize()
	_next = _rng.randf_range(8.0, 18.0)   # the first one comes soon after you wake

## A strike now: close (a full white flash, thunder at once) or far (a dimmer one, thunder later).
func strike(close: bool) -> void:
	lastClose = close
	strikes += 1
	boltAz = _rng.randf() * TAU
	boltDist = _rng.randf_range(450.0, 750.0) if close else _rng.randf_range(1100.0, 1600.0)
	var amp := 1.0 if close else _rng.randf_range(0.3, 0.55)
	var t := _t
	for i in _rng.randi_range(2, 4):
		_pulses.append([t, amp * (1.0 if i == 0 else _rng.randf_range(0.45, 1.0))])
		t += _rng.randf_range(0.06, 0.2)
	# the thunder with the flash: a close strike cracks at once, a far one rolls in a moment after
	var delay := _rng.randf_range(0.0, 0.08) if close else _rng.randf_range(0.1, 0.4)
	_thunder.append([_t + delay, close, 1.0 if close else _rng.randf_range(0.6, 1.0)])
	_next = _t + _rng.randf_range(GAP[0], GAP[1])

## onThunder: func(close: bool, k: float)
func update(dt: float, onThunder: Callable) -> void:
	_t += dt
	if _t >= _next: strike(_rng.randf() < CLOSE_ODDS)
	flash = maxf(0.0, flash - dt * 7.0)   # each flicker dies in about a seventh of a second
	for i in range(_pulses.size() - 1, -1, -1):
		if _t >= _pulses[i][0]:
			flash = maxf(flash, _pulses[i][1]); _pulses.remove_at(i)
	for i in range(_thunder.size() - 1, -1, -1):
		var th: Array = _thunder[i]
		if _t >= th[0]:
			_thunder.remove_at(i)
			if onThunder.is_valid(): onThunder.call(th[1], th[2])
