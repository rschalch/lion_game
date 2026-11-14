class_name ColliderSet
extends RefCounted
## A floor's colliders with a uniform-grid index, so collision queries only look at nearby boxes.
## The colliders stay the same Dictionaries (flags like `off` set later are seen live).

const CELL := 8.0
var all: Array
var grid := {}   # Vector2i -> Array of colliders
var big: Array = []  # colliders spanning many cells are kept apart and always tested

func _init(colliders: Array = []) -> void:
	all = colliders
	for c in colliders: _index(c)

func add(c: Dictionary) -> Dictionary:
	all.append(c); _index(c)
	return c

func _index(c: Dictionary) -> void:
	var i0 := int(floor(c.minX / CELL))
	var i1 := int(floor(c.maxX / CELL))
	var j0 := int(floor(c.minZ / CELL))
	var j1 := int(floor(c.maxZ / CELL))
	if (i1 - i0 + 1) * (j1 - j0 + 1) > 64:
		big.append(c); return
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := Vector2i(i, j)
			if grid.has(k): grid[k].append(c)
			else: grid[k] = [c]

## Colliders that may overlap the box (may contain duplicates; callers don't care).
func query(minX: float, maxX: float, minZ: float, maxZ: float) -> Array:
	var i0 := int(floor(minX / CELL))
	var i1 := int(floor(maxX / CELL))
	var j0 := int(floor(minZ / CELL))
	var j1 := int(floor(maxZ / CELL))
	if i0 == i1 and j0 == j1:
		var a: Array = grid.get(Vector2i(i0, j0), [])
		return a + big if big.size() else a
	var out: Array = big.duplicate()
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var a = grid.get(Vector2i(i, j))
			if a: out.append_array(a)
	return out
