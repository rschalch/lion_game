class_name Settings
extends RefCounted
## Player settings (Godot version only): display mode, render resolution, graphics quality and
## vsync. Saved to user://settings.cfg and applied at start-up.
##   display:    "fullscreen" | "windowed"
##   resolution: 0 = automatic (follows the graphics quality), else the 3D render height in pixels
##               (capped at the window's height; the HUD always draws at full resolution)
##   graphics:   "auto" | 0 (High) | 1 (Medium) | 2 (Low)
##   vsync:      true | false
##   grain:      film-grain overlay (off by default)
##   relief:     normal + roughness maps baked from tiled textures (off by default; takes effect
##               on the next start or restart)
##   difficulty: "easy" | "medium" | "hard": how far the lion sees you (Lion.SIGHT); medium by default

static var PATH := "user://settings.cfg"   # tests point it at a file of their own
const HEIGHTS := [2160, 1800, 1440, 1200, 1080, 900, 768, 720, 540]

var display := "fullscreen"
var resolution := 0
var graphics = "auto"
var vsync := true
var grain := false
var relief := false
var difficulty := "medium"
var hud: Hud   # set by main, for the grain overlay
var quality: Quality

func _init(quality_: Quality) -> void:
	quality = quality_
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		# the file can be hand-edited: anything of the wrong type or out of range keeps the default
		var d = cf.get_value("video", "display", display)
		if d is String and d in ["fullscreen", "windowed"]: display = d
		var r = cf.get_value("video", "resolution", resolution)
		if (r is int or r is float) and r >= 0: resolution = int(r)
		var g = cf.get_value("video", "graphics", graphics)
		if g is String and g == "auto": graphics = g
		elif (g is int or g is float) and int(g) >= 0 and int(g) < Quality.QUALITY.size(): graphics = int(g)
		for k in ["vsync", "grain", "relief"]:
			var b = cf.get_value("video", k, get(k))
			if b is bool: set(k, b)
		var df = cf.get_value("game", "difficulty", difficulty)
		if df is String and Lion.SIGHT.has(df): difficulty = df

func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("video", "display", display)
	cf.set_value("video", "resolution", resolution)
	cf.set_value("video", "graphics", graphics)
	cf.set_value("video", "vsync", vsync)
	cf.set_value("video", "grain", grain)
	cf.set_value("video", "relief", relief)
	cf.set_value("game", "difficulty", difficulty)
	cf.save(PATH)

## Called first thing in main (before the ~6 s mall build), so the game opens full screen.
static func applyDisplayEarly() -> void:
	var cf := ConfigFile.new()
	var d = "fullscreen"
	if cf.load(PATH) == OK: d = cf.get_value("video", "display", d)
	if d == "fullscreen": DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

## Apply everything (start-up, and after each change in the settings screen).
func apply() -> void:
	var mode := DisplayServer.window_get_mode()
	if display == "fullscreen":
		if mode != DisplayServer.WINDOW_MODE_FULLSCREEN and mode != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		_sizeWindow()
		# macOS animates out of full screen and can drop a resize made during the animation:
		# size it again once the transition is over
		var tree := Engine.get_main_loop() as SceneTree
		if tree: tree.create_timer(0.8, true, false, true).timeout.connect(_sizeWindow)
	if hud: hud.el.grain.visible = grain
	Lion.difficulty = difficulty
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	if graphics is String:
		quality.auto = true
	else:
		quality.auto = false; quality.level = int(graphics)
	applyResolution()

## A 16:9 window at most 80 % of the usable screen in both directions (ultrawide screens are
## limited by their height).
static func windowSize(usable: Vector2i) -> Vector2i:
	var w := minf(usable.x * 0.8, usable.y * 0.8 * 16.0 / 9.0)
	return Vector2i(int(w), int(w * 9.0 / 16.0))

func _sizeWindow() -> void:
	if display != "windowed" or DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED: return
	var scr := DisplayServer.screen_get_usable_rect()
	var sz := windowSize(scr.size)
	DisplayServer.window_set_size(sz)
	DisplayServer.window_set_position(scr.position + (scr.size - sz) / 2)

## P during play steps the quality level: keep the setting in step (and saved), or the next
## change in the settings screen would put the old one back.
func syncFromQuality() -> void:
	graphics = "auto" if quality.auto else quality.level
	save()

## The render scale for the chosen resolution; called again whenever the window changes size.
func applyResolution() -> void:
	var h := DisplayServer.window_get_size().y
	quality.renderScale = 0.0 if resolution <= 0 or h <= 0 else minf(1.0, float(resolution) / h)
	quality.apply()

## Choices for the settings screen: [[label, value], ...] and the index of the current one.
func displayChoices() -> Array: return [["Full screen", "fullscreen"], ["Window", "windowed"]]
func graphicsChoices() -> Array: return [["Auto (adapts to keep 60 fps)", "auto"], ["High", 0], ["Medium", 1], ["Low", 2]]
func grainChoices() -> Array: return [["Off", false], ["On", true]]
func reliefChoices() -> Array: return [["Off", false], ["On (after a restart)", true]]
func difficultyChoices() -> Array: return [["Easy", "easy"], ["Medium", "medium"], ["Hard (a real lion's eyes)", "hard"]]
func vsyncChoices() -> Array: return [["On", true], ["Off", false]]
func resolutionChoices() -> Array:
	var ws := DisplayServer.window_get_size()
	var aspect := float(ws.x) / maxf(1.0, ws.y)
	var out := [["Auto (follows graphics quality)", 0], ["%d × %d (native)" % [ws.x, ws.y], ws.y]]
	for h in HEIGHTS:
		if h < ws.y - 8: out.append(["%d × %d" % [roundi(h * aspect), h], h])
	if resolution > 0 and not out.any(func(c): return c[1] == resolution):
		out.append(["%d × %d" % [roundi(resolution * aspect), resolution], resolution])
	return out

func current(key: String):
	match key:
		"display": return display
		"resolution": return resolution if resolution < DisplayServer.window_get_size().y - 8 or resolution <= 0 else DisplayServer.window_get_size().y
		"graphics": return "auto" if quality.auto else quality.level
		"vsync": return vsync
		"grain": return grain
		"relief": return relief
		"difficulty": return difficulty
	return null

func set_value(key: String, v) -> void:
	match key:
		"display": display = v
		"resolution": resolution = v
		"graphics":
			graphics = v
			if v is String: quality.level = 0   # auto starts again from High
		"vsync": vsync = v
		"grain": grain = v
		"relief": relief = v
		"difficulty": difficulty = v
	apply()
	save()
