class_name Phys
extends RefCounted
## Gameplay collision, ported from src/physics.js. Colliders are Dictionaries
## {minX, maxX, minZ, maxZ, top, opaque, off?, barrier?, bot?, walk?, door?}.
## Every function takes either a plain Array of colliders or a ColliderSet (spatially indexed;
## much faster on big floors). Points are Vector3 (y ignored); resolveCircle RETURNS the new point
## (Vector3 is a value type in GDScript, so it can't be modified in place like the JS object).

## Balustrades (void edges, escalator sides) are barriers 1.1 m high; anything barred and no taller
## is a rail you can go over (player.gd vault), walls and glass panes to the ceiling are not.
const RAIL_TOP := 1.2

static func _near(colliders, minX: float, maxX: float, minZ: float, maxZ: float) -> Array:
	if colliders is ColliderSet: return colliders.query(minX, maxX, minZ, maxZ)
	return colliders

## passTop: barriers no taller than this that you are inside of don't stop you (player.gd: you have
## gone over a balustrade and are falling through the void it guards, whose barrier covers the whole
## void, or are dropping onto an escalator over its boxed-in underside).
static func resolveCircle(p: Vector3, r: float, colliders, minY: float = -1.0, feetY: float = INF, passTop: float = -1.0) -> Vector3:
	var list := _near(colliders, p.x - r - 1, p.x + r + 1, p.z - r - 1, p.z + r + 1)
	for _iter in 3:
		var hit := false
		for c in list:
			if c.get("off", false) or (c.top <= minY and not c.get("barrier", false)): continue
			# (only the one you are over: the void's own rail, not the far side of an escalator's)
			if c.top <= passTop and c.get("barrier", false) and p.x > c.minX and p.x < c.maxX and p.z > c.minZ and p.z < c.maxZ: continue
			if c.has("bot") and feetY < c.bot - 0.5: continue
			if p.x < c.minX - r or p.x > c.maxX + r or p.z < c.minZ - r or p.z > c.maxZ + r: continue
			var cx := maxf(c.minX, minf(p.x, c.maxX))
			var cz := maxf(c.minZ, minf(p.z, c.maxZ))
			var dx := p.x - cx
			var dz := p.z - cz
			var d2 := dx * dx + dz * dz
			if d2 >= r * r: continue
			hit = true
			if d2 > 1e-9:
				var d := sqrt(d2)
				var push := (r - d) / d
				p.x += dx * push; p.z += dz * push
			else:
				var l: float = p.x - c.minX
				var rr: float = c.maxX - p.x
				var t: float = p.z - c.minZ
				var b: float = c.maxZ - p.z
				var m := minf(minf(l, rr), minf(t, b))
				if m == l: p.x = c.minX - r
				elif m == rr: p.x = c.maxX + r
				elif m == t: p.z = c.minZ - r
				else: p.z = c.maxZ + r
		if not hit: break
	return p

static func pointBlocked(x: float, z: float, y: float, colliders, pad: float = 0.0) -> bool:
	for c in _near(colliders, x - pad, x + pad, z - pad, z + pad):
		if c.get("off", false) or y > c.top or (c.has("bot") and y < c.bot): continue
		if x > c.minX - pad and x < c.maxX + pad and z > c.minZ - pad and z < c.maxZ + pad: return true
	return false

## The highest walkable top under (x, z) that is no higher than maxY (0 = the floor itself).
static func supportAt(x: float, z: float, maxY: float, colliders, pad: float = 0.12, walkOnly: bool = false) -> float:
	var best := 0.0
	for c in _near(colliders, x - pad, x + pad, z - pad, z + pad):
		if c.get("off", false) or c.get("barrier", false) or c.get("door", false) or c.top > maxY or c.top <= best: continue
		if walkOnly and not c.get("walk", false): continue
		if x > c.minX - pad and x < c.maxX + pad and z > c.minZ - pad and z < c.maxZ + pad: best = c.top
	return best

## What's directly in front at (x, z): {top, barrier}.
static func obstacleAt(x: float, z: float, colliders, lift: float = 0.0) -> Dictionary:
	var top := 0.0
	var barrier := false
	for c in _near(colliders, x, x, z, z):
		if c.get("off", false) or (c.has("bot") and lift < c.bot - 0.5): continue
		if x > c.minX and x < c.maxX and z > c.minZ and z < c.maxZ:
			top = maxf(top, c.top)
			if c.get("barrier", false) or c.get("door", false): barrier = true
	return {"top": top, "barrier": barrier}
