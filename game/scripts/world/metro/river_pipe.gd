class_name RiverPipe
extends NeighborhoodJob

const POINTS := [Vector3(0, 0, -6), Vector3(0, 0, 0), Vector3(0, 0, 6)]
var wheels: Array[MeshInstance3D] = []
var water: Fountain


func _ready() -> void:
	position = Vector3(752, 9.86, 1712)
	story = "The night crew planted poppies along the buried main. Every spring the plumbers had a map."
	cue = "charge_on"
	setup("river_pipe", {}, "valve", "River pipe", "Turn valve")
	drum(Vector3(0, .14, 0), .23, .23, 13, IRON).rotation.x = PI / 2
	for offset: Vector3 in POINTS:
		drum(offset + Vector3.UP * .56, .24, .22, 1.35, BLUE)
		drum(offset + Vector3.UP * 1.15, .32, .32, .12, BRASS)
		var wheel := drum(offset + Vector3.UP * 1.5, .12, .12, .6, IRON)
		var rim := TorusMesh.new()
		rim.inner_radius = .44
		rim.outer_radius = .56
		wheels.append(part(rim, Vector3.ZERO, BRASS, wheel))
		for i in 3:
			beam(Vector3.ZERO, Vector3(1, .08, .08), BRASS, wheel).rotation.y = PI * i / 3
	water = Fountain.new()
	water.world = world
	water.position = Vector3(0, .08, 0)
	water.scale = Vector3.ONE * .32
	add_child(water)
	water.set_process(false)
	_show_progress()


func status() -> String:
	return "River pipe · Charge here" if job.on else "Open valve %d of 3" % (int(job.get("opened", 0)) + 1)


func target(_p: Player) -> Vector3:
	return position + POINTS[mini(2, int(job.get("opened", 0)))]


func activate(_p: Player) -> void:
	var n := int(job.get("opened", 0))
	if n >= POINTS.size():
		return
	create_tween().tween_property(wheels[n].get_parent(), "rotation:y", PI * 1.5, .65)
	job.opened = n + 1
	job.on = job.opened == POINTS.size()
	Sfx.play_at("charge_on", position, -6)
	_show_progress()


func _show_progress() -> void:
	for i in wheels.size():
		var mat := wheels[i].material_override as StandardMaterial3D
		mat.albedo_color = GREEN if i < int(job.get("opened", 0)) else BRASS
	signpost.position = (Vector3.ZERO if job.on else target(null) - position) + Vector3.UP * 3.6
	if job.on:
		water._step(1.0)
		var patch := MultiMesh.new()
		patch.transform_format = MultiMesh.TRANSFORM_3D
		patch.use_custom_data = true
		patch.mesh = Flora._leaf_mesh("flowers_poppy_1", false)
		patch.instance_count = 40
		for i in patch.instance_count:
			var z := (i / 2 - 9.5) * .8
			var at := Vector3((1 if i % 2 else -1) * (1.15 + 1.1 * exp(-z*z*.22)), .05, z)
			patch.set_instance_transform(i, Transform3D(Basis(Vector3.UP, i * 2.4), at))
			patch.set_instance_custom_data(i, Color(0, 0, i / 40.0, 0))
		var flowers := MultiMeshInstance3D.new()
		flowers.multimesh = patch
		var watered: ShaderMaterial = Flora.leaf_material(1.0, 62.0).duplicate()
		watered.set_shader_parameter("min_heal", 1.0)
		flowers.material_override = watered
		flowers.visibility_range_end = 75
		add_child(flowers)


func charges(at: Vector3) -> bool:
	if not job.on:
		return false
	var offset := at - position
	offset.z -= clampf(offset.z, -6, 6)
	return offset.length_squared() <= 36.0
