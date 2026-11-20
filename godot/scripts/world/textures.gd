class_name Tex
extends RefCounted
## Port of src/textures.js: the procedural canvas textures (floors, marble, signs, neon, facades).
##
## How it works: each canvas texture records its 2D drawing (rects, gradients, strokes, text) into a
## Tex.Canvas and immediately returns an ImageTexture holding a small placeholder in the canvas's
## background colour, so world building stays synchronous. On the next frames a Runner node replays
## the recordings in SubViewports, reads the results back, and swaps them into the same ImageTexture
## (set_image keeps the texture RID, so every material that uses it updates by itself: there is no
## registry and nothing to swap). The viewports are freed straight away.
##   - Canvas "shadowBlur" glows are done in two rounds: the glowing shapes are drawn into a layer,
##     read back, blurred on the CPU (Image.resize down/up, native), and composited in the final pass.
##   - Images are stored flipped vertically, like Three's CanvasTexture (flipY), so Three-style UVs
##     (v = 1 at the top, which Geo uses) and the SignAtlas UV maths stay the same as in the JS.
##   - Every texture gets mipmaps (materials use anisotropic filtering).
##   - Textures that the JS tiles via texture.repeat (shutter 3x1, steps 1x3) have the tiling baked in.
## Main may `await Tex.finalize()` behind the loading screen to avoid a few frames of placeholders.
## With the headless (dummy) renderer nothing is drawn and the placeholders stay.

const NEON_FONTS := ['"Pacifico"', '"Yellowtail"', '"Monoton"', '"Tilt Neon"', '"Kaushan Script"', '"Righteous"']
const FONT_FILES := {
	"Pacifico": "Pacifico-Regular.ttf", "Yellowtail": "Yellowtail-Regular.ttf", "Monoton": "Monoton-Regular.ttf",
	"Tilt Neon": "TiltNeon[XROT,YROT].ttf", "Kaushan Script": "KaushanScript-Regular.ttf", "Righteous": "Righteous-Regular.ttf",
	"Oswald": "Oswald[wght].ttf",
}
const MAX_PIXELS_PER_ROUND := 64 * 1024 * 1024   # ~256 MB of transient viewports

static var _fonts := {}
static var _queue: Array = []
static var _runner: Node = null
static var _glow: ImageTexture = null
## Sign textures have no randomness, so identical requests share one texture (saves most of the VRAM:
## many plain signs and neon names repeat across floors).
static var _cache := {}
## Totals for profiling: textures created, bytes of texture data (with mipmaps), ms spent drawing.
static var stats := {"textures": 0, "bytes": 0, "record_ms": 0.0, "render_ms": 0.0, "rounds": 0, "sizes": {}}

# ------------------------------------------------------------------------------------ helpers
## A font by its CSS family name ('"Pacifico"', "Oswald", "Arial", "sans-serif", "monospace").
static func font(family: String, weight: int = 400) -> Font:
	var name := family.replace('"', "").strip_edges()
	var key := "%s|%d" % [name, weight]
	if _fonts.has(key): return _fonts[key]
	var f: Font
	if FONT_FILES.has(name):
		# MSDF: glyphs are rasterised once per font, then any size and outline width is cheap
		# (plain rendering re-rasterises every glyph for each size/outline pair: ~30 ms a neon sign)
		var src: FontFile = load("res://assets/fonts/" + FONT_FILES[name])
		var ff: FontFile = src.duplicate()
		ff.multichannel_signed_distance_field = true
		ff.msdf_pixel_range = 32
		ff.set_meta("measure", src)   # metrics from the plain font: no MSDF generation while building
		if name == "Oswald":
			var fv := FontVariation.new()
			fv.base_font = ff
			fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
			var mv := FontVariation.new()
			mv.base_font = src
			mv.variation_opentype = fv.variation_opentype
			fv.set_meta("measure", mv)
			f = fv
		else: f = ff
	else:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Menlo", "Consolas", "DejaVu Sans Mono", "Courier New", "monospace"]) if name == "monospace" \
			else PackedStringArray(["Arial", "Helvetica", "Liberation Sans", "DejaVu Sans", "sans-serif"]) if name == "Arial" \
			else PackedStringArray(["Helvetica", "Arial", "Liberation Sans", "DejaVu Sans", "sans-serif"])
		f = sf
		if weight >= 600:   # SystemFont doesn't reliably pick the bold face: embolden the regular one
			var fv := FontVariation.new()
			fv.base_font = sf
			fv.variation_embolden = 0.9 if weight < 900 else 1.2
			f = fv
	_fonts[key] = f
	return f

## The font used for measuring (same metrics as f, without MSDF glyph generation).
static func mfont(f: Font) -> Font:
	return f.get_meta("measure", f)

static func rgba(r: float, g: float, b: float, a: float = 1.0) -> Color:
	return Color(clampf(r, 0, 255) / 255.0, clampf(g, 0, 255) / 255.0, clampf(b, 0, 255) / 255.0, clampf(a, 0, 1))

static func css(c) -> Color:
	if c is Color: return c
	return Color.html(c)

static var _cmode := -2
## Runtime VRAM compression (BC on desktop, ETC2 on mobile) if this build has a compressor (the
## editor does; export templates may not). Opaque images become DXT1 / ETC2 RGB: 1/8 of RGBA8.
static func _compressMode() -> int:
	if _cmode == -2:
		_cmode = Image.COMPRESS_S3TC if RenderingServer.has_os_feature("s3tc") else (Image.COMPRESS_ETC2 if RenderingServer.has_os_feature("etc2") else -1)
		if _cmode >= 0:
			var probe := Image.create(8, 8, false, Image.FORMAT_RGBA8)
			if probe.compress(_cmode, Image.COMPRESS_SOURCE_SRGB) != OK or not probe.is_compressed(): _cmode = -1
	return _cmode

static func _headless() -> bool:
	return DisplayServer.get_name() == "headless"

static func _enqueue(cv: Canvas) -> void:
	if cv.queued or _headless(): return
	cv.queued = true
	_queue.append(cv)
	if _runner == null or not is_instance_valid(_runner):
		_runner = Runner.new()
		_runner.name = "TexRunner"
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_runner)

## Awaitable: returns once every texture requested so far has been drawn.
static func finalize() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	while not _headless() and (_queue.size() > 0 or (_runner != null and is_instance_valid(_runner) and _runner.busy)):
		await tree.process_frame

## Number of textures still waiting to be drawn.
static func pending() -> int:
	return _queue.size()

## Gaussian blur (canvas shadowBlur = 2 * sigma) of a premultiplied, mipmapped layer, composited
## with premultiplied alpha: 7 x 7 taps spaced 0.8 sigma apart, read from the matching mip level
## (so each tap is prefiltered).
const BLUR_SHADER := """
shader_type canvas_item;
render_mode blend_premul_alpha;
uniform float sigma = 0.0;
uniform float amount = 1.0;
void fragment() {
	if (sigma <= 0.0) {
		COLOR = texture(TEXTURE, UV) * amount;
	} else {
		float st = sigma * 0.8;
		float lod = max(0.0, log2(st));
		vec4 acc = vec4(0.0);
		float wsum = 0.0;
		for (int i = -3; i <= 3; i++) {
			for (int j = -3; j <= 3; j++) {
				vec2 o = vec2(float(i), float(j)) * st;
				float w = exp(-dot(o, o) / (2.0 * sigma * sigma));
				acc += textureLod(TEXTURE, UV + o * TEXTURE_PIXEL_SIZE, lod) * w;
				wsum += w;
			}
		}
		COLOR = acc / wsum * amount;
	}
}
"""

# ------------------------------------------------------------------------------- the canvas
## Records canvas-2D style drawing for later replay on the GPU. Coordinates are canvas pixels.
class Canvas:
	var w: int
	var h: int
	var cmds: Array = []
	var alpha := 1.0              # globalAlpha
	var layers: Array = []        # sub-canvases (glow sources), drawn first and blurred
	var tex: ImageTexture
	var tile := Vector2i(1, 1)    # bake texture.repeat into the image
	var keep := false             # keep the recording after drawing (SignAtlas redraws)
	var compress := false         # VRAM-compress the result (the many sign textures), in a worker thread
	var shrink := 1               # without a compressor, store the result at 1/shrink size
	var queued := false
	var is_layer := false
	var _rx := PackedFloat32Array()   # current batch of plain rects
	var _rc := PackedColorArray()

	func _init(w_: int, h_: int, bg = null, layer := false) -> void:
		w = w_; h = h_; is_layer = layer
		if layer: return
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Tex.css(bg) if bg != null else Color(0, 0, 0, 0))
		tex = ImageTexture.create_from_image(img)
		Tex.stats.textures += 1
		var sk := "%dx%d" % [w, h]
		Tex.stats.sizes[sk] = Tex.stats.sizes.get(sk, 0) + 1
		Tex._enqueue(self)

	func _col(c) -> Color:
		var k := Tex.css(c)
		k.a *= alpha
		return k

	func _flush() -> void:
		if _rx.size():
			cmds.append(["rects", _rx, _rc])
			_rx = PackedFloat32Array(); _rc = PackedColorArray()

	func _cmd(c: Array) -> void:
		_flush(); cmds.append(c)

	## fillRect
	func rect(x: float, y: float, rw: float, rh: float, c) -> void:
		_rx.append(x); _rx.append(y); _rx.append(rw); _rx.append(rh); _rc.append(_col(c))

	## strokeRect
	func stroke_rect(x: float, y: float, rw: float, rh: float, c, width: float) -> void:
		_cmd(["srect", Rect2(x, y, rw, rh), _col(c), width])

	## fillRect with a vertical linear gradient from y0 to y1; stops = [[t, color], ...]
	func vgrad(x: float, y: float, rw: float, rh: float, y0: float, y1: float, stops: Array) -> void:
		var ys := [y]; var cs := [_col(_stop_at(stops, (y - y0) / (y1 - y0)))]
		for s in stops:
			var sy: float = y0 + s[0] * (y1 - y0)
			if sy > y and sy < y + rh: ys.append(sy); cs.append(_col(s[1]))
		ys.append(y + rh); cs.append(_col(_stop_at(stops, (y + rh - y0) / (y1 - y0))))
		for i in ys.size() - 1:
			_cmd(["poly", PackedVector2Array([Vector2(x, ys[i]), Vector2(x + rw, ys[i]), Vector2(x + rw, ys[i + 1]), Vector2(x, ys[i + 1])]),
				PackedColorArray([cs[i], cs[i], cs[i + 1], cs[i + 1]])])

	func _stop_at(stops: Array, t: float) -> Color:
		if t <= stops[0][0]: return Tex.css(stops[0][1])
		for i in range(1, stops.size()):
			if t <= stops[i][0]:
				var a: float = stops[i - 1][0]; var b: float = stops[i][0]
				return Tex.css(stops[i - 1][1]).lerp(Tex.css(stops[i][1]), (t - a) / maxf(b - a, 1e-6))
		return Tex.css(stops[-1][1])

	## A radial gradient disc (the gradient's last stop is assumed transparent outside r).
	func rgrad(cx: float, cy: float, r: float, stops: Array, rings: int = 24, segs: int = 48) -> void:
		for i in rings:
			var t0 := float(i) / rings; var t1 := float(i + 1) / rings
			var c0 := _col(_stop_at(stops, t0)); var c1 := _col(_stop_at(stops, t1))
			for j in segs:
				var a0 := TAU * j / segs; var a1 := TAU * (j + 1) / segs
				var d0 := Vector2(cos(a0), sin(a0)); var d1 := Vector2(cos(a1), sin(a1))
				var c := Vector2(cx, cy)
				_cmd(["poly", PackedVector2Array([c + d0 * r * t0, c + d1 * r * t0, c + d1 * r * t1, c + d0 * r * t1]), PackedColorArray([c0, c0, c1, c1])])

	func circle(cx: float, cy: float, r: float, c) -> void:
		_cmd(["circle", Vector2(cx, cy), r, _col(c)])

	## Stroke a polyline (optionally closed); round = round joins and caps.
	func stroke(pts: PackedVector2Array, c, width: float, closed := false, round := false) -> void:
		if pts.size() < 2: return
		var p := pts
		if closed:
			p = pts.duplicate(); p.append(pts[0])
		_cmd(["line", p, _col(c), width, round])

	func stroke_path(path: Path, c, width: float, round := true) -> void:
		for s in path.subs: stroke(s[0], c, width, s[1], round)

	## fillText / strokeText (outline > 0: a stroke of that width). align "left" | "center";
	## baseline "middle" | "alphabetic". maxw squeezes the text horizontally like the canvas does.
	func text(s: String, f: Font, size: int, x: float, y: float, c, align := "center", baseline := "middle", maxw := -1.0, outline := 0.0) -> void:
		var mf := Tex.mfont(f)
		var tw := mf.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var sx := 1.0
		if maxw > 0 and tw > maxw: sx = maxw / tw
		var x0 := x - tw * sx / 2.0 if align == "center" else x
		var by := y + (mf.get_ascent(size) - mf.get_descent(size)) / 2.0 if baseline == "middle" else y
		_cmd(["text", s, f, size, Vector2(x0, by), sx, _col(c), outline])

	## Composite a glow layer (layers[i]) blurred with sigma (0 = sharp) at opacity a.
	func layer(i: int, sigma: float, a: float = 1.0) -> void:
		_cmd(["layer", i, sigma, a])

	func new_layer() -> Canvas:
		var l := Canvas.new(w, h, null, true)
		layers.append(l)
		return l

	func finish() -> void:
		_flush()
		for l in layers: l.finish()

## Canvas path building (moveTo/lineTo/arc/curves/closePath) into polylines, for stroking.
class Path:
	var subs: Array = []                  # [PackedVector2Array, closed]
	var cur := PackedVector2Array()
	var xf := Transform2D.IDENTITY

	func _end(closed := false) -> void:
		if cur.size() > 1: subs.append([cur, closed])
		cur = PackedVector2Array()

	func move_to(x: float, y: float) -> void:
		_end(); cur.append(xf * Vector2(x, y))

	func line_to(x: float, y: float) -> void:
		cur.append(xf * Vector2(x, y))

	func close() -> void:
		var first := cur[0] if cur.size() else Vector2.ZERO
		_end(true)
		cur.append(first)

	func arc(cx: float, cy: float, r: float, a0: float, a1: float, ccw := false) -> void:
		var sweep := a1 - a0
		if not ccw:
			if sweep >= TAU: sweep = TAU
			else: sweep = fposmod(sweep, TAU)
		else:
			if -sweep >= TAU: sweep = -TAU
			else: sweep = -fposmod(-sweep, TAU)
		var n := maxi(4, ceili(absf(sweep) / TAU * 48))
		for i in n + 1:
			var a := a0 + sweep * i / n
			cur.append(xf * Vector2(cx + cos(a) * r, cy + sin(a) * r))

	func quad(cpx: float, cpy: float, x: float, y: float) -> void:
		var p0 := xf.affine_inverse() * cur[-1]
		for i in range(1, 17):
			var t := i / 16.0
			cur.append(xf * p0.lerp(Vector2(cpx, cpy), t).lerp(Vector2(cpx, cpy).lerp(Vector2(x, y), t), t))

	func bezier(c1x: float, c1y: float, c2x: float, c2y: float, x: float, y: float) -> void:
		var p0 := xf.affine_inverse() * cur[-1]
		for i in range(1, 25):
			cur.append(xf * p0.bezier_interpolate(Vector2(c1x, c1y), Vector2(c2x, c2y), Vector2(x, y), i / 24.0))

	func round_rect(x: float, y: float, w: float, h: float, r: float) -> void:
		move_to(x + r, y)
		line_to(x + w - r, y); arc(x + w - r, y + r, r, -PI / 2, 0)
		line_to(x + w, y + h - r); arc(x + w - r, y + h - r, r, 0, PI / 2)
		line_to(x + r, y + h); arc(x + r, y + h - r, r, PI / 2, PI)
		line_to(x, y + r); arc(x + r, y + r, r, PI, PI * 1.5)
		close()

	func done() -> Path:
		_end()
		return self

# ------------------------------------------------------------------------------- the runner
## Replays one segment of a canvas recording in _draw.
class Drawer:
	extends Node2D
	var cmds: Array

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		_replay()
		Tex.stats.draw_ms = Tex.stats.get("draw_ms", 0.0) + (Time.get_ticks_usec() - t) / 1000.0

	func _replay() -> void:
		for c in cmds:
			match c[0]:
				"rects":
					var r: PackedFloat32Array = c[1]; var cols: PackedColorArray = c[2]
					for i in cols.size():
						draw_rect(Rect2(r[i * 4], r[i * 4 + 1], r[i * 4 + 2], r[i * 4 + 3]), cols[i])
				"srect": draw_rect(c[1], c[2], false, c[3])
				"poly": draw_polygon(c[1], c[2])
				"circle": draw_circle(c[1], c[2], c[3], true, -1.0, true)
				"line":
					var pts: PackedVector2Array = c[1]
					var width: float = c[3]
					draw_polyline(pts, c[2], width, true)
					if c[4] and width > 2.0:   # round joins (only where the path turns) and caps
						var n := pts.size()
						for i in n:
							if i > 0 and i < n - 1 and (pts[i] - pts[i - 1]).normalized().dot((pts[i + 1] - pts[i]).normalized()) > 0.94: continue
							draw_circle(pts[i], width / 2.0, c[2], true, -1.0, true)
				"text":
					var pos: Vector2 = c[4]
					var sx: float = c[5]
					if sx != 1.0:
						draw_set_transform(pos, 0.0, Vector2(sx, 1.0)); pos = Vector2.ZERO
					if c[7] > 0.0: draw_string_outline(c[2], pos, c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, c[3], maxi(1, roundi(c[7])), c[6])
					else: draw_string(c[2], pos, c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, c[3], c[6])
					if sx != 1.0: draw_set_transform(Vector2.ZERO)

class Runner:
	extends Node
	var busy := false
	var _shader: Shader

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_shader = Shader.new()
		_shader.code = Tex.BLUR_SHADER

	func _process(_d: float) -> void:
		if not busy and Tex._queue.size() > 0: _work()

	func _vp(cv: Canvas, layer_tex: Dictionary) -> SubViewport:
		var vp := SubViewport.new()
		vp.size = Vector2i(cv.w, cv.h)
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		# split the recording at each glow layer: layers composite with premultiplied alpha
		var seg: Array = []
		for c in cv.cmds:
			if c[0] == "layer":
				if seg.size(): vp.add_child(_drawer(seg)); seg = []
				var s := Sprite2D.new()
				var lt = layer_tex.get(cv.layers[c[1]].get_instance_id())
				if lt == null: continue
				s.texture = lt
				s.centered = false
				s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				var m := ShaderMaterial.new()
				m.shader = _shader
				m.set_shader_parameter("sigma", c[2])
				m.set_shader_parameter("amount", c[3])
				s.material = m
				vp.add_child(s)
			else: seg.append(c)
		if seg.size(): vp.add_child(_drawer(seg))
		add_child(vp)
		return vp

	func _drawer(cmds: Array) -> Drawer:
		var d := Drawer.new(); d.cmds = cmds
		return d

	func _render(cvs: Array, layer_tex: Dictionary) -> Array:
		var vps: Array = []
		for cv in cvs: vps.append(_vp(cv, layer_tex))
		await RenderingServer.frame_post_draw
		var t0 := Time.get_ticks_usec()
		var imgs: Array = []
		for vp in vps:
			imgs.append(vp.get_texture().get_image())
			vp.queue_free()
		Tex.stats.render_ms += (Time.get_ticks_usec() - t0) / 1000.0
		Tex.stats.rounds += 1
		return imgs

	func _work() -> void:
		busy = true
		var tw0 := Time.get_ticks_msec()
		while Tex._queue.size() > 0:
			# a round: as many canvases as fit the pixel budget
			var batch: Array = []; var px := 0
			while Tex._queue.size() > 0 and (batch.is_empty() or px + Tex._queue[0].w * Tex._queue[0].h * (1 + Tex._queue[0].layers.size()) <= Tex.MAX_PIXELS_PER_ROUND):
				var cv: Canvas = Tex._queue.pop_front()
				cv.queued = false
				cv.finish()
				px += cv.w * cv.h * (1 + cv.layers.size())
				batch.append(cv)
			# 1) glow layers: draw, read back, mipmap (the final pass blurs them)
			var layer_tex := {}
			var lcvs: Array = []
			for cv in batch: lcvs.append_array(cv.layers)
			if lcvs.size():
				var limgs: Array = await _render(lcvs, {})
				var t0 := Time.get_ticks_usec()
				for i in lcvs.size():
					var img: Image = limgs[i]
					if img == null or img.is_empty(): continue
					img.generate_mipmaps()
					layer_tex[lcvs[i].get_instance_id()] = ImageTexture.create_from_image(img)
				Tex.stats.render_ms += (Time.get_ticks_usec() - t0) / 1000.0
			# 2) the canvases themselves
			var imgs: Array = await _render(batch, layer_tex)
			var t1 := Time.get_ticks_usec()
			var cmode := Tex._compressMode()
			for i in batch.size():
				var cv: Canvas = batch[i]
				var img: Image = imgs[i]
				if img == null or img.is_empty(): continue
				if cv.tile != Vector2i(1, 1):
					var big := Image.create(cv.w * cv.tile.x, cv.h * cv.tile.y, false, img.get_format())
					for tx in cv.tile.x:
						for ty in cv.tile.y: big.blit_rect(img, Rect2i(0, 0, cv.w, cv.h), Vector2i(tx * cv.w, ty * cv.h))
					img = big
				img.flip_y()
				var comp := cv.compress and cmode >= 0
				if cv.shrink > 1 and not comp:
					img.generate_mipmaps()   # resize via the mip chain = a proper box filter
					img.resize(img.get_width() / cv.shrink, img.get_height() / cv.shrink, Image.INTERPOLATE_TRILINEAR)
				img.generate_mipmaps()
				# a texture that is about to be compressed keeps its 4 x 4 placeholder until then:
				# uploading it uncompressed first doubled the VRAM peak while the signs load (P8)
				if not comp: cv.tex.set_image(img)
				if comp:
					var job := {"img": img, "tex": cv.tex}
					job.id = WorkerThreadPool.add_task(func(): img.compress(cmode, Image.COMPRESS_SOURCE_SRGB))
					_tasks.append(job)
				else: Tex.stats.bytes += img.get_data_size()
				if not cv.keep:
					cv.cmds = []; cv.layers = []
			Tex.stats.render_ms += (Time.get_ticks_usec() - t1) / 1000.0
			_drain(false)
		var tw := Time.get_ticks_msec()
		while _tasks.size():
			await get_tree().process_frame
			_drain(false)
		Tex.stats.compress_wait_ms = Tex.stats.get("compress_wait_ms", 0) + Time.get_ticks_msec() - tw
		Tex.stats.work_ms = Tex.stats.get("work_ms", 0) + Time.get_ticks_msec() - tw0
		busy = false

	var _tasks: Array = []
	## Swap in the compressed images whose worker tasks are done.
	func _drain(wait: bool) -> void:
		for job in _tasks.duplicate():
			if not wait and not WorkerThreadPool.is_task_completed(job.id): continue
			WorkerThreadPool.wait_for_task_completion(job.id)
			_tasks.erase(job)
			var img: Image = job.img
			job.tex.set_image(img)   # compressed, or as it was if the compressor gave up
			Tex.stats.bytes += img.get_data_size()

# ------------------------------------------------------------------------------- textures
static func _t0() -> int: return Time.get_ticks_usec()
static func _t1(t: int) -> void: stats.record_ms += (Time.get_ticks_usec() - t) / 1000.0

## Floor tile seam color, as a fraction of the floor tint (1.0 = invisible).
const SEAM_SHADE := 0.85

## 4m x 4m patch of polished stone tiles (2x2 tiles of 2m).
static func floorTexture(tint: Array = [150, 146, 140]) -> Texture2D:
	var t := _t0()
	var r0: float = tint[0]; var g0: float = tint[1]; var b0: float = tint[2]
	var g := Canvas.new(512, 512, rgba(r0 + 8, g0 + 8, b0 + 8))
	for ty in 2:
		for tx in 2:
			# near-even tiles: the 2x2 patch repeats, so bigger shade steps read as stripes/checkers
			var v0 := floorf(randf() * 4)
			g.rect(tx * 256, ty * 256, 256, 256, rgba(r0 + v0, g0 + v0, b0 + v0))
			for i in 1400:
				var v := floorf(randf() * 50 - 25)
				g.rect(tx * 256 + randf() * 256, ty * 256 + randf() * 256, 1 + randf() * 4, 1 + randf() * 2, rgba(r0 + v0 + v, g0 + v0 + v, b0 + v0 + v, 0.35))
	# seams: a shade darker than the floor itself, not a fixed dark line (too harsh on light floors)
	var seam := rgba(r0 * SEAM_SHADE, g0 * SEAM_SHADE, b0 * SEAM_SHADE)
	for k in 3:
		g.rect(k * 256 - 2, 0, 4, 512, seam); g.rect(0, k * 256 - 2, 512, 4, seam)
	_t1(t)
	g.tex.set_meta("repeat", true)   # tiles across the surface: Gfx.enhanceMaterials bakes relief for it
	return g.tex

static func plainNoiseTexture(base: String, spread: float = 20, dots: int = 3000) -> Texture2D:
	var t := _t0()
	var g := Canvas.new(256, 256, base)
	g.rect(0, 0, 256, 256, base)
	for i in dots:
		var v := randf() * spread * 2 - spread
		g.rect(randf() * 256, randf() * 256, 2, 2, Color(1, 1, 1, v / 255.0) if v > 0 else Color(0, 0, 0, -v / 255.0))
	_t1(t)
	return g.tex

## Baked 3 x 1 repeat (the JS sets texture.repeat to 3, 1).
static func shutterTexture() -> Texture2D:
	var t := _t0()
	var g := Canvas.new(256, 256, "#7d8187")
	g.tile = Vector2i(3, 1)
	for y in range(0, 256, 16):
		g.vgrad(0, y, 256, 16, y, y + 16, [[0.0, "#9a9ea4"], [0.5, "#7d8187"], [0.9, "#4d5055"], [1.0, "#2b2d30"]])
	for i in 300:
		g.rect(randf() * 256, randf() * 256, randf() * 3, randf() * 30, rgba(30, 25, 20, randf() * 0.15))
	_t1(t)
	return g.tex

## Baked 1 x 3 repeat.
static func stepsTexture() -> Texture2D:
	var g := Canvas.new(64, 256, "#2a2c30")
	g.tile = Vector2i(1, 3)
	g.rect(0, 0, 64, 256, "#2a2c30")
	for y in range(0, 256, 8): g.rect(0, y, 64, 3, "#4d5157")
	g.rect(0, 0, 4, 256, "#b8a028"); g.rect(60, 0, 4, 256, "#b8a028")
	return g.tex

## opts: fg (default "#fff"), bg ("#111"), glow (null or a colour), size (92).
static func signTexture(text: String, opts: Dictionary = {}) -> Texture2D:
	var fg = opts.get("fg", "#fff"); var bg = opts.get("bg", "#111"); var glow = opts.get("glow", null)
	var size: float = opts.get("size", 92)
	var key := "sign|%s|%s|%s|%s|%s" % [text, fg, bg, glow, size]
	if _cache.has(key): return _cache[key]
	var g := Canvas.new(768, 108, bg)
	g.compress = true
	_cache[key] = g.tex
	g.rect(0, 0, 768, 108, bg)
	var f := font("Oswald", 700); var fs := roundi(size * 0.75)
	if glow != null:
		g.new_layer().text(text, f, fs, 384, 57, glow, "center", "middle", 720)
		g.layer(0, 10.0)
	g.text(text, f, fs, 384, 57, fg, "center", "middle", 720)
	return g.tex

## Soft radial spot (drawn on the CPU right away: it's used everywhere for sprites and pools).
static func glowTexture() -> Texture2D:
	if _glow: return _glow
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x + 0.5 - 64, y + 0.5 - 64).length() / 64.0
			var a := 0.0
			if d < 0.22: a = lerpf(1.0, 0.45, d / 0.22)
			elif d < 1.0: a = lerpf(0.45, 0.0, (d - 0.22) / 0.78)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	_glow = ImageTexture.create_from_image(img)
	stats.textures += 1; stats.bytes += img.get_data_size()
	return _glow

## Night sky + city skyline seen through the end windows.
static func windowTexture(moon: bool = false) -> Texture2D:
	var g := Canvas.new(512, 256, "#0d1830")
	g.vgrad(0, 0, 512, 256, 0, 256, [[0.0, "#050a18"], [0.7, "#16264a"], [1.0, "#2c3f6b"]])
	for i in 140: g.rect(randf() * 512, randf() * 150, 1.3, 1.3, Color(1, 1, 1, randf() * 0.8))
	if moon:
		g.rgrad(380, 62, 70, [[0.0, rgba(210, 225, 255, 0.5)], [1.0, rgba(210, 225, 255, 0)]])
		g.circle(380, 62, 20, "#e9eefc")
		g.circle(374, 56, 5, rgba(160, 170, 200, 0.4))
	var x := 0.0
	while x < 512:
		var w := 20 + randf() * 50; var h := 30 + randf() * 90
		g.rect(x, 256 - h, w, h, "#03050b")
		var wy := 256 - h + 6
		while wy < 250:
			var wx := x + 4
			while wx < x + w - 4:
				if randf() < 0.08: g.rect(wx, wy, 3, 4, rgba(255, 200, 120, 0.6))
				wx += 8
			wy += 10
		x += w + 2
	return g.tex

static func helipadTexture() -> Texture2D:
	var g := Canvas.new(512, 512, "#26282c")
	g.rect(0, 0, 512, 512, "#26282c")
	var p := Path.new(); p.arc(256, 256, 220, 0, TAU)
	g.stroke_path(p.done(), "#d9d2b0", 18, false)
	g.text("H", font("Arial", 900), 300, 256, 270, "#d9d2b0")
	return g.tex

static func screenTexture() -> Texture2D:
	var g := Canvas.new(256, 160, "#04121c")
	g.rect(0, 0, 256, 160, "#04121c")
	for i in 4: g.stroke_rect(6 + (i % 2) * 124, 6 + (i / 2) * 76, 118, 70, rgba(80, 190, 255, 0.5), 2)
	var f := font("monospace"); var c := rgba(120, 220, 255, 0.7)
	g.text("CAM 01", f, 12, 12, 22, c, "left", "alphabetic"); g.text("CAM 07", f, 12, 136, 22, c, "left", "alphabetic")
	g.text("CAM 12", f, 12, 12, 98, c, "left", "alphabetic"); g.text("NO SIGNAL", f, 12, 150, 120, c, "left", "alphabetic")
	return g.tex

static func exitTexture() -> Texture2D:
	var g := Canvas.new(256, 96, "#063a18")
	g.rect(0, 0, 256, 96, "#063a18")
	g.text("EXIT", font("Arial", 700), 64, 128, 52, "#7dffaa")
	return g.tex

## A hanging wayfinding panel (Godot version only): a header band ("LEVEL 2 · WEST WING") over
## one or two direction lines. lines = [[dir, text], ...], dir "up" | "left" | "right".
const WAY_W := 512
const WAY_H := 160
static func wayfindingTexture(header: String, lines: Array) -> Texture2D:
	var key := "way|%s|%s" % [header, str(lines)]
	if _cache.has(key): return _cache[key]
	var g := Canvas.new(WAY_W, WAY_H, "#14181d")
	g.compress = true
	_cache[key] = g.tex
	g.rect(0, 0, WAY_W, WAY_H, "#14181d")
	g.rect(0, 0, WAY_W, 44, "#262c34")
	g.rect(0, 44, WAY_W, 3, "#f2c14e")
	g.stroke_rect(2, 2, WAY_W - 4, WAY_H - 4, "#3a424c", 4)
	var f := font("Oswald", 700)
	g.text(header, f, 28, WAY_W / 2.0, 23, "#f2c14e", "center", "middle", WAY_W - 30)
	var n := lines.size()
	for i in n:
		var cy := 47.0 + (WAY_H - 47.0) * (i + 0.5) / n
		var d: String = lines[i][0]
		var ax := 44.0
		var pts: Array
		match d:
			"left": pts = [[ax + 18, cy, ax - 18, cy], [ax - 4, cy - 14, ax - 18, cy, ax - 4, cy + 14]]
			"right": pts = [[ax - 18, cy, ax + 18, cy], [ax + 4, cy - 14, ax + 18, cy, ax + 4, cy + 14]]
			_: pts = [[ax, cy + 18, ax, cy - 18], [ax - 14, cy - 4, ax, cy - 18, ax + 14, cy - 4]]
		for p in pts:
			var v := PackedVector2Array()
			for j in range(0, p.size(), 2): v.append(Vector2(p[j], p[j + 1]))
			g.stroke(v, "#eef2f5", 7, false, true)
		g.text(lines[i][1], f, 34 if n > 1 else 40, 84, cy, "#eef2f5", "left", "middle", WAY_W - 100)
	return g.tex

## Polished marble for the plaza and courts: large slabs with soft veins and a darker inlay border.
static func marbleTexture(tint: Array = [210, 204, 194]) -> Texture2D:
	var t := _t0()
	var r0: float = tint[0]; var g0: float = tint[1]; var b0: float = tint[2]
	var g := Canvas.new(1024, 1024, rgba(r0, g0, b0))
	for ty in 2:
		for tx in 2:
			var v := floorf(randf() * 4 - 2)   # near-even slabs (see floorTexture)
			g.rect(tx * 512, ty * 512, 512, 512, rgba(r0 + v, g0 + v, b0 + v))
			# veins
			for k in 7:
				var c := rgba(r0 - 70, g0 - 70, b0 - 60, 0.08 + randf() * 0.12)
				var lw := 0.6 + randf() * 2.2
				var x := tx * 512 + randf() * 512; var y := ty * 512.0
				var pts := PackedVector2Array([Vector2(x, y)])
				for s in 18:
					x += (randf() - 0.45) * 50; y += 512.0 / 18; pts.append(Vector2(x, y))
				g.stroke(pts, c, lw)
			for i in 2500:
				var d := floorf(randf() * 30 - 15)
				g.rect(tx * 512 + randf() * 512, ty * 512 + randf() * 512, 2, 2, rgba(r0 + d, g0 + d, b0 + d, 0.25))
	# slab seams a shade darker than the marble (was near-black: too harsh), with a faint brass inlay
	var seam := rgba(r0 * SEAM_SHADE, g0 * SEAM_SHADE, b0 * SEAM_SHADE)
	for k in 3:
		g.rect(k * 512 - 3, 0, 6, 1024, seam); g.rect(0, k * 512 - 3, 1024, 6, seam)
	for k in 3:   # brass inlay
		g.rect(k * 512 - 1, 0, 2, 1024, rgba(170, 135, 85, 0.3)); g.rect(0, k * 512 - 1, 1024, 2, rgba(170, 135, 85, 0.3))
	_t1(t)
	g.tex.set_meta("repeat", true)   # tiles across the surface: Gfx.enhanceMaterials bakes relief for it
	return g.tex

## Rippled water texture (used as a colour + roughness pattern; offset is animated).
static func waterTexture() -> Texture2D:
	var g := Canvas.new(256, 256, "#0d2a3a")
	g.rect(0, 0, 256, 256, "#0d2a3a")
	for i in 260:
		var x := randf() * 256; var y := randf() * 256; var r := 6 + randf() * 26
		var c := rgba(140, 200, 230, 0.04 + randf() * 0.08); var lw := 1 + randf() * 1.5
		var rot := randf() * 3
		var pts := PackedVector2Array()
		for k in 40:
			var a := TAU * k / 40
			pts.append(Vector2(x, y) + Vector2(cos(a) * r, sin(a) * r * 0.6).rotated(rot))
		g.stroke(pts, c, lw, true)
	return g.tex

# Neon sign icons, as canvas paths (s = scale; centred on the origin).
static func _icon(p: Path, icon: String, s: float) -> bool:
	match icon:
		"cup":
			p.move_to(-0.5 * s, -0.3 * s); p.line_to(-0.4 * s, 0.45 * s); p.line_to(0.35 * s, 0.45 * s); p.line_to(0.45 * s, -0.3 * s); p.close()
			p.move_to(0.45 * s, -0.15 * s); p.arc(0.55 * s, 0.05 * s, 0.18 * s, -PI / 2, PI / 2)
			p.move_to(-0.2 * s, -0.5 * s); p.quad(-0.05 * s, -0.7 * s, -0.2 * s, -0.9 * s); p.move_to(0.1 * s, -0.5 * s); p.quad(0.25 * s, -0.7 * s, 0.1 * s, -0.9 * s)
		"glass":
			p.move_to(-0.55 * s, -0.6 * s); p.line_to(0.55 * s, -0.6 * s); p.line_to(0, 0.05 * s); p.close(); p.move_to(0, 0.05 * s); p.line_to(0, 0.6 * s); p.move_to(-0.3 * s, 0.6 * s); p.line_to(0.3 * s, 0.6 * s)
			p.move_to(0.25 * s, -0.6 * s); p.line_to(0.55 * s, -0.95 * s)
		"cone":
			p.move_to(-0.35 * s, -0.1 * s); p.line_to(0, 0.8 * s); p.line_to(0.35 * s, -0.1 * s); p.move_to(0.38 * s, -0.15 * s); p.arc(0, -0.15 * s, 0.38 * s, 0, PI, true); p.move_to(0.3 * s, -0.5 * s); p.arc(0, -0.5 * s, 0.3 * s, 0, PI, true)
		"star":
			for i in 11:
				var a := -PI / 2 + i * PI / 5; var r := (0.38 if i % 2 else 0.9) * s
				if i: p.line_to(cos(a) * r, sin(a) * r)
				else: p.move_to(cos(a) * r, sin(a) * r)
		"heart":
			p.move_to(0, 0.7 * s); p.bezier(-1.1 * s, -0.1 * s, -0.5 * s, -0.9 * s, 0, -0.35 * s); p.bezier(0.5 * s, -0.9 * s, 1.1 * s, -0.1 * s, 0, 0.7 * s)
		"bolt":
			p.move_to(0.2 * s, -0.9 * s); p.line_to(-0.35 * s, 0.1 * s); p.line_to(0.05 * s, 0.1 * s); p.line_to(-0.2 * s, 0.9 * s); p.line_to(0.4 * s, -0.2 * s); p.line_to(0, -0.2 * s); p.close()
		"note":
			p.move_to(-0.2 * s, 0.5 * s); p.arc(-0.35 * s, 0.5 * s, 0.17 * s, 0, TAU); p.move_to(-0.18 * s, 0.5 * s); p.line_to(-0.18 * s, -0.7 * s); p.line_to(0.45 * s, -0.85 * s); p.line_to(0.45 * s, 0.35 * s); p.move_to(0.45 * s, 0.35 * s); p.arc(0.3 * s, 0.35 * s, 0.16 * s, 0, TAU)
		"fork":
			for x in [-0.25, 0.0, 0.25]:
				p.move_to(x * s, -0.9 * s); p.line_to(x * s, -0.35 * s)
			p.move_to(-0.25 * s, -0.35 * s); p.quad(0, -0.1 * s, 0.25 * s, -0.35 * s); p.move_to(0, -0.2 * s); p.line_to(0, 0.9 * s)
		"eye":
			p.move_to(-0.9 * s, 0); p.quad(0, -0.75 * s, 0.9 * s, 0); p.quad(0, 0.75 * s, -0.9 * s, 0); p.move_to(0.28 * s, 0); p.arc(0, 0, 0.28 * s, 0, TAU)
		"diamond":
			p.move_to(-0.7 * s, -0.25 * s); p.line_to(-0.35 * s, -0.7 * s); p.line_to(0.35 * s, -0.7 * s); p.line_to(0.7 * s, -0.25 * s); p.line_to(0, 0.8 * s); p.close(); p.move_to(-0.7 * s, -0.25 * s); p.line_to(0.7 * s, -0.25 * s)
		_: return false
	return true

## Neon sign: glowing tube lettering on a dark backing, with an optional icon. Drawn as bright
## cores with coloured halos, so with bloom it reads as real neon.
## opts: font (NEON_FONTS[0]), icon (null or a name), w (768), h (192), frame (true).
## (768 x 192 is plenty for a sign 6 m wide seen from the corridor; 1024 x 256 cost ~45 MB more
## over the ~570 signs, P8. Every size in the drawing scales with h.)
static func neonSignTexture(text: String, color: String, opts: Dictionary = {}) -> Texture2D:
	var t := _t0()
	var fam: String = opts.get("font", NEON_FONTS[0])
	var icon = opts.get("icon", null)
	var w: int = opts.get("w", 768); var h: int = opts.get("h", 192)
	var frame: bool = opts.get("frame", true)
	var key := "neon|%s|%s|%s|%s|%d|%d|%s" % [text, color, fam, icon, w, h, frame]
	if _cache.has(key): return _cache[key]
	var g := Canvas.new(w, h, rgba(6, 6, 10))
	g.compress = true; g.shrink = 2
	_cache[key] = g.tex
	g.rect(0, 0, w, h, rgba(6, 6, 10))
	var halo := g.new_layer(); var core := g.new_layer()
	_neonDraw(halo, core, text, color, fam, icon, w, h, frame, 0.0, 0.0)
	_neonComposite(g, h)
	_t1(t)
	return g.tex

## The halo and core strokes of one sign, its top-left corner at (ox, oy).
static func _neonDraw(halo: Canvas, core: Canvas, text: String, color: String, fam: String, icon, w: int, h: int, frame: bool, ox: float, oy: float) -> void:
	var white := "#fff8f0"
	var f := font(fam)
	core.alpha = 1.0
	var iconW := h * 0.75 if icon != null else 0.0
	var size := roundi(h * (0.42 if fam.contains("Monoton") else 0.56))
	var mf := mfont(f)
	while mf.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > w - iconW - h * 0.4 and size > 12: size -= 2
	var tw := mf.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x0 := (w - (tw + iconW)) / 2.0
	if frame:
		var pf := Path.new(); var p := h * 0.08
		pf.round_rect(ox + p, oy + p, w - 2 * p, h - 2 * p, h * 0.12)
		pf.done()
		halo.stroke_path(pf, color, h * 0.03); core.stroke_path(pf, white, h * 0.012)
	if icon != null:
		var pi := Path.new()
		pi.xf = Transform2D(0.0, Vector2(ox + x0 + iconW * 0.45, oy + h / 2.0))
		if _icon(pi, icon, h * 0.28):
			pi.done()
			halo.stroke_path(pi, color, h * 0.045); core.stroke_path(pi, white, h * 0.018)
	halo.text(text, f, size, ox + x0 + iconW, oy + h * 0.54, color, "left", "middle", -1, maxf(3, size * 0.09))
	core.text(text, f, size, ox + x0 + iconW, oy + h * 0.54, white, "left", "middle", -1, maxf(1.5, size * 0.035))
	core.alpha = 0.85
	core.text(text, f, size, ox + x0 + iconW, oy + h * 0.54, white, "left", "middle")
	core.alpha = 1.0

## composite: the halo's two blurred shadows and itself (drawn twice at 0.9), then the core's glow and itself
static func _neonComposite(g: Canvas, h: int) -> void:
	g.layer(0, h * 0.09, 0.9); g.layer(0, h * 0.035, 0.9); g.layer(0, 0.0, 0.99)
	g.layer(1, h * 0.01, 1.0); g.layer(1, 0.0, 1.0)

## Neon signs that never flicker share atlas pages (P3: each sign used to be a texture, a
## material and a draw call of its own). Each sign gets a 768 x 192 cell with a margin all round,
## so the blurred glow of one doesn't reach into its neighbours. Pages live for the session, like
## the other caches: a restart finds its signs already drawn.
class NeonAtlas:
	const CW := 768
	const CH := 192
	# the halo (sigma 0.09 h = 17 px, from a frame 15 px inside the cell) fades out ~37 px past the
	# cell edge, so 2 x 24 px between cells keeps neighbours clean; 48 made each cell 1.69 times
	# the sign (P15). 14 rows keep the page near square: 56 signs, 8 pages instead of 9.
	const PAD := 24
	const COLS := 4
	const ROWS := 14
	var g: Canvas
	var halo: Canvas
	var core: Canvas
	var n := 0
	var mat: StandardMaterial3D

	func _init() -> void:
		var W := COLS * (CW + 2 * PAD)
		var H := ROWS * (CH + 2 * PAD)
		g = Canvas.new(W, H, Tex.rgba(6, 6, 10))
		g.keep = true
		g.compress = true; g.shrink = 2
		g.rect(0, 0, W, H, Tex.rgba(6, 6, 10))
		halo = g.new_layer(); core = g.new_layer()
		Tex._neonComposite(g, CH)
		mat = Mat.basic({"map": g.tex, "toneMapped": false, "color": Color(1.35, 1.35, 1.35)})

	func full() -> bool: return n >= COLS * ROWS

	## Draws the sign into the next cell; returns its uv rect {u0, u1, v0, v1} (v up, like SignAtlas).
	func add(text: String, color: String, fam: String, icon, frame: bool) -> Dictionary:
		var i := n; n += 1
		var ox := float((i % COLS) * (CW + 2 * PAD) + PAD)
		var oy := float((i / COLS) * (CH + 2 * PAD) + PAD)
		Tex._neonDraw(halo, core, text, color, fam, icon, CW, CH, frame, ox, oy)
		Tex._enqueue(g)
		var W := float(g.w); var H := float(g.h)
		return {"u0": ox / W, "u1": (ox + CW) / W, "v0": 1.0 - (oy + CH) / H, "v1": 1.0 - oy / H}

static var _neonPages: Array = []
static var _neonCells := {}   # sign key -> {mat, uv}
## The atlas cell (and the page's material) for a sign: drawn on first use.
static func neonCell(text: String, color: String, fam: String, icon, frame := true) -> Dictionary:
	var key := "%s|%s|%s|%s|%s" % [text, color, fam, icon, frame]
	if _neonCells.has(key): return _neonCells[key]
	if _neonPages.is_empty() or _neonPages[-1].full(): _neonPages.append(NeonAtlas.new())
	var pg: NeonAtlas = _neonPages[-1]
	var c := {"mat": pg.mat, "uv": pg.add(text, color, fam, icon, frame)}
	_neonCells[key] = c
	return c

## Plain (unlit) store names share one atlas canvas per floor to keep textures and draw calls down.
class SignAtlas:
	var cols: int
	var rows: int
	var cw: int
	var ch: int
	var n := 0
	var g: Canvas
	var tex: Texture2D

	func _init(cols_: int = 4, rows_: int = 32, cw_: int = 512, ch_: int = 64) -> void:
		cols = cols_; rows = rows_; cw = cw_; ch = ch_
		g = Canvas.new(cols * cw, rows * ch, "#18181a")
		g.keep = true
		g.compress = true; g.shrink = 2
		g.rect(0, 0, cols * cw, rows * ch, "#18181a")
		tex = g.tex

	## Returns {u0, u1, v0, v1} (Three's UV convention, v up).
	var _byText := {}   # text -> uv rect: names repeat across floors, so one cell per name

	func add(text: String) -> Dictionary:
		# a floor asks for 154-176 signs; drawing each in its own cell overran the 128 cells and
		# the wrap redrew early cells, so signs showed another shop's name
		if _byText.has(text): return _byText[text]
		if n >= cols * rows: push_warning("SignAtlas full: \"%s\" reuses cell 0" % text)
		var i := n % (cols * rows); n += 1
		Tex.stats.atlasMax = maxi(Tex.stats.get("atlasMax", 0), n)
		var cx := (i % cols) * cw; var cy := (i / cols) * ch
		g.rect(cx, cy, cw, ch, "#18181a")
		g.text(text, Tex.font("Oswald", 600), roundi(ch * 0.62), cx + cw / 2.0, cy + ch * 0.54, "#cfc6b4", "center", "middle", cw - 24)
		Tex._enqueue(g)
		var W := float(cols * cw); var Hh := float(rows * ch)
		var uv := {"u0": cx / W, "u1": (cx + cw) / W, "v0": 1.0 - (cy + ch) / Hh, "v1": 1.0 - cy / Hh}
		_byText[text] = uv
		return uv

# ---- the city ----------------------------------------------------------------------------------
## Building facade: one tile = 8 x 8 window bays (each 3 m wide, 3.5 m tall). Returns a colour map
## and an emissive map (the lit windows). kind 0: glass office, 1: brick flats, 2: concrete offices.
static func facadeTextures(kind: int, seed: int = 1) -> Dictionary:
	var t := _t0()
	var st := [seed * 9301 + 49297]
	var rnd := func() -> float:
		st[0] = (st[0] * 9301 + 49297) % 233280
		return st[0] / 233280.0
	var S := 512; var N := 8; var cw := S / N; var rh := S / N
	var base: String = ["#20262e", "#4a2c24", "#55534e"][kind]
	var g := Canvas.new(S, S, base); var ge := Canvas.new(S, S, "#000")
	g.compress = true; ge.compress = true
	g.rect(0, 0, S, S, base)
	for i in 2500:
		var v: float = rnd.call() * 30 - 15
		g.rect(rnd.call() * S, rnd.call() * S, 2, 2, Color(1, 1, 1, v / 255.0) if v > 0 else Color(0, 0, 0, -v / 255.0))
	if kind == 1:   # brick courses
		for y in range(0, S, 4): g.rect(0, y, S, 1, Color(0, 0, 0, 0.18))
	ge.rect(0, 0, S, S, "#000")
	var warm := ["#ffd9a0", "#ffc37a", "#ffe7c4", "#ffb35c"]; var cool := ["#cfe4ff", "#a9c8ff", "#e8f0ff"]
	var pLit: float = [0.18, 0.3, 0.14][kind]
	for r in N:
		# a whole floor of an office left lit now and then
		var floorLit: bool = kind != 1 and rnd.call() < 0.08
		for k in N:
			var x: float; var y: float; var w: float; var h: float
			if kind == 0: x = k * cw + 3; y = r * rh + 6; w = cw - 6; h = rh - 12
			elif kind == 1: x = k * cw + 18; y = r * rh + 14; w = cw - 36; h = rh - 26
			else: x = k * cw; y = r * rh + 18; w = cw; h = rh - 34
			g.rect(x, y, w, h, "#0d1520" if kind == 0 else "#10141a")
			if kind == 0: g.rect(x, y, w, h * 0.4, rgba(120, 150, 190, 0.12))
			var lit: bool = rnd.call() < 0.8 if floorLit else rnd.call() < pLit
			if lit:
				var col: String
				if kind == 1: col = warm[floori(rnd.call() * warm.size())]
				else:
					var pal: Array = cool if rnd.call() < 0.6 else warm
					col = pal[floori(rnd.call() * 3)]
				var dim: float = 0.35 + rnd.call() * 0.65
				ge.alpha = dim; ge.rect(x + 1, y + 1, w - 2, h - 2, col)
				g.alpha = 0.5 * dim; g.rect(x + 1, y + 1, w - 2, h - 2, col)
				if rnd.call() < 0.5:   # blinds or curtains
					var bh: float = h * (0.2 + rnd.call() * 0.6)
					ge.alpha = 1; ge.rect(x + 1, y + 1, w - 2, bh, Color(0, 0, 0, 0.65))
					if kind != 1:
						var yy := y + 3
						while yy < y + bh:
							ge.rect(x + 1, yy, w - 2, 1, Color(0, 0, 0, 0.5)); yy += 4
				if kind == 1 and rnd.call() < 0.4:
					ge.alpha = 1; ge.rect(x + 1, y + 1, w * 0.3, h - 2, Color(0, 0, 0, 0.55)); ge.rect(x + w * 0.7, y + 1, w * 0.3 - 1, h - 2, Color(0, 0, 0, 0.55))
				ge.alpha = 1; g.alpha = 1
			if kind == 1: g.rect(x - 3, y + h, w + 6, 4, "#8a7a6a"); g.rect(x + w / 2 - 1, y, 2, h, "#3a2a24")
			if kind == 0: g.rect(k * cw, r * rh, 3, rh, "#3a434e"); g.rect(k * cw, r * rh, cw, 6, "#3a434e")
			if kind == 2: g.rect(k * cw, y, 2, h, "#2a2c30")
	_t1(t)
	return {"map": g.tex, "emissiveMap": ge.tex}

## Ground floor shopfronts: one tile = 4 shops of 6 m, 4.5 m tall: shutters, dark windows, a few lit.
static func shopfrontTextures(seed: int = 3) -> Dictionary:
	var t := _t0()
	var st := [seed * 7919 + 13]
	var rnd := func() -> float:
		st[0] = (st[0] * 9301 + 49297) % 233280
		return st[0] / 233280.0
	var W := 1024; var Hh := 192; var sw := W / 4
	var g := Canvas.new(W, Hh, "#2a2826"); var ge := Canvas.new(W, Hh, "#000")
	g.compress = true; ge.compress = true
	g.rect(0, 0, W, Hh, "#2a2826"); ge.rect(0, 0, W, Hh, "#000")
	var glow := ge.new_layer()
	var NAMES := ["PHARMACY", "DELI", "LAUNDRY", "BAR", "BAKERY", "NAILS", "PIZZA", "OPTICIAN", "BOOKS", "FLORIST", "BANK", "NEWS", "DINER", "HOTEL", "GYM", "SHOES", "TAILOR", "CAFÉ", "LIQUOR", "24/7 MARKET", "KEYS", "TATTOO", "RAMEN", "TAXI"]
	var f22 := font("sans-serif", 700); var f30 := f22
	var glows: Array = []   # the emissive names are drawn over their glow after the layer
	for i in 4:
		var x0 := i * sw; var r: float = rnd.call()
		g.rect(x0, 0, sw, 34, "#1a1a1c")   # fascia
		var name: String = NAMES[floori(rnd.call() * NAMES.size())]
		var lit := r < 0.22; var neon := r >= 0.22 and r < 0.42
		g.text(name, f22, 22, x0 + sw / 2.0, 17, "#9a948a")
		if lit or neon:
			var col: String = ["#ff4fa8", "#4fe0ff", "#ffd27a", "#9cff8a", "#ff6a3d"][floori(rnd.call() * 5)]
			glow.text(name, f22, 22, x0 + sw / 2.0, 17, col)
			glows.append([name, x0 + sw / 2.0, col])
		if r > 0.55:   # rolled-down shutter
			for y in range(40, Hh - 4, 6): g.rect(x0 + 8, y, sw - 16, 6, "#5c5e62" if y % 12 else "#46484c")
			if rnd.call() < 0.5:
				g.text(["CLOSED", "NO PARKING", "♥", "TAG"][floori(rnd.call() * 4)], f30, 30, x0 + sw / 2.0, 110, rgba(200, 60, 60, 0.35))
		else:
			g.rect(x0 + 8, 40, sw - 16, Hh - 44, "#0c1016")
			g.rect(x0 + sw * 0.62, 40, 4, Hh - 44, "#30343a")   # door frame
			if lit:
				ge.vgrad(x0 + 10, 42, sw - 20, Hh - 48, 40, Hh, [[0.0, "#7a6a52"], [1.0, "#343c48"]])
				ge.rect(x0 + 10, 42, sw - 20, 8, rgba(255, 248, 230, 0.35))   # ceiling tubes
				for y in range(70, Hh - 10, 26): ge.rect(x0 + 16, y, sw * 0.5, 5, Color(0, 0, 0, 0.5))   # shelves inside
			elif rnd.call() < 0.5:   # a night light at the back
				ge.rect(x0 + 30, 60, 40, 30, rgba(120, 140, 170, 0.25))
		g.rect(x0, 0, 6, Hh, "#3a3a3c")   # pilaster
	# the names' glow (canvas shadowBlur 10), then the names on top. The JS draws each name with its
	# glow in place; here all the glows go in one layer composited at the end (same result: the
	# fascia doesn't overlap what's drawn later)
	if glows.size():
		ge.layer(0, 5.0)
		for gl in glows: ge.text(gl[0], f22, 22, gl[1], 17, gl[2])
	_t1(t)
	return {"map": g.tex, "emissiveMap": ge.tex}

static func asphaltTexture() -> Texture2D:
	var t := _t0()
	var g := Canvas.new(512, 512, "#2a2b2d")
	g.rect(0, 0, 512, 512, "#2a2b2d")
	for i in 14000:
		var v := randf() * 40 - 20
		g.rect(randf() * 512, randf() * 512, 1 + randf() * 2, 1 + randf() * 2, Color(1, 1, 1, v / 300.0) if v > 0 else Color(0, 0, 0, -v / 200.0))
	for i in 6:   # cracks and patches
		var x := randf() * 512; var y := randf() * 512
		var pts := PackedVector2Array([Vector2(x, y)])
		for k in 8:
			x += randf() * 30 - 15; y += randf() * 30 - 15; pts.append(Vector2(x, y))
		g.stroke(pts, Color(0, 0, 0, 0.35), 1)
		g.rect(randf() * 450, randf() * 450, 30 + randf() * 60, 20 + randf() * 40, Color(0, 0, 0, 0.12))
	_t1(t)
	g.tex.set_meta("repeat", true)   # tiles across the surface: Gfx.enhanceMaterials bakes relief for it
	return g.tex

## sidewalk: 1.5 m concrete flags (tile = 6 m)
static func pavingTexture() -> Texture2D:
	var g := Canvas.new(256, 256, "#6e6c68")
	g.rect(0, 0, 256, 256, "#6e6c68")
	for ty in 4:
		for tx in 4:
			var v := floorf(randf() * 14 - 7)
			g.rect(tx * 64 + 1, ty * 64 + 1, 62, 62, rgba(110 + v, 108 + v, 104 + v))
			for i in 60: g.rect(tx * 64 + randf() * 62, ty * 64 + randf() * 62, 2, 2, Color(0, 0, 0, randf() * 0.12))
	g.tex.set_meta("repeat", true)   # tiles across the surface: Gfx.enhanceMaterials bakes relief for it
	return g.tex

static func grassTexture() -> Texture2D:
	var g := Canvas.new(256, 256, "#2f4626")
	g.rect(0, 0, 256, 256, "#2f4626")
	for i in 6000:
		g.rect(randf() * 256, randf() * 256, 1, 2 + randf() * 3, rgba(80, 115, 55, 0.5) if randf() < 0.5 else rgba(18, 32, 14, 0.5))
	g.tex.set_meta("repeat", true)   # tiles across the surface: Gfx.enhanceMaterials bakes relief for it
	return g.tex
