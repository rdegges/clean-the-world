class_name GrayCity
extends Node3D
## Streams the city of tools/bake_gray.py: simple houses, and the game's own trash at the planned density. It shows what the
## size of the planned Portland costs. See docs/design/continuous-portland.md for the rings, and tools/gray-city to run it.
##
## City coordinates are metres from the fixed point and do not change. The scene has its own origin, a whole number of chunks away.
## One thread reads blocks and prepares them. The main thread puts them into the scene in small jobs, and a clock ends them.

const CHUNK := 128.0
const PATCH := 32.0
const NEAR := [384.0, 480.0]       ## load and unload, metres to the nearest edge
const LIVE := [160.0, 224.0]
const MID := [1280.0, 1536.0]
const SINGLE := [80.0, 98.0]       ## patches whose trash is drawn piece by piece
const SOLID := [40.0, 56.0]        ## patches whose large pieces stop the player
const SAFE := 64.0                 ## a live chunk this near that is not ready is late
const OPEN := 4                    ## requests at a time. Many can freeze Godot 4.8, see godotengine/godot#125989
const BUDGET := 1000               ## microseconds of a frame for new jobs. The last job can pass it
const SHIFT := 2048.0              ## metres from the scene's origin until it moves
const SLOTS := 96                  ## chunks that the ground textures have room for
const LOD := .25                    ## how early trash gets simpler. Measured on a Steam Machine: .5 costs 2 ms more of the GPU
const NO_SHADOW := 3               ## the largest tier without a shadow
const SMALL_END := [72.0, 112.0]   ## where the two smallest tiers stop
const FALLING := 180

class Chunk:
	var at: Vector2i
	var near := 0                   ## 0 = not here, 1 = asked, 2 = in the scene
	var live := 0
	var slot := -1
	var data := {}
	var gone := []                  ## for each patch, one bit for each slot
	var parts: Array[RID] = []      ## instances whose place is the corner of the chunk
	var places := {}                ## instance -> its place, if it is not the corner
	var owned: Array[RID] = []      ## meshes and multimeshes
	var ground: RID
	var carpets: Array[RID] = []
	var wrecks := {}                ## patch * 1024 + slot -> [multimesh, number, buffer]
	var bodies: Array[RID] = []     ## four quarters of the ground, then the houses
	var shapes: Array[RID] = []
	var hp := []

class Patch:
	var chunk: Chunk
	var q := 0
	var state := 1                  ## 1 = asked, 2 = in the scene
	var place: Transform3D          ## from the corner of the chunk
	var runs := []                  ## [first, count, multimesh, instance]
	var buffer: PackedFloat32Array
	var changed := {}
	var body: RID
	var body_slots := {}

var world: CityWorld
var ready_ := false
var hurry := false                  ## behind a loading screen: larger jobs for each frame
var px := 0.0                       ## the player, in city coordinates
var pz := 0.0
var speed := Vector2.ZERO
var origin := Vector2i.ZERO         ## chunk at the scene's origin
var stream_ms := 0.0                ## main-thread time of this frame
var shift_ms := 0.0                 ## and of the last move of the origin
var shifts := 0
var late := {}                      ## chunks that were not ready in time
var read_bytes := 0
var broken := 0
var longest := {}                   ## job -> its longest time, ms
var route := []
var merge := true                   ## one draw for each kind in a patch. If not, one for each quarter

var _file: FileAccess               ## only the thread reads
var _index := {}
var _types := []                    ## [mesh, tier, half size]
var _patches := []
var _chunks := {}
var _mid := {}                      ## tile -> [state, instance, mesh, box]
var _far := {}
var _singles := {}                  ## [chunk x, chunk z, patch] as Vector3i -> Patch
var _thread := Thread.new()
var _bell := Semaphore.new()
var _lock := Mutex.new()
var _ask := []                      ## shared with the thread, as _done and _stop
var _done := []
var _stop := false
var _wish := []                     ## [urgency, kind, key]
var _todo: Array[Callable] = []
var _drop: Array[Callable] = []
var _dropped := false              ## the last job removed something
var _out := 0
var _scan := 0
var _slots := range(SLOTS)
var _heights: RID
var _kinds: RID
var _grid: Array[ArrayMesh] = []
var _plane := PlaneMesh.new()
var _mats := {}
var _trees := []
var _space: RID
var _scenario: RID
var _boxes := {}
var _debris: Array[RigidBody3D] = []
var _next_debris := 0
var _keep := []


func setup(folder: String) -> void:
	var f := FileAccess.get_file_as_string(folder.path_join("city.json"))
	var d: Dictionary = JSON.parse_string(f)
	_index = d.index
	route = d.route
	_file = FileAccess.open(folder.path_join("city.bin"), FileAccess.READ)
	_space = get_world_3d().space
	_scenario = get_world_3d().scenario
	world = CityWorld.new()            # only for its sky, sun and quality
	world.key = "gray"
	world.def = CityWorld.load_def("portland")
	world.process_mode = PROCESS_MODE_DISABLED
	add_child(world)
	world._build_sky()
	world._rain = null                 # rain needs a player
	world._apply_air(true)
	RenderingServer.global_shader_parameter_set("heal_constant", .5)      # half healed: dust and leaves both cost
	_materials()
	for t in d.types:
		var path := "res://assets/models/trash/%s.glb" % t.id
		var mesh := Mats.mesh(path)
		_keep.append(mesh)
		var shape := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(shape, mesh.get_aabb().size * .46)
		_types.append([mesh.get_rid(), int(t.tier), shape, mesh.get_aabb().get_center(), mesh])
	for e in _index.patches:
		var p: Dictionary = _read(e)
		p.mesh = _mesh(p.carpet)
		p.merged = _merge(p.runs)
		_patches.append(p)
	for k in _index.far:
		var key := _key(k)
		var m := _tile("far", key)
		_far[key] = [2, _instance(m[0], _mats.far, m[1], _corner(key * 4)), m[0]]
	for i in FALLING:
		var b := RigidBody3D.new()
		var c := CollisionShape3D.new()
		c.shape = BoxShape3D.new()
		c.shape.size = Vector3(.4, .3, .4)
		b.add_child(c)
		b.add_child(MeshInstance3D.new())
		b.get_child(1).material_override = _mats.trash
		b.freeze = true
		b.visible = false
		b.collision_layer = 0
		add_child(b)
		_debris.append(b)
	_thread.start(_work)
	set_process(true)


func _exit_tree() -> void:
	_lock.lock()
	_stop = true
	_lock.unlock()
	_bell.post()
	if _thread.is_started():
		_thread.wait_to_finish()
	for p: Patch in _singles.values():
		for r in p.runs:
			_free([r[3], r[2]].filter(func(x): return x.is_valid()))
	for c: Chunk in _chunks.values():
		_free(c.parts + c.carpets + c.owned)
		_free_bodies(c.bodies + c.shapes)
	for ring in [_mid, _far]:
		for m in ring.values():
			_free(m.slice(1, 3))
	for p: Patch in _singles.values():
		if p.body.is_valid():
			_free_bodies([p.body])
	for p in _patches:
		_free([p.mesh])
	for t in _types:
		_free_bodies([t[2]])
	_free([_heights, _kinds])


func _materials() -> void:
	_mats.trash = Mats.surf("trash", {"tex_scale": 1.7, "grime": .85, "mark_color": PackedColorArray(Survey.COLORS)})
	_mats.house = Mats.surf("gray_house", {})
	for k in ["ground", "far", "carpet", "water"]:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/gray_%s.gdshader" % k)
		m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
		m.set_shader_parameter("surf_detail", load("res://assets/textures/surf_detail.png"))
		_mats[k] = m
	var flat: Array[Image] = []
	var plain: Array[Image] = []
	for i in SLOTS:
		flat.append(Image.create_empty(129, 129, false, Image.FORMAT_RH))
		plain.append(Image.create_empty(128, 128, false, Image.FORMAT_R8))
	_heights = RenderingServer.texture_2d_layered_create(flat, RenderingServer.TEXTURE_LAYERED_2D_ARRAY)
	_kinds = RenderingServer.texture_2d_layered_create(plain, RenderingServer.TEXTURE_LAYERED_2D_ARRAY)
	RenderingServer.material_set_param(_mats.ground.get_rid(), "heights", _heights)
	RenderingServer.material_set_param(_mats.ground.get_rid(), "kinds", _kinds)
	_plane.size = Vector2.ONE
	for step in [2, 1]:
		var n: int = 128 / step
		var v := PackedVector3Array()
		var idx := PackedInt32Array()
		for z in n + 1:
			for x in n + 1:
				v.append(Vector3(x * step, 0, z * step))
		for z in n:
			for x in n:
				var a := z * (n + 1) + x
				idx.append_array([a, a + 1, a + n + 2, a, a + n + 2, a + n + 1])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_INDEX] = idx
		var nn := PackedVector3Array()
		nn.resize(v.size())
		nn.fill(Vector3.UP)
		arr[Mesh.ARRAY_NORMAL] = nn
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		_grid.append(m)
	for kind in ["elm_1", "douglas_fir_1"]:
		_trees.append([[Flora._wood_mesh(kind), _mats.house, 0.0, 0.0], [Flora._leaf_mesh(kind, false), Flora.leaf_material(), 0.0, 70.0],
			[Flora._leaf_mesh(kind, true), Flora.leaf_material(Flora.FAR_GROW), 70.0, 0.0]])


# ---- coordinates ---------------------------------------------------------------------------------------
static func _key(s: String) -> Vector2i:
	return Vector2i(s.get_slice(",", 0).to_int(), s.get_slice(",", 1).to_int())


## Corner of a chunk in the scene.
func _corner(c: Vector2i) -> Vector3:
	return Vector3((c.x - origin.x) * CHUNK, 0, (c.y - origin.y) * CHUNK)


func to_scene(x: float, y: float, z: float) -> Vector3:
	return Vector3(x - origin.x * CHUNK, y, z - origin.y * CHUNK)


## Metres from the player to the nearest edge of a square.
func _gap(x: float, z: float, size: float) -> float:
	var a := maxf(maxf(x - px, px - x - size), 0.0)
	var b := maxf(maxf(z - pz, pz - z - size), 0.0)
	return sqrt(a * a + b * b)


# ---- the thread ----------------------------------------------------------------------------------------
func _work() -> void:
	while true:
		_bell.wait()
		_lock.lock()
		var job: Array = _ask.pop_front() if not _ask.is_empty() else []
		var stop := _stop
		_lock.unlock()
		if stop:
			return
		if job.is_empty():
			continue
		var r: Variant = null
		match job[0]:
			"near": r = _make_near(job[1])
			"live": r = _make_live(job[1])
			"mid": r = _tile("mid", job[1])
			"patch": r = _make_patch(job[2], job[3], job[4])
		_lock.lock()
		_done.append([job, r])
		_lock.unlock()


func _read(e: Array) -> Dictionary:
	_file.seek(int(e[0]))
	read_bytes += int(e[1])
	return bytes_to_var(_file.get_buffer(int(e[1])).decompress(int(e[2]), FileAccess.COMPRESSION_DEFLATE))


static func _box(b: PackedFloat32Array) -> AABB:
	return AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))


static func _mesh(s: Dictionary) -> RID:
	return RenderingServer.mesh_create_from_surfaces([{"primitive": RenderingServer.PRIMITIVE_TRIANGLES,
		"format": RenderingServer.ARRAY_FORMAT_VERTEX | RenderingServer.ARRAY_FORMAT_NORMAL | RenderingServer.ARRAY_FORMAT_COLOR | RenderingServer.ARRAY_FORMAT_TEX_UV |
			RenderingServer.ARRAY_FORMAT_INDEX | RenderingServer.ARRAY_FLAG_FORMAT_CURRENT_VERSION,
		"vertex_data": s.v, "attribute_data": s.a, "vertex_count": s.vertices, "index_data": s.i, "index_count": s.indices, "aabb": _box(s.box)}])


func _tile(ring: String, key: Vector2i) -> Array:
	var s := _read(_index[ring]["%d,%d" % [key.x, key.y]])
	return [_mesh(s), _box(s.box)]


func _make_near(at: Vector2i) -> Dictionary:
	var d := _read(_index.near["%d,%d" % [at.x, at.y]])
	d.height_image = Image.create_from_data(129, 129, false, Image.FORMAT_RH, d.ground)
	d.kind_image = Image.create_from_data(128, 128, false, Image.FORMAT_R8, d.layer)
	if d.has("houses"):
		d.house_box = _box(d.houses.box)
		d.house_mesh = _mesh(d.houses)
		d.erase("houses")
	var box := AABB(Vector3(-4, d.low - 3, -4), Vector3(136, d.high - d.low + 16, 136))
	d.many = []
	for w in d.wrecks:
		d.many.append([_many(_types[int(w[0])][0], w[2], box, true), 0, w])
	for kind in 2:
		var rows: PackedFloat32Array = d.trees[kind]
		if rows.is_empty():
			continue
		for level in _trees[kind]:
			d.many.append([_many(level[0].get_rid(), rows, box, false), 1, level])
	d.box = box
	return d


## The physics engine needs 3 ms to take in the ground of a whole chunk. So each quarter is a job of its own.
func _make_live(at: Vector2i) -> Dictionary:
	var d := _read(_index.live["%d,%d" % [at.x, at.y]])
	d.quarters = []
	for q in 4:
		var h := PackedFloat32Array()
		for z in 65:
			var from: int = (z + q / 2 * 64) * 129 + q % 2 * 64
			h.append_array(d.ground.slice(from, from + 65))
		d.quarters.append(h)
	if d.has("faces") and not d.faces.is_empty():
		d.walls = d.faces.to_byte_array().to_vector3_array()
	return d


static func _many(mesh: RID, buffer: PackedFloat32Array, box: AABB, custom: bool) -> RID:
	var m := RenderingServer.multimesh_create()
	RenderingServer.multimesh_allocate_data(m, buffer.size() / (16 if custom else 12), RenderingServer.MULTIMESH_TRANSFORM_3D, false, custom)
	RenderingServer.multimesh_set_mesh(m, mesh)
	RenderingServer.multimesh_set_custom_aabb(m, box)
	RenderingServer.multimesh_set_buffer(m, buffer)
	return m


static func _merge(runs: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(0, runs.size(), 4):
		if not out.is_empty() and out[-4] == runs[i]:
			out[-1] += runs[i + 3]
		else:
			out.append_array([runs[i], -1, runs[i + 2], runs[i + 3]])
	return out


func _make_patch(name_: int, gone: PackedByteArray, whole: bool) -> Array:
	var p: Dictionary = _patches[name_]
	var b: PackedFloat32Array = p.buffer.duplicate()
	for i in p.small:
		if gone[i >> 3] >> (i & 7) & 1:
			_blank(b, i)
	var runs := []
	var from: PackedInt32Array = p.merged if whole else p.runs
	for r in range(0, from.size(), 4):
		var a := from[r + 2]
		var n := from[r + 3]
		var quarter := from[r + 1]
		var box := AABB(Vector3(-16, -.5, -16), Vector3(32, 4, 32)) if quarter < 0 else AABB(Vector3(-16 + quarter % 2 * 16, -.5, -16 + quarter / 2 * 16), Vector3(16, 4, 16))
		runs.append([a, n, _many(_types[from[r]][0], b.slice(a * 16, (a + n) * 16), box, true), RID(), _types[from[r]][1]])
	return [b, runs]


static func _blank(b: PackedFloat32Array, i: int) -> void:
	i *= 16
	for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
		b[i + k] = 0.0


# ---- each frame ----------------------------------------------------------------------------------------
func _process(dt: float) -> void:
	var from := Time.get_ticks_usec()
	# A slow computer draws fewer frames for the same drive, so each of them has to do more.
	var end := from + (12000 if hurry else int(BUDGET * clampf(dt * 60, 1, 4)))
	if maxf(absf(px - origin.x * CHUNK), absf(pz - origin.y * CHUNK)) > SHIFT:
		_move_origin()
	_scan = (_scan + 1) % 6
	if _scan == 0:
		_run(_scan_rings)
	elif _scan == 3:
		_run(_scan_patches)
	_send()
	while Time.get_ticks_usec() < end:
		_run(_flush_server)
		# Removals take turns with new blocks. Behind them they would wait for as long as the player drives, and use up the places.
		_dropped = not _dropped and not _drop.is_empty()
		if _dropped:
			_run(_drop.pop_front())
		elif _todo.is_empty():
			_lock.lock()
			var r: Array = _done.pop_front() if not _done.is_empty() else []
			_lock.unlock()
			if r.is_empty():
				if _drop.is_empty():
					break
				continue
			_out -= 1
			_run(_take.bind(r[0], r[1]))
			_send()
		else:
			_run(_todo.pop_front())
	_flush()
	_check_late()
	stream_ms = (Time.get_ticks_usec() - from) * .001


## Any call from this thread first carries out what the loading thread asked the server for. So that time shows under its own name.
func _flush_server() -> void:
	RenderingServer.instance_set_visible(_far.values()[0][1], true)


func _run(job: Callable) -> void:
	var from := Time.get_ticks_usec()
	job.call()
	var ms := (Time.get_ticks_usec() - from) * .001
	if ms > longest.get(job.get_method(), 0.0):
		longest[job.get_method()] = ms


func _send() -> void:
	while _out < OPEN and not _wish.is_empty():
		var w: Array = _wish.pop_front()
		var job := [w[1], w[2]]
		match w[1]:
			"near":
				if _chunks.has(w[2]) or _chunks.size() >= SLOTS:
					continue
				var c := Chunk.new()
				c.at = w[2]
				c.near = 1
				_chunks[w[2]] = c
			"live":
				var c: Chunk = _chunks.get(w[2])
				if not c or c.near != 2 or c.live != 0:
					continue
				c.live = 1
			"mid":
				if _mid.has(w[2]):
					continue
				_mid[w[2]] = [1]
			"patch":
				var at := Vector2i(w[2].x, w[2].y)
				var c: Chunk = _chunks.get(at)
				if not c or c.near != 2 or _singles.has(w[2]):
					continue
				var p := Patch.new()
				p.chunk = c
				p.q = w[2].z
				p.place = _place(c, p.q)
				_singles[w[2]] = p
				job = ["patch", w[2], int(c.data.patches[p.q]) >> 2, c.gone[p.q].duplicate(), merge]
		_out += 1
		_lock.lock()
		_ask.append(job)
		_lock.unlock()
		_bell.post()


## What is missing and what can go, the most urgent first. What lies ahead counts as nearer.
func _scan_rings() -> void:
	_wish = _wish.filter(func(w): return w[1] == "patch")
	var ci := floori(px / CHUNK)
	var cj := floori(pz / CHUNK)
	for i in range(ci - 4, ci + 5):
		for j in range(cj - 4, cj + 5):
			var key := Vector2i(i, j)
			var gap := _gap(i * CHUNK, j * CHUNK, CHUNK)
			var c: Chunk = _chunks.get(key)
			if gap < NEAR[0] and not c and _index.near.has("%d,%d" % [i, j]):
				_wish.append([_urgency(gap, i, j) * (.5 if gap < LIVE[0] else 1.0), "near", key])
			elif c and gap < LIVE[0] and c.near == 2 and c.live == 0:
				_wish.append([_urgency(gap, i, j) * .5, "live", key])
	for key in _chunks:
		var c: Chunk = _chunks[key]
		var gap := _gap(key.x * CHUNK, key.y * CHUNK, CHUNK)
		if c.near == 2 and gap > NEAR[1]:
			if c.live == 2:
				_end_live(c)
			if c.live == 0:
				c.near = 3
				_hide_mid(key, false)
				_drop.append(_end_near.bind(c))
		elif c.live == 2 and gap > LIVE[1]:
			_end_live(c)
	var tile := CHUNK * 2
	var ti := floori(px / tile)
	var tj := floori(pz / tile)
	for i in range(ti - 5, ti + 6):
		for j in range(tj - 5, tj + 6):
			var key := Vector2i(i, j)
			if not _mid.has(key) and _index.mid.has("%d,%d" % [i, j]):
				var gap := _gap(i * tile, j * tile, tile)
				if gap < MID[0]:
					_wish.append([400 + _urgency(gap, i * 2, j * 2), "mid", key])
	for key in _mid:
		if _mid[key][0] == 2 and _gap(key.x * tile, key.y * tile, tile) > MID[1]:
			var m: Array = _mid[key]
			m[0] = 3
			_hide_far(key, false)
			_drop.append(func():
				_free([m[1], m[2]])
				_mid.erase(key))
	_wish.sort_custom(func(a, b): return a[0] < b[0])


func _urgency(gap: float, i: int, j: int) -> float:
	var to := Vector2((i + .5) * CHUNK - px, (j + .5) * CHUNK - pz)
	return gap - to.normalized().dot(speed) * 6.0


func _scan_patches() -> void:
	_wish = _wish.filter(func(w): return w[1] != "patch")
	var i0 := floori(px / PATCH)
	var j0 := floori(pz / PATCH)
	for a in range(i0 - 4, i0 + 5):
		for b in range(j0 - 4, j0 + 5):
			var gap := _gap(a * PATCH, b * PATCH, PATCH)
			if gap >= SINGLE[0]:
				continue
			var key := Vector3i(a >> 2, b >> 2, (a & 3) + (b & 3) * 4)
			var p: Patch = _singles.get(key)
			if not p:
				_wish.append([gap - 200.0, "patch", key])
			elif p.state == 2 and gap < SOLID[0] and not p.body.is_valid() and p.chunk.live == 2:
				_todo.append(_make_solid.bind(p))
	for key in _singles:
		var p: Patch = _singles[key]
		if p.state != 2:
			continue
		var gap := _gap(key.x * CHUNK + key.z % 4 * PATCH, key.y * CHUNK + key.z / 4 * PATCH, PATCH)
		if gap > SINGLE[1]:
			p.state = 3
			_drop.append(_end_patch.bind(key, p))
		elif gap > SOLID[1] and p.body.is_valid():
			_free_bodies([p.body])
			p.body = RID()
	_wish.sort_custom(func(a, b): return a[0] < b[0])


# ---- putting blocks into the scene ---------------------------------------------------------------------
func _take(job: Array, r: Variant) -> void:
	match job[0]:
		"near":
			var c: Chunk = _chunks[job[1]]
			c.data = r
			c.gone = r.gone
			_todo.append(_add_ground.bind(c))
			_todo.append(_add_many.bind(c))
			for q in range(0, 16, 4):
				_todo.append(_add_carpets.bind(c, q))
			_todo.append(_end_near_load.bind(c))
		"live":
			var c: Chunk = _chunks[job[1]]
			for q in 4:
				_todo.append(_add_solid_ground.bind(c, r, q))
			_todo.append(_add_solids.bind(c, r))
			_todo.append(_add_items.bind(c))
		"mid":
			var m := _instance(r[0], _mats.far, r[1], _corner(job[1] * 2))
			_mid[job[1]] = [2, m, r[0], 0]
			var bits := 0
			for q in 4:
				var c: Chunk = _chunks.get(job[1] * 2 + Vector2i(q % 2, q / 2))
				if c and c.near == 2:
					bits |= 1 << q
			_mid[job[1]][3] = bits
			RenderingServer.instance_geometry_set_shader_parameter(m, "hidden", bits)
			_hide_far(job[1], true)
		"patch":
			var p: Patch = _singles[job[1]]
			p.buffer = r[0]
			p.runs = r[1]
			for k in range(0, p.runs.size(), 8):
				_todo.append(_add_runs.bind(p, k))


func _instance(base: RID, mat: Material, box: AABB, at: Vector3) -> RID:
	var i := RenderingServer.instance_create2(base, _scenario)
	RenderingServer.instance_set_transform(i, Transform3D(Basis.IDENTITY, at))
	RenderingServer.instance_geometry_set_material_override(i, mat.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(i, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_set_custom_aabb(i, box)
	return i


func _add_ground(c: Chunk) -> void:
	c.slot = _slots.pop_back()
	RenderingServer.texture_2d_update(_heights, c.data.height_image, c.slot)
	RenderingServer.texture_2d_update(_kinds, c.data.kind_image, c.slot)
	c.ground = _instance(_grid[0].get_rid(), _mats.ground, AABB(Vector3(0, c.data.low, 0), Vector3(128, c.data.high - c.data.low + .1, 128)), _corner(c.at))
	RenderingServer.instance_geometry_set_shader_parameter(c.ground, "slot", c.slot)
	c.parts.append(c.ground)
	if c.data.has("house_mesh"):
		var h := _instance(c.data.house_mesh, _mats.house, c.data.house_box, _corner(c.at))
		RenderingServer.instance_geometry_set_cast_shadows_setting(h, RenderingServer.SHADOW_CASTING_SETTING_ON)
		c.parts.append(h)
		c.owned.append(c.data.house_mesh)
	if c.data.has("water"):
		var w: PackedFloat32Array = c.data.water       # level, and the corners of the wet part
		var i := _instance(_plane.get_rid(), _mats.water, AABB(Vector3(-.6, -.1, -.6), Vector3(1.2, .2, 1.2)), Vector3.ZERO)
		c.parts.append(i)
		c.places[i] = Transform3D(Basis.from_scale(Vector3(w[3] - w[1], 1, w[4] - w[2])), Vector3((w[1] + w[3]) * .5, w[0], (w[2] + w[4]) * .5))
		RenderingServer.instance_set_transform(i, Transform3D(Basis.IDENTITY, _corner(c.at)) * c.places[i])
	c.data.erase("height_image")
	c.data.erase("kind_image")


func _add_many(c: Chunk) -> void:
	for m in c.data.many:
		var i := _instance(m[0], _mats.trash if m[1] == 0 else m[2][1], c.data.box, _corner(c.at))
		RenderingServer.instance_geometry_set_cast_shadows_setting(i, RenderingServer.SHADOW_CASTING_SETTING_ON)
		if m[1] == 0:
			RenderingServer.instance_geometry_set_lod_bias(i, LOD)
			var slots: PackedInt32Array = m[2][1]
			var buffer: PackedFloat32Array = m[2][2]
			var run := [m[0], buffer, false]
			for n in slots.size():
				c.wrecks[slots[n]] = [run, n]
		else:
			RenderingServer.instance_geometry_set_visibility_range(i, m[2][2], m[2][3], 0, 0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		c.parts.append(i)
		c.owned.append(m[0])
	c.data.erase("many")
	c.data.erase("wrecks")


func _place(c: Chunk, q: int) -> Transform3D:
	var turn := int(c.data.patches[q]) & 3
	var s: PackedFloat32Array = c.data.places
	var b := Basis(Vector3.UP, turn * PI / 2)
	# The patch leans with the ground, but its pieces stay upright.
	for k in 3:
		b[k].y += b[k].x * s[q * 3 + 1] + b[k].z * s[q * 3 + 2]
	return Transform3D(b, Vector3(q % 4 * PATCH + 16, s[q * 3], q / 4 * PATCH + 16))


func _add_carpets(c: Chunk, from: int) -> void:
	for q in range(from, from + 4):
		var p: Dictionary = _patches[int(c.data.patches[q]) >> 2]
		var i := _instance(p.mesh, _mats.carpet, _box(p.carpet.box).grow(.7), Vector3.ZERO)
		var t := _place(c, q)
		t.origin += _corner(c.at)
		RenderingServer.instance_set_transform(i, t)
		c.carpets.append(i)
		if c.data.has("left"):
			_show_left(c, q)


func _end_near_load(c: Chunk) -> void:
	c.near = 2
	_hide_mid(c.at, true)


func _add_solid_ground(c: Chunk, r: Dictionary, q: int) -> void:
	var s := PhysicsServer3D.heightmap_shape_create()
	PhysicsServer3D.shape_set_data(s, {"width": 65, "depth": 65, "heights": r.quarters[q], "min_height": c.data.low, "max_height": c.data.high})
	c.shapes.append(s)
	var body := _solid_body(c)
	PhysicsServer3D.body_add_shape(body, s, Transform3D(Basis.IDENTITY, Vector3(32 + q % 2 * 64, 0, 32 + q / 2 * 64)))
	PhysicsServer3D.body_set_space(body, _space)


func _solid_body(c: Chunk) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, _corner(c.at)))
	c.bodies.append(body)
	return body


func _add_solids(c: Chunk, r: Dictionary) -> void:
	var a: PackedFloat32Array = r.solids
	if a.is_empty() and not r.has("walls"):
		return
	var body := _solid_body(c)
	if r.has("walls"):
		var s := PhysicsServer3D.concave_polygon_shape_create()
		PhysicsServer3D.shape_set_data(s, {"faces": r.walls, "backface_collision": true})
		c.shapes.append(s)
		PhysicsServer3D.body_add_shape(body, s)
	for k in range(0, a.size(), 6):
		var s := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(s, Vector3(a[k + 3], a[k + 4], a[k + 5]) * .5)
		c.shapes.append(s)
		PhysicsServer3D.body_add_shape(body, s, Transform3D(Basis.IDENTITY, Vector3(a[k], a[k + 1], a[k + 2])))
	PhysicsServer3D.body_set_space(body, _space)


## The state of each piece: its toughness. Its place and kind come from the patch, which all copies share.
func _add_items(c: Chunk) -> void:
	c.hp.clear()
	for q in 16:
		var hp := PackedFloat32Array()
		hp.resize(int(_patches[int(c.data.patches[q]) >> 2].n))
		hp.fill(1.0)
		c.hp.append(hp)
	c.live = 2
	RenderingServer.instance_set_base(c.ground, _grid[1].get_rid())


func _add_runs(p: Patch, from: int) -> void:
	var t := p.place
	t.origin += _corner(p.chunk.at)
	for k in range(from, mini(from + 8, p.runs.size())):
		var r: Array = p.runs[k]
		var i := RenderingServer.instance_create2(r[2], _scenario)
		RenderingServer.instance_set_transform(i, t)
		RenderingServer.instance_geometry_set_material_override(i, _mats.trash.get_rid())
		RenderingServer.instance_geometry_set_lod_bias(i, LOD)
		if r[4] <= NO_SHADOW:
			RenderingServer.instance_geometry_set_cast_shadows_setting(i, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		if r[4] <= 2:
			RenderingServer.instance_geometry_set_visibility_range(i, 0, SMALL_END[r[4] - 1], 0, 0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		r[3] = i
	if from + 8 >= p.runs.size():
		p.state = 2


func _make_solid(p: Patch) -> void:
	if p.body.is_valid() or p.state != 2:
		return
	var d: Dictionary = _patches[int(p.chunk.data.patches[p.q]) >> 2]
	var gone: PackedByteArray = p.chunk.gone[p.q]
	p.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(p.body, PhysicsServer3D.BODY_MODE_STATIC)
	p.body_slots.clear()
	for i in range(d.n - 1, -1, -1):
		var t: Array = _types[d.types[i]]
		if i < d.small and t[1] < 4:
			break                    # sorted by kind, and the kinds by tier
		if gone[i >> 3] >> (i & 7) & 1:
			continue
		p.body_slots[i] = PhysicsServer3D.body_get_shape_count(p.body)
		var x := _item(d.buffer, i)
		PhysicsServer3D.body_add_shape(p.body, t[2], p.place * x * Transform3D(Basis.IDENTITY, t[3]))
	PhysicsServer3D.body_set_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, _corner(p.chunk.at)))
	PhysicsServer3D.body_set_space(p.body, _space)


static func _item(b: PackedFloat32Array, i: int) -> Transform3D:
	i *= 16
	return Transform3D(Vector3(b[i], b[i + 4], b[i + 8]), Vector3(b[i + 1], b[i + 5], b[i + 9]), Vector3(b[i + 2], b[i + 6], b[i + 10]), Vector3(b[i + 3], b[i + 7], b[i + 11]))


# ---- and out of it -------------------------------------------------------------------------------------
static func _free(list: Array) -> void:
	for r in list:
		RenderingServer.free_rid(r)


static func _free_bodies(list: Array) -> void:
	for r in list:
		PhysicsServer3D.free_rid(r)


func _end_live(c: Chunk) -> void:
	c.live = 3
	_drop.append(func():
		RenderingServer.instance_set_base(c.ground, _grid[0].get_rid())
		_free_bodies(c.bodies + c.shapes)
		c.bodies.clear()
		c.shapes.clear()
		c.hp.clear()
		c.live = 0)


## Freeing is slow for its size, so it goes in small groups.
func _free_later(list: Array) -> void:
	for k in range(0, list.size(), 4):
		_drop.append(_free.bind(list.slice(k, k + 4)))


func _end_near(c: Chunk) -> void:
	_free([c.ground])
	c.parts.erase(c.ground)
	_slots.append(c.slot)
	_chunks.erase(c.at)
	_free_later(c.parts + c.carpets)
	_free_later(c.owned)


func _end_patch(key: Vector3i, p: Patch) -> void:
	if p.body.is_valid():
		_free_bodies([p.body])
	var list := []
	for r in p.runs:
		list.append_array([r[3], r[2]])
	_free_later(list)
	_singles.erase(key)


func _hide_mid(at: Vector2i, yes: bool) -> void:
	var m: Array = _mid.get(Vector2i(at.x >> 1, at.y >> 1), [0])
	if m[0] == 2:
		_hide(m, 1 << ((at.x & 1) + (at.y & 1) * 2), yes)


func _hide_far(at: Vector2i, yes: bool) -> void:
	var m: Array = _far.get(Vector2i(at.x >> 1, at.y >> 1), [0])
	if m[0] == 2:
		if m.size() < 4:
			m.append(0)
		_hide(m, 1 << ((at.x & 1) + (at.y & 1) * 2), yes)


func _hide(m: Array, bit: int, yes: bool) -> void:
	m[3] = m[3] | bit if yes else m[3] & ~bit
	RenderingServer.instance_geometry_set_shader_parameter(m[1], "hidden", m[3])


## Everything moves by whole chunks in one frame, the camera too.
func _move_origin() -> void:
	var from := Time.get_ticks_usec()
	var to := Vector2i(roundi(px / CHUNK), roundi(pz / CHUNK))
	var by := Vector3((origin.x - to.x) * CHUNK, 0, (origin.y - to.y) * CHUNK)
	origin = to
	for c: Chunk in _chunks.values():
		var t := Transform3D(Basis.IDENTITY, _corner(c.at))
		for r in c.parts:
			RenderingServer.instance_set_transform(r, t * c.places[r] if c.places.has(r) else t)
		for q in c.carpets.size():
			RenderingServer.instance_set_transform(c.carpets[q], t * _place(c, q))
		for b in c.bodies:
			PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	for p: Patch in _singles.values():
		var t := Transform3D(Basis.IDENTITY, _corner(p.chunk.at))
		if p.body.is_valid():
			PhysicsServer3D.body_set_state(p.body, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
		t *= p.place
		for r in p.runs:
			if r[3].is_valid():
				RenderingServer.instance_set_transform(r[3], t)
	for ring in [[_mid, 2], [_far, 4]]:
		for key in ring[0]:
			if ring[0][key].size() > 1:
				RenderingServer.instance_set_transform(ring[0][key][1], Transform3D(Basis.IDENTITY, _corner(key * ring[1])))
	for b in _debris:
		b.position += by
	var cam := get_viewport().get_camera_3d()
	if cam:
		cam.position += by
	shifts += 1
	shift_ms = (Time.get_ticks_usec() - from) * .001


# ---- breaking ------------------------------------------------------------------------------------------
## Up to `most` pieces that are left within r metres, as [chunk, patch, slot].
func reach(x: float, z: float, r: float, most: int) -> Array:
	var out := []
	for a in range(floori((x - r) / PATCH), floori((x + r) / PATCH) + 1):
		for b in range(floori((z - r) / PATCH), floori((z + r) / PATCH) + 1):
			var c: Chunk = _chunks.get(Vector2i(a >> 2, b >> 2))
			if not c or c.live != 2:
				continue
			var q := (a & 3) + (b & 3) * 4
			var d: Dictionary = _patches[int(c.data.patches[q]) >> 2]
			var t := Transform2D(-(int(c.data.patches[q]) & 3) * PI / 2, Vector2.ZERO)
			var at := t.affine_inverse() * Vector2(x - a * PATCH - 16, z - b * PATCH - 16)
			var gone: PackedByteArray = c.gone[q]
			var buffer: PackedFloat32Array = d.buffer
			for v in range(clampi(floori((at.y - r + 16) / 4), 0, 7), clampi(floori((at.y + r + 16) / 4), 0, 7) + 1):
				for u in range(clampi(floori((at.x - r + 16) / 4), 0, 7), clampi(floori((at.x + r + 16) / 4), 0, 7) + 1):
					for k in range(d.starts[v * 8 + u], d.starts[v * 8 + u + 1]):
						var i: int = d.order[k]
						if gone[i >> 3] >> (i & 7) & 1:
							continue
						if Vector2(buffer[i * 16 + 3], buffer[i * 16 + 11]).distance_squared_to(at) < r * r:
							out.append([c, q, i])
							if out.size() == most:
								return out
	return out


func smash(hit: Array, falls: bool) -> void:
	var c: Chunk = hit[0]
	var q: int = hit[1]
	var i: int = hit[2]
	c.gone[q][i >> 3] |= 1 << (i & 7)
	c.hp[q][i] = 0.0
	broken += 1
	var d: Dictionary = _patches[int(c.data.patches[q]) >> 2]
	if not c.data.has("left"):
		c.data.left = {}
	if not c.data.left.has(q):
		c.data.left[q] = _count_left(d, c.gone[q])
	var field := _field(d, i)
	c.data.left[q][field] -= 1
	c.data.left[q][16] |= 1 << field
	var p: Patch = _singles.get(Vector3i(c.at.x, c.at.y, q))
	if i >= d.small:
		var w: Array = c.wrecks.get(q * 1024 + i, [])
		if w:
			_blank_at(w[0][1], w[1])
			w[0][2] = true
			_wrecks_changed[w[0][0]] = w[0]
	elif p and p.state == 2:
		_blank(p.buffer, i)
		p.changed[i] = true
	if p and p.body_slots.has(i) and p.body.is_valid():
		PhysicsServer3D.body_set_shape_disabled(p.body, p.body_slots[i], true)
	_changed[c] = true
	if falls and p:
		var b := _debris[_next_debris]
		_next_debris = (_next_debris + 1) % FALLING
		var t := Transform3D(Basis.IDENTITY, _corner(c.at)) * p.place * _item(d.buffer, i)
		b.freeze = false
		b.visible = true
		b.position = t.origin + Vector3.UP * .5
		b.get_child(1).mesh = _types[d.types[i]][4]
		b.linear_velocity = Vector3(randf_range(-3, 3), randf_range(2, 5), randf_range(-3, 3))


var _changed := {}
var _wrecks_changed := {}


static func _blank_at(b: PackedFloat32Array, i: int) -> void:
	_blank(b, i)


static func _field(d: Dictionary, i: int) -> int:
	var b: PackedFloat32Array = d.buffer
	return clampi(int((b[i * 16 + 3] + 16) / 8), 0, 3) + clampi(int((b[i * 16 + 11] + 16) / 8), 0, 3) * 4


## Pieces left in each field, then the fields to update, then the numbers at the start.
static func _count_left(d: Dictionary, gone: PackedByteArray) -> PackedInt32Array:
	var n := PackedInt32Array()
	n.resize(33)
	for i in d.n:
		var f := _field(d, i)
		n[17 + f] += 1
		if not gone[i >> 3] >> (i & 7) & 1:
			n[f] += 1
	return n


func _show_left(c: Chunk, q: int) -> void:
	if not c.data.left.has(q) or q >= c.carpets.size():
		return
	var n: PackedInt32Array = c.data.left[q]
	for row in 4:
		var v := Vector4()
		for k in 4:
			v[k] = minf(1.0, n[row * 4 + k] / maxf(1.0, n[17 + row * 4 + k] * .5))
		RenderingServer.instance_geometry_set_shader_parameter(c.carpets[q], "left_%d" % row, v)


## Sends this frame's broken pieces to the GPU, one buffer for each kind. A single instance would read the buffer back first.
func _flush() -> void:
	if _changed.is_empty():
		return
	for c: Chunk in _changed:
		if c.near != 2:
			continue
		for q in c.data.left:
			if c.data.left[q][16]:
				c.data.left[q][16] = 0
				_show_left(c, q)
			var p: Patch = _singles.get(Vector3i(c.at.x, c.at.y, q))
			if p and not p.changed.is_empty():
				for r in p.runs:
					for i in p.changed:
						if i >= r[0] and i < r[0] + r[1]:
							RenderingServer.multimesh_set_buffer(r[2], p.buffer.slice(r[0] * 16, (r[0] + r[1]) * 16))
							break
				p.changed.clear()
	for w in _wrecks_changed.values():
		RenderingServer.multimesh_set_buffer(w[0], w[1])
	_changed.clear()
	_wrecks_changed.clear()


# ---- counts --------------------------------------------------------------------------------------------
func _check_late() -> void:
	if not ready_:
		return
	for i in range(floori((px - SAFE) / CHUNK), floori((px + SAFE) / CHUNK) + 1):
		for j in range(floori((pz - SAFE) / CHUNK), floori((pz + SAFE) / CHUNK) + 1):
			var c: Chunk = _chunks.get(Vector2i(i, j))
			if (not c or c.live < 2) and _gap(i * CHUNK, j * CHUNK, CHUNK) < SAFE:
				late[Vector2i(i, j)] = true


## Whether all that the player can touch, and all of the near ring, is there.
func settled() -> bool:
	return _wish.is_empty() and _out == 0 and _todo.is_empty() and _singles.values().all(func(p): return p.state != 1)


func counts() -> Dictionary:
	var r := {"chunks": _chunks.size(), "live": 0, "items": 0, "single": 0}
	for c: Chunk in _chunks.values():
		if c.live == 2:
			r.live += 1
			for hp in c.hp:
				r.items += hp.size()
	for p: Patch in _singles.values():
		r.single += p.buffer.size() / 16
	return r
