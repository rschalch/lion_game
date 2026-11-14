class_name Quality
extends RefCounted
## Port of QUALITY / Quality (src/gfx.js): quality levels, and a governor that drops a level if
## the frame rate stays under ~40 for a few seconds.
## Godot mapping: ao -> SSAO; height -> the 3D render height in pixels (the browser's pixel ratio
## doesn't carry over to a full-screen window on a 5K display; FSR upscales to the window);
## bloomRes -> glow quality; lights -> LightPool size; shadow -> soft shadow filter quality.

const QUALITY := [
	{"name": "High", "ao": true, "height": 1080, "bloomRes": 0.5, "lights": 1.0, "shadow": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM},
	{"name": "Medium", "ao": false, "height": 900, "bloomRes": 0.5, "lights": 0.75, "shadow": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	{"name": "Low", "ao": false, "height": 720, "bloomRes": 0.35, "lights": 0.5, "shadow": RenderingServer.SHADOW_QUALITY_HARD},
]

var gfx: Gfx
var pool: LightPool = null:      # optional: main sets quality.pool = pool to scale the light count
	set(v):
		pool = v
		if gfx: apply()
var level := 0
var onChange: Callable
var acc := 0.0
var n := 0
var lowT := 0
var auto := true
## Set by Settings: a fixed 3D render scale for the chosen resolution (0 = follow the level).
var renderScale := 0.0

func _init(gfx_: Gfx, onChange_: Callable = Callable(), pool_: LightPool = null) -> void:
	onChange = onChange_; pool = pool_; gfx = gfx_
	apply()

func apply() -> void:
	var q: Dictionary = QUALITY[level]
	gfx.setSSAO(q.ao)
	var vp := gfx.get_viewport()
	if vp:
		var wh := maxf(1.0, DisplayServer.window_get_size().y)
		var s: float = renderScale if renderScale > 0.0 else minf(1.0, q.height / wh)
		vp.scaling_3d_scale = s
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if s >= 0.999 else Viewport.SCALING_3D_MODE_FSR
	RenderingServer.environment_glow_set_use_bicubic_upscale(q.bloomRes >= 0.5)
	RenderingServer.positional_soft_shadow_filter_set_quality(q.shadow)
	RenderingServer.directional_soft_shadow_filter_set_quality(q.shadow)
	if pool: pool.limit = maxi(4, int(round(pool.lights.size() * q.lights)))
	resize()

func resize() -> void:
	pass # Godot resizes its buffers itself

func cycle() -> String:
	auto = false; level = (level + 1) % QUALITY.size(); apply(); return QUALITY[level].name

## called every frame while playing: if the frame rate sits under ~40 for a few seconds, step down
func tick(dt: float) -> void:
	if not auto or level >= QUALITY.size() - 1: return
	acc += dt; n += 1
	if acc < 1: return
	var fps := n / acc
	acc = 0.0; n = 0
	lowT = lowT + 1 if fps < 40 else maxi(0, lowT - 1)
	if lowT >= 4:
		lowT = 0; level += 1; apply()
		if onChange.is_valid(): onChange.call(QUALITY[level].name)

var name: String:
	get: return QUALITY[level].name
