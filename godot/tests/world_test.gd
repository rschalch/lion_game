extends RefCounted
## World.buildWorld: timing and counts, to compare with the JS version.
## JS reference (src/world.js run in node with mocked three/textures and buildCity stubbed out):
##   colliders/floor [3677,3405,3765,3473,3457,3715,3784,4079,163]  wander [194,540,583,559,564,563,536,575,120]
##   decks [0,6,8,8,7,8,7,2,0]  lightSources 4333  litZones 1139  doors 1024  openStores 541  closedStores 1021
##   F1 csum 262927.11 wsum -210.50 ... lsum 3570842.53  nsum 11149 (checksums below; city adds to floor 1)
func run(root: Node, _args):
	var scene := Node3D.new(); root.add_child(scene)
	var t := Time.get_ticks_msec()
	var W: Dictionary = World.buildWorld(scene)
	var dt := Time.get_ticks_msec() - t
	print("BUILD ms ", dt, " tex ", Tex.stats)
	print("floors ", W.floors.size())
	var cs := []
	var wp := []
	var dk := []
	for B in W.floors:
		cs.append(B.colliders.size()); wp.append(B.wanderPoints.size()); dk.append(B.decks.size())
	print("colliders/floor ", cs)
	print("wander/floor ", wp)
	print("decks/floor ", dk)
	print("lightSources ", W.lightSources.size(), " litZones ", W.litZones.size())
	print("doors ", W.doors.size(), " openStores ", W.openStores.size(), " closedStores ", W.closedStores.size())
	print("neonMats ", W.neonMats.size(), " foodSpots ", W.foodSpots.size(), " meatStores ", W.meatStores.size(), " torchShops ", W.torchShops.size())
	var per := {}
	for l in W.lightSources: per[l.f] = per.get(l.f, 0) + 1
	print("lights/floor ", per)
	var meshes := 0
	var stack: Array = [W.root]
	while stack.size():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D: meshes += 1
		stack.append_array(n.get_children())
	print("mesh nodes ", meshes)
	var fs := []
	for s in W.foodSpots: fs.append("%s@%d" % [s.name, s.f])
	print("foodSpots ", fs)
	checksums(W)
	return 0

static func r6(v: float) -> float: return floor(v * 1000 + 0.5) / 1000

## Checksums matching the JS harness (scratchpad jsrun/run_stub.mjs).
static func checksums(W: Dictionary) -> void:
	for B in W.floors:
		var cs := 0.0
		var ws := 0.0
		for c in B.colliders:
			var op = c.opaque
			cs += r6(c.minX) + 3 * r6(c.maxX) + 7 * r6(c.minZ) + 11 * r6(c.maxZ) + 13 * r6(c.top) + (17 if c.get("walk", false) else 0) + (19 if c.get("barrier", false) else 0) + (23 if (op is String and op == "low") else (29 if (op is bool and op) else 0)) + (31 * r6(c.bot) if c.has("bot") else 0.0)
		for w in B.wanderPoints: ws += r6(w.x) + 3 * r6(w.z) + (5 * w.y if w.has("y") else 0.0)
		print("F ", B.f, " csum ", "%.2f" % cs, " wsum ", "%.2f" % ws)
	var ls := 0.0
	for l in W.lightSources:
		var fl = l.get("flicker", false)
		var col: Color = l.color
		ls += r6(l.x) + 3 * r6(l.y) + 7 * r6(l.z) + 11 * l.intensity + 13 * l.distance + (17 if l.on else 0) + (19 if (fl is String and fl == "dying") else (23 if (fl is String and fl == "strobe") else (29 if (fl is bool and fl) else 0))) + (31 if l.get("power", false) else 0) + 37 * r6(col.r + 2 * col.g + 4 * col.b)
	print("lsum ", "%.2f" % ls)
	var ns := 0
	for n in W.neonMats: ns += (1 if n.flicker else 0) + n.f * 3
	print("nsum ", ns)
