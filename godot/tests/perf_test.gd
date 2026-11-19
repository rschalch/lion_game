extends RefCounted
## Performance bench (headless, CPU only): build time, per-frame script cost by part, the hitch
## when a door opens, scene counts (mesh instances, unique materials, triangles near the player),
## and memory across a restart. Prints numbers; fails only on errors.
var main

func _ms(t0: int) -> float: return (Time.get_ticks_usec() - t0) / 1000.0

## Triangles in a mesh of any kind: only an ArrayMesh has surface_get_array_index_len (a
## CylinderMesh and the other primitives don't).
static func _tris(m: Mesh) -> int:
	if m is ArrayMesh:
		var n := 0
		for s in m.get_surface_count():
			var il: int = m.surface_get_array_index_len(s)
			n += (il if il > 0 else m.surface_get_array_len(s)) / 3
		return n
	return m.get_faces().size() / 3

func _counts(root: Node, _pf: int) -> Dictionary:
	var mi := 0
	var vis := 0
	var mats := {}
	var tris := 0
	var stack: Array[Node] = [root]
	while stack.size():
		var n: Node = stack.pop_back()
		if n is Node3D and not (n as Node3D).visible: continue
		for c in n.get_children(): stack.append(c)
		if n is MeshInstance3D and n.mesh:
			mi += 1
			tris += _tris(n.mesh)
			if n.material_override: mats[n.material_override] = true
			else:
				for s in n.mesh.get_surface_count():
					var m = n.get_surface_override_material(s)
					if m == null: m = n.mesh.surface_get_material(s)
					if m: mats[m] = true
		elif n is MultiMeshInstance3D:
			mi += 1
			var mm: MultiMesh = n.multimesh
			if mm and mm.mesh: tris += _tris(mm.mesh) * mm.visible_instance_count if mm.visible_instance_count >= 0 else _tris(mm.mesh) * mm.instance_count
	return {"meshes": mi, "materials": mats.size(), "tris": tris}

func _load(root: Node) -> float:
	var t0 := Time.get_ticks_usec()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	return _ms(t0)

func run(root: Node, _args: Array):
	var tLoad := _load(root)
	for i in 3: await root.get_tree().process_frame
	print("PERF load %.0f ms" % tLoad)
	main.hud.onStart.call(); main.input.onLockChange = func(_l): pass
	main.G.phase = "playing"
	main.endPrologue()
	main.lion.reset({"f": C.GROUND + 4, "x": 60.0, "z": 0.0})
	main.player.reset({"f": C.GROUND + 1, "x": 120.0, "z": 0.0, "yaw": PI / 2})
	for i in 10: main.update(1.0 / 60); main.input.endFrame()
	var c := _counts(main, main.player.floor)
	print("PERF visible meshes %d, materials %d, triangles %.2f M (player on floor %d)" % [c.meshes, c.materials, c.tris / 1e6, main.player.floor])
	var parts := {
		"update": func(): main.update(1.0 / 60); main.input.endFrame(),
		"env": func(): main.computeEnv(),
		"interact": func(): main.currentInteraction(),
		"decor": func(): main.updateDecor(1.0 / 60),
		"doors": func(): main.updateDoors(1.0 / 60, null),
		"pool": func(): main.pool.update(1.0 / 60, main.player.pos.x, main.player.pos.y + 1.5, main.player.pos.z, main.player.floor, main.world.litFloors),
		"lion": func(): main.lion.update(1.0 / 60, main.player, main.computeEnv()),
		"rig": func(): main.rig.update(main.player, 1.0 / 60),
	}
	for k in parts:
		var t0 := Time.get_ticks_usec()
		for i in 120: parts[k].call()
		print("PERF frame %-9s %.3f ms" % [k, _ms(t0) / 120.0])
	# third person
	main.rig.setMode("third")
	var t3 := Time.get_ticks_usec()
	for i in 60: main.rig.update(main.player, 1.0 / 60)
	print("PERF frame rig3rd    %.3f ms" % (_ms(t3) / 60.0))
	main.rig.setMode("first")
	# fountains on (ground floor lights)
	main.world.litFloors[C.GROUND] = true
	main.player.reset({"f": C.GROUND, "x": 0.0, "z": 0.0, "yaw": 0.0})
	main.updateDecor(1.0 / 60)
	var tf := Time.get_ticks_usec()
	for i in 60: main.updateDecor(1.0 / 60)
	print("PERF frame decor+fountains %.3f ms" % (_ms(tf) / 60.0))
	main.world.litFloors[C.GROUND] = false
	# door hitch: break a shutter on the ground floor and one on L2, then the next lion search
	for f in [C.GROUND, C.GROUND + 2]:
		var ds: Array = main.world.doors.filter(func(d): return d.type == "shutter" and not d.broken and d.f == f)
		var nav: NavGrid = main.navs[f]
		nav.findPath(10, 6, 40, 6)   # warm
		if f == C.GROUND: nav.findPath(0, 300, 200, 300)
		var t0 := Time.get_ticks_usec()
		main.breakDoor(ds[0])
		var tb := _ms(t0)
		t0 = Time.get_ticks_usec()
		nav.findPath(10, 6, 40, 6)
		var ts := _ms(t0)
		var to := 0.0
		if f == C.GROUND:
			t0 = Time.get_ticks_usec()
			nav.findPath(0, 300, 200, 300)
			to = _ms(t0)
		print("PERF door f%d: rebuild %.1f ms, next search %.1f ms, outdoor search %.1f ms" % [f, tb, ts, to])
	# memory across a restart
	var m0 := OS.get_static_memory_usage() / 1048576.0
	main.queue_free()
	await root.get_tree().process_frame
	var tRe := _load(root)
	for i in 3: await root.get_tree().process_frame
	var m1 := OS.get_static_memory_usage() / 1048576.0
	print("PERF restart %.0f ms, static memory %.0f MB -> %.0f MB" % [tRe, m0, m1])
	return 0
