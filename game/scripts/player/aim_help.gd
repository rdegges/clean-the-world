class_name AimHelp
extends RefCounted
## Help for a thumb on a stick: the camera turns slower over a small target, and a punch steps up to the piece
## under the reticle when it is just out of reach. Off for the mouse, and when the player switches it off.

const LUNGE := 1.3                   ## how far a punch may carry the robot, m
const AHEAD := .85                   ## cosine: the piece must lie about in front, not off to the side
const SLOW := .5                     ## camera speed with the reticle right on a small thing
const ON := .15                      ## the reticle is on a piece when the ray passes this close to it, m
const OFF := .25                     ## and not meant for one that it misses by more than this
const MARGIN := .1                   ## end this far inside reach, so that the hit cannot just miss
const SPARE := .35                   ## a step that something cut short by this much still hits, m

var player: Player
var item := -1                       ## out of reach, but the next punch goes there
var _aimed := -1                     ## what the punch under way is for
var _slow := 1.0
var _goal := -1
var _speed := 0.0
var _left := 0.0


func on() -> bool:
	return Game.settings.aim_help and player.seat.pad()


## Call after the player has looked for `aim_item`.
func look(dt: float) -> void:
	item = _find() if on() else -1
	_slow = lerpf(_slow, _friction(target()), 1.0 - exp(-20.0 * dt))


## What the next punch hits, or -1.
func target() -> int:
	return item if item >= 0 else player.aim_item


## How far the aim ray passes from the outline of item i, m. Negative when it goes through.
func _miss(i: int) -> float:
	var tf := player.world.trash
	var d := player.cam.aim_dir()
	var to := tf.center(i) - player.cam.aim_from()
	return (to - d * to.dot(d)).length() - _size(i)


func _size(i: int) -> float:
	var tf := player.world.trash
	return maxf(tf.rad[i], tf.hgt[i] * .45)


## Factor for the speed of the look stick. A stick pushed all the way means "turn around", so that stays fast.
func slow(stick: float) -> float:
	return lerpf(_slow, 1.0, smoothstep(.8, 1.0, stick)) if on() else 1.0


func _friction(i: int) -> float:
	if on() and i >= 0 and i == player.aim_item and player.aim_weak:      # small, also on a bus
		return SLOW
	var tf := player.world.trash
	if i < 0 or not on() or tf.slab[i]:      # packed scrap is everywhere in a pile, that is not a target
		return 1.0
	var r := _size(i)
	var near := 1.0 - smoothstep(r * -.5, .3, _miss(i))
	return lerpf(1.0, SLOW, near * (1.0 - smoothstep(.6, 1.3, r)))      # nobody misses a car


## Level distance to walk until item i is in reach, or INF when walking does not get there.
func _gap(i: int) -> float:
	var tf := player.world.trash
	var to := tf.center(i) - player.chest()
	var r := player.reach() + tf.rad[i] - MARGIN
	if absf(to.y) >= r:
		return INF
	return Vector2(to.x, to.z).length() - sqrt(r * r - to.y * to.y)


func _toward(i: int) -> Vector3:
	var to := player.world.trash.center(i) - player.position
	to.y = 0
	return to.normalized()


## The piece to step up to, or -1. Never through a wall, into the water, or off an edge.
func _find() -> int:
	var w := player.world
	if not w.trash.ready_ or player.locked() or player._air or player.battery <= 0 or player.slam_charge >= 0 or player.carry.holding():
		return -1
	var i := w.trash.pick(player.cam.aim_from(), player.cam.aim_dir(), player.chest(), player.reach() + LUNGE)
	if i < 0 or i == player.aim_item:
		return -1
	# Something in reach comes first, unless it lies well off the aim and the reticle is on the piece behind it.
	# Only for small pieces: next to a wreck the litter at the feet stays easy to hit.
	if player.aim_item >= 0 and (_miss(i) > ON or _miss(player.aim_item) < OFF or w.trash.slab[i] or _size(i) > .6):
		return -1
	var gap := _gap(i)
	var dir := _toward(i)
	var aim := player.cam.aim_dir()
	var wish := player.seat.move()
	if Vector3(wish.x, 0, wish.y).rotated(Vector3.UP, player.cam.yaw).dot(dir) < -.3:      # backing off
		return -1
	if gap > LUNGE or dir.dot(Vector3(aim.x, 0, aim.z).normalized()) < AHEAD:
		return -1
	var way := dir * maxf(gap, 0)
	for part: float in [.5, 1.0]:
		var to := player.position + way * part
		if w.is_water(to.x, to.z) or absf(w.trash.floor_height(to.x, to.z) - player.position.y) > .9:
			return -1
	return -1 if player.test_move(player.global_transform, way) else i


## A punch starts and lands after `time` seconds.
func start(time: float) -> void:
	_aimed = -1
	if item < 0:
		return
	_goal = item
	_aimed = item
	_left = time
	_speed = maxf(_gap(item) / time, player.speed_now)


## The piece this punch stepped up to, once it is in reach. Else -1: the punch hits whatever is under the aim.
func landed() -> int:
	var i := _aimed
	_aimed = -1
	return i if i >= 0 and player.world.trash.alive[i] and _gap(i) <= SPARE else -1


## Velocity of the step in this physics tick, or zero when there is none.
func step(dt: float) -> Vector3:
	if _goal < 0:
		return Vector3.ZERO
	_left -= dt
	var gap := _gap(_goal)
	if gap <= 0 or gap > LUNGE + .5 or _left < -.05 or player.dead or player._air or player._dash_t > 0 or not player.world.trash.alive[_goal]:
		_goal = -1
		return Vector3.ZERO
	return _toward(_goal) * minf(_speed, gap / dt)
