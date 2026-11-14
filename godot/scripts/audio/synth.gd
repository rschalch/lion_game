class_name AudioSynth
extends RefCounted
## Offline renderer for the synthesized (non-lion) effects in audio.js.
## Each WebAudio graph from the JS (oscillators, noise, biquads, gain automation) is rendered once
## into a mono buffer; AudioEngine plays the buffers with the same routing, levels and timing.
## Filters follow the WebAudio BiquadFilterNode formulas (lowpass/highpass Q is in dB there).

# ---------- automation (AudioParam semantics)
## Per-sample curve. events: [["set"|"lin"|"exp", time, value], ...] in time order.
## Ramps start from the previous event (or from (0, v0) when there is none), like AudioParam.
static func curve(n: int, sr: int, v0: float, events: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(n)
	var pt := 0.0; var pv := v0; var i := 0
	for e in events:
		var kind: String = e[0]; var et: float = e[1]; var ev: float = e[2]
		var ei := mini(n, int(et * sr))
		if kind == "set":
			while i < ei: out[i] = pv; i += 1
		else:
			var span := maxf(1e-6, et - pt)
			while i < ei:
				var u := clampf((float(i) / sr - pt) / span, 0.0, 1.0)
				out[i] = lerpf(pv, ev, u) if kind == "lin" else pv * pow(ev / pv, u)
				i += 1
		pt = et; pv = ev
	while i < n: out[i] = pv; i += 1
	return out

## AudioEngine._env(): 0.0001 at t, linear up to peak, hold, exponential down to 0.0001.
static func env(n: int, sr: int, t: float, a: float, peak: float, hold: float, rel: float) -> PackedFloat32Array:
	return curve(n, sr, 0.0, [["set", t, 0.0001], ["lin", t + a, peak], ["set", t + a + hold, peak], ["exp", t + a + hold + rel, 0.0001]])

static func const_curve(n: int, v: float) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(n); out.fill(v); return out

# ---------- sources
static func noise(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(n)
	for i in n: out[i] = randf() * 2.0 - 1.0
	return out

static func _blep(t: float, dt: float) -> float:
	if t < dt:
		t /= dt; return t + t - t * t - 1.0
	if t > 1.0 - dt:
		t = (t - 1.0) / dt; return t * t + t + t + 1.0
	return 0.0

## Band-limited oscillator ("sine" | "sawtooth" | "square" | "triangle") following a frequency curve.
## detune: optional per-sample detune curve in cents (not used yet).
static func osc(type: String, freq: PackedFloat32Array, sr: int) -> PackedFloat32Array:
	var n := freq.size()
	var out := PackedFloat32Array(); out.resize(n)
	var ph := 0.0; var inv := 1.0 / sr
	match type:
		"sine":
			for i in n:
				out[i] = sin(TAU * ph)
				ph += freq[i] * inv; ph -= floorf(ph)
		"sawtooth":
			# WebAudio's sawtooth starts at 0 and rises; phase offset 0.5 of a ramp from -1..1
			ph = 0.5
			for i in n:
				var dt := freq[i] * inv
				out[i] = 2.0 * ph - 1.0 - _blep(ph, dt)
				ph += dt; ph -= floorf(ph)
		"square":
			for i in n:
				var dt := freq[i] * inv
				var v := 1.0 if ph < 0.5 else -1.0
				v += _blep(ph, dt)
				var p2 := ph + 0.5; p2 -= floorf(p2)
				v -= _blep(p2, dt)
				out[i] = v
				ph += dt; ph -= floorf(ph)
		_: # triangle (starts at 0, rising)
			for i in n:
				var p := ph + 0.25; p -= floorf(p)
				out[i] = 4.0 * absf(p - 0.5) - 1.0
				ph += freq[i] * inv; ph -= floorf(ph)
			for i in n: out[i] = -out[i]
	return out

# ---------- biquad (WebAudio formulas)
static func _coef(type: String, f: float, q: float, sr: int) -> PackedFloat32Array:
	var w0 := TAU * clampf(f, 1.0, sr * 0.499) / sr
	var c := cos(w0); var s := sin(w0)
	var b0 := 0.0; var b1 := 0.0; var b2 := 0.0; var a0 := 1.0; var a1 := 0.0; var a2 := 0.0
	match type:
		"lowpass":
			var al := s / (2.0 * pow(10.0, q / 20.0))
			b0 = (1.0 - c) * 0.5; b1 = 1.0 - c; b2 = b0; a0 = 1.0 + al; a1 = -2.0 * c; a2 = 1.0 - al
		"highpass":
			var al := s / (2.0 * pow(10.0, q / 20.0))
			b0 = (1.0 + c) * 0.5; b1 = -(1.0 + c); b2 = b0; a0 = 1.0 + al; a1 = -2.0 * c; a2 = 1.0 - al
		_: # bandpass, constant 0 dB peak
			var al := s / (2.0 * maxf(q, 0.0001))
			b0 = al; b1 = 0.0; b2 = -al; a0 = 1.0 + al; a1 = -2.0 * c; a2 = 1.0 - al
	return PackedFloat32Array([b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0])

## Filter x. fc: constant cutoff; fcurve (optional): per-sample cutoff (coefficients refreshed every 16 samples).
## passes > 1 runs the filter over the buffer again with its state carried over, so a looped buffer
## has no filter discontinuity at the seam (like the JS, where the filter runs continuously).
static func biquad(x: PackedFloat32Array, type: String, fc: float, q: float, sr: int, fcurve := PackedFloat32Array(), passes := 1) -> PackedFloat32Array:
	var n := x.size()
	var y := PackedFloat32Array(); y.resize(n)
	var k := _coef(type, fc, q, sr)
	var b0 := k[0]; var b1 := k[1]; var b2 := k[2]; var a1 := k[3]; var a2 := k[4]
	var x1 := 0.0; var x2 := 0.0; var y1 := 0.0; var y2 := 0.0
	var varying := fcurve.size() == n and n > 0
	for _p in passes:
		for i in n:
			if varying and (i & 15) == 0:
				k = _coef(type, fcurve[i], q, sr)
				b0 = k[0]; b1 = k[1]; b2 = k[2]; a1 = k[3]; a2 = k[4]
			var xi := x[i]
			var yi := b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
			x2 = x1; x1 = xi; y2 = y1; y1 = yi
			y[i] = yi
	return y

# ---------- buffer maths
static func mul(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	var n := mini(a.size(), b.size())
	var out := PackedFloat32Array(); out.resize(a.size())
	for i in n: out[i] = a[i] * b[i]
	return out

## dst += src * g, starting at sample offset off
static func mix(dst: PackedFloat32Array, src: PackedFloat32Array, off := 0, g := 1.0) -> void:
	var n := mini(src.size(), dst.size() - off)
	for i in n: dst[off + i] += src[i] * g

static func silence(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(n); return out

## 16-bit AudioStreamWAV, peak-normalized. Returns {stream, k}: play the stream at gain k to get
## the original level back.
static func to_wav(x: PackedFloat32Array, sr: int, loop := false) -> Dictionary:
	var peak := 0.0
	for v in x: peak = maxf(peak, absf(v))
	if peak < 1e-9: peak = 1.0
	var s := 32767.0 / peak
	var n := x.size()
	var data := PackedByteArray(); data.resize(n * 2)
	for i in n: data.encode_s16(i * 2, int(x[i] * s))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr; w.stereo = false; w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = n
	return {"stream": w, "k": peak, "len": float(n) / sr}
