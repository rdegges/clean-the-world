class_name YardFountain
extends Fountain
## A shared first job. Street scrap never changes the mass of a district.
## Keep the count in the permanent city record, including on later shifts.

const GOAL := 16
const RADIUS := 48.0
const SIZE := .55

var cleared := 0
var _festival := 0.0
var garden: MultiMeshInstance3D


func _ready() -> void:
	super()
	var basin := Mats.model("res://assets/models/cities/portland/fountain.glb")
	basin.position = position
	basin.scale = Vector3.ONE * SIZE
	world.add_child(basin)
	scale = basin.scale
	var record := Game.record(world.key)
	cleared = clampi(int(record.get("fountain", 0)), 0, GOAL)
	record.fountain = cleared
	if cleared == GOAL:
		_bloom(false)
	else:
		world.trash.item_broken.connect(_broken)


func counts(i: int) -> bool:
	return cleared < GOAL and world.trash.zone[i] == world.def.zones.size() and nearby(world.trash.pos[i])


func nearby(at: Vector3) -> bool:
	return (at - world.yard * Yard.PAD).length_squared() <= RADIUS * RADIUS


func _broken(i: int, _tier: int, _by: Player) -> void:
	if not counts(i):
		return
	cleared += 1
	Game.record(world.key).fountain = cleared
	if cleared == GOAL:
		world.trash.item_broken.disconnect(_broken)
		_bloom(true)


func _bloom(celebrate: bool) -> void:
	var plants := MultiMesh.new()
	plants.transform_format = MultiMesh.TRANSFORM_3D
	plants.use_custom_data = true
	plants.mesh = Flora._leaf_mesh("fern_1", false)
	plants.instance_count = 48
	for i in plants.instance_count:
		var angle := TAU * i / plants.instance_count
		var offset := Vector3(cos(angle), 0, sin(angle)) * (4.1 + .17 * sin(7 * angle))
		plants.set_instance_transform(i, Transform3D(Basis(Vector3.UP, i * 2.4), offset))
		plants.set_instance_custom_data(i, Color(0, 0, float(i) / plants.instance_count, 0))
	garden = MultiMeshInstance3D.new()
	garden.position = position
	garden.multimesh = plants
	var watered: ShaderMaterial = Flora.leaf_material(1.0, 52.0).duplicate()
	watered.set_shader_parameter("min_heal", 1.0)
	garden.material_override = watered
	garden.visibility_range_end = 62
	world.add_child(garden)
	if celebrate:
		Game.diary.event("fountain")
		world.fx.life(position)
		(world.fauna as MetroFauna).visit_fountain(position + Vector3(3.7, .25, 0))
		Game.add_chips(1)
		for p in world.players:
			p.trial = 30
		Game.toast.emit("Fountain online! +1 Chip toward a Picker Bot", "life")
		garden.scale.y = .01
		create_tween().tween_property(garden, "scale:y", 1.0, 2.5)
	else:
		_step(1.0)


func festival_offer(p: Player) -> Dictionary:
	if Game.shift != 1 or p.truck or p.carry.holding() or _festival > 0 or p.position.distance_to(position) > 8:
		return {}
	if not world.projects or not world.projects.done[3]:
		return {}
	return {"text": "Celebrate Portland", "priority": 12, "at": position, "run": _celebrate.bind(p)}


func _celebrate(p: Player) -> void:
	if festival_offer(p).is_empty():
		return
	_festival = 12
	world.bots._celebrate(world.key, 0)
	world.works.release_bird(position)
	Sfx.play("city_restored", -3)
	var stats := "%s pieces cleared  •  %d species seen" % [Game.fmt(Game.broken_total), Game.total_species()]
	Game.toast.emit("Portland lives!  " + stats, "sprout")
	if world.players.size() == 1:
		var shot := CamFlight.start(p, 12, func(u: float) -> Transform3D:
			var eye := position + Vector3(0, 3 + 16 * u, 7 + 10 * u).rotated(Vector3.UP, PI * (1.3 + u))
			var orbit := Transform3D(Basis.looking_at(position + Vector3.UP * 1.5 - eye), eye)
			# End where the game began, looking across the player's restored city.
			var first := Opening.at(world.def.opening.path, 0)
			return orbit.interpolate_with(first, smoothstep(.38, .82, u)))
		shot.caption = "It started with sixteen pieces.     " + stats
		shot.caption_a = 1


func _process(dt: float) -> void:
	if _festival > 0:
		var beat := ceili(_festival * 2)
		_festival = maxf(0, _festival - dt)
		if beat != ceili(_festival * 2):
			var at := position + Vector3(5, 2 + beat % 4, 0).rotated(Vector3.UP, beat * 2.4)
			world.fx.petals(at)
			world.fx.ring(at, 3, .8, UiKit.LIFE if beat % 2 else UiKit.AMBER)
	if cleared == GOAL and _flow < 1.0:
		_step(move_toward(_flow, 1.0, dt * .45))
