class_name OldTownBell
extends NeighborhoodJob
## Catch the swinging counterweight at the bottom. The third try holds it still.

var pivot := Node3D.new()
var phase := 0.0
var cooldown := 0.0
var misses := 0


func _ready() -> void:
	position = Vector3(528, 10.05, 1104)
	story = "The last ferry waited for the bell. On foggy nights the captain rang back."
	cue = "town_bell"
	setup("old_town_bell", {}, "bell", "Old Town bell", "Catch the counterweight")
	signpost.position.y = 6
	for side in [-1, 1]:
		var x: float = side * 1.8
		beam(Vector3(x, 2.2, 0), Vector3(.36, 5, .42), IRON)
		beam(Vector3(x, .23, 0), Vector3(.86, .64, 1.4), BRASS)
		beam(Vector3(side * 1.32, 3.95, 0), Vector3(.22, 1.55, .28), BRASS).rotation.z = side * -.78
	beam(Vector3(0, 4.64, 0), Vector3(5, .36, .68), BRASS)
	beam(Vector3(0, 4.9, 0), Vector3(5.6, .18, .92), IRON)
	pivot.position.y = 4.5
	add_child(pivot)
	drum(Vector3.DOWN * .4, .42, .18, .75, IRON, pivot)
	drum(Vector3.DOWN * 1.26, .88, .48, 1.34, BRASS, pivot)
	drum(Vector3.DOWN * 1.97, 1.06, .86, .23, BRASS, pivot)
	drum(Vector3.DOWN * 2.24, .2, .2, .44, IRON, pivot)
	if job.on:
		_polish()
	beam(Vector3(0, .11, 0), Vector3(.78, .22, 1.3), BLUE)


func _polish() -> void:
	for child in pivot.get_children():
		child.material_override.albedo_color = Color("ffd477")
		child.material_override.roughness = .19


func status() -> String:
	return "Old Town bell · Ring to survey" if job.on else "Catch the bell over the blue stripe"


func _process(dt: float) -> void:
	super(dt)
	cooldown = maxf(0, cooldown - dt)
	if world.player == null or world.nearest(position).position.distance_squared_to(position) > 125 * 125:
		return
	phase += dt * 2.2
	pivot.rotation.z = swing()
	if not job.on:
		signpost.modulate = UiKit.LIFE if aligned() else UiKit.AMBER


func swing() -> float:
	if job.on:
		return .45 * sin(phase) * cooldown / 6
	return .55 * sin(phase) if misses < 2 else 0.0


func aligned() -> bool:
	return absf(swing()) < .19


func prompt(_p: Player) -> String:
	if job.on:
		return "Ring to survey nearby scrap" if cooldown <= 0 else ""
	return "Catch now!" if aligned() else "Wait for the bell to center"


func activate(p: Player) -> void:
	if not job.on and not aligned():
		misses += 1
		p.denied.emit("Try when the bell is centered" if misses < 2 else "The bell is steady. Catch it now.")
		return
	if not job.on:
		_polish()
	job.on = true
	cooldown = 6
	_next_sound = 60.0
	Sfx.play_at(cue, position, -3)
	var radius := maxf(48, Game.stat.scan)
	var found := world.trash.survey(position, radius)
	world.fx.ring(position, radius, 1.3, BRASS)
	p.scan_item = found.item
	p.scan_left = Survey.SHOW
	p.told.emit(found.text, found.kind)
