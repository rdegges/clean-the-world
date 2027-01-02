class_name LocalBloom
extends NeighborhoodJob
## One named cleanup site. The city save's slot masks remain the only source of cleared mass.

## The first site in each district recalls an object in its journal entry.
const LANDMARKS := {
	"waterfront": "Alder Court", "old_town": "Soup Kitchen", "pearl": "Last Barrel",
	"downtown": "Chess Terrace", "goose_hollow": "Section 107", "lloyd": "Skaters’ Court",
	"central_eastside": "Chair Works", "south_waterfront": "Tram Landing", "northwest": "Window Gardens",
	"albina": "Choir Steps", "ladds": "Peace Rose", "kerns": "Reel House",
	"irvington": "Swing Porch", "overlook": "Sunset Dock", "grant_park": "Raincoat Green",
	"laurelhurst": "Paper Boat Pond", "marquam_hill": "Night Ward", "brooklyn": "Brakeman’s Rest",
	"humboldt": "Party Block", "alberta": "Mural Wall", "alameda": "Hidden Stairs",
	"hollywood": "Velvet Curtain", "hawthorne": "Record Shop", "washington_park": "Rose Archive",
	"southwest_hills": "Window Lights", "northwest_industrial": "Piano Wharf", "kenton": "Giant’s Boot",
	"mount_tabor": "Ash Hollow", "st_johns": "Wedding Arch", "university_park": "Letter Box",
	"forest_park": "Spring Trail", "cully": "Farm Stand", "creston": "Carousel",
	"foster": "Free Calls", "west_slope": "Carpool Corner", "columbia": "Gerald’s Marsh"}
const MILESTONES := {40: "Lamp", 75: "Bench", 125: "Flowers", 200: "Robin", 300: "Choose", 500: "Canopy"}
const LANES := ["", "Walk", "Corner", "Square", "Row", "Bend"]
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
	var district: Dictionary = world.def.zones[z]
	title = LANDMARKS.get(district.id, district.name) if index == 0 else "%s %s" % [district.name, LANES[index]]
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
	if starter():
		var total := original - left
		for mark in MILESTONES:
			if total >= mark and total - used < mark:
				world.fx.life(position)
				Sfx.play_at("memory_found", position, -8)
				Game.diary.event("discovery", "%s/%d" % [key, mark])
				if mark == 500:
					world.boost_heal(position.x, position.z, 25, .65, .9)


func share() -> float:
	if _restored[zone]:
		return 1.0
	return 1.0 - left / maxf(1, original)


## The starter plaza is a small project inside the full district patch.
## Never remap share(), which tracks actual material for saves and the map.
func starter() -> bool:
	return key == "waterfront/0" and Game.shift == 1


func cleared() -> float:
	return original if _restored[zone] else original - left


func has_bench() -> bool:
	return cleared() >= (75.0 if starter() else original * .25)


func ready_to_choose() -> bool:
	return cleared() >= (300.0 if starter() else original * .5)


func covered() -> bool:
	return cleared() >= (500.0 if starter() else original * .9)


func nearby(p: Vector3) -> bool:
	return p.distance_squared_to(position) < 16


func choose(p: Player, option: String) -> void:
	if not nearby(p.position) or p.truck or not ready_to_choose() or choice != "" or not option in ["habitat", "salvage"]:
		return
	choice = option
	Game.diary.event("discovery", key + "/" + choice)
	Game.city_state(world.key).get_or_add("gardens", {})[key] = choice
	world.fx.life(position)
	Sfx.play("memory_found", -6)
	_stage = 0
	update_site(true)


func goal() -> String:
	if starter() and not covered():
		for mark in MILESTONES:
			if cleared() < mark:
				if mark == 500 and choice.is_empty():
					return "Choose at bench"
				return "%s  %d / %d" % [MILESTONES[mark], cleared(), mark]
	if not has_bench():
		return "Bench at 25%"
	if not ready_to_choose():
		return "Choose at 50%"
	if choice == "":
		return "Choose at bench"
	if not covered():
		return "Canopy at 90%"
	return "Habitat" if choice == "habitat" else "Salvage stop"


func update_site(close: bool) -> void:
	var plaza := starter()
	if close:
		# The coarse height at city load can be several metres below the live pile.
		position.y = world.stream.ground(position.x, position.z) + world.stream.pile(position.x, position.z)
	if close and choice == "habitat":
		world.quicken(position.x, position.z, 48, .035)
	var stage := 0
	if close:
		if plaza:
			for mark in MILESTONES:
				stage += int(cleared() >= mark)
		elif has_bench():
			stage = 3 if covered() else 2 if ready_to_choose() else 1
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
	if plaza:
		_plaza(stage)
	if not has_bench():
		signpost.hide()
		return
	for side in [-1, 1]:
		beam(Vector3(side * 1.1, .24, 0), Vector3(.16, .65, .7), IRON, _scene)
		if covered():
			beam(Vector3(side * 1.6, 1.48, -.5), Vector3(.15, 3.2, .15), IRON, _scene)
	for i in 3:
		beam(Vector3(0, .58, (i - 1) * .27), Vector3(2.9, .1, .25), BRASS, _scene)
	beam(Vector3(0, 1, -.4), Vector3(2.9, .65, .12), BRASS, _scene)
	if covered():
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
	label.text = title + "\n" + ("Habitat or salvage" if ready_to_choose() and choice == "" else "Restored" if covered() else "Bench")
	label.visibility_range_end = 42
	label.outline_size = 9


func _plaza(stage: int) -> void:
	beam(Vector3(-2.8, 2, 0), Vector3(.12, 4, .12), IRON, _scene)
	var lamp := drum(Vector3(-2.8, 4, 0), .28, .4, .65, BRASS, _scene)
	var glow := lamp.material_override as StandardMaterial3D
	glow.emission_enabled = true
	glow.emission = UiKit.AMBER
	glow.emission_energy_multiplier = 4
	if stage < 3:
		return
	var beds: Array[Vector3] = []
	for side in [-1, 1]:
		for i in 4:
			beds.append(Vector3(side * (1.1 + .44 * i), .02, .8 + .16 * (i % 2)))
	if stage >= 4:
		var robin := Mats.model("res://assets/models/fauna/songbird.glb")
		robin.position = Vector3(1, 1.37, -.4)
		robin.rotation.y = -2.2
		robin.scale = Vector3.ONE * 2
		_scene.add_child(robin)
	if stage >= 6:
		for i in 8:
			var at := Vector3(4.5, 0, 0).rotated(Vector3.UP, i * PI / 4)
			var x := position.x + at.x
			var z := position.z + at.z
			at.y = world.stream.ground(x, z) + world.stream.pile(x, z) - position.y
			drum(at + Vector3.UP * .22, .48, .45, .56, IRON, _scene)
			drum(at + Vector3.UP * .45, .48, .52, .09, Color("52362d"), _scene)
			beds.append(at + Vector3.UP * .48)
	var watered: ShaderMaterial = Flora.leaf_material(1.0, 65.0).duplicate()
	watered.set_shader_parameter("min_heal", 1.0)
	for kind in ["flowers_poppy_1", "flowers_wild_1"]:
		var patch := MultiMesh.new()
		patch.transform_format = MultiMesh.TRANSFORM_3D
		patch.use_custom_data = true
		patch.mesh = Flora._leaf_mesh(kind, false)
		patch.instance_count = beds.size()
		for i in beds.size():
			var turn := i * 2.4 + (PI if kind == "flowers_poppy_1" else 0.0)
			patch.set_instance_transform(i, Transform3D(Basis(Vector3.UP, turn), beds[i]))
			patch.set_instance_custom_data(i, Color(0, 0, i / 16.0, 0))
		var flowers := MultiMeshInstance3D.new()
		flowers.multimesh = patch
		flowers.material_override = watered
		flowers.visibility_range_end = 85
		_scene.add_child(flowers)
