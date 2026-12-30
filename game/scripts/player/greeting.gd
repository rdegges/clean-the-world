class_name Greeting
extends Node
## Meeting the animals. They run from a robot that moves. If HOD-7 stands still they calm down, and one comes up to it.
## Then the interact button makes HOD-7 kneel and hold out a hand. The first meeting with a species goes into the journal.

const PRIORITY := 10                 ## you stand on a pad on purpose, an animal may just have come by
const SETTLE := 2.0                  ## seconds of standing still until no animal minds the robot
const FAR := 26.0                    ## animals further away do not notice
const STAY := 16.0                   ## seconds an animal takes to come, and then waits to be greeted
const TIME := 3.4                    ## of one greeting
const TOUCH := 1.2                   ## seconds into it at which the animal answers
const REST := 9.0                    ## until the next one comes
const TALL := ["deer", "heron", "flamingo"]
const TRUST := 12.0                  ## seconds a greeted animal does not run, whatever the robot does

var player: Player
var calm := 0.0                      ## 0 = animals flee as usual, 1 = they take no notice
var guest: Fauna.Animal              ## the one that comes, or came
var kind: Fauna.Species
var here := false                    ## it stands in front of the robot
var side := "R"                      ## the arm it holds out: the one away from the camera, or it would cover the animal
var at := -1.0                       ## seconds since the greeting began, -1 = there is none
var _spot := Vector3.ZERO
var _left := 0.0
var _wait := 0.0
var _nearby: Fauna.Animal


func _exit_tree() -> void:
	_let_go()      # the city may stay for another robot


## Is the robot doing anything that scares animals, apart from walking?
func noisy() -> bool:
	var p := player
	return p.locked() or p.wave_cd > 4.0 or p.unloader.busy() or p._air or p.carry.holding() or p.dive.state != Dive.NONE or p.pulling or p.slam_charge >= 0 or p.seat.pressed("punch")


func _process(dt: float) -> void:
	var p := player
	var noise := noisy()
	if noise:
		_nearby = null
		calm = 0.0
	else:
		calm = clampf(calm + (dt / SETTLE if p.speed_now < .3 else -dt * 1.5), 0.0, 1.0)
	_wait -= dt
	if guest:
		_host(dt, noise)
	elif _wait <= 0:
		_wait = .4
		_nearby = null
		if not noise:
			_invite()


## Keep the cue local to this robot and leave the interact button free.
func hint() -> String:
	if here or at >= 0 or player.near_base or player.near_pad or player.locked():
		return ""
	if guest:
		return "Stand still  ·  %s approaching" % kind.title
	if _nearby and not _nearby.host and _nearby.state != Fauna.FLY:
		return "Stand still to meet a nearby animal"
	return ""


## Source for Interact.
func offer() -> Dictionary:
	if not here or at >= 0:
		return {}
	return {"text": "Greet", "priority": PRIORITY, "at": guest.pos, "run": begin}


func begin() -> void:
	at = 0.0
	var to := guest.pos - player.position
	side = "R" if player.rig.fp or angle_difference(player.cam.yaw, atan2(-to.x, -to.z)) > 0 else "L"
	Sfx.play("bot_chirp", -9, .72)


## How far the robot is down on its knee.
func kneel() -> float:
	return smoothstep(0.0, .7, at) * (1.0 - smoothstep(TIME - .7, TIME, at)) if at >= 0 else 0.0


## How far its hand is out.
func hand() -> float:
	return smoothstep(.35, TOUCH, at) * (1.0 - smoothstep(TIME - 1.0, TIME - .3, at)) if at >= 0 else 0.0


## How high it holds that hand: 0 = near the ground, 1 = at the head of a deer.
func high() -> float:
	return 1.0 if guest and kind.id in TALL else 0.0


## The animal answers from the touch until the robot gets up.
func touching() -> bool:
	return at > TOUCH and at < TIME - .7


func _host(dt: float, noise: bool) -> void:
	_left -= dt
	if at >= 0:
		if guest.state != Fauna.IDLE:      # another robot scared it away
			_let_go()
			return
		var was := at
		at += dt
		if was <= TOUCH and at > TOUCH:
			_touch()
		if at > TIME or noise or player.speed_now > .8:
			_let_go()
		return
	here = guest.state == Fauna.IDLE and guest.pos.distance_to(_spot) < 1.2
	# It gave up, or was scared away by somebody, or nobody greeted it.
	if _left < 0 or calm < .4 or guest.state == Fauna.FLEE or player.position.distance_to(_spot) > 4.5 or guest.goal.distance_squared_to(_spot) > .01:
		_let_go()


func _let_go() -> void:
	if guest:
		guest.host = null
	guest = null
	kind = null
	here = false
	_wait = REST if at > TOUCH else 2.0
	at = -1.0


func _touch() -> void:
	var w := player.world
	guest.trust = TRUST
	w.fx.life(guest.pos + Vector3(0, .3, 0))
	player.seat.rumble(.12, 0, .25)
	var met: Dictionary = Game.record(w.key).get_or_add("met", {})
	if not met.has(kind.title):
		met[kind.title] = w.zone_at(guest.pos.x, guest.pos.z)
		Sfx.play("memory_found", -9)
		player.told.emit("First meeting: %s. It is in your journal." % kind.title, "life")


## The nearest animal that can come, but one never met before any other. None in a charging ring: robots stand there for other
## reasons, and the prompt would hide what the HUD says about them.
func _invite() -> void:
	var p := player
	if p.near_base or p.near_pad or p.interact.best.get("priority", 0) > PRIORITY or absf(p.position.y - p.world.height_at(p.position.x, p.position.z)) > .4:
		return
	# While moving, look only for a shy animal close enough to notice. Check the same path it would take.
	if calm < 1.0:
		for q in p.world.fauna.around(p.position, 14.0):
			var a: Fauna.Animal = q[1]
			if a.trust <= 0 and a.pos.distance_to(p.position) < float(q[0].d.flee) * 1.5 and _place(q[0], a) != Vector3.INF:
				_nearby = a
				break
		return
	var met: Dictionary = Game.record(p.world.key).get("met", {})
	var all: Array = p.world.fauna.around(p.position, FAR)
	var far := func(q: Array) -> float: return q[1].pos.distance_to(p.position) + (FAR if met.has(q[0].title) else 0.0)
	all.sort_custom(func(a, b): return far.call(a) < far.call(b))
	for q in all.slice(0, 12):
		var spot := _place(q[0], q[1])
		if spot != Vector3.INF:
			kind = q[0]
			guest = q[1]
			_spot = spot
			_left = STAY
			p.world.fauna.come(kind, guest, spot, self)
			return


## Where this animal can stand in view of the camera: beside the robot, which would hide it, or in front of the lens in first person.
## INF if it cannot get there.
func _place(s: Fauna.Species, a: Fauna.Animal) -> Vector3:
	var p := player
	var w := p.world
	var to := a.pos - p.position
	var off := angle_difference(p.cam.yaw, atan2(-to.x, -to.z))
	if p.rig.fp:
		off = clampf(off, -.3, .3)
	else:      # the right side is the open one on the screen, but nobody walks through the robot to get there
		off = clampf(absf(off), 1.25, 1.5) * (1.0 if off > .6 and s.how == "walk" else -1.0)
	var room := .7 if p.rig.fp else -.2 if s.id in TALL else .35      # a small one must not be hidden by an arm
	for turn: float in [off, -off]:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, p.cam.yaw + turn)
		var c := p.position + dir * (2.0 * p.rig.size - .75 + Fauna.nose(s) * a.size + room)
		c.y = w.height_at(c.x, c.z)
		if absf(c.y - p.position.y) < .5 and _way(s, a.pos, c):
			return c
	return Vector3.INF


func _way(s: Fauna.Species, from: Vector3, to: Vector3) -> bool:
	var w := player.world
	var f: Fauna = w.fauna
	var up := Vector3(0, .5, 0)
	if w.is_water(to.x, to.z) or not _clear(to) or f._blocked(player.position + up, to + up):
		return false
	if s.how != "walk":      # it flies
		return true
	var me := Vector2(player.position.x, player.position.z)
	if f._blocked(from + up, to + up) or Geometry2D.get_closest_point_to_segment(me, Vector2(from.x, from.z), Vector2(to.x, to.z)).distance_to(me) < player.rig.size:
		return false
	var n := ceili(from.distance_to(to))
	for i in range(1, n + 1):
		var c := from.lerp(to, i / float(n))
		if f._wet(c.x, c.z) or not _clear(c):
			return false
	return true


## No trash lies there.
func _clear(c: Vector3) -> bool:
	return player.world.trash.floor_height(c.x, c.z) - player.world.height_at(c.x, c.z) < .2
