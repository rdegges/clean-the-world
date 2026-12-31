class_name CityStream
extends Node3D
## Streams Portland from the bake of tools/map/bake.py: ground, river, houses, bridges and trash, in chunks of 128 m around the
## players. See docs/design/continuous-portland.md for the rings.
##
## Places are metres east (x) and south (z) of the fixed point of the map, also in the scene. At the edge of the map, 7.4 km away, a
## 32 bit number still has steps of half a millimetre.
## One thread reads blocks and prepares them. The main thread puts them into the scene in small jobs, and a clock ends them.
##
## A piece of trash is a slot of a patch, for ever. `states` holds what the players changed, for each chunk, loaded or not.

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
const SLOTS := 96                  ## chunks that the ground textures have room for
const LOD := .25                    ## how early trash gets simpler. Measured on a Steam Machine: .5 costs 2 ms more of the GPU
const NO_SHADOW := 3               ## the largest tier without a shadow
const SMALL_END := [72.0, 112.0]   ## where the two smallest tiers stop
const SIZE := Vector2i(116, 100)   ## chunks
const FIRST := Vector2i(-58, -50)
const EXTENT := Rect2(-7424, -6400, 14848, 12800)
const COARSE := 16.0               ## one height for each 16 m of the whole city, for what is not loaded
const ASPHALT := 6                 ## kinds of ground, the layers of surf_albedo
const DIRT := 12
const GRASS := 13
const SAND := 14
const NONE := 255                  ## no district
const SINK := .07                  ## share of its height that a pile loses in one step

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
	var state: State
	var ground: RID
	var heights: PackedFloat32Array
	var deck: PackedFloat32Array    ## the lowest road above each metre, or empty
	var deck_top: PackedFloat32Array
	var zone: PackedByteArray       ## the district of each patch
	var heart: PackedByteArray      ## and the number of its heart, or 0
	var left: PackedByteArray       ## pieces of trash in each of the 16 x 16 fields, in the order of the patch
	var had: PackedByteArray        ## the same before any player came
	var share := PackedFloat32Array()     ## how high the pile stands in each field right now, 0 to 1. It follows `left`
	var carpets: Array[RID] = []
	var wrecks := {}                ## patch * 1024 + slot -> [multimesh, number, buffer]
	var bodies: Array[RID] = []     ## four quarters of the ground, then the houses
	var shapes: Array[RID] = []

class State:
	var gone := {}                  ## patch -> bits, one for each slot: broken, or never there
	var moved := {}                 ## patch * 1024 + slot -> where it lies now, 12 numbers from the corner of the chunk
	var clean := 0                  ## a bit for each patch that is clean for good
	var packed := PackedByteArray()    ## all of this for the save, empty after a change

class Patch:
	var chunk: Chunk
	var q := 0
	var state := 1                  ## 1 = asked, 2 = in the scene
	var place: Transform3D          ## from the corner of the chunk
	var runs := []                  ## [first, count, multimesh, instance]
	var buffer: PackedFloat32Array
	var floor_: PackedFloat32Array    ## height of the ground below each piece
	var changed := {}
	var sunk := false               ## all of its pieces moved
	var data: Dictionary            ## its form in the bake

signal live_changed(c: Chunk)
signal field_changed(c: Chunk, q: int, field: int)      ## a piece of it is gone
signal sank(c: Chunk, q: int)                            ## its pile is a little lower than in the last frame

var ready_ := false
var hurry := false                  ## behind a loading screen: larger jobs for each frame
var eyes: Array[Vector2] = [Vector2.ZERO]      ## the players
var speeds: Array[Vector2] = [Vector2.ZERO]
var stream_ms := 0.0                ## main-thread time of this frame
var states := {}                    ## Vector2i -> State
var districts := []                 ## from the bake
var heights: PackedFloat32Array     ## of the whole city, see COARSE
var kinds: PackedByteArray
var zones: PackedByteArray          ## the district of each patch of the city
var hearts: PackedByteArray
var late := {}                      ## chunks that were not ready in time
var read_bytes := 0
var longest := {}                   ## job -> its longest time, ms
var route := []

var _file: FileAccess               ## only the thread reads
var ways: PackedByteArray           ## for each 32 m: 0 = closed, 1 = street or bridge, 2 = open ground
var roads: PackedVector2Array       ## places on the main streets and bridges, for trucks
var links: PackedInt32Array         ## pairs of them with a street between
var drawn_map: PackedByteArray      ## the same for each 8 m, for the map: 1 = street, 2 = main street, 3 = bridge, 4 = house
var _index := {}
var _layout := 1
var types := []                    ## [mesh, tier, id, mesh]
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
var _keep := []
var _all := PackedByteArray()       ## a patch without any trash


func setup(folder: String) -> void:
	var f := FileAccess.get_file_as_string(folder.path_join("city.json"))
	var d: Dictionary = JSON.parse_string(f)
	_index = d.index
	_layout = int(d.get("layout", 1))
	route = d.route
	districts = d.districts
	_file = FileAccess.open(folder.path_join("city.bin"), FileAccess.READ)
	_space = get_world_3d().space
	_scenario = get_world_3d().scenario
	_materials()
	for t in d.types:
		var path := "res://assets/models/trash/%s.glb" % t.id
		var mesh := Mats.mesh(path)
		_keep.append(mesh)
		types.append([mesh.get_rid(), int(t.tier), t.id, mesh])
	for e in _index.patches:
		var p: Dictionary = _read(e)
		p.mesh = _mesh(p.carpet)
		p.runs = _merge(p.runs)
		_patches.append(p)
	for k in _index.far:
		var key := _key(k)
		var m := _tile("far", key)
		_far[key] = [2, _instance(m[0], _mats.far, m[1], _corner(key * 4)), m[0]]
	var whole := _read(_index.city)
	heights = whole.height.to_float32_array()
	kinds = whole.kind
	zones = whole.zone
	hearts = whole.heart
	ways = whole.way
	drawn_map = whole.drawn
	roads = whole.roads.to_vector2_array() if whole.roads.size() else PackedVector2Array()
	links = whole.links.to_int32_array()
	_all.resize(128)
	_all.fill(255)
	_thread.start(_work)
	set_process(true)


func _exit_tree() -> void:
	_lock.lock()
	_stop = true
	_lock.unlock()
	_bell.post()
	if _thread.is_started():
		_thread.wait_to_finish()
	# Leaving during a drive can strand deferred frees and finished worker jobs
	# whose meshes have not yet been attached to a chunk.
	while not _drop.is_empty():
		_drop.pop_front().call()
	for result in _done:
		match result[0][0]:
			"near":
				_free_unmounted(result[1])
			"patch":
				for run in result[1][1]:
					_free([run[2]])
			"mid":
				_free([result[1][0]])
	for p: Patch in _singles.values():
		for r in p.runs:
			_free([r[3], r[2]].filter(func(x): return x.is_valid()))
	for c: Chunk in _chunks.values():
		_free_unmounted(c.data)
		_free(c.parts + c.carpets + c.owned)
		_free_bodies(c.bodies + c.shapes)
	for ring in [_mid, _far]:
		for m in ring.values():
			_free(m.slice(1, 3))
	for p in _patches:
		_free([p.mesh])
	_free([_heights, _kinds])


static func _free_unmounted(data: Dictionary) -> void:
	if data.has("house_mesh"):
		_free([data.house_mesh])
	for m in data.get("many", []):
		_free([m[0]])


func _materials() -> void:
	_mats.trash = Mats.surf("trash", {"tex_scale": 1.7, "grime": .85, "mark_color": PackedColorArray(Survey.COLORS)})
	_mats.house = Mats.surf("city_house", {"ivy": .84})
	for k in ["ground", "far", "carpet", "water"]:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/city_%s.gdshader" % k)
		m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
		m.set_shader_parameter("surf_detail", load("res://assets/textures/surf_detail.png"))
		_mats[k] = m
	var flat: Array[Image] = []
	var plain: Array[Image] = []
	for i in SLOTS:
		flat.append(Image.create_empty(129, 129, false, Image.FORMAT_RF))
		plain.append(Image.create_empty(128, 128, false, Image.FORMAT_R8))
	_heights = RenderingServer.texture_2d_layered_create(flat, RenderingServer.TEXTURE_LAYERED_2D_ARRAY)
	_kinds = RenderingServer.texture_2d_layered_create(plain, RenderingServer.TEXTURE_LAYERED_2D_ARRAY)
	RenderingServer.material_set_param(_mats.ground.get_rid(), "heights", _heights)
	RenderingServer.material_set_param(_mats.ground.get_rid(), "kinds", _kinds)
	RenderingServer.material_set_param(_mats.carpet.get_rid(), "heights", _heights)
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


static func _corner(c: Vector2i) -> Vector3:
	return Vector3(c.x * CHUNK, 0, c.y * CHUNK)


static func chunk_of(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CHUNK), floori(z / CHUNK))


## Metres from the nearest player to the nearest edge of a square.
func _gap(x: float, z: float, size: float) -> float:
	var best := INF
	for e in eyes:
		var a := maxf(maxf(x - e.x, e.x - x - size), 0.0)
		var b := maxf(maxf(z - e.y, e.y - z - size), 0.0)
		best = minf(best, a * a + b * b)
	return sqrt(best)


## The squares of a grid that lie around the players, each one once.
func _around(size: float, reach: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for e in eyes:
		var c := Vector2i(floori(e.x / size), floori(e.y / size))
		for i in range(c.x - reach, c.x + reach + 1):
			for j in range(c.y - reach, c.y + reach + 1):
				var k := Vector2i(i, j)
				if eyes.size() == 1 or not seen.has(k):
					seen[k] = true
					out.append(k)
	return out


## A number that is another one when the bake puts trash elsewhere, so that a save does not clear the wrong pieces.
func layout() -> int:
	return _layout


## The state of a chunk. Made when something first changes there.
func state_of(at: Vector2i) -> State:
	if not states.has(at):
		states[at] = State.new()
	return states[at]


# ---- the lay of the land -------------------------------------------------------------------------------
func _coarse(x: float, z: float) -> float:
	var u := clampf((x - EXTENT.position.x) / COARSE - .5, 0, 926.99)
	var v := clampf((z - EXTENT.position.y) / COARSE - .5, 0, 798.99)
	var i := int(v) * 928 + int(u)
	u -= int(u)
	v -= int(v)
	return lerpf(lerpf(heights[i], heights[i + 1], u), lerpf(heights[i + 928], heights[i + 929], u), v)


## Height of the ground. Up to 16 m too coarse where the chunk is not loaded.
func ground(x: float, z: float) -> float:
	var c: Chunk = _chunks.get(chunk_of(x, z))
	if not c or c.heights.is_empty():
		return _coarse(x, z)
	return _sample(c.heights, x - c.at.x * CHUNK, z - c.at.y * CHUNK)


static func _sample(h: PackedFloat32Array, u: float, v: float) -> float:
	var a := mini(int(u), 127)
	var b := mini(int(v), 127)
	var i := b * 129 + a
	u -= a
	v -= b
	return lerpf(lerpf(h[i], h[i + 1], u), lerpf(h[i + 129], h[i + 130], u), v)


## The road of a bridge that something at this height stands on, or -INF. `from` is how high it can step.
func deck(x: float, z: float, from: float) -> float:
	var c: Chunk = _chunks.get(chunk_of(x, z))
	if not c or c.deck.is_empty():
		return -INF
	var i := clampi(roundi(z - c.at.y * CHUNK), 0, 128) * 129 + clampi(roundi(x - c.at.x * CHUNK), 0, 128)
	if c.deck[i] < -900:
		return -INF
	if c.deck_top[i] <= from:
		return _deck_at(c.deck_top, x - c.at.x * CHUNK, z - c.at.y * CHUNK, c.deck_top[i])
	return _deck_at(c.deck, x - c.at.x * CHUNK, z - c.at.y * CHUNK, c.deck[i]) if c.deck[i] <= from else -INF


## Smooth between the values of one road, and flat towards its edge.
static func _deck_at(h: PackedFloat32Array, u: float, v: float, near: float) -> float:
	var a := mini(int(u), 127)
	var b := mini(int(v), 127)
	var i := b * 129 + a
	var q := [h[i], h[i + 1], h[i + 129], h[i + 130]]
	for k in 4:
		if absf(q[k] - near) > 1.0:
			q[k] = near
	return lerpf(lerpf(q[0], q[1], u - a), lerpf(q[2], q[3], u - a), v - b)


func kind(x: float, z: float) -> int:
	var c: Chunk = _chunks.get(chunk_of(x, z))
	if c and c.near >= 2 and c.data.has("layer"):
		return c.data.layer[clampi(int(z - c.at.y * CHUNK), 0, 127) * 128 + clampi(int(x - c.at.x * CHUNK), 0, 127)]
	return kinds[clampi(int((z - EXTENT.position.y) / COARSE), 0, 799) * 928 + clampi(int((x - EXTENT.position.x) / COARSE), 0, 927)]


static func patch_index(x: float, z: float) -> int:
	var i := int((x - EXTENT.position.x) / PATCH)
	var j := int((z - EXTENT.position.y) / PATCH)
	return j * 464 + i if x >= EXTENT.position.x and z >= EXTENT.position.y and i < 464 and j < 400 else -1


func zone_at(x: float, z: float) -> int:
	var i := patch_index(x, z)
	return zones[i] if i >= 0 else NONE


## Height of the trash above the ground.
func pile(x: float, z: float) -> float:
	var c: Chunk = _chunks.get(chunk_of(x, z))
	if not c or c.left.is_empty():
		return 0.0
	x -= c.at.x * CHUNK
	z -= c.at.y * CHUNK
	var q := mini(int(x / PATCH), 3) + mini(int(z / PATCH), 3) * 4
	var turn := int(c.data.patches[q]) & 3
	var p: Dictionary = _patches[int(c.data.patches[q]) >> 2]
	var at := unturn(turn, x - q % 4 * PATCH - 16, z - q / 4 * PATCH - 16)
	var h: PackedFloat32Array = p.pile
	return maxf(0.0, lerpf(-.6, _pile_at(h, at), share_at(c.share, q * 16, at)))


## The same before anybody cleaned here.
func pile_before(x: float, z: float) -> float:
	var c: Chunk = _chunks.get(chunk_of(x, z))
	if not c or c.left.is_empty():
		return 0.0
	x -= c.at.x * CHUNK
	z -= c.at.y * CHUNK
	var q := mini(int(x / PATCH), 3) + mini(int(z / PATCH), 3) * 4
	var p: Dictionary = _patches[int(c.data.patches[q]) >> 2]
	var at := unturn(int(c.data.patches[q]) & 3, x - q % 4 * PATCH - 16, z - q / 4 * PATCH - 16)
	var f := int(clampf((at.x + 16) / 8, 0, 3)) + int(clampf((at.y + 16) / 8, 0, 3)) * 4
	return _pile_at(p.pile, at) * _goal(c.had, p.per, q, f)


## From the axes of the chunk into those of a patch that was turned by a number of quarters.
static func unturn(turn: int, x: float, z: float) -> Vector2:
	match turn:
		1: return Vector2(-z, x)
		2: return Vector2(-x, -z)
		3: return Vector2(z, -x)
	return Vector2(x, z)


static func _pile_at(h: PackedFloat32Array, at: Vector2) -> float:
	var u := clampf(at.x + 16, 0, 31.999)
	var v := clampf(at.y + 16, 0, 31.999)
	var i := int(v) * 33 + int(u)
	u -= int(u)
	v -= int(v)
	return lerpf(lerpf(h[i], h[i + 1], u), lerpf(h[i + 33], h[i + 34], u), v)


## How high the pile of a patch still stands, 0 to 1. `from` is its first field. The same as in city_carpet.gdshader.
static func share_at(s: PackedFloat32Array, from: int, at: Vector2) -> float:
	var u := clampf((at.x + 16) / 8 - .5, 0, 3)
	var v := clampf((at.y + 16) / 8 - .5, 0, 3)
	var a := mini(int(u), 2)
	var b := mini(int(v), 2)
	u -= a
	v -= b
	var i := from + b * 4 + a
	return lerpf(lerpf(s[i], s[i + 1], u), lerpf(s[i + 4], s[i + 5], u), v)


## Where the pile of a field comes to rest. It starts to sink once half of its trash is gone.
static func _goal(left: PackedByteArray, per: PackedByteArray, q: int, field: int) -> float:
	return minf(1.0, left[q * 16 + field] / maxf(1.0, per[field] * .5))


## The middle of a field in the city.
func field_centre(c: Chunk, q: int, field: int) -> Vector2:
	var turn := int(c.data.patches[q]) & 3
	var at := unturn((4 - turn) & 3, field % 4 * 8.0 - 12, field / 4 * 8.0 - 12)
	return Vector2(c.at) * CHUNK + Vector2(q % 4, q / 4) * PATCH + Vector2(16, 16) + at


## How much of the trash of a square of 16 m is gone, 0 to 1.
func cleared(middle: Vector2) -> float:
	var c: Chunk = _chunks.get(chunk_of(middle.x, middle.y))
	if not c or c.left.is_empty():
		return 0.0
	var x := middle.x - c.at.x * CHUNK
	var z := middle.y - c.at.y * CHUNK
	var q := int(x / PATCH) + int(z / PATCH) * 4
	var turn := int(c.data.patches[q]) & 3
	var had := 0
	var left := 0
	for k in 4:
		var at := unturn(turn, x - q % 4 * PATCH - 16 + (k % 2) * 8 - 4, z - q / 4 * PATCH - 16 + (k / 2) * 8 - 4)
		var f := q * 16 + int((at.x + 16) / 8) + int((at.y + 16) / 8) * 4
		had += c.had[f]
		left += c.left[f]
	return 1.0 - left / maxf(1.0, had)


func chunk_at(x: float, z: float) -> Chunk:
	return _chunks.get(chunk_of(x, z))


## The patch around a place, as [chunk x, chunk z, patch].
static func patch_key(x: float, z: float) -> Vector3i:
	var i := floori(x / PATCH)
	var j := floori(z / PATCH)
	return Vector3i(i >> 2, j >> 2, (i & 3) + (j & 3) * 4)


func form(c: Chunk, q: int) -> Dictionary:
	return _patches[int(c.data.patches[q]) >> 2]


## Is this patch drawn piece by piece?
func drawn(key: Vector3i) -> bool:
	var p: Patch = _singles.get(key)
	return p != null and p.state == 2


func ground_material() -> ShaderMaterial:
	return _mats.ground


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
			"live": r = _make_live(job[1], job[2])
			"mid": r = _tile("mid", job[1])
			"patch": r = _make_patch(job[2], job[3], job[4], job[5], job[6], job[7])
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
	d.heights = d.ground.to_float32_array()
	d.height_image = Image.create_from_data(129, 129, false, Image.FORMAT_RF, d.ground)
	d.kind_image = Image.create_from_data(128, 128, false, Image.FORMAT_R8, d.layer)
	if d.has("houses"):
		d.house_box = _box(d.houses.box)
		d.house_mesh = _mesh(d.houses)
		d.erase("houses")
	var box := AABB(Vector3(-4, d.low - 3, -4), Vector3(136, d.high - d.low + 16, 136))
	d.many = []
	for w in d.wrecks:
		d.many.append([_many(types[int(w[0])][0], w[2], box, true), 0, w])
	for kind in 2:
		var rows: PackedFloat32Array = d.trees[kind]
		if rows.is_empty():
			continue
		for level in _trees[kind]:
			d.many.append([_many(level[0].get_rid(), rows, box, false), 1, level])
	d.box = box
	return d


## The physics engine needs 3 ms to take in the ground of a whole chunk. So each quarter is a job of its own.
func _make_live(at: Vector2i, heights_: PackedFloat32Array) -> Dictionary:
	var d := _read(_index.live["%d,%d" % [at.x, at.y]])
	d.quarters = []
	for q in 4:
		var h := PackedFloat32Array()
		for z in 65:
			var from: int = (z + q / 2 * 64) * 129 + q % 2 * 64
			h.append_array(heights_.slice(from, from + 65))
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


## gone: what is not drawn. share: how high its pile stands. moved: slot -> its new place, 12 numbers in the axes of the patch.
func _make_patch(name_: int, gone: PackedByteArray, share: PackedFloat32Array, moved: Dictionary, land: PackedFloat32Array, place: Transform3D) -> Array:
	var p: Dictionary = _patches[name_]
	var b: PackedFloat32Array = p.buffer.duplicate()
	for i in p.small:
		if gone[i >> 3] >> (i & 7) & 1:
			_blank(b, i)
		elif moved.has(i):
			_set_place(b, i, moved[i])
	var floor_ := floors(p, land, place)
	sink(b, p.buffer, floor_, share, p.small, moved)
	var low := INF
	var high := -INF
	for y in floor_:
		low = minf(low, y)
		high = maxf(high, y)
	var box := AABB(Vector3(-18, low - 2, -18), Vector3(36, high - low + 12, 36))
	var runs := []
	var from: PackedInt32Array = p.runs
	for r in range(0, from.size(), 4):
		var a := from[r + 2]
		var n := from[r + 3]
		runs.append([a, n, _many(types[from[r]][0], b.slice(a * 16, (a + n) * 16), box, true), RID(), types[from[r]][1]])
	return [b, runs, floor_]


## Height of the ground below each piece of a patch.
static func floors(p: Dictionary, land: PackedFloat32Array, place: Transform3D) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(p.n)
	var b: PackedFloat32Array = p.buffer
	for i in p.n:
		var at := place * Vector3(b[i * 16 + 3], 0, b[i * 16 + 11])
		out[i] = _sample(land, clampf(at.x, 0, 128), clampf(at.z, 0, 128))
	return out


## Lowers the pieces that lie on a pile together with it.
static func sink(b: PackedFloat32Array, whole: PackedFloat32Array, floor_: PackedFloat32Array, share: PackedFloat32Array, count: int, moved: Dictionary) -> void:
	var full := share.count(1.0) == 16
	for i in count:
		if not moved.has(i):
			b[i * 16 + 7] = floor_[i] + whole[i * 16 + 7] * (1.0 if full else share_at(share, 0, Vector2(whole[i * 16 + 3], whole[i * 16 + 11])))


static func _set_place(b: PackedFloat32Array, i: int, x: PackedFloat32Array) -> void:
	for k in 12:
		b[i * 16 + k] = x[k]


static func _blank(b: PackedFloat32Array, i: int) -> void:
	i *= 16
	for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
		b[i + k] = 0.0


# ---- each frame ----------------------------------------------------------------------------------------
func _process(dt: float) -> void:
	var from := Time.get_ticks_usec()
	# A slow computer draws fewer frames for the same drive, so each of them has to do more.
	var end := from + (12000 if hurry else int(BUDGET * clampf(dt * 60, 1, 4)))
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
	_sink_one()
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
				job.append(c.heights)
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
				if c.state and c.state.clean >> p.q & 1:
					p.state = 2          # nothing to draw
					continue
				var moved := {}
				if c.state:
					var back := p.place.affine_inverse()
					for k in c.state.moved:
						if k >> 10 == p.q:
							moved[k & 1023] = _numbers(back * _transform(c.state.moved[k]))
				p.data = _patches[int(c.data.patches[p.q]) >> 2]
				job = ["patch", w[2], int(c.data.patches[p.q]) >> 2, c.gone[p.q].duplicate(), c.share.slice(p.q * 16, p.q * 16 + 16), moved, c.heights, p.place]
		_out += 1
		_lock.lock()
		_ask.append(job)
		_lock.unlock()
		_bell.post()


## What is missing and what can go, the most urgent first. What lies ahead counts as nearer.
func _scan_rings() -> void:
	_wish = _wish.filter(func(w): return w[1] == "patch")
	for key in _around(CHUNK, 4):
		var gap := _gap(key.x * CHUNK, key.y * CHUNK, CHUNK)
		var c: Chunk = _chunks.get(key)
		if gap < NEAR[0] and not c and _index.near.has("%d,%d" % [key.x, key.y]):
			_wish.append([_urgency(gap, key.x, key.y) * (.5 if gap < LIVE[0] else 1.0), "near", key])
		elif c and gap < LIVE[0] and c.near == 2 and c.live == 0:
			_wish.append([_urgency(gap, key.x, key.y) * .5, "live", key])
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
	for key in _around(tile, 5):
		if not _mid.has(key) and _index.mid.has("%d,%d" % [key.x, key.y]):
			var gap := _gap(key.x * tile, key.y * tile, tile)
			if gap < MID[0]:
				_wish.append([400 + _urgency(gap, key.x * 2, key.y * 2), "mid", key])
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
	var most := 0.0
	for k in eyes.size():
		most = maxf(most, (Vector2((i + .5) * CHUNK, (j + .5) * CHUNK) - eyes[k]).normalized().dot(speeds[k]))
	return gap - most * 6.0


func _scan_patches() -> void:
	_wish = _wish.filter(func(w): return w[1] != "patch")
	for at in _around(PATCH, 4):
		var gap := _gap(at.x * PATCH, at.y * PATCH, PATCH)
		if gap >= SINGLE[0]:
			continue
		var key := Vector3i(at.x >> 2, at.y >> 2, (at.x & 3) + (at.y & 3) * 4)
		if not _singles.has(key):
			_wish.append([gap - 200.0, "patch", key])
	for key in _singles:
		var p: Patch = _singles[key]
		if p.state == 2 and _gap(key.x * CHUNK + key.z % 4 * PATCH, key.y * CHUNK + key.z / 4 * PATCH, PATCH) > SINGLE[1]:
			p.state = 3
			_drop.append(_end_patch.bind(key, p))
	_wish.sort_custom(func(a, b): return a[0] < b[0])


# ---- putting blocks into the scene ---------------------------------------------------------------------
func _take(job: Array, r: Variant) -> void:
	match job[0]:
		"near":
			var c: Chunk = _chunks[job[1]]
			_receive(c, r)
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
			_todo.append(_end_live_load.bind(c))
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
			p.floor_ = r[2]
			var now := p.chunk.share.slice(p.q * 16, p.q * 16 + 16)
			if now != job[4]:      # its pile came down in the meantime
				sink(p.buffer, _patches[job[2]].buffer, p.floor_, now, _patches[job[2]].small, job[5])
				p.sunk = true
				_changed[job[1]] = p.chunk
			if p.runs.is_empty():
				p.state = 2
			for k in range(0, p.runs.size(), 8):
				_todo.append(_add_runs.bind(p, k))


## Joins a chunk from the bake with what the players did there.
func _receive(c: Chunk, r: Dictionary) -> void:
	c.data = r
	c.heights = r.heights
	c.gone = r.gone
	c.left = r.left
	c.had = r.left.duplicate()
	c.zone = r.zone
	c.heart = r.heart
	c.deck = r.deck.to_float32_array() if r.has("deck") else PackedFloat32Array()
	c.deck_top = r.deck_top.to_float32_array() if r.has("deck") else PackedFloat32Array()
	for k in ["heights", "ground", "gone", "left", "zone", "heart", "deck", "deck_top"]:
		r.erase(k)
	c.state = states.get(c.at)
	if c.state:
		_apply_state(c, r)
	c.share.resize(256)
	for q in 16:
		var per: PackedByteArray = _patches[int(r.patches[q]) >> 2].per
		for f in 16:
			c.share[q * 16 + f] = _goal(c.left, per, q, f)
	for w in r.wrecks:
		var full := PackedFloat32Array()
		for n in w[1].size():
			full.append(w[2][n * 16 + 7])
		w.append(full)
		for n in w[1].size():
			if not (c.state and c.state.moved.has(w[1][n])):
				w[2][n * 16 + 7] = _wreck_height(c, w[1][n], full[n])


## A large piece sinks with the pile too.
func _wreck_height(c: Chunk, id: int, full: float) -> float:
	var b: PackedFloat32Array = _patches[int(c.data.patches[id >> 10]) >> 2].buffer
	var i := (id & 1023) * 16
	return full - b[i + 7] * (1.0 - share_at(c.share, id >> 10 << 4, Vector2(b[i + 3], b[i + 11])))


func _apply_state(c: Chunk, r: Dictionary) -> void:
	for q in 16:
		if c.state.clean >> q & 1:
			c.gone[q] = _all
			for f in 16:
				c.left[q * 16 + f] = 0
		elif c.state.gone.has(q):
			c.gone[q] = c.state.gone[q]
			var p: Dictionary = _patches[int(r.patches[q]) >> 2]
			for f in 16:
				c.left[q * 16 + f] = 0
			for i in p.n:
				if not c.gone[q][i >> 3] >> (i & 7) & 1:
					c.left[q * 16 + field_of(p, i)] += 1
	for w in r.wrecks:
		var slots: PackedInt32Array = w[1]
		for n in slots.size():
			var q := slots[n] >> 10
			var i := slots[n] & 1023
			if c.gone[q][i >> 3] >> (i & 7) & 1:
				_blank(w[2], n)
			elif c.state.moved.has(slots[n]):
				_set_place(w[2], n, c.state.moved[slots[n]])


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
		c.data.erase("house_mesh")
	if c.data.has("water"):
		var all: PackedFloat32Array = c.data.water       # level, and the corners of the wet part
		for k in range(0, all.size(), 5):
			var w := all.slice(k, k + 5)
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
			var run := [m[0], buffer, m[2][3]]
			for n in slots.size():
				c.wrecks[slots[n]] = [run, n]
		else:
			RenderingServer.instance_geometry_set_visibility_range(i, m[2][2], m[2][3], 0, 0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
		c.parts.append(i)
		c.owned.append(m[0])
	c.data.erase("many")
	c.data.erase("wrecks")


## From the axes of a patch to those of its chunk. Heights are the same in both.
static func _place(c: Chunk, q: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, (int(c.data.patches[q]) & 3) * PI / 2), Vector3(q % 4 * PATCH + 16, 0, q / 4 * PATCH + 16))


func _add_carpets(c: Chunk, from: int) -> void:
	for q in range(from, from + 4):
		var p: Dictionary = _patches[int(c.data.patches[q]) >> 2]
		var i := _instance(p.mesh, _mats.carpet, AABB(Vector3(-16, c.data.low - 1, -16), Vector3(32, c.data.high - c.data.low + 5, 32)), Vector3.ZERO)
		RenderingServer.instance_geometry_set_shader_parameter(i, "slot", c.slot)
		RenderingServer.instance_geometry_set_shader_parameter(i, "middle", Vector2(q % 4 * PATCH + 16, q / 4 * PATCH + 16))
		var t := _place(c, q)
		t.origin += _corner(c.at)
		RenderingServer.instance_set_transform(i, t)
		c.carpets.append(i)
		_show_left(c, q)


func _end_near_load(c: Chunk) -> void:
	c.near = 2
	_hide_mid(c.at, true)


func _add_solid_ground(c: Chunk, r: Dictionary, q: int) -> void:
	var s := PhysicsServer3D.heightmap_shape_create()
	PhysicsServer3D.shape_set_data(s, {"width": 65, "depth": 65, "heights": r.quarters[q], "min_height": c.data.low, "max_height": c.data.high})
	c.shapes.append(s)
	var body := _solid_body(c)
	PhysicsServer3D.body_set_collision_layer(body, TrashBodies.LAND)
	PhysicsServer3D.body_add_shape(body, s, Transform3D(Basis.IDENTITY, Vector3(32 + q % 2 * 64, 0, 32 + q / 2 * 64)))
	PhysicsServer3D.body_set_space(body, _space)


func _solid_body(c: Chunk) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, _corner(c.at)))
	c.bodies.append(body)
	return body


func _add_solids(c: Chunk, r: Dictionary) -> void:
	if not r.has("walls"):
		return
	var body := _solid_body(c)
	var s := PhysicsServer3D.concave_polygon_shape_create()
	PhysicsServer3D.shape_set_data(s, {"faces": r.walls, "backface_collision": true})
	c.shapes.append(s)
	PhysicsServer3D.body_add_shape(body, s)
	PhysicsServer3D.body_set_space(body, _space)


func _end_live_load(c: Chunk) -> void:
	c.live = 2
	RenderingServer.instance_set_base(c.ground, _grid[1].get_rid())
	live_changed.emit(c)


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
	live_changed.emit(c)
	_drop.append(func():
		RenderingServer.instance_set_base(c.ground, _grid[0].get_rid())
		_free_bodies(c.bodies + c.shapes)
		c.bodies.clear()
		c.shapes.clear()
		c.live = 0)


## Freeing is slow for its size, so it goes in small groups.
func _free_later(list: Array) -> void:
	for k in range(0, list.size(), 4):
		_drop.append(_free.bind(list.slice(k, k + 4)))


func _end_near(c: Chunk) -> void:
	# A job can leave moving wrecks behind when a player jumps to another site.
	# Discard their pending uploads before the server releases these buffers.
	for rid in c.owned:
		_wrecks_changed.erase(rid)
	c.wrecks.clear()
	_free([c.ground])
	c.parts.erase(c.ground)
	_slots.append(c.slot)
	_chunks.erase(c.at)
	_free_later(c.parts + c.carpets)
	_free_later(c.owned)


func _end_patch(key: Vector3i, p: Patch) -> void:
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


# ---- breaking ------------------------------------------------------------------------------------------
## Slot i of patch q is broken: it is gone, now and in the save.
func remove(c: Chunk, q: int, i: int) -> void:
	if c.gone[q][i >> 3] >> (i & 7) & 1:
		return
	if not c.state:
		c.state = state_of(c.at)
	c.gone[q][i >> 3] |= 1 << (i & 7)
	c.state.packed.clear()
	c.state.gone[q] = c.gone[q]
	c.state.moved.erase(q * 1024 + i)
	hide_piece(c, q, i)
	var field := field_of(_patches[int(c.data.patches[q]) >> 2], i)
	c.left[q * 16 + field] = maxi(0, c.left[q * 16 + field] - 1)
	_sinking[Vector3i(c.at.x, c.at.y, q)] = c
	field_changed.emit(c, q, field)


## No longer draws a piece. Something else does it while it moves or shakes.
func hide_piece(c: Chunk, q: int, i: int) -> void:
	_redraw(c, q, i, func(b: PackedFloat32Array, n: int): _blank(b, n))


## Draws a piece again, at a place in the scene.
func show_piece(c: Chunk, q: int, i: int, x: Transform3D, look: Color) -> void:
	var at := Transform3D(Basis.IDENTITY, -_corner(c.at)) * x
	if i < _patches[int(c.data.patches[q]) >> 2].small:
		at = _place(c, q).affine_inverse() * at
	var n := _numbers(at)
	_redraw(c, q, i, func(b: PackedFloat32Array, k: int):
		_set_place(b, k, n)
		b[k * 16 + 12] = look.r
		b[k * 16 + 14] = look.b)


func _redraw(c: Chunk, q: int, i: int, change: Callable) -> void:
	var w: Array = c.wrecks.get(q * 1024 + i, [])
	if w:
		change.call(w[0][1], w[1])
		_wrecks_changed[w[0][0]] = w[0]
		return
	var p: Patch = _singles.get(Vector3i(c.at.x, c.at.y, q))
	if p and p.state == 2 and not p.buffer.is_empty():
		change.call(p.buffer, i)
		p.changed[i] = true
		_changed[Vector3i(c.at.x, c.at.y, q)] = c


## Remembers where a piece lies now.
func move(c: Chunk, q: int, i: int, x: Transform3D) -> void:
	if not c.state:
		c.state = state_of(c.at)
	c.state.packed.clear()
	c.state.moved[q * 1024 + i] = _numbers(Transform3D(Basis.IDENTITY, -_corner(c.at)) * x)


## A patch is clean for good. Nothing of it needs to be saved any more.
func clean(at: Vector2i, bits: int) -> void:
	var s := state_of(at)
	if s.clean & bits == bits:
		return
	s.clean |= bits
	s.packed.clear()
	for q in 16:
		if bits >> q & 1:
			s.gone.erase(q)
	for k in s.moved.keys():
		if bits >> (k >> 10) & 1:
			s.moved.erase(k)
	var c: Chunk = _chunks.get(at)
	if not c or c.gone.is_empty():
		return
	c.state = s
	for q in 16:
		if not bits >> q & 1:
			continue
		c.gone[q] = _all
		for f in 16:
			c.left[q * 16 + f] = 0
		for k in c.wrecks:
			if k >> 10 == q:
				hide_piece(c, q, k & 1023)
		var p: Patch = _singles.get(Vector3i(at.x, at.y, q))
		if p and p.state == 2:
			for r in p.runs:
				if r[3].is_valid():
					RenderingServer.instance_set_visible(r[3], false)
		_sinking[Vector3i(at.x, at.y, q)] = c


static func _numbers(x: Transform3D) -> PackedFloat32Array:
	var b := x.basis
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, x.origin.x, b.x.y, b.y.y, b.z.y, x.origin.y, b.x.z, b.y.z, b.z.z, x.origin.z])


static func _transform(n: PackedFloat32Array) -> Transform3D:
	return Transform3D(Vector3(n[0], n[4], n[8]), Vector3(n[1], n[5], n[9]), Vector3(n[2], n[6], n[10]), Vector3(n[3], n[7], n[11]))


var _sinking := {}
var _changed := {}
var _wrecks_changed := {}


static func field_of(p: Dictionary, i: int) -> int:
	var b: PackedFloat32Array = p.buffer
	return clampi(int((b[i * 16 + 3] + 16) / 8), 0, 3) + clampi(int((b[i * 16 + 11] + 16) / 8), 0, 3) * 4


func _show_left(c: Chunk, q: int) -> void:
	if q >= c.carpets.size():
		return
	for row in 4:
		var i := q * 16 + row * 4
		RenderingServer.instance_geometry_set_shader_parameter(c.carpets[q], "left_%d" % row, Vector4(c.share[i], c.share[i + 1], c.share[i + 2], c.share[i + 3]))


## Lets one pile come down by a step, with all that lies on it. One for each frame, because it touches every piece.
func _sink_one() -> void:
	if _sinking.is_empty():
		return
	var key: Vector3i = _sinking.keys()[0]
	var c: Chunk = _sinking[key]
	_sinking.erase(key)
	if c.near != 2 or _chunks.get(c.at) != c:
		return
	var q := key.z
	var p: Dictionary = _patches[int(c.data.patches[q]) >> 2]
	var lower := false
	var more := false
	for f in 16:
		var goal := _goal(c.left, p.per, q, f)
		var now := c.share[q * 16 + f]
		if goal < now:
			lower = true
			c.share[q * 16 + f] = maxf(goal, now - SINK)
			more = more or goal < now - SINK
	if not lower:
		return
	if more:
		_sinking[key] = c
	var moved := {}
	if c.state:
		for k in c.state.moved:
			if k >> 10 == q:
				moved[k & 1023] = true
	var single: Patch = _singles.get(key)
	if single and single.state == 2 and not single.buffer.is_empty():
		sink(single.buffer, p.buffer, single.floor_, c.share.slice(q * 16, q * 16 + 16), p.small, moved)
		single.sunk = true
	for i in range(p.small, p.n):
		var w: Array = c.wrecks.get(q * 1024 + i, [])
		if w and not moved.has(i):
			w[0][1][w[1] * 16 + 7] = _wreck_height(c, q * 1024 + i, w[0][2][w[1]])
			_wrecks_changed[w[0][0]] = w[0]
	_changed[key] = c
	sank.emit(c, q)


## Sends this frame's broken pieces to the GPU, one buffer for each kind. A single instance would read the buffer back first.
func _flush() -> void:
	if _changed.is_empty() and _wrecks_changed.is_empty():
		return
	for key: Vector3i in _changed:
		var c: Chunk = _changed[key]
		if c.near != 2:
			continue
		_show_left(c, key.z)
		var p: Patch = _singles.get(key)
		if p and p.sunk:
			for r in p.runs:
				RenderingServer.multimesh_set_buffer(r[2], p.buffer.slice(r[0] * 16, (r[0] + r[1]) * 16))
			p.sunk = false
			p.changed.clear()
		elif p and not p.changed.is_empty():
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
	for e in eyes:
		for i in range(floori((e.x - SAFE) / CHUNK), floori((e.x + SAFE) / CHUNK) + 1):
			for j in range(floori((e.y - SAFE) / CHUNK), floori((e.y + SAFE) / CHUNK) + 1):
				var c: Chunk = _chunks.get(Vector2i(i, j))
				if (not c or c.live < 2) and _index.near.has("%d,%d" % [i, j]) and _gap(i * CHUNK, j * CHUNK, CHUNK) < SAFE:
					late[Vector2i(i, j)] = true


## Whether all that the player can touch, and all of the near ring, is there.
func settled() -> bool:
	return _wish.is_empty() and _out == 0 and _todo.is_empty() and _singles.values().all(func(p): return p.state != 1)


func counts() -> Dictionary:
	var r := {"chunks": _chunks.size(), "live": 0, "items": 0, "single": 0}
	for c: Chunk in _chunks.values():
		if c.live == 2:
			r.live += 1
			for q in 16:
				r.items += int(_patches[int(c.data.patches[q]) >> 2].n)
	for p: Patch in _singles.values():
		r.single += p.buffer.size() / 16
	return r
