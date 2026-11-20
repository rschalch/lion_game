class_name LionRig
extends RefCounted
## Clip blender for the lion_v2 model (assets/lion_v2.glb, built by models/lion_v2/build/).
## It samples the clips' bone tracks itself and writes the blend to the skeleton, so the lion's AI
## keeps full control: any mix of clips at any time, and its own layer on top (look, jaw, face, tail).
## Clips: idle walk stalk gallop crouch roar swipe_l swipe_r claw_l claw_r lunge pounce maul feed rear rake.

## distance covered by one cycle of each gait clip, in metres (from models/lion_v2/clips.json)
const STRIDE := {"walk": 1.586, "stalk": 1.297, "gallop": 3.652}
const LOOPS := ["idle", "walk", "stalk", "gallop", "crouch", "maul", "feed", "rear", "rake"]

var sk: Skeleton3D
var clips := {}          # name -> {anim, len, loop, rot: {bone: track}, pos: {bone: track}}
var bones: Array = []    # every bone a clip animates
var _restRot := {}
var _restPos := {}
var _hasPos := {}

func _init(sk_: Skeleton3D, ap: AnimationPlayer) -> void:
	sk = sk_
	var seen := {}
	for name in ap.get_animation_list():
		var a: Animation = ap.get_animation(name)
		var c := {"anim": a, "len": a.length, "loop": String(name) in LOOPS, "rot": {}, "pos": {}}
		for ti in a.get_track_count():
			var bi := sk.find_bone(str(a.track_get_path(ti).get_concatenated_subnames()))
			if bi < 0: continue
			match a.track_get_type(ti):
				Animation.TYPE_ROTATION_3D: c.rot[bi] = ti; seen[bi] = true
				Animation.TYPE_POSITION_3D: c.pos[bi] = ti; seen[bi] = true; _hasPos[bi] = true
		clips[String(name)] = c
	bones = seen.keys()
	for bi in bones:
		_restRot[bi] = sk.get_bone_rest(bi).basis.get_rotation_quaternion()
		_restPos[bi] = sk.get_bone_rest(bi).origin

func has(name: String) -> bool: return clips.has(name)
func length(name: String) -> float: return clips[name].len if clips.has(name) else 0.0

## layers: [[clip, time in seconds, weight], ...]. Weights are normalised; looping clips wrap.
func apply(layers: Array) -> void:
	var act := []
	for L in layers:
		if L[2] > 0.0005 and clips.has(L[0]):
			var c: Dictionary = clips[L[0]]
			var tm: float = fposmod(L[1], c.len) if c.loop else clampf(L[1], 0.0, c.len)
			act.append([c, tm, L[2]])
	if act.is_empty(): return
	for bi in bones:
		var q := Quaternion.IDENTITY
		var pos := Vector3.ZERO
		var acc := 0.0
		var hp: bool = _hasPos.has(bi)
		for A in act:
			var c: Dictionary = A[0]
			var w: float = A[2]
			var ti: int = c.rot.get(bi, -1)
			var qi: Quaternion = c.anim.rotation_track_interpolate(ti, A[1]) if ti >= 0 else _restRot[bi]
			acc += w
			var k := w / acc
			q = qi if acc == w else q.slerp(qi, k)
			if hp:
				var pi: int = c.pos.get(bi, -1)
				var pv: Vector3 = c.anim.position_track_interpolate(pi, A[1]) if pi >= 0 else _restPos[bi]
				pos = pv if acc == w else pos.lerp(pv, k)
		sk.set_bone_pose_rotation(bi, q)
		if hp: sk.set_bone_pose_position(bi, pos)
