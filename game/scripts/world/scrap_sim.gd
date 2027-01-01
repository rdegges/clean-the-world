class_name ScrapSim
extends Node3D
## Loose scrap: light custom physics for up to MAX pieces, drawn with one MultiMesh per material.

const MAX := 900
const PER := 420

var world: CityWorld
var p: Array[Vector3] = []
var v: Array[Vector3] = []
var mat := PackedByteArray()
var units := PackedFloat32Array()
var state := PackedByteArray()       ## 0 free, 1 moving, 2 resting, 3 flying to a collector, 4 only for show: thrown along an arc
var target: Array = []               ## collector callback owner for state 3
var _cannon := PackedByteArray()     ## state 3 came from the cannon, not automatic pickup
var spin := PackedFloat32Array()
var slot := PackedInt32Array()
var claimed := PackedByteArray()
var rest := PackedFloat32Array()      ## seconds since it came to rest
# Physics can advance several ticks before presentation. Queue stable IDs
# so swap-removal cannot redirect a pending transform to a different item.
var _motion_ids := PackedInt32Array()
var _moving := PackedByteArray()
var _motion_count := 0
var _free := PackedInt32Array()
var _arc_from := PackedVector3Array()
var _arc_to := PackedVector3Array()
var _arc_time := PackedFloat64Array()
var _arc_duration := PackedFloat64Array()
var _chew := PackedByteArray()
var _mm: Array[MultiMesh] = []
var _drawn := PackedInt32Array() # fixed PER slots per material
var _used := PackedInt32Array()
var live := 0
var _walls := PhysicsRayQueryParameters3D.new()
var _drops: Dictionary[int, Recovery] = {}   # loose piece ID to shutdown load


## One player's latest loss. The pieces can scatter into different bundles.
class Recovery:
	var pieces: Array[int] = []
	var bundles: Array[ScrapBundles.Bundle] = []

	func location(scrap: ScrapSim) -> Vector3:
		for b in bundles:
			if is_instance_valid(b) and b.total > .01:
				return b.position
		return scrap.p[pieces[0]] if pieces else Vector3.INF


func _ready() -> void:
	_walls.collision_mask = 1
	p.resize(MAX); v.resize(MAX); target.resize(MAX)
	mat.resize(MAX); units.resize(MAX); state.resize(MAX); spin.resize(MAX); slot.resize(MAX); claimed.resize(MAX); rest.resize(MAX)
	for buffer in [_cannon, _motion_ids, _moving, _free, _arc_from, _arc_to, _arc_time, _arc_duration, _chew]:
		buffer.resize(MAX)
	_used.resize(5)
	_drawn.resize(5 * PER)
	for i in MAX:
		_free[i] = MAX - 1 - i
	for m in 5:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Mats.mesh("res://assets/models/robots/scrap_%s.glb" % Data.MATERIALS[m])
		mm.instance_count = PER
		mm.visible_instance_count = 0
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
		mi.custom_aabb = AABB(Vector3(-130, -20, -130), Vector3(260, 80, 260))
		add_child(mi)
		_mm.append(mm)


## Throw out `n` pieces that share `total` units, split over the item's materials.
func burst(at: Vector3, r: float, mix: Dictionary, total: float, n: int, from: Vector3) -> void:
	var first := ""
	for key in mix:
		first = key
		break
	for k in n:
		var roll := randf()
		var m := first
		for q in mix:
			roll -= mix[q]
			if roll <= 0:
				m = q
				break
		var away := (at - from)
		away.y = 0
		away = away.normalized() * randf_range(.2, 1.6)
		var off := Vector3(randf_range(-1, 1), randf_range(.1, .8), randf_range(-1, 1)) * r * .6
		spawn(at + off, away + Vector3(randf_range(-1.6, 1.6), randf_range(2.0, 4.6), randf_range(-1.6, 1.6)), Data.MATERIALS.find(m), total / n)


func is_full() -> bool:
	for n in _used:
		if n > PER - 10:
			return true
	return MAX - live < 20


## Returns the number of the new piece, or -1 when there are too many and the scrap went straight into a bundle.
func spawn(at: Vector3, vel: Vector3, m: int, u: float, drop: Recovery = null) -> int:
	if live == MAX or _used[m] >= PER:
		var b := world.bundles.add(at, m, u)
		if drop:
			drop.bundles.append(b)
		return -1
	var i := _free[MAX - live - 1]
	if drop:
		_drops[i] = drop
		drop.pieces.append(i)
	rest[i] = 0
	live += 1
	p[i] = at
	v[i] = vel
	mat[i] = m
	units[i] = u
	state[i] = 1
	claimed[i] = 0
	spin[i] = randf() * TAU
	slot[i] = _used[m]
	_drawn[m * PER + slot[i]] = i
	_used[m] += 1
	_mm[m].visible_instance_count = _used[m]
	_draw_piece(i)
	return i


func remove(i: int) -> void:
	if _drops.has(i):
		var drop := _drops[i]
		drop.pieces.erase(i)
		_drops.erase(i)
		if target[i] is ScrapBundles.Bundle and target[i] not in drop.bundles:
			drop.bundles.append(target[i])
	# Keep resting pieces in the visible prefix without redrawing them.
	var m := mat[i]
	var mm := _mm[m]
	_used[m] -= 1
	var moved := _drawn[m * PER + _used[m]]
	if moved != i:
		_drawn[m * PER + slot[i]] = moved
		mm.set_instance_transform(slot[i], mm.get_instance_transform(slot[moved]))
		mm.set_instance_custom_data(slot[i], mm.get_instance_custom_data(slot[moved]))
		slot[moved] = slot[i]
	mm.visible_instance_count = _used[m]
	state[i] = 0
	target[i] = null
	_free[MAX - live] = i
	live -= 1


## Is this piece part of what a player lost in a shutdown?
func is_lost(i: int) -> bool:
	return _drops.has(i)


func pull_to(i: int, who: Object, cannon := false) -> void:
	_cannon[i] = int(cannon)
	state[i] = 3
	target[i] = who
	claimed[i] = 1


## A piece with no value that flies from a to b in an arc.
func toss(a: Vector3, b: Vector3, m: int, chew: bool, big := 1.0, duration := 0.0) -> void:
	if MAX - live < 40 or _used[m] > PER - 10:
		return
	var i := spawn(a, Vector3.ZERO, m, randf_range(.6, 2.2) * big)
	state[i] = 4
	claimed[i] = 1
	_arc_from[i] = a
	_arc_to[i] = b
	_arc_time[i] = 0.0
	_arc_duration[i] = duration if duration > 0 else .42 + a.distance_to(b) * .07
	_chew[i] = 1 if chew else 0


func _fly(i: int, dt: float) -> void:
	_arc_time[i] += dt / _arc_duration[i]
	var k := _arc_time[i]
	if k >= 1.0:
		var m := mat[i]
		remove(i)
		if _chew[i]:
			world.dropoff.swallow(m)
		return
	p[i] = _arc_from[i].lerp(_arc_to[i], k) + Vector3(0, sin(k * PI) * (.35 + _arc_from[i].distance_to(_arc_to[i]) * .22), 0)
	spin[i] += dt * 10
	_queue_motion(i)


func _queue_motion(i: int) -> void:
	if not _moving[i]:
		_motion_ids[_motion_count] = i
		_motion_count += 1
		_moving[i] = 1


func _process(_dt: float) -> void:
	for j in _motion_count:
		var i := _motion_ids[j]
		_moving[i] = 0
		if state[i]:
			_draw_piece(i, .25 if state[i] == 3 else 0.)
	_motion_count = 0


func _draw_piece(i: int, glow := 0.0) -> void:
	var s := clampf(.75 + pow(units[i], .33) * .28, .7, 1.9)
	_mm[mat[i]].set_instance_transform(slot[i], Transform3D(Basis.from_euler(Vector3(spin[i] * 1.3, spin[i], spin[i] * .7)).scaled(Vector3.ONE * s), p[i]))
	_mm[mat[i]].set_instance_custom_data(slot[i], Color(.12, glow, 0, 0))


func _physics_process(dt: float) -> void:
	var tf := world.trash
	if tf == null or live == 0:
		return
	for i in MAX:
		var s := state[i]
		if s == 2:
			rest[i] += dt
			# Stagger support checks, including after a collapse while asleep.
			if (i + Engine.get_physics_frames()) % 12 == 0 and p[i].y > tf.support(p[i]) + .12:
				state[i] = 1
				v[i] = Vector3.ZERO
				s = 1
		if s == 0 or s == 2:
			continue
		if s == 4:
			_fly(i, dt)
			continue
		if s == 3:
			var who = target[i]
			# The winch shuts off the magnet even for scrap already in flight.
			if who == null or not is_instance_valid(who) or (who is Player and who.dead):
				state[i] = 1
				claimed[i] = 0
				continue
			var goal: Vector3 = who.collect_point()
			var dist := p[i].distance_to(goal)
			var d := goal + Vector3(0, minf(dist * .45, 1.3) if dist > .8 else 0.0, 0) - p[i]   # come in from above
			v[i] = v[i].lerp(d / maxf(dist, .01) * (7.0 + 5.0 / maxf(dist, .3)), 1.0 - exp(-9.0 * dt))
			_walls.from = p[i]
			_walls.to = goal if dist < .45 else p[i] + v[i] * dt
			var obstacle := get_world_3d().direct_space_state.intersect_ray(_walls)
			if obstacle and obstacle.collider != who:
				state[i] = 1
				claimed[i] = 0
				v[i] = Vector3.ZERO
				continue
			p[i] += v[i] * dt
			spin[i] += dt * 9
			if dist < .45:
				if who.collect(mat[i], units[i]):
					remove(i)
				else:
					state[i] = 1
					claimed[i] = 0
				continue
			_queue_motion(i)
			continue
		v[i].y -= 14.0 * dt
		var np := p[i] + v[i] * dt
		if v[i].length_squared() > 4:
			_walls.from = p[i]
			_walls.to = np
			var hit := get_world_3d().direct_space_state.intersect_ray(_walls)
			if hit:
				np = hit.position + hit.normal * .025
				v[i] = v[i].bounce(hit.normal) * .35
		var g := tf.support(np) + .07
		spin[i] += dt * v[i].length() * 1.6
		if np.y < g:
			np.y = g
			if absf(v[i].y) < 1.0:
				var grade := Vector3(g - .07 - tf.support(np + Vector3.RIGHT * .25), 0, g - .07 - tf.support(np + Vector3.BACK * .25)) * 4
				if grade.length() > .55 and rest[i] < 2:
					v[i] += grade.limit_length(1.5)
					rest[i] += dt
				else:
					state[i] = 2
					rest[i] = 0
			v[i] = Vector3(v[i].x * .5, -v[i].y * .32, v[i].z * .5)
		if tf.wet(np):
			np.x = p[i].x
			np.z = p[i].z
			v[i].x *= -.4
			v[i].z *= -.4
		p[i] = np
		_queue_motion(i)


## Units on their way to who.
func coming(who: Object, cannon_only := false) -> float:
	var n := 0.0
	for i in MAX:
		if state[i] == 3 and (not cannon_only or _cannon[i]) and is_same(target[i], who):
			n += units[i]
	return n


## Resting or moving pieces near a point, nearest-ish first is not guaranteed.
func near_into(ids: PackedInt32Array, at: Vector3, r: float, limit: int) -> int:
	assert(limit > 0 and limit <= ids.size())
	var found := 0
	var rr := r * r
	for i in MAX:
		if (state[i] == 1 or state[i] == 2) and claimed[i] == 0 and p[i].distance_squared_to(at) < rr:
			ids[found] = i
			found += 1
			if found >= limit:
				break
	return found


## Closest unclaimed resting piece, for bots.
func closest(at: Vector3, max_d: float) -> int:
	var best := -1
	var bd := max_d * max_d
	for i in MAX:
		if state[i] == 2 and claimed[i] == 0:
			var d := p[i].distance_squared_to(at)
			if d < bd:
				bd = d
				best = i
	return best


func settle_all() -> void:
	for i in MAX:
		if state[i] == 2:
			var g := world.trash.support(p[i]) + .07
			if p[i].y > g + .05:
				state[i] = 1
