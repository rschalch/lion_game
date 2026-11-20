class_name AudioEngine
extends Node
## Port of src/audio.js. Real recordings for the lion, footsteps and break-ins; the small effects are
## synthesized (rendered once into buffers at init, see AudioSynth).
## Positional sounds: AudioStreamPlayer3D (panning by Godot, relative to our AudioListener3D) with the
## WebAudio "inverse" distance gain computed here every frame. Every sound also feeds the shared
## mall reverb (bus "Reverb") with the distance-dependent wet level the JS computes, so far-away
## sounds are mostly reverb and you hear the lion "somewhere" before you can place it.
## Usage: var audio := AudioEngine.new(); add_child(audio); audio.init()  (init = the JS start-button call)

# Lion recordings by kind (see assets/audio/CREDITS.md for where each comes from).
## The lion's voice has three moods (MOOD_*), each with its own clips, pitch and mix. The clips
## were sorted by measuring them (ffmpeg aspectralstats): the calm ones are low and tonal
## (centroid ~500-1300 Hz), the furious ones bright and raspy (centroid 1900-2300 Hz, noisy).
const MOOD_CALM := 0   # it doesn't see you: rumbles, moans, territorial roaring bouts
const MOOD_HUNT := 1   # it sees you: hostile growls and snarls
const MOOD_RAGE := 2   # about to attack: the harshest snarls and snarling roars, louder and in your face
const LION := {
	"bout": ["roar_seq_a", "roar_seq_b"],
	"grunts": ["grunts", "grunts2"],
	"roar": [["roar3", "roar4", "roar8", "roar9"], ["roar3", "roar4", "roar6", "roar7", "roar8"], ["roar5", "roar1", "roar2", "roar6", "roar7"]],
	"snarl": [["snarl2", "snarl3", "snarl6"], ["snarl2", "snarl3", "snarl5", "snarl6", "snarl7"], ["snarl4", "snarl1", "roar5", "snarl5", "growl1", "moan7"]],
	# ai_growl_*: ElevenLabs sound effects that passed the audition by ear (hunting mood only)
	"growl": [["moan3", "moan4", "moan5", "moan6", "growl5", "growl7", "growl8"], ["growl2", "growl3", "growl4", "growl6", "growl9", "growl10", "snarl6", "ai_growl_hunt"], ["snarl4", "snarl1", "growl1", "snarl5", "snarl7", "moan7"]],
	"growlLong": [["moan1", "moan2", "growl5", "growl7", "growl8"], ["growl3", "growl6", "growl9", "growl10", "snarl6", "snarl7", "ai_growl_long", "ai_growl_hunt"], ["snarl7", "growl1", "snarl6", "moan7"]],
	"huff": ["huff1", "huff2", "huff3"],
}
## per mood: playback rate range (lower = deeper and lazier), gain, and the room (boom = echo;
## a furious lion is dry and right on top of you)
const MOOD_RATE := [[0.86, 0.96], [0.95, 1.04], [1.02, 1.10]]
const MOOD_GAIN := [0.9, 1.0, 1.2]
const MOOD_ROUTE := [{"ref": 6.0, "roll": 0.9, "boom": 0.35}, {"ref": 6.0, "roll": 1.0, "boom": 0.25}, {"ref": 9.0, "roll": 1.0, "boom": 0.12}]
const SFX_NAMES := ["impactGlass_heavy", "impactGlass_medium", "impactMetal_heavy", "impactSoft_heavy", "impactSoft_medium", "impactPunch_medium"]
## footstep sets in assets/audio/steps: tile (walk, run, sneak), store carpet and metal from
## ElevenLabs (post.py steps), the roof's gravel real recordings
const STEP_SETS := ["tile", "tile_run", "tile_sneak", "store", "metal", "gravel"]
const LION_VOICES := 8 # concurrent lion sounds (each has its own filter buses)
const SR := 22050 # synth render rate

signal synth_ready

var ctx := false # true once init() ran (JS: the AudioContext)
var listener := Vector3(0, 1.6, 0)
var hbT := 0.0
var lionOccl := 0.0
var currentTime := 0.0 # JS ctx.currentTime: advances only while not suspended
var samples := {} # lion clip name -> AudioStream
var sfx := {} # name -> Array[AudioStream]
var steps := {} # set -> Array[AudioStream]
var ui := {}    # interface sounds (ElevenLabs, assets/audio/ui): hover, select, back, pickup, ...
var synth := {} # name -> Array[{stream, k, len}] (rendered variants)
var synthReady := false
var ambGain: AudioStreamPlayer = null
var suspended := false
var _pending: Array = [] # fountain handles asked for before the buffers were ready
var _linked: Array = [] # other nodes whose players suspend()/resume() also pause (Music)

var _recent := {}
var _lastStep := -1
var _lastVar := {}
var _voices: Array = []
var _free3d: Array = []
var _free2d: Array = []
var _lionBusFree: Array = []
var _listenerNode: AudioListener3D
var _task := -1
var _synthOut := {}

# ---------- a playing sound
class Voice:
	var dry: Node # AudioStreamPlayer3D (positional) or AudioStreamPlayer
	var wet: AudioStreamPlayer # send to the reverb (null = none)
	var positional := false
	var pos := Vector3.ZERO
	var gain := 1.0 # dry linear gain (before distance)
	var wetGain := 0.0
	var ref := 3.0
	var roll := 1.15
	var maxd := 300.0
	var startT := 0.0
	var endT := 1e9
	var fadeT := -1.0 # linear fade from fadeT to endT
	var env: Array = [] # [a, peak, hold, rel] gain envelope (relative to startT), for loops
	var level := 1.0 # setTargetAtTime-smoothed level (handles)
	var target := 1.0
	var tc := 0.0
	var started := false
	var lionBus := -1
	var minor := false # a small lion sound (sniff, chain): the first to give up its bus
	var loop := false
	var dead := false

## Handle returned by fountain() / helicopter(): stop(), setPos(pos), setVol(v)
class Handle:
	extends RefCounted
	var a: AudioEngine
	var v: Voice
	var stopFade := 0.0
	var pos := Vector3.ZERO
	var stopped := false
	func _init(engine: AudioEngine, voice: Voice, fade: float) -> void:
		a = engine; v = voice; stopFade = fade
	func _attach() -> void:
		if not stopped: v = a._fountainVoice(pos)
	func setPos(p) -> void:
		pos = a._v(p)
		if v: v.pos = pos
	func setVol(vol: float) -> void:
		if v: v.target = vol; v.tc = 0.3
	func stop() -> void:
		stopped = true
		if v == null: return
		if stopFade > 0.0:
			v.target = 0.0; v.tc = stopFade; v.endT = a.currentTime + 3.0
		else: v.endT = a.currentTime

func init() -> void:
	if ctx:
		resume(); return
	ctx = true
	_buses()
	_listenerNode = AudioListener3D.new(); add_child(_listenerNode); _listenerNode.make_current()
	_loadSamples()
	if not synthReady and _task == -1: _ready()

## the synthesized buffers render in the background as soon as the engine enters the tree
## (~1 s of work), so they are usually ready before the start button is pressed
func _ready() -> void:
	if _task == -1 and not synthReady:
		_task = WorkerThreadPool.add_task(_renderAll, false, "audio synth")

# ---------- buses (JS: master gain 0.9 -> out -> compressor; convolver reverb -> 0.55 -> master)
func _bus(name: String, send: String, vol := 1.0) -> int:
	var i := AudioServer.get_bus_index(name)
	if i == -1:
		AudioServer.add_bus(); i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, name)
	AudioServer.set_bus_send(i, send)
	AudioServer.set_bus_volume_db(i, linear_to_db(vol))
	while AudioServer.get_bus_effect_count(i) > 0: AudioServer.remove_bus_effect(i, 0)
	return i

func _buses() -> void:
	var m := AudioServer.get_bus_index("Master")
	var has := false
	for e in AudioServer.get_bus_effect_count(m):
		if AudioServer.get_bus_effect(m, e) is AudioEffectCompressor: has = true
	if not has:
		var comp := AudioEffectCompressor.new()
		comp.threshold = -16.0; comp.ratio = 5.0; comp.attack_us = 4000.0; comp.release_ms = 250.0
		AudioServer.add_bus_effect(m, comp)
	_bus("Fx", "Master", 0.9) # JS this.master
	var r := _bus("Reverb", "Fx", 0.55)
	var rev := AudioEffectReverb.new() # stands in for the 4.5 s convolution tail (decay ^2.4)
	rev.predelay_msec = 20.0; rev.predelay_feedback = 0.0
	rev.room_size = 0.92; rev.damping = 0.3; rev.spread = 1.0; rev.hipass = 0.0
	rev.dry = 0.0; rev.wet = 1.0
	AudioServer.add_bus_effect(r, rev)
	_bus("Sfx", "Fx")
	# straight to Master (at Fx's 0.9), so the Voices and Effects settings are independent; the
	# voices' reverb send still goes through Reverb -> Fx
	_bus("Voice", "Master", 0.9)
	var s := _bus("StepsLP", "Fx") # crouching footsteps: lowpass 2200
	AudioServer.add_bus_effect(s, _lp(2200, 0.7))
	var sw := _bus("StepsLPWet", "Reverb")
	AudioServer.add_bus_effect(sw, _lp(2200, 0.7))
	_lionBusFree.clear()
	for i in LION_VOICES:
		var d := _bus("LionDry%d" % i, "Fx")
		var lo := AudioEffectLowShelfFilter.new(); lo.cutoff_hz = 170; lo.resonance = 0.5; lo.gain = 1.0
		var hi := AudioEffectHighShelfFilter.new(); hi.cutoff_hz = 2600; hi.resonance = 0.5; hi.gain = 1.0
		AudioServer.add_bus_effect(d, lo); AudioServer.add_bus_effect(d, hi); AudioServer.add_bus_effect(d, _lp(12000, 0.7))
		var w := _bus("LionWet%d" % i, "Reverb")
		AudioServer.add_bus_effect(w, _lp(12000, 0.7))
		_lionBusFree.append(i)
	Settings.applyVolumes()   # _bus() just reset Fx and Voice to their designed levels

## WebAudio lowpass Q is in dB; Godot's resonance is the linear Q.
func _lp(f: float, qdb: float) -> AudioEffectLowPassFilter:
	var e := AudioEffectLowPassFilter.new(); e.cutoff_hz = f; e.resonance = pow(10.0, qdb / 20.0)
	return e

# Real lion recordings (CC0 / PD / CC BY, see assets/audio/CREDITS.md), cut into clips.
func _loadSamples() -> void:
	samples = {}
	var names: Array = []
	for k in LION:
		for n in LION[k]:
			for m in (n if n is Array else [n]):
				if not names.has(m): names.append(m)
	names.append("roar_far")
	for n in names:
		var s = load("res://assets/audio/lion/%s.mp3" % n)
		if s: samples[n] = s
	# Break-in sounds: Kenney "Impact Sounds" (CC0)
	sfx = {}
	for n in SFX_NAMES:
		sfx[n] = []
		for i in 5:
			var s = load("res://assets/audio/sfx/%s_%d.mp3" % [n, i])
			if s: sfx[n].append(s)
	_loadWeather()
	steps = {}
	for k in STEP_SETS:
		steps[k] = []
		var i := 0
		while ResourceLoader.exists("res://assets/audio/steps/%s/%d.mp3" % [k, i]):
			steps[k].append(load("res://assets/audio/steps/%s/%d.mp3" % [k, i])); i += 1
	ui = {}
	for k in ["hover", "select", "back", "pickup", "objective", "keypad", "success", "fail", "map"]:
		if ResourceLoader.exists("res://assets/audio/ui/%s.mp3" % k): ui[k] = load("res://assets/audio/ui/%s.mp3" % k)

func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task); _task = -1
	for v in _voices: _release(v)
	_voices.clear()
	_stopAll(self)
func _stopAll(n: Node) -> void:
	for c in n.get_children():
		if c is AudioStreamPlayer or c is AudioStreamPlayer3D: c.stop()
		elif c.get_child_count(): _stopAll(c)

## Drops every sound of the run (a restart or a load): roars, growls, the PA, fountains, a line
## half spoken. suspend() only pauses them, and Start would resume them in the next run (B28).
func stopAll() -> void:
	for v in _voices: _release(v)
	_voices.clear()
	for h in _pending: h.stopped = true
	_pending.clear()
	_speech = null

func suspend() -> void:
	if not ctx: return
	suspended = true
	_pauseAll(self, true)
	for n in _linked:
		if is_instance_valid(n): _pauseAll(n, true)
func resume() -> void:
	if not ctx: return
	suspended = false
	_pauseAll(self, false)
	for n in _linked:
		if is_instance_valid(n): _pauseAll(n, false)
func _pauseAll(n: Node, on: bool) -> void:
	for c in n.get_children():
		if c is AudioStreamPlayer or c is AudioStreamPlayer3D: c.stream_paused = on
		elif c.get_child_count(): _pauseAll(c, on)

# ---------- helpers
## positions arrive as Vector3 or {x, y, z} dictionaries (as in the JS)
func _v(p) -> Vector3:
	if p is Vector3: return p
	return Vector3(p.x, p.y, p.z)

func _lionDist(pos) -> float:
	var p := _v(pos); var L := listener
	return U.hypot(p.x - L.x, (p.y - L.y) * 1.5, p.z - L.z)

func _get3d() -> AudioStreamPlayer3D:
	var p: AudioStreamPlayer3D
	if _free3d.size(): p = _free3d.pop_back()
	else:
		p = AudioStreamPlayer3D.new(); add_child(p)
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED # distance gain computed here
		p.max_distance = 0.0; p.max_db = 24.0; p.attenuation_filter_db = 0.0
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	return p
func _get2d() -> AudioStreamPlayer:
	var p: AudioStreamPlayer
	if _free2d.size(): p = _free2d.pop_back()
	else:
		p = AudioStreamPlayer.new(); add_child(p)
	return p

## WebAudio PannerNode 'inverse' distance model
static func _inv(d: float, ref: float, roll: float, maxd: float) -> float:
	d = clampf(d, ref, maxd)
	return ref / (ref + roll * (d - ref))

## Create a voice. pos = null -> non-positional. bus = dry bus; wetBus = reverb send bus.
func _voice(stream: AudioStream, pos, gain: float, wetGain: float, when := 0.0, pitch := 1.0, bus := "Sfx", wetBus := "Reverb") -> Voice:
	var v := Voice.new()
	v.positional = pos != null
	if v.positional:
		v.pos = _v(pos)
		var p := _get3d(); p.bus = bus; p.stream = stream; p.pitch_scale = pitch; p.global_position = v.pos
		v.dry = p
	else:
		var p := _get2d(); p.bus = bus; p.stream = stream; p.pitch_scale = pitch
		v.dry = p
	if wetGain > 0.0:
		var w := _get2d(); w.bus = wetBus; w.stream = stream; w.pitch_scale = pitch
		v.wet = w
	v.gain = gain; v.wetGain = wetGain
	v.startT = currentTime + when
	var len := stream.get_length() if stream else 0.0
	v.endT = v.startT + len / maxf(0.01, pitch) + 0.05 if len > 0.0 else 1e9
	_mute(v)
	_voices.append(v)
	return v

func _mute(v: Voice) -> void:
	v.dry.volume_db = -80.0
	if v.wet: v.wet.volume_db = -80.0

func _release(v: Voice) -> void:
	v.dead = true
	v.dry.stop(); v.dry.stream = null
	if v.dry is AudioStreamPlayer3D: _free3d.append(v.dry)
	else: _free2d.append(v.dry)
	if v.wet:
		v.wet.stop(); v.wet.stream = null; _free2d.append(v.wet)
	if v.lionBus >= 0: _lionBusFree.append(v.lionBus)

func _envAt(e: Array, t: float) -> float:
	var a: float = e[0]; var peak: float = e[1]; var hold: float = e[2]; var rel: float = e[3]
	if t < 0.0: return 0.0
	if t < a: return lerpf(0.0001, peak, t / a)
	if t < a + hold: return peak
	return peak * pow(0.0001 / peak, clampf((t - a - hold) / rel, 0.0, 1.0))

func _process(dt: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task); _task = -1
		synth = _synthOut; synthReady = true
		synth_ready.emit()
	if not ctx: return
	if synthReady and ambGain == null:
		_ambience()
		for h in _pending: h._attach()
		_pending.clear()
	if suspended: return
	currentTime += dt
	_updateVoices(dt)

func _updateVoices(dt: float) -> void:
	var t := currentTime
	var i := 0
	while i < _voices.size():
		var v: Voice = _voices[i]
		if t >= v.endT or (v.started and not v.loop and not v.dry.playing):
			_release(v); _voices.remove_at(i); continue
		if not v.started:
			if t < v.startT:
				i += 1; continue
			v.started = true
			v.dry.play()
			if v.wet: v.wet.play()
		if v.tc > 0.0: v.level += (v.target - v.level) * (1.0 - exp(-dt / v.tc))
		var k := v.level
		if v.env.size(): k *= _envAt(v.env, t - v.startT)
		if v.fadeT >= 0.0 and t > v.fadeT: k *= clampf((v.endT - 0.05 - t) / maxf(0.01, v.endT - 0.05 - v.fadeT), 0.0, 1.0)
		var g := v.gain * k
		if v.positional:
			(v.dry as AudioStreamPlayer3D).global_position = v.pos
			g *= _inv(v.pos.distance_to(listener), v.ref, v.roll, v.maxd)
		v.dry.volume_db = linear_to_db(maxf(g, 1e-5))
		if v.wet: v.wet.volume_db = linear_to_db(maxf(v.wetGain * k, 1e-5))
		i += 1

## pos = null -> non-positional (the player's own sounds). Dry level `gain`, reverb send `wet`
## (JS _route: the send is scaled by distance at the moment the sound starts).
func _route(stream: AudioStream, pos, gain: float, wet := 0.4, when := 0.0, pitch := 1.0, bus := "Sfx", wetBus := "Reverb") -> Voice:
	var w := wet
	if pos != null:
		var p := _v(pos); var L := listener
		var d := U.hypot(p.x - L.x, (p.y - L.y) * 1.5, p.z - L.z)
		w = wet * (0.35 + 0.65 * minf(1.0, d / 30.0)) * (3.0 / (3.0 + d * 0.1))
	var v := _voice(stream, pos, gain, gain * w, when, pitch, bus, wetBus)
	v.ref = 3.0; v.roll = 1.15; v.maxd = 300.0
	return v

## play a rendered synth buffer (random variant, never the same one twice in a row)
func _syn(name: String, pos, vol: float, wet: float, when := 0.0) -> Voice:
	if not synthReady or not synth.has(name): return null
	var list: Array = synth[name]
	var i := randi() % list.size()
	if list.size() > 1 and i == _lastVar.get(name, -1): i = (i + 1) % list.size()
	_lastVar[name] = i
	var b: Dictionary = list[i]
	return _route(b.stream, pos, vol * b.k, wet, when)

func setListener(pos: Vector3, fwd: Vector3) -> void:
	if not ctx: return
	listener = pos
	var f := fwd.normalized() if fwd.length() > 1e-5 else Vector3.FORWARD
	var up := Vector3.UP if absf(f.dot(Vector3.UP)) < 0.999 else Vector3.BACK
	_listenerNode.global_transform = Transform3D(Basis.looking_at(f, up), pos)

# ---------- lion
# Play a recorded clip at a 3D position. Slight pitch variation so repeats don't sound identical.
func _clip(names: Array, pos, power: float, opts := {}) -> float:
	var name = _pick(names)
	if name == null: return 0.0
	var buf: AudioStream = samples[name]
	var rate: Array = opts.get("rate", [0.92, 1.05])
	var pr: float = rate[0] + randf() * (rate[1] - rate[0])
	var maxDur: float = opts.get("maxDur", 0.0)
	var dur := minf(buf.get_length() / pr, maxDur if maxDur > 0.0 else 1e9)
	var v := _lionRoute(buf, pos, power, opts.get("route", {}), opts.get("when", 0.0) + 0.02, pr)
	if v and maxDur > 0.0:
		v.endT = v.startT + dur + 0.05; v.fadeT = v.startT + dur - 0.3
	return dur

# A clip from the pool, avoiding the ones played most recently from it (so it never sounds
# like the same recording twice in a row).
func _pick(names: Array):
	var list: Array = names.filter(func(n): return samples.has(n))
	if list.is_empty(): return null
	var key := ",".join(names)
	if not _recent.has(key): _recent[key] = []
	var recent: Array = _recent[key]
	var fresh: Array = list.filter(func(n): return not recent.has(n))
	var pool: Array = fresh if fresh.size() else list
	var n = pool[randi() % pool.size()]
	recent.append(n)
	while recent.size() > mini(3, list.size() - 1): recent.pop_front()
	return n

# Lion sounds carry far: gentler distance rolloff and a low-pass when they come through floors
# (lionOccl 0..1 is set by the lion every frame). Distance shapes everything else:
#  - close (inside ~14 m): louder than the rolloff alone, chest-deep lows and the rasp on top,
#    and almost no reverb: a lion next to you sounds next to you, not down a hall;
#  - far: the air takes the highs, and more and more of what you hear is the mall's echo.
func _lionRoute(stream: AudioStream, pos, power: float, route := {}, when := 0.0, pitch := 1.0, minor := false) -> Voice:
	if _lionBusFree.is_empty():
		# all 8 buses busy: a small sound (sniff, chain rattle) just doesn't play; anything else
		# takes the oldest small sound's bus, and only failing that the oldest voice (cutting a
		# roar off mid-clip was the usual result when chain rattles could steal too)
		if minor: return null
		var victim: Voice = null
		for v in _voices:
			if v.lionBus >= 0 and v.minor: victim = v; break
		if victim == null:
			for v in _voices:
				if v.lionBus >= 0: victim = v; break
		if victim: _release(victim); _voices.erase(victim)
	if _lionBusFree.is_empty(): return null
	var ref: float = route.get("ref", 10.0); var roll: float = route.get("roll", 0.7); var boom: float = route.get("boom", 0.35)
	var occ := lionOccl; var d := _lionDist(pos)
	var near := clampf(1.0 - d / 14.0, 0.0, 1.0) * (1.0 - occ)
	var air := minf(12000.0, 2800.0 + 9200.0 * maxf(0.0, 1.0 - d / 70.0))
	var cut := air * (1.0 - occ) + 700.0 * occ
	var boost := 1.0 + 1.1 * clampf((ref - d) / ref, 0.0, 1.0) * (1.0 - occ)
	var t := clampf((d - 5.0) / 40.0, 0.0, 1.0); var far := t * t * (3.0 - 2.0 * t)
	var wet := maxf(0.03 + 0.97 * far, 0.85 * occ)
	var bi: int = _lionBusFree.pop_front()
	var db := AudioServer.get_bus_index("LionDry%d" % bi)
	(AudioServer.get_bus_effect(db, 0) as AudioEffectFilter).gain = pow(10.0, 6.0 * near / 40.0)
	(AudioServer.get_bus_effect(db, 1) as AudioEffectFilter).gain = pow(10.0, 3.5 * near / 40.0)
	(AudioServer.get_bus_effect(db, 2) as AudioEffectFilter).cutoff_hz = cut
	var wb := AudioServer.get_bus_index("LionWet%d" % bi)
	(AudioServer.get_bus_effect(wb, 0) as AudioEffectFilter).cutoff_hz = cut
	var v := _voice(stream, pos, power * boost, power * boom * power * wet, when, pitch, "LionDry%d" % bi, "LionWet%d" % bi)
	v.lionBus = bi; v.ref = ref; v.roll = roll; v.maxd = 400.0; v.minor = minor
	return v

# Full roar: one huge call, then the trailing series of grunts lions are known for.
# (The JS has a synthesized fallback for when the recordings fail to load; here they are always
# loaded, and lion voices are never synthesized.)
func roar(pos, power := 1.0, grunts := true, mood := MOOD_CALM) -> void:
	if not ctx: return
	mood = clampi(mood, 0, 2)
	if grunts and mood == MOOD_CALM: # the territorial bout is a call into the dark, not at you
		# far off, sometimes a whole roaring bout recorded in the wild at a distance (its grunts included)
		if _lionDist(pos) > 45.0 and randf() < 0.45 and _clip(["roar_far"], pos, power * 1.1, {"maxDur": 26.0 + randf() * 16.0, "route": {"boom": 0.55}}) > 0.0: return
		var d := _clip(LION.bout, pos, power, {"route": {"boom": 0.6}})
		if d > 0.0:
			_clip(LION.grunts, pos, power * 0.8, {"when": d + 0.4, "maxDur": 9.0 + randf() * 10.0, "route": {"boom": 0.5}})
			return
	_clip(LION.roar[mood], pos, power * MOOD_GAIN[mood], {"rate": MOOD_RATE[mood], "route": {"boom": [0.55, 0.4, 0.2][mood], "ref": [10.0, 10.0, 14.0][mood]}})

# Close-range aggressive snarl: higher, raspier, lots of air.
func snarl(pos, power := 0.8, mood := MOOD_HUNT) -> void:
	if not ctx: return
	mood = clampi(mood, 0, 2)
	_clip(LION.snarl[mood], pos, power * MOOD_GAIN[mood], {"rate": MOOD_RATE[mood], "route": MOOD_ROUTE[mood]})

func growl(pos, power := 0.6, dur := 1.8, mood := MOOD_CALM) -> void:
	if not ctx: return
	mood = clampi(mood, 0, 2)
	var pool: Array = LION.growlLong[mood] if dur > 2.5 else LION.growl[mood]
	_clip(pool, pos, power * MOOD_GAIN[mood], {"maxDur": dur + 1.5, "rate": MOOD_RATE[mood], "route": MOOD_ROUTE[mood]})

# charging: hard rasping huffs
func huff(pos, power := 0.8) -> void:
	if not ctx: return
	_clip(LION.huff, pos, power, {"route": {"ref": 6.0, "roll": 1.0, "boom": 0.2}, "rate": [0.95, 1.08]})

func _synLion(name: String, pos, vol: float, route: Dictionary) -> void:
	if not synthReady: return
	var list: Array = synth[name]
	var b: Dictionary = list[randi() % list.size()]
	var v := _lionRoute(b.stream, pos, vol, route, 0.02, 1.0, true)
	if v: v.gain *= b.k

func sniff(pos, vol := 0.4) -> void: # quick nasal inhales
	if not ctx: return
	_synLion("sniff", pos, vol, {"ref": 4.0, "roll": 1.3, "boom": 0.1})

func chain(pos, vol := 0.3) -> void: # the broken chain still hanging from its collar
	if not ctx: return
	_synLion("chain", pos, vol, {"ref": 4.0, "roll": 1.2, "boom": 0.15})

func pant(pos, vol := 0.35) -> void:
	if not ctx: return
	_syn("pant", pos, vol, 0.4, 0.02)

func thump(pos, vol := 0.4) -> void:
	if not ctx: return
	_syn("thump", pos, vol, 0.35, 0.01)

func scratch(pos, vol := 0.4) -> void: # claws on a metal shutter
	if not ctx: return
	_syn("scratch", pos, vol, 0.8, 0.02)

func crash(pos, vol := 0.5) -> void: # something knocked over
	if not ctx: return
	var t := currentTime + 0.02
	for i in 4: clank(pos, vol * (1.0 - i * 0.2), t + i * (0.08 + randf() * 0.1))
	_syn("crash", pos, vol, 0.8, 0.02)

## when: absolute time on currentTime's clock (JS ctx.currentTime), or < 0 for now
func clank(pos, vol := 0.4, when := -1.0) -> void:
	if not ctx: return
	var t := when if when >= 0.0 else currentTime + 0.01
	_syn("clank", pos, vol, 0.8, maxf(0.0, t - currentTime))

func canThrow(pos) -> void:
	if not ctx: return
	var t := currentTime
	clank(pos, 0.6, t + 0.01); clank(pos, 0.35, t + 0.24); clank(pos, 0.18, t + 0.41)

func _sfx(name: String, pos, vol: float, when := 0.0, rate := 1.0) -> void:
	var list: Array = sfx.get(name, [])
	if list.is_empty(): return
	_route(list[randi() % list.size()], pos, vol, 0.8, 0.01 + when, rate * (0.92 + randf() * 0.16))

# your weight hitting the floor or a counter top (jump landings, climbing)
func thud(pos, k := 0.6) -> void:
	if not ctx: return
	_sfx("impactSoft_heavy", pos, 0.7 * k, 0.0, 0.6)
# a pack of raw meat slapping onto the floor
func meatLand(pos) -> void:
	if not ctx: return
	_sfx("impactSoft_heavy", pos, 0.9, 0.0, 0.75)
	_sfx("impactSoft_medium", pos, 0.35, 0.16, 0.8)
# the lion tearing at its food: wet thuds and rips, with a low growl now and then
func feeding(pos, k := 1.0) -> void:
	if not ctx: return
	var n := 2 + randi() % 3
	for i in n:
		var name := "impactPunch_medium" if randf() < 0.5 else ("impactSoft_heavy" if randf() < 0.5 else "impactSoft_medium")
		_sfx(name, pos, (0.55 + randf() * 0.3) * k, i * (0.18 + randf() * 0.25), 0.55 + randf() * 0.25)
# smashing a glass door: a heavy impact, the pane bursting, then shards raining down
## A pane of glass smashing: a shop window (ElevenLabs, assets/audio/weather/glass_N), or the small
## front of a vending machine (glass_small). The Kenney layers stay as the fallback.
func glassBreak(pos, small := false) -> void:
	if not ctx: return
	var pool: Array = weather.get("glass", [])
	if small and weather.has("glassSmall"):
		_route(weather["glassSmall"], pos, 1.0, 0.6, 0.0, 0.95 + randf() * 0.1); return
	if not small and not pool.is_empty():
		var i := randi() % pool.size()
		if pool.size() > 1 and _lastVar.get("glass", -1) == i: i = (i + 1) % pool.size()
		_lastVar["glass"] = i
		_route(pool[i], pos, 1.0, 0.6, 0.0, 0.96 + randf() * 0.08); return
	_sfx("impactGlass_heavy", pos, 1.0, 0.0, 0.85)
	_sfx("impactGlass_heavy", pos, 0.9, 0.04, 1.0)
	for i in 9: _sfx("impactGlass_medium" if i < 4 else "impactGlass_heavy", pos, 0.55 - i * 0.04, 0.12 + i * (0.06 + randf() * 0.08), 1.1 + randf() * 0.4)
# forcing a shutter: one strained metal hit (call repeatedly while prying)
func shutterStrain(pos, k := 0.6) -> void:
	if not ctx: return
	_sfx("impactMetal_heavy", pos, k, 0.0, 0.7 + randf() * 0.2)
func shutterOpen(pos) -> void:
	if not ctx: return
	_sfx("impactMetal_heavy", pos, 1.0, 0.0, 0.6)
	for i in range(1, 5): _sfx("impactMetal_heavy", pos, 0.5 - i * 0.07, i * 0.14, 0.8 + i * 0.08)
	creak(pos)

# running fountain (synthesized water: layered filtered noise). Returns a handle with stop().
func fountain(pos) -> Handle:
	if not ctx: return null
	if not synthReady: # starts once the buffers are rendered
		var h := Handle.new(self, null, 0.6); h.pos = _v(pos); _pending.append(h)
		return h
	var h := Handle.new(self, _fountainVoice(pos), 0.6); h.pos = _v(pos)
	return h
func _fountainVoice(pos) -> Voice:
	var b: Dictionary = synth["fountain"][0]
	var v := _voice(b.stream, pos, b.k, 0.0)
	v.loop = true; v.endT = 1e9   # _voice timed it to one pass of the buffer; it runs until stop()
	v.ref = 4.0; v.roll = 1.3; v.maxd = 10000.0
	v.level = 0.0; v.target = 0.22; v.tc = 1.5
	return v

# ---------- the storm: rain all night, thunder now and then (ElevenLabs sound effects, picked by
# ear: tools/elevenlabs/sfx_audition.json, prepared by post.py weather). Missing files: silence.
const WEATHER_DIR := "res://assets/audio/weather/"
const RAIN_GAIN := {"in": 0.75, "out": 1.0}
var weather := {}                 # in / out: looping rain; far / close: Arrays of thunder clips
var _rain := {}                   # in / out -> AudioStreamPlayer
var _rainLevel := {"in": 0.0, "out": 0.0}
func _loadWeather() -> void:
	weather = {"far": [], "close": []}
	for k in ["in", "out"]:
		var p := WEATHER_DIR + "rain_%s.mp3" % k
		if ResourceLoader.exists(p):
			var s: AudioStreamMP3 = load(p)
			s.loop = true; weather[k] = s
	for k in ["far", "close"]:
		for i in 4:
			var p := WEATHER_DIR + "thunder_%s_%d.mp3" % [k, i]
			if ResourceLoader.exists(p): weather[k].append(load(p))
	weather["glass"] = []
	for i in 3:
		var p := WEATHER_DIR + "glass_%d.mp3" % i
		if ResourceLoader.exists(p): weather["glass"].append(load(p))
	if ResourceLoader.exists(WEATHER_DIR + "glass_small.mp3"): weather["glassSmall"] = load(WEATHER_DIR + "glass_small.mp3")

## Every frame: how much of the rain you hear from inside the building (inK, a wash on the roof far
## above) and out in it (outK, on the roof or outdoors). Both loops run all the time; only their
## levels move, so the crossfade at a door is seamless.
func rain(inK: float, outK: float, dt: float) -> void:
	if not ctx: return
	for k in ["in", "out"]:
		if not weather.has(k): continue
		if not _rain.has(k):
			var pl := AudioStreamPlayer.new(); pl.stream = weather[k]; pl.bus = "Fx"; pl.volume_db = -80.0
			add_child(pl); pl.play(randf() * 10.0); _rain[k] = pl
		var want: float = (inK if k == "in" else outK) * RAIN_GAIN[k]
		_rainLevel[k] += (want - _rainLevel[k]) * minf(1.0, dt * 1.5)
		(_rain[k] as AudioStreamPlayer).volume_db = linear_to_db(maxf(_rainLevel[k], 0.0001))

## A thunderclap: close (a crack and a boom) or far (a long low roll). Indoors it's duller.
func thunder(close: bool, indoors: bool, k := 1.0) -> void:
	# suspended (the title screen after a restart): the clock is stopped, so the voice would wait and
	# start with every other one queued there the moment the game resumes (B47)
	if not ctx or suspended: return
	var pool: Array = weather.get("close" if close else "far", [])
	if pool.is_empty(): return
	var key := "thunder_close" if close else "thunder_far"
	var i := randi() % pool.size()
	if pool.size() > 1 and _lastVar.get(key, -1) == i: i = (i + 1) % pool.size()
	_lastVar[key] = i
	_route(pool[i], null, k * (0.85 if indoors else 1.0), 0.35 if indoors else 0.1, 0.0, 0.95 + randf() * 0.1)

# ---------- player
func footstep(kind: String, surface: String) -> void:
	if not ctx: return
	var sset: String = {"tile": "tile", "store": "store", "metal": "metal", "roof": "gravel"}.get(surface, "tile")
	var bufs: Array = steps.get(sset, [])
	# on the mall's tiles, running and sneaking have footfalls of their own
	if sset == "tile" and kind != "walk" and not steps.get("tile_" + ("run" if kind == "sprint" else "sneak"), []).is_empty():
		bufs = steps["tile_" + ("run" if kind == "sprint" else "sneak")]
	if bufs.is_empty(): return
	var i := randi() % bufs.size()
	if bufs.size() > 1 and i == _lastStep: i = (i + 1) % bufs.size()
	_lastStep = i
	var rate := (1.04 if kind == "sprint" else (0.94 if kind == "crouch" else 1.0)) * (0.96 + randf() * 0.08)
	var vol: float = {"crouch": 0.16, "walk": 0.42, "sprint": 0.85}.get(kind, 0.42)
	var g := vol * (0.8 if sset == "store" else (0.9 if sset == "gravel" else 1.0)) * (0.85 + randf() * 0.3)
	var soft := kind == "crouch" # lowpass 2200 (the 14 kHz lowpass otherwise is inaudible)
	_route(bufs[i], null, g, 0.1 if sset == "store" else (0.05 if sset == "gravel" else 0.3), 0.005, rate,
		"StepsLP" if soft else "Sfx", "StepsLPWet" if soft else "Reverb")

func ladderRung() -> void:
	clank(null, 0.14); footstep("walk", "metal")

func breath(vol := 0.2) -> void:
	if not ctx: return
	_syn("breath", null, vol, 0.05, 0.01)

func heartbeat(dt: float, danger: float) -> void:
	if not ctx or danger < 0.12:
		hbT = 0.0; return
	hbT -= dt
	if hbT > 0.0: return
	var bpm := 62.0 + 95.0 * danger
	hbT = 60.0 / bpm
	_syn("heartbeat", null, danger, 0.0, 0.01)

func blip(up := true) -> void:
	if not ctx: return
	_syn("blipUp" if up else "blipDown", null, 1.0, 0.0, 0.01)

func ding(pos) -> void:
	if not ctx: return
	_syn("ding", pos, 1.0, 0.9, 0.01)

## PA announcement chime + garbled voice: only the fallback when there is no recorded
## announcement (paAnnounce), so its 5 s buffer is rendered the first time it is needed, not at
## every launch with the rest.
func chime(pos) -> void:
	if not ctx: return
	if synthReady and not synth.has("chime"): synth["chime"] = _vars(1, _rChime)
	_syn("chime", pos, 1.0, 1.0, 0.02)

# ---------- spoken lines (ElevenLabs, generated once by tools/elevenlabs, see CREDITS.md)
## The clips are found by the subtitle text: assets/audio/voice/lines.json maps the normalized
## subtitle (voiceKey) to a clip, so hud.say() calls need no ids.
const VOICE_DIR := "res://assets/audio/voice/"
const VOICE_GAIN := {"you": 1.0, "radio": 0.9}
var voiceIndex := {} # {lines: {key: clip}, patterns: [{re, clip}], pa: [clip]}
var _voicePats: Array = [] # [[RegEx, clip]]
var _speech: Voice = null
var _lastPa := -1

static func voiceKey(text: String) -> String:
	var tags := RegEx.create_from_string("<[^>]*>")
	var other := RegEx.create_from_string("[^a-z0-9]+")
	return other.sub(tags.sub(text, "", true).to_lower(), " ", true).strip_edges()

func _loadVoiceIndex() -> void:
	if voiceIndex.size(): return
	var f := FileAccess.open(VOICE_DIR + "lines.json", FileAccess.READ)
	if f == null: return
	var d = JSON.parse_string(f.get_as_text())
	if not d is Dictionary: return
	voiceIndex = d
	_voicePats = []
	for p in d.get("patterns", []): _voicePats.append([RegEx.create_from_string(p.re), p.clip])

## the clip path for a subtitle, or "" when the line isn't voiced
func voiceClip(text: String) -> String:
	_loadVoiceIndex()
	var k := voiceKey(text)
	var clip: String = voiceIndex.get("lines", {}).get(k, "")
	if clip == "":
		for p in _voicePats:
			if (p[0] as RegEx).search(k): clip = p[1]; break
	return (VOICE_DIR + clip + ".mp3") if clip != "" else ""

## Speak a subtitle line (who = "you" or "radio"); cuts off the previous line. Returns the clip
## length in seconds, or 0 when there is no clip (the subtitle then keeps its own timing).
func speak(who: String, text: String) -> float:
	stopSpeech()
	if not ctx or not VOICE_GAIN.has(who): return 0.0
	var path := voiceClip(text)
	if path == "" or not ResourceLoader.exists(path): return 0.0
	var s: AudioStream = load(path)
	if s == null: return 0.0
	# in your head (dry, non-positional); the radio gets a touch of the room around you
	_speech = _route(s, null, VOICE_GAIN[who], 0.12 if who == "radio" else 0.0, 0.0, 1.0, "Voice")
	return s.get_length()

## Your yell (main.gd yell): a clip from assets/audio/voice/yell/ (made by tools/elevenlabs/post.py
## yell). In your head like your lines and on the same bus, but on a voice of its own, so it neither
## cuts off nor is cut off by a line you're saying.
func yell(name: String) -> float:
	if not ctx: return 0.0
	var path := VOICE_DIR + "yell/%s.mp3" % name
	if not ResourceLoader.exists(path): return 0.0
	var s: AudioStream = load(path)
	_route(s, null, VOICE_GAIN.you, 0.0, 0.0, 1.0, "Voice")
	return s.get_length()

## Your voice in a bad fall (main.gd _fallVoice): a clip from assets/audio/voice/fall/ (made by
## tools/elevenlabs/post.py fall): fear_* as you drop, pain_* on a hurt landing, crawl_* groans.
## In your head like your yell. Returns the playing voice (to cut a scream short on impact) or null.
func fallVoice(name: String, gain := 1.0) -> Voice:
	if not ctx: return null
	var path := VOICE_DIR + "fall/%s.mp3" % name
	if not ResourceLoader.exists(path): return null
	return _route(load(path), null, VOICE_GAIN.you * gain, 0.0, 0.0, 1.0, "Voice")

## Cut a voice short (a scream as you hit the floor).
func cut(v: Voice, fade := 0.06) -> void:
	if v and not v.dead: v.fadeT = currentTime; v.endT = currentTime + fade

func stopSpeech() -> void:
	if _speech and not _speech.dead:
		_speech.fadeT = currentTime; _speech.endT = currentTime + 0.12
	_speech = null

## PA console: the chime, then a recorded announcement from the ceiling speakers of that floor
## (positional, with a big hall send). Returns the announcement length.
func paAnnounce(pos) -> float:
	if not ctx: return 0.0
	_loadVoiceIndex()
	var list: Array = voiceIndex.get("pa", [])
	var s = null
	if not list.is_empty():
		var i := randi() % list.size()
		if list.size() > 1 and i == _lastPa: i = (i + 1) % list.size()
		_lastPa = i
		s = load(VOICE_DIR + list[i] + ".mp3")
	if s == null: chime(pos); return 0.0   # no recording: the old synthesized voice stands in
	_syn("chimeBells", pos, 1.0, 1.0, 0.02)
	var v := _route(s, pos, 1.6, 1.0, 1.4, 1.0, "Voice")
	v.ref = 8.0; v.roll = 0.8 # ceiling speakers all along the floor: carries far
	return 1.4 + s.get_length()

func hum(pos, dur := 3.0) -> void: # elevator motor
	if not ctx or not synthReady: return
	var b: Dictionary = synth["hum"][0]
	var v := _route(b.stream, pos, b.k, 0.3, 0.01)
	v.loop = true; v.env = [0.4, 0.22, dur - 0.8, 0.4]; v.endT = v.startT + dur + 0.05

func powerUp() -> void:
	if not ctx: return
	var t := currentTime + 0.01
	_syn("powerUp", null, 1.0, 0.6, 0.01)
	for i in 6: clank(null, 0.25, t + 0.3 + i * 0.35)

func flare(pos) -> void:
	if not ctx: return
	_syn("flare", pos, 1.0, 0.5, 0.01)
	_syn("flareHiss", pos, 1.0, 0.2, 0.21)

# Helicopter: returns a handle whose volume/position can be updated.
func helicopter() -> Handle:
	if not ctx or not synthReady: return null
	var b: Dictionary = synth["helicopter"][0]
	var v := _voice(b.stream, listener, b.k, 0.0)
	v.loop = true; v.endT = 1e9   # runs until stop(), not one 2 s pass
	v.ref = 15.0; v.roll = 1.0; v.maxd = 10000.0
	v.level = 0.0; v.target = 0.0; v.tc = 0.3
	return Handle.new(self, v, 0.0)

# ---------- ambience: room tone, HVAC hum, distant creaks and drips
func _ambience() -> void:
	if ambGain: return
	var b: Dictionary = synth["ambience"][0]
	ambGain = AudioStreamPlayer.new(); add_child(ambGain)
	ambGain.bus = "Fx"; ambGain.stream = b.stream; ambGain.volume_db = linear_to_db(b.k)
	ambGain.stream_paused = suspended
	ambGain.play()

func creak(pos) -> void:
	if not ctx: return
	_syn("creak", pos, 1.0, 0.9, 0.02)

func drip(pos) -> void:
	if not ctx: return
	_syn("drip", pos, 1.0, 0.9, 0.02)

# ================================================================== offline renders
# Each recipe is the JS WebAudio graph for that sound, rendered at full level (the per-call
# volume becomes the player gain). Random parameters get several variants.
const S = preload("res://scripts/audio/synth.gd")

func _renderAll() -> void:
	var o := {}
	var spec := [["creak", 6, _rCreak], ["drip", 1, _rDrip], ["clank", 8, _rClank], ["thump", 3, _rThump],
		["scratch", 5, _rScratch], ["crash", 3, _rCrash], ["sniff", 6, _rSniff], ["chain", 6, _rChain],
		["pant", 3, _rPant], ["breath", 3, _rBreath], ["heartbeat", 1, _rHeart],
		["blipUp", 1, _rBlip.bind(true)], ["blipDown", 1, _rBlip.bind(false)], ["ding", 1, _rDing],
		["chimeBells", 1, _rChimeBells], ["hum", 1, _rHum], ["powerUp", 1, _rPowerUp], ["flare", 1, _rFlare],
		["flareHiss", 1, _rFlareHiss], ["fountain", 1, _rFountain], ["helicopter", 1, _rHeli], ["ambience", 1, _rAmbience]]
	for e in spec: o[e[0]] = _vars(e[1], e[2])
	_synthOut = o

func _vars(n: int, f: Callable) -> Array:
	var a := []
	for i in n: a.append(f.call())
	return a

func _rCreak() -> Dictionary:
	var dur := 0.6 + randf() * 0.8; var n := int((dur + 0.05) * SR)
	var f0 := 120.0 + randf() * 120.0; var lf := 5.0 + randf() * 6.0
	var fr := PackedFloat32Array(); fr.resize(n)
	for i in n: fr[i] = f0 + 25.0 * sin(TAU * lf * i / SR)
	var x := S.biquad(S.osc("sawtooth", fr, SR), "bandpass", 900.0 + randf() * 600.0, 9.0, SR)
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.1, 0.22, dur - 0.3, 0.2)), SR)

func _rDrip() -> Dictionary:
	var n := int(0.2 * SR)
	var x := S.osc("sine", S.curve(n, SR, 1700.0, [["exp", 0.07, 650.0]]), SR)
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.002, 0.18, 0.0, 0.12)), SR)

func _rClank() -> Dictionary:
	var n := int(0.7 * SR); var out := S.silence(n)
	for f in [523.0, 1380.0, 2210.0, 3310.0]:
		var o := S.osc("sine", S.const_curve(n, f * (0.9 + randf() * 0.2)), SR)
		S.mix(out, S.mul(o, S.env(n, SR, 0.0, 0.002, 0.25, 0.0, 0.25 + randf() * 0.3)))
	return S.to_wav(out, SR)

func _rThump() -> Dictionary:
	var n := int(0.25 * SR)
	var o := S.osc("sine", S.curve(n, SR, 80.0, [["set", 0.0, 85.0], ["exp", 0.14, 35.0]]), SR)
	var nz := S.mul(S.biquad(S.noise(n), "lowpass", 260.0, 1.0, SR), S.env(n, SR, 0.0, 0.003, 0.5, 0.01, 0.06))
	S.mix(o, nz)
	return S.to_wav(S.mul(o, S.env(n, SR, 0.0, 0.005, 1.0, 0.02, 0.13)), SR)

func _rScratch() -> Dictionary:
	var dur := 0.9 + randf() * 0.6; var n := int(dur * SR)
	var x := S.biquad(S.noise(n), "bandpass", 3200.0, 4.0, SR, S.curve(n, SR, 3200.0, [["set", 0.0, 3200.0], ["lin", dur, 1800.0]]))
	var saw := S.osc("sawtooth", S.const_curve(n, 22.0), SR)
	for i in n: x[i] *= 0.4 + 0.6 * saw[i]
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.05, 1.0, dur - 0.3, 0.25)), SR)

func _rCrash() -> Dictionary: # the noise burst (the clanks are separate sounds)
	var n := int(0.6 * SR)
	var x := S.biquad(S.noise(n), "lowpass", 1200.0, 1.0, SR)
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.005, 0.8, 0.05, 0.4)), SR)

func _rSniff() -> Dictionary:
	var k := 3 + randi() % 3; var n := int(((k - 1) * 0.16 + 0.2) * SR); var out := S.silence(n)
	for i in k:
		var m := int(0.2 * SR)
		var b := S.biquad(S.noise(m), "bandpass", 2600.0 + randf() * 600.0, 2.5, SR)
		S.mix(out, S.mul(b, S.env(m, SR, 0.0, 0.03, 1.0, 0.03, 0.07)), int(i * 0.16 * SR))
	return S.to_wav(out, SR)

func _rChain() -> Dictionary:
	var n := int(0.65 * SR); var out := S.silence(n)
	for i in 3:
		var tt := i * (0.05 + randf() * 0.06); var m := int(0.3 * SR)
		for f in [2900.0, 4100.0, 5600.0, 7300.0]:
			var o := S.osc("sine", S.const_curve(m, f * (0.95 + randf() * 0.1)), SR)
			S.mix(out, S.mul(o, S.env(m, SR, 0.0, 0.001, 0.2, 0.0, 0.08 + randf() * 0.1)), int(tt * SR), 1.0 - i * 0.25)
	return S.to_wav(out, SR)

func _rPant() -> Dictionary:
	var n := int(0.85 * SR); var out := S.silence(n)
	for p in [[0.0, 520.0], [0.42, 760.0]]:
		var m := int(0.4 * SR)
		var b := S.biquad(S.noise(m), "bandpass", p[1], 1.3, SR)
		S.mix(out, S.mul(b, S.env(m, SR, 0.0, 0.06, 1.0, 0.08, 0.2)), int(p[0] * SR))
	return S.to_wav(out, SR)

func _rBreath() -> Dictionary:
	var n := int(0.7 * SR)
	var b := S.biquad(S.noise(n), "bandpass", 900.0, 0.8, SR)
	return S.to_wav(S.mul(b, S.env(n, SR, 0.0, 0.12, 1.0, 0.12, 0.3)), SR)

func _rHeart() -> Dictionary:
	var sr := 11025; var n := int(0.4 * sr); var out := S.silence(n)
	for p in [[0.0, 1.0], [0.17, 0.65]]:
		var m := int(0.2 * sr)
		var o := S.osc("sine", S.curve(m, sr, 52.0, [["set", 0.0, 60.0], ["exp", 0.12, 38.0]]), sr)
		o = S.biquad(o, "lowpass", 120.0, 1.0, sr)
		S.mix(out, S.mul(o, S.env(m, sr, 0.0, 0.01, 0.55 * p[1], 0.02, 0.12)), int(p[0] * sr))
	return S.to_wav(out, sr)

func _rBlip(up: bool) -> Dictionary:
	var n := int(0.2 * SR)
	var o := S.osc("sine", S.curve(n, SR, 660.0 if up else 440.0, [["exp", 0.12, 1100.0 if up else 300.0]]), SR)
	return S.to_wav(S.mul(o, S.env(n, SR, 0.0, 0.005, 0.12, 0.03, 0.12)), SR)

func _rDing() -> Dictionary:
	var n := int(1.8 * SR); var out := S.silence(n)
	for p in [[1318.0, 0.0], [1046.0, 0.35]]:
		var m := int(1.4 * SR)
		var o := S.osc("sine", S.const_curve(m, p[0]), SR)
		S.mix(out, S.mul(o, S.env(m, SR, 0.0, 0.004, 0.35, 0.02, 1.2)), int(p[1] * SR))
	return S.to_wav(out, SR)

## The four PA bells alone: what plays before a recorded announcement (B33: the old buffer's
## garbled voice ran 3.5 s under the recording).
func _rChimeBells() -> Dictionary:
	var out := S.silence(int(2.1 * SR))
	_bells(out)
	return S.to_wav(out, SR)

func _rChime() -> Dictionary:
	var n := int(5.15 * SR); var out := S.silence(n)
	_bells(out)
	_garble(out)
	return S.to_wav(out, SR)

func _bells(out: PackedFloat32Array) -> void:
	var fs := [784.0, 988.0, 1175.0, 1568.0]
	for i in 4:
		var m := int(1.1 * SR)
		var o := S.osc("triangle", S.const_curve(m, fs[i]), SR)
		S.mix(out, S.mul(o, S.env(m, SR, 0.0, 0.01, 0.5, 0.05, 0.9)), int(i * 0.32 * SR))

func _garble(out: PackedFloat32Array) -> void:
	var dur := 3.5; var m := int(dur * SR)
	var fc := PackedFloat32Array(); fc.resize(m)
	for i in m: fc[i] = 800.0 + 250.0 * sin(TAU * 4.5 * i / SR)
	var v := S.biquad(S.osc("sawtooth", S.const_curve(m, 140.0), SR), "bandpass", 800.0, 4.0, SR, fc)
	var sq := S.osc("square", S.const_curve(m, 6.0), SR)
	for i in m: v[i] *= 0.5 + 0.5 * sq[i]
	S.mix(out, S.mul(v, S.env(m, SR, 0.0, 0.05, 0.6, dur - 0.3, 0.2)), int(1.6 * SR))

func _rHum() -> Dictionary: # 1 s seamless loop (70 Hz); the envelope is applied at play time
	var sr := 11025; var n := sr
	var o := S.osc("sawtooth", S.const_curve(n, 70.0), sr)
	return S.to_wav(S.biquad(o, "lowpass", 300.0, 1.0, sr, PackedFloat32Array(), 2), sr, true)

func _rPowerUp() -> Dictionary:
	var n := int(4.2 * SR)
	var o := S.osc("sawtooth", S.curve(n, SR, 40.0, [["exp", 2.5, 120.0]]), SR)
	o = S.biquad(o, "lowpass", 200.0, 4.0, SR, S.curve(n, SR, 200.0, [["exp", 2.5, 1500.0]]))
	return S.to_wav(S.mul(o, S.env(n, SR, 0.0, 1.5, 0.35, 1.0, 1.5)), SR)

func _rFlare() -> Dictionary:
	var n := int(0.8 * SR)
	var x := S.biquad(S.noise(n), "highpass", 900.0, 1.0, SR)
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.01, 0.9, 0.05, 0.6)), SR)

func _rFlareHiss() -> Dictionary:
	var n := int(6.5 * SR)
	var x := S.biquad(S.noise(n), "bandpass", 3000.0, 0.5, SR)
	return S.to_wav(S.mul(x, S.env(n, SR, 0.0, 0.2, 0.12, 4.0, 2.0)), SR)

func _rFountain() -> Dictionary: # 3 LFO cycles (0.37 Hz) so the loop is seamless
	var n := int(round(3.0 / 0.37 * SR))
	var a := S.biquad(S.biquad(S.noise(n), "bandpass", 1800.0, 0.4, SR, PackedFloat32Array(), 2), "lowpass", 5200.0, 1.0, SR, PackedFloat32Array(), 2)
	var b := S.biquad(S.noise(n), "bandpass", 420.0, 0.7, SR, PackedFloat32Array(), 2)
	for i in n: a[i] = a[i] * (0.7 + 0.25 * sin(TAU * 0.37 * i / SR)) + b[i] * 0.5
	return S.to_wav(a, SR, true)

func _rHeli() -> Dictionary: # 2 s loop, 15 Hz rotor AM
	var sr := 11025; var n := 2 * sr
	var x := S.biquad(S.noise(n), "lowpass", 500.0, 1.0, sr, PackedFloat32Array(), 2)
	for i in n: x[i] *= 0.3 + 0.7 * sin(TAU * 15.0 * i / sr)
	return S.to_wav(x, sr, true)

func _rAmbience() -> Dictionary: # brown-ish room tone (4 s loop at 44.1 kHz like the JS buffer) + HVAC hum
	var sr := 44100; var n := 4 * sr
	var d := PackedFloat32Array(); d.resize(n)
	var last := 0.0
	for i in n:
		last = (last + 0.02 * (randf() * 2.0 - 1.0)) / 1.02; d[i] = last * 3.5
	var x := S.biquad(d, "lowpass", 220.0, 1.0, sr, PackedFloat32Array(), 2)
	for i in n: x[i] = x[i] * 0.09 + 0.012 * sin(TAU * 50.0 * i / sr) + 0.005 * sin(TAU * 100.0 * i / sr)
	return S.to_wav(x, sr, true)
