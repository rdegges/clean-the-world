class_name Cheer
extends RefCounted
## One robot's part in the party when a district comes back, and a short version of it at each milestone. Every kind has its own
## move. It only poses the model: Bot.position, its item and its load stay as they are, so work goes on where it stopped.

const FULL := 3.0                    ## s, for a restored district
const SHORT := .5                    ## s, for a milestone
const NEAR := 40.0                   ## robots this close to a player join in, m
const GAP := .14                     ## between one robot and the next, s
const SPREAD := 1.2                  ## but the last one starts this soon, however many there are, s
const HOP := .5                      ## s
const HEIGHT := .45                  ## of a hop, m
const ARMS := 1.15                   ## how far a breaker raises its hammers, rad
const EASE := .2                     ## into a pose and out of it, s
const PETALS := .6                   ## between two puffs of a sower, s

var seconds := FULL
var off := Vector3.ZERO              ## how far the model is from its place, as the robot sees it
var _wait := 0.0                     ## s until its turn. It works on until then
var _note := 0
var _t := 0.0
var _puff := 0.0
var _rest := {}                      ## how the hammers were


## Everybody close to a player joins in, the closest first. Returns how many do.
static func party(world: CityWorld, bots: Array[BotManager.Bot], time: float) -> int:
	var crew: Array[BotManager.Bot] = []
	var away := func(b: BotManager.Bot) -> float: return b.position.distance_to(world.nearest(b.position).position)
	for b in bots:
		if away.call(b) <= NEAR and (b.cheer == null or b.cheer.seconds < time):
			crew.append(b)
	crew.sort_custom(func(a, b): return away.call(a) < away.call(b))
	var gap := minf(GAP, SPREAD * time / FULL / maxf(1, crew.size() - 1))
	for i in crew.size():
		crew[i].stop_cheer()
		var c := Cheer.new()
		c.seconds = time
		c._wait = i * gap
		c._note = i
		crew[i].cheer = c
	return crew.size()


## Moves on by one frame. False while the robot still works, because it is not its turn yet.
func step(b: BotManager.Bot, dt: float) -> bool:
	if _wait > 0:
		_wait -= dt
		return false
	if _t == 0:
		b._vel = 0
		Sfx.play_note("bot_chirp", b.position, _note, -4)
	_t += dt
	match b.kind:
		"picker": _hop(b)
		"breaker": _raise(b)
		"hauler": _loop(b)
		"sower": _petals(b, dt)
	return true


func done() -> bool:
	return _t >= seconds


## Puts the model back in its place.
func end(b: BotManager.Bot) -> void:
	off = Vector3.ZERO
	b._model.transform = Transform3D(Basis.from_scale(b._model.scale), off)
	for n in _rest:
		if b._parts.has(n):
			b._parts[n].rotation.x = _rest[n]


## 0 at both ends, 1 in between.
func _ease() -> float:
	return smoothstep(0, EASE, minf(_t, seconds - _t))


## 0 to 1 over the whole party, and slow at both ends.
func _along() -> float:
	return smoothstep(0, seconds, _t)


func _long() -> bool:
	return seconds > SHORT


func _hop(b: BotManager.Bot) -> void:
	off = Vector3(0, absf(sin(minf(_t, seconds) / HOP * PI)) * HEIGHT, 0)
	b._model.position = off
	b._model.rotation.y = _along() * TAU * (3 if _long() else 1)


## The hammers go up and shake, one after the other.
func _raise(b: BotManager.Bot) -> void:
	for n: String in ["Arm", "ArmB"]:
		if b._parts.has(n):
			var up := ARMS + sin(_t * 14.0 + (PI if n == "ArmB" else 0.0)) * .22
			b._parts[n].rotation.x = lerpf(_rest.get_or_add(n, b._parts[n].rotation.x), up, _ease())
	b._model.rotation.z = sin(_t * 7.0) * .06 * _ease()


## Up and over backwards, around a point above the drone, so it never gets closer to the ground.
func _loop(b: BotManager.Bot) -> void:
	var a := _along() * TAU * (2 if _long() else 1)
	var r := 1.1 if _long() else .4
	off = Vector3(0, 1 - cos(a), -sin(a)) * r
	var mid := Vector3(0, b._middle, 0)
	b._model.rotation.x = a
	b._model.position = off + mid - mid.rotated(Vector3.RIGHT, a)      # it turns around its middle


func _petals(b: BotManager.Bot, dt: float) -> void:
	off = Vector3(0, absf(sin(_t / HOP * PI)) * .1 * _ease(), 0)
	b._model.position = off
	_puff -= dt
	if _puff <= 0:
		_puff = PETALS
		b.world.fx.petals(b.middle() + Vector3(0, .5, 0))
