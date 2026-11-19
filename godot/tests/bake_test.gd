extends RefCounted
## The baked mall (WorldBake, `make bake`) against a freshly built one: the same world dictionary
## (values, shared containers, shared materials), the same nodes, the same draw-distance list,
## and the materials still shared between the dictionary and the meshes.
## Skipped (passes) when the bake is missing or stale: the game builds the mall then, as before.
##   make test-bake
var fails := 0
## auto names (@Node3D@678) count up with every node made: not the same from run to run
var _autoName := RegEx.create_from_string("@(\\w+)@\\d+")

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func run(root: Node, _args: Array):
	var why := WorldBake._stale()
	if why != "":
		print("SKIP the bake can't be used (%s): run `make bake`" % why)
		print("BAKE TEST OK")
		return 0
	# built
	FloorBuilder.ranged.clear()
	var sa := Node3D.new(); root.add_child(sa)
	var t0 := Time.get_ticks_msec()
	var A := World.buildWorld(sa)
	var tBuild := Time.get_ticks_msec() - t0
	var rangedA := FloorBuilder.ranged.size()
	var neonA := World.neonCache.size(); var pagesA := Tex._neonPages.size()
	var spotsA := WP.mannequinSpots.duplicate()
	var nSpots := spotsA.size()   # (encoding tags the arrays it meets: count before)
	var sigA := _nodes(A.root)
	A.mannequinSpots = spotsA
	var encA := _encode(A)
	sa.free()
	# baked
	FloorBuilder.ranged.clear()
	var sb := Node3D.new(); root.add_child(sb)
	t0 = Time.get_ticks_msec()
	var B: Dictionary = WorldBake.loadOrBuild(sb)
	var tLoad := Time.get_ticks_msec() - t0
	check(WorldBake.lastSource == "bake", "the bake was used")
	print("built in %d ms, loaded in %d ms" % [tBuild, tLoad])
	check(FloorBuilder.ranged.size() == rangedA, "the same draw-distance nodes (%d / %d)" % [FloorBuilder.ranged.size(), rangedA])
	check(World.neonCache.size() == neonA and Tex._neonPages.size() == pagesA, "the neon materials the blackout dims (%d+%d / %d+%d)" % [World.neonCache.size(), Tex._neonPages.size(), neonA, pagesA])
	check(WP.mannequinSpots.size() == nSpots, "the mannequin spots (%d / %d)" % [WP.mannequinSpots.size(), nSpots])
	var sigB := _nodes(B.root)
	check(sigA == sigB, "the same nodes: %s" % _diff(sigA, sigB))
	B.mannequinSpots = WP.mannequinSpots
	# the materials of the dictionary are those on the meshes (one file keeps them shared)
	var used := _meshMats(B.root)
	var fx: Material = B.M.fixtures[C.GROUND + 1]
	check(used.has(fx), "a floor's fixture material is the one on its meshes")
	check(used.has(B.M.ceilings[C.GROUND + 1]), "and its ceiling material")
	var neonOnMesh := 0
	for n in B.neonMats: if used.has(n.mat): neonOnMesh += 1
	check(neonOnMesh == B.neonMats.size(), "every neon material is the one on its sign (%d / %d)" % [neonOnMesh, B.neonMats.size()])
	# a door shared between W.doors and its floor's list, and its collider with the floor's colliders
	var d: Dictionary = B.doors[0]
	var fb: FloorBuilder = B.floors[d.f]
	check(fb.doorSpecs.any(func(x): return is_same(x, d)), "a door is the same dictionary in W.doors and in its floor's doorSpecs")
	var encB := _encode(B)
	check(encA.errors == 0 and encB.errors == 0, "both encode")
	check(encA.text == encB.text, "the same world dictionary (values, sharing, materials): %d / %d chars%s" % [encA.text.length(), encB.text.length(), _firstDiff(encA.text, encB.text)])
	sb.free()
	print("BAKE TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 1 if fails else 0

func _encode(W: Dictionary) -> Dictionary:
	var e := WorldBake.Encoder.new(W.root)
	e.fingerprint = true
	var out := e.run(W)
	return {"text": _autoName.sub(var_to_str(out), "@$1@", true), "errors": e.errors.size()}

## Node count per class and per named path depth: {class: n} plus the first levels' names.
func _nodes(r: Node) -> Dictionary:
	var by := {}
	var stack: Array = [r]
	while stack.size():
		var n: Node = stack.pop_back()
		var k := n.get_class()
		if n is MeshInstance3D and n.mesh: k += ":%d" % n.mesh.get_surface_count()
		by[k] = by.get(k, 0) + 1
		stack.append_array(n.get_children())
	var top := []
	for c in r.get_children(): top.append(_autoName.sub(str(c.name), "@$1@", true) + "/%d" % c.get_child_count())
	by["top"] = top
	return by

func _diff(a: Dictionary, b: Dictionary) -> String:
	var out := []
	for k in a: if a[k] != b.get(k): out.append("%s %s/%s" % [k, a[k], b.get(k)])
	for k in b: if not a.has(k): out.append("%s -/%s" % [k, b[k]])
	return "%d classes" % a.size() if out.is_empty() else ", ".join(out.slice(0, 6))

func _firstDiff(a: String, b: String) -> String:
	if a == b: return ""
	var i := 0
	while i < mini(a.length(), b.length()) and a[i] == b[i]: i += 1
	return "; first difference at %d: …%s… vs …%s…" % [i, a.substr(maxi(0, i - 80), 160), b.substr(maxi(0, i - 80), 160)]

func _meshMats(r: Node) -> Dictionary:
	var out := {}
	var stack: Array = [r]
	while stack.size():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is GeometryInstance3D and n.material_override: out[n.material_override] = true
		if n is MeshInstance3D and n.mesh:
			for i in n.mesh.get_surface_count():
				var m = n.mesh.surface_get_material(i)
				if m: out[m] = true
		if n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
			for i in n.multimesh.mesh.get_surface_count():
				var m = n.multimesh.mesh.surface_get_material(i)
				if m: out[m] = true
	return out
