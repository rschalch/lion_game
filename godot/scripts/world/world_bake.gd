class_name WorldBake
extends RefCounted
## The mall, baked. World.buildWorld takes ~4 s at every launch, and with its fixed seeds it builds
## the same mall every time, so `make bake` builds it once (windowed, so the canvas textures are
## really drawn) and saves it to PATH: the node tree as a PackedScene, with the world dictionary on
## its root node as meta. Saving both in one file keeps every material shared between the meshes
## and the dictionary (main changes them at run time: neon, fixtures, lamps).
##
## The dictionary shares containers (a door is in W.doors and in its floor's doorSpecs, a door's
## collider is in its floor's colliders) and holds nodes, a callable and FloorBuilders, none of which
## a resource file keeps as they are, so it is encoded first (encode/decode below).
##
## loadOrBuild() uses the bake unless the generator changed since: SOURCES are hashed into
## HASH_PATH beside it, and a run from the project (not an export, where they can't be read)
## compares the hash.
## A stale or missing bake falls back to building, as before, and says to run `make bake`.

const PATH := "res://baked/mall.scn"
const HASH_PATH := "res://baked/mall.hash"   # sourceHash() at the bake
## What the world is built from: a change to any file here makes the bake stale.
const SOURCES := ["res://scripts/world", "res://scripts/core", "res://assets/models", "res://assets/fonts"]
## The callables the world dictionary may hold, by name (a Callable can't be saved).
static func _callables() -> Dictionary:
	return {"WP.applyDoor": WP.applyDoor}

# the markers of the encoding: one-key dictionaries
const REF := "\u0001ref"     # a container used in more than one place: its id in the table
const NODE := "\u0001node"   # a node: its path from the world root
const CALL := "\u0001call"   # a callable: its name in _callables()
const FB := "\u0001fb"       # a FloorBuilder: its fields
const SUB := "\u0001sub"     # a container with markers somewhere inside (the others are kept as they are)
const TAG := "\u0001id"      # (bake only) the id a dictionary was tagged with while counting

static var lastSource := ""   # "bake" or "build": what loadOrBuild did (for the log and tests)

# ============================================================================================ load
## The world dictionary, from the bake when it's fresh, else built (World.buildWorld).
static func loadOrBuild(scene: Node3D) -> Dictionary:
	var why := _stale()
	if why == "":
		var t0 := Time.get_ticks_msec()
		var W = _load(scene)
		if W != null:
			lastSource = "bake"
			print("mall loaded from %s in %d ms" % [PATH, Time.get_ticks_msec() - t0])
			return W
		why = "it didn't load"
	print("building the mall (%s: %s; `make bake` saves a new one)" % [PATH, why])
	lastSource = "build"
	return World.buildWorld(scene)

## "" when the bake can be used, else why not.
static func _stale() -> String:
	if not ResourceLoader.exists(PATH): return "no bake"
	if OS.has_feature("template"): return ""   # an export: the sources aren't there to compare
	# the hash is also in the bake, but reading it from there means loading the whole file
	if not FileAccess.file_exists(HASH_PATH): return "no hash beside it"
	return "" if FileAccess.get_file_as_string(HASH_PATH).strip_edges() == sourceHash() else "the world scripts or models changed since"

static func _load(scene: Node3D):
	var ps: PackedScene = load(PATH)
	if ps == null: return null
	var root: Node3D = ps.instantiate()
	if root == null: return null
	var data: Dictionary = root.get_meta("world")
	root.remove_meta("world")
	WP.mannequinSpots.clear()
	scene.add_child(root)
	var W: Dictionary = decode(data, root)
	WP.buildOutside(scene)   # the sky and the far lights: cheap, and outside the world root
	# the static state world building leaves behind that the game reads
	World.neonCache.clear()
	for k in data.neonCache: World.neonCache[k] = data.neonCache[k]
	Tex._neonPages.clear()
	for m in data.neonPages: Tex._neonPages.append(_Page.new(m))
	WP.mannequinSpots.append_array(W.get("mannequinSpots", []))
	W.erase("mannequinSpots")
	# every node with the low-geometry draw distance (FloorBuilder.Batch.build / finish)
	var stack: Array = [root]
	while stack.size():
		var n: Node = stack.pop_back()
		if n is GeometryInstance3D and (n as GeometryInstance3D).visibility_range_end == FloorBuilder.VIS_END: FloorBuilder.ranged.append(n)
		stack.append_array(n.get_children())
	return W

## What the game reads of a Tex.NeonAtlas page: its material.
class _Page:
	var mat: Material
	func _init(m: Material) -> void: mat = m

static func decode(data: Dictionary, root: Node) -> Dictionary:
	var table: Array = data.table
	var objs: Array = []
	objs.resize(table.size())
	# make every shared container first (they may refer to each other), then fill them
	for i in table.size():
		var e = table[i]
		if e is Array: objs[i] = Array([], e[1], e[2], e[3])
		elif e is Dictionary and e.has(FB): objs[i] = FloorBuilder.new(e[FB].f, null)
		else: objs[i] = {}
	var ctx := {"objs": objs, "root": root, "calls": _callables()}
	for i in table.size():
		var e = table[i]
		if e is Array:
			var a: Array = objs[i]
			for v in e[0]: a.append(_dec(v, ctx))
		elif e is Dictionary and e.has(FB): _fillFB(objs[i], e[FB], ctx)
		else:
			var d: Dictionary = objs[i]
			for k in e: d[k] = _dec(e[k], ctx)
	return _dec(data.world, ctx)

static func _dec(v, ctx: Dictionary):
	if v is Dictionary:
		if v.size() != 1: return v
		if v.has(SUB):
			var c = v[SUB]
			if c is Array and c.size() == 4 and c[0] is Array and c[1] is int:   # [items, type, class, script]
				var a := Array([], c[1], c[2], c[3])
				for x in c[0]: a.append(_dec(x, ctx))
				return a
			var d := {}
			for k in c: d[k] = _dec(c[k], ctx)
			return d
		if v.has(REF): return ctx.objs[v[REF]]
		if v.has(NODE): return ctx.root.get_node(v[NODE])
		if v.has(CALL): return ctx.calls[v[CALL]]
		if v.has(FB):
			var b := FloorBuilder.new(v[FB].f, null)
			_fillFB(b, v[FB], ctx)
			return b
	return v

static func _fillFB(b: FloorBuilder, e: Dictionary, ctx: Dictionary) -> void:
	for k in e:
		if k != "f": b.set(k, _dec(e[k], ctx))

# ============================================================================================ bake
## Builds the world under a new node in `parent`, waits for its textures, and saves it. Run it
## windowed: headless, the textures stay one-colour placeholders. Returns OK or an error.
static func bake(parent: Node, path := PATH) -> int:
	var scene := Node3D.new(); scene.name = "BakeScene"
	parent.add_child(scene)
	var t0 := Time.get_ticks_msec()
	WP.mannequinSpots.clear()
	var W := World.buildWorld(scene)
	print("built in %d ms" % (Time.get_ticks_msec() - t0))
	await Tex.finalize()
	if DisplayServer.get_name() == "headless": push_warning("baking headless: the textures are placeholders")
	var root: Node3D = W.root
	W.mannequinSpots = WP.mannequinSpots.duplicate()
	var enc := Encoder.new(root)
	var data := enc.run(W)
	if enc.errors.size():
		for e in enc.errors.slice(0, 20): push_error("bake: " + e)
		return FAILED
	var neonPages: Array = []
	for pg in Tex._neonPages: neonPages.append(pg.mat)
	data.neonPages = neonPages
	data.neonCache = World.neonCache.duplicate()
	# the merged-geometry metas hold Geo objects (not resources): only needed while building
	var stack: Array = [root]
	var n := 0
	while stack.size():
		var x: Node = stack.pop_back(); n += 1
		if x.has_meta("geo"): x.remove_meta("geo")
		if x != root: x.owner = root
		stack.append_array(x.get_children())
	root.set_meta("world", data)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err != OK: push_error("bake: pack failed %d" % err); return err
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	# compressed: 80 MB instead of 334 (mostly vertex data), for ~0.2 s more to load
	err = ResourceSaver.save(ps, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK: push_error("bake: save failed %d" % err); return err
	var hf := FileAccess.open(path.get_basename() + ".hash", FileAccess.WRITE)
	hf.store_string(sourceHash()); hf.close()
	var size := FileAccess.open(path, FileAccess.READ).get_length()
	print("baked %d nodes, %d shared containers into %s (%.1f MB)" % [n, data.table.size(), path, size / 1048576.0])
	scene.queue_free()
	return OK

## MD5 over every file in SOURCES (names and contents).
static func sourceHash() -> String:
	var files: Array = []
	for d in SOURCES: _listFiles(d, files)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for f in files:
		ctx.update(f.to_utf8_buffer())
		ctx.update(FileAccess.get_md5(f).to_utf8_buffer())
	return ctx.finish().hex_encode()

static func _listFiles(dir: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null: return
	for f in da.get_files(): out.append(dir.path_join(f))
	for d in da.get_directories(): _listFiles(dir.path_join(d), out)

## Turns the world dictionary into something a resource file keeps as it is (see the top).
class Encoder:
	var root: Node
	var errors: Array = []
	var count := {}      # id -> uses
	var objs: Array = [] # id -> container
	var impure := {}     # id -> bool
	var table: Array = []
	var tableId := {}    # id -> table index
	var _arrTags := {}   # (typed arrays can't take the tag) id -> array, compared with is_same

	func _init(r: Node) -> void: root = r

	func run(W: Dictionary) -> Dictionary:
		_count(W)
		for i in objs.size(): _impure(i)
		var w = _emit(W)
		return {"world": w, "table": table}

	## The container's id, tagging it the first time (-1 for a new one: the caller tags it).
	func _idOf(v) -> int:
		if v is Dictionary: return v.get(TAG, -1)
		if v is Array:
			if v.size() and v[-1] is _Tag: return v[-1].id
			for id in _arrTags:
				if is_same(_arrTags[id], v): return id
			return -1
		if v is FloorBuilder: return v.get_meta("bakeId", -1)
		return -1

	func _tag(v) -> int:
		var id := objs.size()
		objs.append(v); count[id] = 1
		if v is Dictionary: v[TAG] = id
		elif v is Array:
			if v.is_typed(): _arrTags[id] = v
			else: v.append(_Tag.new(id))
		else: (v as Object).set_meta("bakeId", id)
		return id

	func _items(v) -> Array:
		if v is Array: return v.slice(0, v.size() - 1) if (v.size() and v[-1] is _Tag) else v
		if v is Dictionary:
			var out := []
			for k in v:
				if k is String and k == TAG: continue
				out.append(v[k])
			return out
		var fb: FloorBuilder = v
		return [fb.group, fb.ceilGroup, fb.colliders, fb.navBlocks, fb.wanderPoints, fb.decks, fb.doorSpecs]

	func _count(v) -> void:
		if not (v is Dictionary or v is Array or v is FloorBuilder): return
		var id := _idOf(v)
		if id >= 0: count[id] += 1; return
		id = _tag(v)
		if v is Dictionary:
			if v.is_typed(): errors.append("a typed dictionary")
			for k in v:
				if typeof(k) in [TYPE_DICTIONARY, TYPE_ARRAY, TYPE_OBJECT, TYPE_CALLABLE]: errors.append("a key that is %s" % type_string(typeof(k)))
		for x in _items(v): _count(x)

	## Whether the container needs decoding: it is shared, or has a marker somewhere inside.
	func _impure(id: int) -> bool:
		if impure.has(id): return impure[id]
		impure[id] = true   # (a cycle is shared, so impure anyway)
		var v = objs[id]
		var r: bool = count[id] > 1 or v is FloorBuilder
		if not r:
			for x in _items(v):
				if _leafImpure(x): r = true; break
		impure[id] = r
		return r

	func _leafImpure(x) -> bool:
		if x is Dictionary or x is Array or x is FloorBuilder: return _impure(_idOf(x))
		return x is Node or x is Callable or (x is Object and not (x is Resource))

	func _emit(v):
		if v is Dictionary or v is Array or v is FloorBuilder:
			var id := _idOf(v)
			if count[id] > 1:
				if not tableId.has(id):
					tableId[id] = table.size(); table.append(null)
					table[tableId[id]] = _body(v, true)
				return {REF: tableId[id]}
			if v is FloorBuilder: return _body(v, false)
			if not impure[id]: return _plain(v)
			return {SUB: _body(v, false)}
		if v is Node:
			if v != root and not root.is_ancestor_of(v): errors.append("a node outside the world root: %s" % v); return null
			return {NODE: root.get_path_to(v)}
		if v is Callable:
			for name in WorldBake._callables():
				if WorldBake._callables()[name] == v: return {CALL: name}
			errors.append("an unknown callable %s" % v); return null
		if v is Object and v != null and not (v is Resource): errors.append("an object %s" % v); return null
		if fingerprint and v is Resource: return _resId(v)
		return v

	## (bake_test) Resources by the order they're first met, not by instance: two encodings match
	## when the values and the sharing of containers and materials match.
	var fingerprint := false
	var _res := {}
	func _resId(r: Resource) -> String:
		if not _res.has(r): _res[r] = _res.size()
		return "%s#%d" % [r.get_class(), _res[r]]

	## A shared container's table entry / an impure container's contents.
	func _body(v, shared: bool):
		if v is FloorBuilder:
			var fb: FloorBuilder = v
			var e := {"f": fb.f}
			for k in ["group", "ceilGroup", "colliders", "navBlocks", "wanderPoints", "decks", "doorSpecs"]: e[k] = _emit(fb.get(k))
			return {FB: e}
		if v is Array:
			var items := []
			for x in _items(v): items.append(_emit(x))
			return [items, v.get_typed_builtin(), v.get_typed_class_name(), v.get_typed_script()]
		var d := {}
		for k in v:
			if k is String and k == TAG: continue
			d[k] = _emit(v[k])
		if not shared and d.size() == 1 and d.keys()[0] is String and d.keys()[0].begins_with("\u0001"): errors.append("a key like a marker")
		return d

	## A container with nothing to encode inside: a clean copy (without the tags).
	func _plain(v):
		if v is Array:
			var a := [] if fingerprint else Array([], v.get_typed_builtin(), v.get_typed_class_name(), v.get_typed_script())
			for x in _items(v): a.append(_plainLeaf(x))
			return a
		var d := {}
		for k in v:
			if k is String and k == TAG: continue
			d[k] = _plainLeaf(v[k])
		return d

	func _plainLeaf(x):
		if x is Dictionary or x is Array: return _plain(x)
		if fingerprint and x is Resource: return _resId(x)
		return x

class _Tag:
	var id: int
	func _init(i: int) -> void: id = i
