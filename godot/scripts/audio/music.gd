class_name Music
extends Node
## Port of src/music.js. Adaptive orchestral score composed for the game with ElevenLabs Music
## (tools/elevenlabs/music.json, see assets/audio/CREDITS.md; the browser version keeps the Kevin
## MacLeod tracks). The looping layers stream in parallel and crossfade by game state:
##  - dread:   low string clusters, brass swells, a slow drum heartbeat (exploring in the dark)
##  - tension: ponticello tremolo, a nervous ostinato, a faster pulse (the lion is close or stalking)
##  - stalk:   driving low strings, taiko and timpani (it's loose and on your floor, close enough
##             to hear; takes over from dread)
##  - chase:   full orchestra in 7/8 (it's charging)
## Each file was made to loop seamlessly and matched to the loudness of the track it replaced, so
## LEVEL still balances them. Plus stingers (the lion spots you; "good" after a success) and the
## title, rescue and caught themes (theme()).
## Usage: var music := Music.new(audio); music.start() after audio.init(); music.setTarget({...})
## (JS music.set(); `set` is a native Object method in Godot), music.update() every frame.

const TRACKS := {"dread": "res://assets/audio/music/dread.mp3", "tension": "res://assets/audio/music/tension.mp3", "stalk": "res://assets/audio/music/stalk.mp3", "chase": "res://assets/audio/music/chase.mp3"}
# stalk is mastered ~15 dB hotter than dread/tension (-12.7 vs -27.3 LUFS): 0.3 plays it at ~-23 LUFS,
# well over the ducked dread and ~12 dB under the chase cue (~-11), so the charge is still a step up
# dread and tension are mastered at -27.7 LUFS (peaks -12.7/-10.1 dBFS): played at 2x (+6 dB) they
# are clearly audible while the lion is far away and still peak under -4 dBFS
const LEVEL := {"dread": 2.0, "tension": 2.0, "stalk": 0.3, "chase": 0.75}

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
	_bus()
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

## The Music bus (made on first use, so the title theme at launch plays on it too, B43): music
## bypasses the 3D mix but goes through the master compressor.
static func _bus() -> void:
	if AudioServer.get_bus_index("Music") != -1: return
	AudioServer.add_bus(); var bi := AudioServer.bus_count - 1; AudioServer.set_bus_name(bi, "Music")
	AudioServer.set_bus_send(bi, "Master"); AudioServer.set_bus_volume_db(bi, linear_to_db(0.8))
	Settings.applyVolumes()   # the player's Music volume

## A new run (restart or load): every layer silent at once, not faded out from the last run's
## chase (the gains don't move while the engine is suspended, B29); stingers cut.
func reset() -> void:
	for k in target: target[k] = 0.0
	for nm in layers:
		var L: Dictionary = layers[nm]
		L.g = 0.0; L.v = 0.0
		L.el.volume_db = -80.0
	chaseQuietT = 99.0
	for c in get_children():
		if c is AudioStreamPlayer and c != _theme and not _isLayer(c): c.queue_free()

func _isLayer(el) -> bool:
	for nm in layers:
		if layers[nm].el == el: return true
	return false

## JS set(state)
func setTarget(state: Dictionary) -> void:
	for k in state: target[k] = state[k]

func update() -> void:
	if not started: return
	for nm in layers:
		var L: Dictionary = layers[nm]
		var v: float = 0.0 if themeName != "" else minf(1.0, target.get(nm, 0.0)) * LEVEL[nm]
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
	if not started: return
	var good := kind == "good"
	if good and not stingGood: stingGood = load("res://assets/audio/music/sting_good.mp3")
	var st: AudioStream = stingGood if good else sting
	if not st: return
	var s := AudioStreamPlayer.new(); s.bus = "Music"; s.stream = st; s.volume_db = linear_to_db(0.7 if good else 0.9)
	add_child(s); s.play()
	s.finished.connect(s.queue_free)

# ---------- themes: title screen (loops), rescue and caught (once). While one plays, the in-game
# layers are held silent. They work before start() too (the title plays before the first click).
const THEMES := {"title": "res://assets/audio/music/title.mp3", "win": "res://assets/audio/music/win.mp3", "death": "res://assets/audio/music/death.mp3"}
const THEME_LEVEL := {"title": 0.875, "win": 0.75, "death": 0.95}
var themeName := ""
var _theme: AudioStreamPlayer = null
var stingGood: AudioStream

func theme(nm: String) -> void:
	if nm == themeName and _theme and _theme.playing: return
	stopTheme(0.8)
	if not THEMES.has(nm): return
	var s: AudioStream = load(THEMES[nm]).duplicate()
	s.set("loop", nm == "title")
	var p := AudioStreamPlayer.new()
	_bus(); p.bus = "Music"
	p.stream = s; p.volume_db = linear_to_db(THEME_LEVEL[nm])
	add_child(p); p.play()
	_theme = p; themeName = nm
	for k in layers: layers[k].v = 0.0

func stopTheme(fade := 1.5) -> void:
	themeName = ""
	if _theme == null: return
	var p := _theme; _theme = null
	if not p.is_inside_tree(): p.queue_free(); return
	var tw := p.create_tween()
	tw.tween_property(p, "volume_db", -60.0, fade)
	tw.tween_callback(p.queue_free)
