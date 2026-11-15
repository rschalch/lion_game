class_name WB
extends RefCounted
## Shared world-building helpers from src/world.js: rectMinus, rampRect, footprintEdges, bar.

## Barriers (void edges, escalator sides, parapets): never climbable.
static func bar(c):
	if c: c.barrier = true
	return c

## Split rectangle r minus holes into axis-aligned rectangles.
static func rectMinus(r: Dictionary, holes: Array) -> Array:
	var xs := {r.minX: true, r.maxX: true}
	var zs := {r.minZ: true, r.maxZ: true}
	for h in holes:
		xs[maxf(r.minX, minf(r.maxX, h.minX))] = true; xs[maxf(r.minX, minf(r.maxX, h.maxX))] = true
		zs[maxf(r.minZ, minf(r.maxZ, h.minZ))] = true; zs[maxf(r.minZ, minf(r.maxZ, h.maxZ))] = true
	var X: Array = xs.keys(); X.sort()
	var Z: Array = zs.keys(); Z.sort()
	var out: Array = []
	for j in Z.size() - 1:
		var run = null
		for i in X.size() - 1:
			var cx: float = (X[i] + X[i + 1]) / 2
			var cz: float = (Z[j] + Z[j + 1]) / 2
			var hole := false
			for h in holes:
				if cx > h.minX and cx < h.maxX and cz > h.minZ and cz < h.maxZ: hole = true; break
			if not hole:
				if run: run.maxX = X[i + 1]
				else: run = {"minX": X[i], "maxX": X[i + 1], "minZ": Z[j], "maxZ": Z[j + 1]}
			elif run:
				out.append(run); run = null
		if run: out.append(run)
	return out.filter(func(q): return q.maxX - q.minX > 0.01 and q.maxZ - q.minZ > 0.01)

static func rampRect(r: Dictionary) -> Dictionary:
	var a := minf(r.low, r.high)
	var b := maxf(r.low, r.high)
	var w := C.ESC_W + 0.15
	if r.axis == "x": return {"minX": a, "maxX": b, "minZ": r.c - w, "maxZ": r.c + w}
	return {"minX": r.c - w, "maxX": r.c + w, "minZ": a, "maxZ": b}

## Outline of the footprint as wall segments on a 1 m raster:
## {axis: "x"|"z", at, a, b, inside: +1|-1} — a wall on the line axis=at from a to b; `inside`
## is the side (sign along the normal) where the building is. inFn defaults to C.inFootprint.
static func footprintEdges(inFn: Callable = Callable()) -> Array:
	var N := int(C.EXT * 2)
	var EXT := C.EXT
	var fn := inFn if inFn.is_valid() else C.inFootprint
	# rasterise once
	var grid := PackedByteArray(); grid.resize(N * N)
	for j in N:
		for i in N:
			grid[j * N + i] = 1 if fn.call(-EXT + i + 0.5, -EXT + j + 0.5) else 0
	return footprintEdgesGrid(grid, 1)

## The same from a raster already made (N x N cells of 1 m over the mall square, inside where the
## cell is v): C.GROUNDS with v = 1 is the footprint. Plain loops, no per-cell calls (P7: 320 ms
## through ~200k lambda calls before).
static func footprintEdgesGrid(grid: PackedByteArray, v: int) -> Array:
	var N := int(C.EXT * 2)
	var EXT := C.EXT
	var segs: Array = []
	for j in N + 1:
		var run = null
		var up := (j - 1) * N
		var dn := j * N
		for i in N + 1:
			var a := i < N and j > 0 and grid[up + i] == v
			var b := i < N and j < N and grid[dn + i] == v
			var edge := 0 if a == b else (1 if b else -1)
			if edge != 0 and run and run.inside == edge: run.b = -EXT + i + 1
			else:
				if run: segs.append(run)
				run = {"axis": "x", "at": -EXT + j, "a": -EXT + i, "b": -EXT + i + 1, "inside": edge} if edge != 0 else null
	for i in N + 1:
		var run = null
		for j in N + 1:
			var a := j < N and i > 0 and grid[j * N + i - 1] == v
			var b := j < N and i < N and grid[j * N + i] == v
			var edge := 0 if a == b else (1 if b else -1)
			if edge != 0 and run and run.inside == edge: run.b = -EXT + j + 1
			else:
				if run: segs.append(run)
				run = {"axis": "z", "at": -EXT + i, "a": -EXT + j, "b": -EXT + j + 1, "inside": edge} if edge != 0 else null
	return segs
