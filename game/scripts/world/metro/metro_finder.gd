class_name MetroFinder
extends WayFinder
## Ways in the streamed city. The field of 1 m covers only a window around the robot. A goal outside of it is reached in parts: a map of
## 32 m for the whole city knows the streets and bridges, and the fine way leads to the next place on that long way.

const SIDE := 201                      ## metres of the window
const AHEAD := [84.0, 60.0, 36.0]      ## the fine way goes this far along the long way. The next one counts if it finds none
const LONG := 32.0
const ROAD_LESS := 2.2                 ## a metre beside the streets costs as much as this many on one

static var _long: AStarGrid2D          ## shared, because it is large
static var _lock := Mutex.new()

var _stream: CityStream
var _world: MetroWorld
var _yard0 := Vector2.ZERO
var _yard: Array[Array] = []           ## [body, world cells]
var _chunks := {}                      ## as they were when the search began
var _from := Vector3.ZERO


func _frame(world: CityWorld) -> void:
	_world = world
	_stream = _world.stream
	_t0 = Vector2(world.def.base.x, world.def.base.z).round() - Vector2(SIDE / 2, SIDE / 2)
	_yard0 = _t0
	_w = SIDE
	_h = SIDE


func find(field: TrashField, from: Vector3, goals: Array[Vector3]) -> void:
	if busy():
		return
	_centre(from)
	super(field, from, goals)


func find_all(field: TrashField, starts: Array[Vector3], goal: Vector3) -> void:
	if busy():
		return
	_centre(goal)
	super(field, starts, goal)


func _centre(at: Vector3) -> void:
	_from = at
	_t0 = Vector2(at.x, at.z).round() - Vector2(SIDE / 2, SIDE / 2)
	_chunks.clear()
	for i in range(floori(_t0.x / CityStream.CHUNK), floori((_t0.x + SIDE) / CityStream.CHUNK) + 1):
		for j in range(floori(_t0.y / CityStream.CHUNK), floori((_t0.y + SIDE) / CityStream.CHUNK) + 1):
			var c: CityStream.Chunk = _stream._chunks.get(Vector2i(i, j))
			if c and c.near == 2:
				_chunks[Vector2i(i, j)] = c


func _copy(field: TrashField) -> Array:
	var city := super(field)
	for cells: PackedInt32Array in city[2]:      # the yard moves in the window
		for n in cells.size():
			var x := cells[n] % SIDE + int(_yard0.x - _t0.x)
			var z := cells[n] / SIDE + int(_yard0.y - _t0.y)
			cells[n] = z * SIDE + x if x >= 0 and z >= 0 and x < SIDE and z < SIDE else -1
	# A truck can appear anywhere after the static scenery was recorded.
	var truck := _world.truck
	if wheels and truck and absf(truck.speed) < .2 and absf(truck.position.y - _from.y) < 3:
		var footprint := PackedInt32Array()
		var center := Vector2i((Vector2(truck.position.x, truck.position.z) - _t0).round())
		for dx in range(-5, 6):
			for dz in range(-5, 6):
				var cell := center + Vector2i(dx, dz)
				var point := Vector3(_t0.x + cell.x, truck.position.y, _t0.y + cell.y)
				if region.has_point(cell) and truck.gap(point) < BODY:
					footprint.append(cell.y * SIDE + cell.x)
		city[2].append(footprint)
	for c: Crane in _world.cranes.all if _world.cranes else []:
		var cells := PackedInt32Array()
		var mid := Vector2i((Vector2(c.position.x, c.position.z) - _t0).round())
		for x in range(-2, 3):
			for z in range(-2, 3):
				if Rect2i(0, 0, SIDE, SIDE).has_point(mid + Vector2i(x, z)):
					cells.append((mid.y + z) * SIDE + mid.x + x)
		if not cells.is_empty():
			city[2].append(cells)
	return city


func _search(city: Array, from: Vector3, goals: Array[Vector3]) -> void:
	var here := Vector2(from.x, from.z)
	var close: Array[Vector3] = []
	for g in goals:
		if maxf(absf(g.x - from.x), absf(g.z - from.z)) < SIDE / 2 - 4:
			close.append(g)
	partial = close.is_empty()
	if not partial:
		super(city, from, close)
		return
	goals.sort_custom(func(p, q): return p.distance_squared_to(from) < q.distance_squared_to(from))
	var road := long_way(here, Vector2(goals[0].x, goals[0].z))
	for far: float in AHEAD:
		var next := here.move_toward(Vector2(goals[0].x, goals[0].z), far)
		for p in road:
			if p.distance_to(here) >= far:
				next = p if maxf(absf(p.x - here.x), absf(p.y - here.y)) < SIDE / 2 - 4 else next
				break
		super(city, from, [Vector3(next.x, 0, next.y)] as Array[Vector3])
		if way.size() > 1:
			destination = goals[0]
			return


## The middles of the squares between two places anywhere in the city, by street and bridge if it can be.
func long_way(a: Vector2, b: Vector2) -> PackedVector2Array:
	_lock.lock()
	if _long == null:
		_long = AStarGrid2D.new()
		_long.region = Rect2i(0, 0, 464, 400)
		_long.diagonal_mode = DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		_long.update()
		for i in _stream.ways.size():
			if _stream.ways[i] == 0:
				_long.set_point_solid(Vector2i(i % 464, i / 464))
			elif _stream.ways[i] == 2:
				_long.set_point_weight_scale(Vector2i(i % 464, i / 464), ROAD_LESS)
	var ends: Array[Vector2i] = []
	for p in [a, b]:
		var c := Vector2i(((p - CityStream.EXTENT.position) / LONG).floor()).clamp(Vector2i.ZERO, Vector2i(463, 399))
		var best := c
		var least := INF
		for i in range(-4, 5):
			for j in range(-4, 5):
				var q := c + Vector2i(i, j)
				var d := Vector2(i, j).length()
				if _long.region.has_point(q) and not _long.is_point_solid(q) and d < least:
					least = d
					best = q
		ends.append(best)
	var ids := _long.get_id_path(ends[0], ends[1])
	_lock.unlock()
	var out := PackedVector2Array()
	for i in ids:
		out.append(CityStream.EXTENT.position + (Vector2(i) + Vector2(.5, .5)) * LONG)
	return out


func _survey(_top: PackedFloat32Array, lies: Array, closed: Array[PackedInt32Array]) -> void:
	_land.resize(_w * _h)
	_y.resize(_w * _h)
	_toll.resize(_w * _h)
	_shore.clear()
	var top := PackedFloat32Array()
	top.resize(_w * _h)
	var level := _def.water_level
	for at: Vector2i in _chunks:
		var c: CityStream.Chunk = _chunks[at]
		var built: PackedByteArray = c.data.built
		var x0 := int(at.x * CityStream.CHUNK - _t0.x)
		var z0 := int(at.y * CityStream.CHUNK - _t0.y)
		for z in range(maxi(0, z0), mini(_h, z0 + 128)):
			var v := z - z0
			for x in range(maxi(0, x0), mini(_w, x0 + 128)):
				var u := x - x0
				var k := z * _w + x
				_land[k] = c.heights[v * 129 + u]
				if built[(v * 128 + u) >> 3] >> (u & 7) & 1:
					_shore.append(k)
				elif _land[k] < level:
					_shore.append(k)
				else:
					var q := (u >> 5) + (v >> 5) * 4
					var name_ := int(c.data.patches[q])
					var in_ := CityStream.unturn(name_ & 3, (u & 31) - 16.0, (v & 31) - 16.0)
					top[k] = lerpf(-.6, CityStream._pile_at(_stream._patches[name_ >> 2].pile, in_), CityStream.share_at(c.share, q * 16, in_))
	_climb(top)
	var valid: Array[PackedInt32Array] = []
	for cells in closed:
		var some := PackedInt32Array()
		for k in cells:
			if k >= 0:
				some.append(k)
		valid.append(some)
	super(top, lies, valid)


## Bridges: from the robot on, each cell gets the road or the ground, whichever lies closer to the step before.
func _climb(top: PackedFloat32Array) -> void:
	var decks := {}
	for at: Vector2i in _chunks:
		if not _chunks[at].deck.is_empty():
			decks[at] = _chunks[at]
	if decks.is_empty():
		return
	var low := PackedFloat32Array()
	low.resize(_w * _h)
	low.fill(-1000)
	var high := low.duplicate()
	for at: Vector2i in decks:
		var c: CityStream.Chunk = decks[at]
		var x0 := int(at.x * CityStream.CHUNK - _t0.x)
		var z0 := int(at.y * CityStream.CHUNK - _t0.y)
		for z in range(maxi(0, z0), mini(_h, z0 + 128)):
			for x in range(maxi(0, x0), mini(_w, x0 + 128)):
				low[z * _w + x] = c.deck[(z - z0) * 129 + x - x0]
				high[z * _w + x] = c.deck_top[(z - z0) * 129 + x - x0]
	var closed := {}
	for k in _shore:
		closed[k] = true
	var y := PackedFloat32Array()
	y.resize(_w * _h)
	y.fill(INF)
	var on := {}
	var start := (_h / 2) * _w + _w / 2
	y[start] = _from.y
	if low[start] > -900 and absf(low[start] - _from.y) < 2.0 or high[start] > -900 and absf(high[start] - _from.y) < 2.0:
		on[start] = true
	var line := PackedInt32Array([start])
	var n := 0
	while n < line.size():
		var k := line[n]
		n += 1
		var x := k % _w
		for q: int in [k - 1 if x > 0 else -1, k + 1 if x < _w - 1 else -1, k - _w, k + _w]:
			if q < 0 or q >= y.size() or y[q] != INF:
				continue
			var ground := _land[q] + maxf(0, top[q])
			var best := ground if not closed.has(q) else INF
			var deck := false
			for d in [low[q], high[q]]:
				if d > -900 and absf(d - y[k]) < minf(absf(best - y[k]), 1.6):
					best = d
					deck = true
			if best == INF or absf(best - y[k]) > 6:
				continue
			y[q] = best
			if deck:
				on[q] = true
			line.append(q)
	for k: int in on:
		_land[k] = y[k]
		top[k] = 0
	var shore := PackedInt32Array()
	for k in _shore:
		if not on.has(k):
			shore.append(k)
	_shore = shore
