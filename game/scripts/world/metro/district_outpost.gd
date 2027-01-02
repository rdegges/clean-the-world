class_name DistrictOutpost
extends NeighborhoodJob
## Each shift earns its own stops. Unrepaired roofs appear on the map but never in Travel.

var zone: int
var _lamps: Array[StandardMaterial3D] = []


func _ready() -> void:
	# This site has no recurring sound or block order.
	set_process(false)
	beam(Vector3(0, 3.65, 0), Vector3(6.4, .28, 4.6), IRON)
	for side in [-1, 1]:
		beam(Vector3(2.65 * side, 1.72, -1.65), Vector3(.32, 3.8, .42), IRON)
		beam(Vector3(2.65 * side, .6, -1.65), Vector3(.6, 1.5, .7), BRASS)
		var trim := beam(Vector3(side * 1.55, 3.44, 2.25), Vector3(3, .16, .13), IRON)
		_lamps.append(trim.material_override)
		beam(Vector3(side * 1.6, 4, 0), Vector3(3.32, .16, 4.8), BLUE).rotation.z = side * .16
	signpost.position.y = 4.95
	signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signpost.font_size = 48
	signpost.pixel_size = .006
	signpost.visibility_range_end = 75
	signpost.outline_size = 10
	add_child(signpost)
	refresh()


func id() -> String:
	return world.def.zones[zone].id


func service() -> String:
	return Game.city_state(world.key).get("outposts", {}).get(id(), "")


func repaired() -> bool:
	return service() in ["power", "bin"]


func complete() -> bool:
	return repaired() and Game.city_state(world.key).restored[zone]


func is_start() -> bool:
	return Game.city_state(world.key).get("resume_at", "") == id()


func charges() -> bool:
	return service() == "power" or complete()


func accepts() -> bool:
	return service() == "bin" or complete()


func contains(at: Vector3) -> bool:
	return position.distance_squared_to(at) < Player.PAD_R * Player.PAD_R


func status() -> String:
	if complete():
		return "Charge + unload" + (" • Next start" if is_start() else "")
	if repaired():
		return "Charge here" if charges() else "Unload here"
	return "Repair outpost"


func refresh() -> void:
	signpost.text = world.def.zones[zone].name.to_upper() + "\n" + status()
	signpost.modulate = UiKit.LIFE if repaired() else UiKit.AMBER
	for i in 2:
		var mat := _lamps[i]
		mat.emission = UiKit.CORE if i == 0 else UiKit.LIFE
		mat.emission_enabled = charges() if i == 0 else accepts()
		mat.emission_energy_multiplier = 4


func can_load() -> bool:
	var t := world.truck
	return complete() and t.own and t.riders.is_empty() and t.parcel.is_empty() and not t.routes.travelling() and t.position.distance_to(position) < 14 and not id() in Game.city_state(world.key).get("parcels", [])


func blocked_by_scrap() -> bool:
	return not world.metro.near(position, 2.0).is_empty()


func can_unload() -> bool:
	return accepts() and world.truck.can_relay(position)


## Completed roofs offer a local service even before Relay Pads are installed.
const SERVICES := {
	"waterfront": ["Ferry to Lloyd", "rail"],
	"lloyd": ["Ferry to Waterfront", "rail"],
	"cully": ["Farm stand • 100 W for 1 Chip", "chip"],
	"university_park": ["Lab • Borrow powered tools", "wave"],
	"northwest_industrial": ["Foundry • Prime Overdrive", "wave"],
	"forest_park": ["Trailhead • Call wildlife", "bird"],
	"brooklyn": ["Freight • Empty nearby truck", "truck"]}


func _service(p: Player) -> void:
	if not complete() or not SERVICES.has(id()):
		return
	match id():
		"waterfront", "lloyd":
			var dest := "waterfront" if id() == "lloyd" else "lloyd"
			var index := world.def.zones.find_custom(func(z): return z.id == dest)
			if index < 0:
				return
			var landing := world.outpost_point(index)
			world.ferry.cross(self, p, Vector3(landing.x, world.stream.ground(landing.x, landing.y) + 1, landing.y))
		"cully":
			if Game.watts < 100 or Game.uses_repair_money(100):
				p.denied.emit("Need 100 spare Watts")
				return
			Game.add_watts(-100)
			Game.add_chips(1)
		"university_park":
			p.trial = 120
		"northwest_industrial":
			p.streak.overdrive = BreakStreak.BOOST
		"forest_park":
			(world.fauna as MetroFauna).visit_fountain(position + Vector3(2, .2, 0))
			world.boost_heal(position.x, position.z, 80, .35, 1)
		"brooklyn":
			if not world.truck.can_relay(position, 45):
				p.denied.emit("Park a loaded truck within 45 m")
				return
			world.truck.start_tip(position + Vector3.UP)
	world.fx.ring(position, 4, .6, GREEN)
	Sfx.play_at("memory_found", position, -6)


func choices() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not repaired():
		rows.append({"name": "Install charger", "icon": "socket", "action": "power"})
		rows.append({"name": "Install bin relay", "icon": "rail", "action": "bin"})
	elif complete():
		rows.append({"name": "Start at home" if is_start() else "Start here next time", "icon": "home", "action": "start"})
		var order := world.works.quote()
		if order != "":
			rows.append({"name": order, "action": "build_%d" % world.works.stage, "icon": "rail"})
		if SERVICES.has(id()):
			var extra: Array = SERVICES[id()]
			rows.append({"name": extra[0], "icon": extra[1], "action": "service"})
		if can_load():
			rows.append({"name": "Take parcel home • 12 W", "icon": "truck", "action": "parcel"})
	if repaired():
		rows.append({"name": "Resume auto breaking" if world.lessons.manual(position) else "Pause auto breaking", "action": "manual", "icon": "pad"})
	if can_unload():
		rows.append({"name": "Unload parked truck", "icon": "rail", "action": "unload"})
	return rows


func choose(p: Player, choice: String) -> void:
	if not contains(p.position) or p.truck:
		return
	var st := Game.city_state(world.key)
	match choice:
		"build_0", "build_1", "build_2":
			if complete():
				world.works.build(p, int(choice.right(1)))
		"service":
			_service(p)
		"power", "bin":
			if repaired() or blocked_by_scrap():
				return
			st.get_or_add("outposts", {})[id()] = choice
			world.fx.life(position)
			Sfx.play("memory_found", -6)
			p.told.emit(status() + (" • Both services ready" if complete() else " • Restore district for both"), "pad")
		"start":
			if not complete():
				return
			st.resume_at = "" if is_start() else id()
			for post: DistrictOutpost in world.outposts.values():
				post.refresh()
			p.told.emit("Next start • " + (world.def.zones[zone].name if is_start() else "Home") + " unless riding", "home")
		"manual":
			if repaired():
				world.lessons.toggle(zone)
		"unload":
			if can_unload():
				world.truck.start_tip(position + Vector3.UP)
		"parcel":
			if not can_load():
				return
			world.truck.parcel = id()
			world.truck.store()
			p.told.emit("Drive the parcel to the home bay for 12 W", "truck")
	refresh()
