class_name MetroFlora
extends Flora
## Grass and small plants of the streamed city, in tiles of 16 m around the players. A thread works a tile out, and only where the
## ground has begun to heal. The same tile always gets the same plants.

const LOAD := 62.0                     ## metres to the nearest edge of a tile
const DROP := 78.0
const DENSITY := .42
const WAKE := 26                       ## healing of a square, 0 to 255, from which its grass can show
const FLOWERS: PackedStringArray = ["flowers_wild", "fern", "shrub", "flowers_poppy"]

var metro: MetroWorld
var _tiles := {}                       ## Vector2i -> {"task", "out", "nodes", "leaves"}, or {} where nothing grows
var _tick := 0


func setup(w: MetroWorld) -> void:
	world = w
	metro = w
	_patches = FastNoiseLite.new()
	_patches.seed = 11
	_patches.frequency = .055
	_patches.fractal_octaves = 2
	for ring in 3:      # not in the middle of play
		_grass_mesh(ring, GRASS_RINGS[ring][2])
	for k in FLOWERS:
		_leaf_mesh(k + "_1", false)


func update_growth_visibility(_heal: PackedByteArray) -> void:
	pass


func apply_quality(quality: int) -> void:
	super(quality)


func _exit_tree() -> void:
	for t: Dictionary in _tiles.values():
		if t.get("task", -1) >= 0:
			WorkerThreadPool.wait_for_task_completion(t.task)


func _process(_dt: float) -> void:
	_tick += 1
	if _tick % 12 == 0:
		_scan()
		return
	for key: Vector2i in _tiles:
		var t: Dictionary = _tiles[key]
		if t.get("task", -1) >= 0 and WorkerThreadPool.is_task_completed(t.task):
			WorkerThreadPool.wait_for_task_completion(t.task)
			t.task = -1
			_plant(key, t)
			return


func _scan() -> void:
	var s := metro.stream
	for key in s._around(GRASS_CHUNK, 4):
		if _tiles.has(key) or s._gap(key.x * GRASS_CHUNK, key.y * GRASS_CHUNK, GRASS_CHUNK) > LOAD:
			continue
		var mid := (Vector2(key) + Vector2(.5, .5)) * GRASS_CHUNK
		var i := metro._cell(mid.x, mid.y)
		var c := s.chunk_at(mid.x, mid.y)
		if i < 0 or metro._bytes[i] < WAKE or c == null or c.near != 2:
			continue
		var t := {"task": -1, "out": [], "nodes": []}
		_tiles[key] = t
		t.task = WorkerThreadPool.add_task(_grow.bind(key, c.heights, c.data.layer, c.data.built, t.out), false, "grass")
	for key: Vector2i in _tiles.keys():
		var t: Dictionary = _tiles[key]
		if t.task < 0 and s._gap(key.x * GRASS_CHUNK, key.y * GRASS_CHUNK, GRASS_CHUNK) > DROP:
			for n: Node in t.nodes:
				for ring in _grass_batches:
					ring.erase(n)
				n.queue_free()
			_tiles.erase(key)


## In a thread. The clumps of a tile in three rings, and the places of its flowers.
func _grow(key: Vector2i, heights: PackedFloat32Array, layer: PackedByteArray, built: PackedByteArray, out: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var x0 := posmod(key.x, 8) * 16
	var z0 := posmod(key.y, 8) * 16
	var corner := Vector2(key) * GRASS_CHUNK - Vector2(x0, z0)
	var centre := Vector3(x0 + 8.0, heights[(z0 + 8) * 129 + x0 + 8], z0 + 8.0)
	var rings: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	var flowers := []
	for k in int(GRASS_CHUNK * GRASS_CHUNK * GRASS_CLUMPS * DENSITY):
		var x := x0 + fposmod(.7548777 * k + rng.randf() * .02, 1.0) * GRASS_CHUNK
		var z := z0 + fposmod(.5698403 * k + rng.randf() * .02, 1.0) * GRASS_CHUNK
		var cell := mini(int(z), 127) * 128 + mini(int(x), 127)
		var kind := layer[cell]
		if kind != CityStream.GRASS and kind != CityStream.DIRT or built[cell >> 3] >> (cell & 7) & 1:
			continue
		var y := CityStream._sample(heights, x, z)
		var chance := rng.randf()
		if chance < .012:
			flowers.append([FLOWERS[0 if chance < .005 else 1 if chance < .008 else 3 if chance < .011 else 2], Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(.8, 1.3)), Vector3(corner.x + x, y, corner.y + z))])
		var pick := rng.randf()
		var ring := 0 if pick < GRASS_RINGS[0][0] else (1 if pick < GRASS_RINGS[0][0] + GRASS_RINGS[1][0] else 2)
		var yaw := rng.randf() * TAU
		var size := rng.randf_range(.75, 1.2)
		var c := cos(yaw) * size
		var s := sin(yaw) * size
		rings[ring].append_array([c, 0, s, x - centre.x, 0, size, 0, y - centre.y, -s, 0, c, z - centre.z, rng.randf(), rng.randf(), clampf(_patches.get_noise_2d(corner.x + x, corner.y + z) * .9 + .5, 0, 1), 0])
	out.append_array([rings, flowers, centre + Vector3(corner.x, 0, corner.y)])


func _plant(key: Vector2i, t: Dictionary) -> void:
	var rings: Array = t.out[0]
	var q := int(Game.settings.quality)
	for i in 3:
		if rings[i].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _grass_mesh(absi(key.x * 3 + key.y + i) % 3, GRASS_RINGS[i][2])
		mm.instance_count = rings[i].size() / 16
		mm.buffer = rings[i]
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = t.out[2]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var end := float(GRASS_RINGS[i][1]) * (float([.48, .68, .88, 1.0][q]) if i == 0 else float([.70, .86, 1.0, 1.0][q]))
		node.material_override = _grass_material(i, end)
		node.visibility_range_end = end + GRASS_CHUNK * .72
		_grass_batches[i].append(node)
		t.nodes.append(node)
		add_child(node)
	var kinds := {}
	for f in t.out[1]:
		kinds.get_or_add(f[0], []).append(f[1])
	for k: String in kinds:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _leaf_mesh(k + "_1", false)
		mm.instance_count = kinds[k].size()
		for i in kinds[k].size():
			var x: Transform3D = kinds[k][i]
			var h := absi(hash(x.origin.snapped(Vector3.ONE * .01)))
			x.origin -= t.out[2]
			mm.set_instance_transform(i, x)
			mm.set_instance_custom_data(i, Color(((h / 997) % 100) / 100.0 * .24 - .12, 0, (h % 997) / 997.0, 0))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = leaf_material(1.0, 52.0)
		node.position = t.out[2]
		node.visibility_range_end = 62.0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t.nodes.append(node)
		add_child(node)
	t.out.clear()
