class_name CamFlight
extends Node
## A short camera flight that leaves the player's own view and comes back to it. Any button skips.
## Meanwhile the robot stands still, takes no input and uses no power (Player.locked() and Player._power() look at Player.flight).
## CamRig keeps running underneath, so there is always a fresh view to return to.

signal returning              ## the camera leaves the path, at the end or on a skip
signal finished

const DEAF := 1.0             ## seconds in which a press does nothing: the player is still smashing
const LEG := 1.3              ## seconds to leave the robot, and to come back
const SKIP_LEG := .5
const TRIGGERS := {JOY_AXIS_TRIGGER_LEFT: "magnet", JOY_AXIS_TRIGGER_RIGHT: "punch"}
const FAR := 70.0             ## a longer way than this is a cut, not a glide

var player: Player
var seconds := 6.0
var path: Callable            ## 0..1 -> Transform3D of the camera
var fov := 60.0
var dark := 0.0               ## the HUD draws this much black, for the cuts
var caption := ""             ## a line of text that the HUD shows, and how visible it is
var caption_a := 0.0
var away := false             ## the camera has left the robot, so a first-person player must see the body
var _t := 0.0
var _legs := {}               ## out and back: {start, time, from (weight), cut}
var _held := {}               ## triggers that are down: they send events for as long as they move


## from_view: false starts on the path at once, for a scene that does not begin with the player.
static func start(p: Player, time: float, along: Callable, from_view := true) -> CamFlight:
	var f := CamFlight.new()
	f.player = p
	f.seconds = time
	f.path = along
	f.process_priority = 1      # after CamRig has placed the camera
	p.flight = f
	Sfx.loop("magnet_loop", false)      # a locked player no longer switches it off
	p.add_child(f)
	if from_view:
		f._leg("out", LEG, 0.0)
	return f


func _ready() -> void:
	for a in TRIGGERS:
		if player.seat.pressed(TRIGGERS[a]):
			_held[a] = true


func can_skip() -> bool:
	return _t >= DEAF and dark == 0.0 and not _legs.has("back")


func skip() -> void:
	_leg("back", SKIP_LEG, _weight())


## Swallows every press, so that none of them opens a menu or acts after the flight.
func _input(e: InputEvent) -> void:
	if e is InputEventJoypadMotion:
		if not TRIGGERS.has(e.axis):
			return
		var was := _held.has(e.axis)
		if e.axis_value < .3:
			_held.erase(e.axis)
		if was or e.axis_value < .5:
			return
		_held[e.axis] = true
	elif e is InputEventMouseButton:
		if not e.pressed or e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return
	elif not (e is InputEventKey or e is InputEventJoypadButton) or not e.is_pressed() or e.is_echo():
		return
	get_viewport().set_input_as_handled()
	if can_skip():
		skip()


func _process(dt: float) -> void:
	_t += dt
	if not _legs.has("back") and _t >= seconds - LEG:
		_leg("back", LEG, _weight())
	var cam := player.cam.cam
	var home := cam.global_transform
	var w := _weight()
	var to := _goal()
	cam.global_transform = Transform3D(Basis(home.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), w)), _between(home.origin, to.origin, w))
	cam.fov = lerpf(Game.settings.fov, fov, w)
	away = cam.global_position.distance_to(player.chest()) > 1.6
	if _legs.has("back") and _t >= _legs.back.start + _legs.back.time:
		player.flight = null
		finished.emit()
		queue_free()


func _goal() -> Transform3D:
	return path.call(clampf(_t / seconds, 0, 1))


## Rises first and travels second, so that the way back comes down over the robot.
static func _between(home: Vector3, to: Vector3, w: float) -> Vector3:
	var p := home.lerp(to, w)
	p.y = lerpf(home.y, to.y, 1.0 - (1.0 - w) * (1.0 - w))
	return p


func _leg(which: String, time: float, from: float) -> void:
	_legs[which] = {"start": _t, "time": time, "from": from, "cut": from in [0.0, 1.0] and not _clear()}
	if which == "back":
		returning.emit()


## 0 = the player's view, 1 = the path. Also sets how dark a cut is.
func _weight() -> float:
	dark = 0.0
	var w := 1.0
	for which in _legs:
		var l: Dictionary = _legs[which]
		var k := clampf((_t - l.start) / l.time, 0, 1)
		var f := smoothstep(0.0, 1.0, k)
		if l.cut:
			f = 1.0 if k >= .5 else 0.0
			dark = smoothstep(0.0, .4, k) * smoothstep(1.0, .6, k)
		w = f if which == "out" else l.from * (1.0 - f)
	return w


## Can the camera glide between the robot and the path, without houses or piles in the way?
func _clear() -> bool:
	var home := player.cam.cam.global_position if _t == 0.0 else player.chest()
	var to := _goal().origin
	if home.distance_to(to) > FAR:
		return false
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = [player.get_rid()]
	var space := player.get_world_3d().direct_space_state
	for i in 8:
		q.from = _between(home, to, i / 8.0)
		q.to = _between(home, to, (i + 1) / 8.0)
		if player.world.trash.floor_height(q.to.x, q.to.z) > q.to.y or space.intersect_ray(q):
			return false
	return true
