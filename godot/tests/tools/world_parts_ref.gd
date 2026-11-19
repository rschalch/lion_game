extends RefCounted
## Prints the numbers that a node run of the JS version prints for the same calls (fresh rngs).
## JS reference (three 0.160, canvas stubbed), all matched exactly:
##   PARK colliders 3659 wander 194 lights 692 zones 114 rng 0.967
##   PARK c100 {minX 71.7, maxX 72, minZ 49.85, maxZ 72.15, top 6.7, opaque true}
##   PARK c3000 {minX -125.55, maxX -121.25, minZ 86.5, maxZ 88.3, top 0.97, opaque "low"}
##   PARK flick (dying strobe true) 36 40 19
##   ROOF colliders 166 wander 120 rng 0.314
##   ESC f1 colliders 42 nav 13 links 60 {x -202, y 0, z -13}
##   COURT 94/31 90/29 109/29 lights 810 neon 15 food 5 fount 3 rng 0.156
func run(root: Node, _args):
	var T = load("res://tests/world_parts_test.gd").new()
	var world := Node3D.new(); root.add_child(world)
	var M: Dictionary = T._mats()
	var W: Dictionary = T._W(world)
	var rng := Mulberry.new(20261112)
	WP.buildParking(W, M, rng, WB.footprintEdges(C.inPark))
	var B: FloorBuilder = W.floors[0]
	var r := func(v): return snappedf(v, 0.001)
	print("PARK colliders ", B.colliders.size(), " wander ", B.wanderPoints.size(), " lights ", W.lightSources.size(), " zones ", W.litZones.size(), " rng ", r.call(rng.next()))
	print("PARK c100 ", B.colliders[100], " c3000 ", B.colliders[3000] if B.colliders.size() > 3000 else null)
	var fl: Array = W.lightSources
	print("PARK flick ", fl.filter(func(l): return l.get("flicker") is String and l.flicker == "dying").size(), " ", fl.filter(func(l): return l.get("flicker") is String and l.flicker == "strobe").size(), " ", fl.filter(func(l): return l.get("flicker") is bool and l.flicker).size())
	var rng2 := Mulberry.new(5)
	WP.buildRoof(W, M, rng2, WB.footprintEdges())
	var R: FloorBuilder = W.floors[C.ROOF]
	print("ROOF colliders ", R.colliders.size(), " wander ", R.wanderPoints.size(), " rng ", r.call(rng2.next()))
	WP.buildEscalators(W, M); WP.buildElevator(W, M); WP.buildLinks(W)
	print("ESC f1 colliders ", W.floors[1].colliders.size(), " nav ", W.floors[1].navBlocks.size(), " links ", W.links.size(), " ", W.links[3].pts[1])
	var rng3 := Mulberry.new(9)
	for f in [C.GROUND, 3, C.TOP]:
		var Bf: FloorBuilder = W.floors[f]
		WP.buildPlaza(W, Frame.new(Bf), Bf, f, M, rng3)
		for wk in C.WINGS:
			var wf: Dictionary = C.WINGS[wk]
			WP.buildCourt(W, Frame.new(Bf, wf.ox, wf.oz, wf.rot), Bf, f, wk, M, rng3, null, null)
	WP.buildStage(W, W.floors[C.GROUND], M, rng3)
	var cw := []
	for f in [C.GROUND, 3, C.TOP]: cw.append("%d/%d" % [W.floors[f].colliders.size(), W.floors[f].wanderPoints.size()])
	print("COURT ", " ".join(cw), " lights ", W.lightSources.size(), " neon ", W.neonMats.size(), " food ", W.foodSpots.size(), " fount ", W.fountains.size(), " rng ", r.call(rng3.next()))
	return 0
