extends RefCounted
## Headless checks of the ten escape puzzles' rules: every generated puzzle has exactly one answer.
func run(_root: Node, _args: Array):
	var fails := 0
	var t0 := Time.get_ticks_msec()
	for i in 40:
		var s := PuzzleLogic.lightsScramble()
		if PuzzleLogic.lightsSolved(s): fails += 1
		var w := PuzzleLogic.wiresGen()
		if PuzzleLogic.wiresSolutions(w.clues) != 1 or not w.clues.all(func(c): return PuzzleLogic.wireClueTrue(c, w.answer)): fails += 1; print("wires bad ", w)
		var k := PuzzleLogic.codeGen()
		if PuzzleLogic.codeSolutions(k.clues) != 1: fails += 1; print("code bad ", k)
		var g := PuzzleLogic.pipesGen()
		if PuzzleLogic.pipesSolved(g): fails += 1
		if not _pipesSolvable(g): fails += 1; print("pipes unsolvable")
	print("example wires: ", PuzzleLogic.wiresGen().clues.map(func(c): return PuzzleLogic.wireClueText(c)))
	var k2 := PuzzleLogic.codeGen()
	print("example code ", k2.code, ": ", k2.clues.map(func(c): return "%s %s" % [c.guess, PuzzleLogic.codeText(c.fb)]))
	print("roman 38 ", PuzzleLogic.roman(38), " words 27 ", PuzzleLogic.words(27), " channel ", PuzzleLogic.beaconChannel())
	print("PUZZLE LOGIC %s in %d ms" % ["OK" if fails == 0 else "FAILED %d" % fails, Time.get_ticks_msec() - t0])
	return 0 if fails == 0 else 1

func _pipesSolvable(g: Dictionary) -> bool:
	# built from a real path: with every tile back at its original turn the water gets through
	var copy := g.duplicate(true)
	for t in copy.tiles: t.r = 0
	return PuzzleLogic.pipesSolved(copy)
