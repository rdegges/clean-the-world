class_name MetroBodies
extends TrashBodies
## Rigid bodies for the streamed city. A piece gets one when it moves, or when something near it moves. The surface of a pile is solid
## where something moves, and follows the pile down.

const ROOM := 2.2                      ## metres around a moving piece in which all others are solid
const PILE := 33

class Pile:
	var body: RID
	var shape: RID
	var task := -1
	var stale := false
	var data := []                     ## heights, lowest, highest

var _piles := {}                       ## patch -> Pile
var _around_t := {}                    ## awake item -> the place where its neighbors were made solid
var _near_ids := PackedInt32Array()


func setup() -> void:
	_body.resize(tf.count)
	_work.resize(tf.count)
	_above.resize(1024)
	_impact.resize(1024)
	_hold_query.collision_mask = 1 | BIG | LAND
	for slot in MAX_AWAKE + HANDS:
		_states.append({"t": 0.0, "still": 0.0, "v": Vector3.ZERO, "from": Vector3.ZERO, "told": false, "dry": Vector3.ZERO, "held": false, "by": null, "x": Transform3D()})


func _exit_tree() -> void:
	for key in _piles.keys():
		forget_pile(key)
	super()


func _give_body(i: int) -> void:
	if _body[i].is_valid():
		return
	var b := PhysicsServer3D.body_create()
	_body[i] = b
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(b, _shape(i))
	PhysicsServer3D.body_set_collision_layer(b, LITTER if Data.trash[tf.type[i]].tier == 1 else BIG)
	PhysicsServer3D.body_set_collision_mask(b, SOLID)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))
	PhysicsServer3D.body_set_space(b, get_world_3d().space)


## Everything that a moving piece can touch soon.
func _surround(i: int) -> void:
	var at := tf.pos[i]
	if _around_t.has(i) and at.distance_to(_around_t[i]) < 1.0:
		return
	_around_t[i] = at
	for slot in tf.near_into(_near_ids, at, tf.rad[i] + ROOM):
		var j := _near_ids[slot]
		if j != i and Data.trash[tf.type[j]].tier > 1:
			_give_body(j)
	_want_piles(at, tf.rad[i] + 2.0)


# ---- the piles -------------------------------------------------------------------------------------
func _want_piles(at: Vector3, r: float) -> void:
	for o in [Vector2(-r, -r), Vector2(r, -r), Vector2(-r, r), Vector2(r, r)]:
		var key := CityStream.patch_key(at.x + o.x, at.z + o.y)
		if not _piles.has(key) and _measurable(key):
			_piles[key] = Pile.new()
			_measure(key)


func _measurable(key: Vector3i) -> bool:
	var c: CityStream.Chunk = _stream()._chunks.get(Vector2i(key.x, key.y))
	return c != null and c.near == 2


func _stream() -> CityStream:
	return (tf as MetroTrash).stream


func _measure(key: Vector3i) -> void:
	var s := _stream()
	var c: CityStream.Chunk = s._chunks.get(Vector2i(key.x, key.y))
	if not c:
		return
	var p: Pile = _piles[key]
	p.stale = false
	p.task = WorkerThreadPool.add_task(_survey.bind(p, key.z, c.heights, s.form(c, key.z).pile, int(c.data.patches[key.z]) & 3, c.share.slice(key.z * 16, key.z * 16 + 16)), true, "pile")


static func _survey(p: Pile, q: int, ground: PackedFloat32Array, pile: PackedFloat32Array, turn: int, share: PackedFloat32Array) -> void:
	var out := PackedFloat32Array()
	out.resize(PILE * PILE)
	var low := INF
	var high := -INF
	for z in PILE:
		for x in PILE:
			var at := CityStream.unturn(turn, x - 16.0, z - 16.0)
			var y := ground[(z + q / 4 * 32) * 129 + x + q % 4 * 32] + maxf(0.0, lerpf(-.6, CityStream._pile_at(pile, at), CityStream.share_at(share, 0, at)))
			out[z * PILE + x] = y
			low = minf(low, y)
			high = maxf(high, y)
	p.data = [out, low, high]


func pile_changed(key: Vector3i) -> void:
	if _piles.has(key):
		_piles[key].stale = true


func forget_pile(key: Vector3i) -> void:
	var p: Pile = _piles.get(key)
	if not p:
		return
	if p.task >= 0:
		WorkerThreadPool.wait_for_task_completion(p.task)
	_free_pile(p)
	_piles.erase(key)


func _free_pile(p: Pile) -> void:
	for r in [p.body, p.shape]:
		if r.is_valid():
			PhysicsServer3D.free_rid(r)


func _build_piles() -> void:
	for key: Vector3i in _piles:
		var p: Pile = _piles[key]
		if p.task < 0:
			if p.stale:
				_measure(key)
				return
			continue
		if not WorkerThreadPool.is_task_completed(p.task):
			continue
		WorkerThreadPool.wait_for_task_completion(p.task)
		p.task = -1
		if p.stale:
			_measure(key)
			return
		_free_pile(p)
		p.shape = PhysicsServer3D.heightmap_shape_create()
		PhysicsServer3D.shape_set_data(p.shape, {"width": PILE, "depth": PILE, "heights": p.data[0], "min_height": p.data[1], "max_height": p.data[2]})
		p.body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(p.body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(p.body, LAND)
		PhysicsServer3D.body_set_collision_mask(p.body, 0)
		PhysicsServer3D.body_add_shape(p.body, p.shape)
		PhysicsServer3D.body_set_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM,
			Transform3D(Basis.IDENTITY, Vector3(key.x * 128 + key.z % 4 * 32 + 16, 0, key.y * 128 + key.z / 4 * 32 + 16)))
		PhysicsServer3D.body_set_space(p.body, get_world_3d().space)
		return


## Is the pile below this piece solid?
func _pile_ready(i: int) -> bool:
	var p: Pile = _piles.get(CityStream.patch_key(tf.pos[i].x, tf.pos[i].z))
	return p != null and p.body.is_valid()


# ---- as in TrashBodies ---------------------------------------------------------------------------------
func grab(i: int) -> bool:
	if not _item.has(i) and _available == 0:
		return false
	_give_body(i)
	_surround(i)
	return super(i)


func wake(i: int, v := Vector3.ZERO) -> void:
	if not tf.alive[i] or _wedged.has(i):
		return
	_give_body(i)
	super(i, v)


func sync_static(i: int) -> void:
	if _body[i].is_valid() and not tf.moving[i] and not tf.held.has(i):
		PhysicsServer3D.body_set_state(_body[i], PhysicsServer3D.BODY_STATE_TRANSFORM, _at(i))


func free_body(i: int) -> void:
	_waiting.erase(i)
	_around_t.erase(i)
	super(i)


func _start(i: int, v: Vector3) -> void:
	sync_static(i)
	_surround(i)
	super(i, v)


func _rest(i: int) -> void:
	super(i)
	_around_t.erase(i)
	if tf.alive[i]:
		var t := tf as MetroTrash
		var b := t.by_number[i >> 10]
		t._lift0[i] = -1.0
		t.stream.move(b.chunk, b.q, i & 1023, tf._xform(i))


func _physics_process(dt: float) -> void:
	_build_piles()
	for i: int in _queue.keys():      # what starts to fall needs something to fall on
		if not _pile_ready(i):
			_want_piles(tf.pos[i], .1)
			if _measurable(CityStream.patch_key(tf.pos[i].x, tf.pos[i].z)):
				_waiting[i] = _queue[i]
			_queue.erase(i)
	for i: int in _waiting.keys():
		if not tf.alive[i]:
			_waiting.erase(i)
		elif _pile_ready(i):
			_queue[i] = _waiting[i]
			_waiting.erase(i)
	super(dt)
	for i: int in _item:
		_surround(i)


var _waiting := {}


## A piece on the surface of its pile needs no other hold.
func _check_holds() -> void:
	for i: int in _doubt.keys():
		if tf.alive[i] and not tf.moving[i] and tf.pos[i].y < tf.support(tf.pos[i]) + .3:
			_doubt.erase(i)
		else:
			break
	if not _doubt.is_empty():
		var i: int = _doubt.keys()[0]
		if tf.alive[i]:
			_give_body(i)
			_around_t.erase(i)
			_surround(i)
			_around_t.erase(i)
	super()
