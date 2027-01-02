class_name Seat
## The controls of one player. Alone, a player uses every device. In split screen each player has one device,
## and Controls binds a copy of each action to it.

var index := -1                      ## -1 = alone, else the place in Controls.seats
var _names := {}


func _init(i := -1) -> void:
	index = i
	for a in Controls.MAP.keys() + Controls.UI:
		_names[a] = StringName(a if i < 0 else "p%d_%s" % [i, a])


## The input action to ask Godot for.
func act(a: String) -> StringName:
	return _names[a]


func pressed(a: String) -> bool:
	return Input.is_action_pressed(_names[a])


func just(a: String) -> bool:
	return Input.is_action_just_pressed(_names[a])


## Does the player touch any control? Not the mouse, which has no action.
func active() -> bool:
	return Controls.MAP.keys().any(func(a: String) -> bool: return pressed(a) or just(a))


## A held menu shortcut cannot keep an unattended robot earning Uptime.
func playing() -> bool:
	if move() != Vector2.ZERO or look() != Vector2.ZERO or pressed("punch"):
		return true
	for action in ["slam", "magnet", "scan", "wave", "interact", "jump", "dash", "view", "zoom_in", "zoom_out", "recall"]:
		if just(action):
			return true
	return false


func move() -> Vector2:
	return Input.get_vector(_names.move_left, _names.move_right, _names.move_forward, _names.move_back)


func look() -> Vector2:
	return Input.get_vector(_names.look_left, _names.look_right, _names.look_up, _names.look_down)


func pad() -> bool:
	return Controls.pad if index < 0 or index >= Controls.seats.size() else Controls.seats[index] != Controls.KEYBOARD


## May mouse motion turn this player's camera?
func mouse() -> bool:
	return index < 0 or not pad()


func glyph(a: String) -> String:
	return Controls.glyph(a, pad())


func rumble(weak: float, strong: float, time: float) -> void:
	if index < 0:
		Controls.rumble(weak, strong, time)
	elif index < Controls.seats.size() and pad() and Game.settings.rumble:
		Input.start_joy_vibration(Controls.seats[index], weak, strong, time)
