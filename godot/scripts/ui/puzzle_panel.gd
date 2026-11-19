class_name PuzzlePanel
extends Control
## The mouse UI for the ten escape puzzles, styled like the operations console.
## open(def): def = {type, title, html, data, onSolve: Callable, onWrong: Callable(kind), onBeep: Callable(i)}
## Types: keypad, lights, wheels, radio, safe, pipes, simon, wires, binary, code.
## The game stays live behind it: the lion keeps moving while you think.

const BLUE := Color(90 / 255.0, 180 / 255.0, 1.0)
const GOOD := Color("#6dff9a")
const BAD := Color("#ff6a4a")
const TEXT := Color("#cfe9ff")
const PAD_COLORS := [Color("#ff4a3a"), Color("#3fa8ff"), Color("#ffd23a"), Color("#4aff7a")]
const WIRE_COLORS := [Color("#ff3a2a"), Color("#3a7aff"), Color("#ffd23a"), Color("#3ad26a")]

var hud: Hud
var def: Dictionary = {}
var type := ""
var _panel: PanelContainer
var _box: VBoxContainer
var _status: Label
var _ui := {}
var _done := false
var _lockT := 0.0
var _t := 0.0

func _init(h: Hud) -> void:
	hud = h
	name = "Puzzle"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var cc := CenterContainer.new(); cc.set_anchors_preset(Control.PRESET_FULL_RECT); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cc)
	_panel = PanelContainer.new()
	var ps := hud._sb(Color(3 / 255.0, 14 / 255.0, 22 / 255.0, 0.95), 4, Color(BLUE, 0.35), 1, 22, 18)
	ps.shadow_color = Color(40 / 255.0, 140 / 255.0, 1, 0.15); ps.shadow_size = 30
	_panel.add_theme_stylebox_override("panel", ps)
	_panel.custom_minimum_size.x = 520
	cc.add_child(_panel)

var isOpen: bool:
	get: return visible

# ---------------------------------------------------------------- open / close
func open(d: Dictionary) -> void:
	def = d; type = d.type; _done = false; _lockT = 0.0; _ui = {}
	for c in _panel.get_children(): c.queue_free()
	_box = VBoxContainer.new(); _box.add_theme_constant_override("separation", 10); _panel.add_child(_box)
	var head := HBoxContainer.new(); _box.add_child(head)
	hud._label(head, d.title, hud._font("oswald", 600, 1.9), 15, Color("#8fd0ff"), true)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; head.add_child(sp)
	_status = hud._label(head, "", hud._font("mono", 400, 0.78), 12, GOOD)
	if d.get("html", "") != "": _text(_box, d.html, 13, Color("#9cc6e6"))
	match type:
		"keypad": _buildKeypad()
		"lights": _buildLights()
		"wheels": _buildWheels()
		"radio": _buildRadio()
		"safe": _buildSafe()
		"pipes": _buildPipes()
		"simon": _buildSimon()
		"wires": _buildWires()
		"binary": _buildBinary()
		"code": _buildCode()
	_buildHints()
	var foot := "Press <kbd>Esc</kbd> to step away." if type == "wheels" else "Press <kbd>E</kbd> or <kbd>Esc</kbd> to step away. <kbd>H</kbd> for a hint."
	var f := hud._rtl(_box, {"font": hud._font("mono"), "size": 11, "color": Color("#6f9bbd"), "wrap": false, "tags": {"kbd": hud._kbd()}})
	hud._html(f, foot + " The lion doesn't wait while you think.")
	visible = true

func close() -> void:
	visible = false
	def = {}

func _solve(msg: String) -> void:
	if _done: return
	_done = true
	_setStatus(msg, GOOD)
	var cb: Callable = def.onSolve
	get_tree().create_timer(0.9, false).timeout.connect(func(): if cb.is_valid(): cb.call())

func _wrong(msg: String, kind := "") -> void:
	if _done: return   # solved: the 0.9 s before the panel closes doesn't count against you
	_setStatus(msg, BAD)
	if kind != "" and def.has("onWrong"): def.onWrong.call(kind)
	_wrongs += 1
	if _wrongs >= 2 and _hintBtn and _hintsUsed == 0: _hintBtn.text = "STUCK? GET A HINT"

# ---------------------------------------------------------------- hints
## def.hint(level) -> String gives hint 1..def.hintMax; def.hintsUsed are shown again on reopening.
var _hintBtn: Button
var _hintText: RichTextLabel
var _hintsUsed := 0
var _wrongs := 0

func _buildHints() -> void:
	_hintBtn = null; _hintText = null; _wrongs = 0
	if not def.has("hint"): return
	_hintsUsed = def.get("hintsUsed", 0)
	_hintText = _text(_box, "", 13, Color("#ffd27a"))
	var r := _row(_box)
	_hintBtn = _btn(r, "", showHint, 220, 30, 12)
	_hintsShow()

## The next hint, or (once all are out) the last one worked out again for the current state.
func showHint() -> void:
	if not _hintBtn or _done: return
	_hintsUsed = mini(_hintsUsed + 1, def.hintMax)
	def.hint.call(_hintsUsed)
	_hintsShow()

func _hintsShow() -> void:
	var mx: int = def.hintMax
	var lines: Array = []
	for lv in range(1, _hintsUsed + 1): lines.append("<b>Hint %d.</b> %s" % [lv, def.hint.call(lv)])
	_hintText.visible = _hintsUsed > 0
	hud._html(_hintText, "<br>".join(lines))
	_hintBtn.text = "HINT %d/%d" % [_hintsUsed + 1, mx] if _hintsUsed < mx else "UPDATE LAST HINT"

func _setStatus(t: String, c: Color) -> void:
	_status.text = t; _status.add_theme_color_override("font_color", c)

# ---------------------------------------------------------------- small widgets
func _text(parent: Node, html: String, size := 13, color := TEXT) -> RichTextLabel:
	var r := hud._rtl(parent, {"font": hud._font("mono"), "size": size, "color": color, "line": 5, "tags": {"b": {"font": hud._font("mono", 700)}, "i": {"font": hud._font("mono", 700), "color": Color("#ffd27a")}, "kbd": hud._kbd()}})
	r.custom_minimum_size.x = 470
	hud._html(r, html)
	return r

func _btn(parent: Node, text: String, cb: Callable, w := 0.0, h := 0.0, size := 13) -> Button:
	var b := Button.new(); b.text = text; b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", hud._font("mono", 700)); b.add_theme_font_size_override("font_size", size)
	_style(b, Color(60 / 255.0, 150 / 255.0, 1, 0.15), Color(BLUE, 0.45))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]: b.add_theme_color_override(k, TEXT)
	b.custom_minimum_size = Vector2(w, h)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _style(b: Button, bg: Color, border: Color) -> void:
	for s in ["normal", "pressed", "disabled", "focus"]: b.add_theme_stylebox_override(s, hud._sb(bg, 3, border, 1, 10, 6))
	b.add_theme_stylebox_override("hover", hud._sb(Color(minf(1, bg.r * 1.25), minf(1, bg.g * 1.25), minf(1, bg.b * 1.25), minf(1, bg.a + 0.1)), 3, border, 1, 10, 6))

func _big(parent: Node, text: String, size := 30, color := TEXT) -> Label:
	var l := hud._label(parent, text, hud._font("mono", 700), size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _row(parent: Node, sep := 8, center := true) -> HBoxContainer:
	var r := HBoxContainer.new(); r.add_theme_constant_override("separation", sep)
	if center: r.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(r)
	return r

func _wheel(parent: Node, get_text: Callable, step: Callable) -> Label:
	var col := VBoxContainer.new(); col.add_theme_constant_override("separation", 4); parent.add_child(col)
	_btn(col, "▲", func(): step.call(1), 54, 30)
	var l := _big(col, get_text.call(), 30)
	var bg := PanelContainer.new(); bg.add_theme_stylebox_override("panel", hud._sb(Color(0, 0, 0, 0.45), 3, Color(BLUE, 0.3), 1, 4, 2))
	col.remove_child(l); bg.add_child(l); col.add_child(bg)
	_btn(col, "▼", func(): step.call(-1), 54, 30)
	return l

# ---------------------------------------------------------------- keyboard
## Called by main before its own E / Esc handling. Returns true when the key was used.
func key(e: InputEventKey) -> bool:
	if not visible or _done: return false
	var k := e.physical_keycode
	if k == KEY_H and type != "wheels": showHint(); return true
	match type:
		"keypad":
			if k >= KEY_0 and k <= KEY_9: _keyDigit(str(k - KEY_0)); return true
			if k >= KEY_KP_0 and k <= KEY_KP_9: _keyDigit(str(k - KEY_KP_0)); return true
			if k == KEY_BACKSPACE: _ui.entry = _ui.entry.substr(0, maxi(0, _ui.entry.length() - 1)); _keyShow(); return true
			if k == KEY_ENTER or k == KEY_KP_ENTER: _keyEnter(); return true
		"wheels":
			# letters by what the key types, not where it sits: RAJAH on AZERTY is not RQJQH (B39)
			var lk: int = e.keycode if e.keycode != KEY_NONE else k
			if lk >= KEY_A and lk <= KEY_Z:
				_ui.letters[_ui.cur] = lk - KEY_A
				_ui.cur = mini(_ui.cur + 1, _ui.letters.size() - 1); _wheelsShow(); return true
			if k == KEY_BACKSPACE or k == KEY_LEFT: _ui.cur = maxi(0, _ui.cur - 1); _wheelsShow(); return true
			if k == KEY_RIGHT: _ui.cur = mini(_ui.letters.size() - 1, _ui.cur + 1); _wheelsShow(); return true
			if k == KEY_UP or k == KEY_DOWN:
				_ui.letters[_ui.cur] = (_ui.letters[_ui.cur] + (1 if k == KEY_UP else 25)) % 26; _wheelsShow(); return true
			if k == KEY_ENTER or k == KEY_KP_ENTER: _wheelsTry(); return true
	return false

# ---------------------------------------------------------------- 1 · keypad
func _buildKeypad() -> void:
	_ui.entry = ""
	var disp := PanelContainer.new(); disp.add_theme_stylebox_override("panel", hud._sb(Color(0.02, 0.05, 0.03, 1), 3, Color(GOOD, 0.3), 1, 12, 6))
	_box.add_child(disp)
	_ui.disp = _big(disp, "", 32, GOOD)
	var grid := GridContainer.new(); grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8); grid.add_theme_constant_override("v_separation", 8)
	var c := CenterContainer.new(); c.add_child(grid); _box.add_child(c)
	for t in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "CLR", "0", "OK"]:
		var tt: String = t
		_btn(grid, t, func():
			if tt == "CLR": _ui.entry = ""; _keyShow()
			elif tt == "OK": _keyEnter()
			else: _keyDigit(tt), 70, 46, 18)
	_keyShow()

func _keyDigit(d: String) -> void:
	if _lockT > 0 or _ui.entry.length() >= 4: return
	_ui.entry += d; _keyShow()
	if def.has("onBeep"): def.onBeep.call(0)

func _keyShow() -> void:
	var s := ""
	for i in 4: s += (_ui.entry[i] if i < _ui.entry.length() else "_") + " "
	_ui.disp.text = s.strip_edges()
	_ui.disp.add_theme_color_override("font_color", GOOD)

func _keyEnter() -> void:
	if _lockT > 0: return
	if _ui.entry == def.data.code: _ui.disp.text = "OPEN"; _solve("ACCESS GRANTED")
	else:
		_ui.entry = ""; _ui.disp.text = "DENIED"; _ui.disp.add_theme_color_override("font_color", BAD)
		_lockT = 2.0
		_wrong("WRONG CODE · LOCKED 2 s", "buzz")

# ---------------------------------------------------------------- 2 · breaker panel
func _buildLights() -> void:
	_ui.state = def.data.state
	var grid := GridContainer.new(); grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10); grid.add_theme_constant_override("v_separation", 10)
	var c := CenterContainer.new(); c.add_child(grid); _box.add_child(c)
	_ui.btns = []
	for i in 9:
		var ii := i
		var b := _btn(grid, "", func():
			if _done: return
			PuzzleLogic.lightsPress(_ui.state, ii); _lightsShow()
			if def.has("onBeep"): def.onBeep.call(1)
			if PuzzleLogic.lightsSolved(_ui.state): _solve("ALL CIRCUITS CLOSED"), 96, 64, 15)
		_ui.btns.append(b)
	_lightsShow()

func _lightsShow() -> void:
	var on := 0
	for i in 9:
		var b: Button = _ui.btns[i]
		var v: bool = _ui.state[i]
		if v: on += 1
		b.text = "ON" if v else "OFF"
		_style(b, Color(GOOD, 0.25) if v else Color(BAD, 0.12), Color(GOOD, 0.7) if v else Color(BAD, 0.5))
		for k in ["font_color", "font_hover_color", "font_pressed_color"]: b.add_theme_color_override(k, Color("#c9ffdd") if v else Color("#ffb8a8"))
	if not _done: _setStatus("%d/9 CLOSED" % on, TEXT)

# ---------------------------------------------------------------- 3 · console login
func _buildWheels() -> void:
	var n: int = def.data.answer.length()
	_ui.letters = []; _ui.labels = []; _ui.cur = 0
	for i in n: _ui.letters.append(0)
	var r := _row(_box, 6)
	for i in n:
		var ii := i
		var l := _wheel(r, func(): return "A", func(d):
			_ui.cur = ii
			_ui.letters[ii] = (_ui.letters[ii] + d + 26) % 26; _wheelsShow())
		_ui.labels.append(l)
	var r2 := _row(_box)
	_btn(r2, "LOG IN", _wheelsTry, 140, 36)
	_wheelsShow()

func _wheelsShow() -> void:
	for i in _ui.labels.size():
		var l: Label = _ui.labels[i]
		l.text = char(65 + _ui.letters[i])
		l.add_theme_color_override("font_color", Color("#ffd27a") if i == _ui.cur else TEXT)

func _wheelsTry() -> void:
	var s := ""
	for v in _ui.letters: s += char(65 + v)
	if s == def.data.answer: _solve("WELCOME, SUPERVISOR")
	else: _wrong("ACCESS DENIED", "deny")

# ---------------------------------------------------------------- 4 · radio
func _buildRadio() -> void:
	_ui.c = 0; _ui.f = 0
	var disp := PanelContainer.new(); disp.add_theme_stylebox_override("panel", hud._sb(Color(0.02, 0.03, 0.06, 1), 3, Color(BLUE, 0.3), 1, 12, 6))
	_box.add_child(disp)
	_ui.freq = _big(disp, "", 30, Color("#9fd4ff"))
	var meterBg := Panel.new(); meterBg.custom_minimum_size = Vector2(470, 18)
	meterBg.add_theme_stylebox_override("panel", hud._sb(Color(0, 0, 0, 0.5), 2, Color(BLUE, 0.3), 1))
	_box.add_child(meterBg)
	var bar := ColorRect.new(); bar.color = GOOD; bar.position = Vector2(2, 2); bar.size = Vector2(0, 14); meterBg.add_child(bar)
	_ui.bar = bar
	_ui.noise = _text(_box, "", 12, Color("#6f9bbd"))
	var r := _row(_box, 30)
	for k in [["COARSE", "c"], ["FINE", "f"]]:
		var col := VBoxContainer.new(); r.add_child(col)
		hud._label(col, k[0], hud._font("oswald", 600, 1.6), 11, Color("#8fd0ff")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var rr := _row(col, 6)
		var key: String = k[1]
		_btn(rr, "◀", func(): _ui[key] = (_ui[key] + 9) % 10; _radioShow(), 50, 36)
		_btn(rr, "▶", func(): _ui[key] = (_ui[key] + 1) % 10; _radioShow(), 50, 36)
	var r2 := _row(_box)
	_btn(r2, "TRANSMIT", func():
		if _ui.c == def.data.target.coarse and _ui.f == def.data.target.fine: _solve("CHANNEL OPEN")
		else: _wrong("NO ANSWER · ONLY STATIC", "static"), 160, 36)
	_radioShow()

func _radioShow() -> void:
	_ui.freq.text = PuzzleLogic.radioFreq(_ui.c, _ui.f)
	_ui.sig = PuzzleLogic.radioSignal(_ui.c, _ui.f, def.data.target)
	if def.has("onBeep"): def.onBeep.call(2)

# ---------------------------------------------------------------- 5 · safe
func _buildSafe() -> void:
	_ui.v = [0, 0, 0]; _ui.labels = []
	var r := _row(_box, 18)
	for i in 3:
		var ii := i
		var col := VBoxContainer.new(); r.add_child(col)
		hud._label(col, ["1st · RIGHT", "2nd · LEFT", "3rd · RIGHT"][i], hud._font("oswald", 600, 1.4), 11, Color("#8fd0ff")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var l := _wheel(col, func(): return "00", func(d):
			_ui.v[ii] = (_ui.v[ii] + d + 40) % 40; _safeShow()
			if def.has("onBeep"): def.onBeep.call(3))
		_ui.labels.append(l)
		var rr := _row(col, 4)
		_btn(rr, "−5", func(): _ui.v[ii] = (_ui.v[ii] + 35) % 40; _safeShow(), 46, 26, 11)
		_btn(rr, "+5", func(): _ui.v[ii] = (_ui.v[ii] + 5) % 40; _safeShow(), 46, 26, 11)
	var r2 := _row(_box)
	_btn(r2, "TURN THE HANDLE", func():
		if _ui.v == def.data.combo: _solve("CLICK · IT OPENS")
		else: _wrong("THE HANDLE WON'T TURN", "clunk"), 200, 36)
	_safeShow()

func _safeShow() -> void:
	for i in 3: _ui.labels[i].text = "%02d" % _ui.v[i]

# ---------------------------------------------------------------- 6 · pipes
class PipeGrid:
	extends Control
	var panel
	var g: Dictionary
	const CELL := 76.0
	func _init(p, grid: Dictionary) -> void:
		panel = p; g = grid
		custom_minimum_size = Vector2(g.w * CELL + 60, g.h * CELL)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			var p: Vector2 = e.position - Vector2(30, 0)
			var x := int(p.x / CELL)
			var y := int(p.y / CELL)
			if p.x < 0 or x >= g.w or y >= g.h: return
			var t: Dictionary = g.tiles[y * g.w + x]
			t.r = (t.r + (1 if e.button_index == MOUSE_BUTTON_LEFT else 3)) % 4
			queue_redraw(); panel._pipesChanged()
	func _draw() -> void:
		var flow := PuzzleLogic.pipesFlow(g)
		var wet: Dictionary = flow.wet
		var o := Vector2(30, 0)
		for y in g.h:
			for x in g.w:
				var r := Rect2(o + Vector2(x * CELL + 3, y * CELL + 3), Vector2(CELL - 6, CELL - 6))
				draw_rect(r, Color(0, 0, 0, 0.5))
				draw_rect(r, Color(0.35, 0.7, 1, 0.25), false, 1.0)
				var c := r.get_center()
				var m := PuzzleLogic.pipeAt(g, x, y)
				var col := Color("#3fa8ff") if wet.has(Vector2i(x, y)) else Color("#8a93a6")
				for d in PuzzleLogic.DIRS:
					if m & d[2]: draw_line(c, c + Vector2(d[0], d[1]) * (CELL / 2), col, 12.0)
				draw_circle(c, 7.0, col)
		# inlet (pump) and outlet (hatch rams)
		var yi: float = g.src * CELL + CELL / 2
		var yo: float = g.dst * CELL + CELL / 2
		draw_line(Vector2(0, yi), Vector2(30, yi), Color("#3fa8ff"), 12.0)
		draw_line(Vector2(o.x + g.w * CELL, yo), Vector2(o.x + g.w * CELL + 30, yo), Color("#3fa8ff") if flow.done else Color("#8a93a6"), 12.0)

func _buildPipes() -> void:
	var c := CenterContainer.new(); _box.add_child(c)
	_ui.grid = PipeGrid.new(self, def.data.grid); c.add_child(_ui.grid)
	_setStatus("PRESSURE 0 %", TEXT)

func _pipesChanged() -> void:
	if _done: return
	if def.has("onBeep"): def.onBeep.call(4)
	var fl := PuzzleLogic.pipesFlow(def.data.grid)
	if fl.done:
		_solve("PRESSURE 100 %")
	else: _setStatus("PRESSURE %d %%" % roundi(100.0 * fl.wet.size() / (def.data.grid.w * def.data.grid.h) * 0.6), TEXT)

# ---------------------------------------------------------------- 7 · hatch lock (memory)
const SIMON_ROUNDS := [4, 5, 6]
func _buildSimon() -> void:
	# the pattern and the round live in def.data, so stepping away doesn't throw them out
	var sd: Dictionary = def.data
	if not sd.has("seq"): sd.seq = PuzzleLogic.simonSequence(SIMON_ROUNDS[-1]); sd.round = 0
	_ui.round = sd.round; _ui.seq = sd.seq; _ui.input = 0
	_ui.play = -1.0; _ui.lit = -1; _ui.litT = 0.0
	var grid := GridContainer.new(); grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12); grid.add_theme_constant_override("v_separation", 12)
	var c := CenterContainer.new(); c.add_child(grid); _box.add_child(c)
	_ui.pads = []
	for i in 4:
		var ii := i
		var b := _btn(grid, "", func(): _simonPress(ii), 120, 84)
		_ui.pads.append(b)
	var r := _row(_box)
	_ui.start = _btn(r, "PLAY THE PATTERN", func(): _simonPlay(), 200, 36)
	_simonPads()
	_setStatus("ROUND %d/3" % (_ui.round + 1), TEXT)

func _simonPads() -> void:
	for i in 4:
		var on: bool = _ui.lit == i
		var col: Color = PAD_COLORS[i]
		_style(_ui.pads[i], Color(col, 0.9 if on else 0.18), Color(col, 1.0 if on else 0.5))

func _simonPlay() -> void:
	if _done or _ui.play >= 0: return
	_ui.play = 0.0; _ui.input = 0
	_setStatus("WATCH…", Color("#ffd27a"))

func _simonPress(i: int) -> void:
	if _done or _ui.play >= 0: return
	_ui.lit = i; _ui.litT = 0.25; _simonPads()
	if def.has("onBeep"): def.onBeep.call(10 + i)
	var n: int = SIMON_ROUNDS[_ui.round]
	if _ui.input >= n: return
	if _ui.seq[_ui.input] != i:
		_ui.round = 0; _ui.input = 0; _ui.seq = PuzzleLogic.simonSequence(SIMON_ROUNDS[-1])
		def.data.seq = _ui.seq; def.data.round = 0
		_wrong("WRONG · ALARM · NEW PATTERN", "alarm")
		if _hintText: _hintsShow()   # "this round" changed (B32)
		return
	_ui.input += 1
	if _ui.input == n:
		_ui.round += 1; _ui.input = 0; def.data.round = mini(_ui.round, SIMON_ROUNDS.size() - 1)
		if _ui.round >= SIMON_ROUNDS.size(): _solve("LOCK RELEASED")
		else: _setStatus("ROUND %d/3 · PLAY THE NEXT ONE" % (_ui.round + 1), GOOD)
		if _hintText and not _done: _hintsShow()

func _process(dt: float) -> void:
	if not visible: return
	_t += dt
	_lockT = maxf(0, _lockT - dt)
	if type == "radio" and _ui.has("bar"):
		var s: float = _ui.sig
		var j := s + (randf() - 0.5) * 0.12 * (1.0 - s) # needle jitters, steadies when close
		_ui.bar.size.x = clampf(j, 0.02, 1.0) * 466
		# clear only on the exact frequency (one step off is 0.978), the only one that answers
		_ui.bar.color = GOOD if s >= 0.999 else (Color("#ffd27a") if s > 0.6 else BAD)
		_ui.noise.text = "…clear voice: \"…units, stand by…\"" if s >= 0.999 else ("…broken words under the hiss…" if s > 0.75 else ("…hiss…crackle…" if s > 0.3 else "…static…"))
	if type == "simon" and _ui.has("pads"):
		if _ui.litT > 0:
			_ui.litT -= dt
			if _ui.litT <= 0: _ui.lit = -1; _simonPads()
		if _ui.play >= 0:
			var n: int = SIMON_ROUNDS[_ui.round]
			var prev := int(_ui.play / 0.6)
			var first: bool = _ui.play == 0.0
			_ui.play += minf(dt, 0.25)   # a hitch must not skip a pad of the pattern
			var k := int(_ui.play / 0.6)
			if k != prev or first:
				if k < n:
					_ui.lit = _ui.seq[k]; _ui.litT = 0.4; _simonPads()
					if def.has("onBeep"): def.onBeep.call(10 + _ui.seq[k])
			if k >= n + 1:
				_ui.play = -1.0
				_setStatus("ROUND %d/3 · YOUR TURN" % (_ui.round + 1), TEXT)

# ---------------------------------------------------------------- 8 · wires
func _buildWires() -> void:
	_ui.p = [-1, -1, -1, -1]; _ui.rows = []
	var clues := "<b>Wiring note (taped inside the lid):</b><br>" + "<br>".join(def.data.clues.map(func(c): return "· " + PuzzleLogic.wireClueText(c)))
	_text(_box, clues, 13, Color("#ffd27a"))
	for w in 4:
		var ww := w
		var r := _row(_box, 6, false)
		var sw := ColorRect.new(); sw.color = WIRE_COLORS[w]; sw.custom_minimum_size = Vector2(60, 14); sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(sw)
		var nl := hud._label(r, PuzzleLogic.WIRES[w], hud._font("mono", 700), 13, TEXT); nl.custom_minimum_size.x = 80
		var bs: Array = []
		for t in 4:
			var tt := t
			bs.append(_btn(r, "T%d" % (t + 1), func(): _ui.p[ww] = tt; _wiresShow(), 64, 32))
		_ui.rows.append(bs)
	var r2 := _row(_box)
	_btn(r2, "CLOSE THE CIRCUIT", func():
		if _ui.p.has(-1): _wrong("CONNECT ALL FOUR WIRES"); return
		for t in 4:
			if _ui.p.count(t) > 1: _wrong("TWO WIRES ON T%d" % (t + 1)); return
		if _ui.p == def.data.answer: _solve("PAD LIGHTS ON")
		else: _wrong("SPARK · BREAKER TRIPPED", "spark"), 200, 36)
	_wiresShow()

func _wiresShow() -> void:
	for w in 4:
		for t in 4:
			var on: bool = _ui.p[w] == t
			_style(_ui.rows[w][t], Color(WIRE_COLORS[w], 0.55) if on else Color(60 / 255.0, 150 / 255.0, 1, 0.12), WIRE_COLORS[w] if on else Color(BLUE, 0.35))

# ---------------------------------------------------------------- 9 · landing beacon
func _buildBinary() -> void:
	_ui.bits = [false, false, false, false]; _ui.btns = []
	var r := _row(_box, 14)
	for i in 4:
		var ii := i
		var col := VBoxContainer.new(); r.add_child(col)
		_big(col, str([8, 4, 2, 1][i]), 20, Color("#8fd0ff"))
		_ui.btns.append(_btn(col, "", func():
			_ui.bits[ii] = not _ui.bits[ii]; _binaryShow()
			if def.has("onBeep"): def.onBeep.call(5), 76, 90, 15))
	var r2 := _row(_box)
	_btn(r2, "SET CHANNEL", func():
		var v := 0
		for i in 4:
			if _ui.bits[i]: v += [8, 4, 2, 1][i]
		if v == def.data.channel: _solve("PILOT: BEACON RECEIVED")
		else: _wrong("PILOT: NEGATIVE, WRONG CHANNEL", "static"), 180, 36)
	_binaryShow()

func _binaryShow() -> void:
	for i in 4:
		var on: bool = _ui.bits[i]
		var b: Button = _ui.btns[i]
		b.text = "▲\nUP" if on else "DOWN\n▼"
		_style(b, Color(GOOD, 0.22) if on else Color(0, 0, 0, 0.35), Color(GOOD, 0.6) if on else Color(BLUE, 0.35))

# ---------------------------------------------------------------- 10 · flare locker
func _buildCode() -> void:
	var lines: Array = []
	for c in def.data.clues: lines.append("<b>%s</b> &nbsp; %s" % [" ".join(Array(c.guess.split(""))), PuzzleLogic.codeText(c.fb)])
	_text(_box, "<b>Scratched into the lid:</b><br>" + "<br>".join(lines), 14, Color("#ffd27a"))
	_ui.v = [0, 0, 0]; _ui.labels = []
	var r := _row(_box, 10)
	for i in 3:
		var ii := i
		_ui.labels.append(_wheel(r, func(): return "0", func(d):
			_ui.v[ii] = (_ui.v[ii] + d + 10) % 10; _codeShow()
			if def.has("onBeep"): def.onBeep.call(3)))
	var r2 := _row(_box)
	_btn(r2, "PULL THE SHACKLE", func():
		var s := "%d%d%d" % _ui.v
		if s == def.data.code: _solve("THE PADLOCK SPRINGS OPEN")
		else: _wrong("STILL LOCKED", "clunk"), 200, 36)
	_codeShow()

func _codeShow() -> void:
	for i in 3: _ui.labels[i].text = str(_ui.v[i])
