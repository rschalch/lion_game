extends Node
## Autoload "U": small helpers ported from src/util.js.

func clamp(v: float, a: float, b: float) -> float: return maxf(a, minf(b, v))
func lerp(a: float, b: float, t: float) -> float: return a + (b - a) * t
func approach(v: float, t: float, d: float) -> float: return minf(t, v + d) if v < t else maxf(t, v - d)
func rand(a: float, b: float) -> float: return a + randf() * (b - a)
func pick(arr: Array) -> Variant: return arr[randi() % arr.size()]
func wrapAngle(a: float) -> float:
	a = fmod(a + PI, TAU)
	if a < 0: a += TAU
	return a - PI
func shuffle(a: Array) -> Array:
	for i in range(a.size() - 1, 0, -1):
		var j := randi() % (i + 1)
		var t = a[i]; a[i] = a[j]; a[j] = t
	return a
## Seeded generator with the exact output of the JS mulberry32: call .next() where JS calls rng().
func mulberry32(seed: int) -> Mulberry: return Mulberry.new(seed)
func inRect(x: float, z: float, r: Dictionary, pad: float = 0.0) -> bool:
	return x > r.minX - pad and x < r.maxX + pad and z > r.minZ - pad and z < r.maxZ + pad
func R(minX: float, maxX: float, minZ: float, maxZ: float) -> Dictionary:
	return {"minX": minX, "maxX": maxX, "minZ": minZ, "maxZ": maxZ}
func hypot(a: float, b: float, c: float = 0.0) -> float: return sqrt(a * a + b * b + c * c)
