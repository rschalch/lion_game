extends RefCounted
## Core sanity: config layout, PRNG, builder. Prints JSON lines to compare with the JS version.
func run(root, _args):
	var r := Mulberry.new(20261112)
	var s := []
	for i in 5: s.append(snappedf(r.next(), 0.000001))
	print("MUL ", s)
	print("LAYOUT1 ", C.LAYOUT[1]["E-1"], " ", C.LAYOUT[1]["G3B1"], " ", C.LAYOUT[7]["N1"])
	print("RAMPS ", C.RAMPS.size(), " GALS ", C.GALLERIES.size(), " FP ", C.FOOTPRINT.size())
	print("START ", C.START, " OPS ", C.OPS.console)
	var cnt := [0, 0, 0]
	for v in C.GROUNDS: cnt[v] += 1
	print("GROUNDS ", cnt)
	var t := Time.get_ticks_msec()
	var edges := WB.footprintEdges()
	print("EDGES ", edges.size(), " in ", Time.get_ticks_msec() - t, " ms")
	var n3 := Node3D.new(); root.add_child(n3)
	var B := FloorBuilder.new(1, n3)
	var m := Mat.std({"color": 0x8c8780, "roughness": 0.9})
	t = Time.get_ticks_msec()
	for i in 20000: B.box(randf() * 400 - 200, 1, randf() * 400 - 200, 1, 2, 1, m)
	B.finish()
	print("20k boxes in ", Time.get_ticks_msec() - t, " ms, nodes ", B.group.get_child_count())
	var cs := ColliderSet.new(B.colliders)
	t = Time.get_ticks_msec()
	var p := Vector3(10, 0, 10)
	for i in 1000: p = Phys.resolveCircle(Vector3(randf() * 400 - 200, 0, randf() * 400 - 200), 0.35, cs)
	print("1000 resolves in ", Time.get_ticks_msec() - t, " ms")
	return 0
