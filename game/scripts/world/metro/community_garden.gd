class_name CommunityGarden
extends RestorationSite
## Raised beds at the East Portland allotment (w142986237). The paths between them stay open.

const NEED := {"composter": 4, "shredder": 2}
const RADIUS := 80.0
var plants: Node3D


func _ready() -> void:
	position = Vector3(2494, 35.42, 1824)
	setup("community_garden", NEED, "sprout", "Community garden", "Plant the garden")
	var beds := SurfaceTool.new()
	beds.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x in [-2.5, 2.5]:
		for z in [-2, 2]:
			var centre := Vector3(x, 0, z)
			Mats.box(beds, centre, Vector3(2.5, .76, 2.4), Color("543b2a"))
			for side in [-1, 1]:
				Mats.box(beds, centre + Vector3(1.28 * side, 0, 0), Vector3(.12, .9, 2.6), Color("a16b41"))
				Mats.box(beds, centre + Vector3(0, 0, 1.24 * side), Vector3(2.5, .9, .12), Color("ba7644"))
				for end in [-1, 1]:
					Mats.box(beds, centre + Vector3(1.28 * side, .1, 1.26 * end), Vector3(.19, 1, .19), Color("805531"))
	var frame := MeshInstance3D.new()
	frame.mesh = beds.commit()
	frame.material_override = Mats.surf()
	frame.visibility_range_end = 150
	add_child(frame)
	if job.on:
		_plant(false)


func status() -> String:
	if job.on:
		return "Community garden  ·  2× growth within 80 m"
	if ready_to_build():
		return "Ready to plant"
	return "Needed  ·  %d compost bricks  ·  %d polymer bales" % [remaining("composter"), remaining("shredder")]


func speed(at: Vector2) -> float:
	return 2.0 if job.on and at.distance_squared_to(Vector2(position.x, position.z)) <= RADIUS * RADIUS else 1.0


func activate(_player: Player) -> void:
	_plant(true)
	world.fx.life(position)


func _plant(animate: bool) -> void:
	plants = Node3D.new()
	plants.position.y = .38
	add_child(plants)
	var watered: ShaderMaterial = Flora.leaf_material(1.0, 65.0).duplicate()
	watered.set_shader_parameter("min_heal", 1.0)
	for kind in ["fern_1", "flowers_poppy_1", "flowers_wild_1"]:
		var patch := MultiMesh.new()
		patch.transform_format = MultiMesh.TRANSFORM_3D
		patch.use_custom_data = true
		patch.mesh = Flora._leaf_mesh(kind, false)
		patch.instance_count = 32
		for i in patch.instance_count:
			var at := Vector3(-2.5 if i % 2 else 2.5, 0, -2 if i % 4 < 2 else 2)
			at.x += (i / 8 - 1.5) * .57
			at.z += (i / 4 % 2 - .5) * 1.05
			at.z += .31 if kind == "fern_1" else -.31 if kind == "flowers_wild_1" else 0.0
			patch.set_instance_transform(i, Transform3D(Basis(Vector3.UP, i * 2.4), at))
			patch.set_instance_custom_data(i, Color(0, 0, i / 32.0, 0))
		var foliage := MultiMeshInstance3D.new()
		foliage.multimesh = patch
		foliage.material_override = watered
		foliage.visibility_range_end = 85
		plants.add_child(foliage)
	if animate:
		plants.scale.y = .01
		create_tween().tween_property(plants, "scale:y", 1.0, 2.5).set_trans(Tween.TRANS_SINE)
