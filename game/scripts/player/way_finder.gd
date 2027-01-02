class_name WayFinder
extends AStarGrid2D
## Finds the way a robot can really walk, on the 1 m height field of TrashField. Climbing costs time, a cliff or a big wreck
## costs so much that the way only goes through when there is none around it (then you can break through), houses and water
## are closed. find() returns at once and works in a thread: a long way takes about a tenth of a second.

var wheels := false
var avoid := Vector2.INF  ## centre of a failed approach, for a single detour
var cliff: float:
	get: return Travel.DRIVE if wheels else Travel.WALK
const BODY := .6            ## room that a robot needs around its middle
const BARRED := 40.0        ## metres of detour that are better than to break through something
const HEAD := 2.2           ## what hangs higher does not block

var way := PackedVector2Array()       ## the last way found: x and z, a point every STEP metres. Read it when find() has finished
var ways: Array[PackedVector2Array] = []      ## the same after find_all(), one for each start. Empty = no way
var clear := false          ## nothing has to be broken on it
var destination := Vector3.INF       ## original goal selected by the last find()
var partial := false        ## the goal is far, and `way` ends on the way there
const STEP := .25

var _def: CityDef
var _t0 := Vector2.ZERO
var _w := 0
var _h := 0
var _land := PackedFloat32Array()
var _shore := PackedInt32Array()       ## water and the edge of the city
var _y := PackedFloat32Array()
var _toll := PackedFloat32Array()      ## what it costs to step on a cell besides the distance, in metres
var _scenery: Array[Array] = []        ## [body, the cells it closes]
var _task := -1
var _gaps := {}    # sub-cell clearance between two solid pieces
const OFFSETS := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1), Vector2(1,1)]


static func of(world: CityWorld) -> WayFinder:
	return MetroFinder.new(world) if world is MetroWorld else WayFinder.new(world)


func _init(world: CityWorld) -> void:
	_def = world.def
	_frame(world)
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


func _frame(world: CityWorld) -> void:
	_t0 = world.trash._t0
	_w = world.trash._tw
	_h = world.trash._th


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
	destination = Vector3.INF
	var city := _copy(field)
	# Include late-built machines and the parked truck on a detour.
	# Only query the small area around an actual blocked approach.
	if wheels and avoid.is_finite():
		var travel := Travel.new()
		var walls := PackedInt32Array()
		var mid := Vector2i((avoid - _t0).round())
		for dx in range(-6, 7):
			for dz in range(-6, 7):
				var cell := mid + Vector2i(dx, dz)
				if not region.has_point(cell):
					continue
				var at := Vector3(_t0.x + cell.x, from.y, _t0.y + cell.y)
				at.y = field.support(at) + .65
				if not travel.clear_path(field.world, at, at, BODY):
					walls.append(cell.y * _w + cell.x)
		city[2].append(walls)
	_task = WorkerThreadPool.add_task(_search.bind(city, from, goals.duplicate()), true, "way home")


## Look for the shortest way from each of these starts to one place. Ignored while the last search still runs.
func find_all(field: TrashField, starts: Array[Vector3], goal: Vector3) -> void:
	if busy():
		return
	avoid = Vector2.INF
	_task = WorkerThreadPool.add_task(_search_all.bind(_copy(field), starts.duplicate(), goal), true, "ways to a place")


## [the piles, what lies around, the closed scenery]. The game goes on meanwhile, so the thread gets its own copy.
func _copy(field: TrashField) -> Array:
	var lies := [field.pos.duplicate(), field.type.duplicate(), field.alive.duplicate(), field.slab.duplicate(),
		field.wreck.duplicate(), field.rot.duplicate(), field.scl.duplicate(), field.off.duplicate()]
	var closed: Array[PackedInt32Array] = []
	for s in _scenery:      # wreckage that broke or sank is gone, and what comes back with the city is there only then
		if is_instance_valid(s[0]) and s[0].process_mode != Node.PROCESS_MODE_DISABLED:
			closed.append(s[1].duplicate())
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
	_survey(city[0], city[1], city[2])
	ways.clear()
	var end := _open(goal)
	for from in starts:
		ways.append(_smooth(_straighten(get_id_path(_open(from), end)), Vector2(from.x, from.z)))


func _search(city: Array, from: Vector3, goals: Array[Vector3]) -> void:
	_survey(city[0], city[1], city[2])
	if avoid.is_finite():
		var centre := Vector2i((avoid - _t0).round())
		for x in range(-2, 3):
			for z in range(-2, 3):
				var c := centre + Vector2i(x, z)
				if region.has_point(c) and (_t0 + Vector2(c)).distance_to(avoid) <= 2.0:
					_toll[c.y * _w + c.x] += BARRED * 6
	var a := _open(from)
	var best := INF
	var cells: Array[Vector2i] = []
	goals.sort_custom(func(p, q): return p.distance_squared_to(from) < q.distance_squared_to(from))
	for g in goals:
		# The 3D order can differ from the grid order on hills and bridges.
		# Only skip this goal if its shortest possible drive cannot win.
		var end := _open(g)
		if Vector2(a - end).length() >= best:
			continue
		var ids := get_id_path(a, end)
		var cost := _length(ids)
		if ids.size() > 0 and cost < best:
			best = cost
			destination = g
			cells = ids
	clear = false
	for i in range(1, cells.size()):
		clear = _compute_cost(cells[i - 1], cells[i]) < BARRED and (clear or i == 1)
	way = _smooth(_straighten(cells), Vector2(from.x, from.z))


func _survey(top: PackedFloat32Array, lies: Array, closed: Array[PackedInt32Array]) -> void:
	if _land.is_empty():
		_land.resize(_w * _h)
		for k in _land.size():
			var x := _t0.x + k % _w
			var z := _t0.y + k / _w
			_land[k] = _def.height(x, z)
			if _land[k] < _def.water_level or not _def.bounds.grow(-BODY).has_point(Vector2(x, z)):
				_shore.append(k)
		_y.resize(_land.size())
		_toll.resize(_land.size())
	fill_solid_region(region, false)
	for cells in closed + [_shore]:
		for k: int in cells:
			set_point_solid(Vector2i(k % _w, k / _w))
	for k in _land.size():
		_y[k] = _land[k] + maxf(0, top[k])
	_toll.fill(0)
	_gaps.clear()
	for k in range(_w + 1, _land.size() - _w - 1):
		var rim := _y[k] + cliff
		var walls := int(_y[k - 1] > rim) + int(_y[k + 1] > rim) + int(_y[k - _w] > rim) + int(_y[k + _w] > rim)
		if walls > 0:      # not close under a cliff: it pushes you away
			_toll[k] = maxf(_toll[k], 1.0)
		if walls > 2:      # and not along the edge of a shaft: you fall in and do not get out
			for q in [k - 1, k + 1, k - _w, k + _w, k - _w - 1, k - _w + 1, k + _w - 1, k + _w + 1]:
				if _y[q] > rim:
					_toll[q] = BARRED
	var edges := {}
	var pos: PackedVector3Array = lies[0]
	for i in pos.size():
		if lies[2][i] == 0 or lies[3][i] == 1 or Data.trash[lies[1][i]].tier < 2 or lies[4].has(i):      # what TrashField.collide() lets pass
			continue
		var turn := Basis(lies[5][i])
		var dims: Array = Data.trash[lies[1][i]].dims
		var scale_: float = lies[6][i]
		var half := Vector3(dims[0] * .41, dims[1] * .46, dims[2] * .41) * scale_
		var p: Vector3 = pos[i] + lies[7][i] + turn.y * dims[1] * .48 * scale_
		var up := turn.transposed().y.abs().dot(half)
		var r := half.length() + BODY + .95
		if p.x + r < _t0.x or p.z + r < _t0.y or p.x - r >= _t0.x + _w or p.z - r >= _t0.y + _h:
			continue
		var f := Vector2(turn.z.x, turn.z.z).normalized()
		var right := Vector2(f.y, -f.x)
		var box := turn.transposed()
		var size := Vector2((box * Vector3(right.x, 0, right.y)).abs().dot(half), (box * Vector3(f.x, 0, f.y)).abs().dot(half))
		for cz in range(maxi(0, ceili(p.z - r - _t0.y)), mini(_h, floori(p.z + r - _t0.y) + 1)):
			for cx in range(maxi(0, ceili(p.x - r - _t0.x)), mini(_w, floori(p.x + r - _t0.x) + 1)):
				var k := cz * _w + cx
				if p.y - up >= _y[k] + HEAD or p.y + up <= _y[k] + (Travel.STEP if wheels else .55):
					continue
				var delta := Vector2(_t0.x + cx - p.x, _t0.y + cz - p.z)
				var q := Vector2(right.dot(delta), f.dot(delta))
				var d := q.distance_to(q.clamp(-size, size))
				if wheels:
					# A low obstacle costs a brief lift. Avoid tall wrecks even
					# when a path through them would be a few metres shorter.
					if d < BODY:
						var rise := p.y + up - _y[k]
						_toll[k] = maxf(_toll[k], 4 + rise * 3 if rise < 1.8 else BARRED * 4)
					elif d < BODY + .95:
						_toll[k] = maxf(_toll[k], 2.0)
					continue
				if d < BODY + .95:
					_toll[k] = maxf(_toll[k], BARRED * 4 if d < BODY else 3.0)
				if d < 1 and d > 0:
					if not edges.has(k):
						edges[k] = []
					edges[k].append([q, size, right, f])
				elif d == 0:
					_toll[k] = BARRED * 5
	# A 1 m grid misses narrow passages. Test a common offset against
	# every adjacent box and guide the walker through the gap.
	for k: int in edges:
		if _toll[k] != BARRED * 4:
			continue
		for dir: Vector2 in OFFSETS:
			var offset := dir.normalized() * .38
			var fits := true
			for edge: Array in edges[k]:
				var q: Vector2 = edge[0] + Vector2(offset.dot(edge[2]), offset.dot(edge[3]))
				if q.distance_to(q.clamp(-edge[1], edge[1])) < .48:
					fits = false
					break
			if fits:
				_toll[k] = 15.0
				_gaps[k] = offset
				break


## The nearest cell to a place that is not closed.
func _open(p: Vector3) -> Vector2i:
	var c := Vector2i(clampi(roundi(p.x - _t0.x), 0, _w - 1), clampi(roundi(p.z - _t0.y), 0, _h - 1))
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
	var wall := absf(up) if wheels else up
	var d := 1.0
	if from.x != to.x and from.y != to.y:      # a cliff at the shoulder stops the robot too
		d = 1.4142
		wall = maxf(wall / 1.2, maxf(_y[from.y * _w + to.x], _y[to.y * _w + from.x]) - was)
	var penalty := BARRED if wall > cliff else 0.0
	if wheels and wall > cliff:
		# Price the full height of a wall. Several low obstacles are
		# preferable to a single jump the suspension cannot absorb.
		penalty = 4.0 * wall if wall < 1.25 else BARRED * wall
	return d + maxf(0, up) * 1.2 + _toll[k] + penalty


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
			if _gaps.has(ids[j - 1].y * _w + ids[j - 1].x):
				break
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
		var a: Vector2 = Vector2(ids[i]) + _gaps.get(ids[i].y * _w + ids[i].x, Vector2.ZERO)
		var b: Vector2 = Vector2(ids[i + 1]) + _gaps.get(ids[i + 1].y * _w + ids[i + 1].x, Vector2.ZERO)
		for s in n:
			out.append(_t0 + a.lerp(b, float(s) / n))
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
