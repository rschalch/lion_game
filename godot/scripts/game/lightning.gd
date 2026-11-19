class_name Lightning
extends MeshInstance3D
## The bolt itself: a jagged white channel with a few forks, coming down from the cloud deck to
## the city on the bearing and at the distance weather.gd picked for the strike. A fresh bolt for
## every strike; it shows only while the flash flickers. Its strips turn to face the camera in the
## shader (each vertex carries its segment's direction), so it reads as a line of fire from
## anywhere, through the skylights and the curtain walls too.

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float k = 0.0;        // brightness now (the flash)
uniform float width = 1.0;    // metres for a width of 1 (scaled with the bolt's distance)
varying float across;
varying float core;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 dir = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 side = normalize(cross(dir, CAMERA_POSITION_WORLD - wp));
	wp += side * (UV.x * 2.0 - 1.0) * width * COLOR.r;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	across = UV.x * 2.0 - 1.0;
	core = COLOR.g;
}
void fragment() {
	float a = 1.0 - abs(across);
	float i = core > 0.5 ? smoothstep(0.0, 0.5, a) * 6.0 : a * a * 0.8;
	ALBEDO = vec3(0.82, 0.88, 1.0) * i * k;
}
"""

var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _strike := -1

func _init() -> void:
	name = "Lightning"
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384
	visible = false

## Each frame: a new bolt for a new strike, lit by the flash.
func update(w: Weather) -> void:
	if w.strikes != _strike:
		_strike = w.strikes
		_build(w.boltAz, w.boltDist, w.lastClose)
	var k: float = w.flash / (1.0 if w.lastClose else 0.55)
	visible = k > 0.02 and mesh != null
	_mat.set_shader_parameter("k", clampf(k, 0.0, 1.0))

func _build(az: float, dist: float, close: bool) -> void:
	_rng.seed = hash(_strike * 7919 + int(az * 1000.0))
	var out := Vector3(cos(az), 0, sin(az))       # from the mall out to the strike
	var tan := Vector3(-out.z, 0, out.x)          # across the view
	var base := out * dist
	var top := C.H + dist * (0.42 if close else 0.3)   # the cloud deck, higher in view when close
	var bottom := C.H
	_mat.set_shader_parameter("width", dist / 150.0)
	var segs: Array = []   # [a, b, width, core]
	var n := 26
	var p := base + Vector3(0, top, 0)
	var drift := 0.0
	var trunk: Array = [p]
	var step := (top - bottom) / n
	for i in n:
		drift = drift * 0.6 + _rng.randf_range(-1.0, 1.0) * step * 0.9
		var q := p + Vector3(0, -step * _rng.randf_range(0.7, 1.3), 0) + tan * drift + out * _rng.randf_range(-0.3, 0.3) * step
		if i == n - 1: q.y = bottom
		trunk.append(q)
		p = q
	for i in n: segs.append([trunk[i], trunk[i + 1], 1.0])
	# forks: off the upper two thirds of the trunk, going down and away, fading out mid-air
	for f in _rng.randi_range(3, 6):
		var at := _rng.randi_range(1, int(n * 0.66))
		var b: Vector3 = trunk[at]
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var m := _rng.randi_range(5, 11)
		var wdt := 0.5
		for j in m:
			var c := b + Vector3(0, -step * _rng.randf_range(0.5, 1.0), 0) + tan * side * step * _rng.randf_range(0.3, 1.4)
			segs.append([b, c, wdt]); b = c
			wdt *= 0.85
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in segs:
		var a: Vector3 = s[0]; var b2: Vector3 = s[1]; var wd: float = s[2]
		var dir := (b2 - a).normalized()
		for layer in [[wd * 1.0, 1.0], [wd * 7.0, 0.0]]:   # the white core, then the glow around it
			var col := Color(layer[0], layer[1], 0)
			for v in [[a, 0.0], [a, 1.0], [b2, 0.0], [a, 1.0], [b2, 1.0], [b2, 0.0]]:
				st.set_color(col); st.set_normal(dir); st.set_uv(Vector2(v[1], 0)); st.add_vertex(v[0])
	mesh = st.commit()
