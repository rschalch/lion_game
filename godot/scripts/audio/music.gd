class_name Music
extends Node
## Port of src/music.js. Adaptive score from real recordings (Kevin MacLeod, incompetech.com,
## CC BY 4.0, see assets/audio/CREDITS.md). Three looping layers stream in parallel and crossfade
## by game state:
##  - dread:   "Lost Frontier", slow, eerie flute-tone violins (exploring in the dark)
##  - tension: "Unseen Horrors", strings, brass and percussion (the lion is close or stalking)
##  - stalk:   "Malicious", driving strings, flutes and percussion (it's loose and on your floor, close enough
##             to hear; takes over from dread)
##  - chase:   "Volatile Reaction", full orchestra in 7/4 (it's charging)
## Plus a stinger (the hit from "Hush") when the lion spots you.
## Usage: var music := Music.new(audio); music.start() after audio.init(); music.setTarget({...})
## (JS music.set(); `set` is a native Object method in Godot), music.update() every frame.

const TRACKS := {"dread": "res://assets/audio/music/dread.mp3", "tension": "res://assets/audio/music/tension.mp3", "stalk": "res://assets/audio/music/stalk.mp3", "chase": "res://assets/audio/music/chase.mp3"}
# stalk is mastered ~15 dB hotter than dread/tension (-12.7 vs -27.3 LUFS): 0.3 plays it at ~-23 LUFS,
# well over the ducked dread and ~12 dB under the chase cue (~-11), so the charge is still a step up
const LEVEL := {"dread": 0.55, "tension": 0.7, "stalk": 0.3, "chase": 0.75}

var a: AudioEngine
var started := false
var target := {"dread": 0.7, "tension": 0.0, "stalk": 0.0, "chase": 0.0}
var layers := {} # name -> {el: AudioStreamPlayer, g: current gain, v: target gain, tc: time constant}
var chaseQuietT := 99.0
var sting: AudioStream
var _tick := 0.0

func _init(audio: AudioEngine = null) -> void:
	a = audio
	name = "Music"

func start() -> void:
	if started or a == null or not a.ctx: return
	started = true
	# music bypasses the 3D mix but goes through the master compressor
	var bi := AudioServer.get_bus_index("Music")
	if bi == -1:
		AudioServer.add_bus(); bi = AudioServer.bus_count - 1; AudioServer.set_bus_name(bi, "Music")
	AudioServer.set_bus_send(bi, "Master"); AudioServer.set_bus_volume_db(bi, linear_to_db(0.8))
	# a child of the engine, so audio.suspend() pauses the music too (same AudioContext in the JS)
	if not is_inside_tree(): a.add_child(self)
	if not a.is_ancestor_of(self): a._linked.append(self)
	for nm in TRACKS:
		var s: AudioStream = load(TRACKS[nm]).duplicate()
		s.set("loop", true)
		var el := AudioStreamPlayer.new(); el.bus = "Music"; el.volume_db = -80.0; add_child(el)
		el.stream = s
		# start each layer at a different point so the loop seams never line up
		el.play(0.0 if nm == "chase" else randf() * s.get_length() * 0.5)
		el.stream_paused = a.suspended
		layers[nm] = {"el": el, "g": 0.0, "v": 0.0, "tc": 2.0}
	sting = load("res://assets/audio/music/sting.mp3")

## JS set(state)
func setTarget(state: Dictionary) -> void:
	for k in state: target[k] = state[k]

func update() -> void:
	if not started: return
	for nm in layers:
		var L: Dictionary = layers[nm]
		var v: float = minf(1.0, target.get(nm, 0.0)) * LEVEL[nm]
		L.v = v
		L.tc = (0.25 if v > 0.3 else 1.6) if nm == "chase" else (1.0 if nm == "tension" else (1.5 if nm == "stalk" and v > L.g else (3.0 if nm == "stalk" else 2.0)))
	# the chase cue restarts from its opening hit if it has been silent for a while
	var ch = layers.get("chase")
	if target.chase > 0.3:
		if chaseQuietT > 20.0 and ch: ch.el.play(0.0)
		chaseQuietT = 0.0
	else: chaseQuietT += 0.1
	# keep the layers playing
	for nm in layers:
		var L: Dictionary = layers[nm]
		if not L.el.playing and not a.suspended: L.el.play()

## gain smoothing (WebAudio setTargetAtTime) and the JS 100 ms update interval
func _process(dt: float) -> void:
	if not started or a.suspended: return
	for nm in layers:
		var L: Dictionary = layers[nm]
		L.g += (L.v - L.g) * (1.0 - exp(-dt / L.tc))
		L.el.volume_db = linear_to_db(maxf(L.g, 1e-5))
	_tick += dt
	if _tick >= 0.1:
		_tick -= 0.1; update()

func stinger(kind := "spotted") -> void:
	if not started or not sting or kind == "good": return
	var s := AudioStreamPlayer.new(); s.bus = "Music"; s.stream = sting; s.volume_db = linear_to_db(0.9)
	add_child(s); s.play()
	s.finished.connect(s.queue_free)
