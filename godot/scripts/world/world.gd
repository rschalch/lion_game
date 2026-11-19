class_name World
extends RefCounted
## Port of src/world.js lines 1-1143 (buildWorld and the floor/street/anchor builders).
## The rest of world.js lives in WP (world_parts.gd).

# current street: corridor half-width and shop depth (wings 11/15, galleries 6/12)
static var SC: float = C.COR
static var SD: float = C.DEPTH
const DOOR_H := 4.3
static var litCache := {}
static var neonCache := {}
static var _sharedMats := {}

## One material per look. Props whose material is never changed afterwards (no flicker, no lamp
## switching) go through here, so identical ones land in the same floor batch instead of each
## being its own draw call (P3: ~740 single-use materials per floor).
static func shared(m: StandardMaterial3D) -> StandardMaterial3D:
	var key := [m.shading_mode, m.albedo_color, m.albedo_texture, m.emission_enabled, m.emission, m.emission_energy_multiplier,
		m.emission_texture, m.emission_operator, m.transparency, m.blend_mode, m.disable_fog, m.cull_mode, m.roughness, m.metallic, m.metallic_specular]
	if not _sharedMats.has(key): _sharedMats[key] = m
	return _sharedMats[key]

## A glowing (non-tone-mapped) material: shared when it will never flicker, else its own.
static func glowMat(color, flickers: bool) -> StandardMaterial3D:
	var m := Mat.basic({"color": color, "toneMapped": false})
	return m if flickers else shared(m)

## A neon sign that won't flicker moves onto a shared atlas page (Tex.neonCell): a plane with the
## cell's uvs and the page's material, so it merges into the floor batch with the other signs.
## A flickering one keeps its own texture and material (main dims it on its own).
## A sign made with {lazy = true} has no texture yet: only a flickering one gets its own (P10:
## drawing it first left ~400 unused textures in the cache).
static func neonFlick(ns: Dictionary, flickers: bool) -> void:
	if flickers:
		if ns.mesh == null: _neonOwn(ns)
		return
	var sg: Array = ns.sign
	var cell := Tex.neonCell(sg[0], sg[1], sg[2], sg[3])
	var uv: Dictionary = cell.uv
	var g := Geo.plane(ns.w, ns.h).duplicate_geo()   # plane() is cached: never edit it in place
	for i in g.uvs.size():
		var a := g.uvs[i]
		g.uvs[i] = Vector2(uv.u1 if a.x != 0 else uv.u0, uv.v1 if a.y != 0 else uv.v0)
	if ns.mesh != null: (ns.mesh as MeshInstance3D).free()
	ns.mat = cell.mat
	ns.mesh = Geo.mesh_node(g, ns.mat)

static func litMat(color) -> StandardMaterial3D:
	var key = color
	if not litCache.has(key): litCache[key] = Mat.basic({"color": Mat.col(color)})
	return litCache[key]

## neon tube colour: bright, not tone-mapped, so bloom picks it up
static func neonMat(color) -> StandardMaterial3D:
	var key = color
	if not neonCache.has(key):
		var c := Mat.col(color)
		neonCache[key] = Mat.basic({"color": Color(c.r * 1.6, c.g * 1.6, c.b * 1.6), "toneMapped": false})
	return neonCache[key]

const NEON_ICON_BY_FLOOR := [["cup", "cone", "glass", "fork"], ["heart", "diamond", "star"], ["bolt", "note", "eye"], ["star", "heart"], ["diamond", "eye", "heart"], ["bolt", "star"], ["fork", "cup", "glass", "cone", "note"]]
const _ICON_RULES_SRC := [
	["cup", "CAF|COFFEE|TEA|BREW|BEAN|ROAST|MATCHA|PRESSA"], ["cone", "ICE|GELATO|SWEET|CANDY|CHOCO|DONUT|CREPE|WAFFLE|PANCAKE|CHURRO|FROZEN|MILKSHAKE|SMOOTHIE|JUICE|BUBBLE"],
	["glass", "BAR$|BAR |WINE|COCKTAIL|PUB|CELLAR|TAPAS"], ["fork", "GRILL|BURGER|PIZZA|NOODLE|SUSHI|TACO|WOK|KEBAB|RAMEN|PHO|CURRY|STEAK|BBQ|DELI|KITCHEN|DUMPLING|FALAFEL|GYRO|CHICKEN|POKE|HOT DOG|SALAD|SOUP|BAKERY|CRUST|BAGEL"],
	["diamond", "JEWEL|GEMMA|DIAMOND|PEARL|LUXE|GOLD|WATCH|ONYX"], ["eye", "OPTIC|EYE|LENS|CAMERA|VISION|IRIS|OBSCURA"],
	["note", "MUSIC|VINYL|SOUND|HI-FI|RADIO|KARAOKE|STUDIO"], ["bolt", "VOLT|BYTE|CHIP|PIXEL|PLUG|BOLT|GADGET|QUANTUM|ROBOT|DRONE|CODE|CABLE|PHONE|GAME|ARCADE|LASER|VR"],
	["heart", "BEAUTY|SPA|AURA|BLOOM|FLOWER|BELLA|NAIL|LASH|SKIN|SCENT|PERFUM|KIDS|BABY|DOLL|LOVE|ROSA"],
]
static var _iconRules: Array = []
static func _rules() -> Array:
	if _iconRules.is_empty():
		for r in _ICON_RULES_SRC:
			var re := RegEx.new(); re.compile(r[1])
			_iconRules.append([r[0], re])
	return _iconRules
static var ICON_RULES: Array:
	get: return _rules()

static func iconFor(text: String, rng):
	for r in _rules():
		if r[1].search(text): return r[0]
	return "star" if rng.next() < 0.35 else null

## o: {w = 6.4, h = 1.6, icon}. icon absent -> iconFor(text); icon = null -> no icon.
static func neonSign(rng, f: int, text: String, color, o: Dictionary = {}) -> Dictionary:
	var w: float = o.get("w", 6.4)
	var h: float = o.get("h", 1.6)
	var fonts: Array = Tex.NEON_FONTS
	var font = fonts[int(floor(rng.next() * fonts.size()))]
	var icon = o.icon if o.has("icon") else iconFor(text, rng)
	var hex := "#" + Mat.col(color).to_html(false)
	var ns := {"mesh": null, "mat": null, "sign": [text, hex, font, icon], "w": w, "h": h}
	if not o.get("lazy", false): _neonOwn(ns)
	return ns

## The sign's own texture, material and mesh.
static func _neonOwn(ns: Dictionary) -> void:
	var sg: Array = ns.sign
	var tex = Tex.neonSignTexture(sg[0], sg[1], {"font": sg[2], "icon": sg[3]})
	ns.mat = Mat.basic({"map": tex, "toneMapped": false, "color": Color(1.35, 1.35, 1.35)})
	ns.mesh = Geo.mesh_node(Geo.plane(ns.w, ns.h), ns.mat)

static var _meatRe: RegEx = null
static var MEAT_RE: RegEx:
	get:
		if _meatRe == null:
			_meatRe = RegEx.new(); _meatRe.compile("BUTCHER|GRILL|FISH|DELI|SUSHI|TAPAS|DUMPLING|ROAST|BURGER|STEAK|KEBAB|TACO|WOK|NOODLE")
		return _meatRe

# ---------------------------------------------------------------------------------------------
# small helpers (not in the JS)
static func _hsl(h: float, s: float, l: float) -> Color:
	# THREE.Color.setHSL (sRGB values)
	h = fposmod(h, 1.0)
	if s == 0.0: return Color(l, l, l)
	var p := l * (1 + s) if l <= 0.5 else l + s - l * s
	var q := 2 * l - p
	return Color(_hue2rgb(q, p, h + 1.0 / 3), _hue2rgb(q, p, h), _hue2rgb(q, p, h - 1.0 / 3))
static func _hue2rgb(p: float, q: float, t: float) -> float:
	if t < 0: t += 1
	if t > 1: t -= 1
	if t < 1.0 / 6: return p + (q - p) * 6 * t
	if t < 1.0 / 2: return q
	if t < 2.0 / 3: return p + (q - p) * 6 * (2.0 / 3 - t)
	return p
## `{ ...p, ...d }` for a point {x, z}
static func _at(p: Dictionary, d: Dictionary) -> Dictionary:
	d.x = p.x; d.z = p.z
	return d
## LAYOUT code at i ('' when out of range, like JS undefined)
static func _code(codes: String, i: int) -> String:
	return codes[i] if i >= 0 and i < codes.length() else ""

# ---------------------------------------------------------------------------------------------
static func makeMaterials() -> Dictionary:
	var std := func(o: Dictionary) -> StandardMaterial3D: return Mat.std(o)
	var each := func(cols: Array, o: Dictionary) -> Array:
		var out := []
		for c in cols:
			var oo := o.duplicate(); oo.color = c
			out.append(Mat.std(oo))
		return out
	var M := {
		"floor": std.call({"map": Tex.floorTexture(), "roughness": 0.32, "metalness": 0.05}),
		"marble": std.call({"map": Tex.marbleTexture(), "roughness": 0.18, "metalness": 0.08}),
		"marbleWarm": std.call({"map": Tex.marbleTexture([214, 196, 170]), "roughness": 0.22, "metalness": 0.06}),
		"storeFloor": each.call([0x4a3b2e, 0x3a3d42, 0x5a5048], {"roughness": 0.85}),
		"wall": std.call({"color": 0x8c8780, "roughness": 0.92}),
		"wallDark": std.call({"color": 0x2e2d2b, "roughness": 0.95}),
		"stone": std.call({"color": 0xb8ad9c, "roughness": 0.7}),
		"concrete": std.call({"map": Tex.plainNoiseTexture("#6a6762", 18), "roughness": 0.95}),
		"pillar": std.call({"color": 0xa29d94, "roughness": 0.6}),
		"ceiling": std.call({"color": 0x232325, "roughness": 1}),
		"shutter": std.call({"map": Tex.shutterTexture(), "metalness": 0.55, "roughness": 0.45}),
		"glass": std.call({"color": 0x9fc0dd, "transparent": true, "opacity": 0.12, "roughness": 0.05, "metalness": 0.6, "depthWrite": false}),
		"doorGlass": std.call({"color": 0xa8c8e8, "transparent": true, "opacity": 0.2, "roughness": 0.04, "metalness": 0.7, "depthWrite": false}),
		"railGlass": std.call({"color": 0xa8c8e0, "transparent": true, "opacity": 0.2, "roughness": 0.05, "metalness": 0.5, "depthWrite": false}),
		"frame": std.call({"color": 0x24262a, "metalness": 0.6, "roughness": 0.4}),
		"brass": std.call({"color": 0xb08d57, "metalness": 0.9, "roughness": 0.3}),
		"shelf": std.call({"color": 0x3b3f46, "roughness": 0.7, "metalness": 0.2}),
		"counter": std.call({"color": 0x5b4636, "roughness": 0.6}),
		"products": each.call([0x8a2f2f, 0x2f5f8a, 0xb3a23a, 0x3a8a55, 0x7a4a8a, 0xcc7a33, 0xdedede, 0x222222], {"roughness": 0.75}),
		"planter": std.call({"color": 0x4a4640, "roughness": 0.8}),
		"plant": std.call({"color": 0x1f3a22, "roughness": 1, "flatShading": true}),
		"palm": std.call({"color": 0x2a4a26, "roughness": 0.9, "flatShading": true, "side": "double"}),
		"trunk": std.call({"color": 0x5a4632, "roughness": 1}),
		"wood": std.call({"color": 0x6b4a2f, "roughness": 0.7}),
		"sofa": each.call([0x5a2a30, 0x2f4a5a, 0x4a4a2a, 0x3a2a4a], {"roughness": 0.95}),
		"play": each.call([0xd8423a, 0x2f8fd8, 0xf2c230, 0x3ab05a, 0xa050d0], {"roughness": 0.6}),
		"kiosk": std.call({"color": 0x3c4a55, "roughness": 0.5, "metalness": 0.3}),
		"metal": std.call({"color": 0x5a5f66, "roughness": 0.45, "metalness": 0.7}),
		"steel": std.call({"color": 0x8d949c, "roughness": 0.3, "metalness": 0.85}),
		"steps": std.call({"map": Tex.stepsTexture(), "roughness": 0.5, "metalness": 0.6}),
		"stage": std.call({"color": 0x4a1012, "roughness": 0.9}),
		"bars": std.call({"color": 0x9a9a9a, "metalness": 0.8, "roughness": 0.35}),
		"hay": std.call({"color": 0x8a7238, "roughness": 1}),
		"roof": std.call({"map": Tex.plainNoiseTexture("#3e3d3a", 26, 6000), "roughness": 1}),
		"hvac": std.call({"color": 0x777b80, "roughness": 0.6, "metalness": 0.4}),
		"water": std.call({"map": Tex.waterTexture(), "repeat": Vector2(2, 2), "color": 0x6a8a9a, "roughness": 0.05, "metalness": 0.5, "transparent": true, "opacity": 0.92}),
		"screen": Mat.basic({"map": Tex.screenTexture(), "color": 0x7f93a8}),
		# curtain walls: real glass now (the city outside is real)
		"window": std.call({"color": 0x8aa4c0, "transparent": true, "opacity": 0.1, "roughness": 0.05, "metalness": 0.7, "depthWrite": false, "side": "double"}),
		"exit": Mat.basic({"map": Tex.exitTexture()}),
		"helipad": std.call({"map": Tex.helipadTexture(), "roughness": 0.9}),
		"redLamp": Mat.basic({"color": 0xff2a1a}),
		"fabric": std.call({"color": 0x5a2230, "roughness": 1, "side": "double"}),
		"poster": each.call([0x6a1a2a, 0x1a3a6a, 0x5a4a1a, 0x2a5a3a], {"roughness": 0.6}),
		"fixtures": [], "ceilings": [],
	}
	M.floorL = []
	M.wallL = []
	for st in C.LEVEL_STYLE:
		M.floorL.append(std.call({"map": Tex.floorTexture(st.floor), "roughness": 0.3, "metalness": 0.05}))
		M.wallL.append(std.call({"color": st.wall, "roughness": 0.9}))
	M.park = std.call({"map": Tex.plainNoiseTexture("#55534f", 14, 5000), "roughness": 0.95})
	M.paint = Mat.basic({"color": 0xcfcab8})
	M.yellow = std.call({"color": 0xd8b02a, "roughness": 0.6})
	M.cars = each.call([0x8a1c1c, 0x1c3a6a, 0x2a2a2a, 0xb8b8b8, 0xe0e0e0, 0x2a4a2a, 0x5a4a2a, 0x3a3a5a], {"roughness": 0.35, "metalness": 0.6})
	M.carGlass = std.call({"color": 0x0c1218, "roughness": 0.1, "metalness": 0.8})
	M.tyre = std.call({"color": 0x111111, "roughness": 0.9})
	M.torch = Mat.basic({"color": 0xfff2c8, "toneMapped": false})
	M.fruit = each.call([0xd83a2a, 0xf2a030, 0xf2d830, 0x4ab040, 0x8a3ab0], {"roughness": 0.6})
	M.mannequin = std.call({"color": 0xd8d0c8, "roughness": 0.4, "metalness": 0.1})
	M.rug = each.call([0x6a2a2a, 0x2a4a6a, 0x5a5a2a], {"roughness": 1})
	M.tile = std.call({"map": Tex.floorTexture([206, 212, 214]), "roughness": 0.25, "metalness": 0.05})
	M.mirror = std.call({"color": 0x9aa8b8, "roughness": 0.04, "metalness": 1})
	M.stall = std.call({"color": 0x4a5866, "roughness": 0.5, "metalness": 0.3})
	M.porcelain = std.call({"color": 0xe6e8ea, "roughness": 0.15})
	M.bin = std.call({"color": 0x2a3a30, "roughness": 0.6, "metalness": 0.3})
	M.paper = std.call({"color": 0xd8d2c4, "roughness": 1, "side": "double"})
	M.cartMetal = std.call({"color": 0xa0a8b0, "roughness": 0.3, "metalness": 0.9, "transparent": true, "opacity": 0.55, "depthWrite": false})
	M.vend = each.call([0xa82020, 0x2050a8, 0x1c1c1c], {"roughness": 0.4, "metalness": 0.4})
	M.carpet = std.call({"map": Tex.plainNoiseTexture("#3a1420", 14, 777), "roughness": 1})
	M.carpetArcade = std.call({"map": Tex.plainNoiseTexture("#141030", 22, 778), "roughness": 1})
	M.seat = std.call({"color": 0x5a1420, "roughness": 0.9})
	M.cabinet = each.call([0x161616, 0x24123a, 0x10263a, 0x3a1010], {"roughness": 0.5, "metalness": 0.2})
	for f in range(0, C.ROOF + 1):
		var em = C.LEVEL_STYLE[C.levelOf(f)].fix if f >= C.GROUND and f < C.FLOORS else 0xe8fff0
		M.fixtures.append(std.call({"color": 0x3a3a3a, "emissive": em, "emissiveIntensity": 0.0, "roughness": 0.6}))
		# one ceiling per floor, so a floor with its lights on can have a pale ceiling (main.gd)
		M.ceilings.append(std.call({"color": 0x232325, "roughness": 1}))
	return M

# ---------------------------------------------------------------------------------------------
## Entry point. `scene` is the node the world is added to; W.root is a new Node3D under it
## (as in JS, where root is a Group added to the scene).
static func buildWorld(scene: Node3D) -> Dictionary:
	WP.mannequinSpots.clear()
	var rng := U.mulberry32(20261112)
	var root := Geo.group(); root.name = "World"
	scene.add_child(root)
	var M := makeMaterials()
	var W := {
		"root": root, "M": M, "floors": [], "links": [], "lightSources": [], "litZones": [], "openStores": [], "closedStores": [], "doors": [], "fountains": [],
		"elevator": {"doors": []}, "breakerLamps": [], "hatch": null, "helipadLamps": null, "beacon": null, "neonMats": [], "torchShops": [], "foodSpots": [], "meatStores": [], "cage": null, "lockDoors": [], "vendings": [],
	}
	# footprintEdges(inFootprint) via the precomputed C.GROUNDS raster (cell centres in the footprint
	# are exactly the cells marked 1): the same segments in ~1/10 of the time
	var edges := WB.footprintEdgesGrid(C.GROUNDS, 1)
	for f in range(0, C.ROOF + 1): W.floors.append(FloorBuilder.new(f, root))
	var parkEdges := edges.duplicate(true)   # inPark is inFootprint (config.js), so the outline is the same
	WP.buildParking(W, M, rng, parkEdges)
	for f in range(C.GROUND, C.FLOORS): buildFloor(W, f, M, rng, edges)
	WP.buildEscalators(W, M)
	WP.buildElevator(W, M)
	WP.buildRoof(W, M, rng, edges)
	WP.buildLinks(W)
	Wayfinding.build(W)   # Godot only: hanging direction signs in the corridors
	WP.buildOutside(scene)
	# the city: always drawn (it's seen from every floor and the roof); its colliders join the ground floor
	var city_path := "res://scripts/world/city.gd"   # City (another port); looked up at run time until it exists
	W.city = load(city_path).buildCity(W, M, U.mulberry32(777), root, edges) if ResourceLoader.exists(city_path) else null
	for B in W.floors:
		B.finish(); WP.buildDoors(W, B, M)
	W.applyDoor = WP.applyDoor
	# Where a hungry lion finds food: butchers, grills and delis (open ones; it can't open doors),
	# plus the food court kitchens and the food trucks (added while building those).
	for st in W.openStores:
		if MEAT_RE.search(str(st.get("name", ""))) == null: continue
		W.meatStores.append(st)
		W.foodSpots.append({"f": st.f, "x": st.spots[0].x, "z": st.spots[0].z, "name": st.name, "left": 2})
	for st in W.closedStores:
		if MEAT_RE.search(str(st.get("name", ""))) == null: continue
		W.meatStores.append(st)
	return W

## The slab under floor f over rect r. Its underside is the ceiling of floor f - 1, so it is built
## into that floor's ceiling group with that floor's ceiling material: it then takes that floor's
## lighting (render layer) and pales when that floor's lights are on.
static func slab(W: Dictionary, f: int, r: Dictionary, M: Dictionary) -> void:
	var below := maxi(0, f - 1)
	var B: FloorBuilder = W.floors[below]
	B.box((r.minX + r.maxX) / 2, (f - below) * C.H - 0.16, (r.minZ + r.maxZ) / 2, r.maxX - r.minX, 0.3, r.maxZ - r.minZ, M.ceilings[below], {"collide": false, "cast": false, "ceil": f > 0})

static func buildFloor(W: Dictionary, f: int, M: Dictionary, rng, edges: Array) -> void:
	var B: FloorBuilder = W.floors[f]
	var P := Frame.new(B)
	var lv := C.levelOf(f)
	var style: Dictionary = C.LEVEL_STYLE[lv]
	var atlas = Tex.SignAtlas.new()
	var atlasMat := Mat.std({"map": atlas.tex, "roughness": 0.7})
	var voids := C.voidsFor(f)

	# ---- floor slab (its underside is the ceiling of the floor below) and floor finish
	var holes: Array = voids.duplicate()
	for r in C.RAMPS:
		if r.f == f - 1: holes.append(WB.rampRect(r))
	if f > C.GROUND: holes.append(C.LADDER.rect)
	for i in C.FOOTPRINT.size():
		var fr: Dictionary = C.FOOTPRINT[i]
		var kind: String = C.FOOTPRINT_KIND[i]
		var mat: Material = M.marble if kind == "plaza" else (M.marbleWarm if kind in ["court", "corner", "link"] else M.floorL[lv])
		var tile := 4.0 if mat == M.floorL[lv] else 8.0
		for r in WB.rectMinus(fr, holes):
			slab(W, f, r, M)
			B.floorPlane(r, mat, 0.002, tile)
	for v in voids:
		WB.bar(B.collider(v.minX, v.maxX, v.minZ, v.maxZ, 1.1, false)); WP.railing(B, v, M)
	# the skylights: dark on a storm night, they blaze white when lightning strikes (light_pool skyFlash)
	for v in C.VOIDS:
		var atr := is_same(v, C.ATRIUM)
		W.lightSources.append({"f": f, "x": (v.minX + v.maxX) / 2, "y": f * C.H + 3.5, "z": (v.minZ + v.maxZ) / 2, "color": Mat.col(0xdde6ff), "intensity": 3.5 if atr else 2.5, "distance": 30, "on": true, "sky": true})
		W.litZones.append({"f": f, "x": (v.minX + v.maxX) / 2, "z": (v.minZ + v.maxZ) / 2, "r": 5 if atr else 3.5})

	# ---- outer walls (with tall windows on the far walls of the courts)
	outerWalls(W, B, f, edges, M.wallL[lv], M)

	# ---- the four wings and the four galleries
	var names: Array = C.STORE_NAMES[lv].duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := int(floor(rng.next() * (i + 1)))
		var t = names[i]; names[i] = names[j]; names[j] = t
	var ctx := {"W": W, "B": B, "f": f, "lv": lv, "style": style, "M": M, "rng": rng, "atlas": atlas, "atlasMat": atlasMat, "names": names, "ni": 0, "li": lv * 3}
	for wk in C.WINGS:
		var wf: Dictionary = C.WINGS[wk]
		var F := Frame.new(B, wf.ox, wf.oz, wf.rot)
		var lay: Dictionary = C.LAYOUT[f]
		buildStreet(ctx, F, {"cor": C.COR, "depth": C.DEPTH, "slots": {-1: C.WING_SLOTS, 1: C.WING_SLOTS}, "codes": func(s): return lay["%s%d" % [wk, s]], "len": C.WING_SLOTS * C.SW, "big": true, "service": true})
		WP.buildCourt(W, F, B, f, wk, M, rng, atlas, atlasMat)
	for gi in C.GALLERIES.size():
		var g: Dictionary = C.GALLERIES[gi]
		for arm in ["A", "B"]:
			var a: Dictionary = g["arm" + arm]
			var F := Frame.new(B, a.ox, a.oz, a.rot)
			var lay: Dictionary = C.LAYOUT[f]
			buildStreet(ctx, F, {"cor": C.GAL_COR, "depth": C.GAL_DEPTH, "slots": a.slots, "codes": func(s): return lay["G%d%s%d" % [gi, arm, s]], "len": a.len, "big": false})
		buildCorner(ctx, g)
	for l in C.LINKS: buildLink(ctx, l)
	for a in C.ANCHORS: buildAnchor(ctx, a)

	WP.buildPlaza(W, P, B, f, M, rng)
	if f == C.GROUND: WP.buildStage(W, B, M, rng)

static func outerWalls(W: Dictionary, B: FloorBuilder, f: int, edges: Array, wallMat: Material, M: Dictionary) -> void:
	var CEIL := C.CEIL
	for s in edges:
		var len: float = s.b - s.a
		var mid: float = (s.a + s.b) / 2.0
		var outer: bool = absf(s.at) == C.EXT
		var pos := func(along: float, off: float) -> Array:
			return [along, s.at + off * s.inside] if s.axis == "x" else [s.at + off * s.inside, along]
		var wp: Array = pos.call(mid, -0.15)
		var wx: float = wp[0]; var wz: float = wp[1]
		var dims := [len + 0.3, 0.3] if s.axis == "x" else [0.3, len + 0.3]
		if outer and f == C.GROUND and s.axis == "z" and s.at == -C.EXT:
			# West Court: the main entrance. Locked shutters across glass doors.
			B.box(wx, CEIL / 2, wz, dims[0], CEIL, dims[1], wallMat)
			var ep: Array = pos.call(0, 0.08)
			var ex: float = ep[0]; var ez: float = ep[1]
			B.box(ex, 2.6, ez, 0.1, 5.2, 16, M.shutter, {"collide": false})
			var sg := Geo.mesh_node(Geo.plane(1.4, 0.5), M.exit); sg.position = Vector3(ex + 0.07, 5.8, ez); sg.rotation.y = PI / 2; B.add(sg)
			var top := Geo.mesh_node(Geo.plane(16, 1.0), M.window); top.position = Vector3(ex - 0.04, 6.25, ez); top.rotation.y = PI / 2; B.add(top)
			continue
		if f > 0 and isCurtain(s):
			# curtain wall: glass from 0.5 m to the ceiling, mullions every 4 m; emergency exits cut doors into it
			var gaps: Array = exitsOn(s) if f == C.GROUND else []
			var pieces := []
			var a0: float = s.a
			for e in gaps:
				var u: float = e.x if s.axis == "x" else e.z
				pieces.append([a0, u - e.w / 2]); a0 = u + e.w / 2
			pieces.append([a0, s.b])
			var ry: float = (0.0 if s.inside > 0 else PI) if s.axis == "x" else (PI / 2 if s.inside > 0 else -PI / 2)
			var pane := func(a: float, b: float, y0: float, y1: float) -> void:
				if b - a < 0.05: return
				var gp: Array = pos.call((a + b) / 2, -0.02)
				var win := Geo.mesh_node(Geo.plane(b - a, y1 - y0), M.window)
				win.position = Vector3(gp[0], (y0 + y1) / 2, gp[1]); win.rotation.y = ry; B.add(win)
			for pc in pieces:
				var a: float = pc[0]; var b: float = pc[1]
				if b - a < 0.05: continue
				var l := b - a
				var pp: Array = pos.call((a + b) / 2, -0.15)
				var ext := 0.0 if gaps.size() else 0.3
				B.box(pp[0], CEIL / 2, pp[1], l + ext if s.axis == "x" else 0.3, CEIL, 0.3 if s.axis == "x" else l + ext, wallMat, {"visible": false})
				B.box(pp[0], 0.25, pp[1], l if s.axis == "x" else 0.3, 0.5, 0.3 if s.axis == "x" else l, wallMat, {"collide": false})
				pane.call(a + (0.5 if a == s.a else 0.0), b - (0.5 if b == s.b else 0.0), 0.5, CEIL - 0.4)
			for e in gaps:
				var u: float = e.x if s.axis == "x" else e.z
				pane.call(u - e.w / 2, u + e.w / 2, DOOR_H + 0.15, CEIL - 0.4)
				var hp: Array = pos.call(u, -0.08)
				B.box(hp[0], DOOR_H + 0.07, hp[1], e.w if s.axis == "x" else 0.16, 0.16, 0.16 if s.axis == "x" else e.w, M.frame, {"collide": false})
				for d in [-1, 1]:
					var fp: Array = pos.call(u + d * (e.w / 2 + 0.06), -0.08)
					B.box(fp[0], CEIL / 2, fp[1], 0.2, CEIL, 0.2, M.frame, {"collide": false})
				exitDoor(W, B, e)
				var sp: Array = pos.call(u, 0.12)
				var sg := Geo.mesh_node(Geo.plane(1.4, 0.5), M.exit); sg.position = Vector3(sp[0], DOOR_H + 0.55, sp[1]); sg.rotation.y = ry; B.add(sg)
			var step := (len - 1) / roundf((len - 1) / 4)
			var am: float = s.a + 0.5
			while am <= s.b - 0.5 + 0.01:
				var skip := false
				for e in gaps:
					if absf(am - (e.x if s.axis == "x" else e.z)) < e.w / 2 + 0.4: skip = true; break
				if not skip:
					var mp: Array = pos.call(am, -0.08)
					B.box(mp[0], CEIL / 2, mp[1], 0.18, CEIL, 0.18, M.frame, {"collide": false})
				am += step
			# lightning through the glass: dark on a storm night, these flare white just inside the
			# window when it strikes (sky: light_pool skyFlash), one every 14 m along the wall
			var nl := maxi(1, roundi(len / 14.0))
			for k in nl:
				var lp: Array = pos.call(s.a + len * (k + 0.5) / nl, -3)
				W.lightSources.append({"f": f, "x": lp[0], "y": f * C.H + C.CEIL - 0.8, "z": lp[1], "color": Mat.col(0xdde6ff), "intensity": 1.2, "distance": 26, "on": true, "sky": true})
				W.litZones.append({"f": f, "x": lp[0], "z": lp[1], "r": 4})
		else:
			B.box(wx, CEIL / 2, wz, dims[0], CEIL, dims[1], wallMat)

## Which outline segments are glass curtain walls: the far walls of the courts and the walls of the
## gallery corner plazas and glass passages (the same on every shopping floor).
static func isCurtain(s: Dictionary) -> bool:
	var len: float = s.b - s.a
	var mid: float = (s.a + s.b) / 2.0
	var cx0: float = mid if s.axis == "x" else s.at - s.inside
	var cz0: float = s.at - s.inside if s.axis == "x" else mid
	var inR := func(r: Dictionary) -> bool: return cx0 > r.minX and cx0 < r.maxX and cz0 > r.minZ and cz0 < r.maxZ
	var cornerWall := false
	for g in C.GALLERIES:
		if inR.call(g.corner): cornerWall = true; break
	if not cornerWall:
		for l in C.LINKS:
			if inR.call(l.rect): cornerWall = true; break
	return (absf(s.at) == C.EXT and len >= 20) or (cornerWall and len >= 10)

static func exitsOn(s: Dictionary) -> Array:
	return C.EXITS.filter(func(e): return (absf(e.z - s.at) < 0.01 and e.x > s.a and e.x < s.b) if s.axis == "x" else (absf(e.x - s.at) < 0.01 and e.z > s.a and e.z < s.b))

## an emergency exit: a pair of glass doors, locked by the lockdown; smash them to get out
static func exitDoor(W: Dictionary, B: FloorBuilder, e: Dictionary) -> void:
	var hw: float = e.w / 2 if e.axis == "x" else 0.15
	var hd: float = 0.15 if e.axis == "x" else e.w / 2
	var cx: float = e.x + e.n.x * -0.15
	var cz: float = e.z + e.n.z * -0.15
	var coll := B.collider(cx - hw, cx + hw, cz - hd, cz + hd, DOOR_H, false)
	var d := {"type": "glass", "f": B.f, "x": cx, "z": cz, "n": e.n, "t": e.t, "s": 1, "width": e.w, "collider": coll, "broken": false, "lift": 0.0, "hidden": false, "yaw": 0.0 if e.axis == "x" else PI / 2, "exit": e.name}
	B.doorSpecs.append(d); W.doors.append(d)

# ---------------------------------------------------------------------------------------------
## A street: a corridor along local +x with shops on both sides (wings and gallery arms).
## Wings (o.service) have a 3 m staff corridor behind their shops: shops are 12 m deep, many have a
## back door into it, staff doors (B) lead in from the mall, and it dead-ends at the full-depth
## rooms (service, operations, restrooms, the start store) and at the department stores.
static func buildStreet(ctx: Dictionary, F: Frame, o: Dictionary) -> void:
	var W: Dictionary = ctx.W
	var B: FloorBuilder = ctx.B
	var f: int = ctx.f
	var lv: int = ctx.lv
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var atlas = ctx.atlas
	var atlasMat = ctx.atlasMat
	var SW := C.SW
	var CEIL := C.CEIL
	var STORE_CEIL := C.STORE_CEIL
	SC = o.cor
	var back: float = SC + o.depth
	var service: bool = o.get("service", false)
	for s in [-1, 1]:
		var n: int = o.slots[s]
		var codes: String = o.codes.call(s)
		var isD := func(i: int) -> bool: return _code(codes, i) == "D"
		var svc := func(i: int) -> bool: return service and i >= 0 and i < n and not ("CFSRD".contains(codes[i]))
		for k in range(0, n + 1):
			var x := k * SW
			F.box(x, CEIL / 2, s * SC, 0.9, CEIL, 0.9, M.pillar)
			if isD.call(k - 1) or isD.call(k): continue # the department store builds its own walls
			var shopD: float = C.SHOP_D if (svc.call(k - 1) or svc.call(k)) else o.depth
			F.box(x, STORE_CEIL / 2, s * (SC + shopD / 2), 0.3, STORE_CEIL, shopD, M.wallL[lv])
			# across the staff corridor: a wall unless the corridor continues on both sides
			if shopD < o.depth and not (svc.call(k - 1) and svc.call(k)): F.box(x, STORE_CEIL / 2, s * (SC + (C.SHOP_D + o.depth) / 2), 0.3, STORE_CEIL, o.depth - C.SHOP_D, M.concrete)
		for i in range(0, n):
			var code: String = codes[i]
			var x0 := i * SW
			var cx := x0 + 6
			var fz: float = s * SC
			if code == "D": continue
			SD = C.SHOP_D if svc.call(i) else o.depth
			F.ceilPlane({"minX": x0, "maxX": x0 + SW, "minZ": minf(s * SC, s * back), "maxZ": maxf(s * SC, s * back)}, M.ceilings[f], STORE_CEIL)
			if svc.call(i): staffCorridor(ctx, F, x0, s, back, rng)
			if code == "X": # open passage through to a gallery
				F.box(cx, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, {"collide": false, "ceil": true})
				WP.plainSign(F, cx, (STORE_CEIL + CEIL) / 2, s * (SC - 0.17), 0.0 if s < 0 else PI, "GALLERY  ›" if o.big else "PASSAGE  ›", "#ffd27a", 4, 0.7)
				exitSign(F, cx, STORE_CEIL - 0.4, s * (SC - 0.2), 0.0 if s < 0 else PI, M)
				F.wander(cx, s * (SC + SD / 2))
				continue
			# every shop has its own back wall (neighbouring galleries back onto the wings); in the
			# wings some of them have a back door into the staff corridor
			if code != "S":
				var bz: float = s * (SC + SD - 0.05)
				var door: bool = svc.call(i) and (code == "B" or code in ["O", "P"] or rng.next() < 0.4)
				if not door: F.box(cx, STORE_CEIL / 2, bz, SW - 0.3, STORE_CEIL, 0.1, M.wallL[lv])
				else:
					var d0: float = x0 + 4.5 if code == "B" else x0 + 1.1
					var d1: float = x0 + 7.5 if code == "B" else x0 + 2.6
					F.box((x0 + 0.15 + d0) / 2, STORE_CEIL / 2, bz, d0 - x0 - 0.15, STORE_CEIL, 0.1, M.wallL[lv])
					F.box((d1 + x0 + SW - 0.15) / 2, STORE_CEIL / 2, bz, x0 + SW - 0.15 - d1, STORE_CEIL, 0.1, M.wallL[lv])
					F.box((d0 + d1) / 2, (2.3 + STORE_CEIL) / 2, bz, d1 - d0, STORE_CEIL - 2.3, 0.1, M.wallL[lv], {"collide": false})
					if code == "B": WP.lockDoor(W, F, f, (d0 + d1) / 2, bz, d1 - d0, -s, M.steel)   # the storeroom's back way in
					if code != "B": F.box((d0 + d1) / 2, 2.45, s * (SC + SD + 0.02), 0.5, 0.18, 0.02, M.exit, {"collide": false, "cast": false})
			if code != "S" and code != "C" and code != "R" and code != "B":
				F.box(cx, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, {"collide": false, "ceil": true})
			var lit := code == "L" or code == "P" or code == "T"
			var color = null
			if code == "T": color = 0xffe08a
			elif lit:
				color = C.LIT_COLORS[ctx.li % C.LIT_COLORS.size()]; ctx.li += 1
			match code:
				"g":
					var gname: String = ctx.names[ctx.ni % ctx.names.size()]; ctx.ni += 1
					WP.sign(W, F, f, rng, cx, s, gname, null, atlas, atlasMat)
					F.box(cx, 0.1, fz, 11.1, 0.2, 0.3, M.frame, {"collide": false})
					F.box(cx, (DOOR_H + STORE_CEIL) / 2, fz, 11.1, STORE_CEIL - DOOR_H, 0.3, M.frame, {"collide": false})
					WP.addDoor(W, F, f, "shutter", cx, s, 11.1)
					WP.furnish(W, F, f, x0, s, C.STORE_STYLE[lv], M, rng, false, gname)
				"w", "L", "O", "P", "F", "T":
					var open := code == "O" or code == "P" or code == "F"   # torch shops are shut: smash the glass to get in
					var name: String
					if code == "F": name = "ATLAS SPORTS"
					elif code == "T": name = C.TORCH_SHOPS[lv % C.TORCH_SHOPS.size()]
					else:
						name = ctx.names[ctx.ni % ctx.names.size()]; ctx.ni += 1
					var signMat = WP.sign(W, F, f, rng, cx, s, name, color, atlas, atlasMat, "bolt") if code == "T" else WP.sign(W, F, f, rng, cx, s, name, color, atlas, atlasMat)
					WP.glassFront(W, F, f, x0, s, M, open)
					if code == "T": W.doors[-1].smash = true   # ordinary shop glass, not the thick exit kind
					var st: String
					if code == "F": st = "start"
					elif code == "T": st = "torch"
					elif C.STORE_STYLE[lv] == "tables" and rng.next() < 0.4: st = "shelves"
					else: st = C.STORE_STYLE[lv]
					WP.furnish(W, F, f, x0, s, st, M, rng, open, name)
					if lit:
						var flick: bool = code != "T" and rng.next() < 0.4   # drawn either way: the rng stream stays the same
						# only a few stores still have their lights on overnight (the torch shops always do)
						if code == "T" or _keepsLights(F, cx, s):
							WP.storeLight(W, F, f, cx, s, color, flick, signMat); WP.neonTrim(F, x0, s, color)
					if code == "T": WP.torchShop(W, F, f, x0, s, M, name)
				"S": WP.buildService(W, F, B, f, x0, s, M, atlas, atlasMat, rng)
				"C": WP.buildOps(W, F, f, x0, s, M, rng)
				"R": buildRestrooms(ctx, F, x0, s)
				"B": buildStaffDoor(ctx, F, x0, s)
	SD = o.depth
	# corridor: ceiling fixtures (dark until power; a few faulty ones stutter on their own),
	# themed decor islands, benches, and the clutter of a mall evacuated in a hurry
	var x := 6.0
	while x < o.len:
		var faulty: bool = rng.next() < (0.07 if o.big else 0.1)
		for z in [-(SC - 1.6), SC - 1.6]:
			if faulty:
				var mat := Mat.basic({"color": 0xdfe8ff, "toneMapped": false})
				F.box(x, CEIL - 0.05, z, 2.2, 0.08, 0.5, mat, {"collide": false, "ceil": true, "cast": false})
				var p := F.pt(x, z)
				W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + CEIL - 0.6, "z": p.z, "color": Mat.col(0xdfe8ff), "intensity": 16, "distance": 16, "on": true, "flicker": "dying" if rng.next() < 0.5 else "strobe", "signMat": mat})
			else: F.box(x, CEIL - 0.05, z, 2.2, 0.08, 0.5, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
		var p := F.pt(x, 0)
		W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + CEIL - 0.6, "z": p.z, "color": Mat.col(ctx.style.fix), "intensity": 30, "distance": 24, "on": false, "power": true})
		x += 12
	var big: bool = o.big
	var passage := func(px: float) -> bool:
		if not big: return false
		for sl in [3, 8]:
			if px > sl * SW - 5 and px < sl * SW + SW + 5: return true
		return false
	if o.big:
		x = 14.0
		var k := 0
		while x < o.len - 6:
			if not passage.call(x): # keep the gallery passages clear
				WP.decor(ctx, F, x, 0, k)
				for bz in [-(SC - 2.2), SC - 2.2]: WP.bench(F, x + 12, bz, M, true)
			x += 24; k += 1
		if ctx.style.decor == "tech":
			for z in [-3.2, 3.2]: F.box(o.len / 2, 0.012, z, o.len - 4, 0.02, 0.08, neonMat(0x3fd8ff), {"collide": false, "cast": false})
		directory(F, 30, -(SC - 3.5), M, f)
	else:
		x = 12.0
		while x < o.len - 6:
			WP.bench(F, x, 0, M, true); x += 24
	# planters along both edges of the corridor, in front of every other pillar (not at the
	# gallery passages, nor where the benches stand)
	x = 12.0
	var pk := f
	while x < o.len - 4:
		if not passage.call(x):
			for pz in [-(SC - 1.3), SC - 1.3]: WP.borderPlanter(F, x, pz, M, pk); pk += 1
		x += 24
	clutter(ctx, F, o, passage)
	x = 8.0
	while x < o.len:
		F.wander(x, -(SC - 3)); F.wander(x, SC - 3); x += 16
	SC = C.COR; SD = C.DEPTH

# ---- back of house ---------------------------------------------------------------------------
## The staff corridor behind a shop slot: bare concrete, pipes, an emergency lamp now and then,
## carts and boxes left where the staff dropped them.
static func staffCorridor(ctx: Dictionary, F: Frame, x0: float, s: int, back: float, rng) -> void:
	var W: Dictionary = ctx.W
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var STORE_CEIL := C.STORE_CEIL
	var SW := C.SW
	var z0: float = SC + C.SHOP_D
	var zc: float = s * (z0 + (back - z0) / 2)
	F.floorPlane({"minX": x0, "maxX": x0 + SW, "minZ": minf(s * z0, s * back), "maxZ": maxf(s * z0, s * back)}, M.concrete, 0.012, 3)
	for dz in [-0.7, 0.4]: F.box(x0 + 6, STORE_CEIL - 0.35 + dz * 0.2, s * (back - 0.6) + dz * 0.3 * s, SW, 0.22, 0.22, M.metal, {"collide": false, "cast": false, "ceil": true})
	var r: float = rng.next()
	if r < 0.35:
		var red := r < 0.15
		var flick = (("strobe" if rng.next() < 0.4 else false) if red else "dying")
		var mat := World.glowMat(0xff3020 if red else 0xe8f0ff, flick is String)
		F.box(x0 + 6, STORE_CEIL - 0.1, zc, 0.3 if red else 1.6, 0.08, 0.3 if red else 0.2, mat, {"collide": false, "ceil": true, "cast": false})
		var p := F.pt(x0 + 6, zc)
		W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + STORE_CEIL - 0.5, "z": p.z, "color": Mat.col(0xff2a1a if red else 0xdfe8ff), "intensity": 5 if red else 9, "distance": 10, "on": true, "flicker": flick, "signMat": mat})
	var c: float = rng.next()
	if c < 0.22: F.box(x0 + 2 + rng.next() * 8, 0.45, s * (back - 0.55), 1.3, 0.9, 0.8, M.wood, {"opaque": "low"})            # crates
	elif c < 0.36: F.box(x0 + 3 + rng.next() * 6, 0.55, s * (back - 0.6), 1.6, 1.1, 0.9, M.metal, {"opaque": "low"})        # a laundry cart
	elif c < 0.46: F.box(x0 + 3 + rng.next() * 6, 0.6, s * (back - 0.5), 0.7, 1.2, 0.7, M.play[1], {"opaque": "low"})       # a bin
	if rng.next() < 0.3: F.wander(x0 + 6, zc)

static func buildStaffDoor(ctx: Dictionary, F: Frame, x0: float, s: int) -> void:
	var W: Dictionary = ctx.W
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var STORE_CEIL := C.STORE_CEIL
	var cx := x0 + 6
	var Z := func(d: float) -> float: return s * (SC + d)
	WP.wallFront(F, x0, s, M, 2.2)
	WP.lockDoor(W, F, f, cx, s * SC, 2.2, s, M.steel)   # a refuge: shut and lock it from inside
	WP.sign(W, F, f, rng, cx, s, "STAFF ONLY · NO ENTRY", null, ctx.atlas, ctx.atlasMat)
	F.floorPlane({"minX": x0 + 0.15, "maxX": x0 + 11.85, "minZ": minf(Z.call(0), Z.call(SD)), "maxZ": maxf(Z.call(0), Z.call(SD))}, M.concrete, 0.01, 3)
	# a storeroom: shelving with boxes along both sides, a pallet, a cage trolley
	for rx in [x0 + 1.0, x0 + 11.0]:
		F.box(rx, 1.1, Z.call(6), 1.2, 2.2, 8.5, M.shelf)
		for k in 6: F.box(rx, 0.5 + (k % 3) * 0.7, Z.call(2.6 + (k / 3) * 4 + rng.next()), 0.9, 0.5, 1.1, M.wood, {"collide": false})
	F.box(x0 + 5, 0.3, Z.call(5.5), 1.4, 0.6, 1.2, M.wood, {"opaque": "low"})
	var strobe: bool = rng.next() < 0.5
	var mat := World.glowMat(0xff3020, strobe)
	F.box(cx, STORE_CEIL - 0.1, Z.call(3), 0.3, 0.1, 0.3, mat, {"collide": false, "ceil": true})
	var p := F.pt(cx, Z.call(3))
	W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + STORE_CEIL - 0.5, "z": p.z, "color": Mat.col(0xff2a1a), "intensity": 4, "distance": 9, "on": true, "flicker": "strobe" if strobe else false, "signMat": mat})
	F.wander(cx, Z.call(6))

## Restrooms: women's and men's, tiled, mirrors over the sinks, a row of stalls with doors ajar.
## One fluorescent tube in each still works, more or less.
static func buildRestrooms(ctx: Dictionary, F: Frame, x0: float, s: int) -> void:
	var W: Dictionary = ctx.W
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var STORE_CEIL := C.STORE_CEIL
	var CEIL := C.CEIL
	var Z := func(d: float) -> float: return s * (SC + d)
	var D := SD
	var fz: float = s * SC
	# front wall with two doorways, partition down the middle
	for seg in [[x0 + 0.15, x0 + 1.6], [x0 + 3.2, x0 + 8.8], [x0 + 10.4, x0 + 11.85]]:
		F.box((seg[0] + seg[1]) / 2, STORE_CEIL / 2, fz, seg[1] - seg[0], STORE_CEIL, 0.3, M.wallL[ctx.lv])
	for seg in [[x0 + 1.6, x0 + 3.2], [x0 + 8.8, x0 + 10.4]]:
		F.box((seg[0] + seg[1]) / 2, (2.4 + STORE_CEIL) / 2, fz, seg[1] - seg[0], STORE_CEIL - 2.4, 0.3, M.wallL[ctx.lv], {"collide": false})
	F.box(x0 + 6, (STORE_CEIL + CEIL) / 2, fz, 11.1, CEIL - STORE_CEIL, 0.3, M.wallDark, {"collide": false, "ceil": true})
	F.box(x0 + 6, STORE_CEIL / 2, s * (SC + D / 2), 0.2, STORE_CEIL, D - 0.3, M.tile)
	for e in [[x0 + 2.4, "WOMEN"], [x0 + 9.6, "MEN"]]: WP.plainSign(F, e[0], 3.0, s * (SC - 0.17), 0.0 if s < 0 else PI, e[1], "#cfe8ff", 1.6, 0.45)
	for dx in [2.4, 9.6]: WP.lockDoor(W, F, f, x0 + dx, fz, 1.6, s, M.stall)   # each side locks from inside
	for half in [0, 1]:
		var hx0: float = x0 + half * 6
		var men: bool = half == 1
		F.floorPlane({"minX": hx0 + 0.15, "maxX": hx0 + 5.9, "minZ": minf(Z.call(0.15), Z.call(D - 0.15)), "maxZ": maxf(Z.call(0.15), Z.call(D - 0.15))}, M.tile, 0.012, 1)
		# an inner screen wall so you can't see in from the corridor
		F.box(hx0 + 3, 1.2, Z.call(2.2), 2.6, 2.4, 0.12, M.tile)
		# sinks + mirror along the partition-side wall
		var wx := hx0 + 0.45 if men else hx0 + 5.55
		F.box(wx, 0.85, Z.call(5.5), 0.6, 0.2, 4.2, M.stone, {"opaque": "low"})
		F.box(wx + (-0.28 if men else 0.28), 1.9, Z.call(5.5), 0.02, 1.2, 4.0, M.mirror, {"collide": false})
		# stalls at the back
		var n := 4
		for k in range(0, n + 1): F.box(hx0 + 0.6 + k * 1.2, 1.1, Z.call(D - 1.0), 0.05, 2.0, 1.7, M.stall, {"collide": k == 0 or k == n})
		for k in n:
			var open: bool = rng.next() < 0.6
			var dx := hx0 + 1.2 + k * 1.2
			var door := Geo.mesh_node(Geo.box(1.1, 1.9, 0.04), M.stall)
			door.position = Vector3(dx, 1.1, Z.call(D - 1.85)); door.rotation.y = 0.9 + rng.next() * 0.6 if open else 0.0; F.add(door)
			F.box(dx, 0.4, Z.call(D - 0.45), 0.4, 0.4, 0.55, M.porcelain, {"collide": false})
		F.collider(hx0 + 0.6, hx0 + 0.6 + n * 1.2, minf(Z.call(D - 1.9), Z.call(D - 0.15)), maxf(Z.call(D - 1.9), Z.call(D - 0.15)), 2.1, false)
		if men:
			for k in 3: F.box(hx0 + 5.6, 0.9, Z.call(4.2 + k * 1.1), 0.3, 0.6, 0.4, M.porcelain, {"collide": false})
		# the light: a tube that barely works
		var mat := Mat.basic({"color": 0xe8fff4, "toneMapped": false})
		F.box(hx0 + 3, STORE_CEIL - 0.06, Z.call(6.5), 1.6, 0.06, 0.25, mat, {"collide": false, "ceil": true, "cast": false})
		var p := F.pt(hx0 + 3, Z.call(6.5))
		W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + STORE_CEIL - 0.4, "z": p.z, "color": Mat.col(0xe0fff0), "intensity": 10, "distance": 10, "on": true, "flicker": "dying" if rng.next() < 0.5 else "strobe", "signMat": mat})
		F.wander(hx0 + 3, Z.call(5))

## Of the stores with lit signs, about one in five left its lights on: a fixed hash of where the
## store is (not the world rng, so the rest of the layout doesn't shift).
const LIGHTS_ON := 0.2
static func _keepsLights(F, cx: float, s: float) -> bool:
	var p = F.pt(cx, s * SC)
	var h := sin(p.x * 12.9898 + p.z * 78.233 + F.B.f * 37.719) * 43758.5453
	return h - floor(h) < LIGHTS_ON

static func exitSign(F, x: float, y: float, z: float, ry: float, M: Dictionary) -> void:
	var m := Geo.mesh_node(Geo.plane(1.0, 0.38), M.exit); m.position = Vector3(x, y, z); m.rotation.y = ry; F.add(m, true)

## a mall directory totem with a glowing (dead) screen
static func directory(F, x: float, z: float, M: Dictionary, f: int) -> void:
	F.box(x, 1.3, z, 1.1, 2.6, 0.5, M.frame)
	for d in [-0.26, 0.26]: F.box(x, 1.5, z + d, 0.9, 1.6, 0.02, M.screen, {"collide": false, "cast": false})

## Street furniture: bins, a few abandoned trolleys, vending machines,
## fire extinguishers on the pillars, CCTV domes. Placed only where nothing else is.
static func clutter(ctx: Dictionary, F: Frame, o: Dictionary, passage: Callable) -> void:
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var B: FloorBuilder = ctx.B
	var SW := C.SW
	var free := func(lx: float, lz: float, r: float) -> bool:
		var p := F.pt(lx, lz)
		var px: float = p.x; var pz: float = p.z
		for c in B.colliders:
			if px > c.minX - r and px < c.maxX + r and pz > c.minZ - r and pz < c.maxZ + r: return false
		for q in C.RAMPS:
			if q.f == B.f or q.f == B.f - 1:
				var rr := WB.rampRect(q)
				if px > rr.minX - r and px < rr.maxX + r and pz > rr.minZ - r and pz < rr.maxZ + r: return false
		return true
	# the floors are clean: only bins, the odd trolley left by a shopper, vending machines
	var n := int(roundf(o.len / (9.0 if o.big else 12.0)))
	for i in n:
		var lx: float = 3 + rng.next() * (o.len - 6)
		var side := -1 if rng.next() < 0.5 else 1
		var lz: float = side * (SC - 1.3 - rng.next() * (6.0 if o.big else 2.5))
		if passage.call(lx): continue
		var k: float = rng.next()
		if k < 0.1:
			if not free.call(lx, lz, 0.9): continue
			cart(F, lx, lz, M, rng)
		elif k < 0.45: # a bin against the storefront
			var bz: float = side * (SC - 0.8)
			if not free.call(lx, bz, 0.5): continue
			F.box(lx, 0.5, bz, 0.6, 1.0, 0.6, M.bin, {"opaque": "low", "visible": false})
			Models.put(F, "furniture/trashcan", lx, 0, bz, 0.0 if side < 0 else PI, {"h": 1.0})
		elif k < 0.6 and o.big: # vending machine against a storefront pillar
			var vx := roundf(lx / SW) * SW + 1.3
			var vz: float = side * (SC - 0.9)
			if not free.call(vx, vz, 0.3): continue
			vending(ctx, F, vx, vz, side)
	# fire extinguishers on every other storefront pillar, CCTV domes down the corridor
	var x := 0.0
	while x <= o.len:
		for side in [-1, 1]:
			F.box(x, 1.0, side * (SC - 0.52), 0.18, 0.5, 0.14, M.redLamp, {"collide": false})
		x += SW * 2
	x = 18.0
	while x < o.len:
		var dome := Geo.mesh_node(Geo.sphere(0.16, 10, 6, 0, TAU, 0, PI / 2), M.frame); dome.rotation.x = PI
		dome.position = Vector3(x, C.CEIL - 0.02, 0); F.add(dome, true)
		F.box(x, C.CEIL - 0.14, 0.1, 0.03, 0.03, 0.03, M.redLamp, {"collide": false, "ceil": true, "cast": false})
		x += 36

static func cart(F, x: float, z: float, M: Dictionary, rng) -> void:
	var ry: float = rng.next() * PI * 2
	var g := Geo.mesh_node(Geo.box(0.6, 0.55, 0.95), M.cartMetal); g.position = Vector3(x, 0.75, z); g.rotation.y = ry; F.add(g)
	var h := Geo.mesh_node(Geo.box(0.6, 0.04, 0.04), M.play[0]); h.position = Vector3(x + sin(ry) * 0.5, 1.05, z + cos(ry) * 0.5); h.rotation.y = ry; F.add(h)
	F.collider(x - 0.55, x + 0.55, z - 0.55, z + 0.55, 1.0, false)

static func vending(ctx: Dictionary, F, x: float, z: float, side: int) -> void:
	var W: Dictionary = ctx.W
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	F.box(x, 0.95, z, 1.0, 1.9, 0.8, M.vend[int(floor(rng.next() * M.vend.size()))])
	var dying: bool = rng.next() < 0.4
	var mat := World.glowMat(0xbfe0ff, dying)
	F.box(x - 0.12, 1.15, z - side * 0.41, 0.6, 1.3, 0.02, mat, {"collide": false, "cast": false})
	var p: Dictionary = F.pt(x, z - side * 0.9)
	W.lightSources.append({"f": f, "x": p.x, "y": f * C.H + 1.2, "z": p.z, "color": Mat.col(0x9fd0ff), "intensity": 3, "distance": 6, "on": true, "flicker": "dying" if dying else false, "signMat": mat})
	W.vendings.append({"f": f, "x": p.x, "z": p.z, "left": 1})   # snacks behind the glass: food for you (main.gd eatAt)

# ---- split levels and mezzanines ---------------------------------------------------------------
## Walkable raised surfaces (stairs, cinema tiers, platforms, decks) are colliders flagged `walk`:
## you step up and down them, and they don't block the lion's floor paths. A mezzanine deck also has
## a `bot`: the floor under it stays open, and only things up at its level collide with it.
static func walkC(c: Dictionary, o: Dictionary = {}) -> Dictionary:
	c.walk = true; c.opaque = false
	c.merge(o, true)
	return c

## A straight flight of steps in frame A, travelling along ax ('x' or 'z') from a0 (at height h0)
## to a1 (at h1), across c0..c1, with handrails on both sides.
static func stairs(A, M: Dictionary, ax: String, a0: float, a1: float, c0: float, c1: float, h0: float, h1: float, mat: Material, rails: bool = true) -> void:
	var n := maxi(1, int(ceil((h1 - h0) / 0.27)))
	var rise := (h1 - h0) / n
	var run := (a1 - a0) / n
	var R := func(s0: float, s1: float, t0: float, t1: float) -> Array: return [t0, t1, s0, s1] if ax == "z" else [s0, s1, t0, t1]
	for i in n:
		var s0 := a0 + run * i
		var top := h0 + rise * (i + 1)
		var q: Array = R.call(s0, s0 + run, c0, c1)
		var x0: float = q[0]; var x1: float = q[1]; var z0: float = q[2]; var z1: float = q[3]
		A.box((x0 + x1) / 2, top / 2, (z0 + z1) / 2, absf(x1 - x0), top, absf(z1 - z0), mat, {"collide": false})
		var e := s0 + signf(run) * 0.04 # brass nosing
		var nx: float = (x0 + x1) / 2 if ax == "z" else e
		var nz: float = e if ax == "z" else (z0 + z1) / 2
		A.box(nx, top + 0.006, nz, absf(x1 - x0) if ax == "z" else 0.07, 0.012, 0.07 if ax == "z" else absf(z1 - z0), M.brass, {"collide": false, "cast": false})
		walkC(A.collider(x0, x1, z0, z1, top, false))
	if not rails: return
	var len := absf(a1 - a0)
	var mid := (a0 + a1) / 2
	var slope := atan2(h1 - h0, len) * signf(a1 - a0)
	for c in [c0 - 0.05, c1 + 0.05]:
		var x: float = c if ax == "z" else mid
		var z: float = mid if ax == "z" else c
		var hm := (h0 + h1) / 2
		# tilted in the frame's own axes (stairs are built along local x or z)
		var L := U.hypot(len, h1 - h0)
		var rx := -slope if ax == "z" else 0.0
		var rz := 0.0 if ax == "z" else slope
		A.geo(Geo.box(0.05 if ax == "z" else L, 1.0, L if ax == "z" else 0.05), M.railGlass, x, hm + 0.5, z, {"rx": rx, "rz": rz, "cast": false})
		A.geo(Geo.box(0.07 if ax == "z" else L, 0.06, L if ax == "z" else 0.07), M.brass, x, hm + 1.02, z, {"rx": rx, "rz": rz})
		# the side of the flight: a solid stringer from the floor (you can't duck under the stairs)
		var q: Array = R.call(minf(a0, a1), maxf(a0, a1), c - 0.05, c + 0.05)
		WB.bar(A.collider(q[0], q[1], q[2], q[3], h1 + 1.1, false))

## A mezzanine deck in frame A over r = {x0, x1, z0, z1} (local), walking surface at `top`.
## o: {rails: [[xa, za, xb, zb], ...] (glass balustrade), posts: column spots,
## stair: {ax, a0, a1, c0, c1} climbing from the floor to the deck edge (a1 at the deck), floorMat, stairMat}.
static func mezzanine(A, B: FloorBuilder, M: Dictionary, r: Dictionary, top: float, o: Dictionary) -> Dictionary:
	var w: float = r.x1 - r.x0
	var d: float = r.z1 - r.z0
	var cx: float = (r.x0 + r.x1) / 2
	var cz: float = (r.z0 + r.z1) / 2
	A.box(cx, top - 0.16, cz, w, 0.32, d, M.pillar, {"collide": false})
	A.floorPlane({"minX": r.x0, "maxX": r.x1, "minZ": r.z0, "maxZ": r.z1}, o.floorMat, top + 0.004, 3)
	walkC(A.collider(r.x0, r.x1, r.z0, r.z1, top, false), {"bot": top - 0.32})
	for pt in o.get("posts", []): A.box(pt[0], (top - 0.32) / 2, pt[1], 0.34, top - 0.32, 0.34, M.frame)
	for rl in o.get("rails", []):
		var xa: float = rl[0]; var za: float = rl[1]; var xb: float = rl[2]; var zb: float = rl[3]
		var len := U.hypot(xb - xa, zb - za)
		var along := absf(xb - xa) > absf(zb - za)
		var bw := len if along else 0.05
		var bd := 0.05 if along else len
		var mx := (xa + xb) / 2
		var mz := (za + zb) / 2
		A.box(mx, top + 0.52, mz, bw, 1.0, bd, M.railGlass, {"collide": false, "cast": false})
		A.box(mx, top + 1.04, mz, len if along else 0.08, 0.07, 0.08 if along else len, M.brass, {"collide": false})
		A.box(mx, top - 0.16, mz, len if along else 0.34, 0.34, 0.34 if along else len, M.frame, {"collide": false})
		var c: Dictionary = A.collider(minf(xa, xb) - 0.06, maxf(xa, xb) + 0.06, minf(za, zb) - 0.06, maxf(za, zb) + 0.06, top + 1.1, false)
		WB.bar(c); c.bot = top - 0.32
	var s: Dictionary = o.stair
	var dir := signf(s.a1 - s.a0)
	var cm: float = (s.c0 + s.c1) / 2
	var smat = o.get("stairMat")
	stairs(A, M, s.ax, s.a0, s.a1, s.c0, s.c1, 0, top, smat if smat else M.pillar)
	var lx0: float = s.c0 if s.ax == "z" else s.a0
	var lx1: float = s.c1 if s.ax == "z" else s.a1
	var lz0: float = s.a0 if s.ax == "z" else s.c0
	var lz1: float = s.a1 if s.ax == "z" else s.c1
	A.navBlock(minf(lx0, lx1), maxf(lx0, lx1), minf(lz0, lz1), maxf(lz0, lz1))
	var at := func(a: float, cc: float) -> Dictionary: return A.pt(cc, a) if s.ax == "z" else A.pt(a, cc)
	var deck := {"rect": A.rect(r.x0, r.x1, r.z0, r.z1), "top": top, "foot": at.call(s.a0 - dir * 0.9, cm), "head": at.call(s.a1 + dir * 1.0, cm),
		"stair": A.rect(minf(lx0, lx1), maxf(lx0, lx1), minf(lz0, lz1), maxf(lz0, lz1))}
	B.decks.append(deck)
	return deck

## something standing on a deck: it collides only up there
static func onDeck(A, top: float, x: float, y: float, z: float, w: float, h: float, dd: float, mat: Material, o: Dictionary = {}):
	var o2 := o.duplicate(); o2.collide = false
	A.box(x, top + y, z, w, h, dd, mat, o2)
	if o.has("collide") and o.collide == false: return null
	var c: Dictionary = A.collider(x - w / 2, x + w / 2, z - dd / 2, z + dd / 2, top + y + h / 2, false)
	c.bot = top
	return c

# ---------------------------------------------------------------------------------------------
## The little plaza where a gallery turns: a tree, benches and a neon. On the outer ring it's a
## café corner: a food kiosk and tables.
const CORNER_NEONS := [["Corner Café", 0xffb36b, "cup"], ["Tea Garden", 0x9cff8a, "heart"], ["Juice Bar", 0xff3fa4, "cone"], ["Night Owl", 0x3fd8ff, "star"]]
const KIOSK_NEONS := [["Hot Dog Hut", 0xffb36b, "fork"], ["Kebab Corner", 0xff6a3d, "fork"], ["Crêpes", 0xff3fa4, "cone"], ["Burger Stop", 0xffd27a, "fork"], ["Noodle Box", 0x9cff8a, "fork"]]
static func buildCorner(ctx: Dictionary, g: Dictionary) -> void:
	var W: Dictionary = ctx.W
	var B: FloorBuilder = ctx.B
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var P := Frame.new(B)
	var c: Dictionary = g.cornerC
	var r: Dictionary = g.corner
	var ox: float = r.maxX - 0.2 if absf(r.maxX) > absf(r.minX) else r.minX + 0.2
	var oz: float = r.maxZ - 0.2 if absf(r.maxZ) > absf(r.minZ) else r.minZ + 0.2
	P.box(c.x, C.CEIL - 0.05, c.z, 2.4, 0.08, 2.4, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
	W.lightSources.append({"f": f, "x": c.x, "y": f * C.H + C.CEIL - 0.6, "z": c.z, "color": Mat.col(ctx.style.fix), "intensity": 30, "distance": 22, "on": false, "power": true})
	var e: Array
	if g.ring == 0:
		# a raised stone dais, three steps up all round, the palm on top
		for st in [[4.5, 0.25], [3.7, 0.5], [2.9, 0.75]]:
			var hw: float = st[0]; var top: float = st[1]
			P.box(c.x, top / 2, c.z, hw * 2, top, hw * 2, M.stone, {"collide": false})
			walkC(P.collider(c.x - hw, c.x + hw, c.z - hw, c.z + hw, top, false))
		WP.planterTree(P, c.x, c.z, M, rng, true, 0.75)
		for bb in [[0, -5, true], [0, 5, true], [-5, 0, false], [5, 0, false]]: WP.bench(P, c.x + bb[0], c.z + bb[1], M, bb[2])
		e = CORNER_NEONS[(g.q + f) % CORNER_NEONS.size()]
	else:
		# food kiosk against the outer corner, tables around it
		e = KIOSK_NEONS[(g.q + f) % KIOSK_NEONS.size()]
		var kx := ox - signf(ox) * 2.2
		var kz: float = c.z
		P.box(kx, 0.55, kz, 1.4, 1.1, 5, M.counter, {"opaque": "low"})
		P.box(kx + signf(ox) * 1.0, 1.6, kz, 0.6, 3.2, 5, M.wallDark)
		for t in [[-6, -5], [-6, 5], [-2, -5.5], [-2, 5.5], [-9, 0]]: WP.cafeTable(P, c.x + t[0] * signf(ox), c.z + t[1], M, rng)
		WP.planterTree(P, c.x - signf(ox) * 6, c.z - signf(oz) * 8, M, rng, true)
		var nm: String = e[0]
		if nm.contains("Hot Dog") or nm.contains("Kebab") or nm.contains("Burger") or nm.contains("Noodle"):
			var fp := {"x": kx - signf(ox) * 1.6, "z": kz}
			W.foodSpots.append({"f": f, "x": fp.x, "z": fp.z, "name": nm, "left": 1})
			W.meatStores.append({"f": f, "name": nm, "counter": {"x": kx, "y": 1.12, "z": kz + 1.2}})
	var name: String = e[0]
	var color: int = e[1]
	var icon: String = e[2]
	var ns := neonSign(rng, f, name, color, {"w": 6, "h": 1.5, "icon": icon, "lazy": true})
	var fl: bool = rng.next() < 0.3
	neonFlick(ns, fl)
	var mesh: MeshInstance3D = ns.mesh
	mesh.position = Vector3(ox, 3.4, c.z); mesh.rotation.y = -PI / 2 if ox > 0 else PI / 2; B.add(mesh)
	W.neonMats.append({"mat": ns.mat, "f": f, "flicker": fl})
	W.lightSources.append({"f": f, "x": ox - signf(ox) * 2, "y": f * C.H + 3.4, "z": c.z, "color": Mat.col(color), "intensity": 7, "distance": 11, "on": true})
	B.wanderPoints.append({"x": c.x + 6, "z": c.z + 6}); B.wanderPoints.append({"x": c.x - 6 if oz > 0 else c.x + 6, "z": c.z - 6})

## The glass passage from an inner corner plaza to the outer ring: moonlight through one long
## window, planters, a row of hanging lamps (dead).
static func buildLink(ctx: Dictionary, l: Dictionary) -> void:
	var W: Dictionary = ctx.W
	var B: FloorBuilder = ctx.B
	var f: int = ctx.f
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var P := Frame.new(B)
	var r: Dictionary = l.rect
	var cx: float = (r.minX + r.maxX) / 2
	var cz: float = (r.minZ + r.maxZ) / 2
	var along: bool = absf(l.axis[0]) > 0.5
	for t in [-7, 0, 7]:
		var x: float = cx + t if along else cx
		var z: float = cz if along else cz + t
		if t != 0: WP.planterTree(P, x + (0.0 if along else 3.2), z + (3.2 if along else 0.0), M, rng)
		P.box(x, C.CEIL - 0.9, z, 0.5, 0.5, 0.5, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
		P.box(x, C.CEIL - 0.35, z, 0.03, 0.7, 0.03, M.frame, {"collide": false, "ceil": true, "cast": false})
		W.lightSources.append({"f": f, "x": x, "y": f * C.H + C.CEIL - 1.2, "z": z, "color": Mat.col(ctx.style.fix), "intensity": 18, "distance": 14, "on": false, "power": true})
	WP.bench(P, cx, cz, M, along)
	W.lightSources.append({"f": f, "x": cx, "y": f * C.H + 3.5, "z": cz, "color": Mat.col(0x6f8cff), "intensity": 5, "distance": 16, "on": true})
	W.litZones.append({"f": f, "x": cx, "z": cz, "r": 3})
	B.wanderPoints.append({"x": cx + (6 if along else 0), "z": cz + (0 if along else 6)})

# ---- department stores (and the big spaces that take their place on some floors) --------------
# Built in the anchor's own frame: x' 0..24 across the front, z' 0..63 into the store.
const DEPT_NAMES := [["COSMETICS", "PERFUMERY", "ACCESSORIES"], ["WOMEN", "MEN", "SHOES"], ["TV & AUDIO", "COMPUTERS", "GAMING"],
	["LIVING", "BEDROOM", "LIGHTING"], ["BEAUTY", "SPA", "FRAGRANCE"], ["FITNESS", "OUTDOOR", "TEAM SPORTS"], ["TOYS", "KIDS", "GAMES"]]
## H2.clear(x, z, pad = 1.5) from the JS
static func _clear(H2: Dictionary, x: float, z: float, pad: float = 1.5) -> bool:
	return WP.clearOfRamps(H2.f, H2.A.pt(x, z), pad)

static func buildAnchor(ctx: Dictionary, a: Dictionary) -> void:
	var W: Dictionary = ctx.W
	var B: FloorBuilder = ctx.B
	var f: int = ctx.f
	var lv: int = ctx.lv
	var M: Dictionary = ctx.M
	var rng = ctx.rng
	var CEIL := C.CEIL
	var wf: Dictionary = C.WINGS[a.wing]
	var ox: float = a.x0 if a.side > 0 else a.x1
	var oz: float = C.COR if a.side > 0 else -C.COR
	var pp := C.rotPt(wf.rot, ox, oz)
	var A := Frame.new(B, wf.ox + pp[0], wf.oz + pp[1], (wf.rot + (0 if a.side > 0 else 2)) % 4)
	var type := C.anchorType(f, a.k)
	var Wd := 24.0
	var D := C.ANCHOR_D
	# walls: sides and back full height, front with three tall openings
	for x in [0.15, Wd - 0.15]: A.box(x, CEIL / 2, D / 2, 0.3, CEIL, D, M.wallL[lv])
	A.box(Wd / 2, CEIL / 2, D - 0.15, Wd, CEIL, 0.3, M.wallL[lv])
	var gaps := [[2, 7], [9.5, 14.5], [17, 22]]
	var gx := 0.3
	for g in gaps:
		A.box((gx + g[0]) / 2, CEIL / 2, 0.15, g[0] - gx, CEIL, 0.3, M.wallDark); gx = g[1]
	A.box((gx + Wd - 0.3) / 2, CEIL / 2, 0.15, Wd - 0.3 - gx, CEIL, 0.3, M.wallDark)
	for g in gaps: A.box((g[0] + g[1]) / 2, (4.6 + CEIL) / 2, 0.15, g[1] - g[0], CEIL - 4.6, 0.3, M.wallDark, {"collide": false})
	var brand: String = {"cinema": "Starlight Cinemas", "arcade": "Pixel Palace" if f == C.TOP else "Game On Arcade", "foodhall": "The Food Hall", "market": "Fresh Mart", "dept": C.ANCHOR_BRANDS[a.k]}[type]
	var bcol: int = {"cinema": 0xff3fa4, "arcade": 0x3fd8ff, "foodhall": 0xffcc55, "market": 0x9cff8a, "dept": [0xffd27a, 0xff3fa4, 0x3fd8ff, 0xffb36b, 0xa070ff, 0x9cff8a, 0xff6a3d, 0x8ff0ff][a.k]}[type]
	var so := {"w": 14, "h": 2.2, "lazy": true}
	if type == "cinema": so.icon = "star"
	elif type == "arcade": so.icon = "bolt"
	elif type == "foodhall": so.icon = "fork"
	var sg := neonSign(rng, f, brand, bcol, so)
	var fl: bool = rng.next() < 0.3
	neonFlick(sg, fl)
	sg.mesh.position = Vector3(Wd / 2, 5.65, -0.05); sg.mesh.rotation.y = PI; A.add(sg.mesh, true)
	W.neonMats.append({"mat": sg.mat, "f": f, "flicker": fl})
	W.lightSources.append(_at(A.pt(Wd / 2, -3), {"f": f, "y": f * C.H + 5, "color": Mat.col(bcol), "intensity": 10, "distance": 14, "on": true}))
	# power lights, a couple of display lights left on, one dying tube
	var z := 8.0
	while z < (16.0 if type == "cinema" else D):
		for x in [6, 18]:
			A.box(x, CEIL - 0.05, z, 2.4, 0.08, 0.6, M.fixtures[f], {"collide": false, "ceil": true, "cast": false})
			W.lightSources.append(_at(A.pt(x, z), {"f": f, "y": f * C.H + CEIL - 0.6, "color": Mat.col(ctx.style.fix), "intensity": 28, "distance": 22, "on": false, "power": true}))
		z += 13
	if type != "cinema":
		var mat := Mat.basic({"color": 0xe8f0ff, "toneMapped": false})
		var tz: float = 20 + rng.next() * 30
		var tx := 6.0 if rng.next() < 0.5 else 18.0
		A.box(tx, CEIL - 0.1, tz, 2.2, 0.06, 0.3, mat, {"collide": false, "ceil": true, "cast": false})
		W.lightSources.append(_at(A.pt(tx, tz), {"f": f, "y": f * C.H + CEIL - 0.7, "color": Mat.col(0xe0ecff), "intensity": 14, "distance": 15, "on": true, "flicker": "dying" if rng.next() < 0.5 else "strobe", "signMat": mat}))
	var H2 := {"A": A, "W": W, "B": B, "f": f, "lv": lv, "M": M, "rng": rng, "Wd": Wd, "D": D}
	# columns
	if type != "cinema":
		for cz in [16, 30, 52]:
			for x in [7, 17]:
				if _clear(H2, x, cz, 0.8): A.box(x, CEIL / 2, cz, 0.8, CEIL, 0.8, M.pillar)
	for wp in [[12, 6], [4, 26], [20, 26], [4, 56], [20, 56], [12, 58]]: A.wander(wp[0], wp[1])
	var cpt := A.pt(12, 8)
	var store := {"f": f, "cx": 0, "s": a.side, "counter": {"x": cpt.x, "z": cpt.z, "y": 1.12}, "spots": [A.pt(5, 20), A.pt(19, 40), A.pt(12, 55)], "name": brand, "k": a.k}
	if type == "cinema": cinemaInside(H2, store)
	elif type == "arcade": arcadeInside(H2, store)
	elif type == "foodhall": foodHallInside(H2, store)
	elif type == "market": marketInside(H2, store)
	else: deptInside(H2, a, store)
	W.openStores.append(store)

## hanging department sign
static func hangSign(A, x: float, z: float, text: String, ry: float = PI) -> void:
	for r in [ry, ry + PI]: WP.plainSign(A, x, 4.6, z + (-0.03 if r == ry else 0.03), r, text, "#e8dcc0", 4.2, 0.7)

## A shop mannequin on a small plinth, facing the store front.
static func mannequin(A, x: float, z: float, M: Dictionary, rng) -> void:
	A.box(x, 0.05, z, 0.62, 0.1, 0.62, M.frame, {"opaque": false})
	WP.mannequin(A, x, z, 0.1, PI, rng.next())

static func _cpt(p: Dictionary, y: float) -> Dictionary:
	return {"x": p.x, "z": p.z, "y": y}

static func deptInside(H2: Dictionary, a: Dictionary, store: Dictionary) -> void:
	var A: Frame = H2.A
	var M: Dictionary = H2.M
	var rng = H2.rng
	var lv: int = H2.lv
	var D: float = H2.D
	var W: Dictionary = H2.W
	var f: int = H2.f
	var names: Array = DEPT_NAMES[lv]
	hangSign(A, 12, 10, names[0]); hangSign(A, 12, 30, names[1]); hangSign(A, 12, 54, names[2])
	# the front hall: a ring of glass counters around a display under a spotlight
	for q in [[5, 7, 5, 0.8], [19, 7, 5, 0.8], [5, 12, 0.8, 4], [19, 12, 0.8, 4]]:
		A.box(q[0], 0.5, q[1], q[2], 1.0, q[3], M.counter, {"opaque": "low"})
		A.box(q[0], 1.05, q[1], q[2], 0.1, q[3], M.glass, {"collide": false})
	for i in 6: mannequin(A, 10 + (i % 3) * 2, 11 + (i / 3) * 1.8, M, rng)
	W.lightSources.append(_at(A.pt(12, 12), {"f": f, "y": f * C.H + 4.5, "color": Mat.col(0xffe2b8), "intensity": 7, "distance": 9, "on": true}))
	# sections down both sides; around the escalator the middle stays open
	var z := 18.0
	while z < D - 4:
		for side in [0, 1]:
			var x0 := 15.5 if side else 1.5
			if not _clear(H2, x0 + 3.5, z, 2.2): continue
			var k: int = (lv + int(floor(z / 9)) + side) % 4
			if lv == 2: # electronics: display tables with screens, a TV wall on the side walls
				A.box(x0 + 3.5, 0.45, z, 5, 0.9, 1.4, M.kiosk, {"opaque": "low"})
				for j in 3: A.box(x0 + 1.8 + j * 1.7, 1.2, z, 1.2, 0.7, 0.05, M.screen, {"collide": false})
			elif lv == 3: # furniture: sofas, beds, lamps on rugs
				A.box(x0 + 3.5, 0.01, z, 6, 0.02, 3.6, M.rug[(k + side) % M.rug.size()], {"collide": false, "cast": false})
				if k % 2: A.box(x0 + 3.5, 0.3, z, 3.2, 0.6, 2.0, M.sofa[k % M.sofa.size()], {"opaque": "low"})
				else: WP.sofa(A, x0 + 3.5, z, M, rng, -PI / 2 if side else PI / 2)
			elif k == 0 or lv == 1: # clothing racks
				for dz in [-1, 1]:
					A.box(x0 + 3.5, 1.4, z + dz, 5.5, 0.04, 0.04, M.steel, {"collide": false})
					for j in 9: A.box(x0 + 1 + j * 0.62, 0.95, z + dz, 0.08, 0.9, 0.5, M.products[(j + k) % M.products.size()], {"collide": false})
				A.collider(x0 + 0.7, x0 + 6.3, z - 1.3, z + 1.3, 1.5, "low")
				if rng.next() < 0.4: mannequin(A, x0 + 6.8, z, M, rng)
			elif k == 1: # shelving
				A.box(x0 + 3.5, 0.95, z, 5.5, 1.9, 0.9, M.shelf)
				for sd in [-1, 1]:
					for y in [0.5, 1.1, 1.6]: A.box(x0 + 3.5, y, z + sd * 0.47, 5.2, 0.28, 0.05, M.products[(k + int(floor(y * 3))) % M.products.size()], {"collide": false, "cast": false})
			else: # display table
				A.box(x0 + 3.5, 0.4, z, 3.5, 0.8, 1.8, M.wood, {"opaque": "low"})
				for j in 5: A.box(x0 + 2 + j * 0.75, 0.9, z + (0.3 if j % 2 else -0.3), 0.4, 0.2, 0.5, M.products[(j + k) % M.products.size()], {"collide": false})
		z += 4.5
	if lv == 2:
		for x in [0.32, 23.68]: # TV wall
			var tz := 20.0
			while tz < 50:
				for y in [1.2, 2.3]:
					var h: float = snappedf(0.55 + rng.next() * 0.1, 0.02)    # steps too small to see,
					var l: float = snappedf(0.25 + rng.next() * 0.25, 0.025)  # few enough to share
					var fl: bool = rng.next() < 0.3
					var mat := World.glowMat(_hsl(h, 0.3, l), fl)
					A.box(x, y, tz, 0.04, 1.0, 1.9, mat, {"collide": false, "cast": false})
					if fl: W.neonMats.append({"mat": mat, "f": f, "flicker": true})
				tz += 2.2
	# fitting rooms at the back
	for i in 5:
		var x := 2 + i * 2.2
		A.box(x - 1.05, 1.1, D - 2.2, 0.06, 2.2, 3.4, M.wood)
		A.box(x, 1.2, D - 3.9, 2.0, 2.0, 0.03, M.fabric, {"collide": false})
	A.box(11.95, 1.1, D - 2.2, 0.06, 2.2, 3.4, M.wood)
	A.collider(1, 12, D - 3.9, D - 0.5, 2.2, true)
	store.counter = _cpt(A.pt(5, 7), 1.12)
	# a mezzanine gallery down the right-hand side, over the racks, with a stair up from the front hall
	var B: FloorBuilder = H2.B
	var MZ := 3.3
	var mz0 := 18.2
	var posts := []
	for pz in [26, 34, 42, 50, 58]: posts.append([15.7, pz])
	mezzanine(A, B, M, {"x0": 15.5, "x1": 23.7, "z0": mz0, "z1": D - 0.3}, MZ, {
		"rails": [[15.5, mz0, 23.7, mz0], [15.5, mz0 + 2.1, 15.5, D - 0.3]],
		"posts": posts,
		"stair": {"ax": "x", "a0": 10.4, "a1": 15.5, "c0": mz0 + 0.05, "c1": mz0 + 2.05},
		"floorMat": M.wood, "stairMat": M.pillar,
	})
	hangSign(A, 19.6, mz0 + 0.4, "MEZZANINE · " + ["JEWELLERY", "DESIGNER", "HOME CINEMA", "ART & DECOR", "SALON", "SNEAKERS", "BOOKS"][lv])
	z = mz0 + 5
	while z < D - 3:
		var k := int(floor(z)) % 3
		if k == 0: # glass display cases
			onDeck(A, MZ, 20.5, 0.5, z, 4.5, 1.0, 1.2, M.counter)
			onDeck(A, MZ, 20.5, 1.05, z, 4.5, 0.1, 1.2, M.glass, {"collide": false})
		elif k == 1: # a rack of coats
			onDeck(A, MZ, 20, 1.4, z, 5, 0.04, 0.04, M.steel, {"collide": false})
			for j in 8: onDeck(A, MZ, 17.8 + j * 0.62, 0.95, z, 0.08, 0.9, 0.5, M.products[(j + lv) % M.products.size()], {"collide": false})
			onDeck(A, MZ, 20, 0.6, z, 5.2, 1.2, 0.9, M.steel, {"visible": false}) # low enough for the lion to bound over
		else: # a sofa set on a rug
			onDeck(A, MZ, 20, 0.01, z, 5, 0.02, 3, M.rug[lv % M.rug.size()], {"collide": false})
			onDeck(A, MZ, 20.5, 0.25, z, 3, 0.5, 1.0, M.sofa[lv % M.sofa.size()])
		z += 6.5
	W.lightSources.append(_at(A.pt(20, 40), {"f": f, "y": f * C.H + MZ + 2.4, "color": Mat.col(0xffd8a8), "intensity": 6, "distance": 12, "on": true, "flicker": "dying" if rng.next() < 0.35 else false}))
	W.lightSources.append(_at(A.pt(19, 30), {"f": f, "y": f * C.H + 2.4, "color": Mat.col(0x9fb4ff), "intensity": 2.5, "distance": 8, "on": true}))
	B.wanderPoints.append(_cpt(A.pt(19.6, 40), MZ)); B.wanderPoints.append(_cpt(A.pt(19.6, 55), MZ))

static func marketInside(H2: Dictionary, store: Dictionary) -> void:
	var A: Frame = H2.A
	var M: Dictionary = H2.M
	var rng = H2.rng
	var D: float = H2.D
	var W: Dictionary = H2.W
	var f: int = H2.f
	# checkouts at the front
	var x := 3.0
	while x <= 21:
		A.box(x, 0.45, 5, 1.0, 0.9, 3.2, M.kiosk, {"opaque": "low"}); A.box(x, 0.92, 5.6, 0.8, 0.04, 1.6, M.frame, {"collide": false})
		x += 4.5
	for i in 5:
		var cx: float = 4 + rng.next() * 16
		var cz: float = 9 + rng.next() * 2
		cart(A, cx, cz, M, rng)
	# aisles of shelving
	for ax in [3.5, 8.5, 15.5, 20.5]:
		for zz in [[13, 33], [37, 55]]:
			var z0: float = zz[0]; var z1: float = zz[1]
			A.box(ax, 0.95, (z0 + z1) / 2, 1.0, 1.9, z1 - z0, M.shelf)
			for sd in [-1, 1]:
				for y in [0.5, 1.1, 1.6]: A.box(ax + sd * 0.52, y, (z0 + z1) / 2, 0.05, 0.28, z1 - z0 - 0.3, M.products[int(floor(rng.next() * M.products.size()))], {"collide": false, "cast": false})
	hangSign(A, 6, 20, "BAKERY"); hangSign(A, 18, 20, "DAIRY"); hangSign(A, 6, 45, "FROZEN"); hangSign(A, 18, 45, "PANTRY")
	# freezers along the back wall, glowing cold
	x = 2.0
	while x < 22:
		A.box(x, 1.0, D - 1.0, 2.3, 2.0, 1.2, M.steel)
		var fl: bool = rng.next() < 0.35
		var mat := World.glowMat(0x6ab8ff, fl)
		A.box(x, 1.1, D - 1.62, 2.0, 1.6, 0.02, mat, {"collide": false, "cast": false})
		W.neonMats.append({"mat": mat, "f": f, "flicker": fl})
		x += 2.5
	W.lightSources.append(_at(A.pt(8, D - 4), {"f": f, "y": f * C.H + 1.6, "color": Mat.col(0x6ab8ff), "intensity": 8, "distance": 12, "on": true, "flicker": "dying"}))
	# the butcher counter
	A.box(12, 0.6, D - 6.5, 6, 1.2, 1.0, M.steel, {"opaque": "low"})
	A.box(12, 1.25, D - 6.5, 5.8, 0.1, 0.9, M.glass, {"collide": false})
	WP.plainSign(A, 12, 3.2, D - 0.35, PI, "BUTCHER · FRESH MEAT", "#ff8a7a", 4.2, 0.6)
	var fp := A.pt(12, D - 8.2)
	var cp := A.pt(12, D - 6.4)
	W.foodSpots.append({"f": f, "x": fp.x, "z": fp.z, "name": "BUTCHER COUNTER", "left": 3})
	W.meatStores.append({"f": f, "name": "FRESH MART BUTCHER", "counter": {"x": cp.x, "y": 1.32, "z": cp.z}})
	store.counter = _cpt(A.pt(3, 5), 0.95)

static func foodHallInside(H2: Dictionary, store: Dictionary) -> void:
	var A: Frame = H2.A
	var M: Dictionary = H2.M
	var rng = H2.rng
	var D: float = H2.D
	var W: Dictionary = H2.W
	var f: int = H2.f
	var stalls := [["GRILL HOUSE", 0xff6a3d], ["RAMEN YA", 0xff3fa4], ["TACO LOCO", 0xffb36b], ["PIZZA FORNO", 0xffd27a], ["SUSHI TRAIN", 0x8ff0ff], ["BBQ PIT", 0xff8a3d], ["DUMPLING", 0x9cff8a], ["WAFFLE", 0xa070ff]]
	var i := 0
	var z := 10.0
	while z < D - 6:
		for side in [0, 1]:
			var st: Array = stalls[(i + f) % stalls.size()]; i += 1
			var name: String = st[0]
			var color: int = st[1]
			var x := 22.3 if side else 1.7
			A.box(x, 0.55, z, 1.4, 1.1, 8, M.counter, {"opaque": "low"})
			A.box(23.4 if side else 0.6, 2.4, z, 0.4, 4.8, 8, M.wallDark)
			var sg := neonSign(rng, f, name, color, {"w": 5.5, "h": 1.4, "lazy": true})
			var sfl: bool = rng.next() < 0.35
			neonFlick(sg, sfl)
			sg.mesh.position = Vector3(23.15 if side else 0.85, 3.9, z); sg.mesh.rotation.y = -PI / 2 if side else PI / 2; A.add(sg.mesh)
			W.neonMats.append({"mat": sg.mat, "f": f, "flicker": sfl})
			var lp := A.pt(20 if side else 4, z)
			var on: bool = rng.next() < 0.6
			var fl: bool = rng.next() < 0.3
			W.lightSources.append({"f": f, "x": lp.x, "y": f * C.H + 3, "z": lp.z, "color": Mat.col(color), "intensity": 7, "distance": 9, "on": on, "flicker": fl})
			if MEAT_RE.search(name) != null or name.contains("BBQ"):
				var fp := A.pt(20.3 if side else 3.7, z)
				var cp := A.pt(x, z + 2)
				W.foodSpots.append({"f": f, "x": fp.x, "z": fp.z, "name": name, "left": 2})
				W.meatStores.append({"f": f, "name": name, "counter": {"x": cp.x, "y": 1.12, "z": cp.z}})
		z += 13
	# split level: a raised seating terrace across the back, broad steps up from the hall
	var TT := 1.2
	var tz0 := 54.0   # back far enough for the escalator up (it lands at 34 + C.RUN)
	A.box(12, TT / 2, (tz0 + D - 0.3) / 2, 14.8, TT, D - 0.3 - tz0, M.stone, {"collide": false})
	A.floorPlane({"minX": 4.6, "maxX": 19.4, "minZ": tz0, "maxZ": D - 0.3}, M.wood, TT + 0.004, 3)
	walkC(A.collider(4.6, 19.4, tz0, D - 0.3, TT, false))
	stairs(A, M, "z", tz0 - 2.4, tz0, 7, 17, 0, TT, M.stone, false)
	for x in [5.8, 18.2]: WP.planterTree(A, x, tz0 + 0.8, M, rng, false, TT)
	for t in [[8, 56.5], [12, 56.5], [16, 56.5], [8, 60.2], [12, 60.2], [16, 60.2]]:
		var x: float = t[0]; var tz: float = t[1]
		A.box(x, TT + 0.74, tz, 1.0, 0.05, 1.0, M.wood, {"collide": false})
		A.box(x, TT + 0.37, tz, 0.1, 0.74, 0.1, M.steel, {"collide": false})
		for dx in [-0.8, 0.8]:
			if rng.next() < 0.8: A.box(x + dx, TT + 0.45, tz, 0.42, 0.9, 0.42, M.metal, {"collide": false})
		walkC(A.collider(x - 1.0, x + 1.0, tz - 0.6, tz + 0.6, TT + 0.8, false))
	W.lightSources.append(_at(A.pt(12, 58), {"f": f, "y": f * C.H + TT + 3.2, "color": Mat.col(0xffb36b), "intensity": 5, "distance": 11, "on": true, "flicker": "dying" if rng.next() < 0.4 else false}))
	# long communal tables
	z = 8.0
	while z < 47:
		if _clear(H2, 12, z, 2.5):
			A.box(12, 0.74, z, 8, 0.06, 1.2, M.wood, {"collide": false})
			for dz in [-0.95, 0.95]: A.box(12, 0.45, z + dz, 7.6, 0.08, 0.4, M.wood, {"collide": false})
			A.collider(8, 16, z - 1.2, z + 1.2, 0.8, "low")
		z += 5
	hangSign(A, 12, 4, "THE FOOD HALL · ALL DAY")
	store.counter = _cpt(A.pt(1.7, 12), 1.12)

## One big auditorium per cinema: a 17 m screen on the lobby side, stadium seating rising toward
## the back wall, each row a little higher than the one in front. Aisles down both sides and the
## middle, lit by dim step lights. No columns: the roof trusses span it.
static func cinemaInside(H2: Dictionary, store: Dictionary) -> void:
	var A: Frame = H2.A
	var M: Dictionary = H2.M
	var D: float = H2.D
	var W: Dictionary = H2.W
	var f: int = H2.f
	var Wd: float = H2.Wd
	var CEIL := C.CEIL
	var LZ := 16.0 # lobby depth
	# lobby: concessions, popcorn machine, posters, queue posts
	A.box(12, 0.55, 11, 14, 1.1, 1.0, M.counter, {"opaque": "low"})
	A.box(12, 2.7, 12.6, 14, 1.0, 0.1, M.wallDark, {"collide": false})
	WP.plainSign(A, 12, 2.7, 12.5, PI, "POPCORN · SODA · CANDY", "#ffcc55", 6, 0.7)
	var pop := Mat.basic({"color": 0xffd27a, "toneMapped": false})
	A.box(18, 1.5, 11, 1.0, 1.0, 0.8, pop, {"collide": false}); W.neonMats.append({"mat": pop, "f": f, "flicker": true})
	for q in [[0.35, 4, 0], [0.35, 8, 1], [23.65, 4, 2], [23.65, 8, 3]]:
		A.box(q[0], 2.4, q[1], 0.08, 3.0, 2.2, M.poster[q[2]], {"collide": false})
		A.box(q[0], 2.4, q[1], 0.05, 3.2, 2.4, neonMat(0xffd27a), {"collide": false, "cast": false})
	var x := 4.0
	while x <= 20:
		A.box(x, 0.5, 6.5, 0.12, 1.0, 0.12, M.brass, {"collide": false}); x += 2.4
	# the auditorium wall, doors at both front corners (you come in beside the screen)
	var doors := [[0.5, 2.7], [21.3, 23.5]]
	A.box((2.7 + 21.3) / 2, CEIL / 2, LZ, 21.3 - 2.7, CEIL, 0.3, M.wallDark)
	for d in doors: A.box((d[0] + d[1]) / 2, (2.8 + CEIL) / 2, LZ, d[1] - d[0], CEIL - 2.8, 0.3, M.wallDark, {"collide": false})
	A.collider(0.3, 0.5, LZ - 0.15, LZ + 0.15, CEIL, true); A.collider(23.5, 23.7, LZ - 0.15, LZ + 0.15, CEIL, true)
	WP.plainSign(A, 12, 3.6, LZ - 0.17, PI, "SCREEN " + str((int(store.k) + 1) / 2), "#ff6aa8", 3.2, 0.7)
	A.floorPlane({"minX": 0.3, "maxX": Wd - 0.3, "minZ": LZ + 0.15, "maxZ": D - 0.3}, M.carpet, 0.01, 2)
	# acoustic panels on the side walls
	var z := LZ + 3
	while z < D - 2:
		for px in [0.36, Wd - 0.36]: A.box(px, 4.2, z, 0.08, 2.6, 3.2, M.fabric, {"collide": false, "cast": false})
		z += 4
	# the screen, on a black masking wall: switched off, a pale grey sheet that only shows in a beam
	A.box(12, CEIL / 2, LZ + 0.35, 17.6, CEIL, 0.1, M.wallDark, {"collide": false})
	var mat := Mat.std({"color": 0x5a5e66, "roughness": 0.95})
	A.box(12, 3.65, LZ + 0.42, 17, 5.5, 0.04, mat, {"collide": false, "cast": false})
	# stadium seating: rows every 1.3 m, each a little higher than the last, more so toward the back
	var Z0 := 27.0
	var ROW := 1.3
	var N := int(floor((D - 0.3 - Z0) / ROW))
	var led := neonMat(0x3f6aff)
	for i in N:
		var z0 := Z0 + i * ROW
		var z1 := D - 0.3 if i == N - 1 else z0 + ROW
		var h := 0.09 * (i + 1) + 0.0016 * (i + 1) * (i + 1)
		A.box(12, h / 2, (z0 + z1) / 2, Wd - 0.6, h, z1 - z0, M.carpet, {"collide": false})
		walkC(A.collider(0.3, Wd - 0.3, z0, z1, h, false))
		# seats in two blocks, a seat back on each, aisles at the sides and in the middle
		var sz := z0 + 0.75
		for bl in [[2.0, 11.3], [12.7, 22.0]]:
			var x0: float = bl[0]; var x1: float = bl[1]
			A.box((x0 + x1) / 2, h + 0.23, sz, x1 - x0, 0.46, 0.55, M.seat, {"collide": false})
			A.box((x0 + x1) / 2, h + 0.62, sz + 0.3, x1 - x0, 0.75, 0.1, M.seat, {"collide": false})
			var ax := x0
			while ax <= x1 + 0.01:
				A.box(ax, h + 0.6, sz, 0.07, 0.12, 0.5, M.frame, {"collide": false, "cast": false}); ax += 0.62 # armrests
			walkC(A.collider(x0, x1, sz - 0.3, sz + 0.4, h + 0.95, false))
		for sx in [1.15, 12, 22.85]: A.box(sx, h + 0.03, z0 + 0.05, 0.3, 0.04, 0.06, led, {"collide": false, "cast": false}) # step lights
	# the front: a flat strip before the first row, exit signs by the doors, the projection booth window
	for d in doors:
		exitSign(A, (d[0] + d[1]) / 2, 3.1, LZ + 0.17, 0, M)
		# on the emergency battery: a faint green glow over each way out, all you see in the dark
		W.lightSources.append(_at(A.pt((d[0] + d[1]) / 2, LZ + 1.2), {"f": f, "y": f * C.H + 2.9, "color": Mat.col(0x6aff9a), "intensity": 4, "distance": 9, "on": true, "keep": true}))
	var booth := Mat.basic({"color": 0x2a3550, "toneMapped": false})
	A.box(12, CEIL - 0.7, D - 0.33, 2.4, 0.8, 0.04, booth, {"collide": false, "cast": false})
	W.lightSources.append(_at(A.pt(12, D - 3), {"f": f, "y": f * C.H + CEIL - 1.2, "color": Mat.col(0x5a6f9a), "intensity": 4, "distance": 14, "on": true, "flicker": "dying", "signMat": booth}))
	A.wander(12, LZ + 4); A.wander(1.15, Z0 + 10); A.wander(22.85, D - 6); A.wander(12, D - 8)
	store.counter = _cpt(A.pt(8, 11), 1.12)
	store.spots = [A.pt(4, 9), A.pt(20, 9), A.pt(12, LZ + 3)]

static func arcadeInside(H2: Dictionary, store: Dictionary) -> void:
	var A: Frame = H2.A
	var M: Dictionary = H2.M
	var rng = H2.rng
	var D: float = H2.D
	var W: Dictionary = H2.W
	var f: int = H2.f
	A.floorPlane({"minX": 0.3, "maxX": 23.7, "minZ": 0.3, "maxZ": D - 0.3}, M.carpetArcade, 0.01, 3)
	for x in [3, 21]: A.box(x, 0.012, D / 2, 0.08, 0.02, D - 4, neonMat(0xff3fa4), {"collide": false, "cast": false})
	# rows of cabinets, screens facing the aisles, attract modes still running
	for x in [1.0, 8.2, 15.8, 23.0]:
		var z := 6.0
		while z < D - 4:
			if not _clear(H2, x, z, 1.2) or rng.next() < 0.1:
				z += 1.3; continue
			var faceX := (1 if x < 4 else -1) if x < 12 else (-1 if x > 20 else 1)
			A.box(x, 0.95, z, 0.9, 1.9, 1.0, M.cabinet[int(floor(rng.next() * M.cabinet.size()))])
			var col := _hsl(snappedf(rng.next(), 1.0 / 24), 0.9, 0.55)   # 24 hues: enough variety, shareable
			var marquee: int = [0xff3fa4, 0x3fd8ff, 0xffd27a, 0x9cff8a][int(floor(rng.next() * 4))]
			var fl: bool = rng.next() < 0.35
			var mat := World.glowMat(col, fl)
			A.box(x + faceX * 0.46, 1.4, z, 0.02, 0.6, 0.75, mat, {"collide": false, "cast": false})
			A.box(x + faceX * 0.46, 1.85, z, 0.02, 0.18, 0.85, neonMat(marquee), {"collide": false, "cast": false})
			if fl: W.neonMats.append({"mat": mat, "f": f, "flicker": true})
			if rng.next() < 0.12: W.lightSources.append(_at(A.pt(x + faceX * 1.2, z), {"f": f, "y": f * C.H + 1.5, "color": col, "intensity": 3, "distance": 6, "on": true, "flicker": "strobe"}))
			z += 1.3
	# claw machines, air hockey, a dance machine
	for q in [[12, 8], [12, 56]]:
		var x: float = q[0]; var z: float = q[1]
		if not _clear(H2, x, z, 1.5): continue
		A.box(x, 0.5, z, 1.4, 1.0, 1.4, M.cabinet[0])
		A.box(x, 1.6, z, 1.3, 1.2, 1.3, M.glass, {"opaque": false})
		var m := Mat.basic({"color": 0x6a5a38, "toneMapped": false}); A.box(x, 2.25, z, 1.0, 0.04, 0.3, m, {"collide": false})
		W.neonMats.append({"mat": m, "f": f, "flicker": true})
	for z in [22, 30]:
		if _clear(H2, 12, z, 2):
			A.box(12, 0.45, z, 2.2, 0.9, 1.2, M.kiosk, {"opaque": "low"})
			A.box(12, 0.92, z, 2.0, 0.02, 1.0, neonMat(0x3fd8ff), {"collide": false, "cast": false})
	W.lightSources.append(_at(A.pt(12, 20), {"f": f, "y": f * C.H + 3, "color": Mat.col(0xa070ff), "intensity": 8, "distance": 16, "on": true, "flicker": "strobe"}))
	store.counter = _cpt(A.pt(12, 8), 1.12)
