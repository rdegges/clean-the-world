class_name Impact
extends Node
## The weight of a heavy blow: time stops for a moment, the camera is thrown along the blow, and a tier 6 wreck comes apart in
## slow motion. Only for what this player broke with their own hands: the attacks in Player call it, not item_broken, because
## a Chain Collapse carries the player's name too. Everything scales with "Camera shake" and is off at 0.
## Split screen keeps the camera throw, but never touches time: that would stop the other player.

const STOP := [0.0, 0.0, 0.0, .04, .06, .09]        ## seconds, for each tier
const THROW := [0.0, 0.0, 0.0, .20, .32, .50]       ## metres
const HEAVY := 4                                    ## the lowest tier that has any weight
const STOP_GAP := .4
const SLOW_GAP := 20.0
const FROZEN := .03            ## not 0, so that nothing divides by a zero step
const SLOW := .3
const SLOW_TIME := .55         ## the last EASE seconds run back up to full speed
const EASE := .25

var player: Player
var real := 0.0                ## seconds since the last frame on the player's clock, whatever time does in the game
var _stop := 0.0               ## seconds left
var _slow := 0.0
var _since_stop := INF
var _since_slow := INF
var _on := false
var _scale := 1.0              ## what this frame ran at
var _base := 1.0
var _throw := Vector3.ZERO
var _roll := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS      # a menu that opens in the middle must get normal time back


func _exit_tree() -> void:
	_release()


## tier = the heaviest thing the blow broke (0: nothing), dir = where the blow went, slam = charge of a Ground Slam that hit something.
func strike(tier: int, dir: Vector3, slam := 0.0) -> void:
	var shake: float = Game.settings.shake
	var heavy := tier >= HEAVY
	if shake <= 0 or not heavy and slam <= 0:
		return
	shove(dir, THROW[tier - 1] if heavy else 0.0)
	if player.world.players.size() > 1 or player.flight:
		return
	var most := minf(shake, 1.0)      # a stronger shake throws the camera further, but never holds the game up for longer
	if _since_stop >= STOP_GAP:
		_since_stop = 0.0
		_stop = maxf(STOP[tier - 1] if heavy else 0.0, lerpf(.04, .06, slam) if slam > 0 else 0.0) * most
	if tier >= 6 and _since_slow >= SLOW_GAP:
		_since_slow = 0.0
		_slow = SLOW_TIME * most


## Throws the camera this many metres along dir. It drifts back by itself.
func shove(dir: Vector3, far: float) -> void:
	far *= Game.settings.shake
	if far > _throw.length():
		_throw = dir.normalized() * far
		_roll = far * .10 * (1 if player._side > 0 else -1)      # leans with the fist that struck


## Where the camera goes: metres in the world, and a roll in radians. Roll does not move the aim.
func throw_now(room: float) -> Vector3:
	return (_throw * player.rig.size).limit_length(room)


func roll_now() -> float:
	return _roll


func _process(dt: float) -> void:
	real = dt / _scale
	if get_tree().paused:
		_release()
		return
	var back := exp(-9.0 * dt)      # on game time, so the camera hangs at the far end while time stands still
	_throw *= back
	_roll *= back
	if player.flight:
		_release()
		return
	_since_stop += real
	_since_slow += real
	if _on:      # the frame of the blow itself still ran at full speed
		if _stop > 0:
			_stop -= real
		else:
			_slow -= real
	var on := _stop > 0 or _slow > 0
	if on:
		if not _on:
			_base = Engine.time_scale
		_scale = FROZEN if _stop > 0 else lerpf(1.0, SLOW, smoothstep(0, EASE, _slow))
		Engine.time_scale = _base * _scale
		_on = true
	else:
		_release()


func _release() -> void:
	_stop = 0
	_slow = 0
	_scale = 1.0
	if _on:
		_on = false
		Engine.time_scale = _base
