class_name CityPlan
extends RefCounted
## The ground of a city as plain numbers: its heights, its surface and which district owns which cell. It depends only on the
## CityDef, so it is worked out once, on all cores, and kept while the same city loads again.

const TILE := 128            ## side of a tile of ground, m. Terrain, physics and the tops of the piles are split into these

const PAINT := 2             ## pixels per metre of `control`

static var _last: CityPlan

var key := ""
var half := 0.0              ## half the side of the world square, m
var side := 0                ## samples in a row, one per metre, both ends included
var land := PackedFloat32Array()       ## CityDef.land(): the ground itself
var walk := PackedFloat32Array()       ## CityDef.height(): what one walks on, with the bridges
var cells := 0               ## cells of the healing grid in a row
var dry := PackedByteArray()           ## 1 = land inside the bounds. This and the next two per cell
var zone_of := PackedByteArray()
var zone_w := PackedFloat32Array()     ## 1 inside its district, 0 far from it
var control: ImageTexture              ## CityDef.ground()

var _def: CityDef


static func of(def: CityDef) -> CityPlan:
	if _last == null or _last.key != def.key:
		_last = CityPlan.new()
		_last._work_out(def)
	return _last


func _work_out(def: CityDef) -> void:
	_def = def
	key = def.key
	half = def.half
	side = int(half * 2) + 1
	cells = int(half * 2 / CityWorld.CELL)
	# Each thread fills rows of its own and hands them over whole: packed arrays must not be written by two threads.
	for row: Array in _on_all_cores(side, _heights):
		land.append_array(row[0])
		walk.append_array(row[1])
	for row: Array in _on_all_cores(cells, _owners):
		dry.append_array(row[0])
		zone_of.append_array(row[1])
		zone_w.append_array(row[2])
	var paint := PackedByteArray()
	for row: PackedByteArray in _on_all_cores(int(half * 2) * PAINT, _cover):
		paint.append_array(row)
	control = ImageTexture.create_from_image(Image.create_from_data(int(half * 2) * PAINT, int(half * 2) * PAINT, false, Image.FORMAT_RGB8, paint))
	_def = null


## Runs work(row) -> Variant for every row and returns the results in order.
static func _on_all_cores(n: int, work: Callable) -> Array:
	var out := []
	out.resize(n)
	var lock := Mutex.new()
	var task := WorkerThreadPool.add_group_task(func(j: int):
		var got: Variant = work.call(j)
		lock.lock()
		out[j] = got
		lock.unlock(), n, -1, true, "ground of the city")
	WorkerThreadPool.wait_for_group_task_completion(task)
	return out


func _heights(j: int) -> Array:
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	a.resize(side)
	b.resize(side)
	for i in side:
		a[i] = _def.land(i - half, j - half)
		b[i] = _def.height(i - half, j - half)
	return [a, b]


func _cover(j: int) -> PackedByteArray:
	var n := int(half * 2) * PAINT
	var out := PackedByteArray()
	out.resize(n * 3)
	for i in n:
		var c := _def.ground(-half + (i + .5) / PAINT, -half + (j + .5) / PAINT)
		out[i * 3] = int(clampf(c.r, 0, 1) * 255)
		out[i * 3 + 1] = int(clampf(c.g, 0, 1) * 255)
		out[i * 3 + 2] = int(clampf(c.b, 0, 1) * 255)
	return out


func _owners(j: int) -> Array:
	var a := PackedByteArray()
	var b := PackedByteArray()
	var c := PackedFloat32Array()
	for q in [a, b, c]:
		q.resize(cells)
	for i in cells:
		var at := (Vector2(i, j) + Vector2.ONE * .5) * CityWorld.CELL - Vector2.ONE * half
		a[i] = 1 if _def.height(at.x, at.y) > _def.water_level and _def.bounds.has_point(at) else 0
		var bd := INF
		for k in _def.zones.size():
			var d: float = at.distance_to(_def.zones[k].pos) / _def.zones[k].radius
			if d < bd:
				bd = d
				b[i] = k
		c[i] = smoothstep(2.4, 1.0, bd)
	return [a, b, c]


func land_at(i: int, j: int) -> float:
	return land[clampi(j, 0, side - 1) * side + clampi(i, 0, side - 1)]


func tiles() -> int:
	return ceili(half * 2 / TILE)
