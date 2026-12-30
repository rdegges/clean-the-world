class_name Flora
extends Node3D
## Every plant in a city. Queue with add_tree / add_plant / scatter_grass, then call commit() once.
## Everything reacts to the heal map in its shader: grass batches wake when the map changes.

const DIR := "res://assets/models/flora/"
const TREES: PackedStringArray = ["douglas_fir", "cherry", "palm_fan", "palm_coconut", "cypress", "elm", "banyan"]
const PLANTS: PackedStringArray = ["shrub", "fern", "reeds", "flowers_wild", "flowers_poppy", "ivy_patch", "lily_pads", "hydrangea"]
const VARIANTS := 2
const CHUNK := 48.0
const PLANT_CHUNK := 24.0
const GRASS_CHUNK := 16.0
## Grass thins out in rings: [share of the clumps, distance (m), detailed mesh].
const GRASS_RINGS := [[.34, 58.0, false], [.30, 34.0, false], [.36, 17.0, true]]
## Clumps per square metre at density 1.
const GRASS_CLUMPS := 13.0
const GRASS_CELL := 2.0
const TREE_NEAR := 60.0
const PLANT_END := 95.0
## Share of the cards that the far version of a crown keeps, and how much bigger they get.
const FAR_SHARE := .38
const FAR_GROW := 1.5

## Anything with height_at(x, z). Optional; the parent is used if it has that method.
var world

static var _meshes := {}
static var _mats := {}

var _queue := {}            # "chunk x, chunk z, mesh" -> Array[Transform3D]
var _grass_tiles := {}
var _leaf_batches: Array[Dictionary] = []
var _grass_batches := [[], [], []]
var _grass := {}            # Vector2i -> PackedVector3Array (world space)
var _rng := RandomNumberGenerator.new()
var _clumps := 0
var _patches: FastNoiseLite


func _init() -> void:
	_rng.seed = 7
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## yaw is in radians, here and in add_plant.
func add_tree(kind: String, pos: Vector3, yaw := 0.0, size := 1.0) -> void:
	_add(kind, pos, yaw, size, CHUNK)


func add_plant(kind: String, pos: Vector3, yaw := 0.0, size := 1.0) -> void:
	_add(kind, pos, yaw, size, PLANT_CHUNK)


func _add(kind: String, pos: Vector3, yaw: float, size: float, chunk: float) -> void:
	if not (kind in TREES or kind in PLANTS):
		push_error("Flora: unknown kind '%s'" % kind)
		return
	if kind == "lily_pads" and world and "water_level" in world:
		pos.y = maxf(pos.y, world.water_level)       # they float
	var variant := 1 + absi(hash(Vector2(snappedf(pos.x, .01), snappedf(pos.z, .01)))) % VARIANTS
	_put("%s_%d" % [kind, variant], pos, yaw, size, chunk)


func _put(mesh_name: String, pos: Vector3, yaw: float, size: float, chunk: float) -> void:
	var key := [floori(pos.x / chunk), floori(pos.z / chunk), mesh_name, chunk]
	if not _queue.has(key):
		_queue[key] = []
	_queue[key].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), pos))


## Grass on natural ground. density 1 is a thick meadow, .4 a good lawn. mask(x, z) -> 0..1.
func scatter_grass(rect: Rect2, density: float, mask: Callable) -> void:
	var per_cell := density * GRASS_CLUMPS * GRASS_CELL * GRASS_CELL
	if per_cell <= 0.0:
		return
	var w = world if world else get_parent()
	var has_height: bool = w != null and w.has_method("height_at")
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = .055
	noise.fractal_octaves = 2
	var nx := ceili(rect.size.x / GRASS_CELL)
	var nz := ceili(rect.size.y / GRASS_CELL)
	# Mask and height are sampled once per cell corner; only mixed or bumpy cells ask again.
	var stride := nx + 1
	var ms := PackedFloat32Array()
	ms.resize(stride * (nz + 1))
	for iz in nz + 1:
		for ix in stride:
			ms[iz * stride + ix] = mask.call(rect.position.x + ix * GRASS_CELL, rect.position.y + iz * GRASS_CELL)
	for iz in nz:
		for ix in nx:
			var i := iz * stride + ix
			var x0 := rect.position.x + ix * GRASS_CELL
			var z0 := rect.position.y + iz * GRASS_CELL
			var lo := minf(minf(ms[i], ms[i + 1]), minf(ms[i + stride], ms[i + stride + 1]))
			var hi := maxf(maxf(ms[i], ms[i + 1]), maxf(ms[i + stride], ms[i + stride + 1]))
			if hi <= 0.0:
				continue
			var h00 := 0.0
			var h10 := 0.0
			var h01 := 0.0
			var h11 := 0.0
			var bumpy := false
			if has_height:
				h00 = w.height_at(x0, z0)
				h10 = w.height_at(x0 + GRASS_CELL, z0)
				h01 = w.height_at(x0, z0 + GRASS_CELL)
				h11 = w.height_at(x0 + GRASS_CELL, z0 + GRASS_CELL)
				bumpy = absf(w.height_at(x0 + GRASS_CELL * .5, z0 + GRASS_CELL * .5) - (h00 + h10 + h01 + h11) * .25) > .008
			var n := int(per_cell) + (1 if _rng.randf() < fposmod(per_cell, 1.0) else 0)
			var key := Vector2i(floori((x0 + .5) / GRASS_CHUNK), floori((z0 + .5) / GRASS_CHUNK))
			var pts := PackedVector3Array()
			for k in n:
				# a low-discrepancy sequence spreads the clumps evenly: no bald spots, no rows
				var u := fposmod(.7548777 * (k + iz * 7 + ix * 3) + _rng.randf() * .25, 1.0)
				var v := fposmod(.5698403 * (k + iz * 7 + ix * 3) + _rng.randf() * .25, 1.0)
				var x := x0 + u * GRASS_CELL
				var z := z0 + v * GRASS_CELL
				if lo < 1.0:
					var m: float = mask.call(x, z)
					if m <= 0.0 or _rng.randf() > m:
						continue
				var p := Vector3(x, w.height_at(x, z) if bumpy else lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v), z)
				pts.append(p)
				if _rng.randf() < .030:
					_put("meadow_%d" % (1 + _rng.randi() % 4), p, _rng.randf() * TAU, _rng.randf_range(.8, 1.25), PLANT_CHUNK)
			if pts.is_empty():
				continue
			_clumps += pts.size()
			if not _grass.has(key):
				_grass[key] = PackedVector3Array()
			_grass[key].append_array(pts)
	_patches = noise


func clump_count() -> int:
	return _clumps


## Builds the MultiMeshes. Call once, after everything is queued.
func commit() -> void:
	for key: Array in _queue:
		var chunk: float = key[3]
		var mesh_name: String = key[2]
		var list: Array = _queue[key]
		var c := Vector3((key[0] + .5) * chunk, 0, (key[1] + .5) * chunk)
		var small := chunk == PLANT_CHUNK
		var end := PLANT_END if small else 0.0
		if mesh_name.begins_with("meadow"):
			_multi(_leaf_mesh(mesh_name, false), leaf_material(1.0, 52.0), list, c, 0.0, 70.0, false)
			continue
		if ResourceLoader.exists(DIR + mesh_name + ".glb"):
			_multi(_wood_mesh(mesh_name), Mats.surf("trunk", {"near_fade": 1.45}), list, c, 0.0, end, not small)
		var near := 32.0 if small else TREE_NEAR
		var solid := not small or mesh_name.begins_with("shrub") or mesh_name.begins_with("hydrangea")
		_multi(_leaf_mesh(mesh_name, false), leaf_material(1.0, end), list, c, 0.0, near, false)
		_multi(_leaf_mesh(mesh_name, true), leaf_material(FAR_GROW, end), list, c, near, end, false)
		if solid:       # the thinned-out crown casts the shadow, and only where it can be seen
			_multi(_leaf_mesh(mesh_name, true), leaf_material(FAR_GROW, end), list, c, 0.0, near, true).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_queue.clear()
	for cell: Vector2i in _grass:
		_build_grass(cell, _grass[cell])
	_grass.clear()
	apply_quality(Game.settings.quality)


func _multi(mesh: Mesh, mat: Material, list: Array, center: Vector3, from: float, to: float, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i in list.size():
		var t: Transform3D = list[i]
		var h := absi(hash(t.origin.snapped(Vector3.ONE * .01)))
		var seed_ := (h % 997) / 997.0
		t.origin -= center
		mm.set_instance_transform(i, t)
		mm.set_instance_custom_data(i, Color(((h / 997) % 100) / 100.0 * .24 - .12, 0, seed_, 0))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	if mesh.has_meta("growth_lod"):
		# All vertices on a card sample the heal map at the instance origin.
		# Track the four texels touched by bilinear filtering for every plant.
		var samples := {}
		var seen := Rect2i()
		var half: float = world.half if world else 128.0
		var n_cells: int = world.cells if world else 128
		for t: Transform3D in list:
			var pos := Vector2(t.origin.x, t.origin.z)
			var base := ((pos + Vector2.ONE * half) / CityWorld.CELL - Vector2.ONE * .5).floor()
			for dz in 2:
				for dx in 2:
					var x := clampi(int(base.x) + dx, 0, n_cells - 1)
					var z := clampi(int(base.y) + dz, 0, n_cells - 1)
					samples[z * n_cells + x] = true
					seen = seen.expand(Vector2i(x, z)) if seen.size.x > 0 else Rect2i(x, z, 1, 1)
		_leaf_batches.append({"node": n, "full": mesh, "bare": mesh.get_meta("growth_lod").bare,
				"samples": PackedInt32Array(samples.keys()), "active": true, "seen": seen.grow(1)})
	n.material_override = mat
	n.position = center
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visibility_range_begin = from
	n.visibility_range_end = to
	if from > 0.0:
		n.visibility_range_begin_margin = 3.0
	if to > 0.0:
		n.visibility_range_end_margin = 3.0
	add_child(n)
	return n


func _build_grass(cell: Vector2i, pts: PackedVector3Array) -> void:
	var center := Vector3((cell.x + .5) * GRASS_CHUNK, pts[0].y, (cell.y + .5) * GRASS_CHUNK)
	# Deal the clumps out at random, so that every ring thins the lawn evenly.
	var rings: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	for p in pts:
		var k := _rng.randf()
		var ring := 0 if k < GRASS_RINGS[0][0] else (1 if k < GRASS_RINGS[0][0] + GRASS_RINGS[1][0] else 2)
		var yaw := _rng.randf() * TAU
		var size := _rng.randf_range(.75, 1.2)
		var c := cos(yaw) * size
		var s := sin(yaw) * size
		var q := p - center
		rings[ring].append_array([c, 0, s, q.x, 0, size, 0, q.y, -s, 0, c, q.z,
			_rng.randf(), _rng.randf(), clampf(_patches.get_noise_2d(p.x, p.z) * .9 + .5, 0, 1), 0])
	for i in 3:
		if rings[i].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _grass_mesh(absi(cell.x * 3 + cell.y + i) % 3, GRASS_RINGS[i][2])
		mm.instance_count = rings[i].size() / 16
		mm.buffer = rings[i]
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = center
		_grass_batches[i].append(node)
		_grass_tiles.get_or_add(cell, []).append(node)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


## changed: the cells of the healing grid that are new since the last call. Plants elsewhere stay as they are.
func update_growth_visibility(heal: PackedByteArray, changed: Rect2i) -> void:
	for batch in _leaf_batches:
		if not changed.intersects(batch.seen):
			continue
		var active := false
		for sample_index in batch.samples:
			if heal[sample_index] > 0:
				active = true
				break
		if active != batch.active:
			batch.active = active
			var node: MultiMeshInstance3D = batch.node
			node.visible = active or batch.bare != null
			if node.visible:
				node.multimesh.mesh = batch.full if active else batch.bare
	_update_grass_visibility(heal, changed)


# grass.gdshader collapses every vertex to its root below .125 heal.
# Include the scatter cell, root offsets and bilinear sample footprint.
func _update_grass_visibility(heal: PackedByteArray, changed: Rect2i) -> void:
	var N: int = world.cells
	const PAD := GRASS_CELL + .5 + CityWorld.CELL
	for tile: Vector2i in _grass_tiles:
		var start: Vector2 = (Vector2(tile) * GRASS_CHUNK + Vector2.ONE * (world.half - PAD)) / CityWorld.CELL
		var end: Vector2 = start + Vector2.ONE * ((GRASS_CHUNK + PAD * 2.0) / CityWorld.CELL)
		if not changed.intersects(Rect2i(Vector2i(start.floor()), Vector2i((end - start).ceil()) + Vector2i.ONE)):
			continue
		var growing := false
		for z in range(clampi(floori(start.y), 0, N - 1), clampi(ceili(end.y), 1, N)):
			for x in range(clampi(floori(start.x), 0, N - 1), clampi(ceili(end.x), 1, N)):
				if heal[z * N + x] >= 31:
					growing = true
					break
			if growing:
				break
		for batch in _grass_tiles[tile]:
			batch.visible = growing


func apply_quality(quality: int) -> void:
	# Cull each batch only after its furthest corner has faded.
	for i in GRASS_RINGS.size():
		var distance_scale: float = [.48, .68, .88, 1.0][quality] if i == 0 else [.70, .86, 1.0, 1.0][quality]
		var end := float(GRASS_RINGS[i][1]) * distance_scale
		var material := _grass_material(i, end)
		for node in _grass_batches[i]:
			node.material_override = material
			node.visibility_range_end = end + GRASS_CHUNK * .72


# ---- shared resources ---------------------------------------------------------------------------

static func leaf_material(grow := 1.0, fade := 0.0) -> ShaderMaterial:
	var key := "leaf%.2f/%.0f" % [grow, fade]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/leaves.gdshader")
	m.set_shader_parameter("atlas", _atlas()[0])
	m.set_shader_parameter("atlas_data", _atlas()[1])
	m.set_shader_parameter("grow", grow)
	m.set_shader_parameter("detail", grow == 1.0)
	m.set_shader_parameter("fade_end", fade)
	if fade > 0:   # small plants cannot block the view
		m.set_shader_parameter("near_fade", 1.0)
	_mats[key] = m
	return m


## [colour + coverage, normal.xy + random + translucency]
static func _atlas() -> Array:
	if not _mats.has("atlas"):
		var n: Node = load(DIR + "leaf_atlas.glb").instantiate()
		var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0]
		var src: BaseMaterial3D = mi.mesh.surface_get_material(0)
		_mats["atlas"] = [src.albedo_texture, src.emission_texture]
		n.free()
	return _mats["atlas"]


static func _grass_material(ring: int, end: float) -> ShaderMaterial:
	var key := "grass%d/%.2f" % [ring, end]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/grass.gdshader")
		m.set_shader_parameter("atlas", _atlas()[0])
		m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
		m.set_shader_parameter("fade_begin", end * .55)
		m.set_shader_parameter("fade_end", end)
		m.set_shader_parameter("widen", .022 if ring == 0 else .008)
		_mats[key] = m
	return _mats[key]


static func _wood_mesh(mesh_name: String) -> Mesh:
	if not _meshes.has(mesh_name):
		_meshes[mesh_name] = Mats.mesh(DIR + mesh_name + ".glb")
	return _meshes[mesh_name]


## Foliage, rebuilt without the importer's automatic LODs, which would tear the cards apart.
static func _leaf_mesh(mesh_name: String, far: bool) -> Mesh:
	var key := mesh_name + ("/far" if far else "/near")
	if _meshes.has(key):
		return _meshes[key]
	var arr := Mats.mesh(DIR + mesh_name + "_leaves.glb").surface_get_arrays(0)
	arr[Mesh.ARRAY_TANGENT] = null
	if far:
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		arr[Mesh.ARRAY_INDEX] = idx.slice(0, maxi(int(idx.size() * FAR_SHARE / 3.0) * 3, mini(idx.size(), 24)))
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	am.custom_aabb = am.get_aabb().grow(.4)
	# Build a second index stream once per species and LOD. At zero heal,
	# leaves.gdshader collapses a card if start * 1.15 - .10 - .03 >= 0.
	# Retain all dry cards and keep the original bounds for LOD transitions.
	var custom: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		for j in 3:
			if custom[4 * indices[i + j] + 1] < .114:
				keep.append(indices[i])
				keep.append(indices[i + 1])
				keep.append(indices[i + 2])
				break
	if keep.size() < indices.size():
		var bare: ArrayMesh
		if not keep.is_empty():
			arr[Mesh.ARRAY_INDEX] = keep
			bare = ArrayMesh.new()
			bare.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			bare.custom_aabb = am.custom_aabb
		am.set_meta("growth_lod", {"bare": bare})
	_meshes[key] = am
	return am


## Near: six real blades and three turf cards, 24 triangles. Far: four turf cards, 8 triangles.
static func _grass_mesh(variant: int, near: bool) -> Mesh:
	var key := "grass%d%s" % [variant, near]
	if _meshes.has(key):
		return _meshes[key]
	var g := RandomNumberGenerator.new()
	g.seed = 40 + variant
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for i in range(0, 9 if near else 4):
		var turf := i < (3 if near else 4)
		var a := g.randf() * TAU
		var r := g.randf_range(.04, .30) if turf else .34 * sqrt((i - 3 + g.randf()) / 6.0)
		var root := Vector3(cos(a) * r, 0, sin(a) * r)
		var out := a + g.randf_range(-1.2, 1.2)
		var lean := Vector3(cos(out), 0, sin(out)) * g.randf_range(.04, .18)
		var h := g.randf_range(.20, .32) if turf else g.randf_range(.18, .40)
		var yaw := i * PI / 4 + g.randf_range(-.3, .3) if turf else g.randf() * TAU
		var side := Vector3(cos(yaw), 0, sin(yaw))
		var rnd := g.randf()
		var pts: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
		if not turf:
			pts = [Vector2(0, 0), Vector2(1, 0), Vector2(0, .58), Vector2(1, .58), Vector2(.5, 1)]
		for v in pts:
			st.set_uv(v)
			st.set_uv2(Vector2(root.x, root.z))
			st.set_color(Color(rnd, 1.0 if turf else 0.0, 0))
			st.set_normal(side)
			var p := root + Vector3.UP * h * v.y * (1.0 - .12 * v.y) + lean * v.y * v.y
			if turf:         # buried a little, so that no straight card edge lies on the ground
				p += side * (v.x - .5) * (.36 if near else .50) - Vector3.UP * .035
			st.add_vertex(p)
		for k: int in ([0, 1, 2, 1, 3, 2] if turf else [0, 1, 2, 1, 3, 2, 2, 3, 4]):
			st.add_index(base + k)
		base += pts.size()
	var m := st.commit()
	m.custom_aabb = AABB(Vector3(-.9, -.1, -.9), Vector3(1.8, 1.0, 1.8))
	_meshes[key] = m
	return m
