class_name TorchBeam
extends RefCounted
## Port of TorchBeam (src/gfx.js): the torch's beam made visible: a soft additive cone of light in
## the air, and dust motes drifting through it (700 GPU points in a 10 m box that wraps around the
## camera; only the ones inside the beam show).

var cone: MeshInstance3D
var motes: MeshInstance3D
var coneMat: ShaderMaterial
var moteMat: ShaderMaterial

func _init(parent: Node, angle: float = 0.48, length: float = 16.0) -> void:
	var R := tan(angle * 0.92) * length
	# apex at the origin, opening toward +z (three: translate(0, -len/2, 0), rotateX(-PI/2))
	var geo := Geo.cylinder(0.03, R, length, 32, 8, true).transformed(
		Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3.ZERO) * Transform3D(Basis(), Vector3(0, -length / 2, 0)))
	coneMat = ShaderMaterial.new(); coneMat.shader = Gfx._shader(CONE_SHADER)
	coneMat.set_shader_parameter("uLen", length)
	coneMat.set_shader_parameter("uI", 0.0)
	coneMat.render_priority = 5
	cone = MeshInstance3D.new()
	cone.mesh = geo.mesh(); cone.material_override = coneMat
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cone.extra_cull_margin = 16384.0   # frustumCulled = false
	cone.visible = false
	parent.add_child(cone)
	# dust motes
	var N := 700
	var pos := PackedVector3Array(); pos.resize(N)
	var seed := PackedVector2Array(); seed.resize(N)
	for i in N:
		pos[i] = Vector3(randf() * 10, randf() * 10, randf() * 10); seed[i] = Vector2(randf(), 0)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos; arr[Mesh.ARRAY_TEX_UV] = seed
	var pm := ArrayMesh.new(); pm.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arr)
	moteMat = ShaderMaterial.new(); moteMat.shader = Gfx._shader(MOTE_SHADER)
	moteMat.set_shader_parameter("uCos", cos(angle * 0.9))
	moteMat.set_shader_parameter("uScale", 300.0)
	moteMat.set_shader_parameter("uI", 0.0)
	moteMat.render_priority = 6
	motes = MeshInstance3D.new()
	motes.mesh = pm; motes.material_override = moteMat
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	motes.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	motes.visible = false
	parent.add_child(motes)

## origin and direction of the torch, its intensity (0..1), the camera position, time,
## and the fog density (three FogExp2 units: Gfx.fogDensity)
func update(origin: Vector3, dir: Vector3, k: float, cam: Vector3, t: float, fogDensity: float) -> void:
	var d := dir.normalized()
	var up := Vector3.UP if absf(d.y) < 0.999 else Vector3.FORWARD
	cone.global_transform = Transform3D(Basis.looking_at(d, up, true), origin)
	# denser air (fog) shows the beam more; it's very faint in clear air
	coneMat.set_shader_parameter("uI", k * (0.02 + minf(0.05, fogDensity * 2.2)))
	cone.visible = k > 0.01
	moteMat.set_shader_parameter("uCam", cam)
	moteMat.set_shader_parameter("uO", origin)
	moteMat.set_shader_parameter("uD", d)
	moteMat.set_shader_parameter("uI", k * 0.55)
	moteMat.set_shader_parameter("uT", t)
	# three: innerHeight * 0.5 in CSS pixels, drawn into a buffer of CSS * pixelRatio pixels; in
	# Godot point sizes are in render pixels, so scale by the 3D render height.
	var vp := cone.get_viewport()
	if vp:
		var hpx: float = DisplayServer.window_get_size().y * vp.scaling_3d_scale   # render pixels (the UI may be stretched)
		moteMat.set_shader_parameter("uScale", hpx * 0.5 / maxf(1.0, DisplayServer.screen_get_scale() * vp.scaling_3d_scale))
	motes.visible = k > 0.01

const CONE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform float uI;
uniform float uLen;
varying float vT;
void vertex() { vT = VERTEX.z / uLen; }
void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.6);
	float a = uI * edge * pow(1.0 - clamp(vT, 0.0, 1.0), 1.8) * smoothstep(0.0, 0.08, vT);
	ALBEDO = vec3(1.0, 0.94, 0.84) * a;
}
"""

const MOTE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;
uniform vec3 uCam;
uniform vec3 uO;
uniform vec3 uD = vec3(0.0, 0.0, -1.0);
uniform float uI;
uniform float uT;
uniform float uCos;
uniform float uScale;
varying float vA;
void vertex() {
	float seed = UV.x;
	vec3 drift = vec3(sin(uT * 0.21 + seed * 40.0), sin(uT * 0.13 + seed * 17.0) * 0.6 - uT * 0.03, cos(uT * 0.17 + seed * 23.0)) * 0.6;
	vec3 p = mod(VERTEX + drift - uCam + 5.0, 10.0) - 5.0 + uCam;
	vec3 d = p - uO; float dist = length(d); float c = dot(d / max(dist, 1e-3), uD);
	vA = uI * smoothstep(uCos, uCos + 0.04, c) * smoothstep(0.4, 1.2, dist) * (1.0 - smoothstep(4.0, 6.0, dist)) * (0.4 + 0.6 * fract(seed * 7.3));
	vec4 mv = VIEW_MATRIX * vec4(p, 1.0);
	VERTEX = mv.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	POINT_SIZE = uScale * (0.012 + 0.012 * fract(seed * 3.7)) / max(-mv.z, 1e-3);
}
void fragment() {
	vec2 q = POINT_COORD - 0.5;
	float a = vA * (1.0 - smoothstep(0.0, 0.5, length(q)));
	if (a < 0.003) discard;
	ALBEDO = vec3(1.0, 0.95, 0.85) * a;
}
"""
