class_name TrashField
extends Node3D
## All trash in a city, stored as plain arrays and drawn with MultiMeshes.
## Everything is an item, also the slabs of packed scrap that the big piles are made of, down to the ground.
## TrashBodies gives every item a rigid body: take something away and whatever leaned on it falls.

## by = the player whose own blow broke it, also through Chain Collapse. Null for bots, for what falls and for sweeps.
signal item_broken(i: int, tier: int, by: Player)

const GRID := 3.0
const CHUNK := 52.0
const LAYOUT := 3                    ## raise it when trash is placed differently, so old saves do not clear the wrong items
const SLAB_CHUNK := 18.0
const HUSH := 6.0                    ## s after a sweep until the last pieces have come down
const FINES := .45                   ## how far the loose fines lie below the top of a pile, m
const VIS := [48.0, 85.0, 150.0, 0.0, 0.0, 0.0]

var world: CityWorld
var ready_ := false                  ## the whole city is loaded, set by CityWorld
var count := 0
var core_count := 0                  ## items of the part of the city that is filled first (CityDef.core). The others come in `blocks`
var blocks := {}                     ## district that was filled by itself -> [its first item, how many]
var pos := PackedVector3Array()      ## bottom centre
var yaw := PackedFloat32Array()
var tilt := PackedVector2Array()
var type := PackedInt32Array()
var hp := PackedFloat32Array()
var hp0 := PackedFloat32Array()
var rad := PackedFloat32Array()      ## horizontal radius
var hgt := PackedFloat32Array()
var scl := PackedFloat32Array()
var zone := PackedByteArray()
var slab := PackedByteArray()        ## 1 = packed scrap, part of a pile
var hid := PackedByteArray()         ## 1 = buried: not drawn and out of reach until the pile above it is gone
var wreck := {}                      ## item -> its entry in CityWorld._wreckage
var moving := PackedByteArray()      ## 1 = its body is falling or rolling
var held := {}                       ## items in the hands of a player: no query finds them, so nothing hits or aims at them
var rot: Array[Quaternion] = []
var off := PackedVector3Array()      ## from pos to the origin of the model
var home := PackedVector2Array()     ## where it lay at first; healing counts it there
var alive := PackedByteArray()
var _batches: Array[MultiMeshInstance3D] = []
var slot_mm: Array[MultiMesh] = []
var slot_i := PackedInt32Array()
var tint := PackedFloat32Array()

var zone_mass0 := PackedFloat32Array()
var zone_mass := PackedFloat32Array()
var zone_left := PackedInt32Array()
var alive_total := 0
var _grid := {}
var _ground := Rect2()               ## where trash may lie now: first the core of a large city, then all of it
var _heaps: Array[Dictionary] = []   ## {x, z, r, h, sd, zone, node}
var bodies: TrashBodies
var blasts: Blasts
var weak: WeakSpots
var _top_owner := PackedInt32Array() # Only removing the highest slab can lower a sample.
var _top := PackedFloat32Array()     ## height of the piles above the terrain, one value per metre
var _shown := PackedFloat32Array()   ## the same, easing towards _top
var _ease := PackedInt32Array()
var _easing := PackedByteArray()
var _ease_count := 0
var _changed_tiles := {}
var _expired := PackedInt32Array()
var _aim_ids := PackedInt32Array()
var _collision_ids := PackedInt32Array()
const CARDINAL := [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]
# Fixed-capacity FIFO. Each height cell can be pending at most once.
var _queued := PackedByteArray()
var _dirty := PackedInt32Array()
var _head := 0
var _pending := 0
var _visited_buckets := {}
var _layers: Array[Image] = []       ## _shown for the shaders: one picture for each tile, with a rim of one cell from its neighbours
var _stale := {}                      ## tiles whose picture changed
var _across := 1                     ## tiles in a row
var _tw := 0
var _th := 0
var _t0 := Vector2.ZERO
var _top_tex: Texture2DArray
# Physics can advance several ticks before presentation. Queue stable IDs
# so swap-removal cannot redirect a pending transform to a different item.
var _motion_ids := PackedInt32Array()
var _moving := PackedByteArray()
var _motion_count := 0
var _shaking := {}                   ## item -> time left
var _spots := HitSpots.new()
var _veiled := {}
var _veils := {}                     ## split screen: the same for each player
# A render cell is smaller than a draw batch. It only controls the occupied
# prefix of existing batches, never physics, the spatial index or save IDs.
const RENDER_CELL := 3.5
const VIEW_MARGIN := .2
var _cell_extent := 0.0
var _outside := PackedByteArray()
var _detached := PackedByteArray()
var _render_cells: Array[Array] = []
var _centres := PackedVector3Array()
var _radii := PackedFloat32Array()
var _culled := PackedByteArray()
const SECTOR := 64.0                 ## m. Render cells lie in sectors, and one that is too far away costs one test
const SIGHT := 260.0                 ## m beyond which nothing without a shadow is drawn: more than any view inside a district
var _sectors: Array[Dictionary] = [] ## {mid, r, cells, away}
var _last_view := Transform3D()
var _last_projection := Projection()
var _view_valid := false
var _split_views := []               ## split screen: [transform, projection] of each camera at the last full test

var _marked := {}                    ## item -> time left (scan)
var _survey := Survey.new()
var _sweep: Array[int] = []
var _sweep_wait := 0.0
var _hush := 0.0                     ## s in which nothing that falls or a bot hits can explode: a sweep makes piles fall


func _key(x: float, z: float) -> int:
	return (int(floorf(x / GRID)) + 512) * 1024 + int(floorf(z / GRID)) + 512


# ---- generation -----------------------------------------------------------------------
func generate() -> void:
	var def := world.def
	var rng := RandomNumberGenerator.new()
	rng.seed = def.seed_ * 1009 + 17 + (Game.shift - 1) * 7919      # every shift buries the city in its own way
	var types := Data.trash_for(world.key)
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	q.shape = sph
	var area := def.core if def.core.has_area() else def.bounds
	_ground = area
	var free := func(x: float, z: float, r: float) -> bool:
		if not area.grow(-r).has_point(Vector2(x, z)) or world.is_water(x, z):
			return false
		if Vector2(x - def.base.x, z - def.base.z).length() < 7.5 + r or Vector2(x - def.spawn.x, z - def.spawn.z).length() < 3.0 + r:
			return false
		sph.radius = maxf(r * .85, .3)
		q.transform.origin = Vector3(x, world.height_at(x, z) + sph.radius + .35, z)
		return space.intersect_shape(q, 1).is_empty()
	_t0 = def.bounds.position - Vector2(4, 4)
	_tw = int(def.bounds.size.x) + 8
	_th = int(def.bounds.size.y) + 8
	_top.resize(_tw * _th)
	_top_owner.resize(_top.size())
	_top_owner.fill(-1)
	_ease.resize(_top.size())
	_easing.resize(_top.size())
	zone_mass0.resize(def.zones.size())
	zone_mass.resize(def.zones.size())
	zone_left.resize(def.zones.size())
	# 1. heaps: the mountains first, then mounds between them
	for n in def.peaks.size():
		await world.pace(lerpf(.12, .17, float(n) / def.peaks.size()))
		var p: Array = def.peaks[n]
		var zi := 0
		for k in def.core_zones:
			if Vector2(p[0], p[1]).distance_to(def.zones[k].pos) / def.zones[k].radius < Vector2(p[0], p[1]).distance_to(def.zones[zi].pos) / def.zones[zi].radius:
				zi = k
		_add_heap(p[0], p[1], p[2], p[3], rng.randf() * 100, zi)
	for zi in def.core_zones:
		await world.pace(.17 + .005 * zi)
		var zn: Dictionary = def.zones[zi]
		var made := 0
		for attempt in int(zn.mounds) * 14:
			if made >= int(zn.mounds):
				break
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * float(zn.radius)
			var x: float = zn.pos.x + cos(a) * d
			var z: float = zn.pos.y + sin(a) * d
			var r := rng.randf_range(4.0, 9.0) * (1.0 if attempt < int(zn.mounds) * 6 else .7)
			if not free.call(x, z, r * .7):
				continue
			var clash := false
			for h in _heaps:
				if Vector2(x - h.x, z - h.z).length() < (r + h.r) * .55:
					clash = true
			if clash:
				continue
			_add_heap(x, z, r, r * rng.randf_range(.45, .75), rng.randf() * 100, zi)
			made += 1
	_shown = _top.duplicate()
	# 2. items: 78% on heaps, the rest scattered
	var heap_w := 0.0
	for h in _heaps:
		heap_w += h.r * h.r
	var total := def.item_count
	for h_i in _heaps.size():
		await world.pace(lerpf(.20, .40, float(h_i) / _heaps.size()))
		var h := _heaps[h_i]
		var n := int(total * .78 * h.r * h.r / maxf(heap_w, 1))
		var bias: float = def.zones[h.zone].get("bias", .5)
		var picks: Array = []
		for k in n:
			picks.append(_pick(types, rng, bias, h.r))
		picks.sort_custom(func(a, b): return Data.trash[a].tier > Data.trash[b].tier)
		for t in picks:
			var best := Vector3.INF
			for attempt in 4:
				var a := rng.randf() * TAU
				var d: float = h.r * 1.12 * pow(rng.randf(), .62)
				var x: float = h.x + cos(a) * d
				var z: float = h.z + sin(a) * d
				if not free.call(x, z, minf(_radius(t) * .8, 2.0)):
					continue
				if world.is_water(x, z) or not area.has_point(Vector2(x, z)):
					continue
				var y := _support(-1, x, z, _radius(t), INF)
				if y < best.y or best == Vector3.INF:
					best = Vector3(x, y, z)
			if best != Vector3.INF:
				_add_item(t, best, rng, h.zone, true)
	for zi in def.core_zones:
		var zn: Dictionary = def.zones[zi]
		var n := int(total * .22 / def.core_zones)
		for k in n:
			var t := _pick(types, rng, float(zn.get("bias", .5)) * .6, 99)
			for attempt in 5:
				var a := rng.randf() * TAU
				var d := sqrt(rng.randf()) * float(zn.radius) * 1.15
				var x: float = zn.pos.x + cos(a) * d
				var z: float = zn.pos.y + sin(a) * d
				if free.call(x, z, _radius(t) * .8):
					_add_item(t, Vector3(x, _support(-1, x, z, _radius(t), INF), z), rng, zi, false)
					break
	_add_wreckage(rng)
	core_count = count
	await world.pace(.40)
	await _fill_rest(types)
	await world.pace(.42)
	_load_dead()
	await world.pace(.45)
	_top_all()
	_shown = _top.duplicate()
	_expired.resize(count)
	_moving.resize(count)
	_outside.resize(count)
	_detached.resize(count)
	_motion_ids.resize(count)
	_aim_ids.resize(count)
	_collision_ids.resize(count)
	_queued.resize(_top.size())
	_dirty.resize(_top.size())
	_paint_tops()
	for i in count:
		hid[i] = 1 if slab[i] and _buried(i) else 0
	await _build_multimeshes()
	await world.pace(.78)
	_build_occluders()
	bodies = TrashBodies.new()
	bodies.tf = self
	add_child(bodies)
	bodies.setup()
	blasts = Blasts.new()
	blasts.tf = self
	add_child(blasts)
	weak = WeakSpots.new()
	add_child(weak)
	weak.setup(self)


## The rest of a large city, after the part that was filled first. Each district has a random generator of its own and a block of
## items of its own, so nothing that is added to one of them moves trash anywhere else.
func _fill_rest(types: Array) -> void:
	if world.def.zones.size() <= world.def.core_zones:
		return
	await world.build_rest()
	_ground = world.def.bounds
	_shown = _top.duplicate()
	for zi in range(world.def.core_zones, world.def.zones.size()):
		await world.pace(.40)
		var first := count
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world.def.seed_, zi, Game.shift])
		_fill_zone(zi, types, rng)
		_add_wreckage(rng, zi)
		blocks[zi] = [first, count - first]


## One district: its own mountains ("peaks"), mounds between them, and "items" things on and around them.
func _fill_zone(zi: int, types: Array, rng: RandomNumberGenerator) -> void:
	var def := world.def
	var zn: Dictionary = def.zones[zi]
	var bias: float = zn.get("bias", .5)
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	q.shape = sph
	var space := get_world_3d().direct_space_state
	var free := func(x: float, z: float, r: float) -> bool:
		if not def.bounds.grow(-r).has_point(Vector2(x, z)) or def.core.grow(r).has_point(Vector2(x, z)) or world.is_water(x, z) or not def.fillable(x, z, r):
			return false
		sph.radius = maxf(r * .85, .3)
		q.transform.origin = Vector3(x, world.height_at(x, z) + sph.radius + .35, z)
		return space.intersect_shape(q, 1).is_empty()
	var mine := _heaps.size()
	for p in zn.get("peaks", []):
		_add_heap(p[0], p[1], p[2], p[3], rng.randf() * 100, zi)
	var made := 0
	for attempt in int(zn.mounds) * 14:
		if made >= int(zn.mounds):
			break
		var d := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(zn.radius)
		var x: float = zn.pos.x + d.x
		var z: float = zn.pos.y + d.y
		var r := rng.randf_range(4.0, 9.0) * (1.0 if attempt < int(zn.mounds) * 6 else .7)
		if not free.call(x, z, r * .7):
			continue
		if _heaps.slice(mine).any(func(h): return Vector2(x - h.x, z - h.z).length() < (r + h.r) * .55):
			continue
		_add_heap(x, z, r, r * rng.randf_range(.45, .75), rng.randf() * 100, zi)
		made += 1
	_shown = _top.duplicate()
	var heap_w := 0.0
	for h in _heaps.slice(mine):
		heap_w += h.r * h.r
	for h in _heaps.slice(mine):
		var picks: Array = []
		for k in int(zn.items * .78 * h.r * h.r / heap_w):
			picks.append(_pick(types, rng, bias, h.r))
		picks.sort_custom(func(a, b): return Data.trash[a].tier > Data.trash[b].tier)
		for t in picks:
			var best := Vector3.INF
			for attempt in 4:
				var d: Vector2 = Vector2.from_angle(rng.randf() * TAU) * h.r * 1.12 * pow(rng.randf(), .62)
				if not free.call(h.x + d.x, h.z + d.y, minf(_radius(t) * .8, 2.0)):
					continue
				var y := _support(-1, h.x + d.x, h.z + d.y, _radius(t), INF)
				if y < best.y or best == Vector3.INF:
					best = Vector3(h.x + d.x, y, h.z + d.y)
			if best != Vector3.INF:
				_add_item(t, best, rng, zi, true)
	for k in int(zn.items * .22):
		var t := _pick(types, rng, bias * .6, 99)
		for attempt in 5:
			var d := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(zn.radius) * 1.15
			var x: float = zn.pos.x + d.x
			var z: float = zn.pos.y + d.y
			if free.call(x, z, _radius(t) * .8):
				_add_item(t, Vector3(x, _support(-1, x, z, _radius(t), INF), z), rng, zi, false)
				break


## Street wreckage can be broken too. It stays where it stands, and CityWorld draws it.
func _add_wreckage(rng: RandomNumberGenerator, only := -1) -> void:
	for path in world._wreckage:
		for w in world._wreckage[path]:
			if not Data.wrecks.has(w.id) or w.item >= 0:
				continue
			var t: int = Data.wrecks[w.id]
			var s: float = w.x.basis.get_scale().x
			var zi := 0
			for k in world.def.zones.size():
				if world.def.zones[k].pos.distance_to(Vector2(w.x.origin.x, w.x.origin.z)) < world.def.zones[zi].pos.distance_to(Vector2(w.x.origin.x, w.x.origin.z)):
					zi = k
			if only >= 0 and zi != only:
				continue
			var i := _append(t, w.x.origin, w.x.basis.get_rotation_quaternion(), s, zi, rng)
			rad[i] = _radius(t) * s
			hgt[i] = Data.trash[t].dims[1] * s
			wreck[i] = w
			w.item = i
			_grid_add(i)


## Wreckage that the healing ground swallowed.
func sink(i: int) -> void:
	if alive[i]:
		alive[i] = 0
		alive_total -= 1
		zone_left[zone[i]] -= 1
		_shaking.erase(i)
		_marked.erase(i)
		_grid[_key(pos[i].x, pos[i].z)].erase(i)


func _radius(t: int) -> float:
	var d: Array = Data.trash[t].dims
	return (maxf(d[0], d[2]) * .62 + minf(d[0], d[2]) * .38) * .5


func _pick(types: Array, rng: RandomNumberGenerator, bias: float, room: float) -> int:
	for attempt in 8:
		var u := rng.randf()
		var tier := 0
		for k in 6:
			var w: float = Data.TIER_SHARE[k] * lerpf([1.25, 1.1, .8, .5, .3, .12][k], [.75, .9, 1.25, 1.6, 1.9, 2.4][k], bias)
			u -= w
			if u <= 0:
				tier = k
				break
		var l: Array = types[tier]
		if l.is_empty():
			continue
		var t: int = l[rng.randi() % l.size()]
		if _radius(t) < room * .75:
			return t
	return types[0][rng.randi() % types[0].size()]


## A pile: columns of packed scrap slabs from the surface down to the ground, over a skin of loose fines.
func _add_heap(x: float, z: float, r: float, h: float, sd: float, zi: int) -> void:
	var n := MeshInstance3D.new()
	n.mesh = world.heap_mesh(r, h, sd, clampi(int(r * 4), 28, 60), clampi(int(r * 1.4), 10, 22),
		func(dx: float, dz: float): return world.height_at(x + dx, z + dz) - world.height_at(x, z))
	n.material_override = world._heap_mat(false)
	n.position = Vector3(x, world.height_at(x, z), z)
	n.custom_aabb = AABB(Vector3(-r * 1.3, -4, -r * 1.3), Vector3(r * 2.6, h * 2 + 8, r * 2.6))
	add_child(n)
	_heaps.append({"x": x, "z": z, "r": r, "h": h, "sd": sd, "zone": zi, "node": n})
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sd * 1000) + 5
	var s := clampf(r / 10.0, .85, 1.15)
	var step := Data.SLAB_STEP * s
	var layer := Data.SLAB_THICK * s
	var space := get_world_3d().direct_space_state
	var q := PhysicsPointQueryParameters3D.new()
	var c := int(ceilf(r * 1.1 / step))
	for a in range(-c, c + 1):
		for b in range(-c, c + 1):
			var dx := (a + rng.randf_range(-.28, .28)) * step
			var dz := (b + rng.randf_range(-.28, .28)) * step
			var y := world.heap_profile(dx, dz, r, sd) * h
			if y < .35 or not _ground.has_point(Vector2(x + dx, z + dz)) or world.is_water(x + dx, z + dz):
				continue
			var foot := world.height_at(x + dx, z + dz)
			var below := heap_height(x + dx, z + dz)      # another pile already fills this part
			var e := .8
			var up := Vector3(world.heap_profile(dx - e, dz, r, sd) - world.heap_profile(dx + e, dz, r, sd), 2 * e / h,
				world.heap_profile(dx, dz - e, r, sd) - world.heap_profile(dx, dz + e, r, sd)).normalized()
			var top := y
			while y > .3 and (y > below + .3 or y == top and y > below):
				var t: int = Data.slabs[rng.randi() % 6 if rng.randf() < .86 or r < 6 else 6 + rng.randi() % 3]
				var lie := up if y == top else Vector3(rng.randfn(0, .12), 1, rng.randfn(0, .12)).normalized()
				var side := lie.cross(Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)).normalized()
				var at := Vector3(x + dx, foot + y - .55 * s, z + dz)
				q.position = at
				y -= layer
				if not space.intersect_point(q, 1).is_empty():
					continue
				_add_slab(t, at, Basis(side, lie, side.cross(lie)), s * rng.randf_range(.9, 1.1), zi, rng)
	_shown = _top.duplicate()


func _add_slab(t: int, mid: Vector3, b: Basis, s: float, zi: int, rng: RandomNumberGenerator) -> void:
	var i := _append(t, mid, b.get_rotation_quaternion(), s, zi, rng)
	slab[i] = 1
	rad[i] = Data.SLAB_STEP * .62 * s
	hgt[i] = Data.SLAB_THICK * s
	pos[i] = mid - Vector3(0, hgt[i] * .5, 0)
	off[i] = Vector3(0, hgt[i] * .5, 0)
	_grid_add(i)
	_lay(i)


# ---- top of the piles ------------------------------------------------------------------
## Height above the terrain that slab i gives to cell (cx, cz), or 0.
func _dome(i: int, cx: int, cz: int) -> float:
	var x := _t0.x + cx
	var z := _t0.y + cz
	var dx := x - pos[i].x
	var dz := z - pos[i].z
	var R := Data.SLAB_STEP * .95 * scl[i]
	var d := (dx * dx + dz * dz) / (R * R)
	if d >= 1.0:
		return 0.0
	var n := rot[i] * Vector3.UP
	if n.y < 0:
		n = -n
	var lean := clampf((n.x * dx + n.z * dz) / maxf(n.y, .45), -1.2, 1.2)
	return pos[i].y + hgt[i] * 1.12 - lean - d * .25 * scl[i] - world.height_at(x, z)


func _cells(i: int) -> Rect2i:
	var R := Data.SLAB_STEP * .95 * scl[i]
	var a := Vector2i(maxi(0, ceili(pos[i].x - R - _t0.x)), maxi(0, ceili(pos[i].z - R - _t0.y)))
	var b := Vector2i(mini(_tw - 1, floori(pos[i].x + R - _t0.x)), mini(_th - 1, floori(pos[i].z + R - _t0.y)))
	return Rect2i(a, (b - a + Vector2i.ONE).max(Vector2i.ZERO))


## A slab comes to rest: the pile is at least this high here.
func _lay(i: int) -> void:
	var c := _cells(i)
	for cz in range(c.position.y, c.end.y):
		for cx in range(c.position.x, c.end.x):
			var k := cz * _tw + cx
			var y := _dome(i, cx, cz)
			if y > _top[k]:
				_top[k] = y
				_top_owner[k] = i
				if ready_:
					_schedule_ease(k)


## A slab left its place: measure again what is below.
func _lift(i: int) -> void:
	var c := _cells(i)
	for cz in range(c.position.y, c.end.y):
		for cx in range(c.position.x, c.end.x):
			var k := cz * _tw + cx
			if _top_owner[k] == i and not _queued[k]:
				_queued[k] = 1
				_dirty[(_head + _pending) % _dirty.size()] = k
				_pending += 1


func _top_all() -> void:
	_top.fill(0)
	_top_owner.fill(-1)
	for i in count:
		if slab[i] and alive[i]:
			_lay(i)


# Look up the heaps sampling each dirty region, including the bilinear halo.
# Invalidations are immediate. Refit at most one settled surface per frame.
const OCC_TILE := 8
var _occlusion_tiles := {}
var _pending_refits := {}
var _terrain_time := 0.0


func _build_occluders() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for h in _heaps:
		var surface: MeshInstance3D = h.node
		var arrays := surface.mesh.surface_get_arrays(0)
		var occ := OccluderInstance3D.new()
		occ.hide()
		occ.position = surface.position
		occ.occluder = ArrayOccluder3D.new()
		add_child(occ)
		# Retain source geometry. Reading it back on a hit can stall rendering.
		occ.set_meta("vertices", arrays[Mesh.ARRAY_VERTEX])
		occ.set_meta("indices", arrays[Mesh.ARRAY_INDEX])
		var center := Vector2(h.x, h.z) - _t0
		var pad := Vector2.ONE * (float(h.r) * 1.25 + 1.1)
		var lo := ((center - pad) / OCC_TILE).floor()
		var hi := ((center + pad) / OCC_TILE).floor()
		for z in range(int(lo.y), int(hi.y) + 1):
			for x in range(int(lo.x), int(hi.x) + 1):
				_occlusion_tiles.get_or_add(Vector2i(x, z), []).append(occ)
		_refit(occ)


func _refit(occ: OccluderInstance3D) -> void:
	var verts: PackedVector3Array = occ.get_meta("vertices").duplicate()
	var has_height := false
	for i in verts.size():
		var v := verts[i] + occ.position
		var height := _bilinear(_shown, v.x, v.z)
		has_height = has_height or height > .25
		# Stay 5 cm below the surface displaced by heap.gdshader.
		verts[i].y += height - .55 - (.6 if height <= .25 else 0.)
	if has_height:
		occ.occluder.set_arrays(verts, occ.get_meta("indices"))
		occ.show()


func _schedule_ease(k: int) -> void:
	if not _easing[k]:
		_easing[k] = 1
		_ease[_ease_count] = k
		_ease_count += 1


func _update_occluders(dt: float) -> void:
	if _occlusion_tiles.is_empty():
		return
	_terrain_time += dt
	_changed_tiles.clear()
	for slot in _ease_count:
		var k := _ease[slot]
		var tile := Vector2i(int(k) % _tw, int(k) / _tw) / OCC_TILE
		if _changed_tiles.has(tile):
			continue
		_changed_tiles[tile] = true
		if not _occlusion_tiles.has(tile):
			continue
		for occ in _occlusion_tiles[tile]:
			if occ.visible:
				occ.hide()
			_pending_refits[occ] = _terrain_time + .35
	var due: OccluderInstance3D
	for occ in _pending_refits:
		if _pending_refits[occ] <= _terrain_time:
			due = occ
			break
	if due:
		_refit(due)
		_pending_refits.erase(due)


func _measure(dt: float) -> void:
	var most := mini(_pending, maxi(40, _pending / 20))
	for slot in most:
		var k := _dirty[_head]
		_head = (_head + 1) % _dirty.size()
		_pending -= 1
		_queued[k] = 0
		var cx: int = k % _tw
		var cz: int = k / _tw
		var x := _t0.x + cx
		var z := _t0.y + cz
		var gx := int(floorf(x / GRID))
		var gz := int(floorf(z / GRID))
		var y := 0.0
		var owner := -1
		for a in range(gx - 1, gx + 2):
			for b in range(gz - 1, gz + 2):
				var key := (a + 512) * 1024 + b + 512
				if not _grid.has(key):
					continue
				for i in _grid[key]:
					if slab[i] and not moving[i]:
						var height := _dome(i, cx, cz)
						if height > y:
							y = height
							owner = i
		_top_owner[k] = owner
		_top[k] = y
		_schedule_ease(k)
	_update_occluders(dt)
	if _ease_count == 0:
		return
	# _top stays fixed throughout uncovering. Adjacent cells share buckets.
	_visited_buckets.clear()
	var remaining := 0
	for slot in _ease_count:
		var k := _ease[slot]
		var d := _top[k] - _shown[k]
		if absf(d) < .02:
			_shown[k] = _top[k]
			_easing[k] = 0
			_uncover(k)
		else:
			_ease[remaining] = k
			remaining += 1
			_shown[k] += clampf(d, -dt * 5.0, dt * 5.0) if absf(d) < 1.5 else d * minf(1.0, dt * 6.0)
		_paint_top(k % _tw, k / _tw, _shown[k])
	_ease_count = remaining
	for layer: int in _stale:
		RenderingServer.texture_2d_update(_top_tex.get_rid(), _layers[layer], layer)
	_stale.clear()


const LAYER := 128                   ## cells of a tile in a row, without the rim

## Pictures of the tops for heap.gdshader, one per tile, so that a hit uploads only the tile it changed.
func _paint_tops() -> void:
	_across = ceili(float(_tw) / LAYER)
	var down := ceili(float(_th) / LAYER)
	var all := Image.create_from_data(_tw, _th, false, Image.FORMAT_RF, _shown.to_byte_array())
	_layers.clear()
	for tz in down:
		for tx in _across:
			var img := Image.create(LAYER + 2, LAYER + 2, false, Image.FORMAT_RF)
			var from := Vector2i(tx, tz) * LAYER - Vector2i.ONE
			var part := Rect2i(from, Vector2i.ONE * (LAYER + 2)).intersection(Rect2i(0, 0, _tw, _th))
			img.blit_rect(all, part, part.position - from)
			_layers.append(img)
	_top_tex = Texture2DArray.new()
	_top_tex.create_from_images(_layers)
	RenderingServer.global_shader_parameter_set("pile_top", _top_tex)
	RenderingServer.global_shader_parameter_set("pile_rect", Vector4(_t0.x, _t0.y, _across, down))


## One cell, in its own tile and in the rims of the tiles beside it.
func _paint_top(cx: int, cz: int, y: float) -> void:
	for tz in range(maxi(0, (cz - 1) / LAYER), mini(_layers.size() / _across - 1, (cz + 1) / LAYER) + 1):
		for tx in range(maxi(0, (cx - 1) / LAYER), mini(_across - 1, (cx + 1) / LAYER) + 1):
			var layer := tz * _across + tx
			_layers[layer].set_pixel(cx - tx * LAYER + 1, cz - tz * LAYER + 1, Color(y, 0, 0))
			_stale[layer] = true


## What the shaders see at a cell.
func painted_top(cx: int, cz: int) -> float:
	return _layers[cz / LAYER * _across + cx / LAYER].get_pixel(cx % LAYER + 1, cz % LAYER + 1).r


## Is this slab too deep inside a pile to be seen?
func _buried(i: int) -> bool:
	var y := pos[i].y + hgt[i]
	var r := Data.SLAB_STEP * .85 * scl[i]
	for o in [Vector2.ZERO, Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		var x: float = pos[i].x + o.x
		var z: float = pos[i].z + o.y
		if world.height_at(x, z) + _bilinear(_top, x, z) < y + .55 * scl[i]:
			return false
	return true


func _uncover(k: int) -> void:
	var x := _t0.x + k % _tw
	var z := _t0.y + k / _tw
	var gx := int(floorf(x / GRID))
	var gz := int(floorf(z / GRID))
	for a in range(gx - 1, gx + 2):
		for b in range(gz - 1, gz + 2):
			var key := (a + 512) * 1024 + b + 512
			if _visited_buckets.has(key):
				continue
			_visited_buckets[key] = true
			if not _grid.has(key):
				continue
			for i in _grid[key]:
				if hid[i] and not _buried(i):
					show_item(i)


func show_item(i: int) -> void:
	if hid[i]:
		hid[i] = 0
		# Buried items were absent from both the original bounds and render cells.
		_detached[i] = 1
		_push(i)


func _bilinear(m: PackedFloat32Array, x: float, z: float) -> float:
	var u := x - _t0.x
	var v := z - _t0.y
	var cx := int(u)
	var cz := int(v)
	if u < 0 or v < 0 or cx >= _tw - 1 or cz >= _th - 1:
		return 0.0
	var k := cz * _tw + cx
	return lerpf(lerpf(m[k], m[k + 1], u - cx), lerpf(m[k + _tw], m[k + _tw + 1], u - cx), v - cz)


## Height of the piles above the terrain.
func heap_height(x: float, z: float) -> float:
	return maxf(0.0, _bilinear(_shown if ready_ or _shown.size() == _top.size() else _top, x, z))


func floor_height(x: float, z: float) -> float:
	return world.height_at(x, z) + heap_height(x, z)


func _add_item(t: int, p: Vector3, rng: RandomNumberGenerator, zi: int, on_heap: bool) -> void:
	var d: Dictionary = Data.trash[t]
	var s := rng.randf_range(.9, 1.15) if d.tier < 5 else 1.0
	var yaw := rng.randf() * TAU
	var lean: float = [.55, .4, .3, .2, .12, .07][d.tier - 1]
	var tl := Vector2(rng.randfn(0, lean), rng.randfn(0, lean))
	if on_heap:   # lie along the slope of the pile
		var e := .5
		tl += Vector2(heap_height(p.x, p.z + e) - heap_height(p.x, p.z - e), -(heap_height(p.x + e, p.z) - heap_height(p.x - e, p.z))) * .8
	tl = tl.limit_length(.9)
	if d.tier > 1 and p.y - world.height_at(p.x, p.z) < .12:   # nothing balances on a corner on bare ground
		tl = tl.limit_length(.05)
	var i := _append(t, p, (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tl.x) * Basis(Vector3.BACK, tl.y)).get_rotation_quaternion(), s, zi, rng)
	rad[i] = _radius(t) * s
	hgt[i] = d.dims[1] * s
	_grid_add(i)


func _append(t: int, p: Vector3, q: Quaternion, s: float, zi: int, rng: RandomNumberGenerator) -> int:
	var d: Dictionary = Data.trash[t]
	var i := count
	count += 1
	pos.append(p)
	rot.append(q)
	off.append(Vector3.ZERO)
	home.append(Vector2(p.x, p.z))
	type.append(t)
	var h: float = Data.TIER_HP[d.tier - 1] * Game.city_hp()
	hp.append(h)
	hp0.append(h)
	rad.append(.3)
	hgt.append(.3)
	scl.append(s)
	zone.append(zi)
	slab.append(0)
	hid.append(0)
	moving.append(0)
	alive.append(1)
	tint.append(rng.randf_range(-.22, .18))
	slot_mm.append(null)
	slot_i.append(0)
	var m: float = 0.0 if d.has("wreck") else Data.TIER_UNITS[d.tier - 1]
	zone_mass0[zi] += m
	zone_mass[zi] += m
	zone_left[zi] += 1
	alive_total += 1
	world.add_mass(p.x, p.z, sqrt(m), true)
	return i


func _grid_add(i: int) -> void:
	var k := _key(pos[i].x, pos[i].z)
	if not _grid.has(k):
		_grid[k] = []
	_grid[k].append(i)


## Resting height for something of radius r at (x, z), considering only things whose top is below max_y.
func _support(me: int, x: float, z: float, r: float, max_y: float) -> float:
	var y := floor_height(x, z)
	var c := int(ceilf((r + 3.0) / GRID)) if r > 1.5 else 1
	var gx := int(floorf(x / GRID))
	var gz := int(floorf(z / GRID))
	for a in range(gx - c, gx + c + 1):
		for b in range(gz - c, gz + c + 1):
			var l = _grid.get((a + 512) * 1024 + b + 512)
			if l == null:
				continue
			for j in l:
				if j == me or slab[j] or wreck.has(j):
					continue
				var p := pos[j]
				var rr := (r + rad[j]) * .55
				var dx := p.x - x
				var dz := p.z - z
				if dx * dx + dz * dz < rr * rr:
					var top := p.y + hgt[j] * .62
					if top > y and p.y < max_y:
						y = top
	return y


func _xform(i: int, squash := 1.0) -> Transform3D:
	return Transform3D(Basis(rot[i]).scaled_local(Vector3(scl[i], scl[i] * squash, scl[i])), pos[i] + off[i])


## Half size of the box an item is for the physics, in its own axes, and the centre of that box.
func box_half(i: int) -> Vector3:
	var s := scl[i]
	if slab[i]:
		return Vector3(Data.SLAB_STEP * .36, Data.SLAB_THICK * .46, Data.SLAB_STEP * .36) * s
	var d: Array = Data.trash[type[i]].dims
	return Vector3(maxf(d[0] * .41, .05), maxf(d[1] * .46, .04), maxf(d[2] * .41, .05)) * s


func box_center(i: int) -> Vector3:
	return Vector3.ZERO if slab[i] else Vector3(0, Data.trash[type[i]].dims[1] * .48 * scl[i], 0)


## The body of item i moved to x (centre of its box).
func place(i: int, x: Transform3D) -> void:
	# Its original cell is no longer a conservative bound.
	_detached[i] = 1
	_outside[i] = 0
	var h := box_half(i)
	rot[i] = x.basis.get_rotation_quaternion()
	var m := x.basis
	var half := Vector3(absf(m.x.x) * h.x + absf(m.y.x) * h.y + absf(m.z.x) * h.z, absf(m.x.y) * h.x + absf(m.y.y) * h.y + absf(m.z.y) * h.z,
		absf(m.x.z) * h.x + absf(m.y.z) * h.y + absf(m.z.z) * h.z)
	var was := _key(pos[i].x, pos[i].z)
	pos[i] = x.origin - Vector3(0, half.y, 0)
	off[i] = x.origin - m * box_center(i) - pos[i]
	if not slab[i]:
		hgt[i] = half.y * 2.1
		rad[i] = (maxf(half.x, half.z) * .62 + minf(half.x, half.z) * .38) * 1.15
	var now := _key(pos[i].x, pos[i].z)
	if now != was:
		_grid[was].erase(i)
		_grid_add(i)
	if not _moving[i]:
		_motion_ids[_motion_count] = i
		_motion_count += 1
		_moving[i] = 1


# Draw only the occupied prefix of each batch. Swapping the last visible
# instance into a hole keeps gameplay IDs and the save format independent of draw order.
func _hide_instance(i: int) -> void:
	var at := slot_i[i]
	if at < 0:
		return
	var mm := slot_mm[i]
	var last := mm.visible_instance_count - 1
	if at != last:
		var ids: Array = mm.get_meta("ids")
		var moved: int = ids[last]
		ids[at] = moved
		slot_i[moved] = at
		mm.set_instance_transform(at, mm.get_instance_transform(last))
		mm.set_instance_custom_data(at, mm.get_instance_custom_data(last))
	slot_i[i] = -1
	mm.visible_instance_count = last
	if last == 0:
		mm.get_meta("batch").hide()


func _build_multimeshes() -> void:
	var groups := {}
	for i in count:
		if not alive[i] or wreck.has(i):
			continue
		var ch := SLAB_CHUNK if slab[i] else CHUNK
		var k := "%d_%d_%d" % [type[i], int(floorf(pos[i].x / ch)), int(floorf(pos[i].z / ch))]
		if not groups.has(k):
			groups[k] = []
		groups[k].append(i)
	var meshes := {}
	var mat := Mats.surf("trash", {"tex_scale": 1.7, "grime": .85, "mark_color": PackedColorArray(Survey.COLORS)})
	var packed := Mats.surf("crust", {"tex_scale": 1.1, "grime": .95, "mark_color": PackedColorArray(Survey.COLORS)})
	var used := {}
	for i in count:
		used[type[i]] = true
	for t in used:
		world.shards.prepare(t)
		Contact.prepare(t)
		await world.pace(.46 + .30 * world.shards._meshes.size() / used.size())
	for k in groups:
		var ids: Array = groups[k]
		var t := type[ids[0]]
		if not meshes.has(t):
			meshes[t] = Mats.mesh(Data.model_path(t))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = meshes[t]
		mm.instance_count = ids.size()
		var c := Vector3.ZERO
		for i in ids:
			c += pos[i]
		c /= ids.size()
		var mi := MultiMeshInstance3D.new()
		mi.position = c   # visibility range is measured from here
		mi.multimesh = mm
		mi.material_override = mat
		var tier: int = Data.trash[t].tier
		var is_slab: bool = slab[ids[0]] == 1
		if is_slab:
			mi.material_override = packed
		mi.set_meta("range", -1.0 if is_slab else VIS[tier - 1])
		_batches.append(mi)
		mi.lod_bias = .14 if is_slab else .5
		if tier <= 2 or is_slab:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mm.set_meta("batch", mi)
		mm.set_meta("c", c)
		var drawn: Array = []
		drawn.resize(ids.size())
		mm.set_meta("ids", drawn)
		var n := 0
		for i in ids:
			slot_mm[i] = mm
			slot_i[i] = -1
			if hid[i]:
				continue
			slot_i[i] = n
			drawn[n] = i
			var x := _xform(i)
			x.origin -= c
			mm.set_instance_transform(n, x)
			mm.set_instance_custom_data(n, Color(tint[i], 0, fmod(i * .618, 1.0) * 3, 0))
			n += 1
		mm.visible_instance_count = n
		mi.visible = n > 0
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and n > 0:
			# Camera-dependent compaction must not change the LOD distance.
			mm.custom_aabb = mm.get_aabb()
	apply_quality(Game.settings.quality)
	if DisplayServer.get_name() != "headless":
		_build_visibility()
		RenderingServer.frame_pre_draw.connect(_cull_groups)


# Each group makes one conservative visibility decision for both passes.
# Shadow casters and moving objects stay under the renderer's own culling.
func _build_visibility() -> void:
	var cells := {}
	var bounds: Array[AABB] = []
	for i in count:
		if slot_i[i] < 0 or not slot_mm[i]:
			continue
		var batch: MultiMeshInstance3D = slot_mm[i].get_meta("batch")
		if batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var cell := Vector3i((pos[i] / RENDER_CELL).floor())
		var local := slot_mm[i].mesh.get_aabb()
		# Include the damaged pose. Intermediate squash factors stay inside.
		var box := (_xform(i) * local).merge(_xform(i, .68) * local)
		if not cells.has(cell):
			cells[cell] = _render_cells.size()
			_render_cells.append([])
			bounds.append(box)
		var j: int = cells[cell]
		bounds[j] = bounds[j].merge(box)
		_render_cells[j].append(i)
	for box in bounds:
		_centres.append(box.get_center())
		_cell_extent = maxf(_cell_extent, box.get_center().length())
		# Extra room for screen jitter and the hit animation.
		_radii.append(box.size.length() * .5 + .5)
	_culled.resize(_render_cells.size())
	var by := {}
	for j in _render_cells.size():
		var k := Vector2i((Vector2(_centres[j].x, _centres[j].z) / SECTOR).floor())
		if not by.has(k):
			by[k] = PackedInt32Array()
		by[k].append(j)
	for k: Vector2i in by:
		var box := AABB(_centres[by[k][0]], Vector3.ZERO)
		var most := 0.0
		for j in by[k]:
			box = box.expand(_centres[j])
			most = maxf(most, _radii[j])
		_sectors.append({"mid": box.get_center(), "r": box.size.length() * .5 + most, "cells": by[k], "away": false})


## The render cells that a view has to test. Whole sectors that no lens can see are hidden, or stay so.
func _near_cells(lenses: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for s in _sectors:
		var seen := false
		for lens in lenses:      # [position, planes]
			if s.mid.distance_to(lens[0]) - s.r < SIGHT:
				seen = seen or range(2, 6).all(func(k): return lens[1][k].distance_to(s.mid) <= s.r + VIEW_MARGIN)
		if seen:
			s.away = false
			out.append_array(s.cells)
		elif not s.away:
			s.away = true
			for j in s.cells:
				if not _culled[j]:
					_set_cell_hidden(j, true)
	return out


func _can_reuse_view(view: Transform3D, projection: Projection) -> bool:
	if not _view_valid or projection != _last_projection:
		return false
	# Bound the change in signed plane distance to every cell centre.
	# The matrix Frobenius norm bounds the rotation of any unit normal.
	# Always compare to the last full test so small motions accumulate.
	var travel := view.origin.distance_to(_last_view.origin)
	if travel > VIEW_MARGIN:
		return false
	var change := view.basis.x.distance_squared_to(_last_view.basis.x) + (
		view.basis.y.distance_squared_to(_last_view.basis.y) +
		view.basis.z.distance_squared_to(_last_view.basis.z))
	return travel + sqrt(change) * (_cell_extent + _last_view.origin.length()) <= VIEW_MARGIN


func _cull_groups() -> void:
	if not is_inside_tree() or not is_visible_in_tree() or alive_total == 0:
		return
	if world.players.size() > 1:
		_cull_split()
		return
	var cam := get_viewport().get_camera_3d()
	if not cam:
		return
	var view := cam.get_camera_transform()
	var projection := cam.get_camera_projection()
	if _can_reuse_view(view, projection):
		return
	_view_valid = true
	_last_view = view
	_last_projection = projection
	_update_visibility(cam.get_frustum(), view.origin)


## Split screen: a cell is drawn when either camera can see it.
func _cull_split() -> void:
	var views := []
	var same := _split_views.size() == world.players.size()
	for k in world.players.size():
		var cam := world.players[k].cam.cam
		views.append([cam.get_camera_transform(), cam.get_camera_projection()])
		if same:
			_last_view = _split_views[k][0]
			_last_projection = _split_views[k][1]
			_view_valid = true
			same = _can_reuse_view(views[k][0], views[k][1])
	if same:
		return
	_split_views = views
	var frusta := world.players.map(func(p): return p.cam.cam.get_frustum())
	var lenses := []
	for k in frusta.size():
		lenses.append([views[k][0].origin, frusta[k]])
	for j in _near_cells(lenses):
		var r := _radii[j] + VIEW_MARGIN
		var outside := true
		for planes in frusta:
			var seen := true
			for k in range(2, 6):
				if planes[k].distance_to(_centres[j]) > r:
					seen = false
					break
			if seen:
				outside = false
				break
		if outside != bool(_culled[j]):
			_set_cell_hidden(j, outside)


func _update_visibility(planes: Array[Plane], lens: Vector3) -> void:
	# Godot orders the side planes left, top, right, bottom after near/far.
	var left := planes[2]
	var top := planes[3]
	var right := planes[4]
	var bottom := planes[5]
	for j in _near_cells([[lens, planes]]):
		var c := _centres[j]
		# Keep the full jitter margin even at the limit of view reuse.
		var r := _radii[j] + VIEW_MARGIN
		var outside := left.distance_to(c) > r or right.distance_to(c) > r or (
			top.distance_to(c) > r or bottom.distance_to(c) > r)
		if outside != bool(_culled[j]):
			_set_cell_hidden(j, outside)


func _set_cell_hidden(j: int, outside: bool) -> void:
	_culled[j] = int(outside)
	for i in _render_cells[j]:
		if _detached[i] or not alive[i]:
			continue
		_outside[i] = int(outside)
		if outside:
			_hide_instance(i)
		else:
			_push(i)


func _scan_flash(i: int) -> float:
	return _survey.shine(type[i], _marked[i])


func apply_quality(q: int) -> void:
	for batch in _batches:
		var end: float = batch.get_meta("range")
		if end < 0:
			# The continuous pile surface still follows excavation beyond this distance.
			batch.visibility_range_end = [52.0, 68.0, 92.0, 0.0][q]
		elif end > 0:
			batch.visibility_range_end = CHUNK * .71 + end * [.42, .58, .78, 1.0][q]
		batch.visibility_range_end_margin = 3.0 if batch.visibility_range_end > 0 else 0.0


## Item i leaves the place where its batch was made, and the batch fades with the distance from there. So this one never fades.
func unfade(i: int) -> void:
	var batch: MultiMeshInstance3D = slot_mm[i].get_meta("batch")
	batch.set_meta("range", 0.0)
	batch.visibility_range_end = 0
	batch.visibility_range_end_margin = 0


func _push(i: int, shake := Vector3.ZERO) -> void:
	if not alive[i] or hid[i] or _outside[i] or _veiled.has(i):
		return
	if wreck.has(i):
		world.wreck_shake(wreck[i], shake * 1.6)
		return
	if slot_i[i] < 0:
		var mm := slot_mm[i]
		var ids: Array = mm.get_meta("ids")
		slot_i[i] = mm.visible_instance_count
		ids[slot_i[i]] = i
		mm.visible_instance_count += 1
		if slot_i[i] == 0:
			mm.get_meta("batch").show()
	var glow := _scan_flash(i) if _marked.has(i) else 0.0
	var s := lerpf(.68, 1.0, hp[i] / hp0[i])
	var x := _xform(i, s)
	x.origin += shake - (slot_mm[i].get_meta("c") as Vector3)
	if _detached[i]:
		var batch := slot_mm[i]
		var bounds := batch.custom_aabb
		if bounds.has_volume():
			var moved := x * batch.mesh.get_aabb()
			if not bounds.encloses(moved):
				batch.custom_aabb = bounds.merge(moved.grow(.5))
	slot_mm[i].set_instance_transform(slot_i[i], x)
	slot_mm[i].set_instance_custom_data(slot_i[i], Color(tint[i], _spots.code(i, glow), fmod(i * .618, 1.0) * 3, _survey.kind[type[i]]))


## Pieces that lie right on the lens are not drawn. Everything else about them stays the same.
func veil(lens: Vector3, end: Vector3, slack: float, seat := -1) -> void:
	var now := {}
	# Long, tilted wrecks extend well past their gameplay radius. Search once for the whole sightline.
	var reach := lens.distance_to(end) * .5 + slack + 3.0
	for i in near(lens.lerp(end, .5), reach):
		if wreck.has(i):
			continue
		var inv := pose(i).affine_inverse()
		var box := slot_mm[i].mesh.get_aabb().grow(slack / scl[i])
		var start := inv * lens
		if box.has_point(start) or box.intersects_segment(start, inv * end) != null:
			now[i] = true
	if seat >= 0:      # keep what lies on the other player's lens hidden too
		_veils[seat] = now
		now = now.duplicate()
		now.merge(_veils.get(1 - seat, {}))
	var old := _veiled
	_veiled = now
	for i in now:
		if not old.has(i):
			_hide_instance(i)
	for i in old:
		if alive[i] and not now.has(i):
			_push(i)


# ---- queries ----------------------------------------------------------------------------
func progress() -> float:
	var a := 0.0
	var b := 0.0
	for i in zone_mass0.size():
		a += zone_mass0[i]
		b += zone_mass[i]
	return 1.0 - b / maxf(a, 1)


func zone_progress(z: int) -> float:
	return 1.0 - zone_mass[z] / zone_mass0[z] if zone_mass0[z] > 0 else 1.0


## How far a straight camera path must go up to pass over the piles that still stand below it.
func lift_over(from: Vector3, to: Vector3, room := 2.5) -> Vector3:
	var up := 0.0
	for k in 41:
		var p := from.lerp(to, k / 40.0)
		up = maxf(up, floor_height(p.x, p.z) + room - p.y)
	return Vector3(0, up, 0)


func near(p: Vector3, r: float, buried := false) -> PackedInt32Array:
	var out := PackedInt32Array()
	near_into(out, p, r, buried)
	return out


## Caller owns the buffer. Only the returned prefix is valid, including after a shorter query.
func near_into(out: PackedInt32Array, p: Vector3, r: float, buried := false) -> int:
	var found := 0
	var c := int(ceilf((r + 1.0) / GRID))
	var gx := int(floorf(p.x / GRID))
	var gz := int(floorf(p.z / GRID))
	for a in range(gx - c, gx + c + 1):
		for b in range(gz - c, gz + c + 1):
			var l = _grid.get((a + 512) * 1024 + b + 512)
			if l != null:
				for i in l:
					if hid[i] and not buried:
						continue
					var d := pos[i] + Vector3(0, hgt[i] * .4, 0) - p
					var rr := r + rad[i]
					if d.length_squared() < rr * rr and not held.has(i):
						if found == out.size():
							out.append(i)
						else:
							out[found] = i
						found += 1
	return found


func center(i: int) -> Vector3:
	return pos[i] + Vector3(0, hgt[i] * .4, 0)


func _ray_hit(i: int, from: Vector3, dir: Vector3) -> Vector3:
	var x := pose(i)
	var inv := x.affine_inverse()
	var hit := Contact.ray(type[i], inv * from, inv.basis * dir)
	return x * hit if hit.is_finite() else Vector3.INF


## The item an aim ray means: the first one hit, else the closest one inside a forgiving cone.
func pick(from: Vector3, dir: Vector3, body: Vector3, reach: float) -> int:
	var best := weak.aimed(from, dir, body, reach)
	if best >= 0:
		return best
	var bs := INF
	var found := near_into(_aim_ids, body, reach)
	var near_litter := false
	for slot in found:
		var i := _aim_ids[slot]
		var c := center(i)
		var r := maxf(rad[i], hgt[i] * .45)
		var to := c - from
		var along := to.dot(dir)
		if along < 0:
			continue
		var off := (to - dir * along).length()
		if off < r * 2.0 and Data.trash[type[i]].tier <= 2:
			near_litter = true
		var miss := maxf(0, off - r * .8)
		var gap := maxf(0, (c - body).length() - r)
		# How centred the aim is matters most, so a big wreck cannot steal hits from the small thing in front of it.
		var s := miss * 2.2 + minf(off / r, 1.0) * .55 + gap * .2 + (0.0 if miss == 0 else .3) + (.45 if slab[i] else 0.0)
		if miss < 1.1 and s < bs:
			bs = s
			best = i
	if near_litter and found > 1:
		# A pole's broad aim cone must not steal the punch, but its surface can block it.
		var nearest := INF
		var direct := -1
		var hit_litter := false
		for slot in found:
			var i := _aim_ids[slot]
			var hit := _ray_hit(i, from, dir)
			if not hit.is_finite():
				continue
			if Data.trash[type[i]].tier <= 2:
				hit_litter = true
			var distance := from.distance_squared_to(hit)
			if distance < nearest:
				direct = i
				nearest = distance
		if hit_litter:
			return direct
	if best < 0:   # nothing under the aim: take what lies right ahead, such as litter at the feet
		var ahead := Vector2(dir.x, dir.z).normalized()
		for slot in found:
			var i := _aim_ids[slot]
			var c := center(i) - body
			var flat := Vector2(c.x, c.z)
			var s := c.length() - rad[i]
			if s < bs and flat.normalized().dot(ahead) > .35:
				bs = s
				best = i
	return best


## Y is the highest walkable top. XZ is the horizontal shove out of taller obstacles.
## WayFinder copies these rules: change both together.
func collide(p: Vector3, body_r: float, step: float) -> Vector3:
	var y := floor_height(p.x, p.z)
	y = maxf(y, world.dropoff.plate_top(p))
	var push := Vector3.ZERO
	for o in CARDINAL:   # the broken face of a pile is a wall
		var d: Vector2 = o * (body_r + .35)
		var up := floor_height(p.x + d.x, p.z + d.y) - p.y
		if up > step + .95:
			push -= Vector3(o.x, 0, o.y) * minf(.5, (up - step - .95) * .6 + .1)
	for slot in near_into(_collision_ids, p, 1.2):
		var i := _collision_ids[slot]
		var t: int = Data.trash[type[i]].tier
		if t < 2 or wreck.has(i) or slab[i] and not moving[i]:
			continue
		var dx := p.x - pos[i].x
		var dz := p.z - pos[i].z
		var d := sqrt(dx * dx + dz * dz)
		var top := pos[i].y + hgt[i] * .8
		var r := rad[i] * .8
		if top <= p.y + step:
			if d < r and not moving[i]:
				y = maxf(y, top)
		elif d < r + body_r and pos[i].y < p.y + 1.7 and t >= 3:
			push += Vector3(dx, 0, dz) / maxf(d, .01) * (r + body_r - d)
	return Vector3(push.x, y, push.z)


# ---- damage -------------------------------------------------------------------------------
func item_mult(i: int) -> float:
	var t: int = Data.trash[type[i]].tier
	return Game.stat.big_mult if t >= 4 else (Game.stat.small_mult if t <= 2 else 1.0)


## How item i is drawn right now: damage squashes it, but not the wreckage of the streets.
func pose(i: int) -> Transform3D:
	return _xform(i, 1.0 if wreck.has(i) else lerpf(.68, 1.0, maxf(0, hp[i]) / hp0[i]))


## The visible point of item i on the side of p.
func surface(i: int, p: Vector3) -> Vector3:
	var x := pose(i)
	return x * Contact.surface(type[i], x.affine_inverse() * p)


## Where a fist aimed along a ray lands on item i. When the ray misses it: the near side, close to the ray.
func struck(i: int, from: Vector3, dir: Vector3, body: Vector3, reach: float) -> Vector3:
	var hit := _ray_hit(i, from, dir)
	if hit.is_finite() and hit.distance_to(body) < reach * 1.5:      # pick() measures to the middle of a wreck, so it reaches further on big ones
		return hit
	var at := surface(i, body)
	return surface(i, from + dir * clampf((at - from).dot(dir), 0, reach))


## Returns true when the item broke. A volatile one only starts to hiss, see Blasts.
## from = where the force came from, by = the player who gets the credit (null: nobody),
## shove = speed it gives a loose item, m/s, at = the point that was struck (left out: the side towards from).
func damage(i: int, amount: float, from: Vector3, by: Player = null, shove := 0.0, at := Vector3.INF) -> bool:
	if alive[i] == 0:
		return false
	if not at.is_finite():
		at = surface(i, from)
	var was := hp[i] / hp0[i]
	var on_model := pose(i).affine_inverse() * at
	hp[i] -= amount
	at = pose(i) * on_model      # the blow squashes the item, and the point goes with it
	if hp[i] <= 0.0 and Data.trash[type[i]].has("volatile") and (by or _hush <= 0):      # it blows up a moment later
		blasts.light(i, from, by)
	elif hp[i] <= 0.0:
		_break(i, from, by, false, at)
		return true
	_spots.add(i, at, pose(i))
	var tier: int = Data.trash[type[i]].tier
	if by and tier >= BreakStreak.BIG:
		by.streak.hold()
	if tier >= 3:   # big things lose parts on the way
		var now := hp[i] / hp0[i]
		for step in [.75, .5, .25]:
			if was > step and now <= step:
				_shed(i, from, .22, by != null, at)
				world.fx.shatter(center(i), rad[i] * .4, Data.trash[type[i]].sound, 1, from)
				if not slab[i] and not moving[i] and not wreck.has(i):
					rot[i] = (Quaternion.from_euler(Vector3(randf_range(-.05, .05), 0, randf_range(-.05, .05))) * rot[i]).normalized()
				break
	_shaking[i] = HitSpots.LIFE
	if shove > 0:
		var away := center(i) - from
		away.y = maxf(away.y, 0.0) + .45 * away.length()
		bodies.wake(i, away.normalized() * shove * [1.0, 1.0, .8, .45, .2, .1][tier - 1] * (.5 if slab[i] else 1.0))
	return false


## Shards fly off. They go to the player's hopper when the player is close and has room.
func _shed(i: int, from: Vector3, part: float, credit: bool, at: Vector3) -> void:
	var c := center(i)
	if world.player == null:
		return
	var p := world.nearest(c)
	if p.position.distance_squared_to(c) > 70 * 70:
		return
	var away := c - from
	away.y = 0
	var near := credit and p.carried < p.capacity() and p.position.distance_to(c) < maxf(Game.stat.magnet, p.reach()) + rad[i] + .6
	world.shards.burst(type[i], pose(i), away.limit_length(1.0) * 2.4, Vector2(tint[i], fmod(i * .618, 1.0) * 3), p if near else null, part, at)


func _break(i: int, from: Vector3, by: Player = null, silent := false, at := Vector3.ZERO) -> void:
	var d: Dictionary = Data.trash[type[i]]
	var tier: int = d.tier
	if not silent:
		_shed(i, from, 1.0, by != null, at)
	_remove(i)
	Game.broken_total += 1
	_count(i)
	if not silent:
		world.fx.shatter(center(i), rad[i], d.sound, tier, from)
		if tier >= 5:
			world.duck_music(center(i), Sfx.DUCK_LEAST if tier == 5 else Sfx.DUCK_MOST)
		world.fx.wrecks.burst(center(i), box_half(i), d, from)
	world.scrap.burst(center(i), rad[i], d.mix, Data.TIER_UNITS[tier - 1], Data.TIER_CHUNKS[tier - 1], from)
	item_broken.emit(i, tier, by)
	if by and randf() < Game.stat.lucky:
		var w := Game.power_cell(tier)
		Game.add_watts(w)
		Game.toast.emit("Power cell found  +%s W" % Game.fmt(w), "watts")
	if not silent:      # whoever broke it, so bots do not use up what the player could find
		var chips := Game.break_circuits(Data.TIER_UNITS[tier - 1] * d.mix.get("circuits", 0.0))
		if chips > 0:
			world.fx.chips(center(i), chips)
	if Game.stat.quake > 0 and tier >= 4 and not silent:
		for j in near(center(i), rad[i] + 1.5):
			damage.call_deferred(j, hp0[i] * Game.stat.quake, center(i), by)


func _count(i: int) -> void:
	var id: String = Data.trash[type[i]].id
	Game.kinds[id] = Game.kinds.get(id, 0) + 1


func _remove(i: int) -> void:
	var d: Dictionary = Data.trash[type[i]]
	var m: float = 0.0 if wreck.has(i) else Data.TIER_UNITS[d.tier - 1]
	alive[i] = 0
	alive_total -= 1
	hp[i] = 0
	_shaking.erase(i)
	_spots.drop(i)
	_marked.erase(i)
	if bodies:
		bodies.free_body(i)
	moving[i] = 0
	var k := _key(pos[i].x, pos[i].z)
	_grid[k].erase(i)
	if wreck.has(i):
		world.wreck_break(wreck[i])
	if slot_mm[i]:
		_hide_instance(i)
	var z := zone[i]
	zone_mass[z] = maxf(0, zone_mass[z] - m)
	zone_left[z] -= 1
	world.add_mass(home[i].x, home[i].y, sqrt(m), false)
	if ready_:
		if slab[i]:
			_lift(i)
		bodies.wake_above(i)


## Light up what lies around p. Not the wreckage of the streets: CityWorld draws it, so it cannot glow.
func mark(p: Vector3, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in near(p, r):
		if not wreck.has(i):
			_marked[i] = Survey.SHOW
			out.append(i)
	return out


## The survey pulse of a player. Returns what to tell them, see Survey.
func survey(p: Vector3, r: float) -> Dictionary:
	return _survey.pulse(world, p, r)


## Clear whatever is left of a district, gently.
func sweep_zone(z: int) -> void:
	var fresh: Array[int] = []
	for i in count:
		if alive[i] and zone[i] == z and not wreck.has(i):
			fresh.append(i)
	# From the middle outwards, together with the bloom. The last one goes first.
	if _sweep.is_empty():
		_sweep_wait = CityWorld.BLOOM_WAIT
	var mid: Vector2 = world.def.zones[z].pos
	var far := {}
	for i in fresh:
		far[i] = home[i].distance_to(mid) + randf() * 6.0
	fresh.sort_custom(func(a, b): return far[a] > far[b])
	_sweep = fresh + _sweep      # a sweep that already runs ends first


## Does trash of a restored district still go?
func sweeping() -> bool:
	return not _sweep.is_empty()


func _process(dt: float) -> void:
	if not ready_:
		return
	_measure(dt)
	_survey.tick()
	for j in _motion_count:
		var i := _motion_ids[j]
		_moving[i] = 0
		if not _shaking.has(i) and not _marked.has(i):
			_push(i)
	_motion_count = 0
	var expired := 0
	for i in _shaking:
		_shaking[i] -= dt
		var k: float = maxf(0, _shaking[i] / HitSpots.LIFE)
		if k <= 0:
			_expired[expired] = i
			expired += 1
			_spots.drop(i)
		else:
			_spots.follow(i, pose(i), k)
		var a: float = .035 * k * minf(1.0, .5 / maxf(rad[i], .1) + .4)
		_push(i, Vector3(randf_range(-a, a), 0, randf_range(-a, a)))
	if not _shaking.is_empty():
		_spots.upload()
	for slot in expired:
		_shaking.erase(_expired[slot])
	expired = 0
	for i in _marked:
		_marked[i] -= dt
		if _marked[i] <= 0:
			_expired[expired] = i
			expired += 1
			_push(i)
		elif not _shaking.has(i):
			_push(i)
	for slot in expired:
		_marked.erase(_expired[slot])
	_sweep_wait -= dt
	_hush = HUSH if not _sweep.is_empty() else maxf(0, _hush - dt)
	if _sweep_wait <= 0 and not _sweep.is_empty():
		for n in mini(ceili(dt * 60 * maxf(1, _sweep.size() / 160.0)), _sweep.size()):
			var i: int = _sweep.pop_back()
			if alive[i]:
				if hid[i]:
					_remove(i)
					continue
				world.fx.dissolve(center(i), rad[i])
				_break(i, center(i), null, true)
	_check_zones()


var hold_zones := false          ## for tests

func _check_zones() -> void:
	if hold_zones:
		return
	var st := Game.city_state(world.key)
	for z in zone_mass0.size():
		if z < st.restored.size() and not st.restored[z] and zone_progress(z) >= Data.ZONE_RESTORE:
			sweep_zone(z)
			Game.restore_zone(world.key, z)


## A fingerprint of the first `n` items in their order: what they are, where they lie and how they are turned.
func digest(n := count) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(type.slice(0, n).to_byte_array())
	h.update(home.slice(0, n).to_byte_array())
	h.update(scl.slice(0, n).to_byte_array())
	h.update(zone.slice(0, n))
	return "%d %s" % [n, h.finish().hex_encode()]


# ---- persistence ------------------------------------------------------------------------------
func dead_bits(first := 0, n := core_count) -> String:
	var b := PackedByteArray()
	b.resize((n + 7) / 8)
	for i in n:
		if alive[first + i] == 0:
			b[i >> 3] |= 1 << (i & 7)
	return Marshalls.raw_to_base64(b)


## The same for the districts that were filled by themselves: {district: {"count", "dead"}}
func dead_blocks() -> Dictionary:
	var out := {}
	for z in blocks:
		out[str(z)] = {"count": blocks[z][1], "dead": dead_bits(blocks[z][0], blocks[z][1])}
	return out


## Takes away what was broken among the n items from `first` on.
func _clear_dead(st: Dictionary, first: int, n: int, dead: String, had: int) -> void:
	if had == n and st.get("layout", 1) == LAYOUT:
		var b := Marshalls.base64_to_raw(dead)
		for i in n:
			if i >> 3 < b.size() and b[i >> 3] & (1 << (i & 7)):
				_remove(first + i)
	else:   # saved by a version with other trash: finished districts stay clean, the rest starts over
		for i in range(first, first + n):
			if zone[i] < st.restored.size() and st.restored[zone[i]]:
				_remove(i)



func _load_dead() -> void:
	var st := Game.city_state(world.key)
	var counted: bool = st.get("counted", false)      # not in saves from before the journal: count what is gone, once
	st.counted = true
	if not st.dead is String:
		return
	_clear_dead(st, 0, core_count, st.dead, st.get("count", -1))
	var saved: Dictionary = st.get("blocks", {})      # none in saves from before the city grew: the new districts are still buried
	for z in blocks:
		var b: Dictionary = saved.get(str(z), {})
		_clear_dead(st, blocks[z][0], blocks[z][1], b.get("dead", ""), b.get("count", -1))
	if not counted:
		for i in count:
			if alive[i] == 0 and not wreck.has(i):      # wreckage may just as well have sunk
				_count(i)
	# What stood on cleared trash has come down since.
	var order := []
	for i in count:
		if alive[i]:
			order.append(i)
	order.sort_custom(func(a, b2): return pos[a].y < pos[b2].y)
	for i in order:
		if slab[i]:
			var y := world.height_at(pos[i].x, pos[i].z)
			for j in near(pos[i], 2.6, true):
				if j != i and slab[j] and pos[j].y < pos[i].y and Vector2(pos[j].x - pos[i].x, pos[j].z - pos[i].z).length() < rad[i] + rad[j] * .4:
					y = maxf(y, pos[j].y + hgt[j] * .95)
			pos[i].y = minf(pos[i].y, y)
	_top_all()
	_shown = _top.duplicate()
	for i in order:
		if not slab[i] and not wreck.has(i):
			pos[i].y = minf(pos[i].y, _support(i, pos[i].x, pos[i].z, rad[i], pos[i].y - .01))


func store() -> void:
	var st := Game.city_state(world.key)
	st.dead = dead_bits()
	st.count = core_count
	st.blocks = dead_blocks()
	st.layout = LAYOUT
