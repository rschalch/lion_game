class_name Nav
extends RefCounted
## Port of the module-level parts of src/nav.js: LION_LEAP and planRoute.
## The grid itself is NavGrid (nav_grid.gd).

## Low furniture the lion simply leaps onto / over (m).
const LION_LEAP := 1.25

## The lion's body radius (m): its wall collision, and how far the nav grid keeps its paths off walls.
## Scaled with the model (lion_model.gd root scale 1.584 -> 0.5 * 1.44).
const LION_R := 0.72

## Plan which links to take to get from {f,x,z} to {f,x,z}. Returns [{link, forward}] (may be empty),
## or null when no route exists.
static func planRoute(links: Array, from: Dictionary, to: Dictionary, canUse: Callable):
	if from.f == to.f: return []
	var usable: Array = links.filter(canUse)
	var nodes: Array = [] # endpoint nodes
	for i in usable.size():
		var l: Dictionary = usable[i]
		nodes.append({"f": l.a.f, "x": l.a.x, "z": l.a.z, "li": i, "end": "a"})
		nodes.append({"f": l.b.f, "x": l.b.x, "z": l.b.z, "li": i, "end": "b"})
	var N := nodes.size()
	var dist := PackedFloat64Array(); dist.resize(N); dist.fill(INF)
	var prev := PackedInt32Array(); prev.resize(N); prev.fill(-1)
	var via := PackedByteArray(); via.resize(N)
	var done := PackedByteArray(); done.resize(N)
	for i in N:
		if nodes[i].f == from.f: dist[i] = U.hypot(from.x - nodes[i].x, from.z - nodes[i].z)
	var best := INF
	var bestNode := -1
	for _iter in N:
		var u := -1
		var du := INF
		for i in N:
			if not done[i] and dist[i] < du: du = dist[i]; u = i
		if u < 0: break
		done[u] = 1
		var nu: Dictionary = nodes[u]
		# traverse the link from this endpoint to its other endpoint
		var other := u + 1 if nu.end == "a" else u - 1
		var lc: float = usable[nu.li].cost
		if not done[other] and du + lc < dist[other]: dist[other] = du + lc; prev[other] = u; via[other] = 1
		# walking on the same floor
		for i in N:
			if done[i] or nodes[i].f != nu.f or i == other: continue
			var nd := du + U.hypot(nu.x - nodes[i].x, nu.z - nodes[i].z)
			if nd < dist[i]: dist[i] = nd; prev[i] = u; via[i] = 0
		if nu.f == to.f and via[u] == 1:
			var total := du + U.hypot(nu.x - to.x, nu.z - to.z)
			if total < best: best = total; bestNode = u
	if bestNode < 0: return null
	var route: Array = []
	var n := bestNode
	while n >= 0 and prev[n] >= 0:
		if via[n] == 1:
			route.append({"link": usable[nodes[n].li], "forward": nodes[n].end == "b"})
		n = prev[n]
	route.reverse()
	return route
