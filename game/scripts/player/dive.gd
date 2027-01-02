class_name Dive
## Dive punch: a fresh press of punch in the air. HOD-7 cocks a fist, comes down on it, and hits a small area where it
## lands. Punch repeats while it is held, so only a new press counts, and only after a jump or a real fall.

enum {NONE, COCK, DROP, REST}

const HANG := .14           ## seconds in the air with the fist back, so that the blow can be read
const LIFT := 1.6           ## m/s upwards meanwhile
const DROP_SPEED := 11.0    ## at least this fast on the way down
const LUNGE := 7.0          ## m/s ahead at most
const FIST := .8            ## m the fist lands ahead of the feet
const CROUCH := .34         ## seconds on the fist after landing. No jump or dash meanwhile, or dives in a row would beat Ground Slam

var player: Player
var state := NONE
var jumped := false         ## in the air because of a jump
var top := 0.0              ## highest point since the feet left the ground
var side := 1               ## the fist that strikes
var _t := 0.0
var _ids := PackedInt32Array()


## On the way to the ground: no other attack starts now.
func flying() -> bool:
	return state == COCK or state == DROP


func start() -> bool:
	var p := player
	if flying() or not p._air or p.carry.holding() or p.slam_charge >= 0 or p.battery <= Data.DIVE_COST * Game.stat.drain:
		return false
	if not jumped and top - p.position.y < Data.DIVE_FALL:
		return false
	state = COCK
	_t = 0
	p._dash_t = 0
	# The dive takes the place of a swing that has not landed yet. With both, dives in a row would beat Ground Slam.
	p._punch_hit = -1
	p._landed = 0      # a dive interrupts the three-punch sequence
	p.rig._punch = 1
	p.cam.hands._punch = 1
	p._side = -p._side
	side = p._side
	p.battery -= Data.DIVE_COST * Game.stat.drain
	Sfx.play("jump_servo", -8, 1.25)
	return true


func stop() -> void:
	state = NONE
	jumped = false
	top = player.position.y


## Runs in every physics step before the player moves. Returns the horizontal velocity.
func steer(hv: Vector3, dt: float) -> Vector3:
	_t += dt
	var p := player
	match state:
		COCK:
			p._vy = maxf(p._vy, LIFT)
			if _t >= HANG:
				state = DROP
				_t = 0
				p._vy = -DROP_SPEED
				Sfx.play("swing", -3, .7)
		DROP:
			# The fist comes down where the reticle meets the ground, as far as the time left allows.
			var d := p.cam.aim_dir()
			var flat := Vector3(d.x, 0, d.z).normalized()
			var from := p.cam.aim_from()
			var far := INF if d.y > -.05 else (from - p.position).dot(flat) + (from.y - p.ground_y) * Vector2(d.x, d.z).length() / -d.y
			var time := maxf(dt, (p.position.y - p.ground_y) / maxf(1.0, -p._vy))
			# The face of a pile is no floor: come down at its foot instead of on top of it.
			var ahead := p.position + flat * (p._shape.radius + .4)
			if p.world.trash.support(ahead) > p.position.y + .8:
				return Vector3.ZERO
			return flat * clampf((far - FIST * p.rig.size) / time, 0, LUNGE)
		REST:
			if _t >= CROUCH or p._air:
				state = NONE
			return hv.limit_length(1.2)
	return hv


## Runs after the player moved.
func track() -> void:
	if player._air:
		top = maxf(top, player.position.y)
	else:
		top = player.position.y
		jumped = false


## Times the damage of a punch.
static func strength(drop: float) -> float:
	return minf(Data.DIVE_POWER + maxf(0, drop) * Data.DIVE_PER_M, Data.DIVE_MAX)


## The feet touch the ground.
func land() -> void:
	state = REST
	_t = 0
	var p := player
	var tf := p.world.trash
	var f := strength(top - p.ground_y)
	var hard := inverse_lerp(Data.DIVE_POWER, Data.DIVE_MAX, f)      # 0 to 1
	var fist := Vector3(p.position.x, p.ground_y + .35, p.position.z) + Vector3(-sin(p.cam.yaw), 0, -cos(p.cam.yaw)) * FIST * p.rig.size
	var r := maxf(Data.DIVE_RADIUS, Game.stat.splash)
	p._punch_cd = CROUCH
	p.world.fx._fire("dust", fist, 1.0 + hard * .6)
	Sfx.play("slam", -9 + hard * 5, 1.25 - hard * .15)
	if hard >= .5:
		Sfx.duck(lerpf(Sfx.DUCK_LEAST, Sfx.DUCK_MOST, hard * 2 - 1))
	p.cam.kick(.08 + .10 * hard)
	p.cam.punch_fov(1.2)
	p.seat.rumble(.4, .7 + .3 * hard, .14)
	var n := tf.near_into(_ids, fist, r)
	if n == 0:
		p.world.fx.ring(fist, r, .3, Color(1, .72, .42, .6))
		return
	# Show the actual reach of the blow. A harder landing leaves a brighter ring for longer.
	p.world.fx.ring(fist - Vector3.UP * .35, r, .6 + .3 * hard, Color(1, .65, .24, .75 + .25 * hard))
	# What the fist lands on takes the whole blow, the rest a share, as with a punch.
	var main := _ids[0]
	for slot in n:
		var j := _ids[slot]
		if tf.center(j).distance_to(fist) - tf.rad[j] < tf.center(main).distance_to(fist) - tf.rad[main]:
			main = j
	var dmg := p._damage_now() * f
	var spot := tf.surface(main, fist)
	var shown := Game.fmt(dmg * tf.item_mult(main))
	p.build_combo()
	var heaviest := 0
	for slot in n:
		var j := _ids[slot]
		if tf.damage(j, dmg * tf.item_mult(j) * (1.0 if j == main else .7), p.position, p, 2.2, spot if j == main else tf.surface(j, spot)):
			heaviest = maxi(heaviest, Data.trash[tf.type[j]].tier)
	p.impact.strike(heaviest, Vector3.DOWN)
	p.world.fx.hit(spot, Data.trash[tf.type[main]].sound, 1.4)
	var count := "1 hit" if n == 1 else "%d hits" % n
	p.world.fx.number(spot + Vector3.UP * .65, shown + "\n" + count, Color(1, .85, .55), hard > .6, 1.1)


## How far the body is into each part of the move, 0 to 1: fist back, fist out, down on one knee.
func pose() -> Vector3:
	match state:
		COCK: return Vector3(smoothstep(0, HANG * .7, _t), 0, 0)
		DROP: return Vector3(0, 1, 0)
		REST:
			var k := 1.0 - smoothstep(CROUCH * .45, CROUCH, _t)
			return Vector3(0, k, k)
	return Vector3.ZERO
