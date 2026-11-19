class_name Gfx
extends Node
## Port of src/gfx.js (render setup) plus the renderer/scene settings main.js makes.
##   - Environment: ACES tone mapping matched to three.js r160 (exposure 1.3), glow (UnrealBloom
##     0.65 / 0.45 / 1.1), SSAO (the GTAO pass), exponential fog with three's FogExp2 density mapped
##     over, a hemisphere-like ambient light and a dim mall-like reflection environment (sky shader:
##     the PMREM box of gfx.js makeEnvironment).
##   - Colour grade (saturation, S-curve, split toning, chromatic aberration growing with `danger`):
##     a full-screen canvas pass on the tone-mapped image, under the HUD (CanvasLayer -100).
##   - Light helpers that take three.js light parameters (point/spot/directional) and convert units.
##   - The scene lights main.js creates around the renderer: the torch (SpotLight3D with the cookie,
##     shadows), its TorchBeam, the moon shaft and the shadow-casting moon, the hemisphere light,
##     and the Quality governor. main.gd drives them with setFlashlight / updateAmbient / setDanger.
##   - torchCookie(), enhanceMaterials(). TorchBeam and Quality live in torch_beam.gd / quality.gd.
## Usage: var gfx := Gfx.new(); root.add_child(gfx); gfx.setup(root, camera)

const EXPOSURE := 1.3             # renderer.toneMappingExposure
# Three's ACES: fit(x * exposure / 0.6). Godot's ACES: fit(1.8 * x * e) / fit(1.8 * white).
# e = 1/(0.6*1.8) per unit of three exposure, and white chosen so that fit(1.8 * white) = 1.
const ACES_EXPOSURE_K := 1.0 / (0.6 * 1.8)
const ACES_WHITE := 14.26
# FogExp2 (1 - exp(-(d*x)^2)) vs Godot's exponential fog (1 - exp(-k*x)): same half-fog distance.
const FOG_K := 0.8326
const HEMI_SKY := 0x62666e   # a rainy night: grey, not moonlit blue
const HEMI_GROUND := 0x14100c
const REFL_HEMI := 0.15           # the hemisphere gradient's share of the reflection probe

var env: Environment
var worldEnv: WorldEnvironment
var camera: Camera3D
var skyMat: ShaderMaterial
var gradeMat: ShaderMaterial
var gradeLayer: CanvasLayer
var nvgLayer: CanvasLayer
var nvgMat: ShaderMaterial
var irLight: SpotLight3D
var _nvgK := 0.0               # the goggles' view, 0..1 (eases in as the tubes warm up)
const NVG_GAIN := 3.2          # light amplification: exposure multiplier with the goggles on
const NVG_IR := 12.0           # the infrared illuminator (three units)

## Night-vision goggles on or off. flash: lightning, which floods the tubes for a moment.
func setNightVision(on: bool, flash: float, dt: float) -> void:
	var was := _nvgK
	_nvgK = clampf(_nvgK + (dt * 4.0 if on else -dt * 8.0), 0.0, 1.0)
	if _nvgK != was: exposure = exposure   # re-apply with the new gain
	nvgLayer.visible = _nvgK > 0.0
	setIntensity(irLight, NVG_IR * _nvgK)
	if nvgMat:
		nvgMat.set_shader_parameter("on", _nvgK)
		nvgMat.set_shader_parameter("flash", flash)
var hemiSky: DirectionalLight3D      # hemisphere light = ambient (s+g)/2 + (s-g)/2 * N.y, built from
var hemiGround: DirectionalLight3D   # a light from above and a negative light from below
var ssaoEnabled := true
var quality: Quality
var flashlight: SpotLight3D          # SpotLight(0xfff0d8, 0, 60, 0.48, 0.55, 0.7) + torchCookie + shadow
var beam: TorchBeam
var moonShaft: SpotLight3D           # SpotLight(0x8aa6ff, 5, 0, 0.17, 0.6, 0) from (0, 34, 0)
var moonDir: DirectionalLight3D      # DirectionalLight(0x9fb4ff), shadows outdoors / on the roof
const spillEnergy := 0.5 / PI        # main.js spill.intensity = 0.5
var _fogDensity := 0.05
const LIT_FILL_COLOR := 0xc9c0b2     # warm white fill on floors with their lights on
const LIT_FILL_ENERGY := 0.75        # per light (four of them)
var litFill: Array[DirectionalLight3D] = []

# --- the values main.js drives (three.js units) ---
var danger := 0.0:            # pipe.grade.uniforms.danger.value
	set(v):
		danger = v
		if gradeMat: gradeMat.set_shader_parameter("danger", v)
var fogColor := Mat.col(0x02040a):   # scene.fog.color
	set(v):
		fogColor = v
		if env: env.fog_light_color = v
var hemi := 0.2:              # hemi.intensity (HemisphereLight 0x5a6c98 / 0x14100c)
	set(v):
		hemi = v
		_applyHemi()
var _flashHemi := 0.0         # lightning on top of hemi (setLightning), not eased
func _applyHemi() -> void:
	var v := hemi + _flashHemi
	if env: env.ambient_light_energy = v / PI
	if hemiSky:
		hemiSky.light_energy = v / PI; hemiGround.light_energy = v / PI
		hemiSky.visible = v > 0; hemiGround.visible = v > 0

const MOON_SHAFT := 18.0   # the skylight shaft at a full flash
const MOON_DIR := 0.35     # the overcast night outdoors: a faint grey light, no moon
## Lightning, k 0..1: outdoors and on the roof the whole night lights up; inside only the glass lets
## it in (the shaft down the atrium skylight here, the lamps by the windows in light_pool).
func setLightning(k: float, outdoors: bool) -> void:
	_flashHemi = k * 1.5 if outdoors else 0.0   # inside, lightning comes only through the glass (light_pool, the shaft)
	_applyHemi()
	if moonShaft: setIntensity(moonShaft, MOON_SHAFT * k); moonShaft.visible = k > 0.0
	if moonDir and outdoors and k > 0.0: setIntensity(moonDir, MOON_DIR + 6.0 * k)
var exposure := EXPOSURE:     # renderer.toneMappingExposure
	set(v):
		exposure = v
		if env: env.tonemap_exposure = v * ACES_EXPOSURE_K * (1.0 + (NVG_GAIN - 1.0) * _nvgK)

## scene.fog.density (three FogExp2 units)
func fogDensity() -> float: return _fogDensity
func setFogDensity(v: float) -> void:
	_fogDensity = v
	if env: env.fog_density = v * FOG_K
## pipe.grade.uniforms.danger.value = v
func setDanger(v: float) -> void: danger = v
## three intensity -> Godot energy, for lights main.gd makes itself (flare, heli spot, spill)
static func lightEnergy(threeIntensity: float) -> float: return maxf(0.0, threeIntensity) / PI

## root: where the scene lights and the beam go (main.js's scene); camera: the game camera.
func setup(root: Node, camera_: Camera3D) -> void:
	camera = camera_
	camera.near = 0.05; camera.far = 2000.0; camera.fov = 60.0
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Mat.col(0x03050b)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = ACES_WHITE
	# Reflections: the dim mall probe of makeEnvironment() as a sky shader (only reflections use it).
	# Ambient: three's HemisphereLight. Godot's sky ambient would also pick up the probe's tubes and
	# shopfronts (three's hemi doesn't), so the hemisphere is rebuilt exactly instead: a constant
	# ambient colour (s+g)/2 plus a light from above (s-g)/2 and a negative light from below.
	var sky := Sky.new()
	skyMat = ShaderMaterial.new()
	skyMat.shader = _shader(SKY_SHADER)
	var sc := Mat.col(HEMI_SKY).srgb_to_linear()
	var gc := Mat.col(HEMI_GROUND).srgb_to_linear()
	skyMat.set_shader_parameter("sky_col", Vector3(sc.r, sc.g, sc.b) * REFL_HEMI)
	skyMat.set_shader_parameter("ground_col", Vector3(gc.r, gc.g, gc.b) * REFL_HEMI)
	sky.sky_material = skyMat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.ambient_light_color = Color((sc.r + gc.r) / 2, (sc.g + gc.g) / 2, (sc.b + gc.b) / 2).linear_to_srgb()
	# Lit-floor fill: four directional lights from the corners of a tetrahedron light every surface
	# from all round, like a strong ambient. Their cull mask holds only the render layers of floors
	# whose lights are on, so each floor is lit (or dark) whichever floor you look from.
	for d in [Vector3(1, 1, 1), Vector3(-1, -1, 1), Vector3(-1, 1, -1), Vector3(1, -1, -1)]:
		var l := DirectionalLight3D.new()
		l.light_color = Mat.col(LIT_FILL_COLOR); l.light_energy = LIT_FILL_ENERGY
		l.light_specular = 0.0; l.shadow_enabled = false
		l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		l.light_cull_mask = 0; l.visible = false
		l.transform = Transform3D(Basis.looking_at(-d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
		add_child(l); litFill.append(l)
	var half := Color((sc.r - gc.r) / 2, (sc.g - gc.g) / 2, (sc.b - gc.b) / 2).linear_to_srgb()
	hemiSky = DirectionalLight3D.new(); hemiGround = DirectionalLight3D.new()
	for l in [hemiSky, hemiGround]:
		l.light_color = half; l.light_specular = 0.0; l.shadow_enabled = false
		l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(l)
	hemiSky.transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3.ZERO)
	hemiGround.transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.FORWARD), Vector3.ZERO)
	hemiGround.light_negative = true
	# bloom: UnrealBloomPass(strength 0.65, radius 0.45, threshold 1.1), five mips of ~equal weight
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.1
	env.glow_hdr_scale = 2.0
	env.glow_intensity = 0.65
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_normalized = true
	for i in range(1, 8): env.set("glow_levels/%d" % i, 1.0 if i <= 5 else 0.0)
	# ambient occlusion (GTAO radius 2.2, scale 1.4, half resolution)
	env.ssao_enabled = true
	env.ssao_radius = 2.2
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.4
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.98
	env.ssao_light_affect = 0.6   # the GTAO pass darkens the whole image, not just ambient light
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
	# fog: FogExp2(0x02040a, 0.05)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.0      # three's scene.background isn't fogged
	env.fog_height_density = 0.0
	env.ssr_enabled = false       # reflections come from the sky probe, like the JS envMap
	worldEnv = WorldEnvironment.new()
	worldEnv.environment = env
	add_child(worldEnv)
	exposure = EXPOSURE; setFogDensity(0.05); fogColor = Mat.col(0x02040a); hemi = 0.2
	# colour grade, after tone mapping, under the HUD
	gradeLayer = CanvasLayer.new(); gradeLayer.layer = -100
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gradeMat = ShaderMaterial.new(); gradeMat.shader = _shader(GRADE_SHADER)
	rect.material = gradeMat
	gradeLayer.add_child(rect)
	add_child(gradeLayer)
	# night-vision goggles: their own view on top of the grade (still under the HUD), and an infrared
	# illuminator on the camera that lights what you look at for the goggles only (the lion can't see it)
	nvgLayer = CanvasLayer.new(); nvgLayer.layer = -99; nvgLayer.visible = false
	var bb := BackBufferCopy.new(); bb.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT; nvgLayer.add_child(bb)
	var nr := ColorRect.new()
	nr.set_anchors_preset(Control.PRESET_FULL_RECT)
	nr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nvgMat = ShaderMaterial.new(); nvgMat.shader = _shader(NVG_SHADER)
	nr.material = nvgMat
	nvgLayer.add_child(nr)
	add_child(nvgLayer)
	irLight = spot(0xffffff, 0, 45, 0.75, 0.6, 1.2)
	irLight.light_specular = 0.0
	camera_.add_child(irLight)
	danger = 0.0
	# lights main.js makes next to the renderer
	# dark until lightning (no moon in a storm); then a wide, soft wash down the whole atrium, no
	# hotspot and no shine (a narrow cone drew a bright disc on the floor)
	moonShaft = spot(0xdde6ff, 0, 0, 0.62, 1.0, 0)
	moonShaft.light_specular = 0.0
	root.add_child(moonShaft); aim(moonShaft, Vector3(0, 34, 0), Vector3(0.5, 0, 0.3))
	moonDir = directional(0xb4bac6, 0)
	moonDir.shadow_enabled = true; moonDir.shadow_bias = 0.05; moonDir.shadow_normal_bias = 1.0
	moonDir.directional_shadow_max_distance = 60.0
	root.add_child(moonDir); aim(moonDir, Vector3(-60, 90, -50), Vector3(0, 30, 0))
	flashlight = spot(0xfff0d8, 0, 60, 0.48, 0.55, 0.7) # slow fall-off: a strong torch that throws down a corridor
	flashlight.light_projector = torchCookie()
	flashlight.shadow_enabled = true; flashlight.shadow_bias = 0.03; flashlight.shadow_normal_bias = 1.0
	root.add_child(flashlight)
	beam = TorchBeam.new(root, 0.48)
	quality = Quality.new(self)

## main.js updateFlashlight: the torch at pos aiming along dir, intensity k (0..1, 1 = 18).
func setFlashlight(pos: Vector3, dir: Vector3, k: float) -> void:
	aim(flashlight, pos, pos + dir * 8)
	setIntensity(flashlight, 18.0 * k)

## main.js updateLights after the pool: hemisphere, moonlight (+ its shadows while quality < Low)
## and fog easing toward their targets.
## Which render layers get the lit-floor fill (FloorBuilder.layerBit of each lit floor, plus layer 1
## for the lion, player and props while you stand on a lit floor). 0 = none.
func setLitFloors(mask: int) -> void:
	for l in litFill:
		l.light_cull_mask = mask; l.visible = mask != 0

func updateAmbient(dt: float, hemiT: float, outdoorsOrRoof: bool, fogC: Color, fogD: float, playerPos: Vector3 = Vector3.ZERO, _pf: int = 0) -> void:
	hemi += (hemiT - hemi) * minf(1.0, dt * 2)
	setIntensity(moonDir, MOON_DIR if outdoorsOrRoof else 0.0)
	moonDir.shadow_enabled = outdoorsOrRoof and quality.level < 2
	if outdoorsOrRoof: aim(moonDir, playerPos + Vector3(-120, 180, -100), playerPos)
	fogColor = fogColor.lerp(fogC, minf(1.0, dt * 2))
	setFogDensity(_fogDensity + (fogD - _fogDensity) * minf(1.0, dt * 2))

func setSSAO(on: bool) -> void:
	ssaoEnabled = on
	if env: env.ssao_enabled = on

static var _shaders := {}
static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var s := Shader.new(); s.code = code; _shaders[code] = s
	return _shaders[code]

# ------------------------------------------------------------------ lights in three.js units
## new THREE.PointLight(color, intensity, distance, decay)
static func point(color, intensity: float = 1.0, distance: float = 0.0, decay: float = 2.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = Mat.col(color)
	l.omni_range = distance if distance > 0 else 4096.0
	l.omni_attenuation = decay
	l.shadow_enabled = false
	setIntensity(l, intensity)
	return l

## new THREE.SpotLight(color, intensity, distance, angle, penumbra, decay)
static func spot(color, intensity: float = 1.0, distance: float = 0.0, angle: float = PI / 3, penumbra: float = 0.0, decay: float = 2.0) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.light_color = Mat.col(color)
	l.spot_range = distance if distance > 0 else 4096.0
	l.spot_attenuation = decay
	l.spot_angle = rad_to_deg(angle)
	l.spot_angle_attenuation = spotAttenuation(angle, penumbra)
	l.shadow_enabled = false
	setIntensity(l, intensity)
	return l

## Three's cone edge is smoothstep(cos(angle), cos(angle*(1-penumbra)), cos(theta)). Godot 4.7's is
## 1 - rim^(1/spot_angle_attenuation) with rim = (1-cos(theta))/(1-cos(angle)) (measured in
## tests/gfx_visual_test.gd). Least-squares fit over the cone: exponent ~1.19x the one that
## matches three's half-way point.
static func spotAttenuation(angle: float, penumbra: float) -> float:
	if penumbra <= 0.0: return 0.01
	var c0 := cos(angle)
	var c1 := cos(angle * (1.0 - penumbra))
	var rimMid := (1.0 - (c0 + c1) * 0.5) / (1.0 - c0)
	return clampf(log(rimMid) / log(0.5) / 1.19, 0.01, 20.0)

## new THREE.DirectionalLight(color, intensity). Aim it with aim(l, position, target).
static func directional(color, intensity: float = 1.0) -> DirectionalLight3D:
	var l := DirectionalLight3D.new()
	l.light_color = Mat.col(color)
	l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	l.directional_shadow_max_distance = 110.0
	setIntensity(l, intensity)
	return l

## light.intensity = I (three units: candela for point/spot, lux-like for directional).
## Three's physically based lights give albedo/PI * I; Godot's give albedo * energy.
static func setIntensity(l: Light3D, intensity: float) -> void:
	l.set_meta("I", intensity)
	l.light_energy = maxf(0.0, intensity) / PI
	l.visible = intensity > 0.0

static func getIntensity(l: Light3D) -> float: return l.get_meta("I", 0.0)

## Three's light.position + light.target.position: place a spot/directional light and point it.
static func aim(n: Node3D, pos: Vector3, target: Vector3) -> void:
	var d := target - pos
	if d.length_squared() < 1e-10: n.position = pos; return
	var up := Vector3.UP if absf(d.normalized().y) < 0.999 else Vector3.FORWARD
	n.transform = Transform3D(Basis.looking_at(d, up), pos)

# ------------------------------------------------------------------ torch cookie
## The torch's beam: a hot core, a softer halo, a faint ring at the edge and a few smudges
## from the lens, projected through the spotlight (SpotLight3D.light_projector).
static var _cookie: ImageTexture = null
## Made once per session (P7: 87 ms, and it was redone on every restart).
static func torchCookie() -> ImageTexture:
	if _cookie == null: _cookie = _makeTorchCookie()
	return _cookie

static func _makeTorchCookie() -> ImageTexture:
	var s := 256
	var stops := [[0.0, 255.0], [0.18, 250.0], [0.5, 205.0], [0.8, 175.0], [0.88, 215.0], [0.94, 120.0], [1.0, 0.0]]
	var smudges: Array = []
	for i in 7: # smudges on the lens
		var a := randf() * TAU
		var r := randf() * s * 0.33
		smudges.append(Vector3(s / 2.0 + cos(a) * r, s / 2.0 + sin(a) * r, 8 + randf() * 22))
	var data := PackedByteArray(); data.resize(s * s * 3)
	for y in s:
		for x in s:
			var px := x + 0.5
			var py := y + 0.5
			var t := U.hypot(px - s / 2.0, py - s / 2.0) / (s / 2.0)
			var v := 0.0
			if t < 1.0:
				for k in range(1, stops.size()):
					if t <= stops[k][0]:
						var u: float = (t - stops[k - 1][0]) / (stops[k][0] - stops[k - 1][0])
						v = lerpf(stops[k - 1][1], stops[k][1], u); break
			v /= 255.0
			for sm in smudges: # multiply by a radial gradient 215 -> 255 inside its square
				if absf(px - sm.x) <= sm.z and absf(py - sm.y) <= sm.z:
					var q := minf(1.0, U.hypot(px - sm.x, py - sm.y) / sm.z)
					v *= lerpf(215.0, 255.0, q) / 255.0
			# the values are linear light intensities; Godot decodes projectors as sRGB
			var e := int(round(clampf(Color(v, v, v).linear_to_srgb().r, 0.0, 1.0) * 255.0))
			var o := (y * s + x) * 3
			data[o] = e; data[o + 1] = e; data[o + 2] = e
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGB8, data)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ enhanceMaterials
## Walk the built scene once: relief (normal + roughness maps made from the colour texture's own
## detail) on tiled surfaces. Reflections need no per-material setup in Godot: every material gets
## the sky probe weighted by its roughness/metalness. Tiled = the material repeats its map
## (uv1_scale != 1) or the texture has meta "repeat" = true. Adds tangents to meshes that need them.
static var _relief := {}
static func enhanceMaterials(root: Node) -> void:
	var done := {}
	var stack: Array[Node] = [root]
	while stack.size():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mats: Array = []
		if mi.material_override: mats.append(mi.material_override)
		for i in mi.mesh.get_surface_count():
			var m = mi.get_surface_override_material(i)
			if m == null: m = mi.mesh.surface_get_material(i)
			if m: mats.append(m)
		var needTan := false
		for m in mats:
			if not (m is StandardMaterial3D): continue
			var sm: StandardMaterial3D = m
			if not done.has(sm):
				done[sm] = true
				_enhance(sm)
			if sm.normal_enabled: needTan = true
		if needTan: _ensureTangents(mi)

static func _enhance(m: StandardMaterial3D) -> void:
	var tex := m.albedo_texture
	if tex == null or m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or m.emission_enabled or m.normal_enabled: return
	if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: return
	if m.uv1_scale == Vector3.ONE and not tex.get_meta("repeat", false): return
	var strength := 0.7 if m.roughness < 0.4 else 2.2
	var rm := reliefMaps(tex, strength)
	if rm.is_empty(): return
	m.normal_enabled = true; m.normal_texture = rm.normal; m.normal_scale = 1.0
	m.roughness_texture = rm.rough
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED

static func reliefMaps(tex: Texture2D, strength: float) -> Dictionary:
	# keyed by the texture itself (an instance id can be reused by a new texture after a restart)
	var key := [tex, strength]
	if _relief.has(key): return _relief[key]
	var img := tex.get_image()
	if img == null or img.get_width() == 0: return {}
	img = img.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps()
	var w := img.get_width()
	var h := img.get_height()
	var lum: Image = img.duplicate(); lum.convert(Image.FORMAT_L8)
	# normal: Godot's bump-to-normal is a 1-texel difference; the JS Sobel is ~8x a 1-texel slope
	var nimg: Image = lum.duplicate(); nimg.convert(Image.FORMAT_RGBA8)
	nimg.bump_map_to_normal_map(strength * 8.0)
	nimg.generate_mipmaps()
	# roughness: 1 + (local mean - L) * 2.2, clamped to 0.35..1 (mean over a ~30 px neighbourhood)
	var L: PackedByteArray = lum.get_data()
	var blur: Image = lum.duplicate()
	blur.resize(maxi(1, w / 12), maxi(1, h / 12), Image.INTERPOLATE_BILINEAR)
	blur.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var M: PackedByteArray = blur.get_data()
	var R := PackedByteArray(); R.resize(w * h)
	for i in w * h:
		R[i] = int(clampf(1.0 + (M[i] - L[i]) / 255.0 * 2.2, 0.35, 1.0) * 255.0)
	var rimg := Image.create_from_data(w, h, false, Image.FORMAT_L8, R)
	rimg.generate_mipmaps()
	var out := {"normal": ImageTexture.create_from_image(nimg), "rough": ImageTexture.create_from_image(rimg)}
	_relief[key] = out
	return out

static func _ensureTangents(mi: MeshInstance3D) -> void:
	var am := mi.mesh as ArrayMesh
	if am == null: return
	var need := false
	for i in am.get_surface_count():
		if not (am.surface_get_format(i) & Mesh.ARRAY_FORMAT_TANGENT): need = true
	if not need: return
	var out := ArrayMesh.new()
	for i in am.get_surface_count():
		var st := SurfaceTool.new()
		st.create_from(am, i)
		if not (am.surface_get_format(i) & Mesh.ARRAY_FORMAT_TANGENT): st.generate_tangents()
		st.commit(out)
		out.surface_set_material(i, am.surface_get_material(i))
	mi.mesh = out

# ------------------------------------------------------------------ shaders
## The dim, mall-like light probe of makeEnvironment(): dark walls, rows of ceiling tubes, a glowing
## shopfront band, a neon band, a moonlit skylight (seen from the box centre), plus a faint
## sky/ground gradient (glancing sheen on floors).
const SKY_SHADER := """
shader_type sky;
uniform vec3 sky_col;
uniform vec3 ground_col;

vec3 mall(vec3 d) {
	vec3 col = vec3(0.00212, 0.00243, 0.00335);              // 0x07080b box
	if (d.y < -1e-4) {
		vec3 p = d * (-1.9 / d.y);
		if (abs(p.x) < 30.0 && abs(p.z) < 30.0) col = vec3(0.05);  // floor
	}
	if (d.y > 1e-4) {
		vec3 q = d * (11.95 / d.y);
		if (abs(q.x) < 8.0 && abs(q.z) < 8.0) col = vec3(0.12, 0.16, 0.3);   // skylight
		q = d * (11.8 / d.y);
		if (abs(q.x) < 30.0 && abs(q.z) < 30.0) {
			for (int i = -2; i <= 2; i++) {
				if (abs(q.x - float(i) * 9.0) < 0.25 && (abs(q.z + 12.0) < 3.0 || abs(q.z) < 3.0 || abs(q.z - 12.0) < 3.0))
					col = vec3(0.55, 0.6, 0.7);                       // ceiling tubes
			}
		}
	}
	// lit shopfronts and a neon band on the four walls
	if (abs(d.z) > 1e-4) {
		vec3 p = d * (29.3 / abs(d.z));
		if (abs(p.x) < 25.0 && p.y > 1.4 && p.y < 3.6) col = vec3(0.32, 0.22, 0.14);
		if (abs(p.x) < 15.0 && abs(p.y - 5.2) < 0.125) col = vec3(0.9, 0.2, 0.55);
	}
	if (abs(d.x) > 1e-4) {
		vec3 p = d * (29.3 / abs(d.x));
		if (abs(p.z) < 25.0 && p.y > 1.4 && p.y < 3.6) col = vec3(0.32, 0.22, 0.14);
		if (abs(p.z) < 15.0 && abs(p.y - 5.2) < 0.125) col = vec3(0.9, 0.2, 0.55);
	}
	return col;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	COLOR = mix(ground_col, sky_col, 0.5 * d.y + 0.5) + mall(d);
}
"""

## The view through night-vision goggles: the amplified picture in phosphor green, soft like an image
## tube, grainy, with faint scan lines and the round edge of the tube; bright light blooms out.
const NVG_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float on = 0.0;
uniform float flash = 0.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE * 1.6;
	vec3 c0 = texture(screen_tex, uv).rgb;
	vec3 c = c0 * 2.0 + texture(screen_tex, uv + vec2(px.x, 0.0)).rgb + texture(screen_tex, uv - vec2(px.x, 0.0)).rgb
		+ texture(screen_tex, uv + vec2(0.0, px.y)).rgb + texture(screen_tex, uv - vec2(0.0, px.y)).rgb;
	c /= 6.0;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	l = 1.0 - exp(-l * 2.4);                  // amplified, and saturating instead of clipping
	l = min(1.0, l + flash * 0.75);           // lightning floods the tubes
	float n = h(floor(uv / SCREEN_PIXEL_SIZE / 1.5) + fract(TIME * 13.7) * 91.0);
	l += (n - 0.5) * 0.14;                    // grain
	l *= 0.96 + 0.04 * sin(uv.y / SCREEN_PIXEL_SIZE.y * 1.4);   // scan lines
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 d = (uv - 0.5) * vec2(aspect / 1.35, 1.0);
	float vig = smoothstep(0.6, 0.46, length(d));                 // the tube's round edge
	vec3 g = vec3(0.32, 1.0, 0.42) * max(l, 0.0) + vec3(0.0, 0.025, 0.008);
	COLOR = vec4(mix(c0, g * vig, on), 1.0);
}
"""

## Colour grade, after tone mapping (display space): gentle S-curve, cool shadows / warm
## highlights, a touch of saturation, faint chromatic fringing toward the corners.
const GRADE_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float amount = 1.0;
uniform float aberration = 0.0016;
uniform float danger = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5; float r2 = dot(d, d);
	float ab = aberration * (1.0 + danger * 2.5) * r2 * 4.0;
	vec3 c;
	c.r = texture(screen_tex, uv + d * ab).r;
	c.g = texture(screen_tex, uv).g;
	c.b = texture(screen_tex, uv - d * ab).b;
	vec3 g = c;
	float l = dot(g, vec3(0.2126, 0.7152, 0.0722));
	g = mix(vec3(l), g, 1.12);                                   // saturation
	g = g * g * (3.0 - 2.0 * g) * 0.35 + g * 0.65;               // soft S-curve
	vec3 shadowTint = vec3(0.92, 1.0, 1.12), highTint = vec3(1.06, 1.0, 0.92);
	g *= mix(shadowTint, highTint, smoothstep(0.05, 0.6, l));    // split toning
	g += vec3(0.004, 0.006, 0.012) * (1.0 - smoothstep(0.0, 0.08, l)); // lifted, bluish blacks
	COLOR = vec4(mix(c, clamp(g, 0.0, 1.0), amount), 1.0);
}
"""
