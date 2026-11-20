class_name SaveGame
extends RefCounted
## Save and load a run (Godot version only). One slot, user://savegame.dat, written with
## FileAccess.store_var (binary, keeps ints, floats and vectors apart, never stores objects).
##
## The mall itself is built from a fixed seed, so a save only holds what play changes: the story
## state (main.G), you (place, view, battery, cans, fuses, meat), the lion (where it is, its
## hunger, anger, how fed it is, whether it knows about you, caged or loose), the ten puzzles (their
## values for this run and your progress in each), the pickups still lying around, the shutters
## you forced, the lit floors, the elevator, the kitchens it has eaten from, the meat you threw and
## the blood it left.
##
## You save from the pause screen. Not while climbing, riding an escalator or the elevator, during
## the helicopter finale, or while the lion is hunting you or close by (canSave says why).

static var path := "user://savegame.dat"   # tests point this elsewhere
const VERSION := 2   # 2: wake in the cinema, find a torch, cage on the power (older saves are ignored)

## Lion fields kept across a save: its moods and drives. Its moment-to-moment behaviour (path,
## state) starts over as a prowl from where it stood.
const LION_KEYS := ["hunger", "aggression", "sated", "knows", "allowRoof", "foodT", "huntT", "roarT", "rageS", "heading", "stamina", "lastSeen"]   # lastSeen: where it last had you (it hunts from memory)

static func exists() -> bool: return FileAccess.file_exists(path)

## The mall's door count, set by main once it is built: a save of a different build won't load.
static var doorCount := -1

## There is a save and it would load (B41: the menus offered one that didn't).
static func loadable() -> bool:
	var d = _read()
	return d != null and (doorCount < 0 or d.get("doorCount", -1) == doorCount)

## A short line about the save for the menus ("Level 2 · puzzle 3 of 10 · 12 min in"), or "".
static func describe() -> String:
	var d = _read()
	if d == null: return ""
	return d.get("label", "")

## "" when you can save now, else why not.
static func canSave(main) -> String:
	var G: Dictionary = main.G
	var p = main.player
	if G.step >= main.ST_SURVIVE: return "Not now. The helicopter is coming."
	if main.cut.active: return "Not now."
	if p.scripted or p.ramp != null or p.air: return "Not while you're climbing or on the move."
	if main.elev.state == "moving": return "Not while the elevator is moving."
	# a line or a sound still to come (main.later) is a closure and can't be saved: it would never
	# happen after the load (B57). A footstep or a clank (under SAVE_WAIT s) is not worth waiting for.
	if main.pendingStory(): return "Not yet. Give it a few seconds."
	var ln = main.lion
	if ln.cage != null and ln.cage.get("out", false): return "Not now. It's breaking out."   # B44
	if ln.cage == null:
		if ln.state in [Lion.ST.ALERT, Lion.ST.STALK, Lion.ST.CHARGE, Lion.ST.TIRED, Lion.ST.MENACE, Lion.ST.KILL, Lion.ST.FRENZY]:
			return "Not now. It's hunting you."
		if ln.floor == p.floor and ln.dist < 25: return "Not now. It's too close."
	return ""

# ---------------------------------------------------------------- snapshot
static func snapshot(main) -> Dictionary:
	var w: Dictionary = main.world
	var p = main.player
	var ln = main.lion
	var lion := {"caged": ln.cage != null and not ln.cage.get("out", false),"f": ln.floor, "x": ln.pos.x, "z": ln.pos.z}
	for k in LION_KEYS: lion[k] = ln.get(k)
	var picks: Array = []
	for q in main.pickups:
		if q.taken: continue
		var e := {"type": q.type, "f": q.f, "x": q.x, "z": q.z, "y": q.y - q.f * C.H - 0.1}
		if q.has("piece"): e.piece = q.piece
		picks.append(e)
	var broken: Array = []
	for i in w.doors.size():
		if w.doors[i].broken: broken.append(i)
	var meat: Array = []
	for m in main.thrownMeat:
		if m.get("landed", false) and not m.get("eaten", false): meat.append({"f": m.f, "x": m.x, "z": m.z})
	for pr in main.projectiles:   # still in the air: it lands where it was going (B44)
		if pr.get("meat", false): meat.append({"f": pr.f, "x": pr.end.x, "z": pr.end.z})
	var Pz = main.puzzles
	var floorName: String = C.FLOOR_NAME[p.floor] if p.floor < C.FLOOR_NAME.size() else "Roof"
	return {
		"version": VERSION,
		"doorCount": w.doors.size(),
		"label": "%s · %d of 10 puzzles · %d min in" % [floorName, Pz.count(), int(main.G.time / 60)],
		"savedAt": Time.get_datetime_string_from_system(false, true),
		"G": main.G.duplicate(true),
		"player": {"f": p.floor, "x": p.pos.x, "z": p.pos.z, "lift": p.lift, "yaw": p.yaw, "pitch": p.pitch, "crouching": p.crouching,
			"stamina": p.stamina, "flashlight": p.flashlight, "hasTorch": p.hasTorch, "hasNvg": p.hasNvg, "nvg": p.nvg, "battery": p.battery, "cans": p.cans, "fuses": p.fuses, "meat": p.meat, "hunger": p.hunger, "injured": p.injured},
		"lion": lion,
		"puzzles": {"solved": Pz.solved.duplicate(), "data": Pz.data.duplicate(true), "notesFound": Pz.notesFound.duplicate(),
			"noteFloors": Pz.noteFloors.duplicate(), "hasCard": Pz.hasCard, "hasFlare": Pz.hasFlare, "readPlaque": Pz.readPlaque,
			"readPoster": Pz.readPoster, "seen": Pz.seen.duplicate(), "hintLevel": Pz.hintLevel.duplicate(), "padLightsOn": Pz.padLightsOn},
		"pickups": picks,
		"brokenDoors": broken,
		"lockedDoors": range(w.lockDoors.size()).filter(func(i): return w.lockDoors[i].locked),
		"litFloors": w.litFloors.duplicate(),
		"elevFloor": main.elev.floor,
		"foodLeft": w.foodSpots.map(func(sp): return sp.left),
		"vendLeft": w.vendings.map(func(v): return v.left),
		"thrownMeat": meat,
		"remains": main._remainsData.duplicate(true),
		"blood": main._bloodData.duplicate(true),
	}

static func save(main) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_var(snapshot(main))
	f.close()
	return true

static func _read():
	if not exists(): return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return null
	var d = f.get_var(false)   # false: never decode objects
	f.close()
	if not (d is Dictionary) or d.get("version", 0) != VERSION: return null
	return d

## The save, if there is one and it fits this build of the mall; else null.
static func load_data(main):
	var d = _read()
	if d == null or d.get("doorCount", -1) != main.world.doors.size(): return null
	return d
