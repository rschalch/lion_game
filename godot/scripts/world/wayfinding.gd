class_name Wayfinding
extends RefCounted
## Hanging direction signs (Godot version only; the browser game has none). Only at the main
## intersection: one double-sided panel at the mouth of each wing where it meets the Grand Atrium,
## on every shopping floor. A header with the floor and the area ("LEVEL 2 · WEST WING") and, on
## each face, where that direction leads.
## They're backlit (unshaded) so they stay readable in the dark, like emergency-powered signage.

const WING_NAME := {"E": "EAST", "W": "WEST", "N": "NORTH", "S": "SOUTH"}
const WING_BY_ROT := ["E", "S", "W", "N"]
const CORNER_NAME := ["NORTH-EAST", "SOUTH-EAST", "SOUTH-WEST", "NORTH-WEST"]
## Distance along a wing from the atrium: just inside the wing mouth (centre-line decor starts at 14).
const WING_SIGNS := [3.0]
const Y := 4.6            # centre height (bottom edge ~3.8 m: clear of the player and the lion)

static func build(W: Dictionary) -> void:
	var frameMat := Mat.std({"color": 0x1c2026, "roughness": 0.6, "metalness": 0.4})
	var mats := {}
	for f in range(C.GROUND, C.FLOORS):
		var B: FloorBuilder = W.floors[f]
		var fname: String = C.FLOOR_NAME[f].to_upper()
		for wk in C.WINGS:
			var wf: Dictionary = C.WINGS[wk]
			var F := Frame.new(B, wf.ox, wf.oz, wf.rot)
			var header := "%s · %s WING" % [fname, WING_NAME[wk]]
			for x in WING_SIGNS:
				var outLines := [["up", _courtLine(f, wk)]]
				if f == C.GROUND and wk == "W": outLines.append(["up", "MAIN ENTRANCE"])
				if f == C.TOP and wk == C.SERVICE.wing: outLines.append(["up", "ROOF ACCESS · SERVICE"])
				var inLines := [["up", "GRAND ATRIUM · ELEVATOR · ESCALATORS"]]
				if f == C.OPS.f and wk == C.OPS_SLOT.wing:
					for e in [[outLines, 1.0], [inLines, -1.0]]:
						var d = _arrow(F, x, e[1], C.OPS.door)
						if d != null: e[0].append([d, "OPERATIONS · SECURITY"])
				_panel(F, x, 0.0, 6.0, header, outLines, inLines, frameMat, mats)

static func _courtLine(f: int, wk: String) -> String:
	var s := "%s COURT" % WING_NAME[wk]
	if wk == "E" or wk == "W": s += " · ESCALATORS"   # the court escalators run through every floor
	return s

## Direction of a target for someone reading the face at local x that is seen walking along
## +x (sense 1) or -x (sense -1). null when the target is behind them.
static func _arrow(F: Frame, x: float, sense: float, target: Dictionary):
	var p := F.pt(x, 0)
	var fw := F.dir(sense, 0)
	var rx: float = target.x - p.x
	var rz: float = target.z - p.z
	var ahead: float = rx * fw.x + rz * fw.z
	var side: float = rx * -fw.z + rz * fw.x       # + = to the right (right = forward x up)
	if ahead < -2.0: return null
	if ahead < 20.0 and absf(side) > ahead * 0.6: return "right" if side > 0 else "left"
	return "up"

## A double-sided panel across the corridor at local (x, z), hung from the ceiling.
## outLines face someone walking along +x (away from the atrium), inLines someone walking back.
static func _panel(F: Frame, x: float, z: float, w: float, header: String, outLines: Array, inLines: Array, frameMat: Material, mats: Dictionary) -> void:
	var h := w * Tex.WAY_H / Tex.WAY_W
	F.box(x, Y, z, 0.12, h + 0.12, w + 0.12, frameMat, {"collide": false, "cast": false, "ceil": true})
	for dz in [-w * 0.35, w * 0.35]:
		F.box(x, (Y + h / 2 + C.CEIL) / 2, z + dz, 0.04, C.CEIL - Y - h / 2, 0.04, frameMat, {"collide": false, "cast": false, "ceil": true})
	for e in [[outLines, -PI / 2, -0.065], [inLines, PI / 2, 0.065]]:
		var key := header + str(e[0])
		if not mats.has(key):
			mats[key] = Mat.basic({"map": Tex.wayfindingTexture(header, e[0]), "color": 0xc4c4c4})
		var m := Geo.mesh_node(Geo.plane(w, h), mats[key])
		m.position = Vector3(x + e[2], Y, z)
		m.rotation.y = e[1]
		F.add(m, true)
