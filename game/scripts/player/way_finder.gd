class_name WayFinder
extends AStarGrid2D
## Finds the way a robot can really walk, on the 1 m height field of TrashField. Climbing costs time, a cliff or a big wreck
## costs so much that the way only goes through when there is none around it (then you can break through), houses and water
## are closed. find() returns at once and works in a thread: a long way takes about a tenth of a second.

const CLIFF := 1.6          ## a rise per metre that TrashField.collide() no longer lets a robot walk up
const BODY := .6            ## room that a robot needs around its middle
const BARRED := 40.0        ## metres of detour that are better than to break through something
const HEAD := 2.2           ## what hangs higher does not block

var way := PackedVector2Array()       ## the last way found: x and z, a point every STEP metres. Read it when find() has finished
var ways: Array[PackedVector2Array] = []      ## the same after find_all(), one for each start. Empty = no way
var clear := false          ## nothing has to be broken on it
const STEP := .25
const MARGIN := 70         ## metres around the start and the goals that a search looks at: enough to reach the next bridge

var _def: CityDef
var _plan: CityPlan
var _t0 := Vector2.ZERO
var _w := 0
var _h := 0
var _y := PackedFloat32Array()
var _toll := PackedFloat32Array()      ## what it costs to step on a cell besides the distance, in metres
var _scenery: Array[Array] = []        ## [body, the cells it closes]
var _part := Rect2i()                 ## the cells that the running search looks at
var _task := -1


func _init(world: CityWorld) -> void:
	_def = world.def
	_plan = world.plan
	_t0 = world.trash._t0
	_w = world.trash._tw
	_h = world.trash._th
	region = Rect2i(0, 0, _w, _h)
	diagonal_mode = DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	update()
	for body: StaticBody3D in world.find_children("*", "StaticBody3D", true, false):
		var cells := PackedInt32Array()
		for c in body.get_children():
			if c is CollisionShape3D:
				_cover(c, world, cells)
		if not cells.is_empty():
			_scenery.append([body, cells])


## Collects the cells in which a robot would touch this piece of scenery.
func _cover(c: CollisionShape3D, world: CityWorld, cells: PackedInt32Array) -> void:
	var box := AABB()
	if c.shape is BoxShape3D:
		box = AABB(-c.shape.size * .5, c.shape.size)
	elif c.shape is CylinderShape3D:
		box = AABB(Vector3(-c.shape.radius, -c.shape.height * .5, -c.shape.radius), Vector3(c.shape.radius * 2, c.shape.height, c.shape.radius * 2))
	elif c.shape is ConcavePolygonShape3D:      # only the part at body height, not a mast's yards
		var low := false
		for v: Vector3 in c.shape.get_faces():
			var at := c.global_transform * v
			if at.y < world.height_at(at.x, at.z) + HEAD:
				box = box.expand(v) if low else AABB(v, Vector3.ZERO)
				low = true
		if not low:
			return
	else:
		return
	var x := c.global_transform
	var size := x.basis.get_scale()
	var turned := x.basis.orthonormalized()
	var mid := x * box.get_center()
	var half := box.size * .5 * size
	if mid.y - half.y > world.height_at(mid.x, mid.z) + HEAD or half.y <= 0:
		return
	var r := Vector2(half.x, half.z).length() + BODY
	for cz in range(maxi(0, ceili(mid.z - r - _t0.y)), mini(_h, floori(mid.z + r - _t0.y) + 1)):
		for cx in range(maxi(0, ceili(mid.x - r - _t0.x)), mini(_w, floori(mid.x + r - _t0.x) + 1)):
			var d := turned.inverse() * Vector3(_t0.x + cx - mid.x, 0, _t0.y + cz - mid.z)
			if Vector2(maxf(0, absf(d.x) - half.x), maxf(0, absf(d.z) - half.z)).length() < BODY:
				cells.append(cz * _w + cx)


## Look for the shortest way to any of these places. Ignored while the last search still runs.
func find(field: TrashField, from: Vector3, goals: Array[Vector3]) -> void:
	if busy():
		return
	_task = WorkerThreadPool.add_task(_search.bind(_copy(field), from, goals.duplicate()), true, "way home")


## Look for the shortest way from each of these starts to one place. Ignored while the last search still runs.
func find_all(field: TrashField, starts: Array[Vector3], goal: Vector3) -> void:
	if busy():
		return
	_task = WorkerThreadPool.add_task(_search_all.bind(_copy(field), starts.duplicate(), goal), true, "ways to a place")


## [the piles, what lies around, the closed scenery]. The game goes on meanwhile, so the thread gets its own copy.
func _copy(field: TrashField) -> Array:
	var lies := [field.pos.duplicate(), field.rad.duplicate(), field.hgt.duplicate(), field.type.duplicate(), field.alive.duplicate(), field.slab.duplicate(), field.wreck.duplicate()]
	var closed: Array[PackedInt32Array] = []
	for s in _scenery:      # wreckage that broke or sank is gone, and what comes back with the city is there only then
		if is_instance_valid(s[0]) and s[0].process_mode != Node.PROCESS_MODE_DISABLED:
			closed.append(s[1])
	return [field._top.duplicate(), lies, closed]


func busy() -> bool:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		finish()
	return _task >= 0


func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _search_all(city: Array, starts: Array[Vector3], goal: Vector3) -> void:
	_frame(starts + ([goal] as Array[Vector3]))
	_survey(city[0], city[1], city[2])
	ways.clear()
	var end := _open(goal)
	for from in starts:
		ways.append(_smooth(_straighten(get_id_path(_open(from), end)), Vector2(from.x, from.z)))


func _search(city: Array, from: Vector3, goals: Array[Vector3]) -> void:
	goals.sort_custom(func(p, q): return p.distance_squared_to(from) < q.distance_squared_to(from))
	goals.resize(mini(goals.size(), 3))      # a far one is never the best, and would only make the search larger
	_frame(goals + ([from] as Array[Vector3]))
	_survey(city[0], city[1], city[2])
	var a := _open(from)
	var best := INF
	var cells: Array[Vector2i] = []
	for g in goals:
		if Vector2(g.x - from.x, g.z - from.z).length() >= best:      # even in a straight line it is further
			break
		var ids := get_id_path(a, _open(g))
		var cost := _length(ids)
		if ids.size() > 0 and cost < best:
			best = cost
			cells = ids
	clear = false
	for i in range(1, cells.size()):
		clear = _compute_cost(cells[i - 1], cells[i]) < BARRED and (clear or i == 1)
	way = _smooth(_straighten(cells), Vector2(from.x, from.z))


## Limits the search to the surroundings of these places.
func _frame(places: Array[Vector3]) -> void:
	_part = Rect2i(_cell(places[0]), Vector2i.ONE)
	for p in places:
		_part = _part.merge(Rect2i(_cell(p), Vector2i.ONE))
	_part = _part.grow(MARGIN).intersection(region)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(roundi(p.x - _t0.x), 0, _w - 1), clampi(roundi(p.z - _t0.y), 0, _h - 1))


func _survey(top: PackedFloat32Array, lies: Array, closed: Array[PackedInt32Array]) -> void:
	if _y.is_empty():
		_y.resize(_w * _h)
		_toll.resize(_y.size())
	fill_solid_region(region, true)
	fill_solid_region(_part, false)
	for cells in closed:
		for k: int in cells:
			set_point_solid(Vector2i(k % _w, k / _w))
	var inside := _def.bounds.grow(-BODY)
	for z in range(_part.position.y, _part.end.y):
		var at := (int(_t0.y + _plan.half) + z) * _plan.side + int(_t0.x + _plan.half)
		for x in range(_part.position.x, _part.end.x):
			var land := _plan.walk[at + x]
			_y[z * _w + x] = land + maxf(0, top[z * _w + x])
			if land < _def.water_level or not inside.has_point(_t0 + Vector2(x, z)):
				set_point_solid(Vector2i(x, z))
	_toll.fill(0)
	var foot := _y.duplicate()      # the height from which a robot steps on a cell, at worst
	var inner := _part.grow(-1)
	for z in range(inner.position.y, inner.end.y):
		for k in range(z * _w + inner.position.x, z * _w + inner.end.x):
			foot[k] = minf(_y[k], minf(minf(_y[k - 1], _y[k + 1]), minf(_y[k - _w], _y[k + _w])))
			var rim := _y[k] + CLIFF
			var walls := int(_y[k - 1] > rim) + int(_y[k + 1] > rim) + int(_y[k - _w] > rim) + int(_y[k + _w] > rim)
			if walls > 0:      # not close under a cliff: it pushes you away
				_toll[k] = maxf(_toll[k], 1.0)
			if walls > 2:      # and not along the edge of a shaft: you fall in and do not get out
				for q in [k - 1, k + 1, k - _w, k + _w, k - _w - 1, k - _w + 1, k + _w - 1, k + _w + 1]:
					if _y[q] > rim:
						_toll[q] = BARRED
	var pos: PackedVector3Array = lies[0]
	for i in pos.size():
		if not _part.has_point(Vector2i(int(pos[i].x - _t0.x), int(pos[i].z - _t0.y))):
			continue
		if lies[4][i] == 0 or lies[5][i] == 1 or Data.trash[lies[3][i]].tier < 3 or lies[6].has(i):      # what TrashField.collide() lets pass
			continue
		var p := pos[i]
		var r: float = lies[1][i] * .8 + .5
		var wide := r + .6      # it can pass there, but rather not
		for cz in range(maxi(0, ceili(p.z - wide - _t0.y)), mini(_h, floori(p.z + wide - _t0.y) + 1)):
			for cx in range(maxi(0, ceili(p.x - wide - _t0.x)), mini(_w, floori(p.x + wide - _t0.x) + 1)):
				var k := cz * _w + cx
				var d := Vector2(_t0.x + cx - p.x, _t0.y + cz - p.z).length()
				if d < wide and p.y < _y[k] + 1.7 and p.y + lies[2][i] * .8 > foot[k] + .55:
					_toll[k] = maxf(_toll[k], BARRED if d < r else 1.5)


## The nearest cell to a place that is not closed.
func _open(p: Vector3) -> Vector2i:
	var c := _cell(p)
	for r in 8:
		var best := Vector2i(-1, -1)
		var bd := INF
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := c + Vector2i(dx, dz)
				var d := Vector2(_t0.x + q.x - p.x, _t0.y + q.y - p.z).length()
				if maxi(absi(dx), absi(dz)) == r and d < bd and region.has_point(q) and not is_point_solid(q):
					bd = d
					best = q
		if best.x >= 0:
			return best
	return c


func _compute_cost(from: Vector2i, to: Vector2i) -> float:
	var k := to.y * _w + to.x
	var was := _y[from.y * _w + from.x]
	var up := _y[k] - was
	var wall := up
	var d := 1.0
	if from.x != to.x and from.y != to.y:      # a cliff at the shoulder stops the robot too
		d = 1.4142
		wall = maxf(up / 1.2, maxf(_y[from.y * _w + to.x], _y[to.y * _w + from.x]) - was)
	return d + maxf(0, up) * 1.2 + _toll[k] + (BARRED if wall > CLIFF else 0.0)


func _estimate_cost(from: Vector2i, to: Vector2i) -> float:
	return Vector2(from - to).length()


func _length(ids: Array[Vector2i]) -> float:
	var sum := 0.0
	for i in range(1, ids.size()):
		sum += _compute_cost(ids[i - 1], ids[i])
	return sum


## Leave out the corners that a straight line does not make worse.
func _straighten(ids: Array[Vector2i]) -> Array[Vector2i]:
	if ids.is_empty():
		return ids
	var out: Array[Vector2i] = [ids[0]]
	var i := 0
	while i < ids.size() - 1:
		var next := i + 1
		var along := _compute_cost(ids[i], ids[next])
		for j in range(i + 2, mini(ids.size(), i + 16)):
			along += _compute_cost(ids[j - 1], ids[j])
			if _line(ids[i], ids[j]) <= along + .01:
				next = j
		out.append(ids[next])
		i = next
	return out


## The cost of the straight line between two cells.
func _line(a: Vector2i, b: Vector2i) -> float:
	var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
	var sum := 0.0
	var was := a
	for s in range(1, n + 1):
		var c := Vector2i((Vector2(a).lerp(Vector2(b), float(s) / n)).round())
		if is_point_solid(c) or is_point_solid(Vector2i(was.x, c.y)) or is_point_solid(Vector2i(c.x, was.y)):
			return INF
		sum += _compute_cost(was, c)
		was = c
	return sum


## Points at even distances, with the corners rounded.
func _smooth(ids: Array[Vector2i], from: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not ids.is_empty():      # from a closed cell, on top of a wreck for example, the way still starts at the robot
		var start := _t0 + Vector2(ids[0])
		var steps := int(from.distance_to(start) / STEP)
		for s in steps:
			out.append(from.lerp(start, float(s) / steps))
	for i in ids.size() - 1:
		var n := maxi(1, roundi(Vector2(ids[i]).distance_to(ids[i + 1]) / STEP))
		for s in n:
			out.append(_t0 + Vector2(ids[i]).lerp(ids[i + 1], float(s) / n))
	if not ids.is_empty():
		out.append(_t0 + Vector2(ids[-1]))
	for pass_ in 2:
		var was := out.duplicate()
		for i in was.size():
			var r := mini(3, mini(i, was.size() - 1 - i))
			var sum := Vector2.ZERO
			for q in range(i - r, i + r + 1):
				sum += was[q]
			sum /= 2 * r + 1
			var c := Vector2i((sum - _t0).round())
			if not is_point_solid(c) and _toll[c.y * _w + c.x] < BARRED:
				out[i] = sum
	return out
