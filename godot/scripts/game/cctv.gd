class_name Cctv
extends Node3D
## The security feed in Operations: a camera high over the atrium, looking at the gate of the show
## cage, shown on the middle screen of the monitor wall's top row.
## The screen stays dark until the power is back (powered). The camera is a second view of the
## mall, so it only draws when it is watched: every frame while `live` (the power-on cutscene,
## power_cut.gd), else one frame a second while you stand in Operations.

const SIZE := Vector2i(816, 480)   # the screen is 1.7 x 1.0 m (WP.buildOps)
const SCREEN_W := 1.6
const SCREEN_H := 0.94
const SCREEN_LX := 6.0             # where it hangs, in the Operations slot: across, depth, height
const SCREEN_LD := C.DEPTH - 0.4
const SCREEN_Y := 2.6
const WARM := 0.9                  # seconds from dark through static to a picture
const LOW_LIGHT := 1.35             # the camera's gain over the game's exposure

var vp: SubViewport
var cam: Camera3D
var screen: MeshInstance3D
var mat: ShaderMaterial
var centre := Vector3.ZERO   # the middle of the screen
var normal := Vector3.ZERO   # out of the screen, into the room
var powered := false
var live := false
var on := 0.0                # 0 dark .. 1 picture
var lamp: SpotLight3D
var _refresh := 0.0
var _clock: Label
var _rec: Label

func _init() -> void:
	name = "Cctv"
	var a: Dictionary = C.slotPt(C.OPS_SLOT, SCREEN_LX, SCREEN_LD)
	var b: Dictionary = C.slotPt(C.OPS_SLOT, SCREEN_LX, SCREEN_LD - 1.0)
	normal = Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	centre = Vector3(a.x, C.OPS.f * C.H + SCREEN_Y, a.z) + normal * 0.06

	vp = SubViewport.new()
	vp.size = SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	cam = Camera3D.new()
	cam.fov = 38.0; cam.near = 0.3; cam.far = 140.0
	cam.environment = _environment()
	vp.add_child(cam)
	cam.current = true
	_overlay()

	var q := QuadMesh.new(); q.size = Vector2(SCREEN_W, SCREEN_H)
	var sh := Shader.new(); sh.code = SCREEN_SHADER
	mat = ShaderMaterial.new(); mat.shader = sh
	mat.set_shader_parameter("feed", vp.get_texture())
	mat.set_shader_parameter("lines", float(SIZE.y) * 0.25)
	screen = MeshInstance3D.new(); screen.mesh = q; screen.material_override = mat
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var x := Vector3.UP.cross(normal)
	screen.transform = Transform3D(Basis(x, Vector3.UP, normal), centre)
	screen.visible = false
	add_child(screen)

## Where the camera hangs and what it looks at (world.cage: the gate is on its west side).
func aim(cage: Dictionary) -> void:
	var y0: float = cage.f * C.H
	var gate := Vector3(cage.x - cage.bx, y0, cage.z)
	# low enough to see the gate under the show's neon sign, which hangs right over it
	var pos := gate + Vector3(-10.5, 3.6, 6.0)
	var at := gate + Vector3(0.6, 2.2, -0.2)
	cam.transform = Transform3D(Basis.looking_at(at - pos, Vector3.UP), pos)
	# its lamp: the gate is at the edge of the show's spotlight, and the camera has to see what
	# comes through it. Only lit while the picture is being drawn (you can't see the atrium from
	# Operations), and only on the ground floor and the lion.
	if lamp == null:
		lamp = Gfx.spot(0xdfe8ff, 260.0, 34.0, 0.42, 0.7, 1.4)
		lamp.light_cull_mask = FloorBuilder.layerBit(cage.f) | Lion.LIGHT_LAYER
		lamp.visible = false
		add_child(lamp)
	Gfx.aim(lamp, pos, at)

## A security camera sees in the dark better than you do: no fog, some gain, a flat grey ambient.
func _environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.01, 0.012, 0.016)
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_white = Gfx.ACES_WHITE
	e.tonemap_exposure = Gfx.EXPOSURE * Gfx.ACES_EXPOSURE_K * LOW_LIGHT
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.66, 0.72)
	e.ambient_light_energy = 0.3
	return e

## What the recorder burns into the picture: camera name, REC, the time.
func _overlay() -> void:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Menlo", "SF Mono", "Monaco", "Consolas", "DejaVu Sans Mono", "monospace"])
	sf.font_weight = 700
	var mk := func(text: String, corner: int, color: Color) -> Label:
		var l := Label.new(); l.text = text
		l.add_theme_font_override("font", sf); l.add_theme_font_size_override("font_size", 22)
		l.add_theme_color_override("font_color", color)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9)); l.add_theme_constant_override("outline_size", 6)
		vp.add_child(l)
		l.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, 20)
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN if corner in [Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_RIGHT] else Control.GROW_DIRECTION_END
		l.grow_vertical = Control.GROW_DIRECTION_BEGIN if corner in [Control.PRESET_BOTTOM_LEFT, Control.PRESET_BOTTOM_RIGHT] else Control.GROW_DIRECTION_END
		return l
	mk.call("CAM 04 · ATRIUM · STAGE", Control.PRESET_TOP_LEFT, Color(0.92, 0.95, 0.92))
	_rec = mk.call("● REC", Control.PRESET_TOP_RIGHT, Color(1.0, 0.25, 0.2))
	_clock = mk.call("00:07:00", Control.PRESET_BOTTOM_LEFT, Color(0.92, 0.95, 0.92))

## The run starts over, or a save is loaded: the screen as the power says, no warm-up.
func reset(power: bool) -> void:
	powered = power; live = false; on = 1.0 if power else 0.0
	if lamp: lamp.visible = false
	_refresh = 0.0
	_show()

func _show() -> void:
	screen.visible = on > 0.0
	mat.set_shader_parameter("on", on)

## watching: you stand in Operations. clock: seconds since closing time (the game's clock).
func update(dt: float, watching: bool, clock: float) -> void:
	var was := on
	on = move_toward(on, 1.0 if powered else 0.0, dt / WARM)
	if on != was: _show()
	var drawing := on > 0.0 and (live or watching)
	if lamp and lamp.visible != drawing: lamp.visible = drawing
	if not drawing:
		if vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_refresh = 0.0   # a fresh frame the moment you walk back in
		return
	var s := int(clock) + 7 * 60   # the mall closed at 00:07
	_clock.text = "%02d:%02d:%02d" % [(s / 3600) % 24, (s / 60) % 60, s % 60]
	_rec.visible = fmod(clock, 1.2) < 0.75
	if live: vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	else:
		if vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_refresh -= dt
		if _refresh <= 0.0:
			_refresh = 1.0
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE

## A cheap security monitor: washed-out colour, scan lines, noise, a slow roll bar, dark corners.
## on: 0 dark, then static, then the picture.
const SCREEN_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform sampler2D feed : source_color, filter_linear, repeat_disable;
uniform float on = 0.0;
uniform float lines = 240.0;
float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
void fragment() {
	vec2 uv = UV;
	float t = TIME;
	float fr = floor(t * 24.0);
	float n = hash(floor(FRAGCOORD.xy) + vec2(fr * 37.0, fr * 17.0));   // grain the size of your screen's pixels
	// now and then a line tears sideways
	float tear = step(0.992, hash(vec2(floor(uv.y * 60.0), floor(t * 9.0) * 13.0))) * 0.012;
	vec3 c = texture(feed, vec2(uv.x + tear, uv.y)).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 0.75) * vec3(0.95, 1.0, 0.97);
	// scan lines, fading out where they are too fine for the screen you see them on (no moire)
	float fine = clamp(1.0 - fwidth(uv.y * lines) * 2.5, 0.0, 1.0);
	c *= 1.0 - 0.12 * fine * (0.5 - 0.5 * sin(uv.y * lines * 6.28318));
	float bar = smoothstep(0.06, 0.0, abs(fract(uv.y + t * 0.11) - 0.5));
	c += bar * 0.035;
	c += (n - 0.5) * 0.018;
	c = mix(vec3(n) * 0.55, c, smoothstep(0.45, 1.0, on));
	c *= smoothstep(0.0, 0.3, on);
	vec2 v = uv - 0.5;
	c *= 1.0 - dot(v, v) * 0.6;
	// a lit screen in a dark room: lifted, so the game's own tone curve doesn't crush it
	ALBEDO = pow(max(c, vec3(0.0)), vec3(0.68)) * 1.4;
}
"""
