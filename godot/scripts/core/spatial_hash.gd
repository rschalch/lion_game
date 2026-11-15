class_name SpatialHash
extends RefCounted
## Items bucketed by floor and a square grid, for "what is near (f, x, z)" queries without
## scanning everything. An item goes into every cell its reach (radius r) overlaps, so a point
## query reads one cell and needs no de-duplication.

var cell: float
var _cells := {}   # Vector3i(f, i, j) -> Array of items

func _init(cell_: float = 16.0) -> void:
	cell = cell_

func insert(item, f: int, x: float, z: float, r: float) -> void:
	var i0 := int(floor((x - r) / cell))
	var i1 := int(floor((x + r) / cell))
	var j0 := int(floor((z - r) / cell))
	var j1 := int(floor((z + r) / cell))
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var k := Vector3i(f, i, j)
			var a = _cells.get(k)
			if a == null: a = []; _cells[k] = a
			a.append(item)

const _EMPTY: Array = []
## The items whose reach covers the cell of (x, z) on floor f (check the exact distance yourself).
func at(f: int, x: float, z: float) -> Array:
	return _cells.get(Vector3i(f, int(floor(x / cell)), int(floor(z / cell))), _EMPTY)
