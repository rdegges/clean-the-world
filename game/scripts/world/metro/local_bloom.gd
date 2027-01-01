class_name LocalBloom
extends NeighborhoodJob
## One named cleanup site. The city save's slot masks remain the only source of cleared mass.

const NAMES := ["Alder Court", "Maple Walk", "Oak Corner", "Fern Square", "Cedar Row", "Willow Bend"]
var zone: int
var key: String
var original := 0.0
var left := 0.0
var patch_mass := {}  # patch key -> mass still present
var choice := ""
var _restored: Array  ## Owned by this shift, even during the last frame before the city is freed.
var _stage := 0
var _scene: Node3D


func setup_site(w: MetroWorld, z: int, index: int, data: Dictionary) -> void:
	world = w
	zone = z
	title = NAMES[index]
	key = "%s/%d" % [world.def.zones[z].id, index]
	var shift := Game.city_state(w.key)
	_restored = shift.restored
	choice = shift.get("gardens", {}).get(key, "")
	var center := Vector2(data.pos[0], data.pos[1])
	var best := INF
	for row in data.patches:
		var patch := Vector3i(row[0], row[1], row[2])
		var point := middle(patch)
		var distance := point.distance_squared_to(center)
		if distance < best:
			best = distance
			position = Vector3(point.x, w.stream.ground(point.x, point.y), point.y)
		var mass := 0.0
		for tier in 6:
			mass += row[4][tier] * Data.TIER_UNITS[tier]
		original += mass
		var state: CityStream.State = w.stream.states.get(Vector2i(patch.x, patch.y))
		if state and (state.clean >> patch.z) & 1:
			mass = 0
		elif state and state.gone.has(patch.z):
			var gone: PackedByteArray = state.gone[patch.z]
			var form: Dictionary = w.stream._patches[int(row[3])]
			mass = 0
			for i in form.n:
				if not (gone[i >> 3] >> (i & 7)) & 1:
					mass += Data.TIER_UNITS[int(w.stream.types[form.types[i]][1]) - 1]
		left += mass
		patch_mass[patch] = mass
		w.site_by_patch[patch] = self
	# Leave room for the district outpost at the patch center.
	position.x += 8
	position.y = w.stream.ground(position.x, position.z)
	w.add_child(self)
	add_child(signpost)
	signpost.hide()
	set_process(false)


static func middle(patch: Vector3i) -> Vector2:
	return Vector2(patch.x * 128 + (patch.z % 4) * 32 + 16, patch.y * 128 + (patch.z >> 2) * 32 + 16)


func remove_mass(patch: Vector3i, mass: float) -> void:
	var used := minf(patch_mass[patch], mass)
	patch_mass[patch] -= used
	left -= used


func share() -> float:
	if _restored[zone]:
		return 1.0
	return 1.0 - left / maxf(1, original)


func nearby(p: Vector3) -> bool:
	return p.distance_squared_to(position) < 16


func choose(p: Player, option: String) -> void:
	if not nearby(p.position) or p.truck or share() < .5 or choice != "" or not option in ["habitat", "salvage"]:
		return
	choice = option
	Game.diary.event("discovery", key + "/" + choice)
	Game.city_state(world.key).get_or_add("gardens", {})[key] = choice
	world.fx.life(position)
	Sfx.play("memory_found", -6)
	_stage = 0
	update_site(true)


func goal() -> String:
	if share() < .25:
		return "Bench at 25%"
	if share() < .5:
		return "Choose at 50%"
	if choice == "":
		return "Choose at bench"
	if share() < .9:
		return "Canopy at 90%"
	return "Habitat" if choice == "habitat" else "Salvage stop"


func update_site(close: bool) -> void:
	var progress := share()
	if close and choice == "habitat":
		world.quicken(position.x, position.z, 48, .035)
	var stage := 0
	if close and progress >= .25:
		stage = 3 if progress >= .9 else 2 if progress >= .5 else 1
	if stage == _stage:
		return
	if _scene:
		_scene.queue_free()
		_scene = null
	_stage = stage
	signpost.visible = stage > 0
	if not stage:
		return
	_scene = Node3D.new()
	add_child(_scene)
	for side in [-1, 1]:
		beam(Vector3(side * 1.1, .24, 0), Vector3(.16, .65, .7), IRON, _scene)
		if stage == 3:
			beam(Vector3(side * 1.6, 1.48, -.5), Vector3(.15, 3.2, .15), IRON, _scene)
	for i in 3:
		beam(Vector3(0, .58, (i - 1) * .27), Vector3(2.9, .1, .25), BRASS, _scene)
	beam(Vector3(0, 1, -.4), Vector3(2.9, .65, .12), BRASS, _scene)
	if stage == 3:
		for i in 9:
			beam(Vector3((i - 4) * .46, 3.05, 0), Vector3(.39, .15, 2.6), GREEN, _scene)
		var strip := beam(Vector3(0, 2.91, .95), Vector3(3.5, .1, .1), BLUE, _scene)
		var mat := strip.material_override as StandardMaterial3D
		mat.emission_enabled = true
		mat.emission = GREEN
		mat.emission_energy_multiplier = 3
	if choice == "habitat":
		for side in [-1, 1]:
			drum(Vector3(side * 2.2, .35, 0), .42, .6, .85, BRASS, _scene)
			drum(Vector3(side * 2.2, 1, 0), .66, .28, .85, GREEN, _scene)
	elif choice == "salvage":
		beam(Vector3(2.2, .65, 0), Vector3(1, 1.3, 1), BLUE, _scene)
		beam(Vector3(2.2, 1.32, 0), Vector3(1.1, .14, 1.1), IRON, _scene)
	var label := signpost
	label.position.y = 3.9
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = .006
	label.text = title + " • " + goal()
	label.visibility_range_end = 42
	label.outline_size = 9
