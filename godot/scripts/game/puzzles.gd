class_name Puzzles
extends RefCounted
## The ten puzzles that stand between you and the helicopter. Breaking the exit glass doesn't get
## you out (it's too thick); getting out is earned, one lock at a time:
##   1 door    Operations door keypad   code = opening date on the plaque in the Grand Atrium (DDMM)
##   2 breaker Breaker panel            3 x 3 levers, each flips its neighbours ("lights out")
##   3 login   Console login            password = the lion's name on the show poster by the cage
##   4 radio   Radio tuning             find the emergency frequency by ear (signal meter)
##   5 safe    Security safe            combination torn in three, hidden on three floors
##   6 pump    Hatch hydraulics         rotate pipe valves so the pump reaches the hatch rams
##   7 hatch   Hatch lock               keycard from the safe, then repeat the release pattern
##   8 wires   Helipad lights           wire the junction box from a logic note
##   9 beacon  Landing beacon           pilot's channel on four levers worth 8, 4, 2 and 1
##  10 flare   Flare locker             "crack the code" padlock riddle
## Values are new every run. The rules live in PuzzleLogic, the UI in PuzzlePanel; this class holds
## the state, builds the props and clues in the world, and answers main's interaction checks.

const ORDER := ["door", "breaker", "login", "radio", "safe", "pump", "hatch", "wires", "beacon", "flare"]
const TITLES := {
	"door": "Operations door", "breaker": "Main breakers", "login": "Console login", "radio": "Emergency radio",
	"safe": "Security safe", "pump": "Hatch hydraulics", "hatch": "Roof hatch lock", "wires": "Helipad lights",
	"beacon": "Landing beacon", "flare": "Flare locker",
}

var main
var solved := {}
var data := {}
var notesFound: Array = [false, false, false]
var noteFloors: Array = []
var hasCard := false
var hasFlare := false
var readPlaque := false
var readPoster := false
var seen := {}        # id -> true once you've tried that lock (the objective then names its clue)
var hintLevel := {}   # id -> how many hints you've asked for there (0..3)

# where things are (world x/z; floor-relative y)
var DOOR := {}      # Operations door: slab + keypad on the corridor side
var PLAQUE := {}
var POSTER := {}
var SAFE := {}
var PUMP := {}
var HATCHLOCK := {}
var WIRES := {}
var BEACON := {}
var FLARES := {}

var door: Dictionary = {}      # {mesh, collider, lamp, open: 0..1}
var _plaqueLabel: Label3D      # the clue texts, repainted when a restart rolls new values
var _posterLabel: Label3D
var lamps := {}                # id -> Material (red until solved, then green)
var padLightsOn := false

func _init(m) -> void:
	main = m
	_newRun()
	var front: float = C.OPS.rect.maxZ   # the Operations front wall (north side of the west wing)
	DOOR = {"f": C.OPS.f, "x": C.OPS.door.x, "z": front, "kx": C.OPS.door.x + 1.45, "kz": front + 0.18, "spot": {"x": C.OPS.door.x + 0.6, "z": front + 1.0}}
	# outside the cage (bars at x = ±12) and off the stage (to x = -16.8), on the floor in front of
	# it, facing the west wing: either side of the gate's line (z = 0), so the lion's way out is clear
	PLAQUE = {"f": C.GROUND, "x": -17.4, "z": 3.6}
	POSTER = {"f": C.GROUND, "x": -17.4, "z": -3.6}
	SAFE = {"f": C.OPS.f, "x": C.OPS.rect.minX + 0.6, "z": C.OPS.rect.minZ + 5.5}
	var L: Dictionary = C.LADDER
	PUMP = {"f": C.TOP, "x": L.x + 2.25, "z": L.z + 6.6}
	HATCHLOCK = {"f": C.TOP, "x": L.x + 2.25, "z": L.z + 2.4}
	var HP: Dictionary = C.HELIPAD
	WIRES = {"f": C.ROOF, "x": HP.x - 9.5, "z": HP.z - 6.0}
	BEACON = {"f": C.ROOF, "x": HP.x - 9.5, "z": HP.z + 6.0}
	FLARES = {"f": C.ROOF, "x": HP.x, "z": HP.z - 9.6}

## Fresh values and nothing solved (start, and a restart).
func _newRun() -> void:
	solved = {}
	for id in ORDER: solved[id] = false
	data = {}
	notesFound = [false, false, false]; noteFloors = []
	hasCard = false; hasFlare = false; readPlaque = false; readPoster = false; padLightsOn = false
	seen = {}; hintLevel = {}
	data.date = PuzzleLogic.openingDate()
	data.lion = PuzzleLogic.lionName()
	data.radio = PuzzleLogic.radioTarget()
	data.combo = PuzzleLogic.safeCombo()
	data.channel = PuzzleLogic.beaconChannel()
	data.wires = PuzzleLogic.wiresGen()
	data.code = PuzzleLogic.codeGen()

## Restart in place (main.restartGame): new values, the props back to locked. The props and
## their colliders stay; only what play changed is put back.
func reset() -> void:
	_newRun()
	_plaqueLabel.text = _plaqueText()
	_posterLabel.text = data.lion
	for id in lamps: _setLamp(id, false)
	if lamps.has("beaconTop"): main._setLamp(lamps.beaconTop, 0x331111)
	door.open = 0.0; door.mesh.position.x = door.x0; door.collider.off = false

## After a load (main._applySave) set solved/data: the clue texts, lamps and the Ops door to match.
func refreshProps() -> void:
	_plaqueLabel.text = _plaqueText()
	_posterLabel.text = data.lion
	for id in lamps: if id != "beaconTop": _setLamp(id, solved.get(id, false))
	if solved.door:
		door.open = 1.0; door.mesh.position.x = door.x0 + 2.1; door.collider.off = true

func _plaqueText() -> String:
	var d: Dictionary = data.date
	return "HALVORSEN GALLERIA\n\nOpened to the public on\n%d %s %d\n\n\"A city under one roof\"" % [d.day, PuzzleLogic.MONTHS[d.month - 1], d.year]

func count() -> int:
	return ORDER.filter(func(id): return solved[id]).size()

# ---------------------------------------------------------------- props (built before the colliders are collected)
func _mat(c: int, o: Dictionary = {}) -> Material:
	var d := {"color": c, "roughness": 0.55, "metalness": 0.3}
	d.merge(o, true)
	return Mat.std(d)

func _box(f: int, w: float, h: float, d: float, x: float, y: float, z: float, mat: Material) -> MeshInstance3D:
	var m := Geo.mesh_node(Geo.box(w, h, d), mat)
	m.position = Vector3(x, f * C.H + y, z)
	main.add_child(m)
	return m

func _lamp(id: String, f: int, x: float, y: float, z: float) -> void:
	var m := Mat.basic({"color": 0xff2a1a})
	_box(f, 0.07, 0.07, 0.07, x, y, z, m)
	lamps[id] = m

func _setLamp(id: String, on: bool) -> void:
	if lamps.has(id): main._setLamp(lamps[id], 0x22ff66 if on else 0xff2a1a)

## Text you can read on a surface (shaded: you need light, or your flashlight, to see it).
func _text(f: int, text: String, x: float, y: float, z: float, yaw: float, size := 0.0045, col := Color(0.12, 0.1, 0.08)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/Inter.ttf")
	l.font_size = 64; l.pixel_size = size
	l.modulate = col; l.outline_size = 0
	l.shaded = true; l.double_sided = false
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector3(x, f * C.H + y, z); l.rotation.y = yaw
	main.add_child(l)
	return l

func buildProps(world: Dictionary) -> void:
	var floors: Array = world.floors
	var steel := _mat(0x3a4048, {"metalness": 0.7, "roughness": 0.4})
	var dark := _mat(0x1a1d22, {"metalness": 0.5})
	var panel := _mat(0x5a6068, {"metalness": 0.6})
	var brass := _mat(0x8a6a2a, {"metalness": 0.85, "roughness": 0.35})
	var paper := _mat(0xe8e2d4, {"metalness": 0.0, "roughness": 0.9})

	# 1 · Operations door: a steel slab in the doorway, keypad beside it on the corridor side
	var f: int = DOOR.f
	var slab := _box(f, 2.2, 2.4, 0.1, DOOR.x, 1.2, DOOR.z, _mat(0x2e3a48, {"metalness": 0.6, "roughness": 0.45}))
	var col: Dictionary = floors[f].collider(DOOR.x - 1.1, DOOR.x + 1.1, DOOR.z - 0.12, DOOR.z + 0.12, 2.4, true)
	_box(f, 0.24, 0.32, 0.05, DOOR.kx, 1.4, DOOR.kz, dark)
	_box(f, 0.18, 0.2, 0.02, DOOR.kx, 1.38, DOOR.kz + 0.03, panel)
	_lamp("door", f, DOOR.kx, 1.6, DOOR.kz + 0.04)
	var note := _box(f, 0.08, 0.08, 0.005, DOOR.kx + 0.17, 1.5, DOOR.kz + 0.03, _mat(0xffe45a, {"metalness": 0.0}))
	note.rotation.z = 0.15
	_text(f, "AUTHORISED STAFF ONLY", DOOR.x, 2.62, DOOR.z + 0.17, 0.0, 0.0011, Color(0.9, 0.9, 0.9))
	door = {"mesh": slab, "collider": col, "open": 0.0, "x0": DOOR.x}

	# clue for 1: the dedication plaque by the stage (bronze, on a stand, facing the west wing)
	var g: int = C.GROUND
	_box(g, 0.45, 1.05, 0.45, PLAQUE.x, 0.525, PLAQUE.z, dark)
	var pl := _box(g, 0.06, 0.62, 0.86, PLAQUE.x - 0.05, 1.32, PLAQUE.z, brass)
	pl.rotation.z = -0.25   # leaning back
	var t := _text(g, _plaqueText(), PLAQUE.x - 0.09, 1.33, PLAQUE.z, -PI / 2, 0.00095, Color(0.25, 0.18, 0.06))
	t.rotation.x = -0.25
	_plaqueLabel = t
	floors[g].collider(PLAQUE.x - 0.3, PLAQUE.x + 0.3, PLAQUE.z - 0.45, PLAQUE.z + 0.45, 1.6, "low")

	# clue for 3: the show poster on an easel
	_box(g, 0.08, 1.9, 0.08, POSTER.x + 0.2, 0.95, POSTER.z - 0.45, dark)
	_box(g, 0.08, 1.9, 0.08, POSTER.x + 0.2, 0.95, POSTER.z + 0.45, dark)
	_box(g, 0.04, 1.4, 1.0, POSTER.x, 1.35, POSTER.z, _mat(0x1a0a06, {"metalness": 0.0, "roughness": 0.8}))
	_text(g, "WILD NIGHTS", POSTER.x - 0.03, 1.9, POSTER.z, -PI / 2, 0.0021, Color(1.0, 0.45, 0.15))
	_text(g, "starring", POSTER.x - 0.03, 1.7, POSTER.z, -PI / 2, 0.0011, Color(0.9, 0.85, 0.7))
	_posterLabel = _text(g, data.lion, POSTER.x - 0.03, 1.45, POSTER.z, -PI / 2, 0.0034, Color(1.0, 0.8, 0.3))
	_text(g, "the king of the savannah\n\nTonight 21:00 · Grand Atrium", POSTER.x - 0.03, 0.98, POSTER.z, -PI / 2, 0.00085, Color(0.9, 0.85, 0.7))
	floors[g].collider(POSTER.x - 0.25, POSTER.x + 0.3, POSTER.z - 0.55, POSTER.z + 0.55, 1.9, "low")

	# 5 · the security safe in Operations, against the west wall
	f = SAFE.f
	_box(f, 0.8, 1.0, 0.8, SAFE.x, 0.5, SAFE.z, _mat(0x2a2e26, {"metalness": 0.75, "roughness": 0.35}))
	var dial := Geo.mesh_node(Geo.cylinder(0.09, 0.09, 0.05, 16), steel)
	dial.rotation.z = PI / 2; dial.position = Vector3(SAFE.x + 0.42, f * C.H + 0.62, SAFE.z); main.add_child(dial)
	_box(f, 0.03, 0.04, 0.22, SAFE.x + 0.41, 0.4, SAFE.z, steel)
	var tape := _box(f, 0.005, 0.16, 0.12, SAFE.x + 0.405, 0.85, SAFE.z - 0.22, paper)
	tape.rotation.x = 0.1
	floors[f].collider(SAFE.x - 0.4, SAFE.x + 0.4, SAFE.z - 0.4, SAFE.z + 0.4, 1.0, "low")

	# 6 + 7 · top floor service room: the hatch pump panel and the hatch lock by the ladder
	f = C.TOP
	_box(f, 0.12, 1.1, 1.4, PUMP.x + 0.1, 1.45, PUMP.z, panel)
	var gauge := Geo.mesh_node(Geo.cylinder(0.13, 0.13, 0.04, 18), _mat(0xe8e2d4, {"metalness": 0.0}))
	gauge.rotation.z = PI / 2; gauge.position = Vector3(PUMP.x + 0.02, f * C.H + 1.7, PUMP.z - 0.35); main.add_child(gauge)
	for k in 3: _box(f, 0.08, 0.12, 0.12, PUMP.x + 0.02, 1.25, PUMP.z + 0.05 + k * 0.22, _mat(0xa02a1a))
	_lamp("pump", f, PUMP.x + 0.03, 1.85, PUMP.z + 0.5)
	_text(f, "HATCH HYDRAULICS", PUMP.x + 0.035, 2.1, PUMP.z, -PI / 2, 0.0011, Color(0.9, 0.9, 0.9))
	_box(f, 0.08, 0.5, 0.4, HATCHLOCK.x + 0.12, 1.45, HATCHLOCK.z, dark)
	for k in 4:
		var cm := Mat.basic({"color": [0x6a1a14, 0x14306a, 0x6a5a14, 0x146a2a][k]})
		_box(f, 0.03, 0.08, 0.08, HATCHLOCK.x + 0.07, 1.55 - (k / 2) * 0.12, HATCHLOCK.z - 0.06 + (k % 2) * 0.12, cm)
	_box(f, 0.03, 0.02, 0.12, HATCHLOCK.x + 0.07, 1.3, HATCHLOCK.z, steel)   # card slot
	_lamp("hatch", f, HATCHLOCK.x + 0.07, 1.67, HATCHLOCK.z + 0.14)
	_text(f, "ROOF ACCESS", HATCHLOCK.x + 0.075, 1.78, HATCHLOCK.z, -PI / 2, 0.0007, Color(0.9, 0.9, 0.9))

	# 8 · 9 · 10 on the roof, around the helipad
	f = C.ROOF
	_box(f, 0.5, 1.3, 0.9, WIRES.x, 0.65, WIRES.z, panel)
	_lamp("wires", f, WIRES.x + 0.26, 1.2, WIRES.z + 0.3)
	_text(f, "PAD LIGHTING", WIRES.x + 0.26, 1.45, WIRES.z, PI / 2, 0.0009, Color(0.9, 0.9, 0.9))
	floors[f].collider(WIRES.x - 0.25, WIRES.x + 0.25, WIRES.z - 0.45, WIRES.z + 0.45, 1.3, "low")
	_box(f, 0.6, 1.1, 0.6, BEACON.x, 0.55, BEACON.z, panel)
	var mast := Geo.mesh_node(Geo.cylinder(0.05, 0.06, 2.6, 8), steel)
	mast.position = Vector3(BEACON.x, f * C.H + 2.4, BEACON.z); main.add_child(mast)
	lamps.beaconTop = Mat.basic({"color": 0x331111})
	var bt := Geo.mesh_node(Geo.sphere(0.14, 10, 8), lamps.beaconTop)
	bt.position = Vector3(BEACON.x, f * C.H + 3.75, BEACON.z); main.add_child(bt)
	_lamp("beacon", f, BEACON.x + 0.31, 0.95, BEACON.z + 0.2)
	_text(f, "LANDING BEACON", BEACON.x + 0.31, 1.2, BEACON.z, PI / 2, 0.0008, Color(0.9, 0.9, 0.9))
	floors[f].collider(BEACON.x - 0.3, BEACON.x + 0.3, BEACON.z - 0.3, BEACON.z + 0.3, 1.1, "low")
	_box(f, 1.1, 0.6, 0.5, FLARES.x, 0.3, FLARES.z, _mat(0xb02018, {"metalness": 0.3}))
	_box(f, 0.1, 0.12, 0.04, FLARES.x, 0.45, FLARES.z + 0.27, steel)
	_text(f, "SIGNAL FLARES", FLARES.x, 0.66, FLARES.z + 0.26, 0.0, 0.0011, Color(0.95, 0.95, 0.95))
	floors[f].collider(FLARES.x - 0.55, FLARES.x + 0.55, FLARES.z - 0.25, FLARES.z + 0.25, 0.6, "low")

## The torn safe note: three scraps on the counters of open stores on three different floors.
func placeNotes(stores: Array, avoid: Array) -> void:
	var floorsWith: Array = []
	for f in C.FLOORS:
		if f == C.OPS.f or not stores.any(func(s): return s.f == f): continue
		floorsWith.append(f)
	var pref := floorsWith.filter(func(f): return not avoid.has(f))
	if pref.size() < 3: pref = floorsWith
	noteFloors = U.shuffle(pref.duplicate()).slice(0, 3)
	noteFloors.sort()
	for i in 3:
		var st: Dictionary = U.pick(stores.filter(func(s): return s.f == noteFloors[i]))
		main.makePickup("note", st.f, st.counter.x + 0.4, st.counter.y, st.counter.z)
		main.pickups[-1].piece = i

func takeNote(i: int) -> void:
	notesFound[i] = true
	var v: int = data.combo[i]
	var n := notesFound.count(true)
	main.hud.toast("Torn note %d/3" % n)
	main.hud.say([["sys", "A scrap of paper: <b>%s · %s</b>" % [["1st (right)", "2nd (left)", "3rd (right)"][i], PuzzleLogic.safePieceText(i, v)]],
		["you", "That's the guard's handwriting. A piece of the safe combination." if n < 3 else "That's all three pieces. Back to the safe in Operations."]])

# ---------------------------------------------------------------- per-frame
func update(dt: float) -> void:
	if solved.door and door.open < 1:
		door.open = minf(1, door.open + dt * 0.8)
		door.mesh.position.x = door.x0 + 2.1 * (1 - pow(1 - door.open, 3))
	# pulsing yellow while waiting for the flare; fireFlare() turns them steady green
	if padLightsOn and main.world.helipadLamps and not main.flare.visible:
		var k := 0.6 + 0.4 * sin(main.G.time * 2.2)
		main._setLamp(main.world.helipadLamps, 0xffe080 if k > 0.5 else 0xb09040)
	if solved.beacon:
		main._setLamp(lamps.beaconTop, 0xff2020 if fmod(main.G.time, 1.2) < 0.25 else 0x331111)

# ---------------------------------------------------------------- interactions (checked before main's own)
func _near(p: Dictionary, r: float) -> bool: return main.nearXZ(p.f, p.x, p.z, r)

func interaction():
	var pf: int = main.player.floor
	if pf == C.GROUND:
		if _near(PLAQUE, 1.8): return {"text": "<kbd>E</kbd> Read the plaque", "e": readPlaqueFn}
		if _near(POSTER, 1.8): return {"text": "<kbd>E</kbd> Read the show poster", "e": readPosterFn}
	if pf == DOOR.f and not solved.door and main.nearXZ(DOOR.f, DOOR.spot.x, DOOR.spot.z, 1.6) and main.player.pos.z > DOOR.z:
		return {"text": "<kbd>E</kbd> Use the door keypad", "e": func(): openPuzzle("door")}
	if pf == SAFE.f and not solved.safe and _near({"f": SAFE.f, "x": SAFE.x + 0.9, "z": SAFE.z}, 1.2):
		return {"text": "<kbd>E</kbd> Try the safe", "e": func(): openPuzzle("safe")}
	if pf == C.TOP:
		if _near({"f": C.TOP, "x": PUMP.x - 0.6, "z": PUMP.z}, 1.3):
			if solved.pump: return {"text": "Hatch hydraulics — pressure normal", "e": null}
			return {"text": "<kbd>E</kbd> Open the hydraulics panel", "e": func():
				if not main.G.power: main.hud.toast("The pump panel is dead. No main power."); return
				openPuzzle("pump")}
		if _near({"f": C.TOP, "x": HATCHLOCK.x - 0.6, "z": HATCHLOCK.z}, 1.0) and not solved.hatch:
			return {"text": "<kbd>E</kbd> Use the roof access lock", "e": func():
				if not main.G.power: main.hud.toast("The lock is dead. No main power."); return
				if not solved.pump: main.hud.say([["you", "The panel says HYDRAULIC FAULT. Even unlocked, the hatch rams have no pressure. The pump panel is right there."]]); return
				if not hasCard: main.hud.say([["you", "A card reader. It wants a security keycard — security keeps those locked up in Operations."]]); return
				openPuzzle("hatch")}
	if pf == C.ROOF:
		if _near({"f": C.ROOF, "x": WIRES.x + 0.9, "z": WIRES.z}, 1.3) and not solved.wires:
			return {"text": "<kbd>E</kbd> Open the pad lighting box", "e": func(): openPuzzle("wires")}
		if _near({"f": C.ROOF, "x": BEACON.x + 0.9, "z": BEACON.z}, 1.3) and not solved.beacon:
			return {"text": "<kbd>E</kbd> Use the beacon selector", "e": func():
				if not solved.wires: main.hud.say([["you", "Dead. It's on the same circuit as the pad lights. The junction box first."]]); return
				openPuzzle("beacon")}
		if _near({"f": C.ROOF, "x": FLARES.x, "z": FLARES.z + 0.9}, 1.3) and not solved.flare:
			return {"text": "<kbd>E</kbd> Try the flare locker's padlock", "e": func(): openPuzzle("flare")}
	return null

func readPlaqueFn() -> void:
	readPlaque = true
	var d: Dictionary = data.date
	var lines: Array = [["sys", "Bronze plaque: HALVORSEN GALLERIA — opened to the public on <b>%d %s %d</b>." % [d.day, PuzzleLogic.MONTHS[d.month - 1], d.year]]]
	if not solved.door:
		lines.append(["you", "\"The day we opened, DD MM\" — that's the Ops door code. <b>%s</b>." % d.code] if seen.has("door") \
			else ["you", "Opening day. Someone might use that for a code."])
	main.hud.say(lines)

func readPosterFn() -> void:
	readPoster = true
	var lines: Array = [["sys", "Poster: WILD NIGHTS — starring <b>%s</b>, the king of the savannah. Tonight 21:00." % data.lion],
		["you", "%s. So that's its name." % data.lion.capitalize()] if main.G.pro.cage else ["you", "%s… a lion. Here, tonight." % data.lion.capitalize()]]
	if seen.has("login") and not solved.login: lines.append(["you", "Tonight's headliner. That's the console password: <b>%s</b>." % data.lion])
	main.hud.say(lines)

# ---------------------------------------------------------------- the panel
func openPuzzle(id: String) -> void:
	seen[id] = true
	var run: int = main.runId   # the panel reports a solve 0.9 s late: not into the next run (B37)
	var d := {"id": id, "type": "", "title": "%s · %d/10" % [TITLES[id], ORDER.find(id) + 1], "html": "", "data": {},
		"onSolve": func(): if main.runId == run: main.puzzleSolved(id),
		"onWrong": func(kind): main.puzzleWrong(id, kind),
		"onBeep": func(_i): main.hud.ui("keypad"),
		"hintsUsed": hintLevel.get(id, 0), "hintMax": HINTS,
		"hint": func(lv: int) -> String:
			hintLevel[id] = maxi(hintLevel.get(id, 0), lv)
			return hint(id, lv)}
	match id:
		"door":
			d.type = "keypad"; d.data = {"code": data.date.code}
			d.html = "A yellow sticky note on the frame: <i>\"New code = the day we opened. DD MM. It's on the plaque downstairs if you forget. Stop writing it down! — Facilities\"</i>"
		"breaker":
			# the layout is made once: stepping away (or the lion arriving) keeps your progress
			if not data.has("lights"): data.lights = {"state": PuzzleLogic.lightsScramble()}
			d.type = "lights"; d.data = data.lights
			d.html = "Fuses in, but the breakers tripped all over the board. Each lever also flips the ones above, below and beside it. Close all nine."
		"login":
			d.type = "wheels"; d.data = {"answer": data.lion}
			d.html = "SUPERVISOR LOGIN. Password hint: <i>tonight's headliner</i>. (%d letters)<br>Type the letters or turn the wheels." % data.lion.length()
		"radio":
			d.type = "radio"; d.data = {"target": data.radio}
			d.html = "Channel 16 is dead: the presets were wiped when the power went. Find the emergency services by ear: the needle steadies as you get close."
		"safe":
			d.type = "safe"; d.data = {"combo": data.combo}
			var fl := ", ".join(noteFloors.map(func(f): return C.FLOOR_NAME[f]))
			var parts: Array = []
			for i in 3: parts.append(PuzzleLogic.safePieceText(i, data.combo[i]) if notesFound[i] else "?")
			d.html = "Taped to the door: <i>\"Combination's torn in three and hidden on my rounds (%s). Don't trust the day shift. — R.\"</i><br>Your scraps: <b>1st</b> %s · <b>2nd</b> %s · <b>3rd</b> %s" % [fl, parts[0], parts[1], parts[2]]
		"pump":
			if not data.has("pipes"): data.pipes = {"grid": PuzzleLogic.pipesGen()}
			d.type = "pipes"; d.data = data.pipes
			d.html = "Valves are all over the place. Turn them (click; right-click turns back) so the pump on the left reaches the hatch rams on the right."
		"hatch":
			if not data.has("simon"): data.simon = {}   # the panel keeps the pattern and round here
			d.type = "simon"; d.data = data.simon
			d.html = "Keycard accepted. The lock shows a release pattern; repeat it, three times, longer each time. A wrong press sets off the alarm."
		"wires":
			d.type = "wires"; d.data = data.wires
			d.html = "The four lighting wires hang loose. Put each one on a terminal, 1 to 4, left to right."
		"beacon":
			d.type = "binary"; d.data = {"channel": data.channel}
			d.html = "The pilot wants the beacon on channel <b>%d</b>. No display, just four levers marked 8, 4, 2 and 1. The levers that are up add up to the channel." % data.channel
		"flare":
			d.type = "code"; d.data = data.code
			d.html = "A three-number padlock. The roof crew forgot the code so often that someone scratched a riddle into the lid. The three numbers are all different."
	main.openPuzzlePanel(d)

# ---------------------------------------------------------------- hints
## Three hints per puzzle, asked for one at a time from the panel: a nudge, then where to look or
## how to go about it, then (nearly) the answer. Worked out when asked, so they fit what you have.
const HINTS := 3
const LEVER_NAMES := ["top-left", "top-middle", "top-right", "middle-left", "centre", "middle-right", "bottom-left", "bottom-middle", "bottom-right"]

func hint(id: String, lv: int) -> String:
	var atrium := "the <b>Grand Atrium</b> by the stage, %s" % C.FLOOR_NAME[C.GROUND]
	match id:
		"door":
			var d: Dictionary = data.date
			match lv:
				1: return "The code is the day the mall <b>opened</b>: day then month, two digits each. 5 March would be 0503."
				2: return "You read it on the plaque: opened <b>%d %s</b>." % [d.day, PuzzleLogic.MONTHS[d.month - 1]] if readPlaque \
					else "The opening date is on the bronze <b>plaque</b> on a stand in %s. It's marked on your map." % atrium
				_: return "Opened %d %s → type <b>%s</b>." % [d.day, PuzzleLogic.MONTHS[d.month - 1], d.code] if readPlaque \
					else "Go and read the plaque (map marker <b>Plaque</b>). The code is its day and month: 2 + 2 digits."
		"breaker":
			match lv:
				1: return "Each lever flips itself <b>and</b> the levers directly above, below, left and right of it. Pressing one twice undoes it."
				2: return "Order doesn't matter, and no lever ever needs pressing twice. Try a corner, watch which ones change, and work from there."
				_:
					var sol := PuzzleLogic.lightsSolution(data.lights.state) if data.has("lights") else []
					return "From where the board is now, press each of these once: <b>%s</b>." % ", ".join(sol.map(func(i): return LEVER_NAMES[i]))
		"login":
			match lv:
				1: return "\"Tonight's headliner\" is the star of tonight's show at the mall. The password is a name, %d letters." % data.lion.length()
				2: return "You read it on the poster: the star is <b>%s</b>." % data.lion if readPoster \
					else "There's a <b>show poster</b> on an easel in %s, next to the plaque.%s" % [atrium, " It's marked on your map." if main.G.hasMap else ""]
				_: return "Type <b>%s</b>." % data.lion if readPoster \
					else "Read the show poster (%s): the big name under \"starring\" is the password. It starts with <b>%s</b>." % ["map marker <b>Poster</b>" if main.G.hasMap else "in %s" % atrium, data.lion[0]]
		"radio":
			var t: Dictionary = data.radio
			match lv:
				1: return "Click COARSE ◀ ▶ until the bar is longest, then FINE. The bar jitters less the closer you are."
				2: return "Yellow means close, within a couple of MHz. Only the exact frequency turns it <b>green</b> with a clear voice. Then TRANSMIT."
				_: return "Emergency services are on <b>%s</b>." % PuzzleLogic.radioFreq(t.coarse, t.fine)
		"safe":
			var missing: Array = []
			for i in 3:
				if not notesFound[i]: missing.append(C.FLOOR_NAME[noteFloors[i]])
			match lv:
				1:
					if missing.size(): return "The guard tore the combination into three scraps and left them on <b>shop counters</b>: still missing on %s.%s" % [", ".join(missing), " Each is marked <b>Note</b> on your map." if main.G.hasMap else ""]
					return "You have all three scraps. Put each number on its own dial, in order: 1st, 2nd, 3rd."
				2: return "Each scrap writes its number differently: the 1st in digits, the 2nd in <b>Roman numerals</b> (X = 10, V = 5, I = 1, IV = 4, IX = 9), the 3rd spelled out in words."
				_:
					if missing.size() == 3: return ("Find the scraps first: follow the <b>Note</b> markers on your map (%s). The dial numbers are on them." if main.G.hasMap \
						else "Find the scraps first, on shop counters on %s. The dial numbers are on them.") % ", ".join(missing)
					var parts: Array = []
					for i in 3: parts.append("%02d" % data.combo[i] if notesFound[i] else "??")
					return "Dial <b>%s</b>.%s" % [" – ".join(parts), "" if missing.is_empty() else " The ?? scraps are still out there."]
		"pump":
			match lv:
				1: return "Water comes in on the left and must leave at the outlet on the right. Click a valve to turn it; right-click turns it back. Blue shows where water reaches."
				2: return "Follow the blue from the inlet: find the first grey valve next to it and turn it until it turns blue too. Repeat."
				_:
					var wrong: Array = PuzzleLogic.pipesWrongOnPath(data.pipes.grid) if data.has("pipes") else []
					if wrong.is_empty(): return "One route works with every valve on it already right: follow the blue."
					return "Turn these valves (row, column, counted from the top-left): <b>%s</b>." % ", ".join(wrong.map(func(p): return "%d,%d" % [p.y + 1, p.x + 1]))
		"hatch":
			match lv:
				1: return "Press PLAY THE PATTERN, watch which pads light, then click the same pads in the same order."
				2: return "Say the colours aloud as they flash. Round 1 is 4 flashes, then 5, then 6. A wrong press makes a new pattern and a loud alarm."
				_:
					if not data.has("simon") or not data.simon.has("seq"): return "Press PLAY THE PATTERN first, then ask again."
					var n: int = PuzzlePanel.SIMON_ROUNDS[data.simon.get("round", 0)]
					var names := ["Red", "Blue", "Yellow", "Green"]
					return "This round: <b>%s</b>." % ", ".join(data.simon.seq.slice(0, n).map(func(i): return names[i]))
		"wires":
			var a: Array = data.wires.answer
			match lv:
				1: return "Every wire gets its own terminal. Start with the firm facts in the note (end / middle / \"does not go to\") and cross out what can't be."
				2:
					var w := int(data.code.code) % 4   # fixed per run, so asking again gives the same wire
					return "One for free: <b>%s goes to terminal %d</b>." % [PuzzleLogic.WIRES[w].capitalize(), a[w] + 1]
				_: return "Red → T%d, Blue → T%d, Yellow → T%d, Green → T%d." % [a[0] + 1, a[1] + 1, a[2] + 1, a[3] + 1]
		"beacon":
			var c: int = data.channel
			var up: Array = []
			for v in [8, 4, 2, 1]:
				if c & v: up.append(str(v))
			match lv:
				1: return "Raise levers so the numbers above the raised ones add up to <b>%d</b>." % c
				2: return "Start with the biggest lever that fits under %d, raise it, and see how much is left." % c
				_: return "Raise <b>%s</b> (= %d), leave the rest down." % [" + ".join(up), c]
		"flare":
			var code: String = data.code.code
			match lv:
				1: return "Each line is an old guess and how close it was. \"Nothing is right\" rules out all three of its numbers. Start there."
				2: return "The first number is <b>%s</b>." % code[0]
				_: return "The code is <b>%s %s %s</b>." % [code[0], code[1], code[2]]
	return ""

# ---------------------------------------------------------------- objectives + map markers
func objective(step: int) -> String:
	match step:
		1:
			# the map first: Ops is hard to find in the dark without it (it hangs by the main doors)
			if not main.G.hasMap and not seen.has("door"): return "Take the <b>evacuation map</b> off the wall by the main doors — Ground Floor, west end."
			if not seen.has("door"): return "Get into the <b>Operations Room</b> — Level 2, west wing (north side). The door has a keypad."
			if readPlaque: return "Open the <b>Operations door</b>: the code is the opening date on the plaque, DDMM."
			return "The door code is the mall's <b>opening date</b>. Read the <b>plaque</b> in the Grand Atrium, Ground Floor."
		3: return "Reset the tripped <b>breakers</b> — Operations Room."
		4:
			if not seen.has("login") or readPoster: return "Log in to the <b>operations console</b>."
			return "The console password is tonight's star. Read the <b>show poster</b> in the Grand Atrium, Ground Floor."
		5: return "Call for help on the <b>emergency radio</b> — Ops console."
		6:
			var n := notesFound.count(true)
			if n < 3: return "Find the <b>torn safe combination</b> (%d/3) — %s." % [n, ", ".join(noteFloors.map(func(f): return C.FLOOR_SHORT[f]))]
			return "Open the <b>security safe</b> — Operations Room."
		7: return "Restore the <b>hatch hydraulics</b> — %s, east wing service room (north side)." % C.FLOOR_NAME[C.TOP]
		8: return "Unlock the <b>roof access</b> with the keycard — by the ladder, %s." % C.FLOOR_NAME[C.TOP]
		9: return "Climb the <b>service ladder</b> to the roof."
		10: return "Wire up the <b>helipad lights</b> — junction box by the pad."
		11: return "Set the <b>landing beacon</b> to channel %d." % data.channel
		12: return "Fire the <b>signal flare</b> at the helipad." if hasFlare else "Open the <b>flare locker</b> by the helipad."
	return ""

func markers(step: int) -> Array:
	var m: Array = []
	var p := func(f, x, z, label): m.append({"f": f, "x": x, "z": z, "label": label, "primary": true})
	match step:
		1:
			p.call(DOOR.f, DOOR.x, DOOR.z + 1.0, "Ops")
			if (seen.has("door") or hintLevel.get("door", 0) > 0) and not readPlaque: p.call(PLAQUE.f, PLAQUE.x, PLAQUE.z, "Plaque")
		3: p.call(C.OPS.f, C.OPS.breaker.x, C.OPS.breaker.z, "Breaker")
		4, 5:
			p.call(C.OPS.f, C.OPS.console.x, C.OPS.console.z, "Console")
			if step == 4 and seen.has("login") and not readPoster: p.call(POSTER.f, POSTER.x, POSTER.z, "Poster")
		6:
			for q in main.pickups:
				if q.type == "note" and not q.taken: p.call(q.f, q.x, q.z, "Note")
			if notesFound.count(true) == 3: p.call(SAFE.f, SAFE.x, SAFE.z, "Safe")
		7: p.call(C.TOP, PUMP.x, PUMP.z, "Pump")
		8: p.call(C.TOP, HATCHLOCK.x, HATCHLOCK.z, "Hatch")
		10: p.call(C.ROOF, WIRES.x, WIRES.z, "Lights")
		11: p.call(C.ROOF, BEACON.x, BEACON.z, "Beacon")
		12:
			if hasFlare: p.call(C.ROOF, C.HELIPAD.x, C.HELIPAD.z, "Helipad")
			else: p.call(C.ROOF, FLARES.x, FLARES.z, "Flares")
	# the hints point at these as soon as you've tried the console or the safe, whatever the step (B36)
	if step != 4 and seen.has("login") and not solved.login and not readPoster: p.call(POSTER.f, POSTER.x, POSTER.z, "Poster")
	if step != 6 and seen.has("safe") and not solved.safe:
		for q in main.pickups:
			if q.type == "note" and not q.taken: p.call(q.f, q.x, q.z, "Note")
	return m
