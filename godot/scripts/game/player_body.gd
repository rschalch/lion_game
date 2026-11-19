class_name PlayerBody
extends Node3D
## The player's body in third-person and top-down view: a rigged low-poly character (Quaternius,
## CC0; assets/models/CREDITS.md) with idle / walk / run / strafe clips picked from how you move.
## On top of the clip, in code: crouching (the hips drop and the legs are solved onto the animated
## feet, so it works with every clip and also gives the knee bend when you land), and the right
## arm holding the torch out while it is on.

const SRC := "res://assets/models/characters/player.glb"
const HEIGHT := 1.86          # metres, for eyes at Player.P.eye
const CROUCH_DROP := 0.5      # how far the hips come down at a full crouch
const FINGER_CURL := 0.75    # radians per finger joint
const LOOPS := ["Idle", "Walk", "Run", "Run_Back", "Run_Left", "Run_Right"]

var model: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var torch: MeshInstance3D
var clips := {}               # short name -> full animation name
var clip := ""
var unit := 1.0               # skeleton units per metre
var fwdS := Vector3.BACK      # the character's forward / up / right in skeleton space
var upS := Vector3.UP
var rightS := Vector3.LEFT
var bones := {}
var legLen := {}              # side -> [thigh, shin] in skeleton units
var fingers: Array = []       # the right hand's finger bones, curled round the torch
var crouchK := 0.0
var armK := 0.0

func _init() -> void:
	var res = load(SRC)
	if res == null:
		push_error("PlayerBody: can't load " + SRC); return
	model = res.instantiate()
	add_child(model)
	model.rotation.y = PI   # glTF faces +Z; the player looks down -Z at yaw 0
	sk = _find(model, "Skeleton3D")
	ap = _find(model, "AnimationPlayer")
	var top := 0.0
	for n in _all(model):
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.skin == null: mi.visible = false   # a stray helper sphere in the source file
			else:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				# skinned: the rest-pose box would be culled while the body is still in view
				mi.extra_cull_margin = 1.0
				# the source materials are half metal: cloth and skin here
				for i in mi.mesh.get_surface_count():
					var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
					if m: m.metallic = 0.0; m.roughness = 0.85
	if sk == null or ap == null: return
	var rel := _rel(sk)
	var head := sk.find_bone("Head")
	if head >= 0: top = (rel * sk.get_bone_global_rest(head).origin).y + 0.2
	if top > 0.5: model.scale = Vector3.ONE * (HEIGHT / top)
	rel = _rel(sk)
	unit = 1.0 / maxf(rel.basis.get_scale().y, 1e-6)
	var inv := rel.basis.orthonormalized().inverse()
	# in this node's space the character faces -Z
	fwdS = inv * Vector3.FORWARD; upS = inv * Vector3.UP; rightS = inv * Vector3.RIGHT
	for b in ["Body", "Hips", "Abdomen", "Torso", "Chest", "Neck", "Head", "UpperLeg.L", "LowerLeg.L", "UpperLeg.R", "LowerLeg.R",
			"LowerLeg.L_end", "LowerLeg.R_end", "Foot.L", "Foot.R", "UpperArm.R", "LowerArm.R", "Wrist.R"]:
		bones[b] = sk.find_bone(b)
	for i in sk.get_bone_count():
		var bn := sk.get_bone_name(i)
		if bn.ends_with(".R") and (bn.begins_with("Index") or bn.begins_with("Middle") or bn.begins_with("Ring") or bn.begins_with("Pinky")): fingers.append(i)
	for s in ["L", "R"]:
		var up: int = bones["UpperLeg." + s]
		var lo: int = bones["LowerLeg." + s]
		if up < 0 or lo < 0: continue
		var a := sk.get_bone_global_rest(up).origin
		var k := sk.get_bone_global_rest(lo).origin
		legLen[s] = [a.distance_to(k), k.distance_to(_ankleRest(s))]
	for full in ap.get_animation_list():
		var short: String = full.get_slice("|", full.get_slice_count("|") - 1)
		clips[short] = full
		if short in LOOPS: ap.get_animation(full).loop_mode = Animation.LOOP_LINEAR
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_play("Idle", 0.0)
	# the torch, in the right hand (placed along the forearm every frame, see _holdTorch)
	if bones["LowerArm.R"] >= 0 and bones["Wrist.R"] >= 0:
		torch = Geo.mesh_node(Geo.cylinder(0.03, 0.023, 0.2, 10), Mat.std({"color": 0x15171a, "roughness": 0.5, "metalness": 0.6}))
		Geo.set_cast(torch)
		sk.add_child(torch)

func _ankleRest(s: String) -> Vector3:
	var e: int = bones["LowerLeg." + s + "_end"]
	if e >= 0: return sk.get_bone_global_rest(e).origin
	return sk.get_bone_global_rest(bones["Foot." + s]).origin

static func _find(n: Node, cls: String):
	if n.is_class(cls): return n
	for c in n.get_children():
		var r = _find(c, cls)
		if r: return r
	return null

static func _all(n: Node) -> Array:
	var out := [n]
	for c in n.get_children(): out.append_array(_all(c))
	return out

## n's transform in this node's space (works before the body is in the tree).
func _rel(n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var q: Node = n
	while q != null and q != self:
		if q is Node3D: t = (q as Node3D).transform * t
		q = q.get_parent()
	return t

func _play(short: String, blend := 0.18) -> void:
	if clip == short or not clips.has(short): return
	clip = short
	ap.play(clips[short], blend)

## Called once a frame while the body is shown.
func pose(p: Player, dt: float) -> void:
	position = p.pos
	rotation.y = p.yaw
	if sk == null or ap == null: return
	# which clip: from the velocity in the direction you face
	var f := -sin(p.yaw) * p.vel.x - cos(p.yaw) * p.vel.y
	var s := cos(p.yaw) * p.vel.x - sin(p.yaw) * p.vel.y
	var sp := p.speed
	if p.scripted != null or p.mantle != null: sp = 1.4 if p.scripted != null else 0.0
	var rate := 1.0
	if sp < 0.35: _play("Idle", 0.25)
	elif p.scripted == null and absf(s) > absf(f) * 1.3 and sp > 2.6:
		_play("Run_Right" if s > 0 else "Run_Left"); rate = clampf(sp / 4.3, 0.6, 1.5)
	elif p.scripted == null and f < -0.3 and sp > 2.6:
		_play("Run_Back"); rate = clampf(sp / 4.3, 0.6, 1.5)
	elif sp > 2.6:
		_play("Run"); rate = clampf(sp / 4.6, 0.7, 1.55)
	else:
		_play("Walk"); rate = clampf(sp / 1.25, 0.5, 1.7) * (-1.0 if f < -0.3 and p.scripted == null else 1.0)
	if p.air: rate *= 0.35
	ap.speed_scale = rate
	if dt > 0: ap.advance(dt)
	# crouch from the eye height, which also dips on a landing and while climbing over something
	var want := clampf((Player.P.eye - p.eyeH) / (Player.P.eye - Player.P.eyeCrouch), 0.0, 1.0)
	crouchK = want if dt <= 0 else lerpf(crouchK, want, minf(1.0, dt * 14))
	var arm := 1.0 if p.flashlight and p.battery > 0 else 0.0
	armK = arm if dt <= 0 else lerpf(armK, arm, minf(1.0, dt * 8))
	if crouchK > 0.004: _crouch(crouchK)
	if armK > 0.004: _torchArm(armK, p.pitch)
	# no torch until you have found one (B52); once you have, the hand stays closed round it
	# whether it is on or not
	var has: bool = p.hasTorch
	if torch != null and torch.visible != has: torch.visible = has
	if not has: return
	for b in fingers: sk.set_bone_pose_rotation(b, sk.get_bone_rest(b).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, FINGER_CURL))
	_holdTorch()

# ---- pose helpers (all in skeleton space) ---------------------------------------------------------
## Turn bone b (and what hangs from it) by q about its own origin.
func _turn(b: int, q: Quaternion) -> void:
	var g := sk.get_bone_global_pose(b)
	var par := sk.get_bone_parent(b)
	var pg := sk.get_bone_global_pose(par) if par >= 0 else Transform3D.IDENTITY
	var nb := Basis(q) * g.basis
	sk.set_bone_pose_rotation(b, (pg.basis.inverse() * nb).orthonormalized().get_rotation_quaternion())

## Point bone b from its origin at `target`, where `tip` is where the bone ends now.
func _aim(b: int, tip: Vector3, target: Vector3, w := 1.0) -> void:
	var o := sk.get_bone_global_pose(b).origin
	var a := (tip - o).normalized()
	var c := (target - o).normalized()
	if a.length_squared() < 0.5 or c.length_squared() < 0.5 or a.dot(c) > 0.99999: return
	var q := Quaternion(a, c)
	_turn(b, Quaternion.IDENTITY.slerp(q, w) if w < 1.0 else q)

func _crouch(k: float) -> void:
	var ank := {}
	for s in legLen: ank[s] = _ankleNow(s)
	# hips down and a little back, the back leaning forward, the head staying up
	var body: int = bones["Body"] if bones["Body"] >= 0 else bones["Hips"]
	var par := sk.get_bone_parent(body)
	var pg := sk.get_bone_global_pose(par) if par >= 0 else Transform3D.IDENTITY
	var shift := (-upS * CROUCH_DROP - fwdS * 0.1) * k * unit
	sk.set_bone_pose_position(body, sk.get_bone_pose_position(body) + pg.basis.inverse() * shift)
	var lean := Quaternion(rightS, -0.5 * k)   # about the character's right: the chest goes forward
	if bones["Abdomen"] >= 0: _turn(bones["Abdomen"], lean)
	if bones["Neck"] >= 0: _turn(bones["Neck"], Quaternion(rightS, 0.38 * k))
	# both legs: knee forward, ankle where the clip had it
	for s in legLen:
		var up: int = bones["UpperLeg." + s]
		var lo: int = bones["LowerLeg." + s]
		var l1: float = legLen[s][0]
		var l2: float = legLen[s][1]
		var hip := sk.get_bone_global_pose(up).origin
		var d: Vector3 = ank[s] - hip
		var D := clampf(d.length(), absf(l1 - l2) * 1.01 + 1e-9, (l1 + l2) * 0.999)
		var dn := d.normalized()
		var a := (l1 * l1 - l2 * l2 + D * D) / (2 * D)
		var h := sqrt(maxf(0.0, l1 * l1 - a * a))
		var bend := fwdS + rightS * (0.18 if s == "R" else -0.18)
		bend = (bend - dn * bend.dot(dn)).normalized()
		var knee := hip + dn * a + bend * h
		_aim(up, sk.get_bone_global_pose(lo).origin, knee)
		_aim(lo, _ankleNow(s), hip + dn * D)

func _ankleNow(s: String) -> Vector3:
	var e: int = bones["LowerLeg." + s + "_end"]
	if e >= 0: return sk.get_bone_global_pose(e).origin
	var lo := sk.get_bone_global_pose(bones["LowerLeg." + s])
	return lo.origin + lo.basis.y.normalized() * legLen[s][1]

## The right arm holds the torch forward, following where you look up and down.
func _torchArm(k: float, pitch: float) -> void:
	var up: int = bones["UpperArm.R"]
	var lo: int = bones["LowerArm.R"]
	var wr: int = bones["Wrist.R"]
	if up < 0 or lo < 0 or wr < 0: return
	var o := sk.get_bone_global_pose(up).origin
	_aim(up, sk.get_bone_global_pose(lo).origin, o - upS * 0.85 + fwdS * 0.4 + rightS * 0.12, k)
	var e := sk.get_bone_global_pose(lo).origin
	var pt := clampf(pitch, -0.9, 0.9)
	_aim(lo, sk.get_bone_global_pose(wr).origin, e + fwdS * cos(pt) + upS * (sin(pt) - 0.08) - rightS * 0.1, k)

## The torch lies in the closed hand, pointing where the forearm points.
func _holdTorch() -> void:
	if torch == null: return
	var e := sk.get_bone_global_pose(bones["LowerArm.R"]).origin
	var w := sk.get_bone_global_pose(bones["Wrist.R"]).origin
	var d := (w - e).normalized()
	if d.length_squared() < 0.5: return
	torch.transform = Transform3D(Basis(Quaternion(Vector3.UP, d)).scaled(Vector3.ONE * unit), w + d * 0.11 * unit)
