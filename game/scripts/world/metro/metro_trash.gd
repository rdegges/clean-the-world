class_name MetroTrash
extends TrashField
## The trash around the players in the streamed city.
##
## The numbers of the items work as in TrashField, but a number only means something while its patch is loaded: number >> 10 is the
## block of a patch, number & 1023 its slot. A slot is for ever, and CityStream remembers what became of it.
## CityStream draws a piece until something happens to it. Then it moves to a MultiMesh of its kind, and goes back when it lies still.

const BLOCKS := 128
const SLOTS := 1024
const CELL := 4.0                      ## of the index. Eight of them fit a patch
const LOAD := 44.0                     ## metres to the nearest edge of a patch
const DROP := 60.0
const FILL := 160                      ## items for one job
const MOST_MARKS := 220                ## the survey pulse lights no more than this
const CALM := .4                       ## seconds between two looks at what can go back to CityStream

class Block:
	var key: Vector3i
	var chunk: CityStream.Chunk
	var q := 0
	var number := 0
	var state := 1                     ## 1 = in the thread, 2 = filling, 3 = ready
	var n := 0
	var at := 0
	var out := []                      ## the thread's result
	var task := -1
	var place: Transform3D
	var moved := {}                    ## slot -> [off, half size] of what does not lie where the bake put it

var stream: CityStream
var blocks := {}                       ## Vector3i -> Block
var by_number: Array[Block] = []

var _free_blocks := range(BLOCKS)
var _lift0 := PackedFloat32Array()     ## height above the ground below its pile before anything sank, or -1 for what was moved
var _floor := PackedFloat32Array()     ## height of the ground below it
var _phase := PackedFloat32Array()
var _loose := {}                       ## item -> true: drawn here and not by CityStream
var _many := {}                        ## type -> MultiMesh
var _kinds := []                       ## number in the bake -> [type, radius, height, tier]
var _calm_t := 0.0
var _scan_t := 0
var _saved: Dictionary
var _ends := {}                        ## districts whose last trash goes


func _key(x: float, z: float) -> int:
	return (floori(x / CELL) + 4096) * 8192 + floori(z / CELL) + 4096


func phase(i: int) -> float:
	return _phase[i]


func generate() -> void:
	count = BLOCKS * SLOTS
	for a in [pos, yaw, tilt, type, hp, hp0, rad, hgt, scl, zone, slab, hid, moving, off, home, alive, slot_i, tint, _lift0, _floor, _phase, _expired, _moving, _outside, _detached, _motion_ids,
			_aim_ids, _collision_ids]:
		a.resize(count)
	rot.resize(count)
	slot_mm.resize(count)
	slot_i.fill(-1)
	by_number.resize(BLOCKS)
	var ids := {}
	for t in Data.trash.size():
		ids[Data.trash[t].id] = t
	for t in stream.types:
		var k: int = ids[t[2]]
		_kinds.append([k, _radius(k), Data.trash[k].dims[1], t[1]])
	var n := world.def.zones.size()
	zone_mass0.resize(n + 1)
	zone_mass.resize(n + 1)
	zone_left.resize(n + 1)
	for z in n:
		var tiers: Array = world.def.zones[z].tiers
		for t in 6:
			zone_mass0[z] += tiers[t] * Data.TIER_UNITS[t]
			zone_left[z] += int(tiers[t])
			alive_total += int(tiers[t])
	zone_mass0[n] = 1e9
	zone_mass = zone_mass0.duplicate()
	_load_dead()
	for i in _kinds.size():
		await world.pace(lerpf(.45, .70, float(i) / _kinds.size()))
		world.shards.prepare(_kinds[i][0])
		Contact.prepare(_kinds[i][0])
	bodies = MetroBodies.new()
	bodies.tf = self
	add_child(bodies)
	bodies.setup()
	blasts = Blasts.new()
	blasts.tf = self
	add_child(blasts)
	weak = WeakSpots.new()
	add_child(weak)
	weak.setup(self)
	stream.sank.connect(_sank)
	while true:
		_scan()
		for k in 40:
			_work()
		if stream.settled() and blocks.values().all(func(b): return b.state == 3):
			break
		await get_tree().process_frame


# ---- blocks ----------------------------------------------------------------------------------------
## Which patches are missing, and which can go.
func _scan() -> void:
	for at in stream._around(CityStream.PATCH, 2):
		if stream._gap(at.x * CityStream.PATCH, at.y * CityStream.PATCH, CityStream.PATCH) >= LOAD:
			continue
		var key := Vector3i(at.x >> 2, at.y >> 2, (at.x & 3) + (at.y & 3) * 4)
		if not blocks.has(key) and stream.drawn(key) and not _free_blocks.is_empty():
			_open(key)
	for key: Vector3i in blocks.keys():
		var b: Block = blocks[key]
		if b.state == 3 and stream._gap(key.x * CityStream.CHUNK + key.z % 4 * CityStream.PATCH, key.y * CityStream.CHUNK + key.z / 4 * CityStream.PATCH, CityStream.PATCH) > DROP and not _in_use(b):
			_close(b)


func _open(key: Vector3i) -> void:
	var c: CityStream.Chunk = stream._chunks[Vector2i(key.x, key.y)]
	var b := Block.new()
	b.key = key
	b.chunk = c
	b.q = key.z
	b.number = _free_blocks.pop_front()
	b.place = stream._place(c, b.q)
	blocks[key] = b
	by_number[b.number] = b
	var form := stream.form(c, b.q)
	b.n = form.n
	if c.state and c.state.clean >> b.q & 1:
		b.n = 0
		b.state = 3
		return
	var moved := {}
	if c.state:
		for k in c.state.moved:
			if k >> 10 == b.q:
				moved[k & 1023] = stream._corner(c.at) * 1.0 + Vector3(c.state.moved[k][3], c.state.moved[k][7], c.state.moved[k][11])
				moved[(k & 1023) + 4096] = stream._transform(c.state.moved[k]).basis
	b.task = WorkerThreadPool.add_task(_prepare.bind(b, form, c.gone[b.q].duplicate(), c.share.slice(b.q * 16, b.q * 16 + 16), moved, c.heights), true, "trash")


## In a thread: where each piece of a patch lies, and which cells of the index have it.
func _prepare(b: Block, form: Dictionary, gone: PackedByteArray, share: PackedFloat32Array, moved: Dictionary, land: PackedFloat32Array) -> void:
	var buffer: PackedFloat32Array = form.buffer
	var kinds: PackedInt32Array = form.types
	var corner := stream._corner(b.chunk.at)
	var floors := CityStream.floors(form, land, b.place)
	var lie := PackedVector3Array()
	var way: Array[Quaternion] = []
	var size := PackedFloat32Array()
	var up := PackedFloat32Array()
	var there := PackedByteArray()
	var cells := {}
	for i in b.n:
		var k := i * 16
		var at := Vector3(buffer[k + 3], buffer[k + 7], buffer[k + 11])
		var m := Basis(Vector3(buffer[k], buffer[k + 4], buffer[k + 8]), Vector3(buffer[k + 1], buffer[k + 5], buffer[k + 9]), Vector3(buffer[k + 2], buffer[k + 6], buffer[k + 10]))
		var s := m.x.length()
		there.append(0 if gone[i >> 3] >> (i & 7) & 1 else 1)
		size.append(s)
		if moved.has(i):      # as in place()
			var turn := (moved[i + 4096] as Basis).orthonormalized()
			var d: Array = Data.trash[_kinds[kinds[i]][0]].dims
			var h := Vector3(maxf(d[0] * .41, .05), maxf(d[1] * .46, .04), maxf(d[2] * .41, .05)) * s
			var half := Vector3(absf(turn.x.x) * h.x + absf(turn.y.x) * h.y + absf(turn.z.x) * h.z, absf(turn.x.y) * h.x + absf(turn.y.y) * h.y + absf(turn.z.y) * h.z,
				absf(turn.x.z) * h.x + absf(turn.y.z) * h.y + absf(turn.z.z) * h.z)
			var mid: Vector3 = moved[i] + turn * Vector3(0, d[1] * .48 * s, 0)
			lie.append(mid - Vector3(0, half.y, 0))
			way.append(turn.get_rotation_quaternion())
			up.append(-1.0)
			b.moved[i] = [moved[i] - lie[i], half]
		else:
			up.append(at.y)
			at.y = floors[i] + at.y * CityStream.share_at(share, 0, Vector2(at.x, at.z))
			lie.append(b.place * at + corner)
			way.append((b.place.basis * m).orthonormalized().get_rotation_quaternion())
		if there[i]:
			cells.get_or_add(_key(lie[i].x, lie[i].z), []).append(b.number * SLOTS + i)
	b.out = [lie, way, size, up, there, cells, kinds, buffer, floors]


## Moves what the thread made into the arrays, a few at a time.
func _work() -> bool:
	for b: Block in blocks.values():
		if b.state == 3:
			continue
		if b.state == 1:
			if not WorkerThreadPool.is_task_completed(b.task):
				continue
			WorkerThreadPool.wait_for_task_completion(b.task)
			b.task = -1
			b.state = 2
		_fill(b)
		return true
	return false


func _fill(b: Block) -> void:
	var base := b.number * SLOTS
	var lie: PackedVector3Array = b.out[0]
	var way: Array[Quaternion] = b.out[1]
	var size: PackedFloat32Array = b.out[2]
	var up: PackedFloat32Array = b.out[3]
	var there: PackedByteArray = b.out[4]
	var kinds: PackedInt32Array = b.out[6]
	var buffer: PackedFloat32Array = b.out[7]
	var floors: PackedFloat32Array = b.out[8]
	var tough := Game.city_hp()
	var end := mini(b.n, b.at + FILL)
	for i in range(b.at, end):
		var j := base + i
		if not there[i]:
			alive[j] = 0
			continue
		var k: Array = _kinds[kinds[i]]
		var s := size[i]
		pos[j] = lie[i]
		home[j] = Vector2(lie[i].x, lie[i].z)
		rot[j] = way[i]
		scl[j] = s
		type[j] = k[0]
		rad[j] = k[1] * s
		hgt[j] = k[2] * s
		hp[j] = Data.TIER_HP[k[3] - 1] * tough
		hp0[j] = hp[j]
		tint[j] = buffer[i * 16 + 12]
		_phase[j] = buffer[i * 16 + 14]
		_lift0[j] = up[i]
		_floor[j] = floors[i]
		off[j] = Vector3.ZERO
		if b.moved.has(i):
			var half: Vector3 = b.moved[i][1]
			off[j] = b.moved[i][0]
			hgt[j] = half.y * 2.1
			rad[j] = (maxf(half.x, half.z) * .62 + minf(half.x, half.z) * .38) * 1.15
		alive[j] = 1
	b.at = end
	if end < b.n:
		return
	var z := b.chunk.zone[b.q] if b.chunk.heart[b.q] else CityStream.NONE
	var last := zone_mass0.size() - 1
	var own := last if z == CityStream.NONE else z
	for i in b.n:
		zone[base + i] = own
		# Broken in the meantime, by a sweep.
		if there[i] and b.chunk.gone[b.q][i >> 3] >> (i & 7) & 1:
			alive[base + i] = 0
			b.out[5][_key(lie[i].x, lie[i].z)].erase(base + i)
		elif there[i] and _kinds[kinds[i]][3] >= WeakSpots.TIER:
			weak._big.append(base + i)
	for k in b.out[5]:
		if _grid.has(k):
			_grid[k].append_array(b.out[5][k])
		else:
			_grid[k] = b.out[5][k]
	b.out = []
	b.state = 3


## All pieces that a player could touch at this place are there.
func around_ready(at: Vector3) -> bool:
	for x in [-20.0, 0.0, 20.0]:
		for z in [-20.0, 0.0, 20.0]:
			var b: Block = blocks.get(CityStream.patch_key(at.x + x, at.z + z))
			if CityStream.EXTENT.has_point(Vector2(at.x + x, at.z + z)) and (not b or b.state != 3):
				return false
	var c := stream.chunk_at(at.x, at.z)
	return c != null and c.live == 2


## Somebody holds, aims at or waits for a piece of it.
func _in_use(b: Block) -> bool:
	var base := b.number
	for d in [held, bodies._item, bodies._queue, _shaking, _marked, _veiled]:
		for i in d:
			if i >> 10 == base:
				return true
	return blasts.busy(base)


func _close(b: Block) -> void:
	var base := b.number * SLOTS
	for i in range(base, base + b.n):
		if not alive[i]:
			continue
		if _loose.has(i):
			_settle(i)
		bodies.free_body(i)
		_spots.drop(i)
		var l = _grid.get(_key(pos[i].x, pos[i].z))
		if l:
			l.erase(i)
			if l.is_empty():
				_grid.erase(_key(pos[i].x, pos[i].z))
		alive[i] = 0
		weak.forget(i)
	bodies.forget_pile(b.key)
	blocks.erase(b.key)
	by_number[b.number] = null
	_free_blocks.append(b.number)


## A pile came down a little, and what lies on it goes along.
func _sank(c: CityStream.Chunk, q: int) -> void:
	var b: Block = blocks.get(Vector3i(c.at.x, c.at.y, q))
	if not b or b.state != 3:
		return
	var base := b.number * SLOTS
	var share := c.share.slice(q * 16, q * 16 + 16)
	var buffer: PackedFloat32Array = stream.form(c, q).buffer
	for i in b.n:
		var j := base + i
		if alive[j] and _lift0[j] >= 0 and not moving[j]:
			var at := Vector2(buffer[i * 16 + 3], buffer[i * 16 + 11])
			var y := _floor[j] + _lift0[j] * CityStream.share_at(share, 0, at)
			if y < pos[j].y:
				pos[j].y = y
				(bodies as MetroBodies).sync_static(j)
				if _loose.has(j):
					_push(j)
		elif alive[j] and _lift0[j] < 0 and not moving[j] and pos[j].y > support(pos[j]) + .25:
			bodies.wake(j)
	bodies.pile_changed(b.key)


# ---- the piles ---------------------------------------------------------------------------------------
func floor_height(x: float, z: float) -> float:
	var p := world.nearest(Vector3(x, world.player.position.y, z)) if world.player else null
	return floor_below(x, z, p.position.y if p else -INF)


## No pile reaches up to the road of a bridge.
func floor_below(x: float, z: float, y: float) -> float:
	return support(Vector3(x, y, z), 1.5)


func base_at(at: Vector3) -> float:
	var deck := stream.deck(at.x, at.z, at.y + .2)
	return deck if deck > -900 else stream.ground(at.x, at.z)


func support(at: Vector3, step := .2) -> float:
	var roof: Landmark = (world as MetroWorld).landmarks.get("downtown")
	if roof and roof.job.on and roof.deck_y > 0 and at.y + step >= roof.deck_y and absf(at.x - roof.position.x) < 12 and absf(at.z - roof.position.z) < 12:
		return roof.deck_y
	var up := stream.deck(at.x, at.z, at.y + step)
	return up if up > -900 else stream.ground(at.x, at.z) + stream.pile(at.x, at.z)


func wet(at: Vector3, step := .2) -> bool:
	return stream.ground(at.x, at.z) < world.water_level - .05 and stream.deck(at.x, at.z, at.y + step) < -900


func heap_height(x: float, z: float) -> float:
	return stream.pile(x, z)


func _measure(_dt: float) -> void:
	pass


func _lay(_i: int) -> void:
	pass


func _lift(_i: int) -> void:
	pass


func show_item(_i: int) -> void:
	pass


func unfade(_i: int) -> void:
	pass


func _cull_groups() -> void:
	pass


func apply_quality(_q: int) -> void:
	pass


# ---- queries -----------------------------------------------------------------------------------------
func near_into(out: PackedInt32Array, p: Vector3, r: float, _buried := false, margin := 1.5) -> int:
	var found := 0
	var room := out.size()
	var reach := r + margin
	for a in range(floori((p.x - reach) / CELL) + 4096, floori((p.x + reach) / CELL) + 4097):
		for b in range(floori((p.z - reach) / CELL) + 4096, floori((p.z + reach) / CELL) + 4097):
			var l = _grid.get(a * 8192 + b)
			if l == null:
				continue
			for i: int in l:
				var d := pos[i] - p
				d.y += hgt[i] * .4
				var rr := r + rad[i] * (1.65 if margin > 2 else 1.0)
				if d.length_squared() < rr * rr and not held.has(i):
					if found == room:
						out.append(i)
						room += 1
					else:
						out[found] = i
					found += 1
	return found


func _support(me: int, x: float, z: float, r: float, max_y: float) -> float:
	var y := floor_height(x, z)
	var reach := (r + 3.0) * .55
	for a in range(floori((x - reach) / CELL) + 4096, floori((x + reach) / CELL) + 4097):
		for b in range(floori((z - reach) / CELL) + 4096, floori((z + reach) / CELL) + 4097):
			var l = _grid.get(a * 8192 + b)
			if l == null:
				continue
			for j: int in l:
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


func progress() -> float:
	var a := 0.0
	var b := 0.0
	for z in zone_mass0.size() - 1:
		a += zone_mass0[z]
		b += zone_mass[z]
	return 1.0 - b / maxf(a, 1)


## A district without trash is one that this bake does not have.
func zone_progress(z: int) -> float:
	return super(z) if zone_mass0[z] > 0 else 0.0


## The nearest and the largest pieces come first, because each mark costs time.
func mark(p: Vector3, r: float) -> PackedInt32Array:
	var all := Array(near(p, r))
	if all.size() > MOST_MARKS:
		var worth := {}
		for i: int in all:
			var d: Dictionary = Data.trash[type[i]]
			worth[i] = pos[i].distance_to(p) - 9.0 * d.tier - (40.0 if d.has("volatile") else 0.0)
		all.sort_custom(func(a, b): return worth[a] < worth[b])
		all.resize(MOST_MARKS)
	for i: int in all:
		_marked[i] = Survey.SHOW
	return PackedInt32Array(all)


# ---- drawing -----------------------------------------------------------------------------------------
func _batch_of(t: int) -> MultiMesh:
	if not _many.has(t):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Mats.mesh(Data.model_path(t))
		mm.instance_count = 16
		mm.visible_instance_count = 0
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf("trash", {"tex_scale": 1.7, "grime": .85, "mark_color": PackedColorArray(Survey.COLORS)})
		mi.lod_bias = .5
		mi.custom_aabb = AABB(Vector3(-8000, -200, -8000), Vector3(16000, 1200, 16000))
		mm.custom_aabb = mi.custom_aabb
		if Data.trash[t].tier <= 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.hide()
		add_child(mi)
		var ids := []
		ids.resize(16)
		mm.set_meta("ids", ids)
		mm.set_meta("batch", mi)
		mm.set_meta("c", Vector3.ZERO)
		_many[t] = mm
	return _many[t]


## From now on this field draws the piece.
func _take(i: int) -> void:
	var b := by_number[i >> 10]
	stream.hide_piece(b.chunk, b.q, i & 1023)
	slot_mm[i] = _batch_of(type[i])
	slot_i[i] = -1
	_loose[i] = true


func _push(i: int, shake := Vector3.ZERO) -> void:
	if not alive[i] or _veiled.has(i):
		return
	if not _loose.has(i):
		_take(i)
	if slot_i[i] < 0:
		var mm := slot_mm[i]
		if mm.visible_instance_count == mm.instance_count:      # room for twice as many
			var was := mm.buffer
			var shown := mm.visible_instance_count
			mm.instance_count = shown * 2
			mm.visible_instance_count = shown
			was.resize(shown * 2 * 16)
			mm.buffer = was
			mm.get_meta("ids").resize(shown * 2)
	_detached[i] = 0
	super(i, shake)


func _hide_instance(i: int) -> void:
	if not _loose.has(i):
		_take(i)
	super(i)


## The piece lies still: CityStream draws it again, where it is now.
func _settle(i: int) -> void:
	var b := by_number[i >> 10]
	_hide_instance(i)
	slot_mm[i] = null
	_loose.erase(i)
	stream.show_piece(b.chunk, b.q, i & 1023, pose(i), Color(tint[i], 0, _phase[i]))


## Pieces that are drawn here without a reason go back.
func _calm() -> void:
	var n := 0
	for i: int in _loose.keys():
		if moving[i] or _shaking.has(i) or _marked.has(i) or held.has(i) or _veiled.has(i) or bodies._queue.has(i) or not alive[i]:
			continue
		var b := by_number[i >> 10]
		var at := b.place.affine_inverse() * (pos[i] - stream._corner(b.chunk.at))
		if (i & 1023) < stream.form(b.chunk, b.q).small and maxf(absf(at.x), absf(at.z)) > 18.0:      # too far from its patch for the box of the patch
			continue
		_settle(i)
		n += 1
		if n >= 40:
			break


func veil(lens: Vector3, end: Vector3, slack: float, seat := -1) -> void:
	var now := {}
	var reach := lens.distance_to(end) * .5 + slack + 2.0
	for i in near(lens.lerp(end, .5), reach):
		if _kind_tier(i) == 1:
			continue
		var inv := pose(i).affine_inverse()
		var box := Contact.box(type[i]).grow(slack / scl[i])
		var start := inv * lens
		if box.has_point(start) or box.intersects_segment(start, inv * end) != null:
			now[i] = true
	if seat >= 0:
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


func _kind_tier(i: int) -> int:
	return Data.trash[type[i]].tier


# ---- breaking ----------------------------------------------------------------------------------------
func _local(c: CityStream.Chunk, q: int, mass: float) -> void:
	if world.milestones:
		(world.milestones as MetroMilestones).cleared(mass)
	if c.heart[q]:
		var patch := Vector3i(c.at.x, c.at.y, q)
		var site: LocalBloom = (world as MetroWorld).site_by_patch.get(patch)
		if site:
			site.remove_mass(patch, mass)


func _remove(i: int) -> void:
	if not alive[i]:
		return
	var m: float = Data.TIER_UNITS[_kind_tier(i) - 1]
	var b := by_number[i >> 10]
	alive[i] = 0
	hp[i] = 0
	_shaking.erase(i)
	_spots.drop(i)
	_marked.erase(i)
	_veiled.erase(i)
	bodies.free_body(i)
	moving[i] = 0
	var k := _key(pos[i].x, pos[i].z)
	if _grid.has(k):
		_grid[k].erase(i)
	if _loose.has(i):
		super._hide_instance(i)
		slot_mm[i] = null
		_loose.erase(i)
	stream.remove(b.chunk, b.q, i & 1023)
	_local(b.chunk, b.q, m)
	var z := zone[i]
	zone_mass[z] = maxf(0, zone_mass[z] - m)
	if zone_left[z] > 0:
		alive_total -= 1
		zone_left[z] -= 1
	if ready_:
		bodies.wake_above(i)


## A crane takes slot i of patch q out in one piece, near a player or not. Returns its units of each material.
func lift(c: CityStream.Chunk, q: int, i: int) -> PackedFloat32Array:
	var kind: Array = _kinds[stream.form(c, q).types[i]]
	var d: Dictionary = Data.trash[kind[0]]
	var u: float = Data.TIER_UNITS[kind[3] - 1]
	var b: Block = blocks.get(Vector3i(c.at.x, c.at.y, q))
	if Game.diary.file:
		var slot := b.number * SLOTS + i if b and b.state == 3 else -1
		Game.diary.flow("work", "machine", u * clampf(hp[slot] / hp0[slot], 0, 1) if slot >= 0 else u)
	if b and b.state == 3:
		_remove(b.number * SLOTS + i)
	else:      # _fill() leaves out what goes while a patch loads
		stream.remove(c, q, i)
		_local(c, q, u)
		if c.heart[q] and c.zone[q] != CityStream.NONE:
			var z := c.zone[q]
			zone_mass[z] = maxf(0, zone_mass[z] - u)
			if zone_left[z] > 0:
				alive_total -= 1
				zone_left[z] -= 1
	Game.broken_total += 1
	Game.kinds[d.id] = Game.kinds.get(d.id, 0) + 1
	Game.break_circuits(u * d.mix.get("circuits", 0.0))
	var out := PackedFloat32Array([0, 0, 0, 0, 0])
	for m in 5:
		out[m] = u * d.mix.get(Data.MATERIALS[m], 0.0)
	return out


## Somebody holds this piece, or it is in the air.
func busy_piece(key: Vector3i, i: int) -> bool:
	var b: Block = blocks.get(key)
	if not b:
		return false
	var j := b.number * SLOTS + i
	return b.state == 2 or b.state == 3 and (held.has(j) or moving[j] != 0)


func _check_zones() -> void:
	super()
	if _ends.is_empty() or not _sweep.is_empty() or _sweep_wait > 0:
		return
	for z in _ends:
		_wipe(z)
	_ends.clear()


## The larger pieces near the players dissolve one after the other. All others are gone once the camera looks away.
func sweep_zone(z: int) -> void:
	_ends[z] = true
	zone_mass[z] = 0.0
	alive_total -= zone_left[z]
	zone_left[z] = 0
	if _sweep.is_empty():
		_sweep_wait = CityWorld.BLOOM_WAIT
	if world.players.is_empty():
		return
	var fresh: Array[int] = []
	var far := {}
	for p in world.players:
		for i in near(p.position, 42.0):
			if _kind_tier(i) > 1 and world.zone_at(pos[i].x, pos[i].z) == z and not far.has(i):
				far[i] = pos[i].distance_to(p.position) + randf() * 6.0
				fresh.append(i)
	fresh.sort_custom(func(a, b): return far[a] > far[b])
	_sweep = fresh + _sweep


## Hearts and all streets between them: nothing of a restored district is left.
func _wipe(z: int) -> void:
	for b: Block in blocks.values():
		if b.chunk.zone[b.q] != z or b.state != 3:
			continue
		var base := b.number * SLOTS
		for i in range(base, base + b.n):
			if alive[i]:
				alive[i] = 0
				bodies.free_body(i)
				_spots.drop(i)
				_shaking.erase(i)
				_marked.erase(i)
				held.erase(i)
				_veiled.erase(i)
				moving[i] = 0
				var k := _key(pos[i].x, pos[i].z)
				if _grid.has(k):
					_grid[k].erase(i)
				if _loose.has(i):
					super._hide_instance(i)
					slot_mm[i] = null
					_loose.erase(i)
	var bits := {}
	var at := stream.zones.find(z)
	while at >= 0:
		var i := at % 464 - 232
		var j := at / 464 - 200
		var c := Vector2i(i >> 2, j >> 2)
		bits[c] = bits.get(c, 0) | 1 << ((i & 3) + (j & 3) * 4)
		at = stream.zones.find(z, at + 1)
	for c in bits:
		stream.clean(c, bits[c])


func finish_district(z: int) -> void:
	_ends[z] = true


func _process(dt: float) -> void:
	if not ready_:
		return
	_scan_t = (_scan_t + 1) % 10
	if _scan_t == 0:
		_scan()
	else:
		_work()
	super(dt)
	_calm_t += dt
	if _calm_t > CALM:
		_calm_t = 0
		_calm()


# ---- persistence ---------------------------------------------------------------------------------------
func _load_dead() -> void:
	MetroSave.read(self)


func store() -> void:
	MetroSave.write(self)


func _exit_tree() -> void:
	MetroSave.finish()
