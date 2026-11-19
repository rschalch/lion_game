class_name Rain
extends Node3D
## Visible rain: thin streaks falling in a tall box that follows the camera, and small splash rings
## at your feet out in it. Drops stop at the mall's roofline (they're cut away wherever the mall is
## overhead), so inside you see the rain only beyond the glass: past the curtain walls, the court
## windows and the skylights. At the roof's edge they fall on past it to the street. Both catch the
## lightning (flash) and go white for a moment.

const FALL := 24.0       # m/s
const SPAN := 50.0       # half width of the box of rain around the camera (far enough to fill a window view)
const TOP := 10.0        # the box of drops is centred this far above the camera
const TALL := 22.0       # and reaches this far up and down from there (drops fade in and out)

var drops: GPUParticles3D
var splashes: GPUParticles3D
var _dropMat: ShaderMaterial
var _splashMat: ShaderMaterial
var _curtainMats: Array = []
var curtains: Array = []
var _glassMat: ShaderMaterial     # the rings on the skylights: brighter, seen from below
var skylights: Array = []

const COVER_CODE := """
uniform sampler2D cover : filter_nearest;   // 1 where the mall has a roof over the ground
uniform float ext;
uniform float roofY;
bool covered(vec3 p) {
	vec2 uv = (p.xz + ext) / (2.0 * ext);
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) return false;
	return p.y < roofY && texture(cover, uv).r > 0.5;
}
"""

const DROP_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform float flash = 0.0;
%s
varying vec3 wpos;
varying float age;
varying float far;
void vertex() {
	age = INSTANCE_CUSTOM.y;
	// a streak standing upright, turned to face the camera around the vertical
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - c;
	to.y = 0.0;
	vec3 r = dot(to, to) > 1e-6 ? normalize(vec3(to.z, 0.0, -to.x)) : vec3(1.0, 0.0, 0.0);
	// far drops are drawn wider and longer, so the rain still shows across a court or a street
	float grow = max(1.0, length(to) / 9.0);
	far = grow;
	wpos = c + r * VERTEX.x * grow + vec3(0.0, VERTEX.y * (1.0 + 0.3 * (grow - 1.0)), 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wpos, 1.0);
}
void fragment() {
	if (covered(wpos)) discard;
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.65, UV.y);
	ALBEDO = mix(vec3(0.46, 0.49, 0.56), vec3(0.95, 0.97, 1.0), flash);
	float near = smoothstep(1.0, 3.0, distance(wpos, CAMERA_POSITION_WORLD));   // no bars across the lens
	float life = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(0.85, 1.0, age));
	ALPHA = across * along * near * life * (0.18 + 0.45 * flash) / sqrt(far);
}
"""

## The rain far off: a ring of falling streaks around the camera (the particles only reach SPAN),
## so it still pours across the court, the street and the city. Fogged with distance like the rest.
const CURTAIN_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform float flash = 0.0;
uniform float spacing = 0.7;   // metres between streak columns round the ring
uniform float density = 1.0;
%s
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
void fragment() {
	if (covered(wpos)) discard;
	vec2 d = wpos.xz - CAMERA_POSITION_WORLD.xz;
	float u = atan(d.y, d.x) * length(d) / spacing;
	float col = floor(u);
	if (h1(col + 3.7) > 0.55) discard;
	float fx = fract(u);
	float across = smoothstep(0.5, 0.0, abs(fx - 0.5)) ;
	across = across * across * across;
	float speed = 1.4 + 0.5 * h1(col + 9.1);
	float v = fract(wpos.y * 0.07 + TIME * speed + h1(col) * 7.0);
	float streak = smoothstep(0.0, 0.04, v) * (1.0 - smoothstep(0.12, 0.3, v));
	float fade = 1.0 - smoothstep(30.0, 70.0, abs(wpos.y - CAMERA_POSITION_WORLD.y));
	ALBEDO = mix(vec3(0.42, 0.45, 0.52), vec3(0.95, 0.97, 1.0), flash);
	ALPHA = across * streak * fade * density * (0.16 + 0.4 * flash);
}
"""

const SPLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform float flash = 0.0;
uniform float gain = 1.0;
%s
varying vec3 wpos;
varying float age;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	age = INSTANCE_CUSTOM.y;
}
void fragment() {
	if (covered(wpos + vec3(0.0, -0.1, 0.0))) discard;
	float d = length(UV * 2.0 - 1.0);
	float r = 0.25 + 0.7 * age;
	float ring = smoothstep(0.12, 0.0, abs(d - r));
	ALBEDO = mix(vec3(0.6, 0.64, 0.72), vec3(1.0), flash);
	ALPHA = clamp(ring * (1.0 - age) * (0.35 + 0.4 * flash) * gain, 0.0, 1.0);
}
"""

func _init() -> void:
	name = "Rain"
	var cover := _coverTexture()
	_dropMat = _material(DROP_SHADER, cover)
	_splashMat = _material(SPLASH_SHADER, cover)
	for ring in [[65.0, 1.0], [120.0, 0.8]]:
		var cm := _material(CURTAIN_SHADER, cover)
		cm.set_shader_parameter("density", ring[1])
		var cy := CylinderMesh.new()
		cy.top_radius = ring[0]; cy.bottom_radius = ring[0]; cy.height = 140.0
		cy.radial_segments = 96; cy.rings = 1; cy.cap_top = false; cy.cap_bottom = false
		cy.material = cm
		var mi := MeshInstance3D.new(); mi.mesh = cy; mi.top_level = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 200.0
		add_child(mi)
		curtains.append(mi); _curtainMats.append(cm)
	_glassMat = _material(SPLASH_SHADER, cover)
	_glassMat.set_shader_parameter("gain", 1.8)

	drops = GPUParticles3D.new()
	drops.amount = 40000
	drops.lifetime = 1.2
	drops.preprocess = drops.lifetime
	drops.local_coords = false
	drops.visibility_aabb = AABB(Vector3(-SPAN - 4, -TALL - FALL * 1.3, -SPAN - 4), Vector3(2 * SPAN + 8, 2 * TALL + FALL * 1.3 + 4, 2 * SPAN + 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(SPAN, TALL, SPAN)
	pm.direction = Vector3(0.06, -1, 0.03)
	pm.spread = 1.5
	pm.initial_velocity_min = FALL * 0.92
	pm.initial_velocity_max = FALL * 1.08
	pm.gravity = Vector3.ZERO
	drops.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.75)
	q.material = _dropMat
	drops.draw_pass_1 = q
	drops.position.y = TOP
	drops.emitting = false   # update() starts it where it can be seen
	add_child(drops)

	splashes = GPUParticles3D.new()
	splashes.amount = 500
	splashes.lifetime = 0.35
	splashes.preprocess = 0.35
	splashes.local_coords = false
	splashes.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 4, 24))
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sm.emission_box_extents = Vector3(10, 0, 10)
	sm.gravity = Vector3.ZERO
	sm.initial_velocity_min = 0.0; sm.initial_velocity_max = 0.0
	sm.scale_min = 0.6; sm.scale_max = 1.2
	splashes.process_material = sm
	var sq := QuadMesh.new()
	sq.size = Vector2(0.22, 0.22)
	sq.orientation = PlaneMesh.FACE_Y
	sq.material = _splashMat
	splashes.draw_pass_1 = sq
	add_child(splashes)
	visible = false

## Rings of rain landing on the skylight glass (rects: C.VOIDS, at height y), seen from the floor
## below through the glass and from the roof. They stay on with the rain.
func addSkylights(rects: Array, y: float) -> void:
	for v in rects:
		var w: float = v.maxX - v.minX
		var d: float = v.maxZ - v.minZ
		var ps := GPUParticles3D.new()
		ps.top_level = true
		ps.amount = int(w * d * 1.6)
		ps.lifetime = 0.45
		ps.preprocess = 0.45
		ps.local_coords = false
		ps.visibility_aabb = AABB(Vector3(-w / 2 - 1, -1, -d / 2 - 1), Vector3(w + 2, 2, d + 2))
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(w / 2 - 0.2, 0, d / 2 - 0.2)
		pm.gravity = Vector3.ZERO
		pm.initial_velocity_min = 0.0; pm.initial_velocity_max = 0.0
		pm.scale_min = 0.8; pm.scale_max = 1.6
		ps.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.3, 0.3)
		q.orientation = PlaneMesh.FACE_Y
		q.material = _glassMat
		ps.draw_pass_1 = q
		add_child(ps)
		ps.global_position = Vector3((v.minX + v.maxX) / 2, y, (v.minZ + v.maxZ) / 2)
		skylights.append(ps)

func _material(code: String, cover: Texture2D) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code % COVER_CODE
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("cover", cover)
	m.set_shader_parameter("ext", C.EXT)
	m.set_shader_parameter("roofY", C.ROOF * C.H + 0.05)
	return m

## 1 m cells over the mall's square: white where the ground is under the mall (not outdoors)
static func _coverTexture() -> ImageTexture:
	var img := Image.create(C.GN, C.GN, false, Image.FORMAT_L8)
	for j in C.GN:
		for i in C.GN:
			if C.GROUNDS[j * C.GN + i] != 2: img.set_pixel(i, j, Color.WHITE)
	return ImageTexture.create_from_image(img)

## Each frame: follow the camera (rain) and the feet (splashes, only out in it). on: false in the
## car park and the overhead map view.
func update(on: bool, outside: bool, cam: Vector3, feet: Vector3, flash: float) -> void:
	if on != visible: visible = on
	# the 40,000 drops only where some of them can be seen (P16)
	var dropsOn := on and _dropsSeen(cam, outside)
	if dropsOn != drops.emitting:
		drops.emitting = dropsOn; drops.visible = dropsOn
		if dropsOn: drops.restart()   # already falling
	if outside != splashes.emitting:
		splashes.emitting = outside; splashes.visible = outside
		if outside: splashes.restart()
	if not on: return
	drops.global_position = Vector3(cam.x, cam.y + TOP, cam.z)
	splashes.global_position = Vector3(feet.x, feet.y + 0.02, feet.z)
	_dropMat.set_shader_parameter("flash", flash)
	_splashMat.set_shader_parameter("flash", flash)
	_glassMat.set_shader_parameter("flash", flash)
	for m in _curtainMats: m.set_shader_parameter("flash", flash)
	for c in curtains: c.global_position = cam

## Can any drop in the box round the camera be seen? Indoors they're cut away under the roof, so
## only where open ground (C.GROUNDS 2: outdoors) is within the box's reach (P16: deep inside a
## wing they were all simulated, drawn and discarded), or, when the box reaches above the roof, a
## skylight to see them through. Worked out again when the camera moves into another 4 m cell.
const _CELL := 4.0
var _seenKey := Vector3i(1 << 30, 0, 0)
var _seen := true
func _dropsSeen(cam: Vector3, outside: bool) -> bool:
	var roofY := C.ROOF * C.H
	if outside or cam.y > roofY: return true
	var above := cam.y + TOP + TALL >= roofY
	var key := Vector3i(floori(cam.x / _CELL), floori(cam.z / _CELL), 1 if above else 0)
	if key == _seenKey: return _seen
	_seenKey = key
	var r := SPAN + 4.0 + _CELL * 1.5   # the box, the drops' drift and the cell
	_seen = _openNear(cam.x, cam.z, r) or (above and _skylightNear(cam.x, cam.z, r))
	return _seen

static func _openNear(x: float, z: float, r: float) -> bool:
	var GN: int = C.GN
	var i0 := floori(x - r + C.EXT); var i1 := ceili(x + r + C.EXT)
	var j0 := floori(z - r + C.EXT); var j1 := ceili(z + r + C.EXT)
	if i0 < 0 or j0 < 0 or i1 >= GN or j1 >= GN: return true   # past the grid: the street
	for j in range(j0, j1 + 1):
		if C.GROUNDS.slice(j * GN + i0, j * GN + i1 + 1).has(2): return true
	return false

static func _skylightNear(x: float, z: float, r: float) -> bool:
	for v in C.VOIDS:
		var dx := maxf(0.0, maxf(v.minX - x, x - v.maxX))
		var dz := maxf(0.0, maxf(v.minZ - z, z - v.maxZ))
		if dx < r and dz < r: return true
	return false
