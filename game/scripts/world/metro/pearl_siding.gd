class_name PearlSiding
extends NeighborhoodJob
## Two bays take one unit each. Reopening the siding lets either player ship a hopper.

const BAYS := [Vector3(-2.6, 0, 0), Vector3(2.6, 0, 0)]
const TYPES := ["metals", "glass"]
var car := Node3D.new()


func _ready() -> void:
	position = Vector3(-144, 10.83, 816)
	story = "The freight crew painted the mountain on every car so a piece of home would travel with them."
	cue = "haul_drop"
	setup("pearl_siding", {}, "rail", "Pearl siding", "Ship hopper to the compound")
	for i in 13:
		beam(Vector3(i - 6, .06, 0), Vector3(.26, .14, 2.35), Color("734934"))
	for side in [-1, 1]:
		beam(Vector3(0, .16, side * .79), Vector3(13, .14, .14), IRON)
	for i in 2:
		var ink := BRASS if i == 0 else BLUE
		var at: Vector3 = BAYS[i] + Vector3(0, 0, -1.6)
		beam(at + Vector3.UP, Vector3(1.8, 2.2, .66), IRON)
		beam(at + Vector3.UP * 2, Vector3(2, .22, .9), ink)
		var label := Label3D.new()
		label.text = TYPES[i].to_upper()
		label.position = at + Vector3(0, 1.45, .36)
		label.modulate = ink
		label.font_size = 62
		label.visibility_range_end = 40
		add_child(label)
	add_child(car)
	beam(Vector3(0, .55, 0), Vector3(3.6, .48, 2), BRASS, car)
	for side in [-1, 1]:
		beam(Vector3(0, 1, side * .93), Vector3(3.6, .68, .12), BLUE, car)
		# Snow-capped mountain and setting sun on each side of the restored car.
		var face: float = side * 1.01
		drum(Vector3(.78, 1.1, face), .18, .18, .04, BRASS, car).rotation.x = PI / 2
		for slope in [-1, 1]:
			beam(Vector3(-.32 + .37 * slope, .98, face), Vector3(.9, .09, .04), Color.WHITE, car).rotation.z = -.54 * slope
		for x in [-1.2, 1.2]:
			drum(Vector3(x, .42, side * .8), .32, .32, .22, IRON, car).rotation.x = PI / 2
	car.visible = job.on


func status() -> String:
	if job.on:
		return "Pearl siding · Ship scrap here"
	return "Sort  1 metal %s  ·  1 glass %s" % ["OK" if job.delivered.has("metals") else "", "OK" if job.delivered.has("glass") else ""]


func target(p: Player) -> Vector3:
	return position if job.on else position + BAYS[int(p.position.x >= position.x)]


func prompt(p: Player) -> String:
	if job.on:
		return action if p.carried > 0 else ""
	var kind: String = TYPES[int(p.position.x >= position.x)]
	if job.delivered.has(kind):
		return "Try the other bay"
	return "Sort 1 unit of " + kind


func activate(p: Player) -> void:
	if job.on:
		world.press_add_all(p.take_from_hopper(p.carried))
		Sfx.play_at("bale_done", position)
		p.told.emit("Load sent to the compound", icon)
		return
	var kind: String = TYPES[int(p.position.x >= position.x)]
	if job.delivered.has(kind):
		return
	var m := Data.MATERIALS.find(kind)
	if p.hopper[m] < 1 and Game.record(world.key).restored.count(true) == world.def.zones.size():
		p.told.emit("Recovered " + kind + " from swept scrap", icon)
	elif p.hopper[m] < 1:
		p.denied.emit("Collect 1 unit of " + kind + " in your hopper")
		return
	else:
		p.hopper[m] -= 1
		p.carried = maxf(0, p.carried - 1)
	job.delivered[kind] = 1
	job.on = job.delivered.size() == 2
	p.load_changed.emit()
	Sfx.play_at("pickup", position)
	if job.on:
		car.visible = true
		car.position.x = -5
		create_tween().tween_property(car, "position:x", 0.0, 1.6).set_trans(Tween.TRANS_SINE)
