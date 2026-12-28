class_name TrashBodies
extends Node3D
## A rigid body for every piece of trash. At rest a body is static and costs nothing. When something it leaned on goes,
## or when it is hit, it falls, rolls and knocks into things until it lies still again.
## Talks to the physics server directly, because thousands of nodes would be too slow.

const BIG := 1 << 9
const LITTER := 1 << 10
const LAND := 1 << 11
const MAX_AWAKE := 150
const REST := .22                    ## m/s below which something is lying still
const HARD := 4.5                    ## m/s lost at once that counts as a crash

var tf: TrashField
var _body: Array[RID] = []
var _item := {}                      ## awake item -> {"t", "still", "v", "from", "told", "dry"}
var _queue := {}                     ## items to wake, with the speed they start with
var _shapes := {}
var _doubt := {}                     ## items that may have lost their hold -> time to look, ms


func setup() -> void:
	_land()
	_body.resize(tf.count)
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
		PhysicsServer3D.body_set_collision_mask(b, 1 | BIG | LAND)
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
		PhysicsServer3D.shape_set_data(s, tf.box(i)[0])
		_shapes[k] = s
	return _shapes[k]


func _at(i: int) -> Transform3D:
	var b := Basis(tf.rot[i])
	return Transform3D(b, tf.pos[i] + tf.off[i] + b * (tf.box(i)[1] as Vector3))


func awake() -> int:
	return _item.size()


func free_body(i: int) -> void:
	_item.erase(i)
	_queue.erase(i)
	_doubt.erase(i)
	if _body[i].is_valid():
		PhysicsServer3D.free_rid(_body[i])
		_body[i] = RID()


func wake(i: int, v := Vector3.ZERO) -> void:
	if not tf.alive[i] or not _body[i].is_valid():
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
	for j in tf.near(tf.pos[i] + Vector3(0, tf.hgt[i] * .8, 0), tf.rad[i] + .35, true):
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
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, [1.0, 8.0, 40.0, 160.0, 900.0, 3000.0][tier - 1] * (4.0 if tf.slab[i] else 1.0))
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 1.5)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, .5)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, .08)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, .12)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, .9)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(v.z, 0, -v.x) * .8)
	_item[i] = {"t": 0.0, "still": 0.0, "v": v, "from": tf.pos[i], "told": false, "dry": tf.pos[i]}


func _rest(i: int) -> void:
	_item.erase(i)
	tf.moving[i] = 0
	PhysicsServer3D.body_set_mode(_body[i], PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(_body[i], PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))
	if tf.slab[i]:
		tf._lay(i)


func _physics_process(dt: float) -> void:
	for i in _queue.keys():
		if _item.size() >= MAX_AWAKE:
			break
		var v: Vector3 = _queue[i]
		_queue.erase(i)
		if tf.alive[i]:
			_start(i, v)
	for i in _item.keys():
		if not _item.has(i):      # broken by something else in this loop
			continue
		_move(i, _item[i], dt)
	_check_holds()


func _move(i: int, s: Dictionary, dt: float) -> void:
	var x: Transform3D = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_TRANSFORM)
	var v: Vector3 = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	s.t += dt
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
	if tf.world.is_water(p.x, p.z) and p.y < tf.world.water_level - .1:
		_drown(i, s)
		return
	if not tf.world.is_water(p.x, p.z):
		s.dry = p
	var lost: float = (s.v as Vector3).length() - v.length()
	s.v = v
	if lost > 1.6 and s.t > .1:
		tf.world.fx.thud(p, tf.rad[i], Data.trash[tf.type[i]].sound, lost * 1.4)
	if lost > HARD:
		_crash(i, lost)
		if not _item.has(i):
			return
	var spin: Vector3 = PhysicsServer3D.body_get_state(_body[i], PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	s.still = s.still + dt if v.length() < REST and spin.length() < .5 else 0.0
	if s.still > .35 or s.t > 12.0:
		_rest(i)


## A hard landing damages the thing that fell and whatever it fell on.
func _crash(i: int, lost: float) -> void:
	var tier: int = Data.trash[tf.type[i]].tier
	for j in tf.near(tf.pos[i], tf.rad[i] * .6):
		if j != i and Data.trash[tf.type[j]].tier < tier:
			tf.damage(j, tf.hp0[j] * lost * .07, tf.center(i))
	if tier >= 4 and tf.world.player and tf.world.player.position.distance_to(tf.pos[i]) < 14:
		tf.world.player.cam.kick(.02 * tier)
	tf.damage(i, tf.hp0[i] * lost * .055, tf.center(i) - Vector3(0, 1, 0))


## Fell into the river: gone, but what it was made of washes up where it left the bank.
func _drown(i: int, s: Dictionary) -> void:
	var d: Dictionary = Data.trash[tf.type[i]]
	tf.world.fx._fire("dust", tf.pos[i], 1.0)
	Sfx.play_at("land", tf.pos[i], -6, .7)
	tf.world.scrap.burst((s.dry as Vector3) + Vector3(0, .4, 0), .5, d.mix, Data.TIER_UNITS[d.tier - 1], Data.TIER_CHUNKS[d.tier - 1], tf.pos[i])
	tf._remove(i)


## Trash near something that went away may hang in the air. Look below it, a few items per step.
func _check_holds() -> void:
	if _doubt.is_empty() or _item.size() >= MAX_AWAKE:
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = 1 | BIG | LAND
	var n := 0
	for i in _doubt.keys():
		if tf.moving[i] and tf.alive[i]:
			continue
		if Time.get_ticks_msec() < _doubt[i]:
			break      # the rest is younger
		_doubt.erase(i)
		if not tf.alive[i] or tf.pos[i].y - tf.world.height_at(tf.pos[i].x, tf.pos[i].z) < .3:
			continue
		q.shape_rid = _shape(i)
		q.transform = _at(i).translated(Vector3(0, -.3, 0))
		q.exclude = [_body[i]]
		if space.intersect_shape(q, 1).is_empty():
			wake(i)
		n += 1
		if n >= 6:
			break
