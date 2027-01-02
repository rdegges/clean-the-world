class_name RoadsideStop
extends NeighborhoodJob
## Optional discoveries between the yard and the garden. Keep the visit history in this save only.

enum Stop { POWER, CAMERA, LANE, WIND, CACHE, NURSERY }
const LOCATIONS := [Vector3(770, 10.09, 1450), Vector3(722, 11.38, 1120), Vector3(1180, 38.52, 392),
	Vector3(1434, 27.38, 959), Vector3(1759, 26.43, 1427), Vector3(2082, 25.69, 1904)]
const EXIT := Vector3(1250, 38.94, 388)
var kind: Stop
var fixture := Node3D.new()
var lamp: StandardMaterial3D
var elapsed := 0.0
var away := true


func _init(which: Stop) -> void:
	kind = which


func _ready() -> void:
	position = LOCATIONS[kind]
	add_child(fixture)
	match kind:
		Stop.POWER:
			setup("night_power", {}, "socket", "Night crew outlet", "Connect the charging cable")
			story = "The night crew shared this socket with a photographer. She left a roll of film under the Steel Bridge."
			cue = "charge_on"
			beam(Vector3(0, 1, 0), Vector3(1.6, 2, .8), BLUE)
			beam(Vector3(0, 1.25, .42), Vector3(1, .76, .1), IRON)
			for side in [-1, 1]:
				drum(Vector3(.23 * side, 1.3, .5), .12, .12, .1, BRASS).rotation.x = PI / 2
			drum(Vector3(0, .1, 0), 2.1, 2.1, .16, IRON)
		Stop.CAMERA:
			setup("night_camera", {}, "viewfinder", "Bridge camera", "Fit the lost camera to its tripod")
			story = "The last frame shows the crew riding east at dawn. An arrow on the print points to a lane in Lloyd."
			cue = "bot_chirp"
			for i in 3:
				var leg := beam(Vector3(0, .8, .34).rotated(Vector3.UP, TAU * i / 3), Vector3(.1, 1.8, .1), BRASS)
				leg.rotation = Vector3(-.4, TAU * i / 3, 0)
			beam(Vector3.ZERO, Vector3(1.35, .86, .64), BLUE, fixture)
			drum(Vector3(0, 0, .45), .33, .33, .45, IRON, fixture).rotation.x = PI / 2
			drum(Vector3(0, 0, .7), .24, .24, .06, BRASS, fixture).rotation.x = PI / 2
		Stop.LANE:
			setup("night_lane", {}, "lane", "Lloyd service lane", "Lift the buried arrow")
			story = "They painted the shortcut before the first shift. On the back of the sign is a thank-you from the photographer."
			cue = "hit_metal"
			beam(Vector3(0, -1, 0), Vector3(.18, 2.4, .18), IRON, fixture)
			beam(Vector3.ZERO, Vector3(3, 1.4, .2), BLUE, fixture)
			for side in [-1, 1]:
				beam(Vector3(0, 0, .12 * side), Vector3(2, .12, .08), Color.WHITE, fixture)
				for slope in [-1, 1]:
					beam(Vector3(.7, slope * .23, .12 * side), Vector3(.8, .12, .08), Color.WHITE, fixture).rotation.z = -.65 * slope
		Stop.WIND:
			setup("wind_stop", {}, "socket", "Kerns windmill", "Free the jammed rotor")
			story = "Someone made the blades from bent street signs."
			cue = "charge_on"
			beam(Vector3(0, 2.4, 0), Vector3(.25, 4.8, .25), IRON)
			fixture.position = Vector3(0, 4.8, .3)
			for i in 4:
				var angle := PI * .5 * i
				beam(Vector3.RIGHT.rotated(Vector3.BACK, angle) * 1.1, Vector3(2, .32, .14), BLUE, fixture).rotation.z = angle
		Stop.CACHE:
			setup("crew_stop", {}, "chip", "Lost repair kit", "Open the crew locker")
			story = "Three sockets. Three spare chips. One glove."
			cue = "bot_chirp"
			beam(Vector3(0, .6, 0), Vector3(1.8, 1.2, 1.2), BLUE)
			fixture.position = Vector3(0, 1.2, -.6)
			beam(Vector3(0, .05, .6), Vector3(1.9, .16, 1.3), BRASS, fixture)
		Stop.NURSERY:
			setup("seed_stop", {}, "sprout", "Seed library", "Open the seed vault")
			story = "A handwritten label reads: Take one, grow a thousand."
			cue = "memory_found"
			drum(Vector3(0, .43, 0), 1.3, 1.6, .86, IRON)
			for i in 9:
				var spot := Vector3(1, 1, 0).rotated(Vector3.UP, TAU * i / 9)
				drum(spot, .22, .06, 1.1, GREEN, fixture)
				drum(spot + Vector3.UP * .6, .14, .26, .2, BRASS, fixture)
	var beacon := drum(Vector3(0, 2.95, 0), .22, .18, .36, BRASS)
	beam(Vector3(0, 1.4, 0), Vector3(.09, 2.8, .09), IRON)
	lamp = beacon.material_override
	lamp.emission_enabled = true
	signpost.visible = known()
	_restore()


func known() -> bool:
	return job.on or job.get("discovered", false)


func status() -> String:
	if not job.on:
		return action
	return ["Charge here", "River view · Open Photo mode solo", "Follow the lights east through Lloyd", "Wind charger online", "Three Chips recovered", "Seed library • Faster local growth"][kind]


func _restore() -> void:
	lamp.emission = GREEN if job.on else BRASS
	if kind == Stop.CACHE:
		fixture.rotation.x = 1.9 if job.on else 0.0
	elif kind == Stop.NURSERY:
		fixture.visible = job.on
	elif kind == Stop.CAMERA:
		fixture.position = Vector3(0, 2, 0) if job.on else Vector3(1, .55, 0)
	elif kind == Stop.LANE:
		fixture.position.y = 2.1 if job.on else .36
		fixture.rotation.z = 0 if job.on else -.44
		if job.on:
			for i in 15:
				var at := Vector3(0, .35, -5).lerp(EXIT - position + Vector3.UP * .35, i / 14.0)
				for side in [-1, 1]:
					var stud := beam(at + Vector3(0, 0, side * 2), Vector3(.72, .25, .25), GREEN)
					stud.material_override.emission_enabled = true
					stud.material_override.emission = GREEN


func discover() -> void:
	if known():
		return
	Game.diary.event("discovery", title)
	job.discovered = true
	signpost.show()
	Game.toast.emit(title + " marked on the map", icon)


func _process(dt: float) -> void:
	if not world.player:
		return
	var gap := world.nearest(position).position.distance_to(position)
	if gap > 70:
		away = true
		return
	elapsed += dt
	if job.on and kind == Stop.WIND:
		fixture.rotation.z += dt * 1.35
	if job.on and kind == Stop.NURSERY:
		world.quicken(position.x, position.z, 60, .06 * dt)
	if not job.on:
		lamp.emission_energy_multiplier = 2.5 + 2 * sin(elapsed * 4)
		_next_sound -= dt
		if _next_sound <= 0:
			Sfx.play_at(cue, position, -5)
			_next_sound = 10
	if gap <= 48 and not job.has("sighted"):
		job.sighted = true
	if gap <= 14:
		if away and job.on:
			job.returned = true
		away = false
		if not job.has("approached"):
			job.approached = true
		discover()


func offer(p: Player) -> Dictionary:
	if job.on or p.truck or p.carry.holding() or p.blocks.holding() or p.position.distance_to(position) > 5:
		return {}
	return {"text": action, "priority": 12, "at": position, "run": work.bind(p)}


func work(p: Player) -> void:
	if offer(p).is_empty():
		return
	discover()
	away = false
	job.on = true
	if kind == Stop.CACHE:
		Game.add_chips(3)
	Game.diary.event("complete", title)
	lamp.emission_energy_multiplier = 2
	_restore()
	_refresh()
	Sfx.play_at("memory_found", position, -6)
	world.fx.ring(position, 5, 1, GREEN)
	p.told.emit(status(), icon)


func charges(at: Vector3) -> bool:
	return kind in [Stop.POWER, Stop.WIND] and job.on and at.distance_squared_to(position) <= 36
