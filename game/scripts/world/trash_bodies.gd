class_name TrashBodies
extends Node3D
## A rigid body for every piece of trash. At rest a body is static and costs nothing. When something it leaned on goes,
## or when it is hit, it falls, rolls and knocks into things until it lies still again.
## Talks to the physics server directly, because thousands of nodes would be too slow.

const BIG := 1 << 9
const LITTER := 1 << 10
const LAND := 1 << 11
const SOLID := 1 | BIG | LAND
## Friction, restitution, linear damping and angular damping. Use the same
## material classification as impact audio and the GPU fracture effect.
const RESPONSE := {
	"metal": Vector4(.42, .09, .10, .68),
	"stone": Vector4(.72, .035, .12, 1.3),
	"glass": Vector4(.36, .045, .11, .78),
	"rubber": Vector4(.89, .41, .18, .55),
	"plastic": Vector4(.45, .22, .26, .82),
	"wood": Vector4(.62, .14, .18, .95),
	"soft": Vector4(.74, .02, .65, 1.75),
}
const MAX_AWAKE := 150
const HANDS := 2                     ## places on top of that for what the players hold, so that a pile that comes down cannot block a grip
const REST := .22                    ## m/s below which something is lying still
const HARD := 4.5                    ## m/s lost at once that counts as a crash
const IMPACT := .07                  ## share of its toughness that a lighter thing under it loses, per m/s
const GRAVITY := 1.5                 ## times the gravity of the project

const MASS := [1.0, 8.0, 40.0, 160.0, 900.0, 3000.0]
var _states: Array[Dictionary] = []
var _available := MAX_AWAKE + HANDS
var _work := PackedInt32Array()
var _above := PackedInt32Array()
var _impact := PackedInt32Array()
var _hold_query := PhysicsShapeQueryParameters3D.new()
var _exclude: Array[RID] = [RID()]
var starts := 0
var tf: TrashField
var _body: Array[RID] = []
var _item := {}                      ## awake item -> {"t", "still", "v", "from", "told", "dry", "held", "by", "x"}
var _queue := {}                     ## items to wake, with the speed they start with
var _shapes := {}
var _wedged := {}                    ## wrecks on the ground that a pile holds down: they stay where they are
var _doubt := {}                     ## items that may have lost their hold -> time to look, ms


func setup() -> void:
	_land()
	_body.resize(tf.count)
	_work.resize(tf.count)
	_above.resize(tf.count)
	_impact.resize(tf.count)
	_hold_query.collision_mask = 1 | BIG | LAND
	for slot in MAX_AWAKE + HANDS:
		_states.append({"t": 0.0, "still": 0.0, "v": Vector3.ZERO, "from": Vector3.ZERO, "told": false, "dry": Vector3.ZERO, "held": false, "by": null, "x": Transform3D()})
	var space := get_world_3d().space
	for i in tf.count:
		if not tf.alive[i] or tf.wreck.has(i):
			continue
		var b := PhysicsServer3D.body_create()
		_body[i] = b
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(b, _shape(i))
		var litter: bool = Data.trash[tf.type[i]].tier == 1
		PhysicsServer3D.body_set_collision_layer(b, LITTER if litter else BIG)
		PhysicsServer3D.body_set_collision_mask(b, SOLID)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))
		PhysicsServer3D.body_set_space(b, space)


func _exit_tree() -> void:
	for b in _body:
		if b.is_valid():
			PhysicsServer3D.free_rid(b)
	for k in _shapes:
		PhysicsServer3D.free_rid(_shapes[k])


## The ground, one sample per metre.
func _land() -> void:
	var w := tf._tw
	var d := tf._th
	var m := PackedFloat32Array()
	m.resize(w * d)
	for z in d:
		for x in w:
			m[z * w + x] = tf.world.height_at(tf._t0.x + x, tf._t0.y + z)
	var sh := HeightMapShape3D.new()
	sh.map_width = w
	sh.map_depth = d
	sh.map_data = m
	var body := StaticBody3D.new()
	body.collision_layer = LAND
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = sh
	body.add_child(cs)
	body.position = Vector3(tf._t0.x + (w - 1) * .5, 0, tf._t0.y + (d - 1) * .5)
	add_child(body)


## Items of one kind and about the same size share a shape.
func _shape(i: int) -> RID:
	var step := roundi(tf.scl[i] * 20)
	var k := tf.type[i] * 64 + step
	if not _shapes.has(k):
		var s := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(s, tf.box_half(i))
		_shapes[k] = s
	return _shapes[k]


func _at(i: int) -> Transform3D:
	var b := Basis(tf.rot[i])
	return Transform3D(b, tf.pos[i] + tf.off[i] + b * tf.box_center(i))


func awake() -> int:
	return _item.size()


func _release(i: int) -> void:
	if _item.has(i):
		_states[_available] = _item[i]
		_available += 1
		_item.erase(i)
		tf.held.erase(i)


func flying_from(i: int, source: Player) -> bool:
	return _item.has(i) and _item[i].by == source and not _item[i].held


## Keep a body reserved for the item so it can fly again on release.
func grab(i: int) -> bool:
	if not _item.has(i):
		if _available == 0:
			return false
		_queue.erase(i)
		_start(i, Vector3.ZERO)
	wake_above(i)
	tf.unfade(i)
	tf.held[i] = true
	_item[i].held = true
	PhysicsServer3D.body_set_mode(_body[i], PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_collision_layer(_body[i], 0)
	PhysicsServer3D.body_set_collision_mask(_body[i], 0)
	return true


## Lets go of an item. by = the player who threw it and gets the credit for what it hits, until it lies still.
func launch(i: int, v: Vector3, by: Player = null) -> void:
	var b := _body[i]
	var s: Dictionary = _item[i]
	tf.held.erase(i)
	s.held = false
	s.by = by
	s.t = 0.0
	s.still = 0.0
	s.v = v
	s.told = true
	s.dry = by.position if by else tf.pos[i]
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_collision_layer(b, BIG)
	PhysicsServer3D.body_set_collision_mask(b, SOLID)
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, true)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.0)      # or soft things fall short
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin(v))


static func spin(v: Vector3) -> Vector3:
	return Vector3(v.z, 0, -v.x) * .3


func free_body(i: int) -> void:
	_release(i)
	_queue.erase(i)
	_doubt.erase(i)
	_wedged.erase(i)
	if _body[i].is_valid():
		PhysicsServer3D.free_rid(_body[i])
		_body[i] = RID()


func wake(i: int, v := Vector3.ZERO) -> void:
	if not tf.alive[i] or not _body[i].is_valid() or _wedged.has(i):
		return
	if _item.has(i):
		if v != Vector3.ZERO:
			var now: Vector3 = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
			PhysicsServer3D.body_set_state(_body[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, (now + v).limit_length(maxf(now.length(), v.length())))
			_item[i].still = 0.0
		return
	_queue[i] = v if v != Vector3.ZERO else _queue.get(i, Vector3.ZERO)


## Whatever touched item i from above has lost its hold.
func wake_above(i: int) -> void:
	var mid := tf.pos[i].y + tf.hgt[i] * .5
	for slot in tf.near_into(_above, tf.pos[i] + Vector3(0, tf.hgt[i] * .8, 0), tf.rad[i] + .35, true):
		var j := _above[slot]
		if j == i or tf.wreck.has(j):
			continue
		if not tf.moving[j] and not _doubt.has(j) and tf.pos[j].y > tf.pos[i].y + .05:
			_doubt[j] = Time.get_ticks_msec() + 900
		if tf.pos[j].y + tf.hgt[j] * .5 < mid + (-.35 if tf.slab[i] and tf.slab[j] else .1) or tf.pos[j].y > tf.pos[i].y + tf.hgt[i] * 1.5 + .3:
			continue
		if Vector2(tf.pos[j].x - tf.pos[i].x, tf.pos[j].z - tf.pos[i].z).length() < tf.rad[i] * .9 + tf.rad[j] * .8:
			wake(j)


func _start(i: int, v: Vector3) -> void:
	var b := _body[i]
	var tier: int = Data.trash[tf.type[i]].tier
	if tf.slab[i]:
		tf._lift(i)
	tf.show_item(i)
	tf.moving[i] = 1
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_max_contacts_reported(b, 6)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, MASS[tier - 1] * (4.0 if tf.slab[i] else 1.0))
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, GRAVITY)
	var response: Vector4 = RESPONSE.get(Data.trash[tf.type[i]].sound, RESPONSE.metal)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, response.x)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, response.y)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, response.z)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, response.w)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(v.z, 0, -v.x) * .8)
	_available -= 1
	var state := _states[_available]
	state.t = 0.0
	state.still = 0.0
	state.v = v
	state.from = tf.pos[i]
	state.told = false
	state.dry = tf.pos[i]
	state.held = false
	state.by = null
	state.x = _at(i)
	_item[i] = state
	starts += 1


func _rest(i: int) -> void:
	var thrown: bool = is_instance_valid(_item[i].by)
	if thrown and tf.pos[i].y > tf.support(tf.pos[i]) + 4.0:      # on a roof, out of reach for good
		tf._break(i, tf.center(i), _item[i].by, false, tf.center(i))
		return
	_release(i)
	PhysicsServer3D.body_set_max_contacts_reported(_body[i], 0)
	PhysicsServer3D.body_set_enable_continuous_collision_detection(_body[i], false)
	tf.moving[i] = 0
	PhysicsServer3D.body_set_mode(_body[i], PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(_body[i], PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))
	if tf.slab[i]:
		tf._lay(i)


func _physics_process(dt: float) -> void:
	# Delay mutation until iteration ends. A crash can free a later awake item.
	var n := 0
	for i in _queue:
		if n >= _available - HANDS:
			break
		_work[n] = i
		n += 1
	for slot in n:
		var i := _work[slot]
		var v: Vector3 = _queue[i]
		_queue.erase(i)
		if tf.alive[i]:
			_start(i, v)
	n = 0
	for i in _item:
		_work[n] = i
		n += 1
	for slot in n:
		var i := _work[slot]
		if not _item.has(i):      # broken by something else in this loop
			continue
		_move(i, _item[i], dt)
	_check_holds()


func _move(i: int, s: Dictionary, dt: float) -> void:
	if s.held:
		return
	var x: Transform3D = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_TRANSFORM)
	var v: Vector3 = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	s.t += dt
	if _sunk(i, x, s) or x.origin.y < tf.base_at(x.origin) - 5 and not tf.wet(x.origin):
		_wedged[i] = true
		tf.place(i, _raised(i, x, s))
		_rest(i)
		return
	if s.t < .35 and v.length() > 3.0 + (s.v as Vector3).length():   # pushed out of a neighbour it overlapped: gently
		v = v.limit_length(3.0 + (s.v as Vector3).length())
		PhysicsServer3D.body_set_state(_body[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	tf.place(i, x)
	var p := tf.pos[i]
	if not s.told and p.distance_to(s.from) > .22:      # it really left, so what lay on it goes too
		s.told = true
		var here := p
		tf.pos[i] = s.from
		wake_above(i)
		tf.pos[i] = here
	if tf.wet(p) and p.y < tf.world.water_level - .1:
		_drown(i, s)
		return
	if not tf.wet(p):
		s.dry = p
	var was: Vector3 = s.v
	# What falls slides and settles, so only lost speed counts. What was thrown also hits when it glances off.
	var lost := was.distance_to(v) if is_instance_valid(s.by) else was.length() - v.length()
	s.v = v
	if lost > 1.6 and s.t > .1:
		tf.world.fx.thud(p, tf.rad[i], Data.trash[tf.type[i]].sound, lost * 1.4)
	if lost > HARD:
		_crash(i, lost, was)
		if not _item.has(i):
			return
	var spin: Vector3 = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	s.still = s.still + dt if v.length() < REST and spin.length() < .5 else 0.0
	if s.t > 12 and s.still <= .35:
		# Don't freeze a piece in flight when a long collapse times out.
		if p.y > tf.support(p) + .3:
			s.t = 11.5
			return
		_rest(i)
	elif s.still > .35:
		_rest(i)


## The pile on top of a wreck can press it through the ground, and then it falls for ever.
func _sunk(i: int, x: Transform3D, s: Dictionary) -> bool:
	if x.origin.y > s.x.origin.y - .3 or tf.slab[i] or Data.trash[tf.type[i]].tier < 5:
		return false
	var h := tf.box_half(i)
	return x.origin.y - tf.base_at(x.origin) < minf(h.x, minf(h.y, h.z)) * .3


## Where a sunk wreck goes: back where it lay, or on the ground when it came down from a pile. Never back up there.
func _raised(i: int, x: Transform3D, s: Dictionary) -> Transform3D:
	var back: Transform3D = s.x
	var up: float = s.from.y - tf.base_at(s.from)
	if up > .6:
		back.origin = Vector3(x.origin.x, tf.base_at(x.origin) + s.x.origin.y - s.from.y, x.origin.z)
	return back


## A strong hit near another item is only a collision if Jolt reports contact.
func _touches(i: int, j: int) -> bool:
	var state := PhysicsServer3D.body_get_direct_state(_body[i])
	if state:
		for n in state.get_contact_count():
			if state.get_contact_collider(n) == _body[j]:
				return true
	return false


## A hard landing damages the thing that fell and whatever it fell on. No player gets the credit: a heap that comes down
## would otherwise count as dozens of blows, also when a bot dug it loose. Only what a player threw is that player's blow.
func _crash(i: int, lost: float, was := Vector3.ZERO) -> void:
	var tier: int = Data.trash[tf.type[i]].tier
	var by: Player = null
	if _item.has(i) and is_instance_valid(_item[i].by):
		by = _item[i].by
		by.carry.land(i, lost, was)
	else:
		for slot in tf.near_into(_impact, tf.pos[i], tf.rad[i] * .6):
			var j := _impact[slot]
			if j != i and Data.trash[tf.type[j]].tier < tier and _touches(i, j):
				tf.damage(j, tf.hp0[j] * lost * IMPACT, tf.center(i))
	if tier >= 4:
		for p in tf.world.players:
			if p.position.distance_to(tf.pos[i]) < 14:
				p.cam.kick(.02 * tier)
	tf.damage(i, by.carry.wear(i, lost) if by else tf.hp0[i] * lost * .055, tf.center(i) - Vector3(0, 1, 0), by)


## Fell into the river: gone, but what it was made of washes up where it left the bank.
func _drown(i: int, s: Dictionary) -> void:
	var d: Dictionary = Data.trash[tf.type[i]]
	var surface := Vector3(tf.pos[i].x, tf.world.water_level, tf.pos[i].z)
	tf.world.fx.ripple(surface, tf.rad[i] * 2)
	tf.world.fx._fire("spray", surface, clampf(tf.rad[i] * 2, .5, 3.0))
	Sfx.play_at("land", tf.pos[i], -6, .7)
	tf.world.scrap.burst((s.dry as Vector3) + Vector3(0, .4, 0), .5, d.mix, Data.TIER_UNITS[d.tier - 1], Data.TIER_CHUNKS[d.tier - 1], tf.pos[i])
	tf._remove(i)


## Trash near something that went away may hang in the air. Look below it, a few items per step.
func _check_holds() -> void:
	if _doubt.is_empty() or _item.size() >= MAX_AWAKE:
		return
	var space := get_world_3d().direct_space_state
	var q := _hold_query
	var n := 0
	var checked := 0
	var now := Time.get_ticks_msec()
	for i in _doubt:
		if tf.moving[i] and tf.alive[i]:
			continue
		if now < _doubt[i]:
			break      # the rest is younger
		_work[n] = i
		n += 1
		if not tf.alive[i] or tf.pos[i].y - tf.base_at(tf.pos[i]) < .3:
			continue
		q.shape_rid = _shape(i)
		q.transform = _at(i).translated(Vector3(0, -.3, 0))
		_exclude[0] = _body[i]
		q.exclude = _exclude
		if space.intersect_shape(q, 1).is_empty():
			wake(i)
		checked += 1
		if checked >= 6:
			break
	for slot in n:
		_doubt.erase(_work[slot])
