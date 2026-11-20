extends Node
## Autoload "C": world layout constants, ported from src/config.js. Units are meters.
## Floor f sits at y = f * H. Rects are Dictionaries {minX, maxX, minZ, maxZ}; points {x, z}.
## Identifiers keep their JS names so the ported modules read like the originals.

const H := 9.0   # tall enough for the atrium palms (up to 8.25 m on their dais) under the ceiling
const FLOORS := 8
const ROOF := 8
const GROUND := 1
const TOP := FLOORS - 1
const FLOOR_SHORT := ["B1", "G", "1", "2", "3", "4", "5", "6", "R"]
const FLOOR_NAME := ["Parking B1", "Ground Floor", "Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6", "Roof"]
func levelOf(f: int) -> int: return f - GROUND

const SW := 12.0
const COR := 11.0
const DEPTH := 15.0
const SHOP_D := 12.0
const BACK := COR + DEPTH
const GAL_COR := 6.0
const GAL_DEPTH := 12.0
const STORE_CEIL := 5.0
const CEIL := H - 0.3

const PLAZA := 36.0
const WING_SLOTS := 12
const WING_END := PLAZA + WING_SLOTS * SW
const COURT_D := 44.0
const COURT_HW := 32.0
const EXT := WING_END + COURT_D
const XMIN := -EXT
const XMAX := EXT
const ZMIN := -EXT
const ZMAX := EXT

func rotPt(rot: int, x: float, z: float) -> Array:
	match ((rot % 4) + 4) % 4:
		0: return [x, z]
		1: return [-z, x]
		2: return [-x, -z]
		_: return [z, -x]

func R(minX: float, maxX: float, minZ: float, maxZ: float) -> Dictionary:
	return {"minX": minX, "maxX": maxX, "minZ": minZ, "maxZ": maxZ}

func rotRect(q: int, r: Dictionary) -> Dictionary:
	var p := rotPt(q, r.minX, r.minZ)
	var s := rotPt(q, r.maxX, r.maxZ)
	return R(minf(p[0], s[0]), maxf(p[0], s[0]), minf(p[1], s[1]), maxf(p[1], s[1]))

var WINGS := {
	"E": {"ox": PLAZA, "oz": 0.0, "rot": 0},
	"S": {"ox": 0.0, "oz": PLAZA, "rot": 1},
	"W": {"ox": -PLAZA, "oz": 0.0, "rot": 2},
	"N": {"ox": 0.0, "oz": -PLAZA, "rot": 3},
}
const WING_BY_ROT := ["E", "S", "W", "N"]
func wingPt(w: String, x: float, z: float) -> Dictionary:
	var W: Dictionary = WINGS[w]
	var p := rotPt(W.rot, x, z)
	return {"x": W.ox + p[0], "z": W.oz + p[1]}
func wingRect(w: String, x0: float, x1: float, z0: float, z1: float) -> Dictionary:
	var a := wingPt(w, x0, z0)
	var b := wingPt(w, x1, z1)
	return R(minf(a.x, b.x), maxf(a.x, b.x), minf(a.z, b.z), maxf(a.z, b.z))

const RING_SLOTS := [3, 8]
const GAL_SHAPE := [{"out": 4, "inn": 2}, {"out": 9, "inn": 7}]
## Each gallery: {q, ring, armA, armB, corner, cornerC, rects, passages}. arm.slots is keyed by side (-1/1).
var GALLERIES: Array = []
const LINK_SLOT := 4
var LINKS: Array = []

const ANCHOR_SLOT := 5
const ANCHOR_W := 2 * SW
const ANCHOR_D := 63.0
var ANCHORS: Array = []
func anchorPt(a: Dictionary, lx: float, ld: float) -> Dictionary:
	return wingPt(a.wing, a.x0 + lx if a.side > 0 else a.x1 - lx, a.side * (COR + ld))
const ANCHOR_BRANDS := ["HALVORSEN & SONS", "MAISON BLANC", "NORDHAUS", "GALERIE ÉTOILE", "BRISTOL & CO", "MERIDIAN", "THE EMPORIUM", "VALENTINE & GREY"]
func anchorType(f: int, k: int) -> String:
	if f == TOP: return "cinema" if k % 2 == 1 else ("arcade" if k == 0 else ("foodhall" if k == 6 else "dept"))
	if f == TOP - 1 and k == 5: return "arcade"
	if f == GROUND and k == 2: return "market"
	if f == GROUND and k == 6: return "foodhall"
	if f == GROUND + 3 and k == 4: return "foodhall"
	return "dept"

var FOOTPRINT: Array = []
var FOOTPRINT_KIND: Array = []
var PARK_FOOTPRINT: Array = []
func _inRects(rs: Array, x: float, z: float) -> bool:
	for r in rs:
		if x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ: return true
	return false
func inFootprint(x: float, z: float) -> bool: return _inRects(FOOTPRINT, x, z)
func inPark(x: float, z: float) -> bool: return _inRects(FOOTPRINT, x, z)
var COURTS: Dictionary = {}

var ATRIUM := R(-18, 18, -12, 12)
const CC := WING_END + COURT_D / 2.0
var WELLS: Array = [R(CC - 10, CC + 10, -9, 9), R(-CC - 10, -CC + 10, -9, 9), R(-9, 9, CC - 10, CC + 10), R(-9, 9, -CC - 10, -CC + 10)]
var VOIDS: Array = []
func voidsFor(f: int) -> Array:
	if f <= GROUND: return []
	var atrium: Array
	if f % 2 == 0:
		atrium = [R(ATRIUM.minX, ATRIUM.maxX, ATRIUM.minZ, -2.2), R(ATRIUM.minX, ATRIUM.maxX, 2.2, ATRIUM.maxZ)]
	else:
		atrium = [R(ATRIUM.minX, -2.2, ATRIUM.minZ, ATRIUM.maxZ), R(2.2, ATRIUM.maxX, ATRIUM.minZ, ATRIUM.maxZ)]
	return atrium + WELLS

const ESC_W := 1.1
const RUN := H * 1.732   # a 30° escalator, the usual pitch (15.6 m long; the court ones must end inside the court)
## Stopped escalators: {f, axis: "x"|"z", c, low, high, anchor?}
var RAMPS: Array = []

var ELEV := {
	"car": R(-2.8, 2.8, 12.6, 17.4),
	"door": {"minX": -1.4, "maxX": 1.4, "z": 17.7},
	"call": {"x": 0.0, "z": 19.5},
}
var SERVICE := {"wing": "E", "side": -1, "slot": WING_SLOTS - 1}
var LADDER: Dictionary = {}
var OPS_SLOT := {"wing": "W", "side": 1, "slot": 1}
const START_ANCHOR := 5   # a cinema: anchorType(TOP, k) is "cinema" for odd k
const START_TORCH_SLOT := ANCHOR_SLOT - 1   # the torch shop beside it, toward the atrium
var OPS: Dictionary = {}
var START: Dictionary = {}
var HELIPAD: Dictionary = {}
var ENTRANCE := {"x": -EXT + 1.6, "z": 0.0}
var CLIMB := {"x": EXT - 3.5, "z": 0.0}
func slotPt(S: Dictionary, lx: float, ld: float) -> Dictionary:
	return wingPt(S.wing, S.slot * SW + lx, S.side * (COR + ld))

func areaName(x: float, z: float, f: int = GROUND) -> String:
	if f == 0: return "the car park"
	if f == GROUND and outdoors(x, z):
		var c := maxf(absf(x), absf(z))
		return "the parking lots outside" if c < EXT else ("the park outside" if c < CITY.side0 else "the streets outside")
	if absf(x) <= PLAZA and absf(z) <= PLAZA: return "the Grand Atrium"
	for an in ANCHORS:
		if x >= an.rect.minX and x <= an.rect.maxX and z >= an.rect.minZ and z <= an.rect.maxZ \
				and (absf(x) > BACK - 14 or absf(z) > BACK - 14) and not (absf(x) < COR or absf(z) < COR):
			if f >= GROUND and f < FLOORS:
				var t := anchorType(f, an.k)
				return {"cinema": "the cinema", "arcade": "the arcade", "foodhall": "the food hall", "market": "the supermarket"}.get(t, ANCHOR_BRANDS[an.k])
			break
	var ax := absf(x) > absf(z)
	var d := absf(x) if ax else absf(z)
	var side := ("East" if x > 0 else "West") if ax else ("South" if z > 0 else "North")
	if absf(x) > BACK and absf(z) > BACK:
		return "the %s%s-%s gallery" % ["outer " if maxf(absf(x), absf(z)) > 112 else "", "North" if z < 0 else "South", "East" if x > 0 else "West"]
	return ("the %s Court" if d > WING_END else "the %s wing") % side

## LAYOUT[f][key] = store-front code string (index 0 is null: B1 has no stores).
var LAYOUT: Array = []

var LEVEL_STYLE := [
	{"floor": [168, 150, 128], "wall": 0x8c8278, "fix": 0xffe2b8, "decor": "market"},
	{"floor": [214, 210, 206], "wall": 0x9a96a0, "fix": 0xfff4f0, "decor": "fashion"},
	{"floor": [70, 76, 88], "wall": 0x4c5562, "fix": 0xd8f0ff, "decor": "tech"},
	{"floor": [150, 112, 78], "wall": 0x8a7a68, "fix": 0xffdcae, "decor": "home"},
	{"floor": [178, 196, 182], "wall": 0x8a9a8e, "fix": 0xeefff4, "decor": "wellness"},
	{"floor": [92, 120, 158], "wall": 0x6a7686, "fix": 0xf0f6ff, "decor": "sports"},
	{"floor": [158, 120, 102], "wall": 0x8e6e62, "fix": 0xffd6a8, "decor": "food"},
]
const TORCH_SHOPS := ["BRIGHT IDEAS", "TORCH & TRAIL", "NIGHT OWL OUTDOORS", "LUMEN GEAR", "BEACON SUPPLY", "TRAILHEAD", "FIREFLY TORCHES"]
const STORE_NAMES := [
	["BREW & BEAN", "OKRA GROCER", "POLAR ICE CREAM", "EMBER GRILL", "PRESSA CAFÉ", "SALT & CO", "NORI SUSHI", "GOLDEN CRUST", "PHARMA+", "LUMEN LAMPS", "BLOOM FLOWERS", "FRESCA", "MERCATO", "TEA HOUSE", "CHOCO LAB", "DAILY NEWS", "CORNER DELI", "OLIVE TREE", "BAKERY 7", "HONEY & OATS", "SPICE MARKET", "JUICE BAR", "GELATO MIO", "THE BUTCHER", "FISH MARKET", "CHEESE CAVE", "BAGEL BOX", "MATCHA", "WINE CELLAR", "FARM STAND", "NUT HOUSE", "CANDY CO", "SOUP KITCHEN", "CREPE CORNER", "FRUIT LAB", "COFFEE LAB", "ROAST HOUSE", "BIO MARKET", "TAPAS", "DUMPLING"],
	["ATLAS SPORTS", "NORTE SHOES", "MAISON LUNE", "TIDAL SWIM", "VELVET OPTICS", "GEMMA JEWELRY", "ROSA DENIM", "KIWI KIDS", "LINEN LANE", "STRIDE", "AURA BEAUTY", "NOIR", "COTTON & CO", "MODA 9", "SILK ROAD", "BOLT", "URBAN THREADS", "LACE & LEATHER", "VOGUE ST", "MINT", "PRISM", "ONYX", "BLUEBIRD", "FOOTWORK", "HAT TRICK", "SCARF CO", "DENIM DEPOT", "ATELIER", "TAILOR MADE", "SPORTLINE", "RUNWAY", "LUXE", "PEARL", "KIDS CORNER", "WOOL & WIND", "LEVEL UP", "SNEAKS", "BELLA", "GENTLEMEN", "SWIFT"],
	["PIXELHUT", "VOLT MOBILE", "ORBIT GAMES", "VINYL VAULT", "SOL BOOKS", "CAMERA OBSCURA", "BYTE REPAIR", "POST & PARCEL", "TRAVEL DESK", "SOUNDWAVE", "CHIP CITY", "PRINT SHOP", "NETCAFÉ", "GADGETRY", "MEGABYTE", "PHONE DOCTOR", "LENS & LIGHT", "DRONE ZONE", "HI-FI", "CODE CAFÉ", "QUANTUM", "PLUG IN", "SCREEN SHOP", "GAME VAULT", "COMIC BAY", "PRINT & COPY", "BANK 24", "OPTICAL", "WATCH WORKS", "KEY CUTTER", "LOCKSMITH", "TRAVEL CO", "INK & PAPER", "STUDIO 5", "RADIO SHACKLE", "CABLE CO", "MAKERSPACE", "ROBOTICS"],
	["TOY HARBOR", "FERRO TOOLS", "CASA NOVA", "LINENS & CO", "PAPER MOON", "PET PLANET", "HOBBY HALL", "GLOW LIGHTING", "KITCHEN ARTS", "GARDEN ROOM", "BRICK WORLD", "SLEEPWELL", "ART SUPPLY", "FRAME IT", "BED & BATH", "LAMP LIGHT", "RUG ROOM", "CLOCK SHOP", "POTTERY", "CHINA CABINET", "TOOL TIME", "PAINT POT", "BABY LAND", "PUZZLE PALACE", "KITE SHOP", "FURNI", "SOFA CITY", "CANDLE CO", "TILE & STONE", "PLANT HOUSE", "DOLL HOUSE", "TRAIN SET", "CRAFT CORNER", "AQUARIUM", "PET GROOM", "BIKE SHOP", "CAMPING", "OUTDOORS"],
	["AURA SPA", "GLOW BAR", "LUSH LEAF", "BELLA NAILS", "ZEN YOGA", "VITA PHARMA", "SCENT CO", "BARBER 1920", "LASH LAB", "SKIN DEEP", "HAIR STUDIO", "MINT DENTAL", "OPTIMA", "PURE OILS", "SALT CAVE", "BLOSSOM", "VELVET", "COCO SPA", "IRIS EYEWEAR", "TEA & HERB", "MASSAGE 9", "PERFUMERIE", "BEAUTY BOX", "NAIL ART", "BALANCE", "MOON SPA", "HAMMAM", "FRESH FACE"],
	["PEAK OUTDOORS", "SURF SHACK", "GOLF PRO", "TENNIS CLUB", "CLIMB CO", "RUNNER", "BIKE HUB", "SKATE PARK", "FIT GEAR", "TREK", "SNOW LINE", "ANGLER", "ARCHERY", "BOXING CLUB", "DIVE SHOP", "TEAM STORE", "GYM 24", "YOGA MATS", "HIKE & CO", "CAMP FIRE", "KAYAK", "SKI CHALET", "BALL ZONE", "MARATHON", "SUMMIT", "WAVE", "TRAIL", "ATHLETE"],
	["STARLIGHT CINEMA", "NOODLE BAR", "TACO LOCO", "BURGER BAY", "PIZZA FORNO", "ARCADE ZONE", "BUBBLE TEA", "SWEET SPOT", "WOK & ROLL", "GRILL HOUSE", "SALAD CO", "DONUT DEN", "KEBAB KING", "POPCORN", "SUSHI TRAIN", "CURRY HOUSE", "PHO NOW", "RAMEN YA", "FALAFEL", "STEAK HOUSE", "CREPES", "PANCAKE CO", "WAFFLE", "SMOOTHIE", "BOWLING", "LASER TAG", "VR ARENA", "KARAOKE", "PRETZEL", "HOT DOG", "CHICKEN SHACK", "GYRO", "POKE BOWL", "MILKSHAKE", "FROZEN YO", "BBQ PIT", "TEA ROOM", "CHURROS"],
]
const STORE_STYLE := ["shelves", "racks", "shelves", "shelves", "racks", "racks", "tables"]
const LIT_COLORS := [0xffb36b, 0xff3fa4, 0x3fd8ff, 0xa070ff, 0xffd27a, 0x8ff0ff, 0x9cff8a, 0xff6a3d]

# ---- the city around the mall -----------------------------------------------------------------
const PARK := 110.0
var CITY := {
	"side0": EXT + PARK, "road0": EXT + PARK + 7, "road1": EXT + PARK + 25,
	"blk0": EXT + PARK + 31, "blk1": EXT + PARK + 111,
	"oroad0": EXT + PARK + 116, "oroad1": EXT + PARK + 130,
	"lim": EXT + PARK + 135, "block": EXT + PARK + 139, "outer1": EXT + PARK + 196,
}
const CROSS := [-300.0, -150.0, 0.0, 150.0, 300.0]
const CROSS_HW := 11.0
const CROSS_RHW := 7.0
var CITY_EXT: float = EXT + PARK + 139 + 4
var EXITS := [
	{"x": EXT, "z": 0.0, "n": {"x": -1.0, "z": 0.0}, "t": {"x": 0.0, "z": 1.0}, "axis": "z", "w": 3.8, "name": "East"},
	{"x": 0.0, "z": EXT, "n": {"x": 0.0, "z": -1.0}, "t": {"x": 1.0, "z": 0.0}, "axis": "x", "w": 3.8, "name": "South"},
	{"x": 0.0, "z": -EXT, "n": {"x": 0.0, "z": 1.0}, "t": {"x": 1.0, "z": 0.0}, "axis": "x", "w": 3.8, "name": "North"},
]
## 1 m raster of the mall square: 1 = mall, 2 = outdoor grounds reachable from the street, 0 = enclosed courts.
const GN := int(EXT * 2)
var GROUNDS := PackedByteArray()

func _init() -> void:
	_build_galleries()
	_build_anchors()
	_build_footprint()
	_build_ramps()
	VOIDS = [ATRIUM] + WELLS
	var LX: float = wingPt("E", (WING_SLOTS - 1) * SW + 9.5, 0).x
	LADDER = {"x": LX, "z": -(BACK - 0.8), "spotZ": -(BACK - 2.3), "rect": R(LX - 0.7, LX + 0.7, -BACK, -(BACK - 1.2))}
	var a := slotPt(OPS_SLOT, 0, 0)
	var b := slotPt(OPS_SLOT, SW, DEPTH)
	OPS = {
		"f": GROUND + 2, "rect": R(minf(a.x, b.x), maxf(a.x, b.x), minf(a.z, b.z), maxf(a.z, b.z)),
		"console": slotPt(OPS_SLOT, 6, DEPTH - 2.1), "breaker": slotPt(OPS_SLOT, 0.9, 5),
		"door": slotPt(OPS_SLOT, 6, 0.6), "inside": slotPt(OPS_SLOT, 6, 5),
	}
	# you wake in the top-floor cinema on the West wing (anchor 5), on the flat strip before the front
	# row, facing the exit beside the screen nearest the torch shop
	var sa: Dictionary = ANCHORS[START_ANCHOR]
	var sp := anchorPt(sa, 12, 23)
	var door := anchorPt(sa, 1.6, 16.5)   # facing the exit by the screen on the torch-shop side
	START = {"f": TOP, "x": sp.x, "z": sp.z, "yaw": atan2(-(door.x - sp.x), -(door.z - sp.z))}
	var hp := wingPt("E", 50, 0)
	HELIPAD = {"x": hp.x, "z": hp.z, "r": 7.0}
	LAYOUT = _makeLayout()
	_build_grounds()
	_build_holes()

## HOLES[f]: where floor f has no slab under you: the atrium and court voids and the openings the
## escalators come up through (the same holes world.gd cuts out of the slab). Fall in and you drop
## to the floor below (player.gd).
var HOLES: Array = []
func _build_holes() -> void:
	for f in FLOORS + 1:
		var hs: Array = voidsFor(f) if f < ROOF else []
		for r in RAMPS:
			if r.f != f - 1: continue
			var a := minf(r.low, r.high)
			var b := maxf(r.low, r.high)
			var w := ESC_W + 0.15   # WB.rampRect
			hs.append(R(a, b, r.c - w, r.c + w) if r.axis == "x" else R(r.c - w, r.c + w, a, b))
		HOLES.append(hs)

func slabHole(f: int, x: float, z: float) -> bool:
	if f < 0 or f >= HOLES.size(): return false
	for h in HOLES[f]:
		if x > h.minX and x < h.maxX and z > h.minZ and z < h.maxZ: return true
	return false

func _build_galleries() -> void:
	for ring in [0, 1]:
		for q in [0, 1, 2, 3]:
			var slot: int = RING_SLOTS[ring]
			var GX: float = PLAZA + slot * SW + SW / 2.0
			var GA: float = GX + GAL_COR + GAL_DEPTH
			var out: int = GAL_SHAPE[ring].out
			var inn: int = GAL_SHAPE[ring].inn
			var fr := func(ox: float, oz: float, rot: int) -> Dictionary:
				var p := rotPt(q, ox, oz)
				return {"ox": p[0], "oz": p[1], "rot": (rot + q) % 4}
			var armA: Dictionary = fr.call(GX, -BACK, 3)
			armA.slots = {1: out, -1: inn}
			armA.len = out * SW + 10
			var armB: Dictionary = fr.call(BACK, -GX, 0)
			armB.slots = {-1: out, 1: inn}
			armB.len = out * SW
			var cc := rotPt(q, GX + 10, -(GX + 10))
			var rects := []
			for r in [
				R(GX - GAL_COR, GA, -(GX - GAL_COR + 2), -BACK),
				R(GX - GAL_COR - GAL_DEPTH, GX - GAL_COR, -(BACK + inn * SW), -BACK),
				R(BACK, GX - GAL_COR, -GA, -(GX - GAL_COR)),
				R(BACK, BACK + inn * SW, -(GX - GAL_COR), -(GX - GAL_COR - GAL_DEPTH)),
			]:
				rects.append(rotRect(q, r))
			GALLERIES.append({
				"q": q, "ring": ring, "armA": armA, "armB": armB,
				"corner": rotRect(q, R(GX - GAL_COR, GA, -GA, -(GX - GAL_COR + 2))),
				"cornerC": {"x": cc[0], "z": cc[1]},
				"rects": rects,
				"passages": [{"wing": WING_BY_ROT[q], "side": -1, "slot": slot}, {"wing": WING_BY_ROT[(q + 3) % 4], "side": 1, "slot": slot}],
			})
	for q in [0, 1, 2, 3]:
		var ax := rotPt(q, 1, 0)
		var bx := rotPt(q, 0, -1)
		LINKS.append({"q": q, "arm": "A", "rect": rotRect(q, R(96, 120, -86, -74)), "axis": ax})
		LINKS.append({"q": q, "arm": "B", "rect": rotRect(q, R(74, 86, -120, -96)), "axis": bx})

func _build_anchors() -> void:
	for w in ["E", "S", "W", "N"]:
		for s in [-1, 1]:
			var x0 := ANCHOR_SLOT * SW
			var x1 := x0 + ANCHOR_W
			ANCHORS.append({"k": ANCHORS.size(), "wing": w, "side": s, "x0": x0, "x1": x1,
				"rect": wingRect(w, x0, x1, s * COR, s * (COR + ANCHOR_D)), "back": wingRect(w, x0, x1, s * BACK, s * (COR + ANCHOR_D))})

func _build_footprint() -> void:
	var fp := [
		[R(-PLAZA, PLAZA, -PLAZA, PLAZA), "plaza"],
		[R(PLAZA, WING_END, -BACK, BACK), "wing"], [R(-WING_END, -PLAZA, -BACK, BACK), "wing"],
		[R(-BACK, BACK, PLAZA, WING_END), "wing"], [R(-BACK, BACK, -WING_END, -PLAZA), "wing"],
		[R(WING_END, EXT, -COURT_HW, COURT_HW), "court"], [R(-EXT, -WING_END, -COURT_HW, COURT_HW), "court"],
		[R(-COURT_HW, COURT_HW, WING_END, EXT), "court"], [R(-COURT_HW, COURT_HW, -EXT, -WING_END), "court"],
	]
	for g in GALLERIES:
		for r in g.rects: fp.append([r, "gallery"])
		fp.append([g.corner, "corner"])
	for a in ANCHORS: fp.append([a.back, "anchor"])
	for l in LINKS: fp.append([l.rect, "link"])
	for e in fp:
		FOOTPRINT.append(e[0]); FOOTPRINT_KIND.append(e[1])
	PARK_FOOTPRINT = FOOTPRINT
	COURTS = {
		"E": R(WING_END, EXT, -COURT_HW, COURT_HW), "W": R(-EXT, -WING_END, -COURT_HW, COURT_HW),
		"S": R(-COURT_HW, COURT_HW, WING_END, EXT), "N": R(-COURT_HW, COURT_HW, -EXT, -WING_END),
	}

func _build_ramps() -> void:
	for f in range(FLOORS - 1):
		var e := 1 if f % 2 == 0 else -1
		RAMPS.append({"f": f, "axis": "x", "c": -24.0, "low": 4.0 * e, "high": (4 + RUN) * e})
		RAMPS.append({"f": f, "axis": "z", "c": 26.0 * e, "low": -4.0 * e, "high": -(4 + RUN) * e})
		RAMPS.append({"f": f, "axis": "z", "c": CC, "low": 13.0 * e, "high": (13 + RUN) * e})
		RAMPS.append({"f": f, "axis": "z", "c": -CC, "low": -13.0 * e, "high": -(13 + RUN) * e})
		if f >= GROUND:
			for a in ANCHORS:
				if (f + a.k) % 2 != 0: continue
				var p := anchorPt(a, 12, 34)
				var q := anchorPt(a, 12, 34 + RUN)
				var ax := "x" if absf(q.x - p.x) > 1 else "z"
				RAMPS.append({"f": f, "axis": ax, "c": p.z if ax == "x" else p.x, "low": p.x if ax == "x" else p.z, "high": q.x if ax == "x" else q.z, "anchor": a.k})

func _makeLayout() -> Array:
	var seed := [90210]
	var rnd := func() -> float:
		seed[0] = (seed[0] * 1664525 + 1013904223) & 0xFFFFFFFF
		return float(seed[0]) / 4294967296.0
	var pickCode := func() -> String:
		var r: float = rnd.call()
		return "g" if r < 0.28 else ("w" if r < 0.5 else ("L" if r < 0.68 else ("O" if r < 0.86 else "P")))
	var out: Array = [null]
	var re_open := RegEx.create_from_string("[gwLOP]")
	for f in range(GROUND, FLOORS):
		var fl := {}
		var keys_order: Array = []
		for w in ["E", "W", "N", "S"]:
			for side in [-1, 1]:
				var a: Array = []
				for i in range(WING_SLOTS): a.append(pickCode.call())
				if w == SERVICE.wing and side == SERVICE.side: a[SERVICE.slot] = "S"
				if f == OPS.f and w == OPS_SLOT.wing and side == OPS_SLOT.side: a[OPS_SLOT.slot] = "C"
				for g in GALLERIES:
					for p in g.passages:
						if p.wing == w and p.side == side: a[p.slot] = "X"
				a[ANCHOR_SLOT] = "D"; a[ANCHOR_SLOT + 1] = "D"
				var restroomSide: bool = (w == "E" and side == -1) or (w == "W" and side == 1) or (w == "N" and side == 1) or (w == "S" and side == -1)
				a[10] = "R" if restroomSide else "B"
				if not (a[1] in ["S", "F", "C"]): a[1] = "B"
				var key := "%s%d" % [w, side]
				fl[key] = "".join(a); keys_order.append(key)
		for gi in GALLERIES.size():
			var g: Dictionary = GALLERIES[gi]
			for arm in ["A", "B"]:
				for side in [-1, 1]:
					var n: int = g["arm" + arm].slots[side]
					var a: Array = []
					for i in range(n): a.append(pickCode.call())
					if g.ring == 1 and side == (-1 if arm == "A" else 1): a[LINK_SLOT] = "X"
					var key := "G%d%s%d" % [gi, arm, side]
					fl[key] = "".join(a); keys_order.append(key)
		var keys: Array = []
		for k in keys_order:
			if re_open.search(fl[k]) != null: keys.append(k)
		var key: String = keys[int(floor(rnd.call() * keys.size()))]
		var row: String = fl[key]
		var idx := re_open.search(row).get_start()
		if f == TOP:
			# where you wake: the torch shop is the store right next door to the cinema, the first
			# shopfront you pass on the way out
			var sa: Dictionary = ANCHORS[START_ANCHOR]
			key = "%s%d" % [sa.wing, sa.side]; row = fl[key]; idx = START_TORCH_SLOT
		fl[key] = row.substr(0, idx) + "T" + row.substr(idx + 1)
		out.append(fl)
	return out

func _build_grounds() -> void:
	GROUNDS.resize(GN * GN)
	GROUNDS.fill(0)
	# mark the mall: cells whose centres fall in a footprint rect (same as testing inFootprint per cell)
	for r in FOOTPRINT:
		var i0 := maxi(0, int(ceil(r.minX + EXT - 0.5)))
		var i1 := mini(GN - 1, int(floor(r.maxX + EXT - 0.5)))
		var j0 := maxi(0, int(ceil(r.minZ + EXT - 0.5)))
		var j1 := mini(GN - 1, int(floor(r.maxZ + EXT - 0.5)))
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1): GROUNDS[j * GN + i] = 1
	var q := PackedInt32Array()
	for j in GN:
		for i in GN:
			var k := j * GN + i
			if GROUNDS[k] == 0 and (i == 0 or j == 0 or i == GN - 1 or j == GN - 1):
				GROUNDS[k] = 2; q.append(k)
	while q.size() > 0:
		var k: int = q[q.size() - 1]
		q.remove_at(q.size() - 1)
		var i := k % GN
		var j := k / GN
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var a: int = i + d[0]
			var b: int = j + d[1]
			if a < 0 or b < 0 or a >= GN or b >= GN: continue
			var n := b * GN + a
			if GROUNDS[n] == 0: GROUNDS[n] = 2; q.append(n)

func groundsAt(x: float, z: float) -> int:
	var i := int(floor(x + EXT))
	var j := int(floor(z + EXT))
	return -1 if (i < 0 or j < 0 or i >= GN or j >= GN) else GROUNDS[j * GN + i]
func outdoors(x: float, z: float) -> bool:
	var c := maxf(absf(x), absf(z))
	if c > CITY_EXT: return false
	if c >= EXT: return true
	return groundsAt(x, z) == 2
func inCourtyard(x: float, z: float) -> bool: return groundsAt(x, z) == 0
func walkGround(x: float, z: float) -> bool:
	var g := groundsAt(x, z)
	return g == 1 or g == 2 or (g == -1 and maxf(absf(x), absf(z)) <= CITY_EXT)
