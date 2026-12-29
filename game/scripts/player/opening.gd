class_name Opening
extends Node
## The start of a new game: the camera crosses the ruined city and comes down to HOD-7, which powers up. Then the city's card.
## It rides on a CamFlight, which brings the skip rule. The route and the lines are CityDef.opening.

const FADE := .7              ## of a line

var flight: CamFlight
var _keys: Array
var _lines: Array
var _wake := 0.0
var _woken := false


## arrived is called once, when the camera leaves for the player's own view: at the end, or on a skip.
static func start(p: Player, arrived: Callable) -> void:
	var def: Dictionary = p.world.def.opening
	var o := Opening.new()
	o._keys = def.path
	o._lines = def.lines
	o._wake = def.wake
	o.flight = CamFlight.start(p, def.seconds, func(u: float) -> Transform3D: return at(def.path, u * def.seconds), false)
	o.flight.returning.connect(func():
		o._power_up()      # skipped before its turn
		o.flight.caption = ""
		arrived.call())
	o.flight.add_child(o)
	p.rig.sleep()


## The camera at t seconds, on a smooth line through the keys [seconds, from, look at].
static func at(keys: Array, t: float) -> Transform3D:
	var i := 0
	while i < keys.size() - 2 and t >= keys[i + 1][0]:
		i += 1
	var a: Array = keys[maxi(i - 1, 0)]
	var b: Array = keys[i]
	var c: Array = keys[i + 1]
	var d: Array = keys[mini(i + 2, keys.size() - 1)]
	var span: float = c[0] - b[0]
	var k := clampf((t - b[0]) / span, 0, 1)
	var p: Array[Vector3] = []
	for n in [1, 2]:
		p.append((b[n] as Vector3).cubic_interpolate_in_time(c[n], a[n], d[n], k, span, a[0] - b[0], d[0] - b[0]))
	return Transform3D(Basis.looking_at(p[1] - p[0]), p[0])


func _process(_dt: float) -> void:
	var t := flight._t
	if t >= _wake:
		_power_up()
	if flight._legs.has("back"):
		return
	flight.caption = ""
	for l in _lines:      # [from, to, text]
		if t > l[0] and t < l[1]:
			flight.caption = l[2]
			flight.caption_a = smoothstep(l[0], l[0] + FADE, t) * smoothstep(l[1], l[1] - FADE, t)


func _power_up() -> void:
	if _woken:
		return
	_woken = true
	flight.player.rig.asleep = false
	flight.player.seat.rumble(.2, .4, .3)
	Sfx.play("reboot", -2)
