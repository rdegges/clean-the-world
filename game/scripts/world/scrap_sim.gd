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
var spin := PackedFloat32Array()
var slot := PackedInt32Array()
var claimed := PackedByteArray()
var rest := PackedFloat32Array()      ## seconds since it came to rest
var _free: Array[int] = []
var _mm: Array[MultiMesh] = []
var _slots: Array = []
var live := 0


func _ready() -> void:
	p.resize(MAX); v.resize(MAX); target.resize(MAX)
	mat.resize(MAX); units.resize(MAX); state.resize(MAX); spin.resize(MAX); slot.resize(MAX); claimed.resize(MAX); rest.resize(MAX)
	for i in MAX:
		_free.append(MAX - 1 - i)
	for m in 5:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Mats.mesh("res://assets/models/robots/scrap_%s.glb" % Data.MATERIALS[m])
		mm.instance_count = PER
		for i in PER:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -40, 0)))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
		mi.custom_aabb = AABB(Vector3(-130, -20, -130), Vector3(260, 80, 260))
		add_child(mi)
		_mm.append(mm)
		var s: Array[int] = []
		for i in PER:
			s.append(PER - 1 - i)
		_slots.append(s)


## Throw out `n` pieces that share `total` units, split over the item's materials.
func burst(at: Vector3, r: float, mix: Dictionary, total: float, n: int, from: Vector3) -> void:
	var keys := mix.keys()
	for k in n:
		var roll := randf()
		var m: String = keys[0]
		for q in keys:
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
	return _free.size() < 20 or _slots.any(func(s): return s.size() < 10)


## Returns the number of the new piece, or -1 when there are too many and the scrap went straight into a bundle.
func spawn(at: Vector3, vel: Vector3, m: int, u: float) -> int:
	if _free.is_empty() or _slots[m].is_empty():
		world.bundles.add(at, m, u)
		return -1
	var i: int = _free.pop_back()
	rest[i] = 0
	live += 1
	p[i] = at
	v[i] = vel
	mat[i] = m
	units[i] = u
	state[i] = 1
	claimed[i] = 0
	spin[i] = randf() * TAU
	slot[i] = _slots[m].pop_back()
	return i


func remove(i: int) -> void:
	_mm[mat[i]].set_instance_transform(slot[i], Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -40, 0)))
	_slots[mat[i]].append(slot[i])
	state[i] = 0
	target[i] = null
	_free.append(i)
	live -= 1


func pull_to(i: int, who: Object) -> void:
	state[i] = 3
	target[i] = who
	claimed[i] = 1


## A piece with no value that flies from a to b in an arc.
func toss(a: Vector3, b: Vector3, m: int, chew: bool, big := 1.0) -> void:
	if _free.size() < 40 or _slots[m].size() < 10:
		return
	var i := spawn(a, Vector3.ZERO, m, randf_range(.6, 2.2) * big)
	state[i] = 4
	claimed[i] = 1
	target[i] = {"a": a, "b": b, "t": 0.0, "dur": .42 + a.distance_to(b) * .07, "chew": chew}


func _fly(i: int, dt: float) -> void:
	var q: Dictionary = target[i]
	q.t += dt / q.dur
	var k: float = q.t
	if k >= 1.0:
		var m := mat[i]
		remove(i)
		if q.chew:
			world.reclaimer.chew(m)
		return
	p[i] = q.a.lerp(q.b, k) + Vector3(0, sin(k * PI) * (.35 + q.a.distance_to(q.b) * .22), 0)
	spin[i] += dt * 10
	_draw_piece(i)


func _draw_piece(i: int, glow := 0.0) -> void:
	var s := clampf(.75 + pow(units[i], .33) * .28, .7, 1.9)
	_mm[mat[i]].set_instance_transform(slot[i], Transform3D(Basis.from_euler(Vector3(spin[i] * 1.3, spin[i], spin[i] * .7)).scaled(Vector3.ONE * s), p[i]))
	_mm[mat[i]].set_instance_custom_data(slot[i], Color(.12, glow, 0, 0))


func _physics_process(dt: float) -> void:
	var tf := world.trash
	if tf == null:
		return
	for i in MAX:
		var s := state[i]
		if s == 2:
			rest[i] += dt
		if s == 0 or s == 2:
			continue
		if s == 4:
			_fly(i, dt)
			continue
		if s == 3:
			var who = target[i]
			if who == null or not is_instance_valid(who):
				state[i] = 1
				claimed[i] = 0
				continue
			var goal: Vector3 = who.collect_point()
			var dist := p[i].distance_to(goal)
			var d := goal + Vector3(0, minf(dist * .45, 1.3) if dist > .8 else 0.0, 0) - p[i]   # come in from above
			v[i] = v[i].lerp(d / maxf(dist, .01) * (7.0 + 5.0 / maxf(dist, .3)), 1.0 - exp(-9.0 * dt))
			p[i] += v[i] * dt
			spin[i] += dt * 9
			if dist < .45:
				if who.collect(mat[i], units[i]):
					remove(i)
				else:
					state[i] = 1
					claimed[i] = 0
				continue
			_draw_piece(i, .25)
			continue
		v[i].y -= 14.0 * dt
		var np := p[i] + v[i] * dt
		var g := tf.floor_height(np.x, np.z) + .07
		spin[i] += dt * v[i].length() * 1.6
		if np.y < g:
			np.y = g
			if absf(v[i].y) < 1.0:
				state[i] = 2
				rest[i] = 0
			v[i] = Vector3(v[i].x * .5, -v[i].y * .32, v[i].z * .5)
		if world.is_water(np.x, np.z):
			np.x = p[i].x
			np.z = p[i].z
			v[i].x *= -.4
			v[i].z *= -.4
		p[i] = np
		_draw_piece(i)


## Units on their way to who.
func coming(who: Object) -> float:
	var n := 0.0
	for i in MAX:
		if state[i] == 3 and is_same(target[i], who):
			n += units[i]
	return n


## Resting or moving pieces near a point, nearest-ish first is not guaranteed.
func near(at: Vector3, r: float, limit := 64) -> Array[int]:
	var out: Array[int] = []
	var rr := r * r
	for i in MAX:
		if (state[i] == 1 or state[i] == 2) and claimed[i] == 0 and p[i].distance_squared_to(at) < rr:
			out.append(i)
			if out.size() >= limit:
				break
	return out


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
			var g := world.trash.floor_height(p[i].x, p[i].z) + .07
			if p[i].y > g + .05:
				state[i] = 1
