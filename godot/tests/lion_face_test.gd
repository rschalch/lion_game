extends RefCounted
## The lion_v2 face: measures the posed skeleton (not the AI's variables) in each mood.
## Eyes open wider to attack and to roar, the lip comes up off the teeth, the ears go back or prick
## forward, the pupils open and close.
var fails := 0
func check(ok: bool, msg: String) -> void:
	print(("ok   " if ok else "FAIL ") + msg)
	if not ok: fails += 1

var lion: Lion
var player := {"pos": Vector3(0, 0, 4.5), "floor": 0}

## poses the lion for `secs` in a state and returns what the face is doing
func face(state: String, secs: float, X: Dictionary = {}) -> Dictionary:
	lion.pos = Vector3.ZERO; lion.heading = 0.0; lion.floor = 0
	lion.setState(Lion.ST.WANDER); lion.curSpeed = 0.0; lion.posture = 0.0; lion.act = ""; lion.roarPose = 0.0; lion.jawT = 0.0
	lion.eyeShine = 0.0
	for i in 120: lion.blinkT = 99.0; lion.dartT = 99.0; lion.animateOnly(1.0 / 60, player) # settle, calm
	lion.state = state; lion.stateTime = 0.0
	if X.get("roar", false): lion.roarPose = 2.8; lion.jawT = 2.6
	if X.get("growl", false): lion.jawT = 1.5
	for i in int(secs * 60):
		lion.blinkT = 99.0; lion.dartT = 99.0; lion.eyeShine = X.get("shine", 0.0)
		lion.dist = lion.pos.distance_to(player.pos); lion.player = player
		lion.animateOnly(1.0 / 60, player)
	var sk: Skeleton3D = lion.gltf.skel
	var J: Dictionary = lion.gltf.joints
	var toRoot := Lion._rel(sk, lion.m.root)
	var head: Transform3D = toRoot * sk.get_bone_global_pose(J.head.b)
	var inHead := func(j) -> Transform3D: return head.affine_inverse() * (toRoot * sk.get_bone_global_pose(j.b))
	# everything is measured in the head's own frame, so the look and the roar's thrown-back head don't count
	var restHead: Transform3D = toRoot * sk.get_bone_global_rest(J.head.b)
	var up := restHead.basis.orthonormalized().inverse() * Vector3.UP
	var fwd := restHead.basis.orthonormalized().inverse() * Vector3(0, 0, 1)
	var lidUp: Transform3D = inHead.call(J.FX_LidUp_L)
	var lidLow: Transform3D = inHead.call(J.FX_LidLow_L)
	var lidUpRest: Basis = (restHead.affine_inverse() * (toRoot * sk.get_bone_global_rest(J.FX_LidUp_L.b))).basis
	var lidLowRest: Basis = (restHead.affine_inverse() * (toRoot * sk.get_bone_global_rest(J.FX_LidLow_L.b))).basis
	# the lid bones point out of the eye: how far each has swung up from rest (radians, + = up)
	var swing := func(b: Basis, r: Basis) -> float:
		var a := (b.orthonormalized() * Vector3(0, 1, 0)); var c := (r.orthonormalized() * Vector3(0, 1, 0))
		return asin(clampf(a.dot(up) , -1, 1)) - asin(clampf(c.dot(up), -1, 1))
	var ear: Vector3 = (inHead.call(J.FX_Ear_L) as Transform3D).basis.orthonormalized() * Vector3(0, 1, 0)
	return {
		"open": swing.call(lidUp.basis, lidUpRest) - swing.call(lidLow.basis, lidLowRest), # the gap between the lids, against rest
		"lip": (inHead.call(J.FX_Lip_L) as Transform3D).origin.dot(up) * head.basis.get_scale().x,
		"corner": (inHead.call(J.FX_Corner_L) as Transform3D).origin.dot(fwd) * head.basis.get_scale().x,
		"earFwd": ear.dot(fwd), "earUp": ear.dot(up),
		"pupil": lion.pupilS,
	}

func run(root, _args):
	var W := {"floors": [], "links": [], "foodSpots": [], "litFloors": []}
	lion = Lion.new(root, W, [], null, null, {})
	if lion.rig == null:
		print("lion_v2.glb not present: nothing to test"); return 0
	var calm := face(Lion.ST.WANDER, 2.0)
	var charge := face(Lion.ST.CHARGE, 1.5)
	var menace := face(Lion.ST.MENACE, 1.5)
	var roar := face(Lion.ST.WANDER, 1.3, {"roar": true})
	var growl := face(Lion.ST.WANDER, 0.6, {"growl": true})
	var listen := face(Lion.ST.INVESTIGATE, 1.5)
	var startle := face(Lion.ST.ALERT, 0.15)
	var light := face(Lion.ST.WANDER, 2.0, {"shine": 1.0})
	for n in [["calm", calm], ["charge", charge], ["menace", menace], ["roar", roar], ["growl", growl], ["listen", listen], ["startle", startle], ["light", light]]:
		print("%-8s open %+.3f  lip %+.4f  ear fwd %+.3f up %+.3f  pupil %.2f" % [n[0], n[1].open, n[1].lip, n[1].earFwd, n[1].earUp, n[1].pupil])
	check(charge.open > calm.open + 0.15, "charging: the eyes are wider open than calm")
	check(menace.open > calm.open + 0.1, "menacing: the eyes are wider open than calm")
	check(roar.open > calm.open + 0.15, "roaring: the eyes are wider open than calm")
	check(startle.open > calm.open + 0.15, "startled: the eyes fly open at once")
	check(light.open < calm.open - 0.1, "your light in its eyes: it narrows them")
	check(roar.lip > calm.lip + 0.03, "roaring: the upper lip is up off the teeth (%.1f cm)" % ((roar.lip - calm.lip) * 100))
	check(growl.lip > calm.lip + 0.02 and charge.lip > calm.lip + 0.02, "growling and charging bare the teeth too")
	check(roar.lip > menace.lip, "the roar lifts the lip further than the stand-off snarl")
	check(roar.corner < calm.corner - 0.02 and roar.corner < menace.corner - 0.01, "roaring: the corners of the mouth are drawn back (%.1f cm)" % ((calm.corner - roar.corner) * 100))
	check(charge.earFwd < calm.earFwd - 0.2, "charging: ears laid back")
	check(roar.earFwd < calm.earFwd - 0.2, "roaring: ears laid back")
	check(listen.earFwd > calm.earFwd + 0.05, "listening: ears pricked forward")
	check(charge.pupil > calm.pupil + 0.05 and light.pupil < calm.pupil - 0.05, "pupils: wide in the attack, pinched in your light")
	print("LION FACE TEST ", "OK" if fails == 0 else "%d FAILURES" % fails)
	return 0 if fails == 0 else 1
