extends RefCounted
## Drives every escape puzzle panel the way a player would (buttons, keys) and checks that the
## right answer solves it and the story moves on. Headless.
var main
func _key(code: int) -> void:
	var e := InputEventKey.new(); e.physical_keycode = code; e.pressed = true
	main.hud.puzzle.key(e)
func _press(text: String) -> void:
	for b in _buttons(main.hud.puzzle):
		if b.text == text: b.pressed.emit(); return
	push_error("no button " + text)
func _buttons(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Button: out.append(c)
		out.append_array(_buttons(c))
	return out
func _wait(root: Node, s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < s * 1000: await root.get_tree().process_frame

func run(root: Node, _args: Array):
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await root.get_tree().process_frame
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"; main.lion.dormant = true
	var P = main.puzzles
	var Pn: PuzzlePanel = main.hud.puzzle
	var fails := 0
	main.setStep(1)
	# hints: every level of every puzzle says something, before and after reading the clues
	P.data.lights = {"state": PuzzleLogic.lightsScramble()}
	P.data.pipes = {"grid": PuzzleLogic.pipesGen()}
	for id in P.ORDER:
		for lv in range(1, P.HINTS + 1):
			var h: String = P.hint(id, lv)
			if h.strip_edges() == "": fails += 1; print("empty hint ", id, " ", lv)
	var sol: Array = PuzzleLogic.lightsSolution(P.data.lights.state)
	var ls: Array = P.data.lights.state.duplicate()
	for i in sol: PuzzleLogic.lightsPress(ls, i)
	if not PuzzleLogic.lightsSolved(ls): fails += 1; print("breaker hint solution is wrong")
	P.data.erase("lights"); P.data.erase("pipes")
	print("door hints before plaque: ", [P.hint("door", 2), P.hint("door", 3)])
	P.openPuzzle("door")
	_key(KEY_H); _key(KEY_H)
	if Pn._hintsUsed != 2 or P.hintLevel.door != 2: fails += 1; print("H key hints: ", Pn._hintsUsed)
	print("door objective after trying: ", main.objectiveText())
	if not main.markers().any(func(m): return m.label == "Plaque"): fails += 1; print("no plaque marker")
	P.readPlaqueFn()
	_press("HINT 3/3")
	if not P.hint("door", 3).contains(P.data.date.code): fails += 1; print("door hint 3 lacks code")
	main.closeConsole()
	# 1 keypad: a wrong code first (makes noise, locks 2 s), then the right one by keyboard
	P.openPuzzle("door")
	for ch in "9999": _key(KEY_0 + int(ch))
	_key(KEY_ENTER)
	print("wrong code status: ", Pn._status.text)
	await _wait(root, 2.2)
	for ch in P.data.date.code: _key(KEY_0 + int(ch))
	_key(KEY_ENTER)
	await _wait(root, 1.2)
	print("door solved ", P.solved.door, " step ", main.G.step)
	# 2 breaker: press until solved (solve lights-out by brute force over 512 press sets)
	main.player.fuses = 3; main.installFuses()
	await _wait(root, 0.4)
	if not Pn.visible: P.openPuzzle("breaker")
	var st: Array = Pn._ui.state.duplicate()
	for mask in 512:
		var s := st.duplicate()
		for i in 9:
			if mask & (1 << i): PuzzleLogic.lightsPress(s, i)
		if PuzzleLogic.lightsSolved(s):
			for i in 9:
				if mask & (1 << i): Pn._ui.btns[i].pressed.emit()
			break
	await _wait(root, 1.2)
	print("breaker solved ", P.solved.breaker, " power ", main.G.power)
	# 3 login: type the name
	main.closeConsole(false); main.openConsole()
	for ch in P.data.lion: _key(KEY_A + ch.unicode_at(0) - 65)
	_key(KEY_ENTER)
	await _wait(root, 1.2)
	print("login solved ", P.solved.login, " console open ", main.hud.consoleOpen)
	# 4 radio from the console
	main.consoleAction("radio")
	for i in P.data.radio.coarse: _press("▶")   # first ▶ is the coarse knob
	var fine: Button = _buttons(Pn).filter(func(b): return b.text == "▶")[1]
	for i in P.data.radio.fine: fine.pressed.emit()
	print("radio signal ", Pn._ui.sig)
	_press("TRANSMIT")
	await _wait(root, 1.2)
	print("radio solved ", P.solved.radio, " step ", main.G.step)
	# 5 safe
	P.openPuzzle("safe")
	Pn._ui.v = P.data.combo.duplicate(); Pn._safeShow()
	_press("TURN THE HANDLE")
	await _wait(root, 1.2)
	print("safe solved ", P.solved.safe, " card ", P.hasCard)
	# 6 pipes: put tiles back to their built turn
	P.openPuzzle("pump")
	var g: Dictionary = Pn.def.data.grid
	for t in g.tiles: t.r = 0
	Pn._pipesChanged()
	await _wait(root, 1.2)
	print("pump solved ", P.solved.pump)
	# 7 simon: watch, then repeat, three rounds; one wrong press first
	P.openPuzzle("hatch")
	Pn._simonPress((Pn._ui.seq[0] + 1) % 4)
	print("simon wrong status: ", Pn._status.text)
	for r in 3:
		_press("PLAY THE PATTERN")
		await _wait(root, 0.6 * (6 + 2))
		for k in Pn.SIMON_ROUNDS[r]: Pn._simonPress(Pn._ui.seq[k])
	await _wait(root, 1.2)
	print("hatch solved ", P.solved.hatch, " hatchOpen ", main.world.hatchOpen)
	main.onArrive(C.ROOF)
	# 8 wires
	P.openPuzzle("wires")
	for w in 4: Pn._ui.rows[w][P.data.wires.answer[w]].pressed.emit()
	_press("CLOSE THE CIRCUIT")
	await _wait(root, 1.2)
	print("wires solved ", P.solved.wires)
	# 9 beacon
	P.openPuzzle("beacon")
	for i in 4:
		if P.data.channel & (8 >> i): Pn._ui.btns[i].pressed.emit()
	_press("SET CHANNEL")
	await _wait(root, 1.2)
	print("beacon solved ", P.solved.beacon)
	# 10 flare padlock
	P.openPuzzle("flare")
	for i in 3: Pn._ui.v[i] = int(P.data.code.code[i])
	_press("PULL THE SHACKLE")
	await _wait(root, 1.2)
	print("flare solved ", P.solved.flare, " step ", main.G.step, " objective ", main.objectiveText())
	for id in P.ORDER:
		if not P.solved[id]: fails += 1
	print("PUZZLE UI %s (%d/10)" % ["OK" if fails == 0 else "FAILED", P.count()])
	return 0 if fails == 0 else 1
