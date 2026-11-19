class_name CameraRig
extends RefCounted
## Port of src/cameraRig.js. One camera, three modes: first person, over-the-shoulder third
## person, and a tactical top-down view (which hides the floors above you and their ceilings).

const MODES := ["first", "third", "top"]

var camera: Camera3D
var world   # the W dictionary: W.floors[f] is a FloorBuilder (group, ceilGroup, colliders)
var mode := "first"
var shake := 0.0
var snap := true
var topPos := Vector3()
var thirdDist := 3.0
## Per-floor ColliderSet (main.floorColliders): the third-person wall check probes up to 28 points
## a frame, and a raw collider array would be scanned in full for each one.
var colliderSets: Array = []
## Set by main each frame: whether the car park (B1, 3 M triangles of cars) can be seen at all.
var b1Shown := true

func _init(camera_: Camera3D, world_) -> void:
	camera = camera_; world = world_
	camera.rotation_order = EULER_ORDER_YXZ

func setMode(m: String) -> void:
	mode = m
	camera.fov = 55.0 if m == "top" else 60.0
	snap = true

func cycle() -> String:
	setMode(MODES[(MODES.find(mode) + 1) % MODES.size()]); return mode

func addShake(v: float) -> void: shake = maxf(shake, v)

func updateVisibility(playerFloor: int) -> void:
	var floors: Array = world.floors
	for f in floors.size():
		var B = floors[f]
		if mode == "top":
			# your floor and the two below it, as updateDecor (P11: every floor below was drawn)
			var near: bool = f <= playerFloor and f >= playerFloor - 2 and (f != 0 or b1Shown)
			B.group.visible = near
			B.ceilGroup.visible = near and f < playerFloor
		else:
			B.group.visible = true; B.ceilGroup.visible = true

func update(player: Player, dt: float) -> void:
	var cam := camera
	var eye := player.eye()
	var dir := player.lookDir()
	player.body.visible = mode != "first"
	player.syncBody(dt)
	# the top-down view hides the floors above you; first/third person leave far floors to main's
	# updateDecor (setting them all visible here every frame only to be hidden again cost ~1 ms)
	if mode == "top" or snap: updateVisibility(player.floor)
	var sh := shake
	shake = maxf(0.0, shake - dt * 1.6)
	var jx := (randf() - 0.5) * sh * 0.06
	var jy := (randf() - 0.5) * sh * 0.06

	if mode == "first":
		cam.position = eye
		cam.rotation = Vector3(player.pitch + jy, player.yaw + jx, sin(player.bobPhase) * 0.004 * player.speed)
	elif mode == "third":
		var rx := cos(player.yaw)
		var rz := -sin(player.yaw)
		var px := eye.x + rx * 0.45
		var py := eye.y + 0.25
		var pz := eye.z + rz * 0.45
		var cols = colliderSets[player.floor] if player.floor < colliderSets.size() else world.floors[player.floor].colliders
		# on an escalator you keep the floor you boarded at until the ride ends: measure from your
		# feet there, or the camera hits the band's top and collapses into you (B31)
		var floorY: float = player.pos.y if player.ramp != null else player.floor * C.H   # JS has `player.floor * 6` (stale floor height); H is 7
		var d := thirdDist
		var s := 0.3
		while s <= thirdDist:
			var x := px - dir.x * s
			var y := py - dir.y * s
			var z := pz - dir.z * s
			if y < floorY + 0.2 or y > floorY + 5.6 or Phys.pointBlocked(x, z, y - floorY, cols, 0.2):
				d = maxf(0.2, s - 0.25); break
			s += 0.1
		cam.position = Vector3(px - dir.x * d, py - dir.y * d, pz - dir.z * d)
		cam.look_at(Vector3(px + dir.x * 6, py + dir.y * 6, pz + dir.z * 6), Vector3.UP)
		cam.rotation.x += jy; cam.rotation.y += jx
	else:
		var fx := -sin(player.yaw)
		var fz := -cos(player.yaw)
		var want := Vector3(player.pos.x - fx * 6, player.pos.y + 24, player.pos.z - fz * 6)
		if snap: topPos = want
		else: topPos = topPos.lerp(want, minf(1.0, dt * 5))
		cam.position = topPos
		cam.look_at(Vector3(player.pos.x + fx * 3, player.pos.y, player.pos.z + fz * 3), Vector3.UP)
	snap = false
