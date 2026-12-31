extends Node
## Input actions, device detection and button prompts. Controller first: the layout follows common
## third-person action games, so Steam Input's default "Gamepad" template works without changes.

signal device_changed(pad: bool)
signal pad_lost(id: int)

const MAP := {
	# action: [keys / mouse, pad buttons / axes, label]
	"move_forward": [[KEY_W], ["LY-"], "Move forward"],
	"move_back": [[KEY_S], ["LY+"], "Move back"],
	"move_left": [[KEY_A], ["LX-"], "Move left"],
	"move_right": [[KEY_D], ["LX+"], "Move right"],
	"look_up": [[], ["RY-"], "Look up"],
	"look_down": [[], ["RY+"], "Look down"],
	"look_left": [[], ["RX-"], "Look left"],
	"look_right": [[], ["RX+"], "Look right"],
	"punch": [["M1"], ["RT"], "Punch"],
	"slam": [["M2"], [JOY_BUTTON_RIGHT_SHOULDER], "Ground slam (hold)"],
	"magnet": [[KEY_F], ["LT"], "Magnet cannon (hold)"],
	"scan": [[KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], "Survey pulse, call bots (hold)"],
	"wave": [[KEY_R], [JOY_BUTTON_Y], "Kinetic wave"],
	"interact": [[KEY_E], [JOY_BUTTON_X], "Interact"],
	"jump": [[KEY_SPACE], [JOY_BUTTON_A], "Jump"],
	"dash": [[KEY_CTRL], [JOY_BUTTON_B], "Dash"],
	"sprint": [[KEY_SHIFT], [JOY_BUTTON_LEFT_STICK], "Sprint"],
	"view": [[KEY_V], [JOY_BUTTON_RIGHT_STICK], "First / third person"],
	"zoom_in": [["WU"], [JOY_BUTTON_DPAD_RIGHT], "Zoom in"],
	"zoom_out": [["WD"], [JOY_BUTTON_DPAD_LEFT], "Zoom out"],
	"recall": [[KEY_B], [JOY_BUTTON_DPAD_UP], "Return to Drop-off"],
	"map": [[KEY_M], [JOY_BUTTON_DPAD_DOWN], "City map"],
	"upgrades": [[KEY_TAB], [JOY_BUTTON_BACK], "Upgrades"],
	"pin": [[KEY_P], [JOY_BUTTON_Y], "Pin an upgrade as your goal"],      # only in the upgrade web
	"pause": [[KEY_ESCAPE], [JOY_BUTTON_START], "Pause"],
	# Photo mode. The city is paused there, so these can share buttons with the ones above.
	"photo_take": [["M1", KEY_ENTER], [JOY_BUTTON_A], "Take photo"],
	"photo_reset": [[KEY_R], [JOY_BUTTON_Y], "Reset view"],
	"photo_help": [[KEY_H], [JOY_BUTTON_X], "Hide help"],
	"photo_up": [[KEY_SPACE], ["RT"], "Camera up"],
	"photo_down": [[KEY_CTRL], ["LT"], "Camera down"],
	"photo_roll_left": [[KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], "Roll left"],
	"photo_roll_right": [[KEY_E], [JOY_BUTTON_RIGHT_SHOULDER], "Roll right"],
}
const UI := ["ui_left", "ui_right", "ui_up", "ui_down", "ui_accept", "ui_cancel", "ui_tab_left", "ui_tab_right"]
const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_DPAD_UP: "D-UP", JOY_BUTTON_DPAD_DOWN: "D-DOWN", JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
	JOY_BUTTON_BACK: "VIEW", JOY_BUTTON_START: "MENU"}
const AXES := {"LX": JOY_AXIS_LEFT_X, "LY": JOY_AXIS_LEFT_Y, "RX": JOY_AXIS_RIGHT_X, "RY": JOY_AXIS_RIGHT_Y, "LT": JOY_AXIS_TRIGGER_LEFT, "RT": JOY_AXIS_TRIGGER_RIGHT}

const KEYBOARD := -1
const STICK_DEADZONE := .25

var game_mode := OS.get_environment("SteamGamepadUI") == "1" or "gamescope" in OS.get_environment("XDG_CURRENT_DESKTOP")

var pad := false
var pad_id := 0
var _sticks := {}                # device -> left and right stick positions
var seats: Array[int] = []           ## split screen: the device of each player, a pad number or KEYBOARD. Empty when alone.
var _lost: Array[int] = []           ## seats whose pad went away


func _enter_tree() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for a in MAP:
		if not InputMap.has_action(a):
			InputMap.add_action(a, STICK_DEADZONE if a.begins_with("look") or a.begins_with("move") else .4)
		for k in MAP[a][0]:
			InputMap.action_add_event(a, _kb(k))
		for b in MAP[a][1]:
			InputMap.action_add_event(a, _joy(b))
	# Menus: Godot binds only the D-pad and left stick to ui_* by default. Add A to select and B to go back.
	InputMap.action_add_event("ui_accept", _joy(JOY_BUTTON_A))
	InputMap.action_add_event("ui_cancel", _joy(JOY_BUTTON_B))
	# Tab switching on the shoulders.
	for p in [["ui_tab_left", JOY_BUTTON_LEFT_SHOULDER, KEY_Q], ["ui_tab_right", JOY_BUTTON_RIGHT_SHOULDER, KEY_E]]:
		InputMap.add_action(p[0])
		InputMap.action_add_event(p[0], _joy(p[1]))
		InputMap.action_add_event(p[0], _kb(p[2]))


func _ready() -> void:
	# A console player may never touch a keyboard, so show pad prompts from the start when one is present.
	for id in Input.get_connected_joypads():
		_use(true, id)
		break
	Input.joy_connection_changed.connect(func(id: int, on: bool):
		if on:
			_use(true, id)
			_reseat(id)
			return
		_sticks.erase(id)
		if seats.is_empty():
			if pad and id == pad_id:
				var others := Input.get_connected_joypads()
				others.erase(id)
				_use(not others.is_empty(), id if others.is_empty() else others[0])
				pad_lost.emit(id)
		elif id in seats:
			_lost.append(seats.find(id))
			pad_lost.emit(id))


## Split screen: give each player a device. An empty list goes back to one player with every device.
func seat_players(devices: Array[int]) -> void:
	seats = devices.duplicate()
	_lost.clear()
	for i in 2:
		for a in MAP.keys() + UI:
			var n := "p%d_%s" % [i, a]
			if InputMap.has_action(n):      # it stays, because the old players still run until the end of the frame
				InputMap.action_erase_events(n)
			else:
				InputMap.add_action(n, InputMap.action_get_deadzone(a))
			if i >= seats.size():
				continue
			for b in InputMap.action_get_events(a):
				var joy := b is InputEventJoypadButton or b is InputEventJoypadMotion
				if joy != (seats[i] == KEYBOARD):
					var e: InputEvent = b.duplicate()
					if joy:
						e.device = seats[i]
					InputMap.action_add_event(n, e)


## A player's controller went away and nothing has replaced it.
func seat_lost() -> bool:
	return not _lost.is_empty()


## The player whose device sent this action, or -1.
func seat_of(e: InputEvent, a: String) -> int:
	for i in seats.size():
		if e.is_action("p%d_%s" % [i, a]):
			return i
	return -1


## A pad came back, or another device takes its place.
func _reseat(id: int) -> void:
	if _lost.is_empty() or (id in seats and not seats.find(id) in _lost):
		return
	var s := seats.find(id) if id in seats else _lost[0]
	var still := _lost.filter(func(k): return k != s)
	var devices := seats.duplicate()
	devices[s] = id
	seat_players(devices)
	_lost.assign(still)


func _use(p: bool, id := pad_id) -> void:
	pad_id = id
	if p != pad:
		pad = p
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			show_cursor()
		device_changed.emit(pad)


## Leave mouse capture for a menu. The pointer stays hidden while a pad is in use.
func show_cursor() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pad else Input.MOUSE_MODE_VISIBLE


func _kb(k: Variant) -> InputEvent:
	if k is String:
		var m := InputEventMouseButton.new()
		m.button_index = {"M1": MOUSE_BUTTON_LEFT, "M2": MOUSE_BUTTON_RIGHT, "WU": MOUSE_BUTTON_WHEEL_UP, "WD": MOUSE_BUTTON_WHEEL_DOWN}[k]
		return m
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _joy(b: Variant) -> InputEvent:
	if b is String:
		var m := InputEventJoypadMotion.new()
		m.axis = AXES[b.substr(0, 2)]
		m.axis_value = -1.0 if b.ends_with("-") else 1.0
		m.device = -1
		return m
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.device = -1
	return e


func _input(e: InputEvent) -> void:
	if seat_lost() and e.is_action_pressed("ui_accept"):      # a device that nobody uses takes the free seat
		var id: int = e.device if e is InputEventJoypadButton else KEYBOARD
		if not id in seats and (e is InputEventJoypadButton or (e is InputEventKey and (not game_mode or e.shift_pressed))):
			_reseat(id)
	if e is InputEventJoypadMotion:
		# Seat.move and Seat.look use a circular dead zone. Two small axis values can move diagonally.
		if e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			if not _sticks.has(e.device):
				_sticks[e.device] = [Vector2.ZERO, Vector2.ZERO]
			var side := 0 if e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] else 1
			var component := 0 if e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X] else 1
			_sticks[e.device][side][component] = e.axis_value
			if _sticks[e.device][side].length() > STICK_DEADZONE:
				_use(true, e.device)
		elif absf(e.axis_value) > .5:
			_use(true, e.device)
	elif e is InputEventJoypadButton and e.pressed:
		_use(true, e.device)
	elif (e is InputEventKey or e is InputEventMouseButton) and e.is_pressed() and not e.is_echo():
		_use(false)
	elif e is InputEventMouseMotion and e.relative.length() > 6 and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_use(false)   # not in play: Steam Input sends trackpad and gyro aim as mouse motion


## Short name of the button that triggers an action on the device in use.
func glyph(action: String, on_pad := pad) -> String:
	var d: Array = MAP[action]
	if on_pad:
		var b = d[1][0]
		return PAD_NAMES.get(b, "?") if not b is String else b.trim_suffix("+").trim_suffix("-")
	if d[0].is_empty():
		return ""
	var k = d[0][0]
	if k is String:
		return {"M1": "LMB", "M2": "RMB", "WU": "WHEEL", "WD": "WHEEL"}[k]
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(k) if DisplayServer.get_name() != "headless" else k).to_upper()


func rumble(weak: float, strong: float, time: float) -> void:
	if pad and Game.settings.rumble:
		Input.start_joy_vibration(pad_id, weak, strong, time)
