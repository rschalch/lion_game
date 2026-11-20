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

var _obj := ""   # the objective shown; "" before the first (no sound for that one, B55)
var _prompt = null
var _inv = null
var _floor = null
var _f := 0
var _view := {}
var _mapState := {}
var _fonts := {}
var _anim := {"pulse": 99.0, "toast": 99.0, "flash": 99.0, "promptA": 0.0, "promptT": 0.0, "danger": 0.0, "dangerT": 0.0, "stam": 1.0, "batt": 1.0, "stamT": 1.0, "battT": 1.0, "hung": 0.2, "hungT": 0.2}
const FLASH_COLOR := Color(160 / 255.0, 0, 0, 0.85)
var _grainMat: ShaderMaterial
var _cons := {}
var _battLow := false
var _hungWeak := false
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
	var fl := ColorRect.new(); _full(fl); fl.mouse_filter = Control.MOUSE_FILTER_IGNORE; fl.color = FLASH_COLOR; fl.modulate.a = 0.0
	add_child(fl); el.flash = fl

	# cutscene bars (cinema): under the HUD, so subtitles show on the lower one
	for id in ["cineTop", "cineBottom"]:
		var bar := ColorRect.new(); bar.color = Color.BLACK; bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; bar.visible = false
		add_child(bar); el[id] = bar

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

	# cutscene: how to skip it (bottom right, on the lower bar)
	var skip := _label(hud, "SPACE · SKIP", _font("oswald", 500, 1.6), 12, DIM, true)
	_anchor(skip, 1, 1, -24, -22, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BEGIN)
	skip.modulate.a = 0.0; el.cineSkip = skip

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
	for m in [["Stamina", "stamina"], ["Flashlight", "battery"], ["Hunger", "hunger"]]:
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
# ---------------------------------------------------------------- menus: a vertical selector
## Every menu is a column of items. Up/Down move the selection, each move with a soft tick;
## Enter or Space picks; Esc goes back (or resumes from the pause menu). In Settings, Left/Right
## change the selected setting. Hidden items (Continue without a save...) are skipped. The mouse
## still works: hovering selects (silently), clicking picks.
const TICK_HZ := 1300.0   # the menu tick (_tick)
const TICK_LEN := 0.06
const TICK_DB := -12.0
var _menus := {}          # screen id -> {"col": VBoxContainer, "items": [Button], "sel": int}
var _tickPlayer: AudioStreamPlayer
## Interface sounds (ElevenLabs, assets/audio/ui; post.py ui), played by the HUD itself so they
## work over the pause screen too. name -> level (dB)
const UI_SOUNDS := {"hover": -14.0, "select": -9.0, "back": -9.0, "pickup": -6.0, "objective": -8.0,
	"keypad": -10.0, "success": -6.0, "fail": -6.0, "map": -10.0}
var _uiStreams := {}
var _uiPlayers: Array = []
func ui(name: String) -> void:
	if _uiStreams.is_empty():
		for k in UI_SOUNDS:
			var p := "res://assets/audio/ui/%s.mp3" % k
			if ResourceLoader.exists(p): _uiStreams[k] = load(p)
		for i in 4:
			var pl := AudioStreamPlayer.new(); pl.process_mode = Node.PROCESS_MODE_ALWAYS; add_child(pl); _uiPlayers.append(pl)
	if not _uiStreams.has(name):
		if name == "hover": _tick()
		return
	var pl: AudioStreamPlayer = _uiPlayers[0]
	for q in _uiPlayers:
		if not q.playing: pl = q; break
	pl.stream = _uiStreams[name]; pl.volume_db = UI_SOUNDS[name]; pl.pitch_scale = 0.97 + randf() * 0.06
	pl.play()
var _shownFrame := -1     # a menu doesn't take the key press that opened it (Esc that paused the game)
var _selSb: StyleBoxFlat
var _itemSb: StyleBoxFlat

func _menuList(id: String, parent: Node) -> VBoxContainer:
	if _selSb == null:
		_selSb = _sb(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.12), 3, Color(0, 0, 0, 0), 0, 40, 9)
		_itemSb = _sb(Color(0, 0, 0, 0), 3, Color(0, 0, 0, 0), 0, 40, 9)
	var col := VBoxContainer.new(); col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(col)
	_menus[id] = {"col": col, "items": [], "sel": 0}
	return col

## One menu item. value: an optional right-hand label (the settings' current choice).
func _item(id: String, text: String, cb: Callable, value := false) -> Button:
	var b := Button.new(); b.text = text.to_upper(); b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", _font("oswald", 600, 2.4)); b.add_theme_font_size_override("font_size", 19)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var mark := Label.new(); mark.text = "▶"; mark.name = "Mark"
	mark.add_theme_font_override("font", _font("inter", 600)); mark.add_theme_font_size_override("font_size", 12)
	mark.add_theme_color_override("font_color", ACCENT)
	mark.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT); mark.position.x = 16; mark.position.y += 1
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(mark)
	if value:
		var vl := Label.new(); vl.name = "Value"
		vl.add_theme_font_override("font", _font("inter", 500)); vl.add_theme_font_size_override("font_size", 15)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		vl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); vl.offset_right = -18
		vl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(vl)
	b.pressed.connect(func(): ui("select"))
	b.pressed.connect(cb)
	var M: Dictionary = _menus[id]
	b.mouse_entered.connect(func(): _select(id, M.items.find(b)))
	M.col.add_child(b); M.items.append(b)
	return b

func _paintMenu(id: String) -> void:
	var M: Dictionary = _menus[id]
	for i in M.items.size():
		var b: Button = M.items[i]
		var on: bool = i == M.sel
		for st in ["normal", "hover", "pressed", "focus"]: b.add_theme_stylebox_override(st, _selSb if on else _itemSb)
		var c := ACCENT if on else Color("#b7bfcc")
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: b.add_theme_color_override(k, c)
		b.get_node("Mark").visible = on
		if b.has_node("Value"): b.get_node("Value").add_theme_color_override("font_color", INK if on else DIM)

func _select(id: String, i: int, sound := true) -> void:
	var M: Dictionary = _menus[id]
	if i < 0 or i == M.sel: return
	M.sel = i; _paintMenu(id)
	if sound: ui("hover")

func _move(id: String, dir: int) -> void:
	var M: Dictionary = _menus[id]
	var n: int = M.items.size()
	var i: int = M.sel
	for k in n:
		i = (i + dir + n) % n
		if M.items[i].visible: break
	_select(id, i)

## The selection goes back to the first item each time a menu opens.
func _resetMenu(id: String) -> void:
	var M: Dictionary = _menus[id]
	M.sel = 0
	for i in M.items.size():
		if M.items[i].visible: M.sel = i; break
	_paintMenu(id)

func _activeMenu() -> String:
	for id in ["controls", "settings", "pause", "end", "intro"]:
		if el.has(id) and el[id].visible and _menus.has(id): return id
	return ""

func _input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo): return
	var id := _activeMenu()
	if id == "" or Engine.get_process_frames() == _shownFrame: return
	var M: Dictionary = _menus[id]
	if not M.items[M.sel].visible: _resetMenu(id)
	match (e as InputEventKey).keycode:
		KEY_UP: _move(id, -1)
		KEY_DOWN: _move(id, 1)
		KEY_LEFT, KEY_RIGHT:
			if id != "settings": return
			_cycleSetting(M.items[M.sel], -1 if e.keycode == KEY_LEFT else 1, false)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: M.items[M.sel].pressed.emit()
		KEY_ESCAPE:
			if id == "settings": closeSettings()
			elif id == "controls": closeControls()
			elif id == "pause" and onResume.is_valid(): onResume.call()
			else: return
		_: return
	get_viewport().set_input_as_handled()

## The menu tick: a soft, short sine blip (rendered once here, no file) on its own player on the
## Master bus, so it works on the title screen (before the game's audio starts) and on the pause
## screen (while the game's audio is suspended).
func _tick() -> void:
	if _tickPlayer == null:
		var rate := 44100
		var n := int(rate * TICK_LEN)
		var data := PackedByteArray(); data.resize(n * 2)
		for k in n:
			var t := float(k) / rate
			var env := minf(1.0, t / 0.002) * exp(-t / 0.012)   # 2 ms attack, fast decay
			data.encode_s16(k * 2, int(clampf(sin(TAU * TICK_HZ * t) * env * 0.5, -1.0, 1.0) * 32767))
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
		_tickPlayer = AudioStreamPlayer.new(); _tickPlayer.stream = w; _tickPlayer.volume_db = TICK_DB; add_child(_tickPlayer)
	_tickPlayer.play()

## "Quit game" closes the app; a browser tab can't close itself, so the web export has no item.
func _quitItem(id: String) -> void:
	if OS.has_feature("web"): return
	_item(id, "Quit game", func(): get_tree().quit())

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

func _buildScreens() -> void:
	var v := _screen("intro", false)
	var h1 := _label(v, "CLOSING TIME", _font("oswald", 700, 4.32), 54, Color("#f4efe6"))
	h1.add_theme_constant_override("line_spacing", -8)
	_gap(v, 6)
	_label(v, "Halvorsen Galleria · Friday, 11:47 PM", _font("oswald", 500, 2.6), 13, ACCENT, true)
	_gap(v, 18)
	_p(v, "Seven floors, fifteen hundred stores, eight department stores on every floor, a car park as big as the mall underneath. And tonight, one special event in the main atrium: <b>WILD NIGHTS — a live exotic animal show</b>.")
	_gap(v, 15)
	_p(v, "You caught the late show at the cinema on the top floor… and fell asleep before the credits. Now the mall is dark, the shutters are down and your phone has no signal.")
	_gap(v, 15)
	_p(v, "Your phone says 00:07. No one knows you're here.")
	_gap(v, 20)
	_menuList("intro", v)
	el.startBtn = _item("intro", "Enter the dark", func(): if onStart.is_valid(): onStart.call())
	el.continueBtn = _item("intro", "Continue saved game", func(): if onLoad.is_valid(): onLoad.call())
	_item("intro", "Controls", func(): openControls("intro"))
	_item("intro", "Settings", func(): openSettings("intro"))
	_quitItem("intro")
	_gap(v, 12)
	_p(v, "<kbd>↑</kbd> <kbd>↓</kbd> choose · <kbd>Enter</kbd> select", 12, DIM)
	_gap(v, 14)
	var cr := _p(v, "Music and voices: made for this game with ElevenLabs · Animal recordings: Zagzav12, Wikimedia Commons, CC0 · Footsteps: Red Library (USC Cinema), CC0, and Eelke via freesound.org, CC BY 3.0. Full list in audio/CREDITS.md", 10, Color("#c5ccd8"), false, 3)
	cr.modulate.a = 0.45

	v = _screen("pause", true); el.pause.visible = false
	_label(v, "PAUSED", _font("oswald", 700, 3.4), 34, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gap(v, 10)
	_p(v, "It's still out there.", 15, Color("#c5ccd8"), true)
	_gap(v, 14)
	_menuList("pause", v)
	el.resumeBtn = _item("pause", "Resume", func(): if onResume.is_valid(): onResume.call())
	el.saveBtn = _item("pause", "Save game", func():
		if onSave.is_valid(): _html(el.saveNote, onSave.call()); el.saveNote.visible = true; _fitCard("pause"))
	el.loadBtn = _item("pause", "Load saved game", func(): if onLoad.is_valid(): onLoad.call())
	_item("pause", "Controls", func(): openControls("pause"))
	_item("pause", "Settings", func(): openSettings("pause"))
	el.restartBtn = _item("pause", "Restart from the beginning", func(): if onRestart.is_valid(): onRestart.call())
	_quitItem("pause")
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
	_gap(v, 14)
	_menuList("end", v)
	el.retryBtn = _item("end", "Try again from the last checkpoint", func(): if onRetry.is_valid(): onRetry.call())
	el.endLoadBtn = _item("end", "Load saved game", func(): if onLoad.is_valid(): onLoad.call())
	el.againBtn = _item("end", "Start over", func(): if onRestart.is_valid(): onRestart.call())
	_quitItem("end")

	# controls: the keys, on their own screen (from the title and pause menus)
	v = _screen("controls", false); el.controls.visible = false
	_label(v, "CONTROLS", _font("oswald", 700, 3.4), 34, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gap(v, 16)
	var cp := PanelContainer.new(); cp.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.03), 4, Color(), 0, 14, 14)); v.add_child(cp)
	var grid := GridContainer.new(); grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18); grid.add_theme_constant_override("v_separation", 6); cp.add_child(grid)
	for c in ["<kbd>W A S D</kbd> move", "<kbd>Mouse</kbd> look", "<kbd>Shift</kbd> sprint", "<kbd>C</kbd> crouch · <kbd>Space</kbd> jump / climb",
			"<kbd>F</kbd> flashlight · <kbd>N</kbd> night vision", "<kbd>E</kbd> interact · <kbd>R</kbd> climb down", "<kbd>Q</kbd> throw a can (distraction)", "<kbd>V</kbd> camera: 1st / 3rd / top-down",
			"<kbd>G</kbd> throw raw meat (lure)", "<kbd>Y</kbd> yell (draws the lion to you)", "<kbd>M</kbd> map", "<kbd>Esc</kbd> pause"]:
		var r := _p(grid, c, 13, Color("#b7bfcc"), false, 2)
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gap(v, 14)
	_p(v, "Your flashlight shows you the way. Running is loud. Crouching behind counters hides you. Play with headphones.", 13, DIM)
	_gap(v, 6)
	_p(v, "Menus: <kbd>↑</kbd> <kbd>↓</kbd> choose · <kbd>Enter</kbd> select · <kbd>←</kbd> <kbd>→</kbd> change a setting · <kbd>Esc</kbd> back", 13, DIM)
	_gap(v, 14)
	_menuList("controls", v)
	_item("controls", "Back", func(): closeControls())

	# settings (Godot version only): rows are rebuilt each time the screen opens
	v = _screen("settings", false); el.settings.visible = false
	_label(v, "SETTINGS", _font("oswald", 700, 3.4), 34, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gap(v, 16)
	_menuList("settings", v)
	_gap(v, 12)
	el.settingsNote = _p(v, "", 12, DIM, true, 3)
	for id in _menus: _paintMenu(id)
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
	for id in ["intro", "pause", "end", "settings", "controls"]: _fitCard(id)

func _fitCard(id: String) -> void:
	var vs := get_viewport().get_visible_rect().size
	var sc: ScrollContainer = el[id].get_child(0).get_child(0)
	var card: PanelContainer = sc.get_child(0)
	card.custom_minimum_size.x = minf(460.0 if card.get_meta("small") else 640.0, vs.x - 32)
	sc.custom_minimum_size = Vector2(card.custom_minimum_size.x, minf(card.get_combined_minimum_size().y, vs.y - 32))

# ---------------------------------------------------------------- settings and controls screens
func openSettings(from: String) -> void:
	if settings == null: return
	_settingsFrom = from
	el[from].visible = false
	_fillSettings()
	_resetMenu("settings")
	el.settings.visible = true; _shownFrame = Engine.get_process_frames()
	_fitCard.call_deferred("settings")   # its size is only known once it has been laid out

func closeSettings() -> void:
	ui("back")
	el.settings.visible = false
	el[_settingsFrom].visible = true; _shownFrame = Engine.get_process_frames()

func openControls(from: String) -> void:
	_settingsFrom = from
	el[from].visible = false
	_resetMenu("controls")
	el.controls.visible = true; _shownFrame = Engine.get_process_frames()
	_fitCard.call_deferred("controls")

func closeControls() -> void:
	ui("back")
	el.controls.visible = false
	el[_settingsFrom].visible = true; _shownFrame = Engine.get_process_frames()

const SETTING_ROWS := [["Difficulty", "difficulty"],
	["Master volume", "master"], ["Music", "music"], ["Sound effects", "effects"], ["Voices", "voices"],
	["Display", "display"], ["Resolution", "resolution"], ["Graphics", "graphics"],
	["V-Sync", "vsync"], ["Film grain", "grain"], ["Surface relief", "relief"]]

func _choices(key: String) -> Array:
	match key:
		"difficulty": return settings.difficultyChoices()
		"display": return settings.displayChoices()
		"resolution": return settings.resolutionChoices()
		"graphics": return settings.graphicsChoices()
		"vsync": return settings.vsyncChoices()
		"grain": return settings.grainChoices()
		"relief": return settings.reliefChoices()
	if Settings.VOLUME_BUS.has(key): return settings.volumeChoices()
	return []

func _choiceIndex(key: String) -> int:
	var cur = settings.current(key)
	var ch := _choices(key)
	for i in ch.size():
		if typeof(ch[i][1]) == typeof(cur) and ch[i][1] == cur: return i
	return 0

## Left/Right (or Enter / a click, which go forward) step a setting through its choices. A
## volume stops at Off and 100 % under Left/Right (wrap = false) instead of jumping round.
func _cycleSetting(b: Button, dir: int, wrap := true) -> void:
	if not b.has_meta("key"): return
	var key: String = b.get_meta("key")
	var ch := _choices(key)
	if ch.is_empty(): return
	var i := _choiceIndex(key) + dir
	if not wrap and Settings.VOLUME_BUS.has(key) and (i < 0 or i >= ch.size()): return
	settings.set_value(key, ch[(i + ch.size()) % ch.size()][1])
	_tick()   # on Master, after the change: it plays at the new master volume
	_fillSettings.call_deferred()   # the resolution list depends on the window size

func _fillSettings() -> void:
	var M: Dictionary = _menus.settings
	var keep: int = M.sel
	for c in M.col.get_children(): M.col.remove_child(c); c.queue_free()
	M.items = []
	for r in SETTING_ROWS:
		var b := _item("settings", r[0], func(): pass, true)
		b.pressed.connect(_cycleSetting.bind(b, 1))   # (a lambda would capture b before it exists)
		b.set_meta("key", r[1])
		b.get_node("Value").text = "‹  %s  ›" % _choices(r[1])[_choiceIndex(r[1])][0]
	_item("settings", "Back", func(): closeSettings())
	M.sel = clampi(keep, 0, M.items.size() - 1)
	_paintMenu("settings")
	var q := settings.quality
	_html(el.settingsNote, "Lower resolutions render the 3D view with fewer pixels and upscale it (FSR); the text stays sharp. Now: %s graphics, %d%% render scale. <kbd>P</kbd> also cycles the graphics quality in game." % [q.name, roundi(get_viewport().scaling_3d_scale * 100)])

# ---------------------------------------------------------------- hud.js API
## JS show(id, on)
func showEl(id: String, on: bool) -> void:
	el[id].visible = on
	if on and id in ["intro", "pause", "end"]:
		if id == "pause": el.saveNote.visible = false
		refreshSaveButtons()
		_resetMenu(id); _shownFrame = Engine.get_process_frames()

## The load buttons only show when there is a save; the pause note starts empty each time.
func refreshSaveButtons() -> void:
	if not el.has("continueBtn"): return
	var has := SaveGame.loadable()
	var what := SaveGame.describe() if has else ""
	for b in [el.continueBtn, el.loadBtn, el.endLoadBtn]:
		b.visible = has
		b.tooltip_text = what

## main.js wrote #endTitle / #endText / #retryBtn directly
func setEnd(title: String, html: String, showRetry: bool) -> void:
	el.endTitle.text = title
	_html(el.endText, html)
	el.retryBtn.visible = showRetry

## A new run: the next objective is the first again (no "new objective" sound).
func resetObjective() -> void: _obj = ""

func objective(text: String) -> void:
	if _obj == text: return
	if _obj != "": ui("objective")   # not for the first one, as the game starts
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

func bars(stamina: float, battery: float, hunger := -1.0) -> void:
	_anim.stamT = stamina; _anim.battT = battery
	if hunger >= 0.0:
		_anim.hungT = hunger
		var weak := hunger >= Player.HUNGER_WEAK
		if weak != _hungWeak:
			_hungWeak = weak
			(el.hunger as Panel).add_theme_stylebox_override("panel", _sb(ACCENT if weak else Color("#dfe6f2"), 3))
	var low := battery < 0.2
	if low != _battLow:
		_battLow = low
		(el.battery as Panel).add_theme_stylebox_override("panel", _sb(DANGER if low else Color("#dfe6f2"), 3))

func inventory(p, inserted, solved := 0) -> void:
	var html := "<b>Fuses</b> %d%s &nbsp; <b>Cans</b> %d%s &nbsp; <b>Puzzles</b> %d/10" % [p.fuses, (" <small>(%d/3 installed)</small>" % inserted) if inserted else "", p.cans, (" &nbsp; <b>Meat</b> %d" % p.meat) if p.meat else "", solved]
	if html != _inv:
		_inv = html; _html(el.invText, html)

func showFloor(f: int) -> void:
	var t: String = C.FLOOR_NAME[f]
	if _floor != t:
		_floor = t; el.floor.text = t

func mode(m: String) -> void:
	el.mode.text = {"first": "FIRST PERSON", "third": "THIRD PERSON", "top": "TOP-DOWN"}.get(m, "") + " · V"

func danger(v: float) -> void:
	_anim.dangerT = v

## The red flash as it gets you.
func flash() -> void:
	_anim.flash = 0.0

func timer(text: String) -> void:
	el.timer.text = text
	el.timer.modulate.a = 1.0 if text != "" else 0.0

func toast(text: String) -> void:
	# over every screen, not only the in-game HUD (B41: a failed load on the title said nothing)
	if el.toast.get_parent() != self: el.toast.reparent(self, false)
	el.toast.move_to_front()
	el.toast.text = text
	_anim.toast = 0.0

func debug(text: String) -> void:
	el.debug.text = text

## A cutscene: black bars slide in top and bottom and the play HUD (objective, map, bars,
## crosshair, prompt) fades out; subtitles and toasts stay. Off: back as it was.
const CINE_BAR := 0.11    # each bar, as a share of the screen's height
const CINE_TIME := 0.6
const CINE_HIDE := ["objective", "pulse", "mapBox", "map", "floor", "crosshair", "bottom", "mode", "cineSkip"]
var _cine := false
func cinema(on: bool) -> void: _cine = on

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
	# cutscene bars in, play HUD out
	_anim.cine = move_toward(_anim.get("cine", 0.0), 1.0 if _cine else 0.0, dt / CINE_TIME)
	var ck: float = _anim.cine * _anim.cine * (3.0 - 2.0 * _anim.cine)
	if ck != _anim.get("cineShown", 0.0):
		_anim.cineShown = ck
		var vs := get_viewport().get_visible_rect().size
		var bh := vs.y * CINE_BAR * ck
		el.cineTop.visible = ck > 0.0; el.cineBottom.visible = ck > 0.0
		el.cineTop.position = Vector2.ZERO; el.cineTop.size = Vector2(vs.x, bh)
		el.cineBottom.position = Vector2(0, vs.y - bh); el.cineBottom.size = Vector2(vs.x, bh)
		for id in CINE_HIDE:
			if id != "cineSkip": el[id].modulate.a = 1.0 - ck
		el.cineSkip.modulate.a = ck * 0.55
	el.prompt.modulate.a = _anim.promptA * (1.0 - ck)
	_anim.danger += (_anim.dangerT - _anim.danger) * (1.0 - exp(-dt / 0.08))
	el.danger.modulate.a = _anim.danger
	el.danger.visible = _anim.danger > 0.002
	_anim.stam += (_anim.stamT - _anim.stam) * (1.0 - exp(-dt / 0.07))
	_anim.batt += (_anim.battT - _anim.batt) * (1.0 - exp(-dt / 0.07))
	el.stamina.size = Vector2(130.0 * clampf(_anim.stam, 0, 1), 5)
	el.battery.size = Vector2(130.0 * clampf(_anim.batt, 0, 1), 5)
	_anim.hung += (_anim.hungT - _anim.hung) * (1.0 - exp(-dt / 0.07))
	el.hunger.size = Vector2(130.0 * clampf(_anim.hung, 0, 1), 5)
	for id in ["intro", "pause", "end", "settings"]:
		if el[id].visible: _fitCard(id)

# ---------------------------------------------------------------- minimap
## The floor plans are drawn the first time each is shown (P17: all nine at load was 39 MB of
## textures, and only your floor's is ever drawn, none until you have the map).
var _mapWorld = null
var _solids := {}   # colour -> a scratch image filled with it, for blending translucent rects
func buildMaps(world) -> void:
	_mapWorld = world
	floorMaps = []; floorMaps.resize(C.ROOF + 1)
	_solids.clear()

## the plan of floor f (main.js used hud.floorMaps[0] as a canvas texture), drawn on first use
func floorMapTexture(f: int) -> Texture2D:
	if f < 0 or f >= floorMaps.size(): return null
	if floorMaps[f] == null and _mapWorld != null: floorMaps[f] = _buildMap(f)
	return floorMaps[f]

func _buildMap(f: int) -> ImageTexture:
	var world = _mapWorld
	var city = world.get("city") if world is Dictionary else world.city
	var keep := _f
	_f = f
	var N := int(ceil(_span(f) * MAP_K))
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color8(8, 11, 18))
	var rect := func(r, col: Color):
		var a := _pre(r.minX, r.minZ); var b := _pre(r.maxX, r.maxZ)
		var x0 := int(round(a.x)); var y0 := int(round(a.y))
		var w := maxi(1, int(round(b.x)) - x0); var h := maxi(1, int(round(b.y)) - y0)
		var rr := Rect2i(x0, y0, w, h).intersection(Rect2i(0, 0, N, N))
		if rr.size.x <= 0 or rr.size.y <= 0: return
		if col.a >= 1.0: img.fill_rect(rr, col); return
		# one scratch image per colour, shared by every floor (grown when a bigger plan needs it)
		var sc: Image = _solids.get(col)
		if sc == null or sc.get_width() < rr.size.x or sc.get_height() < rr.size.y:
			sc = Image.create(N, N, false, Image.FORMAT_RGBA8); sc.fill(col); _solids[col] = sc
		img.blend_rect(sc, Rect2i(Vector2i.ZERO, rr.size), rr.position)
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
	_f = keep
	return ImageTexture.create_from_image(img)

func _min(f: int) -> float: return -C.CITY_EXT if f == C.GROUND else C.XMIN
func _span(f: int) -> float: return C.CITY_EXT * 2 + 4 if f == C.GROUND else SPAN
func _pre(x: float, z: float, f := -1) -> Vector2:
	var m := _min(_f if f < 0 else f)
	return Vector2((x - m + 2) * MAP_K, (z - m + 2) * MAP_K)
func _mp(x: float, z: float) -> Vector2:
	var v := _view
	return Vector2((x - v.cx) * v.k + v.sz / 2.0, (z - v.cz) * v.k + v.sz / 2.0)

func cycleMap() -> void:
	ui("map" if not showMap or mapMode == "mini" else "back")
	if not showMap: showMap = true; mapMode = "mini"
	elif mapMode == "mini": mapMode = "full"
	else: showMap = false; mapMode = "mini"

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
	var tex: Texture2D = floorMapTexture(f)
	if tex == null: return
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
	_consKey = ""
	renderConsole(state)
	el.console.visible = true

func closeConsole() -> void:
	el.console.visible = false

var _consKey := ""
## Rebuilds the console only when what it shows changed: main calls it twice a second, and a full
## render (76 style boxes, 7 rich-text parses) cost 2.3 ms each time (P12).
func renderConsole(s: Dictionary) -> void:
	var key := str([s.power, ceili(s.camCooldown), ceili(s.paCooldown), s.get("camInfo", ""), s.lit, s.elevator, s.hatch, s.radioDone])
	if key == _consKey: return
	_consKey = key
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
