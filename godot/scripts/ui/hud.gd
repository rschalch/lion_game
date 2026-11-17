class_name Hud
extends CanvasLayer
## Port of src/hud.js + the DOM of index.html + style.css, built from Controls.
## Same methods as the JS Hud, except: JS show(id, on) is showEl(id, on) (`show` is a native
## CanvasLayer method). Additions for what main.js did directly on the DOM:
##   setEnd(title, html, showRetry)  (#endTitle, #endText, #retryBtn)
##   onStart / onResume / onRetry / onRestart: Callables for #startBtn, #resumeBtn and clicks on the
##   pause screen, #retryBtn, #restartBtn and #againBtn.
## Text that the JS put in innerHTML (<b>, <i>, <br>, <small>, <kbd>) is rendered with RichTextLabels.

# Floor plans are pre-rendered at MAP_K px per metre. The minimap shows ~170 m around you;
# M cycles minimap -> whole floor -> off.
const MAP_K := 2
const MINI := 240
const MINI_SPAN := 170.0
var SPAN: float = C.XMAX - C.XMIN + 4

# style.css :root
const INK := Color("#e8ecf3")
const DIM := Color("#8a93a6")
const ACCENT := Color("#ffb347")
const DANGER := Color("#ff4a3a")
const PANEL := Color(8 / 255.0, 11 / 255.0, 18 / 255.0, 0.82)
const LINE := Color(1, 1, 1, 0.12)

var onStart: Callable
var onResume: Callable
var onRetry: Callable
var onRestart: Callable
var onSave: Callable            # -> String: what to show under the pause buttons
var onLoad: Callable
var settings: Settings          # set by main; the settings screen reads and changes it
var _settingsFrom := "intro"

var el := {} # id -> Control (hud, objective, prompt, ..., intro, pause, end, console)
var subQueue: Array = []
var subT := 0.0
var speak := Callable() # (who, text) -> seconds spoken (AudioEngine.speak), set by main
var stopSpeech := Callable()
var floorMaps: Array = [] # ImageTexture per floor (JS: canvases)
var showMap := true
var mapMode := "mini"
var gf := 0
var consoleActions: Callable
var consoleOpen: bool:
	get: return el.has("console") and el.console.visible
var puzzle: PuzzlePanel          # the escape puzzles' panel (scripts/ui/puzzle_panel.gd)
var puzzleOpen: bool:
	get: return puzzle != null and puzzle.visible

var _obj = null
var _prompt = null
var _inv = null
var _floor = null
var _f := 0
var _view := {}
var _mapState := {}
var _fonts := {}
var _anim := {"pulse": 99.0, "toast": 99.0, "flash": 99.0, "promptA": 0.0, "promptT": 0.0, "danger": 0.0, "dangerT": 0.0, "stam": 1.0, "batt": 1.0, "stamT": 1.0, "battT": 1.0}
var _flashColor := Color(160 / 255.0, 0, 0, 0.85)
var _grainMat: ShaderMaterial
var _cons := {}
var _battLow := false
var _fitList: Array = []

# ---------------------------------------------------------------- fonts
## fam: "inter" | "oswald" | "mono"; ls: letter-spacing in px
func _font(fam: String, w := 400, ls := 0.0, italic := false) -> Font:
	var key := "%s/%d/%.1f/%s" % [fam, w, ls, italic]
	if _fonts.has(key): return _fonts[key]
	var fv := FontVariation.new()
	if fam == "mono":
		var sf := SystemFont.new(); sf.font_names = PackedStringArray(["Menlo", "SF Mono", "Monaco", "Consolas", "DejaVu Sans Mono", "monospace"])
		sf.font_weight = w
		fv.base_font = sf
		if w >= 600: fv.variation_embolden = 0.5 if w < 700 else 0.8 # SystemFont may not find a bold face
	else:
		var path := "res://assets/fonts/Inter.ttf" if fam == "inter" else "res://assets/fonts/Oswald[wght].ttf"
		var base = load(path) if ResourceLoader.exists(path) else null
		if base == null:
			var sf := SystemFont.new(); sf.font_names = PackedStringArray(["Inter", "Helvetica Neue", "Arial", "sans-serif"]); base = sf
		fv.base_font = base
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): w}
	if italic: fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
	fv.spacing_glyph = int(round(ls))
	_fonts[key] = fv
	return fv

func _label(parent: Node, text: String, font: Font, size: int, color: Color, upper := false) -> Label:
	var l := Label.new(); l.text = text; l.uppercase = upper
	l.add_theme_font_override("font", font); l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent: parent.add_child(l)
	return l

func _sb(bg: Color, radius := 0, border := Color(0, 0, 0, 0), bw := 0, padX := 0.0, padY := 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = bg
	s.set_corner_radius_all(radius)
	if bw > 0: s.border_color = border; s.set_border_width_all(bw)
	s.content_margin_left = padX; s.content_margin_right = padX; s.content_margin_top = padY; s.content_margin_bottom = padY
	s.anti_aliasing = true
	return s

## a RichTextLabel for innerHTML text. st: {font, size, color, wrap, center, line, tags: {b: {...}, i: ..., kbd: ...}}
func _rtl(parent: Node, st: Dictionary) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.fit_content = true; r.scroll_active = false; r.bbcode_enabled = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if st.get("wrap", true) else TextServer.AUTOWRAP_OFF
	r.add_theme_font_override("normal_font", st.font); r.add_theme_font_size_override("normal_font_size", st.size)
	r.add_theme_color_override("default_color", st.color)
	r.add_theme_constant_override("line_separation", st.get("line", 0))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_meta("st", st)
	if parent: parent.add_child(r)
	return r

static var _tagRe: RegEx
## Render a small subset of HTML (b, i, small, kbd, span, br, entities) into a RichTextLabel.
func _html(r: RichTextLabel, html: String) -> void:
	var st: Dictionary = r.get_meta("st")
	if _tagRe == null: _tagRe = RegEx.create_from_string("<(/?)([a-zA-Z0-9]+)[^>]*>")
	r.clear()
	if st.get("center", false): r.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	var tags: Dictionary = st.get("tags", {})
	var stack: Array = [] # [tag, pushes, upper]
	var pos := 0
	var upper: bool = st.get("upper", false)
	for m in _tagRe.search_all(html):
		_text(r, html.substr(pos, m.get_start() - pos), upper)
		pos = m.get_end()
		var tag := m.get_string(2).to_lower()
		if tag == "br": r.newline(); continue
		if m.get_string(1) == "/":
			if tag == "kbd": _text(r, " ", false)
			for k in range(stack.size() - 1, -1, -1):
				if stack[k][0] == tag:
					while stack.size() > k:
						var e = stack.pop_back()
						for _p in e[1]: r.pop()
						upper = e[2]
					break
			continue
		var s: Dictionary = tags.get(tag, {})
		var n := 0
		var size: int = s.get("size", st.size)
		if tag == "small" and not s.has("size"): size = int(round(st.size * 0.83))
		if s.has("font") or tag in ["b", "i", "small"]:
			var f: Font = s.get("font", _font("inter", 700) if tag == "b" else (_font("inter", 400, 0, true) if tag == "i" else st.font))
			r.push_font(f, size); n += 1
		if s.has("color"): r.push_color(s.color); n += 1
		if s.has("bg"): r.push_bgcolor(s.bg); n += 1
		stack.append([tag, n, upper])
		if s.get("upper", false): upper = true
		if s.has("pre"): _text(r, s.pre, upper)
	_text(r, html.substr(pos), upper)
	while stack.size():
		var e = stack.pop_back()
		for _p in e[1]: r.pop()

func _text(r: RichTextLabel, t: String, upper: bool) -> void:
	if t.is_empty(): return
	t = t.replace("&nbsp;", " ").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")
	r.add_text(t.to_upper() if upper else t)

func _kbd() -> Dictionary: # kbd { font: 600 11px Inter; border; background: rgba(255,255,255,0.08) }
	return {"font": _font("inter", 600), "size": 11, "bg": Color(1, 1, 1, 0.14), "pre": " "}

static func _strip(html: String) -> String:
	var re := RegEx.create_from_string("<[^>]*>")
	return re.sub(html, "", true).replace("&nbsp;", " ")

func _anchor(c: Control, ax: float, ay: float, ox: float, oy: float, gx := Control.GROW_DIRECTION_END, gy := Control.GROW_DIRECTION_END) -> void:
	c.anchor_left = ax; c.anchor_right = ax; c.anchor_top = ay; c.anchor_bottom = ay
	c.offset_left = ox; c.offset_right = ox; c.offset_top = oy; c.offset_bottom = oy
	c.grow_horizontal = gx; c.grow_vertical = gy
	c.set_meta("o", Vector2(ox, oy))
	_fitList.append(c)

## size an anchored control to its minimum size, growing the way CSS would place it
func _fit(c: Control) -> void:
	var m := c.get_combined_minimum_size(); var o: Vector2 = c.get_meta("o")
	match c.grow_horizontal:
		Control.GROW_DIRECTION_BEGIN: c.offset_right = o.x; c.offset_left = o.x - m.x
		Control.GROW_DIRECTION_END: c.offset_left = o.x; c.offset_right = o.x + m.x
		_: c.offset_left = o.x - m.x / 2.0; c.offset_right = o.x + m.x / 2.0
	var oy: float = o.y + c.get_meta("dy", 0.0)
	match c.grow_vertical:
		Control.GROW_DIRECTION_BEGIN: c.offset_bottom = oy; c.offset_top = oy - m.y
		Control.GROW_DIRECTION_END: c.offset_top = oy; c.offset_bottom = oy + m.y
		_: c.offset_top = oy - m.y / 2.0; c.offset_bottom = oy + m.y / 2.0

func _full(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT); c.offset_left = 0; c.offset_top = 0; c.offset_right = 0; c.offset_bottom = 0

# ---------------------------------------------------------------- shaders
const GRAD_SHADER := """shader_type canvas_item;
// CSS radial-gradient(ellipse at center, c0 s0, c1 s1): farthest-corner ellipse, premultiplied interpolation
uniform vec4 c0; uniform vec4 c1; uniform float s0 = 0.0; uniform float s1 = 1.0;
void fragment() {
	float d = length((UV - 0.5) * 2.0) / sqrt(2.0);
	float t = clamp((d - s0) / max(1e-4, s1 - s0), 0.0, 1.0);
	vec4 a = vec4(c0.rgb * c0.a, c0.a), b = vec4(c1.rgb * c1.a, c1.a);
	vec4 m = mix(a, b, t);
	COLOR = vec4(m.a > 0.0 ? m.rgb / m.a : vec3(0.0), m.a * COLOR.a);
}"""
const GRAIN_SHADER := """shader_type canvas_item;
// #grain: 192x108 random grey pixels, opacity 0.07, mix-blend-mode: overlay
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed) * 43758.5453); }
void fragment() {
	float n = hash(floor(SCREEN_UV * vec2(192.0, 108.0)));
	vec3 b = texture(screen_tex, SCREEN_UV).rgb;
	vec3 o = mix(2.0 * b * n, 1.0 - 2.0 * (1.0 - b) * (1.0 - n), step(0.5, b));
	COLOR = vec4(mix(b, o, 0.07), 1.0);
}"""

func _grad(parent: Node, c0: Color, c1: Color, s0: float, s1: float) -> ColorRect:
	var r := ColorRect.new(); _full(r); r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new(); sh.code = GRAD_SHADER
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("c0", c0); m.set_shader_parameter("c1", c1)
	m.set_shader_parameter("s0", s0); m.set_shader_parameter("s1", s1)
	r.material = m
	parent.add_child(r)
	return r

# ---------------------------------------------------------------- build (index.html)
func _init() -> void:
	name = "Hud"
	layer = 10
	_build()

func _build() -> void:
	el.danger = _grad(self, Color(120 / 255.0, 0, 0, 0), Color(150 / 255.0, 0, 0, 0.9), 0.35, 1.0)
	el.danger.modulate.a = 0.0
	el.vignette = _grad(self, Color(0, 0, 0, 0), Color(0, 0, 0, 0.75), 0.45, 1.0)
	var g := ColorRect.new(); _full(g); g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gs := Shader.new(); gs.code = GRAIN_SHADER
	_grainMat = ShaderMaterial.new(); _grainMat.shader = gs; g.material = _grainMat
	add_child(g); el.grain = g
	g.visible = false   # film grain: off unless turned on in Settings
	var fl := ColorRect.new(); _full(fl); fl.mouse_filter = Control.MOUSE_FILTER_IGNORE; fl.color = _flashColor; fl.modulate.a = 0.0
	add_child(fl); el.flash = fl

	var hud := Control.new(); _full(hud); hud.mouse_filter = Control.MOUSE_FILTER_IGNORE; hud.visible = false
	add_child(hud); el.hud = hud
	_buildHud(hud)
	_buildConsole()
	puzzle = PuzzlePanel.new(self); add_child(puzzle)
	_buildScreens()

func _buildHud(hud: Control) -> void:
	# #objective (+ the pulse ring behind it)
	var ring := Panel.new(); ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rs := StyleBoxFlat.new(); rs.draw_center = false; rs.set_corner_radius_all(3); rs.border_color = Color(1, 179 / 255.0, 71 / 255.0, 0)
	ring.add_theme_stylebox_override("panel", rs); ring.set_meta("sb", rs)
	hud.add_child(ring); el.pulse = ring
	var obj := PanelContainer.new(); obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var os := _sb(PANEL, 3, Color(), 0, 12, 8); os.border_color = ACCENT; os.border_width_left = 3
	obj.add_theme_stylebox_override("panel", os)
	obj.position = Vector2(20, 18); obj.visible = false
	var ov := VBoxContainer.new(); ov.add_theme_constant_override("separation", 2); obj.add_child(ov)
	_label(ov, "OBJECTIVE", _font("oswald", 600, 1.8), 10, ACCENT)
	el.objText = _rtl(ov, {"font": _font("inter"), "size": 14, "color": INK, "line": 4})
	hud.add_child(obj); el.objective = obj
	obj.resized.connect(func(): ring.position = obj.position; ring.size = obj.size)

	# #map (+ #floor under it)
	var mapBox := Panel.new(); mapBox.mouse_filter = Control.MOUSE_FILTER_IGNORE; mapBox.visible = false
	var mb := StyleBoxFlat.new(); mb.draw_center = false; mb.border_color = LINE; mb.set_border_width_all(1); mb.set_corner_radius_all(3); mb.set_expand_margin_all(1)
	mb.shadow_color = Color(0, 0, 0, 0.8); mb.shadow_size = 0
	mapBox.add_theme_stylebox_override("panel", mb); mapBox.set_meta("sb", mb)
	hud.add_child(mapBox); el.mapBox = mapBox
	var map := MapView.new(); map.hud = self; map.mouse_filter = Control.MOUSE_FILTER_IGNORE; map.clip_contents = true
	hud.add_child(map); el.map = map; map.visible = false
	var floorL := _label(hud, "", _font("oswald", 600, 1.95), 13, DIM, true)
	_anchor(floorL, 1, 0, -18, 266, Control.GROW_DIRECTION_BEGIN); el.floor = floorL

	# #crosshair
	var ch := Panel.new(); ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.55), 2))
	_anchor(ch, 0.5, 0.5, -2, -2); ch.custom_minimum_size = Vector2(4, 4); ch.size = Vector2(4, 4)
	hud.add_child(ch); el.crosshair = ch

	# #prompt
	var pr := PanelContainer.new(); pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pr.add_theme_stylebox_override("panel", _sb(PANEL, 3, Color(), 0, 14, 7))
	el.promptText = _rtl(pr, {"font": _font("inter"), "size": 15, "color": INK, "wrap": false, "tags": {"kbd": _kbd()}})
	_anchor(pr, 0.5, 0.58, 0, 0, Control.GROW_DIRECTION_BOTH)
	pr.modulate.a = 0.0
	hud.add_child(pr); el.prompt = pr

	# #subs
	var subs := VBoxContainer.new(); subs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchor(subs, 0.5, 1, 0, -96, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	hud.add_child(subs); el.subs = subs
	var sr := _rtl(subs, {"font": _font("inter"), "size": 17, "color": INK, "center": true, "line": 7})
	sr.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	sr.add_theme_constant_override("shadow_offset_y", 1); sr.add_theme_constant_override("shadow_offset_x", 0)
	sr.add_theme_constant_override("shadow_outline_size", 6)
	el.subsText = sr

	# #toast
	var toast := _label(hud, "", _font("oswald", 600, 1.3), 13, ACCENT, true)
	_anchor(toast, 0.5, 0.66, 0, 0, Control.GROW_DIRECTION_BOTH)
	toast.modulate.a = 0.0; el.toast = toast

	# #timer
	var tm := _label(hud, "", _font("oswald", 700, 2.64), 22, Color("#ffd27a"))
	tm.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9)); tm.add_theme_constant_override("shadow_outline_size", 8)
	_anchor(tm, 0.5, 0, 0, 18, Control.GROW_DIRECTION_BOTH)
	tm.modulate.a = 0.0; el.timer = tm

	# #bottom: meters + inventory
	var bottom := HBoxContainer.new(); bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_theme_constant_override("separation", 18)
	_anchor(bottom, 0, 1, 20, -18, Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BEGIN)
	hud.add_child(bottom); el.bottom = bottom
	for m in [["Stamina", "stamina"], ["Flashlight", "battery"]]:
		var mv := VBoxContainer.new(); mv.add_theme_constant_override("separation", 4); mv.size_flags_vertical = Control.SIZE_SHRINK_END
		bottom.add_child(mv)
		_label(mv, m[0], _font("oswald", 500, 1.6), 10, DIM, true)
		var bar := Panel.new(); bar.custom_minimum_size = Vector2(130, 5); bar.clip_contents = true
		bar.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.12), 3)); mv.add_child(bar)
		var fill := Panel.new(); fill.size = Vector2(130, 5); fill.add_theme_stylebox_override("panel", _sb(Color("#dfe6f2"), 3))
		bar.add_child(fill); el[m[1]] = fill
	var inv := PanelContainer.new(); inv.size_flags_vertical = Control.SIZE_SHRINK_END
	inv.add_theme_stylebox_override("panel", _sb(PANEL, 3, Color(), 0, 10, 5))
	el.invText = _rtl(inv, {"font": _font("inter"), "size": 13, "color": Color("#cfd6e4"), "wrap": false,
		"tags": {"b": {"font": _font("oswald", 600, 1.4), "size": 10, "color": DIM, "upper": true}, "small": {"size": 11}}})
	bottom.add_child(inv); el.inventory = inv

	# #mode
	var mode := _label(hud, "", _font("oswald", 500, 1.6), 10, DIM)
	_anchor(mode, 1, 1, -18, -18, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BEGIN); el.mode = mode
	# #debug
	var dbg := _label(hud, "", _font("mono"), 11, Color("#99ffee"))
	dbg.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9)); dbg.add_theme_constant_override("shadow_outline_size", 4)
	dbg.position = Vector2(20, 120); el.debug = dbg

# ---------------------------------------------------------------- #console
const CON_BLUE := Color(90 / 255.0, 180 / 255.0, 1.0)
func _conButton(parent: Node, id: String) -> Button:
	var b := Button.new(); b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _font("mono", 600, 0.72)); b.add_theme_font_size_override("font_size", 12)
	for s in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(s, _sb(Color(60 / 255.0, 150 / 255.0, 1, 0.15), 3, Color(CON_BLUE, 0.4), 1, 10, 6))
	b.add_theme_color_override("font_color", Color("#cfe9ff"))
	b.pressed.connect(func(): if consoleActions.is_valid(): consoleActions.call(id))
	parent.add_child(b)
	_cons[id] = b
	return b

func _conState(b: Button, enabled: bool, on := false) -> void:
	b.disabled = not enabled
	var bg := Color(80 / 255.0, 1, 150 / 255.0, 0.2) if on else Color(60 / 255.0, 150 / 255.0, 1, 0.15)
	var bc := Color(80 / 255.0, 1, 150 / 255.0, 0.6) if on else Color(CON_BLUE, 0.4)
	var fc := Color("#c9ffdd") if on else Color("#cfe9ff")
	for s in ["normal", "pressed", "disabled"]:
		var sb := _sb(bg, 3, bc, 1, 10, 6)
		b.add_theme_stylebox_override(s, sb)
	var hv := _sb(Color(bg.r * 1.1, bg.g * 1.1, bg.b * 1.1, bg.a), 3, bc, 1, 10, 6) # filter: brightness(1.1)
	b.add_theme_stylebox_override("hover", hv)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]: b.add_theme_color_override(k, fc)
	b.add_theme_color_override("font_disabled_color", fc)
	b.modulate.a = 0.35 if b.disabled else 1.0
	b.mouse_default_cursor_shape = Control.CURSOR_ARROW if b.disabled else Control.CURSOR_POINTING_HAND

func _buildConsole() -> void:
	var root := Control.new(); _full(root); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.visible = false
	add_child(root); el.console = root
	var p := PanelContainer.new()
	var ps := _sb(Color(3 / 255.0, 14 / 255.0, 22 / 255.0, 0.94), 4, Color(CON_BLUE, 0.35), 1, 20, 18)
	ps.shadow_color = Color(40 / 255.0, 140 / 255.0, 1, 0.15); ps.shadow_size = 30
	p.add_theme_stylebox_override("panel", ps)
	_anchor(p, 0.5, 0.5, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	root.add_child(p); _cons.panel = p
	var mono := _font("mono"); var monoB := _font("mono", 700)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 0); p.add_child(v)
	# .c-head
	var headP := PanelContainer.new()
	var hs := StyleBoxFlat.new(); hs.bg_color = Color(0, 0, 0, 0); hs.border_color = Color(CON_BLUE, 0.25); hs.border_width_bottom = 1; hs.content_margin_bottom = 10
	headP.add_theme_stylebox_override("panel", hs); v.add_child(headP)
	var head := HBoxContainer.new(); headP.add_child(head)
	var ht := _rtl(head, {"font": _font("mono", 400, 0.78), "size": 13, "color": Color("#bfe3ff"), "wrap": false, "tags": {"b": {"font": _font("mono", 700, 0.78)}}})
	_html(ht, "<b>HALVORSEN GALLERIA</b> — OPERATIONS CONSOLE")
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; head.add_child(sp)
	_cons.status = _label(head, "", _font("mono", 400, 0.78), 13, Color("#6dff9a"))
	var gap := Control.new(); gap.custom_minimum_size.y = 12; v.add_child(gap)
	# .c-grid
	var grid := GridContainer.new(); grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12); grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid); _cons.grid = grid
	var pst := {"font": _font("mono"), "size": 12, "color": Color("#9cc6e6"), "line": 5, "tags": {"b": {"font": monoB}}}
	var floors := range(C.FLOORS)
	for sec in [["cams", "Security cameras"], ["pa", "Public address"], ["light", "Floor lights"], ["elev", "Elevator"], ["hatch", "Roof hatch"], ["radio", "Emergency radio"]]:
		var s := PanelContainer.new(); s.size_flags_vertical = Control.SIZE_FILL; s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.custom_minimum_size.x = 240
		s.add_theme_stylebox_override("panel", _sb(Color(0, 0, 0, 0), 3, Color(CON_BLUE, 0.18), 1, 12, 10))
		grid.add_child(s)
		var sv := VBoxContainer.new(); sv.add_theme_constant_override("separation", 0); s.add_child(sv)
		_label(sv, sec[1], _font("oswald", 600, 1.92), 12, Color("#8fd0ff"), true)
		var g6 := Control.new(); g6.custom_minimum_size.y = 6; sv.add_child(g6)
		var pt := _rtl(sv, pst); _cons["p_" + sec[0]] = pt
		var g8 := Control.new(); g8.custom_minimum_size.y = 8; sv.add_child(g8)
		match sec[0]:
			"cams":
				var row := HBoxContainer.new(); sv.add_child(row); _conButton(row, "cams").text = "SCAN CAMERAS"
				var g2 := Control.new(); g2.custom_minimum_size.y = 8; sv.add_child(g2)
				var d := _rtl(sv, {"font": _font("mono"), "size": 12, "color": Color("#ffd27a"), "line": 5, "tags": {"b": {"font": monoB}}})
				_cons.camInfo = d
			"pa", "light":
				var row := HFlowContainer.new(); row.add_theme_constant_override("h_separation", 4); row.add_theme_constant_override("v_separation", 4)
				sv.add_child(row)
				for f in floors: _conButton(row, sec[0] + str(f)).text = C.FLOOR_SHORT[f]
			_:
				var row := HBoxContainer.new(); sv.add_child(row); _conButton(row, sec[0])
	# .c-foot
	var g12 := Control.new(); g12.custom_minimum_size.y = 12; v.add_child(g12)
	var foot := _rtl(v, {"font": _font("mono"), "size": 11, "color": Color("#6f9bbd"), "wrap": false, "tags": {"kbd": _kbd()}})
	_html(foot, "Press <kbd>E</kbd> or <kbd>Esc</kbd> to step away. The lion doesn't wait while you read.")

# ---------------------------------------------------------------- screens (#intro, #pause, #end)
func _button(parent: Node, text: String, ghost: bool, cb: Callable) -> Button:
	var b := Button.new(); b.text = text.to_upper(); b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _font("oswald", 600, 2.1)); b.add_theme_font_size_override("font_size", 15)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := Color(0, 0, 0, 0) if ghost else ACCENT
	var fc := DIM if ghost else Color("#1a1206")
	var n := _sb(bg, 3, LINE if ghost else Color(0, 0, 0, 0), 1 if ghost else 0, 26, 12)
	var h := _sb(Color(minf(1, bg.r * 1.1), minf(1, bg.g * 1.1), minf(1, bg.b * 1.1), bg.a), 3, LINE if ghost else Color(0, 0, 0, 0), 1 if ghost else 0, 26, 12)
	b.add_theme_stylebox_override("normal", n); b.add_theme_stylebox_override("pressed", h); b.add_theme_stylebox_override("hover", h)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]: b.add_theme_color_override(k, Color(minf(1, fc.r * 1.1), minf(1, fc.g * 1.1), minf(1, fc.b * 1.1)) if k == "font_hover_color" else fc)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

## "Quit game" closes the app; a browser tab can't close itself, so the web export has no button.
func _quitButton(row: Node) -> void:
	if OS.has_feature("web"): return
	_button(row, "Quit game", true, func(): get_tree().quit())

func _screen(id: String, small: bool) -> VBoxContainer:
	var s := _grad(self, Color(5 / 255.0, 8 / 255.0, 16 / 255.0, 0.72), Color(0, 0, 0, 0.94), 0.0, 1.0)
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	el[id] = s
	var cc := CenterContainer.new(); _full(cc); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE; s.add_child(cc)
	var card := PanelContainer.new()
	var cs := _sb(Color(10 / 255.0, 13 / 255.0, 20 / 255.0, 0.9), 6, LINE, 1, 34, 30)
	cs.shadow_color = Color(0, 0, 0, 0.6); cs.shadow_size = 40; cs.shadow_offset = Vector2(0, 30)
	card.add_theme_stylebox_override("panel", cs)
	card.custom_minimum_size.x = 460 if small else 640
	card.set_meta("small", small)
	card.mouse_filter = Control.MOUSE_FILTER_PASS # clicks on the pause card resume, like the JS
	# .card { max-height: 100%; overflow: auto }
	var sc := ScrollContainer.new(); sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	cc.add_child(sc); sc.add_child(card)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 0); card.add_child(v)
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	return v

func _gap(parent: Node, h: float) -> void:
	var c := Control.new(); c.custom_minimum_size.y = h; c.mouse_filter = Control.MOUSE_FILTER_IGNORE; parent.add_child(c)

func _p(parent: Node, html: String, size := 15, color := Color("#c5ccd8"), center := false, line := 9) -> RichTextLabel:
	var r := _rtl(parent, {"font": _font("inter"), "size": size, "color": color, "line": line, "center": center, "tags": {"kbd": _kbd()}})
	_html(r, html)
	return r

func _buttons(parent: Node, center: bool) -> HFlowContainer:
	var row := HFlowContainer.new(); row.add_theme_constant_override("h_separation", 8); row.add_theme_constant_override("v_separation", 6)
	if center: row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(row)
	return row

func _buildScreens() -> void:
	var v := _screen("intro", false)
	var h1 := _label(v, "CLOSING TIME", _font("oswald", 700, 4.32), 54, Color("#f4efe6"))
	h1.add_theme_constant_override("line_spacing", -8)
	_gap(v, 6)
	_label(v, "Halvorsen Galleria · Friday, 11:47 PM", _font("oswald", 500, 2.6), 13, ACCENT, true)
	_gap(v, 18)
	_p(v, "Seven floors, fifteen hundred stores, eight department stores on every floor, a car park as big as the mall underneath. And tonight, one special event in the main atrium: <b>WILD NIGHTS — a live exotic animal show</b>.")
	_gap(v, 15)
	_p(v, "You came to return a jacket, sat down in a fitting room… and fell asleep. Now the mall is dark, the shutters are down and your phone has no signal.")
	_gap(v, 15)
	_p(v, "Your phone says 00:07. No one knows you're here.")
	_gap(v, 18)
	var cp := PanelContainer.new(); cp.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.03), 4, Color(), 0, 14, 14)); v.add_child(cp)
	var grid := GridContainer.new(); grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18); grid.add_theme_constant_override("v_separation", 6); cp.add_child(grid)
	for c in ["<kbd>W A S D</kbd> move", "<kbd>Mouse</kbd> look", "<kbd>Shift</kbd> sprint", "<kbd>C</kbd> crouch · <kbd>Space</kbd> jump / climb",
			"<kbd>F</kbd> flashlight", "<kbd>E</kbd> interact · <kbd>R</kbd> climb down", "<kbd>Q</kbd> throw a can (distraction)", "<kbd>V</kbd> camera: 1st / 3rd / top-down",
			"<kbd>G</kbd> throw raw meat (lure)", "<kbd>M</kbd> map", "<kbd>Esc</kbd> pause"]:
		var r := _p(grid, c, 13, Color("#b7bfcc"), false, 2)
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gap(v, 18)
	_p(v, "Your flashlight shows you the way. Running is loud. Crouching behind counters hides you. Play with headphones.", 13, DIM)
	_gap(v, 9)
	var row := _buttons(v, false)
	el.startBtn = _button(row, "Enter the dark", false, func(): if onStart.is_valid(): onStart.call())
	el.continueBtn = _button(row, "Continue saved game", true, func(): if onLoad.is_valid(): onLoad.call())
	_button(row, "Settings", true, func(): openSettings("intro"))
	_quitButton(row)
	_gap(v, 14)
	var cr := _p(v, "Music: Kevin MacLeod (incompetech.com), CC BY 4.0 · Animal recordings: Zagzav12, Wikimedia Commons, CC0 · Footsteps: Red Library (USC Cinema), CC0, and Eelke via freesound.org, CC BY 3.0. Full list in audio/CREDITS.md", 10, Color("#c5ccd8"), false, 3)
	cr.modulate.a = 0.45

	v = _screen("pause", true); el.pause.visible = false
	_label(v, "PAUSED", _font("oswald", 700, 3.4), 34, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gap(v, 10)
	_p(v, "It's still out there.", 15, Color("#c5ccd8"), true)
	_gap(v, 9)
	row = _buttons(v, true)
	el.resumeBtn = _button(row, "Resume", false, func(): if onResume.is_valid(): onResume.call())
	el.saveBtn = _button(row, "Save game", true, func():
		if onSave.is_valid(): _html(el.saveNote, onSave.call()); el.saveNote.visible = true; _fitCard("pause"))
	el.loadBtn = _button(row, "Load saved game", true, func(): if onLoad.is_valid(): onLoad.call())
	el.restartBtn = _button(row, "Restart from the beginning", true, func(): if onRestart.is_valid(): onRestart.call())
	_button(row, "Settings", true, func(): openSettings("pause"))
	_quitButton(row)
	_gap(v, 10)
	el.saveNote = _p(v, "", 13, DIM, true, 3)
	el.saveNote.visible = false
	# a click anywhere on the pause screen resumes (except on restart)
	el.pause.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and onResume.is_valid(): onResume.call())

	v = _screen("end", true); el.end.visible = false
	var et := _label(v, "CAUGHT", _font("oswald", 700, 3.4), 34, INK); et.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	el.endTitle = et
	_gap(v, 10)
	el.endText = _p(v, "", 15, Color("#c5ccd8"), true)
	_gap(v, 9)
	row = _buttons(v, true)
	el.retryBtn = _button(row, "Try again from the last checkpoint", false, func(): if onRetry.is_valid(): onRetry.call())
	el.endLoadBtn = _button(row, "Load saved game", true, func(): if onLoad.is_valid(): onLoad.call())
	el.againBtn = _button(row, "Start over", true, func(): if onRestart.is_valid(): onRestart.call())
	_quitButton(row)

	# settings (Godot version only): rows are rebuilt each time the screen opens
	v = _screen("settings", true); el.settings.visible = false
	_label(v, "SETTINGS", _font("oswald", 700, 3.4), 34, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gap(v, 16)
	var sg := GridContainer.new(); sg.columns = 2
	sg.add_theme_constant_override("h_separation", 18); sg.add_theme_constant_override("v_separation", 12)
	v.add_child(sg); el.settingsGrid = sg
	_gap(v, 12)
	el.settingsNote = _p(v, "", 12, DIM, true, 3)
	_gap(v, 12)
	row = _buttons(v, true)
	_button(row, "Back", false, func(): closeSettings())
	refreshSaveButtons()

func _ready() -> void:
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	if _cons.has("panel"):
		var w := minf(820.0, vs.x * 0.94)
		_cons.panel.custom_minimum_size.x = w
		_cons.grid.columns = maxi(1, int((w - 40 + 12) / (240 + 12)))
	for id in ["intro", "pause", "end", "settings"]: _fitCard(id)

func _fitCard(id: String) -> void:
	var vs := get_viewport().get_visible_rect().size
	var sc: ScrollContainer = el[id].get_child(0).get_child(0)
	var card: PanelContainer = sc.get_child(0)
	card.custom_minimum_size.x = minf(460.0 if card.get_meta("small") else 640.0, vs.x - 32)
	sc.custom_minimum_size = Vector2(card.custom_minimum_size.x, minf(card.get_combined_minimum_size().y, vs.y - 32))

# ---------------------------------------------------------------- settings screen
func openSettings(from: String) -> void:
	if settings == null: return
	_settingsFrom = from
	el[from].visible = false
	_fillSettings()
	el.settings.visible = true

func closeSettings() -> void:
	el.settings.visible = false
	el[_settingsFrom].visible = true

func _fillSettings() -> void:
	var grid: GridContainer = el.settingsGrid
	for c in grid.get_children(): grid.remove_child(c); c.queue_free()
	for r in [["Display", "display", settings.displayChoices()], ["Resolution", "resolution", settings.resolutionChoices()],
			["Graphics", "graphics", settings.graphicsChoices()], ["V-Sync", "vsync", settings.vsyncChoices()],
			["Film grain", "grain", settings.grainChoices()], ["Surface relief", "relief", settings.reliefChoices()]]:
		var l := _label(grid, r[0], _font("oswald", 600, 2.1), 15, DIM, true)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.add_theme_font_override("font", _font("inter", 500)); ob.add_theme_font_size_override("font_size", 14)
		var n := _sb(Color(1, 1, 1, 0.05), 3, LINE, 1, 12, 8)
		var hv := _sb(Color(1, 1, 1, 0.1), 3, LINE, 1, 12, 8)
		for st in ["normal", "focus"]: ob.add_theme_stylebox_override(st, n)
		for st in ["hover", "pressed"]: ob.add_theme_stylebox_override(st, hv)
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: ob.add_theme_color_override(k, INK)
		var pm := ob.get_popup()
		pm.add_theme_font_override("font", _font("inter", 500)); pm.add_theme_font_size_override("font_size", 14)
		pm.add_theme_stylebox_override("panel", _sb(Color(10 / 255.0, 13 / 255.0, 20 / 255.0, 0.98), 3, LINE, 1, 6, 6))
		var cur = settings.current(r[1])
		for i in r[2].size():
			ob.add_item(r[2][i][0], i)
			if typeof(r[2][i][1]) == typeof(cur) and r[2][i][1] == cur: ob.select(i)
		var key: String = r[1]; var choices: Array = r[2]
		ob.item_selected.connect(func(i: int):
			settings.set_value(key, choices[i][1])
			_fillSettings.call_deferred())   # the resolution list depends on the window size
		grid.add_child(ob)
	var q := settings.quality
	_html(el.settingsNote, "Lower resolutions render the 3D view with fewer pixels and upscale it (FSR); the text stays sharp. Now: %s graphics, %d%% render scale. <kbd>P</kbd> also cycles the graphics quality in game." % [q.name, roundi(get_viewport().scaling_3d_scale * 100)])

# ---------------------------------------------------------------- hud.js API
## JS show(id, on)
func showEl(id: String, on: bool) -> void:
	el[id].visible = on
	if on and id in ["intro", "pause", "end"]:
		if id == "pause": el.saveNote.visible = false
		refreshSaveButtons()

## The load buttons only show when there is a save; the pause note starts empty each time.
func refreshSaveButtons() -> void:
	if not el.has("continueBtn"): return
	var has := SaveGame.exists()
	var what := SaveGame.describe() if has else ""
	for b in [el.continueBtn, el.loadBtn, el.endLoadBtn]:
		b.visible = has
		b.tooltip_text = what

## main.js wrote #endTitle / #endText / #retryBtn directly
func setEnd(title: String, html: String, showRetry: bool) -> void:
	el.endTitle.text = title
	_html(el.endText, html)
	el.retryBtn.visible = showRetry

func objective(text: String) -> void:
	if _obj == text: return
	_obj = text
	var r: RichTextLabel = el.objText
	_html(r, text)
	var w := _font("inter").get_string_size(_strip(text), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x * 1.03 + 2
	r.custom_minimum_size.x = minf(460.0 - 24 - 3, w)
	el.objective.visible = text != ""
	_anim.pulse = 0.0

func prompt(text) -> void:
	if _prompt == text: return
	_prompt = text
	_html(el.promptText, text if text else "")
	_anim.promptT = 1.0 if text else 0.0

func bars(stamina: float, battery: float) -> void:
	_anim.stamT = stamina; _anim.battT = battery
	var low := battery < 0.2
	if low != _battLow:
		_battLow = low
		(el.battery as Panel).add_theme_stylebox_override("panel", _sb(DANGER if low else Color("#dfe6f2"), 3))

func inventory(p, inserted, solved := 0) -> void:
	var html := "<b>Fuses</b> %d%s &nbsp; <b>Cans</b> %d%s &nbsp; <b>Puzzles</b> %d/10" % [p.fuses, (" <small>(%d/3 installed)</small>" % inserted) if inserted else "", p.cans, (" &nbsp; <b>Meat</b> %d" % p.meat) if p.meat else "", solved]
	if html != _inv:
		_inv = html; _html(el.invText, html)

func floor(f: int) -> void:
	var t: String = C.FLOOR_NAME[f]
	if _floor != t:
		_floor = t; el.floor.text = t

func mode(m: String) -> void:
	el.mode.text = {"first": "FIRST PERSON", "third": "THIRD PERSON", "top": "TOP-DOWN"}.get(m, "") + " · V"

func danger(v: float) -> void:
	_anim.dangerT = v

func flash(color = "rgba(160,0,0,0.85)") -> void:
	_flashColor = color if color is Color else _cssColor(str(color))
	el.flash.color = _flashColor
	_anim.flash = 0.0

func timer(text: String) -> void:
	el.timer.text = text
	el.timer.modulate.a = 1.0 if text != "" else 0.0

func toast(text: String) -> void:
	el.toast.text = text
	_anim.toast = 0.0

func debug(text: String) -> void:
	el.debug.text = text

# Subtitles: [speaker, line, seconds]
func say(lines: Array) -> void:
	for l in lines: subQueue.append(l)

func clearSubs() -> void:
	subQueue = []; subT = 0.0; _setSubs("")
	if stopSpeech.is_valid(): stopSpeech.call()

var _subsHtml := ""
func _setSubs(cls: String, html := "") -> void:
	_subsHtml = html
	var r: RichTextLabel = el.subsText
	var st: Dictionary = r.get_meta("st")
	match cls:
		"you": st.font = _font("inter", 400, 0, true); st.size = 17; st.color = Color("#f1f1f1"); st.upper = false
		"radio": st.font = _font("mono"); st.size = 15; st.color = Color("#9fd4ff"); st.upper = false
		_: st.font = _font("oswald", 500, 1.56); st.size = 13; st.color = ACCENT; st.upper = true
	st.tags = {"i": {"font": _font("mono", 700), "color": Color("#6fb7ff")} if cls == "radio" else {"font": _font("inter", 400, 0, true)},
		"b": {"font": _font("inter", 700, 0, cls == "you")} if cls != "radio" else {"font": _font("mono", 700)}}
	r.add_theme_font_override("normal_font", st.font); r.add_theme_font_size_override("normal_font_size", st.size)
	r.add_theme_color_override("default_color", st.color)
	r.custom_minimum_size.x = minf(760.0, get_viewport().get_visible_rect().size.x * 0.9)
	_html(r, html)

func tick(dt: float) -> void:
	# film grain (a new frame every other tick, like the JS)
	if (gf & 1) == 0 and el.grain.visible: _grainMat.set_shader_parameter("seed", randf() * 1000.0)
	gf += 1
	subT -= dt
	if subT <= 0.0:
		if subQueue.size():
			var next: Array = subQueue.pop_front()
			var who: String = next[0]; var text: String = next[1]
			var secs: float = next[2] if next.size() > 2 else maxf(2.5, text.length() * 0.06)
			# a voiced line stays up for as long as it is spoken, plus a breath
			var spoken: float = speak.call(who, text) if speak.is_valid() else 0.0
			if spoken > 0.0: secs = spoken + 0.35
			var cls := "you" if who == "you" else ("radio" if who == "radio" else "sys")
			var label := "<i>RADIO</i> " if who == "radio" else ""
			_setSubs(cls, label + text)
			subT = secs
		elif _subsHtml != "": _setSubs("")

## CSS transitions/animations (run in real time, also while paused, like the browser)
func _process(dt: float) -> void:
	# objective pulse: box-shadow ring 0 -> 14 px, alpha .6 -> 0, 1.2 s ease-out
	_anim.pulse += dt
	var ring: Panel = el.pulse
	if _anim.pulse < 1.2 and el.objective.visible:
		var e := 1.0 - pow(1.0 - _anim.pulse / 1.2, 3.0)
		var sb: StyleBoxFlat = ring.get_meta("sb")
		var s := 14.0 * e
		sb.set_border_width_all(int(ceil(s))); sb.set_expand_margin_all(s); sb.set_corner_radius_all(int(3 + s))
		sb.border_color = Color(1, 179 / 255.0, 71 / 255.0, 0.6 * (1.0 - e))
		ring.visible = true; ring.position = el.objective.position; ring.size = el.objective.size
	else: ring.visible = false
	# toast: 2.4 s (0% hidden +6px, 12% shown, 75% shown, 100% hidden)
	_anim.toast += dt
	var tp: float = _anim.toast / 2.4
	var ta := 0.0; var ty := 0.0
	if tp < 0.12: ta = tp / 0.12; ty = 6.0 * (1.0 - ta)
	elif tp < 0.75: ta = 1.0
	elif tp < 1.0: ta = 1.0 - (tp - 0.75) / 0.25
	el.toast.modulate.a = ta
	el.toast.set_meta("dy", ty)
	for c in _fitList:
		if c.is_visible_in_tree(): _fit(c)
	el.objective.reset_size()
	# flash: opacity 1 -> 0 over 1.4 s
	_anim.flash += dt
	el.flash.modulate.a = clampf(1.0 - _anim.flash / 1.4, 0.0, 1.0)
	el.flash.visible = el.flash.modulate.a > 0.0
	# prompt opacity .15 s, danger .25 s, bars width .2 s
	_anim.promptA = move_toward(_anim.promptA, _anim.promptT, dt / 0.15)
	el.prompt.modulate.a = _anim.promptA
	_anim.danger += (_anim.dangerT - _anim.danger) * (1.0 - exp(-dt / 0.08))
	el.danger.modulate.a = _anim.danger
	el.danger.visible = _anim.danger > 0.002
	_anim.stam += (_anim.stamT - _anim.stam) * (1.0 - exp(-dt / 0.07))
	_anim.batt += (_anim.battT - _anim.batt) * (1.0 - exp(-dt / 0.07))
	el.stamina.size = Vector2(130.0 * clampf(_anim.stam, 0, 1), 5)
	el.battery.size = Vector2(130.0 * clampf(_anim.batt, 0, 1), 5)
	for id in ["intro", "pause", "end", "settings"]:
		if el[id].visible: _fitCard(id)

static func _cssColor(s: String) -> Color:
	s = s.strip_edges()
	if s.begins_with("rgb"):
		var nums := s.substr(s.find("(") + 1, s.find(")") - s.find("(") - 1).split(",")
		return Color(float(nums[0]) / 255.0, float(nums[1]) / 255.0, float(nums[2]) / 255.0, float(nums[3]) if nums.size() > 3 else 1.0)
	return Color.html(s)

# ---------------------------------------------------------------- minimap
func buildMaps(world) -> void:
	floorMaps = []
	var city = world.get("city") if world is Dictionary else world.city
	for f in C.ROOF + 1:
		_f = f
		var N := int(ceil(_span(f) * MAP_K))
		var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
		img.fill(Color8(8, 11, 18))
		var solids := {}
		var rect := func(r, col: Color):
			var a := _pre(r.minX, r.minZ); var b := _pre(r.maxX, r.maxZ)
			var x0 := int(round(a.x)); var y0 := int(round(a.y))
			var w := maxi(1, int(round(b.x)) - x0); var h := maxi(1, int(round(b.y)) - y0)
			var rr := Rect2i(x0, y0, w, h).intersection(Rect2i(0, 0, N, N))
			if rr.size.x <= 0 or rr.size.y <= 0: return
			if col.a >= 1.0: img.fill_rect(rr, col); return
			if not solids.has(col):
				var s := Image.create(N, N, false, Image.FORMAT_RGBA8); s.fill(col); solids[col] = s
			img.blend_rect(solids[col], Rect2i(Vector2i.ZERO, rr.size), rr.position)
		if f == C.GROUND and city: # streets: roads dark, sidewalks and car parks lighter, blocks solid
			for r in city.get("mapRoads", []): rect.call(r, Color8(20, 22, 26))
			for r in city.get("mapPark", []): rect.call(r, Color8(20, 34, 22))
			for r in city.get("mapWalks", []): rect.call(r, Color8(38, 40, 44))
			for r in city.get("mapBlocks", []): rect.call(r, Color8(70, 66, 60))
		for r in C.FOOTPRINT: rect.call(r, Color8(26, 34, 50))
		var cols = world.floors[f].colliders
		for col in cols:
			if f == C.GROUND and (col.get("top", 0.0) > 100 or col.get("tree", false)): continue
			if col.get("door", false) or col.has("bot"): continue
			rect.call(col, Color(170 / 255.0, 185 / 255.0, 210 / 255.0, 0.75) if col.get("top", 3.0) > 2.5 and not col.get("walk", false) else Color(120 / 255.0, 135 / 255.0, 160 / 255.0, 0.45))
		floorMaps.append(ImageTexture.create_from_image(img))

## the pre-rendered plan of floor f (main.js used hud.floorMaps[0] as a canvas texture)
func floorMapTexture(f: int) -> Texture2D: return floorMaps[f] if f < floorMaps.size() else null

func _min(f: int) -> float: return -C.CITY_EXT if f == C.GROUND else C.XMIN
func _span(f: int) -> float: return C.CITY_EXT * 2 + 4 if f == C.GROUND else SPAN
func _pre(x: float, z: float, f := -1) -> Vector2:
	var m := _min(_f if f < 0 else f)
	return Vector2((x - m + 2) * MAP_K, (z - m + 2) * MAP_K)
func _mp(x: float, z: float) -> Vector2:
	var v := _view
	return Vector2((x - v.cx) * v.k + v.sz / 2.0, (z - v.cz) * v.k + v.sz / 2.0)

func cycleMap() -> void:
	if not showMap: showMap = true; mapMode = "mini"
	elif mapMode == "mini": mapMode = "full"
	else: showMap = false

func drawMap(player, markers: Array, lionMark) -> void:
	var map: Control = el.map
	if not showMap:
		map.visible = false; el.mapBox.visible = false; return
	map.visible = true; el.mapBox.visible = true
	var full := mapMode == "full"
	var vs := get_viewport().get_visible_rect().size
	var size := int(floorf(minf(vs.x, vs.y) * 0.86)) if full else MINI
	_f = player.floor
	var span: float = _span(player.floor) if full else MINI_SPAN
	var cx: float = 0.0 if full else player.pos.x
	var cz: float = 0.0 if full else player.pos.z
	_view = {"cx": cx, "cz": cz, "k": size / span, "sz": size}
	_mapState = {"full": full, "ms": size, "span": span, "f": player.floor, "px": player.pos.x, "pz": player.pos.z, "yaw": player.yaw, "markers": markers, "lion": lionMark}
	map.size = Vector2(size, size)
	if full: map.position = ((vs - Vector2(size, size)) / 2.0).floor()
	else: map.position = Vector2(vs.x - 16 - 1 - size, 16 + 1)
	# #map.full sits above the rest of the HUD (z-index 5) with a big shadow
	map.z_index = 5 if full else 0; el.mapBox.z_index = 5 if full else 0
	el.mapBox.position = map.position; el.mapBox.size = map.size
	el.mapBox.get_meta("sb").shadow_size = 40 if full else 0
	map.queue_redraw()

func _drawMapCanvas(g: Control) -> void:
	if _mapState.is_empty() or floorMaps.is_empty(): return
	var s := _mapState; var MS: int = s.ms; var f: int = s.f; var full: bool = s.full
	g.draw_rect(Rect2(0, 0, MS, MS), Color8(8, 11, 18))
	# drawImage(floorMap, sx, sy, span*K, span*K, 0, 0, size, size) with the source clipped to the image
	var tex: Texture2D = floorMaps[f]
	var src0 := _pre(_view.cx - s.span / 2.0, _view.cz - s.span / 2.0, f)
	var sw: float = s.span * MAP_K
	var N := float(tex.get_width())
	var c0 := Vector2(maxf(0, src0.x), maxf(0, src0.y)); var c1 := Vector2(minf(N, src0.x + sw), minf(N, src0.y + sw))
	if c1.x > c0.x and c1.y > c0.y:
		var k := MS / sw
		g.draw_texture_rect_region(tex, Rect2((c0 - src0) * k, (c1 - c0) * k), Rect2(c0, c1 - c0))
	var t := Time.get_ticks_msec() / 1000.0
	var small := _font("inter"); var bold := _font("inter", 600)
	for m in s.markers:
		if m.f != f: continue
		var p := _mp(m.x, m.z)
		var col := Color.html(m.get("color", "#ffcc55")) if m.get("color") else Color("#ffcc55")
		if not full and (p.x < 6 or p.y < 6 or p.x > MS - 6 or p.y > MS - 6): # off the minimap: a dot on its edge
			if not m.get("primary", false): continue
			p = Vector2(clampf(p.x, 5, MS - 5), clampf(p.y, 5, MS - 5))
			g.draw_circle(p, 2.5, col, true, -1.0, true)
			continue
		g.draw_arc(p, 4 + sin(t * 4) * 1.5, 0, TAU, 24, col, 1.5, true)
		var label: String = m.get("label", "")
		if label != "":
			var w := small.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			g.draw_string(small, Vector2(p.x - 6 - w if p.x + 6 + w > MS - 4 else p.x + 6, p.y + 3), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)
	var lm = s.lion
	if lm and lm.f == f:
		g.draw_circle(_mp(lm.x, lm.z), 4, Color(1, 60 / 255.0, 40 / 255.0, 0.6 + 0.4 * sin(t * 8)), true, -1.0, true)
	var pp := _mp(s.px, s.pz)
	var xf := Transform2D(-s.yaw + PI, pp)
	g.draw_colored_polygon(xf * PackedVector2Array([Vector2(0, 5), Vector2(-3.5, -4), Vector2(3.5, -4)]), Color("#e8f0ff"))
	g.draw_string(bold, Vector2(6, 12), C.FLOOR_NAME[f].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#cfd8ea"))
	if lm and lm.f != f: g.draw_string(bold, Vector2(MS - 100, 12), "LION: %s" % C.FLOOR_NAME[lm.f], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ff6a50"))
	var other: Array = s.markers.filter(func(m): return m.f != f and m.get("primary", false))
	if other.size():
		var o = other[0]
		g.draw_string(bold, Vector2(6, MS - 6), "%s %s: %s" % ["▲" if o.f > f else "▼", o.get("label", "Objective") if o.get("label", "") != "" else "Objective", C.FLOOR_SHORT[o.f]], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ffcc55"))

class MapView:
	extends Control
	var hud: Hud
	func _draw() -> void: hud._drawMapCanvas(self)

# ---------------------------------------------------------------- operations console (mouse UI)
func openConsole(state: Dictionary, actions: Callable) -> void:
	consoleActions = actions
	renderConsole(state)
	el.console.visible = true

func closeConsole() -> void:
	el.console.visible = false

func renderConsole(s: Dictionary) -> void:
	var pw: bool = s.power
	_cons.status.text = "MAIN POWER ONLINE" if pw else "MAIN POWER OFFLINE · EMERGENCY BATTERY"
	_cons.status.add_theme_color_override("font_color", Color("#6dff9a") if pw else Color("#ff7a5a"))
	_html(_cons.p_cams, "Recharging… %ds" % ceili(s.camCooldown) if s.camCooldown > 0 else "Scan all floors for movement.")
	_conState(_cons.cams, s.camCooldown <= 0)
	_html(_cons.camInfo, s.get("camInfo", "") if s.get("camInfo") else "")
	_html(_cons.p_pa, "Amplifier cooling… %ds" % ceili(s.paCooldown) if s.paCooldown > 0 else "Play the chime + announcement on one floor. Loud.")
	_html(_cons.p_light, "Lit floors: you see more — and are seen more." if pw else "Requires main power.")
	for f in C.FLOORS:
		_conState(_cons["pa" + str(f)], s.paCooldown <= 0)
		_conState(_cons["light" + str(f)], pw, bool(s.lit[f]))
	_html(_cons.p_elev, ("Running. Cars ding on arrival." if s.elevator else "Offline.") if pw else "Requires main power.")
	_cons.elev.text = "SHUT DOWN" if s.elevator else "POWER UP"
	_conState(_cons.elev, pw, s.elevator)
	_html(_cons.p_hatch, ("Unlocked. Service ladder, %s, east wing." % C.FLOOR_NAME[C.TOP] if s.hatch else "HYDRAULIC FAULT. Local control only: the panel by the service ladder, %s, east wing." % C.FLOOR_NAME[C.TOP]) if pw else "Requires main power.")
	_cons.hatch.text = "UNLOCKED" if s.hatch else "LOCAL ONLY"
	_conState(_cons.hatch, false, s.hatch)
	_html(_cons.p_radio, ("Rescue en route. Signal from the roof." if s.radioDone else "Presets wiped. Tune to emergency services by ear.") if pw else "Requires main power.")
	_cons.radio.text = "CALL FOR HELP"
	_conState(_cons.radio, pw and not s.radioDone)
