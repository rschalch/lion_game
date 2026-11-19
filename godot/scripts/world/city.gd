class_name City
extends RefCounted
## Port of src/city.js. The city around the Halvorsen Galleria: the mall's own car parks between
## the wings, a boulevard all the way round, a ring of city blocks cut by cross streets, an outer
## street, and police roadblocks where the cross streets leave the district. Beyond that the city
## is scenery. Everything here is drawn at all times (you see it from every floor and the roof); its
## colliders join the ground floor's, which is street level.

const OUT_RY := [PI / 2, 0.0, -PI / 2, PI]   # facing outward from side q
const FAC_TILE_W := 24.0
const FAC_TILE_H := 28.0
const SHOP_H := 4.5

static var _shutter: StandardMaterial3D = null

static func R(minX: float, maxX: float, minZ: float, maxZ: float) -> Dictionary:
	return {"minX": minX, "maxX": maxX, "minZ": minZ, "maxZ": maxZ}
## side q (0 E, 1 S, 2 W, 3 N): local r = distance outward, u = along the side
static func sp(q: int, r: float, u: float) -> Dictionary:
	var p: Array = C.rotPt(q, r, u)
	return {"x": p[0], "z": p[1]}
static func sideRect(q: int, r0: float, r1: float, u0: float, u1: float) -> Dictionary:
	var a: Array = C.rotPt(q, r0, u0); var b: Array = C.rotPt(q, r1, u1)
	return R(minf(a[0], b[0]), maxf(a[0], b[0]), minf(a[1], b[1]), maxf(a[1], b[1]))
static func nearCross(u: float, d: float) -> bool:
	for c in C.CROSS:
		if absf(u - c) < d: return true
	return false
static func _crossNear(u: float, d: float) -> bool: return nearCross(u, d)
static func rr(rng, a: float, b: float) -> float: return a + rng.next() * (b - a)
static func _mesh(g: Geo, mat: Material, x: float, y: float, z: float) -> MeshInstance3D:
	var m := Geo.mesh_node(g, mat)
	m.position = Vector3(x, y, z)
	return m

static func cityMats() -> Dictionary:
	var std := func(o: Dictionary) -> StandardMaterial3D: return Mat.std(o)
	var glow := Tex.glowTexture()
	var Cm := {
		"road": std.call({"map": Tex.asphaltTexture(), "roughness": 0.95}),
		"lot": std.call({"map": Tex.asphaltTexture(), "color": 0x9a9a9a, "roughness": 0.95}),
		"walk": std.call({"map": Tex.pavingTexture(), "roughness": 0.9}),
		"grass": std.call({"map": Tex.grassTexture(), "roughness": 1.0}),
		"line": std.call({"color": 0xcfcbc0, "roughness": 0.7}),
		"lineY": std.call({"color": 0xc89a24, "roughness": 0.7}),
		"pole": std.call({"color": 0x2a2e33, "roughness": 0.5, "metalness": 0.6}),
		"lens": Mat.basic({"color": 0xffc98a, "toneMapped": false}),
		"lensLed": Mat.basic({"color": 0xe8f0ff, "toneMapped": false}),
		"lensOff": std.call({"color": 0x3a3a38, "roughness": 0.4}),
		"leaf2": std.call({"color": 0x18301c, "roughness": 1.0, "flatShading": true}),
		"pine": std.call({"color": 0x142818, "roughness": 1.0, "flatShading": true}),
		"hedge": std.call({"color": 0x1a2e1a, "roughness": 1.0}),
		"stone": std.call({"color": 0x8e887c, "roughness": 0.8}),
		"bronze": std.call({"color": 0x4a3a26, "roughness": 0.4, "metalness": 0.8}),
		"globe": Mat.basic({"color": 0xffe0b0, "toneMapped": false}),
		"pool": Mat.basic({"map": glow, "color": 0xff9a40, "transparent": true, "opacity": 0.28, "blending": "additive", "depthWrite": false}),
		"parkPool": Mat.basic({"map": glow, "color": 0xffa860, "transparent": true, "opacity": 0.4, "blending": "additive", "depthWrite": false}),
		"poolLed": Mat.basic({"map": glow, "color": 0x9ab8ff, "transparent": true, "opacity": 0.22, "blending": "additive", "depthWrite": false}),
		"roofTop": std.call({"color": 0x1c1d1f, "roughness": 1.0}),
		"mallSkin": std.call({"map": Tex.plainNoiseTexture("#7a766e", 12, 4000), "roughness": 0.85}),
		"spandrel": std.call({"color": 0x23272c, "roughness": 0.45, "metalness": 0.5}),
		"jersey": std.call({"color": 0xb0aca2, "roughness": 0.9}),
		"stripe": std.call({"color": 0xc83a1c, "roughness": 0.6}),
		"fence": std.call({"color": 0x9aa0a6, "roughness": 0.5, "metalness": 0.6, "transparent": true, "opacity": 0.35, "depthWrite": false, "side": "double"}),
		"hydrant": std.call({"color": 0xa02018, "roughness": 0.6}),
		"mailbox": std.call({"color": 0x1c3a7a, "roughness": 0.5, "metalness": 0.3}),
		"grate": std.call({"color": 0x141414, "roughness": 0.8, "metalness": 0.5}),
		"shelter": std.call({"color": 0x9fc0dd, "transparent": true, "opacity": 0.18, "roughness": 0.05, "metalness": 0.5, "depthWrite": false, "side": "double"}),
		"ad": Mat.basic({"color": 0xd8e6ff, "toneMapped": false}),
		"bus": std.call({"color": 0x245a8c, "roughness": 0.4, "metalness": 0.4}),
		"police": std.call({"color": 0x14161a, "roughness": 0.35, "metalness": 0.6}),
		"policeWhite": std.call({"color": 0xe8e8e8, "roughness": 0.35, "metalness": 0.4}),
		"amber": Mat.basic({"color": 0xffa020, "toneMapped": false}),
		"sigRed": std.call({"color": 0x3a0806, "roughness": 0.4}),
		"sigGreen": std.call({"color": 0x06240c, "roughness": 0.4}),
		"sigBox": std.call({"color": 0x1a1c1a, "roughness": 0.6}),
		"barRed": Mat.basic({"color": 0xff2020, "toneMapped": false}),
		"barBlue": Mat.basic({"color": 0x2050ff, "toneMapped": false}),
		"aviation": Mat.basic({"map": glow, "color": 0xff2020, "transparent": true, "depthWrite": false, "blending": "additive"}),
	}
	Cm.facade = []
	for kind in [0, 1, 2]:
		for seed in [1, 2]:
			var ft: Dictionary = Tex.facadeTextures(kind, seed + kind * 7)
			Cm.facade.append(std.call({"map": ft.map, "emissiveMap": ft.emissiveMap, "emissive": 0xffffff, "emissiveIntensity": 1.15, "roughness": 0.35 if kind == 0 else 0.85, "metalness": 0.45 if kind == 0 else 0.05}))
	var sf: Dictionary = Tex.shopfrontTextures(5)
	Cm.shop = std.call({"map": sf.map, "emissiveMap": sf.emissiveMap, "emissive": 0xffffff, "emissiveIntensity": 1.0, "roughness": 0.6})
	var sf2: Dictionary = Tex.shopfrontTextures(11)
	Cm.shop2 = std.call({"map": sf2.map, "emissiveMap": sf2.emissiveMap, "emissive": 0xffffff, "emissiveIntensity": 1.0, "roughness": 0.6})
	return Cm

## Returns W.city: {blink, glows, B, mapRoads, mapWalks, mapBlocks, mapPark, police}.
static func buildCity(W: Dictionary, M: Dictionary, rng, root: Node3D, edges: Array) -> Dictionary:
	var B := FloorBuilder.new(C.GROUND, root)
	var F := Frame.new(B)
	var Cm := cityMats()
	var city := {"blink": [], "glows": [], "B": B, "mapRoads": [], "mapWalks": [], "mapBlocks": [], "mapPark": []}
	var CITY: Dictionary = C.CITY
	var ctx := {"W": W, "M": M, "rng": rng, "B": B, "F": F, "C": Cm, "city": city}

	# ---------------------------------------------------------------- ground surfaces
	# the road surface everywhere outside the mall square (also under the scenery)
	var FAR := 1700.0
	var EXT: float = C.EXT
	for r in WB.rectMinus(R(-FAR, FAR, -FAR, FAR), [R(-EXT, EXT, -EXT, EXT)]): B.floorPlane(r, Cm.road, -0.1, 10)
	# the mall's grounds: car parks; the enclosed light courts are gardens
	for r in WB.rectMinus(R(-EXT, EXT, -EXT, EXT), C.FOOTPRINT):
		var cx: float = (r.minX + r.maxX) / 2; var cz: float = (r.minZ + r.maxZ) / 2
		var court: bool = C.inCourtyard(cx, cz)
		B.floorPlane(r, Cm.grass if court else Cm.lot, 0, 6 if court else 12)
		if not court: city.mapWalks.append(r)
	# roads, blocks and the sidewalks between them
	var roads: Array = []; var blocks: Array = []; var cont: Array = []
	for q in 4:
		roads.append(sideRect(q, CITY.road0, CITY.road1, -CITY.road1, CITY.road1))
		roads.append(sideRect(q, CITY.oroad0, CITY.oroad1, -CITY.oroad1, CITY.oroad1))
		for c in C.CROSS:
			roads.append(sideRect(q, CITY.road1, CITY.oroad0, c - C.CROSS_RHW, c + C.CROSS_RHW))
			cont.append({"q": q, "c": c})
			roads.append(sideRect(q, CITY.oroad1, FAR, c - C.CROSS_RHW, c + C.CROSS_RHW))
		# blocks between the cross streets, and one at each corner
		var cuts: Array = [-CITY.blk0]
		for c in C.CROSS: cuts.append(c - C.CROSS_HW); cuts.append(c + C.CROSS_HW)
		cuts.append(CITY.blk0)
		for i in range(0, cuts.size(), 2):
			if cuts[i + 1] - cuts[i] < 5: continue
			blocks.append({"q": q, "r0": CITY.blk0, "r1": CITY.blk1, "u0": cuts[i], "u1": cuts[i + 1]})
		blocks.append({"q": q, "r0": CITY.blk0, "r1": CITY.blk1, "u0": CITY.blk0, "u1": CITY.blk1, "corner": true})
	var blockRects: Array = blocks.map(func(b): return sideRect(b.q, b.r0, b.r1, b.u0, b.u1))
	var lim: float = CITY.block + 6
	city.mapRoads = roads.map(func(r): return R(maxf(r.minX, -lim), minf(r.maxX, lim), maxf(r.minZ, -lim), minf(r.maxZ, lim)))
	city.mapBlocks = blockRects
	var S0: float = CITY.side0
	var ring := [R(S0, CITY.lim, -CITY.lim, CITY.lim), R(-CITY.lim, -S0, -CITY.lim, CITY.lim), R(-S0, S0, S0, CITY.lim), R(-S0, S0, -CITY.lim, -S0)]
	var holes: Array = roads + blockRects
	for rg in ring:
		for r in WB.rectMinus(rg, holes):
			walkBox(B, Cm, r); city.mapWalks.append(r)
	# sidewalks of the cross streets beyond the outer street (scenery, behind the roadblocks)
	for cc in cont:
		for s in [-1, 1]: walkBox(B, Cm, sideRect(cc.q, CITY.lim, CITY.outer1 + 380, cc.c + s * C.CROSS_RHW, cc.c + s * C.CROSS_HW))

	# ---------------------------------------------------------------- road markings
	for q in 4:
		var mid: float = (CITY.road0 + CITY.road1) / 2; var omid: float = (CITY.oroad0 + CITY.oroad1) / 2
		for ab in runs(-CITY.road0 + 1, CITY.road0 - 1, C.CROSS_HW + 1):
			for d in [-0.16, 0.16]: paintR(B, Cm, q, mid + d - 0.06, mid + d + 0.06, ab[0], ab[1], Cm.lineY)
			for lane in [CITY.road0 + 4.5, CITY.road1 - 4.5]:
				var u: float = ab[0] + 2
				while u + 3 < ab[1]:
					paintR(B, Cm, q, lane - 0.07, lane + 0.07, u, u + 3); u += 9
		for ab in runs(-CITY.oroad0 + 1, CITY.oroad0 - 1, C.CROSS_HW + 1):
			for d in [-0.16, 0.16]: paintR(B, Cm, q, omid + d - 0.06, omid + d + 0.06, ab[0], ab[1], Cm.lineY)
		for c in C.CROSS:
			var r: float = CITY.road1 + 7
			while r + 3 < CITY.oroad0 - 6:
				paintR(B, Cm, q, r, r + 3, c - 0.07, c + 0.07, Cm.lineY); r += 9
			# zebra crossings over the cross street at both ends, and over both ring roads beside it
			for rr01 in [[CITY.road1 + 1.2, CITY.road1 + 4.6], [CITY.blk1 + 0.6, CITY.oroad0 - 0.8]]:
				var u: float = c - C.CROSS_RHW + 0.8
				while u < c + C.CROSS_RHW - 0.5:
					paintR(B, Cm, q, rr01[0], rr01[1], u, u + 0.55); u += 1.1
			for rr01 in [[CITY.road0, CITY.road1], [CITY.oroad0, CITY.oroad1]]:
				for s in [-1, 1]:
					var u0: float = c + s * (C.CROSS_RHW + 0.8); var u1: float = c + s * (C.CROSS_HW - 0.2)
					var rz: float = rr01[0] + 0.6
					while rz < rr01[1] - 0.5:
						paintR(B, Cm, q, rz, rz + 0.55, minf(u0, u1), maxf(u0, u1)); rz += 1.1
					paintR(B, Cm, q, rr01[0] + 0.3, rr01[1] - 0.3, c + s * (C.CROSS_HW + 0.6) - 0.15, c + s * (C.CROSS_HW + 0.6) + 0.15)   # stop line

	# ---------------------------------------------------------------- buildings
	# the city blocks: solid to the touch, never climbable
	for i in blocks.size():
		fillBlock(ctx, blockRects[i], 40.0 if blocks[i].get("corner", false) else 46.0)
		WB.bar(B.collider(blockRects[i].minX, blockRects[i].maxX, blockRects[i].minZ, blockRects[i].maxZ, 300, true))
	# the outer ring of buildings (gaps where the cross streets leave)
	for q in 4:
		var ext: float = CITY.outer1 if q % 2 == 0 else CITY.lim
		var cuts: Array = [-ext]
		for c in C.CROSS: cuts.append(c - C.CROSS_HW); cuts.append(c + C.CROSS_HW)
		cuts.append(ext)
		for i in range(0, cuts.size(), 2):
			var r := sideRect(q, CITY.lim, CITY.outer1, cuts[i], cuts[i + 1])
			fillBlock(ctx, r, 44, 20)
			WB.bar(B.collider(r.minX, r.maxX, r.minZ, r.maxZ, 300, true))
	# scenery: the rest of the city, out into the fog
	var O: float = CITY.outer1
	for q in 4:
		for r01 in [[O + 16, O + 110], [O + 130, O + 230], [O + 252, O + 370]]:
			var ulim: float = r01[1] if q % 2 == 0 else r01[0] - 16
			var cuts: Array = [-ulim]
			for c in [-760.0, -620.0, -470.0] + C.CROSS + [470.0, 620.0, 760.0]:
				if absf(c) < ulim - 20: cuts.append(c - C.CROSS_HW); cuts.append(c + C.CROSS_HW)
			cuts.append(ulim)
			for i in range(0, cuts.size(), 2):
				if cuts[i + 1] - cuts[i] > 8: fillBlock(ctx, sideRect(q, r01[0], r01[1], cuts[i], cuts[i + 1]), 50, 60, r01[0] < O + 120)

	# ---------------------------------------------------------------- the mall's outside
	mallFacade(B, F, Cm, edges, city)

	# ---------------------------------------------------------------- street furniture
	ctx.lamps = []
	for q in 4:
		var carRy := q % 2; var crossRy := 1 - carRy
		var inward := [-1.0, 0.0]; var outward := [1.0, 0.0]
		# boulevard: lamps on both sidewalks, trees, cars along both curbs
		var u: float = -CITY.road0 + 12
		while u <= CITY.road0 - 12:
			if not nearCross(u, C.CROSS_HW + 3): lamp(ctx, q, CITY.road1 + 0.6, u, inward)
			if not nearCross(u, C.CROSS_HW + 3) and absf(u) > 40: lamp(ctx, q, CITY.road0 - 0.6, u, outward)
			u += 30
		u = -CITY.road0 + 27
		while u <= CITY.road0 - 12:
			if not nearCross(u, C.CROSS_HW + 4):
				var tp := sp(q, CITY.blk0 - 1.8, u)
				tree(ctx, tp.x, tp.z)
				if absf(u) > 40:
					var p := sp(q, CITY.side0 + 2.6, u); tree(ctx, p.x, p.z)
			u += 30
		u = -CITY.road0 + 6
		while u <= CITY.road0 - 6:
			if not nearCross(u, C.CROSS_HW + 5) and not (q == 2 and u > 26 and u < 50):   # bus stop
				if rng.next() < 0.42:
					var p := sp(q, CITY.road1 - 1.25, u); WP.car(B, p.x, p.z, carRy, M, rng)
				if absf(u) > 44 and rng.next() < 0.22:
					var p := sp(q, CITY.road0 + 1.25, u); WP.car(B, p.x, p.z, carRy, M, rng)
			u += 6.4
		# the outer street
		u = -CITY.oroad0 + 14
		while u <= CITY.oroad0 - 14:
			if not nearCross(u, C.CROSS_HW + 3):
				lamp(ctx, q, CITY.oroad0 - 0.6, u, outward, true)
				lamp(ctx, q, CITY.oroad1 + 0.6, u + 16, inward, true)
			u += 32
		u = -CITY.oroad0 + 6
		while u <= CITY.oroad0 - 6:
			if not nearCross(u, C.CROSS_HW + 5):
				if rng.next() < 0.35:
					var p := sp(q, CITY.oroad0 + 1.25, u); WP.car(B, p.x, p.z, carRy, M, rng)
				if rng.next() < 0.35:
					var p := sp(q, CITY.oroad1 - 1.25, u); WP.car(B, p.x, p.z, carRy, M, rng)
			u += 6.4
		# cross streets
		for c in C.CROSS:
			var r: float = CITY.blk0 + 10
			while r < CITY.blk1 - 4:
				lamp(ctx, q, r, c - C.CROSS_RHW - 0.6, [0.0, 1.0], true)
				lamp(ctx, q, r + 13, c + C.CROSS_RHW + 0.6, [0.0, -1.0], true)
				r += 26
			r = CITY.blk0 + 4
			while r < CITY.blk1 - 4:
				for s in [-1, 1]:
					if rng.next() < 0.3:
						var p := sp(q, r, c + s * (C.CROSS_RHW - 1.25)); WP.car(B, p.x, p.z, crossRy, M, rng)
				r += 6.4
			# signals at the junctions with both ring roads
			for s in [-1, 1]:
				signalPost(ctx, q, CITY.road1 + 0.7, c + s * (C.CROSS_RHW + 0.6))
				signalPost(ctx, q, CITY.blk1 + 0.5, c + s * (C.CROSS_RHW + 0.6))
			if absf(c) > 10: signalPost(ctx, q, CITY.road0 - 0.7, c)
			var hp := sp(q, CITY.road1 + 2.2, c + C.CROSS_HW + 2); hydrant(B, Cm, hp.x, hp.z)
			var mp := sp(q, CITY.blk1 + 2.5, c - C.CROSS_HW - 2.5); mailbox(B, Cm, mp.x, mp.z)
			var bp := sp(q, CITY.road1 + 4.2, c - C.CROSS_HW - 4); B.box(bp.x, 0.5, bp.z, 0.6, 1, 0.6, M.bin, {"opaque": "low", "cast": false})
			roadblock(B, F, Cm, M, q, c, city, rng)
		# a few benches along the boulevard
		u = -CITY.road0 + 30
		while u <= CITY.road0 - 30:
			if not nearCross(u, C.CROSS_HW + 4):
				var p := sp(q, CITY.blk0 - 0.9, u + 7)
				WP.bench(F, p.x, p.z, M, q % 2 == 1, true)
			u += 57
	# the bus stop opposite the main entrance (West side), with a bus that never left
	if true:
		var q := 2; var u0 := 38.0; var p := sp(q, CITY.road1 - 1.5, u0)
		B.box(p.x, 1.9, p.z, 12, 3.0, 2.55, Cm.bus, {"opaque": true, "cast": false})
		B.box(p.x, 2.2, p.z, 11.4, 1.0, 2.6, M.carGlass, {"collide": false, "cast": false})
		for dx in [-3.8, 3.8]:
			for dz in [-1.15, 1.15]:
				var w := _mesh(Geo.cylinder(0.5, 0.5, 0.3, 10), M.tyre, p.x + dx, 0.5, p.z + dz); w.rotation.x = PI / 2; F.add(w)
		WP.plainSign(F, p.x - 5.9, 3.1, p.z, -PI / 2, "42  CENTRAL", "#ffb030", 2.1, 0.32)
		var s := sp(q, CITY.blk0 - 3, u0 + 1)
		B.box(s.x, 2.5, s.z, 0.12, 0.1, 5, M.frame, {"collide": false, "cast": false})
		B.box(s.x + 0.9, 1.25, s.z, 0.05, 2.4, 4.6, Cm.shelter, {"collide": false, "cast": false})
		B.box(s.x, 2.55, s.z, 2.0, 0.08, 5.2, M.frame, {"collide": false, "cast": false})
		B.box(s.x + 0.85, 1.3, s.z - 2.2, 0.15, 2.0, 1.2, Cm.ad, {"collide": false, "cast": false})
		B.collider(s.x + 0.8, s.x + 1.0, s.z - 2.6, s.z + 2.6, 2.6, false)
		WP.bench(F, s.x + 0.35, s.z + 0.6, M, false, true)
		W.lightSources.append({"f": C.GROUND, "x": s.x + 0.4, "y": C.GROUND * C.H + 1.4, "z": s.z - 2.2, "color": Mat.col(0xcfe0ff), "intensity": 5, "distance": 7, "on": true})

	# ---------------------------------------------------------------- the mall's car parks, the park
	carParks(W, B, F, Cm, M, rng, city)
	park(W, B, F, Cm, M, rng, city)

	# light glows (lamps, signals, aviation lights) as one cloud of sprites
	glowPoints(B, city)
	city.blink.append({"mat": Cm.amber, "on": 0xffa020, "off": 0x1a0c02, "period": 1.2, "duty": 0.5})
	city.blink.append({"mat": Cm.barRed, "on": 0xff2020, "off": 0x1a0202, "period": 0.7, "duty": 0.5})
	city.blink.append({"mat": Cm.barBlue, "on": 0x2050ff, "off": 0x02041a, "period": 0.7, "duty": 0.5, "phase": 0.35})
	B.finish()
	W.floors[C.GROUND].colliders.append_array(B.colliders)
	return city

# ------------------------------------------------------------------------------------------------
static func walkBox(B: FloorBuilder, Cm: Dictionary, r: Dictionary) -> void:
	for p in FloorBuilder.chunkTiles(r):   # one piece per chunk (B25)
		var w: float = p.maxX - p.minX; var d: float = p.maxZ - p.minZ
		var cx: float = (p.minX + p.maxX) / 2; var cz: float = (p.minZ + p.maxZ) / 2
		var g := Geo.box(w, 0.12, d).scaleUV(w / 6, d / 6)
		# the paving runs on across the cuts: the top face's uvs from world x/z
		for i in g.uvs.size():
			if g.norms[i].y > 0.5: g.uvs[i] = Vector2((g.verts[i].x + cx - r.minX) / 6, (r.maxZ - g.verts[i].z - cz) / 6)
		B.geo(g, Cm.walk, cx, -0.06, cz, {"cast": false})

static func paintR(B: FloorBuilder, Cm: Dictionary, q: int, r0: float, r1: float, u0: float, u1: float, mat: Material = null) -> void:
	var r := sideRect(q, r0, r1, u0, u1)
	B.geo(Geo.plane(r.maxX - r.minX, r.maxZ - r.minZ), mat if mat else Cm.line, (r.minX + r.maxX) / 2, -0.088, (r.minZ + r.maxZ) / 2, {"rx": -PI / 2, "cast": false})

## [u0,u1] minus the cross street mouths
static func runs(u0: float, u1: float, skip: float) -> Array:
	var out: Array = []; var a := u0
	for c in C.CROSS:
		var lo: float = c - skip; var hi: float = c + skip
		if hi < u0 or lo > u1: continue
		if lo > a: out.append([a, lo])
		a = maxf(a, hi)
	if a < u1: out.append([a, u1])
	return out

static func facadePlane(B: FloorBuilder, mat: Material, cx: float, cy: float, cz: float, w: float, h: float, ry: float, u0: float, v0: float, su: float, sv: float) -> void:
	var g := Geo.plane(w, h).duplicate_geo()
	for i in g.uvs.size(): g.uvs[i] = Vector2(u0 + g.uvs[i].x * su, v0 + g.uvs[i].y * sv)
	B.geo(g, mat, cx, cy, cz, {"ry": ry, "cast": false})

## a box-shaped building on world rect r, from y0 up to h; shop band at street level if shops
static func building(ctx: Dictionary, r: Dictionary, h: float, y0: float = 0.0, shops: bool = true, mat: Material = null) -> Material:
	var rng = ctx.rng; var B: FloorBuilder = ctx.B; var Cm: Dictionary = ctx.C
	var m: Material = mat if mat else Cm.facade[floori(rng.next() * Cm.facade.size())]
	var shop: Material = Cm.shop if rng.next() < 0.5 else Cm.shop2
	var w: float = r.maxX - r.minX; var d: float = r.maxZ - r.minZ; var cx: float = (r.minX + r.maxX) / 2; var cz: float = (r.minZ + r.maxZ) / 2
	var fy0 := SHOP_H if shops and y0 == 0 else y0
	var vOff := floorf(rng.next() * 8) / 8
	for side in [[cx, r.maxZ, w, 0.0], [cx, r.minZ, w, PI], [r.maxX, cz, d, PI / 2], [r.minX, cz, d, -PI / 2]]:
		var u0 := floorf(rng.next() * 8) / 8
		if h - fy0 > 0.5: facadePlane(B, m, side[0], (fy0 + h) / 2, side[1], side[2], h - fy0, side[3], u0, vOff, side[2] / FAC_TILE_W, (h - fy0) / FAC_TILE_H)
		if shops and y0 == 0: facadePlane(B, shop, side[0], SHOP_H / 2, side[1], side[2], SHOP_H, side[3], rng.next(), 0, side[2] / FAC_TILE_W, 1)
	B.geo(Geo.plane(w, d), Cm.roofTop, cx, h, cz, {"rx": -PI / 2, "cast": false})
	# parapet lip
	for p in [[cx, r.minZ, w, 0.3], [cx, r.maxZ, w, 0.3], [r.minX, cz, 0.3, d], [r.maxX, cz, 0.3, d]]:
		B.box(p[0], h + 0.45, p[1], p[2], 0.9, p[3], Cm.roofTop, {"collide": false, "cast": false})
	return m

static func roofStuff(ctx: Dictionary, r: Dictionary, h: float) -> void:
	var rng = ctx.rng; var B: FloorBuilder = ctx.B; var M: Dictionary = ctx.M; var F: Frame = ctx.F
	var w: float = r.maxX - r.minX; var d: float = r.maxZ - r.minZ; var cx: float = (r.minX + r.maxX) / 2; var cz: float = (r.minZ + r.maxZ) / 2
	for i in mini(4, floori(w * d / 300)):
		var x := cx + rr(rng, -w / 3, w / 3); var z := cz + rr(rng, -d / 3, d / 3)
		var bw := rr(rng, 2, 5); var bd := rr(rng, 2, 4)
		B.box(x, h + 1, z, bw, 2, bd, M.hvac, {"collide": false, "cast": false})
	if rng.next() < 0.25:
		var tx := cx + rr(rng, -w / 4, w / 4); var tz := cz + rr(rng, -d / 4, d / 4)
		F.add(_mesh(Geo.cylinder(1.6, 1.6, 3.2, 12), M.wood, tx, h + 3.4, tz))
		for dd in [[-1, -1], [1, -1], [-1, 1], [1, 1]]: B.box(tx + dd[0], h + 0.9, tz + dd[1], 0.15, 1.8, 0.15, ctx.C.pole, {"collide": false, "cast": false})
	if h > 70:
		F.add(_mesh(Geo.cylinder(0.1, 0.25, 14, 6), M.steel, cx, h + 7, cz))
		ctx.city.glows.append({"x": cx, "y": h + 14.2, "z": cz, "aviation": true})

static func height(rng, far: float = 0.0) -> float:
	var r: float = rng.next()
	var h := rr(rng, 12, 32) if r < 0.62 else (rr(rng, 32, 66) if r < 0.9 else rr(rng, 66, 120 + far))
	return SHOP_H + roundf((h - SHOP_H) / 3.5) * 3.5

static func split(rng, r: Dictionary, mx: float, out: Array) -> Array:
	var w: float = r.maxX - r.minX; var d: float = r.maxZ - r.minZ
	if w <= mx and d <= mx: out.append(r); return out
	var t := rr(rng, 0.35, 0.65)
	if w >= d:
		var x: float = r.minX + w * t
		split(rng, R(r.minX, x, r.minZ, r.maxZ), mx, out); split(rng, R(x, r.maxX, r.minZ, r.maxZ), mx, out)
	else:
		var z: float = r.minZ + d * t
		split(rng, R(r.minX, r.maxX, r.minZ, z), mx, out); split(rng, R(r.minX, r.maxX, z, r.maxZ), mx, out)
	return out

static func fillBlock(ctx: Dictionary, r: Dictionary, maxPart: float, far: float = 0.0, shops: bool = true) -> void:
	var rng = ctx.rng
	for p in split(rng, r, maxPart, []):
		var h := height(rng, far); var w: float = p.maxX - p.minX; var d: float = p.maxZ - p.minZ
		if h > 50 and w > 24 and d > 24:   # podium and a tower set back on it
			var ph := SHOP_H + 3.5 * floorf(rr(rng, 2, 5))
			building(ctx, p, ph, 0, shops)
			var t := R(p.minX + 4, p.maxX - 4, p.minZ + 4, p.maxZ - 4)
			building(ctx, t, h, ph, false)
			roofStuff(ctx, t, h)
		else:
			building(ctx, p, h, 0, shops); roofStuff(ctx, p, h)

static func lamp(ctx: Dictionary, q: int, r: float, u: float, armDir: Array, led: bool = false) -> void:
	var B: FloorBuilder = ctx.B; var Cm: Dictionary = ctx.C; var rng = ctx.rng
	var p := sp(q, r, u); var a := sp(q, armDir[0], armDir[1])   # arm direction in world (rotation of a local vector)
	var ax: float = a.x; var az: float = a.z; var hx: float = p.x + ax * 2.1; var hz: float = p.z + az * 2.1
	B.geo(Geo.cylinder(0.08, 0.13, 8, 8), Cm.pole, p.x, 4, p.z, {"cast": false})
	B.box(p.x + ax * 1.05, 7.95, p.z + az * 1.05, 2.1 if absf(ax) > 0.5 else 0.1, 0.1, 2.1 if absf(az) > 0.5 else 0.1, Cm.pole, {"collide": false, "cast": false})
	B.box(hx, 7.9, hz, 0.9 if absf(ax) > 0.5 else 0.4, 0.18, 0.9 if absf(az) > 0.5 else 0.4, Cm.pole, {"collide": false, "cast": false})
	B.collider(p.x - 0.15, p.x + 0.15, p.z - 0.15, p.z + 0.15, 8, false)
	var broken: bool = rng.next() < 0.06
	var dying: bool = not broken and rng.next() < 0.05
	B.geo(Geo.plane(0.8 if absf(ax) > 0.5 else 0.32, 0.8 if absf(az) > 0.5 else 0.32), Cm.lensOff if broken else (Cm.lensLed if led else Cm.lens), hx, 7.8, hz, {"rx": PI / 2, "cast": false})
	if broken: return
	B.geo(Geo.plane(13, 13), Cm.poolLed if led else Cm.pool, hx, 0.03, hz, {"rx": -PI / 2, "cast": false})
	ctx.city.glows.append({"x": hx, "y": 7.6, "z": hz, "led": led})
	ctx.W.lightSources.append({"f": C.GROUND, "x": hx, "y": C.GROUND * C.H + 7.5, "z": hz, "color": Mat.col(0xdfe8ff if led else 0xffb060), "intensity": 18 if led else 22, "distance": 26, "on": true, "flicker": "dying" if dying else false})
	ctx.W.litZones.append({"f": C.GROUND, "x": hx, "z": hz, "r": 5.5})
	ctx.lamps.append({"x": p.x, "z": p.z})

static func tree(ctx: Dictionary, x: float, z: float) -> void:
	var B: FloorBuilder = ctx.B; var F: Frame = ctx.F; var M: Dictionary = ctx.M; var rng = ctx.rng
	B.geo(Geo.plane(1.6, 1.6), ctx.C.grate, x, 0.012, z, {"rx": -PI / 2, "cast": false})
	F.add(Geo.set_cast(_mesh(Geo.cylinder(0.14, 0.2, 4, 6), M.trunk, x, 2, z)))
	for i in 3:
		var g := Geo.icosahedron(rr(rng, 1.3, 1.9), 1)
		var cx := x + rr(rng, -0.9, 0.9); var cy := rr(rng, 4.3, 5.6); var cz := z + rr(rng, -0.9, 0.9)
		F.add(Geo.set_cast(_mesh(g, M.plant, cx, cy, cz)))
	B.collider(x - 0.25, x + 0.25, z - 0.25, z + 0.25, 4, false)

static func hydrant(B: FloorBuilder, Cm: Dictionary, x: float, z: float) -> void:
	B.geo(Geo.cylinder(0.15, 0.18, 0.7, 8), Cm.hydrant, x, 0.35, z, {"cast": false})
	B.geo(Geo.sphere(0.16, 8, 6), Cm.hydrant, x, 0.72, z, {"cast": false})
	B.collider(x - 0.22, x + 0.22, z - 0.22, z + 0.22, 0.85, "low")

static func mailbox(B: FloorBuilder, Cm: Dictionary, x: float, z: float) -> void:
	B.box(x, 0.6, z, 0.55, 1.2, 0.55, Cm.mailbox, {"opaque": "low", "cast": false})
	B.box(x, 1.25, z, 0.6, 0.12, 0.6, Cm.mailbox, {"collide": false, "cast": false})

static func signalPost(ctx: Dictionary, q: int, r: float, u: float) -> void:
	var B: FloorBuilder = ctx.B; var Cm: Dictionary = ctx.C
	var p := sp(q, r, u)
	B.geo(Geo.cylinder(0.08, 0.1, 3.4, 8), Cm.pole, p.x, 1.7, p.z, {"cast": false})
	B.box(p.x, 3.9, p.z, 0.36, 1.05, 0.36, Cm.sigBox, {"collide": false, "cast": false})
	for f in [[0.185, 0.0, PI / 2], [-0.185, 0.0, -PI / 2], [0.0, 0.185, 0.0], [0.0, -0.185, PI]]:
		for l in [[4.25, Cm.sigRed], [3.9, Cm.amber], [3.55, Cm.sigGreen]]:
			B.geo(Geo.circle(0.11, 12), l[1], p.x + f[0], l[0], p.z + f[1], {"ry": f[2], "cast": false})
	B.collider(p.x - 0.15, p.x + 0.15, p.z - 0.15, p.z + 0.15, 4.4, false)
	ctx.city.glows.append({"x": p.x, "y": 3.9, "z": p.z, "amber": true})

# ------------------------------------------------------------------------------------------------
static func glowPoints(B: FloorBuilder, city: Dictionary) -> void:
	var groups := [
		["warm", func(g): return not g.get("led", false) and not g.get("amber", false) and not g.get("aviation", false), 0xffc080, 2.6, 0.75],
		["led", func(g): return g.get("led", false), 0xd8e4ff, 2.4, 0.7],
		["amber", func(g): return g.get("amber", false), 0xffa020, 1.4, 0.9],
		["aviation", func(g): return g.get("aviation", false), 0xff2020, 6.0, 1.0],
	]
	for gr in groups:
		var list: Array = city.glows.filter(gr[1])
		if list.is_empty(): continue
		var pos := PackedVector3Array()
		for g in list: pos.append(Vector3(g.x, g.y, g.z))
		var mat := WP.pointsMat({"size": gr[3], "color": gr[2], "map": Tex.glowTexture(), "transparent": true, "opacity": gr[4], "depthWrite": false, "blending": "additive", "sizeAttenuation": true})
		var pts := WP._points(pos, PackedColorArray(), mat)
		B.add(pts)
		if gr[0] == "amber": city.blink.append({"mat": mat, "on": gr[4], "off": 0.05, "period": 1.2, "duty": 0.5, "opacity": true})
		if gr[0] == "aviation": city.blink.append({"mat": mat, "on": 1, "off": 0, "period": 2.4, "duty": 0.25, "opacity": true})

## The outside of the mall: stone cladding over solid walls, dark spandrel bands across the glass
## curtain walls at every slab, the main entrance canopy, and the name over each court.
static func mallFacade(B: FloorBuilder, F: Frame, Cm: Dictionary, edges: Array, city: Dictionary) -> void:
	var TOPY: float = (C.ROOF - C.GROUND) * C.H + 1.1   # parapet top above street level
	var EXT: float = C.EXT; var CEIL: float = C.CEIL
	for s in edges:
		var len: float = s.b - s.a; var mid: float = (s.a + s.b) / 2.0
		var pos := func(along: float, off: float) -> Array:
			return [along, s.at + off * s.inside] if s.axis == "x" else [s.at + off * s.inside, along]
		var slab := func(a: float, b: float, y0: float, y1: float, mat: Material) -> void:
			if b - a < 0.05 or y1 - y0 < 0.02: return
			var l := b - a; var xz: Array = pos.call((a + b) / 2, -0.45)
			B.box(xz[0], (y0 + y1) / 2, xz[1], l if s.axis == "x" else 0.3, y1 - y0, 0.3 if s.axis == "x" else l, mat, {"collide": false, "cast": false})
		var a: float = s.a - 0.6; var b: float = s.b + 0.6
		if not World.isCurtain(s):
			slab.call(a, b, -0.1, TOPY, Cm.mallSkin)
			# a dark band at every slab and a pilaster every 12 m, so the long blank walls read as a building
			var band := func(u0: float, u1: float, y0: float, y1: float) -> void:
				var xz: Array = pos.call((u0 + u1) / 2, -0.66)
				B.box(xz[0], (y0 + y1) / 2, xz[1], u1 - u0 if s.axis == "x" else 0.12, y1 - y0, 0.12 if s.axis == "x" else u1 - u0, Cm.spandrel, {"collide": false, "cast": false})
			for f in range(C.GROUND + 1, C.ROOF + 1): band.call(a, b, (f - C.GROUND) * C.H - 0.35, (f - C.GROUND) * C.H + 0.25)
			band.call(a, b, TOPY - 0.5, TOPY)
			if len > 14:
				var u: float = ceilf((s.a + 3) / 12.0) * 12
				while u < s.b - 3:
					var xz: Array = pos.call(u, -0.75)
					B.box(xz[0], TOPY / 2, xz[1], 0.8 if s.axis == "x" else 0.3, TOPY, 0.3 if s.axis == "x" else 0.8, Cm.mallSkin, {"collide": false, "cast": false})
					u += 12
			continue
		var main: bool = s.axis == "z" and s.at == -EXT   # West Court: the main entrance
		for f in range(C.GROUND, C.TOP + 1):
			var lf: float = (f - C.GROUND) * C.H
			slab.call(a, b, lf + CEIL - 0.4, TOPY if f == C.TOP else lf + C.H + 0.5, Cm.spandrel)
		if main:
			slab.call(a, -8.0, -0.1, CEIL - 0.4, Cm.mallSkin); slab.call(8.0, b, -0.1, CEIL - 0.4, Cm.mallSkin)
			var xz: Array = pos.call(0.0, -0.62)
			B.box(xz[0], 2.6, xz[1], 0.06, 5.2, 16, M_SHUTTER(), {"collide": false, "cast": false})
		else:
			# street-level plinth under the glass, broken by the exit doors
			var u0 := a
			for e in World.exitsOn(s):
				var u: float = e.x if s.axis == "x" else e.z
				slab.call(u0, u - e.w / 2 - 0.1, -0.1, 0.5, Cm.spandrel); u0 = u + e.w / 2 + 0.1
			slab.call(u0, b, -0.1, 0.5, Cm.spandrel)
		# vertical mullions on the outside
		var gaps: Array = World.exitsOn(s)
		var u: float = s.a + 2
		while u < s.b - 1:
			var inGap: bool = main and absf(u) < 8.5
			for e in gaps:
				if absf(u - (e.x if s.axis == "x" else e.z)) < e.w / 2 + 0.3: inGap = true
			var xz: Array = pos.call(u, -0.4)
			B.box(xz[0], (CEIL + TOPY) / 2 if inGap else TOPY / 2, xz[1], 0.14, TOPY - CEIL if inGap else TOPY + 0.1, 0.14, Cm.spandrel, {"collide": false, "cast": false})
			u += 4
		# the mall's name on the parapet over each court
		if absf(s.at) == EXT and len >= 50:
			var xz: Array = pos.call(mid, -1.0)
			var ry: float = (PI if s.inside > 0 else 0.0) if s.axis == "x" else (-PI / 2 if s.inside > 0 else PI / 2)
			WP.plainSign(F, xz[0], TOPY + 3.4, xz[1], ry, "HALVORSEN GALLERIA", "#ffe2b0", 36, 5.1)
			var bxz: Array = pos.call(mid, -0.85)
			B.box(bxz[0], TOPY + 3.4, bxz[1], 37 if s.axis == "x" else 0.25, 5.6, 0.25 if s.axis == "x" else 37, Cm.spandrel, {"collide": false, "cast": false})
			for d in [-14, 0, 14]:
				var pxz: Array = pos.call(mid + d, -0.6)
				B.box(pxz[0], TOPY + 0.6, pxz[1], 0.3, 1.4, 0.3, Cm.spandrel, {"collide": false, "cast": false})
	# main entrance canopy (West Court)
	var cx := -EXT - 3.6
	B.box(cx, 5.9, 0, 6.6, 0.45, 26, Cm.spandrel, {"collide": false, "cast": false})
	for z in [-12, 12]: B.box(cx - 2.8, 2.85, z, 0.4, 5.7, 0.4, Cm.spandrel, {"cast": false})
	WP.plainSign(F, cx - 3.31, 5.9, 0, -PI / 2, "MAIN ENTRANCE", "#cfe6ff", 9, 0.45 * 1.0)

static func M_SHUTTER() -> StandardMaterial3D:
	if _shutter == null: _shutter = Mat.std({"map": Tex.shutterTexture(), "metalness": 0.55, "roughness": 0.45})
	return _shutter

## Police roadblock across cross street c of side q, where it leaves the district: concrete
## barriers, a fence, flashing lamps and an empty patrol car with its light bar going.
static func roadblock(B: FloorBuilder, F: Frame, Cm: Dictionary, M: Dictionary, q: int, c: float, city: Dictionary, rng) -> void:
	var r: float = C.CITY.block
	var u: float = c - C.CROSS_HW + 1.5
	while u <= c + C.CROSS_HW - 1.4:
		var p := sp(q, r, u); var along := q % 2 == 0   # barrier length runs along u
		var w := 0.6 if along else 3.0; var d := 3.0 if along else 0.6
		B.box(p.x, 0.25, p.z, w + 0.2, 0.5, d, Cm.jersey, {"collide": false, "cast": false})
		B.box(p.x, 0.65, p.z, w * 0.5, 0.4, d, Cm.jersey, {"collide": false, "cast": false})
		B.box(p.x, 0.58, p.z, w + 0.21 if along else d - 0.1, 0.12, d - 0.1 if along else w + 0.21, Cm.stripe, {"collide": false, "cast": false})
		city.glows.append({"x": p.x, "y": 1.05, "z": p.z, "amber": true})
		B.box(p.x, 0.95, p.z, 0.16, 0.16, 0.16, Cm.amber, {"collide": false, "cast": false})
		u += 3.05
	# chain-link fence behind
	var f0 := sideRect(q, r + 1.4, r + 1.45, c - C.CROSS_HW, c + C.CROSS_HW)
	B.box((f0.minX + f0.maxX) / 2, 1.3, (f0.minZ + f0.maxZ) / 2, f0.maxX - f0.minX, 2.6, f0.maxZ - f0.minZ, Cm.fence, {"collide": false, "cast": false})
	u = c - C.CROSS_HW
	while u <= c + C.CROSS_HW + 0.01:
		var p := sp(q, r + 1.42, u); B.box(p.x, 1.35, p.z, 0.08, 2.7, 0.08, Cm.pole, {"collide": false, "cast": false})
		u += 3.67
	var sg := sp(q, r - 0.4, c)
	WP.plainSign(F, sg.x, 1.9, sg.z, OUT_RY[q] + PI, "POLICE LINE · ROAD CLOSED", "#ffd040", 5.2, 0.75)
	# never crossable: a barrier from the kerbs up
	var rb := sideRect(q, r - 0.5, r + 1.6, c - C.CROSS_HW - 1, c + C.CROSS_HW + 1)
	WB.bar(B.collider(rb.minX, rb.maxX, rb.minZ, rb.maxZ, 4, false))
	# the patrol car beyond the fence
	var pc := sp(q, r + 7, c + rr(rng, -3, 3))
	var Fp := Frame.new(B, pc.x, pc.z, 1 if q % 2 == 0 else 0)
	Fp.box(0, 0.62, 0, 1.85, 0.7, 4.6, Cm.policeWhite, {"collide": false, "cast": false})
	Fp.box(0, 0.98, 1.7, 1.86, 0.03, 1.2, Cm.police, {"collide": false, "cast": false})
	Fp.box(0, 1.2, -0.2, 1.65, 0.55, 2.4, M.carGlass, {"collide": false, "cast": false})
	Fp.box(-0.35, 1.53, -0.2, 0.62, 0.12, 0.3, Cm.barRed, {"collide": false, "cast": false})
	Fp.box(0.35, 1.53, -0.2, 0.62, 0.12, 0.3, Cm.barBlue, {"collide": false, "cast": false})
	var lp := Fp.pt(0, -0.2)
	if not city.has("police"): city.police = []
	city.police.append({"x": lp.x, "z": lp.z})

## The mall's surface car parks between the wings: bays in double rows, a few cars left overnight,
## light masts (off: they run on the mall's power), trees along the boulevard.
static func carParks(W: Dictionary, B: FloorBuilder, F: Frame, Cm: Dictionary, M: Dictionary, rng, city: Dictionary) -> void:
	var EXT: float = C.EXT
	var ok := func(x: float, z: float) -> bool: return C.outdoors(x, z) and maxf(absf(x), absf(z)) < EXT - 7
	var clear := func(x: float, z: float, hw: float, hd: float) -> bool:
		return ok.call(x - hw, z - hd) and ok.call(x + hw, z - hd) and ok.call(x - hw, z + hd) and ok.call(x + hw, z + hd) and ok.call(x, z) \
			and ok.call(x - hw - 2, z) and ok.call(x + hw + 2, z) and ok.call(x, z - hd - 2) and ok.call(x, z + hd + 2)
	for q in 4:
		# this side's wedge only (so the four lattices never overlap)
		var base := EXT - 12
		while base > 60:
			for rowR in [base, base - 5.2]:
				var u := -EXT + 4
				while u <= EXT - 4:
					if rowR >= absf(u):
						var p := sp(q, rowR, u); var alongX := q % 2 == 1
						var hw := 1.35 if alongX else 2.5; var hd := 2.5 if alongX else 1.35
						if clear.call(p.x, p.z, hw, hd):
							# the bay's side line
							var l := sp(q, rowR, u - 1.35)
							B.geo(Geo.plane(0.1 if alongX else 5.0, 5.0 if alongX else 0.1), Cm.line, l.x, 0.008, l.z, {"rx": -PI / 2, "cast": false})
							if rng.next() < 0.12: WP.car(B, p.x, p.z, 0 if alongX else 1, M, rng)
					u += 2.7
			# light masts down the middle of each double row
			var um := -EXT + 20
			while um <= EXT - 20:
				var rM := base - 2.6
				if rM >= absf(um):
					var p := sp(q, rM, um)
					if clear.call(p.x, p.z, 1.5, 1.5):
						B.geo(Geo.cylinder(0.12, 0.18, 10, 8), Cm.pole, p.x, 5, p.z, {"cast": false})
						B.box(p.x, 10.1, p.z, 2.4, 0.25, 0.5, Cm.pole, {"collide": false, "cast": false})
						B.box(p.x, 9.97, p.z, 2.2, 0.02, 0.4, M.fixtures[C.GROUND], {"collide": false, "cast": false})
						B.box(p.x, 0.3, p.z, 0.7, 0.6, 0.7, M.concrete, {"collide": false, "cast": false})
						B.collider(p.x - 0.35, p.x + 0.35, p.z - 0.35, p.z + 0.35, 10, false)
						W.lightSources.append({"f": C.GROUND, "x": p.x, "y": C.GROUND * C.H + 9.8, "z": p.z, "color": Mat.col(0xf4f0e8), "intensity": 30, "distance": 30, "on": false, "power": true})
				um += 32
			base -= 18
		# trees between the car parks and the boulevard sidewalk
		var ut := -EXT + 9
		while ut <= EXT - 9:
			var p := sp(q, EXT - 3, ut)
			if EXT - 3 >= absf(ut) and ok.call(p.x, p.z) and C.outdoors(p.x + 3, p.z + 3) and C.outdoors(p.x - 3, p.z - 3):
				F.add(Geo.set_cast(_mesh(Geo.cylinder(0.14, 0.2, 4, 6), M.trunk, p.x, 2, p.z)))
				for i in 3:
					var g := Geo.icosahedron(1.4 + rng.next() * 0.5, 1)
					var cx: float = p.x + (rng.next() - 0.5) * 1.6; var cy: float = 4.4 + rng.next(); var cz: float = p.z + (rng.next() - 0.5) * 1.6
					F.add(Geo.set_cast(_mesh(g, M.plant, cx, cy, cz)))
				B.geo(Geo.cylinder(1.3, 1.3, 0.3, 12), M.planter, p.x, 0.15, p.z, {"cast": false})
				B.collider(p.x - 0.3, p.x + 0.3, p.z - 0.3, p.z + 0.3, 4, false)
			ut += 16
	# the enclosed light courts between the gallery rings: gardens seen through the glass
	var x := -EXT + 3
	while x < EXT:
		var z := -EXT + 3
		while z < EXT:
			if C.inCourtyard(x, z) and C.inCourtyard(x + 4, z + 4) and C.inCourtyard(x - 4, z - 4) and not rng.next() < 0.55:
				F.add(Geo.set_cast(_mesh(Geo.cylinder(0.14, 0.2, 4, 6), M.trunk, x, 2, z)))
				F.add(Geo.set_cast(_mesh(Geo.icosahedron(1.6 + rng.next() * 0.6, 1), M.plant, x, 4.8, z)))
			z += 9
		x += 9

## The park between the mall and the city: lawns and groves, two promenades round the mall joined
## by paths that line up with the cross streets (and the courts' exits), lamps along the paths,
## ponds, a bandstand, a monument on each side, and a fountain on the main entrance's axis.
static func park(W: Dictionary, B: FloorBuilder, F: Frame, Cm: Dictionary, M: Dictionary, rng, city: Dictionary) -> void:
	var r0: float = C.EXT; var r1: float = C.CITY.side0
	var A0 := r0 + 2; var A1 := r0 + 8; var B0 := r1 - 12; var B1 := r1 - 6   # the two promenades
	var PATH_HW := 2.5
	var mid := (A1 + B0) / 2; var MID_HW := 2.0   # a third, narrower ring path through the middle of the park
	var POND := [mid - 11, mid + 11, -95.0, -57.0]   # r0, r1, u0, u1
	# lawns
	for r in [R(r0, r1, -r1, r1), R(-r1, -r0, -r1, r1), R(-r0, r0, r0, r1), R(-r0, r0, -r1, -r0)]:
		B.floorPlane(r, Cm.grass, 0, 6); city.mapPark.append(r)
	var pathPlane := func(r: Dictionary, y: float) -> void:
		B.floorPlane(r, Cm.walk, y, 6); city.mapWalks.append(r)
	var feats: Array = []   # things the trees keep clear of: {q, r, u, rad}
	for q in 4:
		var wide := q % 2 == 0
		pathPlane.call(sideRect(q, A0, A1, -A1 if wide else -A0, A1 if wide else A0), 0.012)
		pathPlane.call(sideRect(q, B0, B1, -B1 if wide else -B0, B1 if wide else B0), 0.012)
		for c in C.CROSS: pathPlane.call(sideRect(q, A1, B0, c - PATH_HW, c + PATH_HW), 0.015)
		# the middle ring stops at the pond, which gets a paved lakeside walk instead
		var me := mid + MID_HW if wide else mid - MID_HW
		pathPlane.call(sideRect(q, mid - MID_HW, mid + MID_HW, -me, POND[2] - 2), 0.013)
		pathPlane.call(sideRect(q, mid - MID_HW, mid + MID_HW, POND[3] + 2, me), 0.013)
		pathPlane.call(sideRect(q, POND[0] - 3, POND[1] + 3, POND[2] - 3, POND[3] + 3), 0.011)
	var onPath := func(q: int, r: float, u: float, pad: float) -> bool:
		return (r > A0 - pad and r < A1 + pad) or (r > B0 - pad and r < B1 + pad) or (r > mid - MID_HW - pad and r < mid + MID_HW + pad) or nearCross(u, PATH_HW + pad)
	# park lamps: short posts with a glowing globe
	var lampQ := func(q: int, r: float, u: float) -> void:
		var p := sp(q, r, u); var x: float = p.x; var z: float = p.z
		B.geo(Geo.cylinder(0.06, 0.09, 3.6, 8), Cm.pole, x, 1.8, z, {"cast": false})
		B.collider(x - 0.12, x + 0.12, z - 0.12, z + 0.12, 3.6, false)
		if rng.next() < 0.04:
			B.geo(Geo.sphere(0.28, 10, 8), Cm.lensOff, x, 3.85, z, {"cast": false}); return
		B.geo(Geo.sphere(0.28, 10, 8), Cm.globe, x, 3.85, z, {"cast": false})
		B.geo(Geo.plane(17, 17), Cm.parkPool, x, 0.03, z, {"rx": -PI / 2, "cast": false})
		city.glows.append({"x": x, "y": 3.85, "z": z})
		W.lightSources.append({"f": C.GROUND, "x": x, "y": C.GROUND * C.H + 3.7, "z": z, "color": Mat.col(0xffc890), "intensity": 13, "distance": 20, "on": true, "flicker": "dying" if rng.next() < 0.04 else false})
		W.litZones.append({"f": C.GROUND, "x": x, "z": z, "r": 4.5})
	var nearFeat := func(q: int, r: float, u: float, extra: float) -> bool:
		for f in feats:
			if f.q == q and U.hypot(r - f.r, u - f.u) < f.rad + extra: return true
		return false
	for q in 4:
		# promenades: a lamp every 14 m, alternating between the two edges
		for pr in [[A0 - 0.5, A1 + 0.5, A1], [B0 - 0.5, B1 + 0.5, B1]]:
			var k := 0
			var u: float = -pr[2] + 7
			while u <= pr[2] - 7:
				if not nearCross(u, 5):
					lampQ.call(q, pr[0] if k % 2 else pr[1], u); k += 1
				u += 14
		# the radial paths: every 12 m, alternating sides
		for c in C.CROSS:
			var k := 0
			var r := A1 + 8
			while r < B0 - 4:
				if absf(r - mid) >= 6:
					lampQ.call(q, r, c + (-1 if k % 2 else 1) * (PATH_HW + 0.5)); k += 1
				r += 12
		# the middle ring: every 16 m, alternating sides, clear of the crossings and the features
		if true:
			var me := mid + MID_HW if q % 2 == 0 else mid - MID_HW
			var k := 0
			var u := -me + 6
			while u <= me - 6:
				if not (nearCross(u, 5) or (u > POND[2] - 4 and u < POND[3] + 4) or absf(u - 76) < 10 or absf(u) < 17):
					lampQ.call(q, mid + (-1 if k % 2 else 1) * (MID_HW + 0.5), u); k += 1
				u += 16
		# lamps out on the lawns, halfway between the ring paths, so the groves aren't pitch black
		for rl in [(A1 + mid) / 2, (mid + B0) / 2]:
			var k := 0
			var u: float = -rl + 10
			while u <= rl - 10:
				var ru: float = rl + (-4 if k % 2 else 4); k += 1
				if not (onPath.call(q, ru, u, 2) or nearFeat.call(q, ru, u, 2)):
					lampQ.call(q, ru, u); feats.append({"q": q, "r": ru, "u": u, "rad": 2.5})
				u += 20
		# round the pond, the bandstand and the monument
		for ru in [[POND[0] - 1.8, POND[2] - 1.8], [POND[0] - 1.8, POND[3] + 1.8], [POND[1] + 1.8, POND[2] - 1.8], [POND[1] + 1.8, POND[3] + 1.8], [POND[0] - 1.8, (POND[2] + POND[3]) / 2], [POND[1] + 1.8, (POND[2] + POND[3]) / 2]]:
			lampQ.call(q, ru[0], ru[1])
		for a in [PI / 2 + 0.5, -PI / 2 - 0.5, PI / 2 - 0.5, -PI / 2 + 0.5]: lampQ.call(q, mid + cos(a) * 7.5, 76 + sin(a) * 7.5)
		for i in 4:
			var a := (i / 4.0) * TAU + PI / 4; lampQ.call(q, mid + cos(a) * 13.5, sin(a) * 13.5)
		# benches along the promenades, facing the path
		for be in [[A1 + 1.2, A1], [B0 - 1.2, B1]]:
			var u: float = -be[1] + 30
			while u <= be[1] - 30:
				if not nearCross(u, 8):
					var p := sp(q, be[0], u); WP.bench(F, p.x, p.z, M, q % 2 == 1, true)
				u += 41
		# a hedge between the park and the boulevard, with gaps at the paths
		var uh: float = -C.CITY.side0 + 6
		while uh < C.CITY.side0 - 6:
			if not (nearCross(uh + 6, 8) or absf(uh) > (r1 if q % 2 == 0 else r1 - 4)):
				var h := sideRect(q, r1 - 3.6, r1 - 2.2, uh + 0.5, uh + 11.5)
				B.box((h.minX + h.maxX) / 2, 0.55, (h.minZ + h.maxZ) / 2, h.maxX - h.minX, 1.1, h.maxZ - h.minZ, Cm.hedge, {"opaque": "low", "cast": false})
			uh += 12
		# a pond
		if true:
			var pr := sideRect(q, POND[0], POND[1], POND[2], POND[3])
			var w: float = pr.maxX - pr.minX; var d: float = pr.maxZ - pr.minZ; var cx: float = (pr.minX + pr.maxX) / 2; var cz: float = (pr.minZ + pr.maxZ) / 2
			B.geo(Geo.plane(w - 1, d - 1), M.water, cx, 0.05, cz, {"rx": -PI / 2, "cast": false})
			for e in [[cx, pr.minZ, w, 0.8], [cx, pr.maxZ, w, 0.8], [pr.minX, cz, 0.8, d], [pr.maxX, cz, 0.8, d]]: B.box(e[0], 0.22, e[1], e[2], 0.44, e[3], Cm.stone, {"collide": false, "cast": false})
			WB.bar(B.collider(pr.minX - 0.4, pr.maxX + 0.4, pr.minZ - 0.4, pr.maxZ + 0.4, 0.45, false))
			feats.append({"q": q, "r": mid, "u": -76.0, "rad": 26.0})
		# a bandstand
		if true:
			var p := sp(q, mid, 76)
			var deck := B.collider(p.x - 4.6, p.x + 4.6, p.z - 4.6, p.z + 4.6, 0.36, false); deck.walk = true
			B.geo(Geo.cylinder(5.2, 5.4, 0.36, 8), Cm.stone, p.x, 0.18, p.z, {"cast": false})
			for i in 8:
				var a := (i / 8.0) * TAU + PI / 8; var x: float = p.x + cos(a) * 4.6; var z: float = p.z + sin(a) * 4.6
				if i == 0 or i == 4: continue   # ways in
				B.geo(Geo.cylinder(0.12, 0.12, 3.3, 8), M.frame, x, 2.0, z, {"cast": false})
				B.collider(x - 0.15, x + 0.15, z - 0.15, z + 0.15, 3.5, false)
			B.geo(Geo.cone(6.4, 2.2, 8), Cm.bronze, p.x, 4.75, p.z, {"cast": false})
			feats.append({"q": q, "r": mid, "u": 76.0, "rad": 12.0})
		# the monument (or, on the main entrance's side, a fountain) where the middle path crosses
		if true:
			var p := sp(q, mid, 0)
			B.geo(Geo.circle(15, 40), Cm.walk, p.x, 0.018, p.z, {"rx": -PI / 2, "cast": false})
			if q == 2:
				B.geo(Geo.cylinder(8.5, 8.8, 0.55, 40), Cm.stone, p.x, 0.27, p.z, {"cast": false})
				B.geo(Geo.circle(8.0, 40), M.water, p.x, 0.5, p.z, {"rx": -PI / 2, "cast": false})
				B.geo(Geo.cylinder(1.0, 1.4, 2.2, 16), Cm.stone, p.x, 1.1, p.z, {"cast": false})
				B.geo(Geo.cylinder(2.4, 0.6, 0.4, 24), Cm.stone, p.x, 2.3, p.z, {"cast": false})
				WB.bar(B.collider(p.x - 6.5, p.x + 6.5, p.z - 6.5, p.z + 6.5, 0.6, false))
			else:
				B.box(p.x, 0.6, p.z, 3.4, 1.2, 3.4, Cm.stone, {"cast": false})
				var ob := _mesh(Geo.cylinder(0.45, 1.1, 13, 4), Cm.stone, p.x, 7.7, p.z); ob.rotation.y = PI / 4; F.add(ob)
				B.collider(p.x - 1.7, p.x + 1.7, p.z - 1.7, p.z + 1.7, 14, true)
			for i in 4:
				var a := (i / 4.0) * TAU + PI / 4
				WP.bench(F, p.x + cos(a) * 11, p.z + sin(a) * 11, M, absf(cos(a + PI / 4)) < 0.5, true)
			feats.append({"q": q, "r": mid, "u": 0.0, "rad": 17.0})
	# groves and meadows: tree density follows a slow wave over the park
	var leaf := [M.plant, Cm.leaf2]
	var blob := Geo.icosahedron(1, 0)
	for q in 4:
		var r := A1 + 4
		while r < B0 - 3:
			var u := -r1 + 4
			while u < r1 - 4:
				if absf(u) <= r:   # this side's wedge only
					_grove(B, F, Cm, M, rng, q, r, u, onPath, nearFeat, leaf, blob)
				u += 7
			r += 7

static func _grove(B: FloorBuilder, F: Frame, Cm: Dictionary, M: Dictionary, rng, q: int, r: float, u: float, onPath: Callable, nearFeat: Callable, leaf: Array, blob: Geo) -> void:
	var ru: float = r + (rng.next() - 0.5) * 5; var uu: float = u + (rng.next() - 0.5) * 5
	if onPath.call(q, ru, uu, 3.2) or nearFeat.call(q, ru, uu, 0.0): return
	var p := sp(q, ru, uu)
	var dens: float = 0.5 + 0.5 * sin(p.x * 0.029 + 1.3) * cos(p.z * 0.023 - 0.7)
	if rng.next() > pow(dens, 1.6) * 0.95: return
	var s: float = 0.8 + rng.next() * 0.6
	if rng.next() < 0.28:   # conifer
		F.add(Geo.set_cast(_mesh(Geo.cone(1.9 * s, 7 * s, 7), Cm.pine, p.x, 1.2 + 3.5 * s, p.z)))
		B.geo(Geo.cylinder(0.15, 0.2, 1.4, 6), M.trunk, p.x, 0.7, p.z, {"cast": false})
	else:
		F.add(Geo.set_cast(_mesh(Geo.cylinder(0.13 * s, 0.22 * s, 4 * s, 6), M.trunk, p.x, 2 * s, p.z)))
		var lm: Material = leaf[0 if rng.next() < 0.5 else 1]
		for i in 3:
			var c := Geo.mesh_node(blob, lm)
			var k: float = (1.5 + rng.next() * 0.8) * s
			c.scale = Vector3(k, k * 0.85, k)
			var cx: float = p.x + (rng.next() - 0.5) * 1.8 * s; var cy: float = (4.2 + rng.next() * 1.4) * s; var cz: float = p.z + (rng.next() - 0.5) * 1.8 * s
			c.position = Vector3(cx, cy, cz)
			c.rotation.y = rng.next() * 3
			F.add(Geo.set_cast(c))
	var tc := B.collider(p.x - 0.25, p.x + 0.25, p.z - 0.25, p.z + 0.25, 4, false); tc.tree = true
