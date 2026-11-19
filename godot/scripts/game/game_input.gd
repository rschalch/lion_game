class_name GameInput
extends Node
## Port of src/input.js. Keyboard state by DOM `e.code` names ("KeyW", "ShiftLeft", "Space",
## "Digit1", "Backquote", "ArrowUp", ...), mouse deltas while the pointer is locked
## (= Input.MOUSE_MODE_CAPTURED). Add it to the tree; call endFrame() once per frame.
## Like the browser's pointer lock, Escape and losing window focus release the lock.

var keys := {}       # code -> true while held
var pressed := {}    # code -> true until consumed or endFrame()
var dx := 0.0
var dy := 0.0
var locked := false
var onLockChange: Callable = Callable()   # func(locked: bool)
var onFocusLost: Callable = Callable()    # func(): the window lost focus (with or without the lock)

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func lock() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_sync_lock()

func unlock() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_sync_lock()

func down(code: String) -> bool: return keys.has(code)

func consume(code: String) -> bool:
	if pressed.has(code):
		pressed.erase(code); return true
	return false

func endFrame() -> void:
	dx = 0.0; dy = 0.0; pressed.clear()

## Simulated key events (tests, scripted demos).
func press(code: String) -> void:
	keys[code] = true; pressed[code] = true
func release(code: String) -> void:
	keys.erase(code)

func _sync_lock() -> void:
	var l := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if l == locked: return
	locked = l
	keys.clear()
	if onLockChange.is_valid(): onLockChange.call(locked)

func _process(_dt: float) -> void:
	_sync_lock()

func _input(e: InputEvent) -> void:
	if e is InputEventKey:
		var k := e as InputEventKey
		var code := codeOf(k)
		if code == "": return
		if k.pressed:
			if k.echo: return
			keys[code] = true; pressed[code] = true
			if code == "Escape" and locked: unlock()   # the browser drops pointer lock on Esc
		else:
			keys.erase(code)
	elif e is InputEventMouseMotion:
		if not locked: return
		# browser movementX is in CSS pixels: undo the HiDPI scale
		var m := e as InputEventMouseMotion
		var s := maxf(1.0, DisplayServer.screen_get_scale())
		dx += m.screen_relative.x / s; dy += m.screen_relative.y / s

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		keys.clear()
		if locked: unlock()
		if onFocusLost.is_valid(): onFocusLost.call()

const _NAMED := {
	KEY_SPACE: "Space", KEY_TAB: "Tab", KEY_ESCAPE: "Escape", KEY_ENTER: "Enter", KEY_KP_ENTER: "NumpadEnter",
	KEY_BACKSPACE: "Backspace", KEY_UP: "ArrowUp", KEY_DOWN: "ArrowDown", KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight",
	KEY_QUOTELEFT: "Backquote", KEY_MINUS: "Minus", KEY_EQUAL: "Equal", KEY_BRACKETLEFT: "BracketLeft",
	KEY_BRACKETRIGHT: "BracketRight", KEY_BACKSLASH: "Backslash", KEY_SEMICOLON: "Semicolon", KEY_APOSTROPHE: "Quote",
	KEY_COMMA: "Comma", KEY_PERIOD: "Period", KEY_SLASH: "Slash", KEY_CAPSLOCK: "CapsLock", KEY_DELETE: "Delete",
	KEY_INSERT: "Insert", KEY_HOME: "Home", KEY_END: "End", KEY_PAGEUP: "PageUp", KEY_PAGEDOWN: "PageDown",
}

## The DOM KeyboardEvent.code for a Godot key event (physical key, layout independent like e.code).
static func codeOf(k: InputEventKey) -> String:
	var kc: int = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
	if kc >= KEY_A and kc <= KEY_Z: return "Key" + char(kc)
	if kc >= KEY_0 and kc <= KEY_9: return "Digit" + char(kc)
	if kc >= KEY_KP_0 and kc <= KEY_KP_9: return "Numpad%d" % (kc - KEY_KP_0)
	if kc >= KEY_F1 and kc <= KEY_F12: return "F%d" % (kc - KEY_F1 + 1)
	var right := k.location == KEY_LOCATION_RIGHT
	match kc:
		KEY_SHIFT: return "ShiftRight" if right else "ShiftLeft"
		KEY_CTRL: return "ControlRight" if right else "ControlLeft"
		KEY_ALT: return "AltRight" if right else "AltLeft"
		KEY_META: return "MetaRight" if right else "MetaLeft"
	return _NAMED.get(kc, "")
