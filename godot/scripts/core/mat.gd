class_name Mat
extends RefCounted
## Materials with Three.js-style options, so ported code can pass the same dictionaries:
##   Mat.std({color = 0x8c8780, roughness = 0.9, map = tex, transparent = true, opacity = 0.2, ...})
##   Mat.basic({color = 0xff2a1a})          # unlit (MeshBasicMaterial)
##   Mat.basic({color = c, glow = 1.6})     # unlit and HDR-bright, so it blooms (neon, lamps)
## Supported keys: color, map, roughness, metalness, transparent, opacity, depthWrite, side
## ("double" | "back"), flatShading, emissive, emissiveIntensity, emissiveMap, blending
## ("additive"), vertexColors, fog (false = no fog), repeat (Vector2: Three's map.repeat),
## glow / toneMapped=false (basic only), normalMap, roughnessMap.

## 0xRRGGBB int, "#rrggbb" string, or a Color.
static func col(c) -> Color:
	if c is Color: return c
	if c is int: return Color.hex((c << 8) | 0xff)
	if c is String: return Color.html(c)
	return Color.WHITE

static func _common(m: BaseMaterial3D, o: Dictionary) -> void:
	if o.has("map") and o.map:
		m.albedo_texture = o.map
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if o.has("repeat"):
		var r: Vector2 = o.repeat
		m.uv1_scale = Vector3(r.x, r.y, 1)
	if o.get("transparent", false) or o.get("opacity", 1.0) < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if o.has("depthWrite") and not o.depthWrite:
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	match o.get("side", ""):
		"double": m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"back": m.cull_mode = BaseMaterial3D.CULL_FRONT
	if o.get("blending", "") == "additive":
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if o.get("vertexColors", false):
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	if o.has("fog") and not o.fog:
		m.disable_fog = true
	if o.get("flatShading", false):
		m.set_meta("flat", true)
	var c := col(o.get("color", Color.WHITE))
	c.a = o.get("opacity", 1.0)
	m.albedo_color = c

static func std(o: Dictionary = {}) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	_common(m, o)
	m.roughness = o.get("roughness", 1.0)
	m.metallic = o.get("metalness", 0.0)
	if o.has("emissive"):
		m.emission_enabled = true
		m.emission = col(o.emissive)
		m.emission_energy_multiplier = o.get("emissiveIntensity", 1.0)
		if o.has("emissiveMap"):
			m.emission_texture = o.emissiveMap
			m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # Three: emissive * emissiveMap (Godot's default adds)
	if o.has("normalMap"):
		m.normal_enabled = true
		m.normal_texture = o.normalMap
		m.normal_scale = o.get("normalScale", 1.0)
	if o.has("roughnessMap"):
		m.roughness_texture = o.roughnessMap
	return m

## MeshBasicMaterial. With glow (or toneMapped = false) the colour is pushed past 1.0 through
## emission so the bloom picks it up, like the browser version's un-tone-mapped neon.
static func basic(o: Dictionary = {}) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var glow: float = o.get("glow", 1.0 if (o.has("toneMapped") and not o.toneMapped) else 0.0)
	_common(m, o)
	if glow > 0.0 and not o.get("transparent", false) and o.get("blending", "") != "additive":
		var c := m.albedo_color
		m.albedo_color = Color(0, 0, 0, c.a)
		m.emission_enabled = true
		m.emission = Color(c.r, c.g, c.b)
		m.emission_energy_multiplier = glow
		if m.albedo_texture:
			m.emission_texture = m.albedo_texture
			m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # colour * map, like Three (default adds)
			m.albedo_texture = null
		m.roughness = 1.0
		m.metallic_specular = 0.0
	else:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if glow > 1.0:
			var c2 := m.albedo_color
			m.albedo_color = Color(c2.r * glow, c2.g * glow, c2.b * glow, c2.a)
	return m

## Brightness control that works for both kinds of basic material (emission or albedo):
## the equivalent of `mat.color.copy(base).multiplyScalar(k)` in the browser version.
static func set_brightness(m: StandardMaterial3D, base: Color, k: float) -> void:
	if m.emission_enabled: m.emission = Color(base.r * k, base.g * k, base.b * k)
	else: m.albedo_color = Color(base.r * k, base.g * k, base.b * k, m.albedo_color.a)

## The material's "colour" as Three would see it (emission colour for glowing basics).
static func get_color(m: StandardMaterial3D) -> Color:
	return m.emission if (m.emission_enabled and m.albedo_color.r == 0 and m.albedo_color.g == 0 and m.albedo_color.b == 0) else m.albedo_color
