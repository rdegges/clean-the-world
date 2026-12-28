class_name TrashField
extends Node3D
## All trash in a city, stored as plain arrays and drawn with MultiMeshes.
## Items rest on the ground, on heaps, or on each other. Remove one and whatever leaned on it falls.

signal item_broken(tier: int)

const GRID := 3.0
const CHUNK := 52.0
const LAYOUT := 2                    ## raise it when trash is placed differently, so old saves do not clear the wrong items
const COLLAPSE := .42                ## share of a heap's mass below which the rest gives way
const JUNK := 9                      ## crust models
const VIS := [48.0, 85.0, 150.0, 0.0, 0.0, 0.0]

var world: CityWorld
var ready_ := false
var count := 0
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
var heap := PackedInt32Array()       ## index of the heap below, or -1
var alive := PackedByteArray()
var slot_mm: Array[MultiMesh] = []
var slot_i := PackedInt32Array()
var tint := PackedFloat32Array()

var zone_mass0 := PackedFloat32Array()
var zone_mass := PackedFloat32Array()
var zone_left := PackedInt32Array()
var alive_total := 0
var _grid := {}
var _heaps: Array[Dictionary] = []   ## {x, z, r, h, sd, frac, shown, mass0, mass, items, node}
var _heap_grid := {}
var _falling := {}                   ## item -> velocity
var _shaking := {}                   ## item -> time left
var _marked := {}                    ## item -> time left (scan)
var _sweep: Array[int] = []
var _slides: Array[Dictionary] = []  ## collapsing heaps
var _mass_cache := {}


func _key(x: float, z: float) -> int:
	return (int(floorf(x / GRID)) + 512) * 1024 + int(floorf(z / GRID)) + 512


# ---- generation -----------------------------------------------------------------------
func generate() -> void:
	var def := world.def
	var rng := RandomNumberGenerator.new()
	rng.seed = def.seed_ * 1009 + 17
	var types := Data.trash_for(world.key)
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	q.shape = sph
	var free := func(x: float, z: float, r: float) -> bool:
		if not def.bounds.grow(-r).has_point(Vector2(x, z)) or world.is_water(x, z):
			return false
		if Vector2(x - def.base.x, z - def.base.z).length() < 7.5 + r or Vector2(x - def.spawn.x, z - def.spawn.z).length() < 3.0 + r:
			return false
		sph.radius = maxf(r * .85, .3)
		q.transform.origin = Vector3(x, world.height_at(x, z) + sph.radius + .35, z)
		return space.intersect_shape(q, 1).is_empty()
	zone_mass0.resize(def.zones.size())
	zone_mass.resize(def.zones.size())
	zone_left.resize(def.zones.size())
	# 1. heaps: the mountains first, then mounds between them
	for p in def.peaks:
		var zi := 0
		for k in def.zones.size():
			if Vector2(p[0], p[1]).distance_to(def.zones[k].pos) / def.zones[k].radius < Vector2(p[0], p[1]).distance_to(def.zones[zi].pos) / def.zones[zi].radius:
				zi = k
		_add_heap(p[0], p[1], p[2], p[3], rng.randf() * 100, zi)
	for zi in def.zones.size():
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
	# 2. items: 78% on heaps, the rest scattered
	var heap_w := 0.0
	for h in _heaps:
		heap_w += h.r * h.r
	var total := def.item_count
	for h_i in _heaps.size():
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
				if world.is_water(x, z) or not def.bounds.has_point(Vector2(x, z)):
					continue
				var y := _support(-1, x, z, _radius(t), INF)
				if y < best.y or best == Vector3.INF:
					best = Vector3(x, y, z)
			if best != Vector3.INF:
				_add_item(t, best, rng, h.zone, h_i)
	for zi in def.zones.size():
		var zn: Dictionary = def.zones[zi]
		var n := int(total * .22 / def.zones.size())
		for k in n:
			var t := _pick(types, rng, float(zn.get("bias", .5)) * .6, 99)
			for attempt in 5:
				var a := rng.randf() * TAU
				var d := sqrt(rng.randf()) * float(zn.radius) * 1.15
				var x: float = zn.pos.x + cos(a) * d
				var z: float = zn.pos.y + sin(a) * d
				if free.call(x, z, _radius(t) * .8):
					_add_item(t, Vector3(x, _support(-1, x, z, _radius(t), INF), z), rng, zi, -1)
					break
	_build_multimeshes()
	_load_dead()
	ready_ = true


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


func _add_heap(x: float, z: float, r: float, h: float, sd: float, zi: int) -> void:
	var n := MeshInstance3D.new()
	n.mesh = world.heap_mesh(r, h, sd, clampi(int(r * 4), 28, 60), clampi(int(r * 1.4), 10, 22))
	n.material_override = world._heap_mat(false)
	n.position = Vector3(x, world.height_at(x, z) + .02, z)
	n.set_instance_shader_parameter("frac", 1.0)
	add_child(n)
	var i := _heaps.size()
	_heaps.append({"x": x, "z": z, "r": r, "h": h, "sd": sd, "zone": zi, "frac": 1.0, "shown": 1.0, "mass0": .0, "mass": .0, "items": [], "node": n, "crust": _crust(x, z, r, h, sd)})
	var R := r * 1.3
	for gx in range(int(floorf((x - R) / GRID)), int(floorf((x + R) / GRID)) + 1):
		for gz in range(int(floorf((z - R) / GRID)), int(floorf((z + R) / GRID)) + 1):
			var k := (gx + 512) * 1024 + gz + 512
			if not _heap_grid.has(k):
				_heap_grid[k] = []
			_heap_grid[k].append(i)


## Covers a heap with slabs of packed scrap. They have no game function and sink with the heap.
func _crust(x: float, z: float, r: float, h: float, sd: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sd * 1000) + 5
	var s := clampf(r / 8.5, .75, 1.45)
	var step := 1.75 * s
	var lists := []
	for k in JUNK:
		lists.append([])
	var foot := world.height_at(x, z)
	var n := int(ceilf(r * 1.1 / step))
	for a in range(-n, n + 1):
		for b in range(-n, n + 1):
			var dx := (a + rng.randf_range(-.38, .38)) * step
			var dz := (b + rng.randf_range(-.38, .38)) * step
			var y := world.heap_profile(dx, dz, r, sd) * h
			if y < .12:
				continue
			var e := .8
			var up := Vector3(world.heap_profile(dx - e, dz, r, sd) - world.heap_profile(dx + e, dz, r, sd), 2 * e / h,
				world.heap_profile(dx, dz - e, r, sd) - world.heap_profile(dx, dz + e, r, sd)).normalized()
			var side := up.cross(Vector3(cos(rng.randf() * TAU), .01, sin(rng.randf() * TAU))).normalized()
			var k := rng.randi() % 6 if rng.randf() < .86 or r < 6 else 6 + rng.randi() % 3
			var q := s * rng.randf_range(.85, 1.15) * (1.0 if y > .8 else .75)
			lists[k].append(Transform3D(Basis(side, up, side.cross(up)).scaled(Vector3.ONE * q), Vector3(dx, y - .22 * s, dz)))
	var out := []
	for k in JUNK:
		if lists[k].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Mats.mesh("res://assets/models/junk/junk_%d.glb" % k)
		mm.instance_count = lists[k].size()
		for i in lists[k].size():
			mm.set_instance_transform(i, lists[k][i])
			mm.set_instance_custom_data(i, Color(rng.randf_range(-.25, .15), 0, rng.randf() * 3, 0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.position = Vector3(x, foot, z)
		mi.lod_bias = .14
		mi.material_override = Mats.surf("crust", {"tex_scale": 1.1, "grime": .95})
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_instance_shader_parameter("frac", 1.0)
		mi.set_instance_shader_parameter("base_y", foot)
		add_child(mi)
		out.append(mi)
	return out


## Height of compacted garbage above the terrain.
func heap_height(x: float, z: float) -> float:
	var y := 0.0
	for i in _heap_grid.get(_key(x, z), []):
		var h := _heaps[i]
		if h.shown > .01:
			y = maxf(y, world.heap_profile(x - h.x, z - h.z, h.r, h.sd) * h.h * h.shown)
	return y


func floor_height(x: float, z: float) -> float:
	return world.height_at(x, z) + heap_height(x, z)


func _add_item(t: int, p: Vector3, rng: RandomNumberGenerator, zi: int, h_i: int) -> void:
	var d: Dictionary = Data.trash[t]
	var i := count
	count += 1
	var s := rng.randf_range(.9, 1.15) if d.tier < 5 else 1.0
	pos.append(p)
	yaw.append(rng.randf() * TAU)
	var lean: float = [.55, .4, .3, .2, .12, .07][d.tier - 1]
	var tl := Vector2(rng.randfn(0, lean), rng.randfn(0, lean))
	if h_i >= 0:   # lie along the heap's slope
		var e := .5
		tl += Vector2(heap_height(p.x, p.z + e) - heap_height(p.x, p.z - e), -(heap_height(p.x + e, p.z) - heap_height(p.x - e, p.z))) * .8
	tilt.append(tl.limit_length(.9))
	type.append(t)
	var h: float = Data.TIER_HP[d.tier - 1] * Data.CITIES[world.key].hp
	hp.append(h)
	hp0.append(h)
	rad.append(_radius(t) * s)
	hgt.append(d.dims[1] * s)
	scl.append(s)
	zone.append(zi)
	heap.append(h_i)
	alive.append(1)
	tint.append(rng.randf_range(-.22, .18))
	slot_mm.append(null)
	slot_i.append(0)
	var m: float = Data.TIER_UNITS[d.tier - 1]
	zone_mass0[zi] += m
	zone_mass[zi] += m
	zone_left[zi] += 1
	alive_total += 1
	if h_i >= 0:
		_heaps[h_i].mass0 += m
		_heaps[h_i].mass += m
		_heaps[h_i].items.append(i)
	world.add_mass(p.x, p.z, sqrt(m), true)
	_grid_add(i)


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
				if j == me:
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
	var b := Basis(Vector3.UP, yaw[i]) * Basis(Vector3.RIGHT, tilt[i].x) * Basis(Vector3.BACK, tilt[i].y)
	b = b.scaled_local(Vector3(scl[i], scl[i] * squash, scl[i]))
	return Transform3D(b, pos[i])


## Nothing balances on a corner: what stands on bare ground stands nearly upright.
func _level(i: int) -> void:
	if Data.trash[type[i]].tier > 1 and pos[i].y - world.height_at(pos[i].x, pos[i].z) < .12:
		tilt[i] = tilt[i].limit_length(.05)


func _build_multimeshes() -> void:
	for i in count:
		_level(i)
	var groups := {}
	for i in count:
		var k := "%d_%d_%d" % [type[i], int(floorf(pos[i].x / CHUNK)), int(floorf(pos[i].z / CHUNK))]
		if not groups.has(k):
			groups[k] = []
		groups[k].append(i)
	var meshes := {}
	var mat := Mats.surf("trash", {"tex_scale": 1.7, "grime": .85})
	for i in count:
		world.shards.prepare(type[i])
	for k in groups:
		var ids: Array = groups[k]
		var t := type[ids[0]]
		if not meshes.has(t):
			meshes[t] = Mats.mesh("res://assets/models/trash/%s.glb" % Data.trash[t].id)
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
		if VIS[tier - 1] > 0:
			mi.visibility_range_end = VIS[tier - 1] + CHUNK * .5
		mi.lod_bias = .5
		if tier <= 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		for n in ids.size():
			var i: int = ids[n]
			slot_mm[i] = mm
			slot_i[i] = n
			var x := _xform(i)
			x.origin -= c
			mm.set_instance_transform(n, x)
			mm.set_instance_custom_data(n, Color(tint[i], 0, fmod(i * .618, 1.0) * 3, 0))
		mm.set_meta("c", c)


func _push(i: int, squash := -1.0, flash := 0.0, off := Vector3.ZERO) -> void:
	var s := squash if squash > 0 else lerpf(.68, 1.0, hp[i] / hp0[i])
	var x := _xform(i, s)
	x.origin += off - (slot_mm[i].get_meta("c") as Vector3)
	slot_mm[i].set_instance_transform(slot_i[i], x)
	slot_mm[i].set_instance_custom_data(slot_i[i], Color(tint[i], flash, fmod(i * .618, 1.0) * 3, 0))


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


func near(p: Vector3, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var c := int(ceilf((r + 1.0) / GRID))
	var gx := int(floorf(p.x / GRID))
	var gz := int(floorf(p.z / GRID))
	for a in range(gx - c, gx + c + 1):
		for b in range(gz - c, gz + c + 1):
			var l = _grid.get((a + 512) * 1024 + b + 512)
			if l != null:
				for i in l:
					var d := pos[i] + Vector3(0, hgt[i] * .4, 0) - p
					var rr := r + rad[i]
					if d.length_squared() < rr * rr:
						out.append(i)
	return out


func center(i: int) -> Vector3:
	return pos[i] + Vector3(0, hgt[i] * .4, 0)


## The item an aim ray means: the first one hit, else the closest one inside a forgiving cone.
func pick(from: Vector3, dir: Vector3, body: Vector3, reach: float) -> int:
	var best := -1
	var bs := INF
	for i in near(body, reach):
		var c := center(i)
		var r := maxf(rad[i], hgt[i] * .45)
		var to := c - from
		var along := to.dot(dir)
		if along < 0:
			continue
		var off := (to - dir * along).length()
		var miss := maxf(0, off - r * .8)
		var gap := maxf(0, (c - body).length() - r)
		# How centred the aim is matters most, so a big wreck cannot steal hits from the small thing in front of it.
		var s := miss * 2.2 + minf(off / r, 1.0) * .55 + gap * .2 + (0.0 if miss == 0 else .3)
		if miss < 1.1 and s < bs:
			bs = s
			best = i
	if best < 0:   # nothing under the aim: take what lies right ahead, such as litter at the feet
		var ahead := Vector2(dir.x, dir.z).normalized()
		for i in near(body, reach):
			var c := center(i) - body
			var flat := Vector2(c.x, c.z)
			var s := c.length() - rad[i]
			if s < bs and flat.normalized().dot(ahead) > .35:
				bs = s
				best = i
	return best


## Highest walkable top at or below feet + step. Pushes: horizontal shove out of anything taller.
func collide(p: Vector3, body_r: float, step: float) -> Array:
	var y := floor_height(p.x, p.z)
	var push := Vector3.ZERO
	for i in near(p, 1.2):
		var t: int = Data.trash[type[i]].tier
		if t < 2:
			continue
		var dx := p.x - pos[i].x
		var dz := p.z - pos[i].z
		var d := sqrt(dx * dx + dz * dz)
		var top := pos[i].y + hgt[i] * .8
		var r := rad[i] * .8
		if top <= p.y + step:
			if d < r:
				y = maxf(y, top)
		elif d < r + body_r and pos[i].y < p.y + 1.7 and t >= 3:
			push += Vector3(dx, 0, dz) / maxf(d, .01) * (r + body_r - d)
	return [y, push]


# ---- damage -------------------------------------------------------------------------------
func item_mult(i: int) -> float:
	var t: int = Data.trash[type[i]].tier
	return Game.stat.big_mult if t >= 4 else (Game.stat.small_mult if t <= 2 else 1.0)


## Returns true when the item broke. from = where the force came from.
func damage(i: int, amount: float, from: Vector3, credit := true) -> bool:
	if alive[i] == 0:
		return false
	var was := hp[i] / hp0[i]
	hp[i] -= amount
	if hp[i] <= 0.0:
		_break(i, from, credit)
		return true
	var tier: int = Data.trash[type[i]].tier
	if tier >= 3:   # big things lose parts on the way
		var now := hp[i] / hp0[i]
		for step in [.75, .5, .25]:
			if was > step and now <= step:
				_shed(i, from, .22, credit)
				world.fx.shatter(center(i), rad[i] * .4, Data.trash[type[i]].sound, 1, from)
				tilt[i] = (tilt[i] + Vector2(randf_range(-.07, .07), randf_range(-.07, .07))).limit_length(.8)
				_level(i)
				break
	_shaking[i] = .22
	return false


## Shards fly off. They go to the player's hopper when the player is close and has room.
func _shed(i: int, from: Vector3, part: float, credit: bool) -> void:
	var c := center(i)
	if world.player == null or world.player.position.distance_squared_to(c) > 70 * 70:
		return
	var away := c - from
	away.y = 0
	var p: Player = world.player
	var near := credit and p.carried < p.capacity() and p.position.distance_to(c) < maxf(Game.stat.magnet, p.reach()) + rad[i] + .6
	world.shards.burst(type[i], _xform(i, lerpf(.68, 1.0, maxf(0, hp[i]) / hp0[i])), away.limit_length(1.0) * 2.4, Vector2(tint[i], fmod(i * .618, 1.0) * 3), p if near else null, part)


func _break(i: int, from: Vector3, credit := true, silent := false) -> void:
	var d: Dictionary = Data.trash[type[i]]
	var tier: int = d.tier
	if not silent:
		_shed(i, from, 1.0, credit)
	_remove(i)
	Game.broken_total += 1
	if not silent:
		world.fx.shatter(center(i), rad[i], d.sound, tier, from)
	world.scrap.burst(center(i), rad[i], d.mix, Data.TIER_UNITS[tier - 1], Data.TIER_CHUNKS[tier - 1], from)
	item_broken.emit(tier)
	if credit and randf() < Game.stat.lucky:
		var w: float = Data.TIER_UNITS[tier - 1] * 12 * Data.CITIES[world.key].value * Game.stat.value
		Game.add_watts(w)
		Game.toast.emit("Power cell found  +%s W" % Game.fmt(w), "watts")
	if Game.stat.quake > 0 and tier >= 4 and not silent:
		for j in near(center(i), rad[i] + 1.5):
			damage.call_deferred(j, hp0[i] * Game.stat.quake, center(i))


func _remove(i: int) -> void:
	var d: Dictionary = Data.trash[type[i]]
	var m: float = Data.TIER_UNITS[d.tier - 1]
	alive[i] = 0
	alive_total -= 1
	hp[i] = 0
	_falling.erase(i)
	_shaking.erase(i)
	_marked.erase(i)
	var k := _key(pos[i].x, pos[i].z)
	_grid[k].erase(i)
	slot_mm[i].set_instance_transform(slot_i[i], Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -50, 0)))
	var z := zone[i]
	zone_mass[z] = maxf(0, zone_mass[z] - m)
	zone_left[z] -= 1
	if heap[i] >= 0:
		var h := _heaps[heap[i]]
		h.mass -= m
		h.frac = clampf(h.mass / h.mass0, 0, 1)
		if ready_ and h.frac < COLLAPSE and not h.has("fell"):
			_collapse(h)
	world.add_mass(pos[i].x, pos[i].z, sqrt(m), false)
	if ready_:
		_wake_above(i)


## A heap that lost most of its mass cannot hold itself up: the rest breaks loose, and the player gets all of it.
func _collapse(h: Dictionary) -> void:
	h.fell = true
	var left := []
	for i in h.items:
		if alive[i] and not Data.trash[type[i]].tier >= 5:
			left.append(i)
	if left.size() < 5:
		return
	left.sort_custom(func(a, b): return pos[a].y < pos[b].y)   # taken from the back: the top goes first
	_slides.append({"items": left, "rate": left.size() / 2.2, "due": 0.0})
	var top := Vector3(h.x, world.height_at(h.x, h.z) + h.h * .5, h.z)
	Sfx.play_at("break_huge_%d" % (randi() % 2), top, 2, .7)


func _wake_above(i: int) -> void:
	for j in near(pos[i] + Vector3(0, hgt[i] * .7, 0), rad[i] + .4):
		if pos[j].y > pos[i].y + .03 and not _falling.has(j):
			_falling[j] = 0.0


func mark(p: Vector3, r: float) -> int:
	var n := 0
	for i in near(p, r):
		_marked[i] = 7.0
		n += 1
	return n


## Clear whatever is left of a district, gently.
func sweep_zone(z: int) -> void:
	for i in count:
		if alive[i] and zone[i] == z:
			_sweep.append(i)
	_sweep.shuffle()


var _settle := 0


func _process(dt: float) -> void:
	if not ready_:
		return
	# Slowly re-check everything, so nothing is left hanging after its support goes.
	for n in 10:
		_settle = (_settle + 1) % count
		if alive[_settle] and not _falling.has(_settle) and pos[_settle].y > _support(_settle, pos[_settle].x, pos[_settle].z, rad[_settle], pos[_settle].y - .01) + .08:
			_falling[_settle] = 0.0
	# Falling items.
	if not _falling.is_empty():
		for i in _falling.keys():
			if alive[i] == 0:
				_falling.erase(i)
				continue
			var y := _support(i, pos[i].x, pos[i].z, rad[i], pos[i].y - .01)
			var v: float = _falling[i] - 12.0 * dt
			var ny := pos[i].y + v * dt
			if ny <= y + .01:
				var drop := pos[i].y - y
				pos[i].y = minf(pos[i].y, y)
				_falling.erase(i)
				if v < -1.5:
					tilt[i] = (tilt[i] + Vector2(randf_range(-.25, .25), randf_range(-.25, .25))).limit_length(.8)
					_level(i)
					world.fx.thud(pos[i], rad[i], Data.trash[type[i]].sound, -v)
				if drop > .01 or v < -1:
					_wake_above(i)
			else:
				_falling[i] = v
				pos[i].y = ny
			_push(i)
	for i in _shaking.keys():
		_shaking[i] -= dt
		var k: float = maxf(0, _shaking[i] / .22)
		if k <= 0:
			_shaking.erase(i)
		var a: float = .035 * k * minf(1.0, .5 / maxf(rad[i], .1) + .4)
		_push(i, -1, k * .5, Vector3(randf_range(-a, a), 0, randf_range(-a, a)))
	for i in _marked.keys():
		_marked[i] -= dt
		if _marked[i] <= 0:
			_marked.erase(i)
			_push(i)
		else:
			_push(i, -1, (.22 + .14 * sin(Time.get_ticks_msec() * .006)) * minf(1, _marked[i]))
	# Heaps sink as they are emptied.
	for h_i in _heaps.size():
		var h := _heaps[h_i]
		var goal: float = clampf((h.frac - .08) / .92, 0, 1)
		if h.shown > goal + .02 or (goal <= 0 and h.shown > 0):
			h.shown = maxf(goal, h.shown - dt * .35)
			h.node.set_instance_shader_parameter("frac", h.shown)
			h.node.visible = h.shown > .01
			for c in h.crust:
				c.set_instance_shader_parameter("frac", h.shown)
				c.visible = h.node.visible
			for i in h.items:
				if alive[i] and not _falling.has(i) and (h.shown <= goal or (i + Engine.get_process_frames()) % 6 == 0):
					_falling[i] = 0.0
	for s in _slides.duplicate():
		s.due += dt * s.rate
		while s.due >= 1.0 and not s.items.is_empty():
			s.due -= 1.0
			var i: int = s.items.pop_back()
			if alive[i]:
				_break(i, center(i) + Vector3(randf_range(-1, 1), 1, randf_range(-1, 1)), true, randf() > .3)
		if s.items.is_empty():
			_slides.erase(s)
	if not _sweep.is_empty():
		for n in mini(ceili(dt * 60 * maxf(1, _sweep.size() / 160.0)), _sweep.size()):
			var i: int = _sweep.pop_back()
			if alive[i]:
				world.fx.dissolve(center(i), rad[i])
				_break(i, center(i), false, true)
	_check_zones()


func _check_zones() -> void:
	var st := Game.city_state(world.key)
	for z in zone_mass0.size():
		if z < st.restored.size() and not st.restored[z] and zone_progress(z) >= Data.ZONE_RESTORE:
			sweep_zone(z)
			Game.restore_zone(world.key, z)


# ---- persistence ------------------------------------------------------------------------------
func dead_bits() -> String:
	var b := PackedByteArray()
	b.resize((count + 7) / 8)
	for i in count:
		if alive[i] == 0:
			b[i >> 3] |= 1 << (i & 7)
	return Marshalls.raw_to_base64(b)


func _load_dead() -> void:
	var st := Game.city_state(world.key)
	if not st.dead is String:
		return
	if st.get("count", -1) == count and st.get("layout", 1) == LAYOUT:
		var b := Marshalls.base64_to_raw(st.dead)
		for i in count:
			if i >> 3 < b.size() and b[i >> 3] & (1 << (i & 7)):
				_remove(i)
	else:   # saved by a version with other trash: finished districts stay clean, the rest starts over
		for i in count:
			if zone[i] < st.restored.size() and st.restored[zone[i]]:
				_remove(i)
	for h in _heaps:
		h.shown = clampf((h.frac - .08) / .92, 0, 1)
		h.node.set_instance_shader_parameter("frac", h.shown)
		h.node.visible = h.shown > .01
		for c in h.crust:
			c.set_instance_shader_parameter("frac", h.shown)
			c.visible = h.node.visible
	var order := []
	for i in count:
		if alive[i]:
			order.append(i)
	order.sort_custom(func(a, b2): return pos[a].y < pos[b2].y)
	for i in order:
		pos[i].y = minf(pos[i].y, _support(i, pos[i].x, pos[i].z, rad[i], pos[i].y - .01))
		_push(i)


func store() -> void:
	var st := Game.city_state(world.key)
	st.dead = dead_bits()
	st.count = count
	st.layout = LAYOUT
