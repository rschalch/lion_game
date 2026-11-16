class_name PuzzleLogic
extends RefCounted
## The rules of the ten escape puzzles: generators (new values every run) and checkers.
## No nodes here, so tests can run them headless. The UI is in scripts/ui/puzzle_panel.gd and the
## story side (props, clues, interactions) in scripts/game/puzzles.gd.

# ---------------------------------------------------------------- 1 · keypad (Operations door)
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

## The mall's opening date, engraved on the plaque in the Grand Atrium. Door code = DDMM.
static func openingDate() -> Dictionary:
	var d := randi_range(1, 28)
	var m := randi_range(1, 12)
	return {"day": d, "month": m, "year": 1987, "code": "%02d%02d" % [d, m]}

# ---------------------------------------------------------------- 2 · breaker panel (lights out)
## 3 x 3 breakers; flipping one also flips the ones above, below, left and right of it.
static func lightsPress(state: Array, i: int, n := 3) -> void:
	var r := i / n
	var c := i % n
	for d in [[0, 0], [-1, 0], [1, 0], [0, -1], [0, 1]]:
		var rr: int = r + d[0]
		var cc: int = c + d[1]
		if rr >= 0 and rr < n and cc >= 0 and cc < n: state[rr * n + cc] = not state[rr * n + cc]

static func lightsSolved(state: Array) -> bool:
	return state.all(func(v): return v)

## Scrambled from the solved board by real presses, so it is always solvable.
static func lightsScramble(n := 3) -> Array:
	while true:
		var s: Array = []
		for i in n * n: s.append(true)
		var cells: Array = range(n * n)
		cells.shuffle()
		for i in cells.slice(0, randi_range(3, 5)): lightsPress(s, i, n)
		if not lightsSolved(s) and s.count(false) >= 3: return s
	return []

# ---------------------------------------------------------------- 3 · console login (letter wheels)
const LION_NAMES := ["RAJAH", "TAMBO", "AKILI", "KIBWE", "ZURIA", "BAHATI", "JABARI", "SEFU"]
static func lionName() -> String: return LION_NAMES[randi() % LION_NAMES.size()]

# ---------------------------------------------------------------- 4 · radio tuning
## Two knobs: coarse (whole MHz, 150-159) and fine (tenths). The meter shows how close you are.
static func radioTarget() -> Dictionary:
	return {"coarse": randi_range(0, 9), "fine": randi_range(0, 9)}

static func radioSignal(coarse: int, fine: int, t: Dictionary) -> float:
	var err := absi((coarse * 10 + fine) - (t.coarse * 10 + t.fine))
	return clampf(1.0 - err / 45.0, 0.0, 1.0)

static func radioFreq(coarse: int, fine: int) -> String: return "%d.%d MHz" % [150 + coarse, fine]

# ---------------------------------------------------------------- 5 · security safe (torn note)
const NUMBER_WORDS := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
const TENS := ["", "", "twenty", "thirty"]

static func safeCombo() -> Array:
	var a: Array = []
	while a.size() < 3:
		var v := randi_range(4, 39)
		if not a.has(v): a.append(v)
	return a

static func roman(v: int) -> String:
	var out := ""
	for p in [[40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]:
		while v >= p[0]: out += p[1]; v -= p[0]
	return out

static func words(v: int) -> String:
	if v < 20: return NUMBER_WORDS[v]
	return TENS[v / 10] + ("" if v % 10 == 0 else "-" + NUMBER_WORDS[v % 10])

## How each scrap of the torn note writes its number: plain, Roman numerals, spelled out.
static func safePieceText(i: int, v: int) -> String:
	match i:
		0: return "%d" % v
		1: return roman(v)
		_: return words(v)

# ---------------------------------------------------------------- 6 · hatch hydraulics (pipes)
## Tiles are bit masks: N 1, E 2, S 4, W 8. Rotating a tile a quarter turn clockwise moves
## N->E->S->W. Water comes in from the left of (0, src) and must leave right of (W-1, dst).
const N := 1
const E := 2
const S := 4
const Wb := 8
const DIRS := [[0, -1, 1, 4], [1, 0, 2, 8], [0, 1, 4, 1], [-1, 0, 8, 2]] # dx, dy, bit, opposite bit

static func rotMask(m: int, k: int) -> int:
	for i in (k % 4 + 4) % 4: m = ((m << 1) | (m >> 3)) & 15
	return m

static func pipesGen(w := 5, h := 4) -> Dictionary:
	while true:
		var src := randi_range(0, h - 1)
		var dst := randi_range(0, h - 1)
		var path := _randomPath(w, h, Vector2i(0, src), Vector2i(w - 1, dst))
		if path.size() < w + 2: continue
		var masks: Array = []
		for i in w * h: masks.append(0)
		for i in path.size():
			var p: Vector2i = path[i]
			var m := 0
			var prev: Vector2i = path[i - 1] if i > 0 else Vector2i(-1, src)
			var next: Vector2i = path[i + 1] if i < path.size() - 1 else Vector2i(w, dst)
			for q in [prev, next]:
				for d in DIRS:
					if q - p == Vector2i(d[0], d[1]): m |= d[2]
			masks[p.y * w + p.x] = m
		for i in masks.size():
			if masks[i] == 0: masks[i] = rotMask([5, 3, 7][randi() % 3], randi() % 4)   # straight, elbow, tee
		var tiles: Array = []
		for m in masks: tiles.append({"m": m, "r": 0})
		var g := {"w": w, "h": h, "src": src, "dst": dst, "tiles": tiles, "path": path}
		for t in tiles: t.r = randi() % 4
		if not pipesSolved(g): return g
	return {}

static func _randomPath(w: int, h: int, a: Vector2i, b: Vector2i) -> Array:
	# random depth-first walk; restarts until it reaches b
	for attempt in 200:
		var path: Array = [a]
		var seen := {a: true}
		var ok := _walk(path, seen, w, h, b)
		if ok: return path
	return []

static func _walk(path: Array, seen: Dictionary, w: int, h: int, b: Vector2i) -> bool:
	var p: Vector2i = path[-1]
	if p == b: return true
	var opts: Array = DIRS.duplicate()
	opts.shuffle()
	for d in opts:
		var q := p + Vector2i(d[0], d[1])
		if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or seen.has(q): continue
		seen[q] = true; path.append(q)
		if _walk(path, seen, w, h, b): return true
		path.pop_back()
	return false

static func pipeAt(g: Dictionary, x: int, y: int) -> int:
	var t: Dictionary = g.tiles[y * g.w + x]
	return rotMask(t.m, t.r)

## The cells water reaches from the inlet (for drawing) and whether it reaches the outlet.
static func pipesFlow(g: Dictionary) -> Dictionary:
	var wet := {}
	var start := Vector2i(0, g.src)
	if not (pipeAt(g, 0, g.src) & Wb): return {"wet": wet, "done": false}
	var stack: Array = [start]
	wet[start] = true
	while stack.size():
		var p: Vector2i = stack.pop_back()
		var m := pipeAt(g, p.x, p.y)
		for d in DIRS:
			if not (m & d[2]): continue
			var q := p + Vector2i(d[0], d[1])
			if q.x < 0 or q.y < 0 or q.x >= g.w or q.y >= g.h or wet.has(q): continue
			if pipeAt(g, q.x, q.y) & d[3]: wet[q] = true; stack.append(q)
	var done: bool = wet.has(Vector2i(g.w - 1, g.dst)) and (pipeAt(g, g.w - 1, g.dst) & E) != 0
	return {"wet": wet, "done": done}

static func pipesSolved(g: Dictionary) -> bool: return pipesFlow(g).done

## The tiles on the built route that are not yet turned to fit it (for the hint).
static func pipesWrongOnPath(g: Dictionary) -> Array:
	var out: Array = []
	for p in g.get("path", []):
		var t: Dictionary = g.tiles[p.y * g.w + p.x]
		if rotMask(t.m, t.r) != t.m: out.append(p)
	return out

## Which breaker levers to press, once each, to close every breaker from this state.
static func lightsSolution(state: Array) -> Array:
	for mask in 512:
		var s := state.duplicate()
		for i in 9:
			if mask & (1 << i): lightsPress(s, i)
		if lightsSolved(s):
			var out: Array = []
			for i in 9:
				if mask & (1 << i): out.append(i)
			return out
	return []

# ---------------------------------------------------------------- 7 · hatch lock (memory)
static func simonSequence(n: int) -> Array:
	var s: Array = []
	for i in n: s.append(randi() % 4)
	return s

# ---------------------------------------------------------------- 8 · helipad lights (wiring logic)
const WIRES := ["RED", "BLUE", "YELLOW", "GREEN"]

static func _perms(a: Array) -> Array:
	if a.size() <= 1: return [a.duplicate()]
	var out: Array = []
	for i in a.size():
		var rest := a.duplicate(); var x = rest.pop_at(i)
		for p in _perms(rest): out.append([x] + p)
	return out

## A clue is [kind, a, b]; p[w] is the terminal (0-3) wire w goes to.
static func wireClueTrue(c: Array, p: Array) -> bool:
	match c[0]:
		"at": return p[c[1]] == c[2]
		"not": return p[c[1]] != c[2]
		"next": return absi(p[c[1]] - p[c[2]]) == 1
		"apart": return absi(p[c[1]] - p[c[2]]) > 1
		"left": return p[c[1]] < p[c[2]]
		"end": return p[c[1]] == 0 or p[c[1]] == 3
		"mid": return p[c[1]] == 1 or p[c[1]] == 2
	return false

static func wireClueText(c: Array) -> String:
	var a: String = WIRES[c[1]].capitalize()
	var b: String = WIRES[c[2]].to_lower() if c[2] is int and c[0] in ["next", "apart", "left"] else ""
	match c[0]:
		"at": return "%s goes to terminal %d." % [a, c[2] + 1]
		"not": return "%s does not go to terminal %d." % [a, c[2] + 1]
		"next": return "%s and %s sit side by side." % [a, b]
		"apart": return "%s and %s are not side by side." % [a, b]
		"left": return "%s is somewhere left of %s." % [a, b]
		"end": return "%s is on an end terminal." % a
		"mid": return "%s is on a middle terminal." % a
	return ""

static func wiresGen() -> Dictionary:
	var all := _perms([0, 1, 2, 3])
	while true:
		var ans: Array = all[randi() % all.size()]
		var cands: Array = []
		for w in 4:
			for t in 4:
				cands.append(["not", w, t])
			cands.append(["end", w, 0]); cands.append(["mid", w, 0])
			for v in 4:
				if v == w: continue
				cands.append(["left", w, v])
				if v > w: cands.append(["next", w, v]); cands.append(["apart", w, v])
		cands = cands.filter(func(c): return wireClueTrue(c, ans))
		cands.shuffle()
		cands.append(["at", randi() % 4, 0])   # last resort only
		cands[-1][2] = ans[cands[-1][1]]
		var clues: Array = []
		var left := all.duplicate()
		for c in cands:
			var n := left.filter(func(p): return wireClueTrue(c, p))
			if n.size() < left.size(): clues.append(c); left = n
			if left.size() == 1: break
		# drop clues the others already imply
		for i in range(clues.size() - 1, -1, -1):
			var rest := clues.duplicate(); rest.remove_at(i)
			if _wireCount(all, rest) == 1: clues = rest
		if clues.size() >= 3 and clues.size() <= 6 and not clues.any(func(c): return c[0] == "at"):
			return {"answer": ans, "clues": clues}
	return {}

static func _wireCount(all: Array, clues: Array) -> int:
	return all.filter(func(p): return clues.all(func(c): return wireClueTrue(c, p))).size()

static func wiresSolutions(clues: Array) -> int: return _wireCount(_perms([0, 1, 2, 3]), clues)

# ---------------------------------------------------------------- 9 · landing beacon (binary)
## The pilot names a channel; four levers are worth 8, 4, 2 and 1.
static func beaconChannel() -> int:
	while true:
		var c := randi_range(5, 14)
		var bits := 0
		for b in 4: bits += (c >> b) & 1
		if bits >= 2: return c
	return 11

# ---------------------------------------------------------------- 10 · flare locker (code deduction)
static func codeFeedback(guess: String, code: String) -> Vector2i:
	var placed := 0
	var right := 0
	for i in 3:
		if guess[i] == code[i]: placed += 1
		elif code.contains(guess[i]): right += 1
	return Vector2i(placed, right)

static func codeText(fb: Vector2i) -> String:
	match [fb.x, fb.y]:
		[0, 0]: return "Nothing is right."
		[1, 0]: return "One number is right and in its place."
		[0, 1]: return "One number is right but in the wrong place."
		[0, 2]: return "Two numbers are right, both in the wrong place."
		[1, 1]: return "Two numbers are right: one in place, one not."
		[2, 0]: return "Two numbers are right and in their places."
		[0, 3]: return "All three are right, all in the wrong places."
	return ""

static func _codes() -> Array:
	var out: Array = []
	for a in 10:
		for b in 10:
			for c in 10:
				if a != b and b != c and a != c: out.append("%d%d%d" % [a, b, c])
	return out

## The classic "crack the code" riddle: a few guesses with how close each one is.
static func codeGen() -> Dictionary:
	var all := _codes()
	while true:
		var code: String = all[randi() % all.size()]
		var clues: Array = []
		var left := all.duplicate()
		var tries := 0
		while left.size() > 1 and tries < 400:
			tries += 1
			var g: String = all[randi() % all.size()]
			if g == code: continue
			var fb := codeFeedback(g, code)
			if fb.x + fb.y == 3 and fb.x > 0: continue
			var n := left.filter(func(c): return codeFeedback(g, c) == fb)
			if n.size() < left.size() and n.size() * 10 >= left.size(): # informative but not a giveaway
				clues.append({"guess": g, "fb": fb}); left = n
			elif left.size() < 12 and n.size() < left.size():
				clues.append({"guess": g, "fb": fb}); left = n
		if left.size() != 1: continue
		for i in range(clues.size() - 1, -1, -1):
			var rest := clues.duplicate(); rest.remove_at(i)
			if codeSolutions(rest) == 1: clues = rest
		if clues.size() >= 4 and clues.size() <= 5:
			return {"code": code, "clues": clues}
	return {}

static func codeSolutions(clues: Array) -> int:
	return _codes().filter(func(c): return clues.all(func(k): return codeFeedback(k.guess, c) == k.fb)).size()
