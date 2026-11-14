class_name Mulberry
extends RefCounted
## Bit-exact port of the JS mulberry32 PRNG, so seeded layouts match the browser version.

var s: int

func _init(seed: int) -> void:
	s = seed & 0xFFFFFFFF

static func _imul(a: int, b: int) -> int:
	return (a * b) & 0xFFFFFFFF

func next() -> float:
	s = (s + 0x6d2b79f5) & 0xFFFFFFFF
	var t := _imul(s ^ (s >> 15), 1 | s)
	t = ((t + _imul(t ^ (t >> 7), 61 | t)) & 0xFFFFFFFF) ^ t
	return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0
