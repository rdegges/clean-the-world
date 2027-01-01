class_name TruckRoutes
extends Node
## Unoccupied trucks follow the road graph even outside the physics bubble.
## Freight is taken only from actual crane piles and travels back in the save.
var truck: Truck
var world: MetroWorld
var selected := ""
var hint := ""
var _travel := Travel.new()
var _nav: TruckPilot
var _home := false
var _pieces := PackedInt32Array()
var _jobs: Array[Dictionary] = []
var _timer := 0.0
var _gps: TruckPilot
var _goal := Vector2.INF


func setup(t: Truck) -> void:
	truck = t
	_pieces.resize(32)
	world = t.world as MetroWorld
	selected = Game.city_state(t.world.key).get("truck", {}).get("route", "")


func xy(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func travelling() -> bool:
	return _nav != null


func summon(p: Player) -> void:
	if not world or not truck.own or truck.riders.size() or truck._tip >= 0:
		p.denied.emit("Truck unavailable")
		return
	_nav = TruckPilot.to(world.stream, xy(truck.position), xy(p.position))
	_home = false
	p.told.emit("Truck coming to the nearest road", "truck")


func tick(dt: float, driver: Player) -> void:
	if not world or not world.cranes:
		return
	if driver:
		_nav = null
		if Game.rank("f_route") and not driver.locked() and driver.seat.just("dash"):
			var choices := [""]
			for c in world.cranes.all:
				if c.own:
					choices.append(c.id)
			selected = choices[(choices.find(selected) + 1) % choices.size()]
			_timer = 0
	elif Game.rank("f_auto") and not _nav and truck.room() < 1 and truck._tip < 0 and xy(truck.position).distance_to(xy(truck.bay())) > Truck.BAY_R:
		_nav = TruckPilot.to(world.stream, xy(truck.position), xy(truck.bay()))
		_home = true
	if _nav:
		if not Game.rank("f_summon") or (_home and not Game.rank("f_auto")):
			_nav = null
		else:
			_nav.gone += 17 * dt
			if _nav.metres() <= 0:
				if _home:
					truck.put(truck.bay(), world.yard.basis.get_euler().y + Truck.BAY_YAW)
				elif _nav.way.size():
					truck.put(place(_nav, _nav.gone), truck.yaw)
				_nav = null
			else:
				var at := place(_nav, _nav.gone)
				var ahead := place(_nav, _nav.gone + 1)
				truck.put(at, atan2(at.x - ahead.x, at.z - ahead.z))
	for job in _jobs:
		drive(job, dt)
	_timer -= dt
	if _timer > 0:
		return
	_timer = .75
	if Game.rank("f_gps") or Game.city_state(world.key).has("hauler0") or Game.city_state(world.key).has("hauler1"):
		dispatch(driver)


func place(path: TruckPilot, metres: float) -> Vector3:
	var p := path._place(metres) if path.way.size() > 1 else path.way[0]
	return Vector3(p.x, world.height_at(p.x, p.y), p.y)


func dispatch(driver: Player) -> void:
	var sites: Array[Crane] = []
	for c in world.cranes.all:
		if c.own:
			sites.append(c)
			if Game.rank("f_loader") and truck._tip < 0 and truck.position.distance_to(c.drop) < 12 and c.pile() > 0:
				truck.add(take(c, truck.room()))
	sites.sort_custom(func(a, b): return a.pile() > b.pile())
	if Game.rank("f_route"):
		for c in sites:
			if c.id == selected:
				sites.erase(c)
				sites.push_front(c)
				break
	if driver:
		var dest := truck.bay()
		var label := "Bay"
		if truck.room() > 1:
			if sites.size():
				dest = sites[0].drop
				label = sites[0].title
			else:
				var best := INF
				for zone in world.def.zones:
					for heart in zone.hearts:
						var point: Vector2 = heart.pos
						var distance := xy(truck.position).distance_to(point)
						if distance > 30 and distance < best and world.heal_at(point.x, point.y) < .85:
							best = distance
							dest = Vector3(point.x, 0, point.y)
							label = zone.name
		var here := xy(truck.position)
		if _goal != xy(dest) or not _gps or _gps.way.size() < 2 or _gps._follow(here) > 45:
			_goal = xy(dest)
			_gps = TruckPilot.to(world.stream, here, _goal)
		var aim := _goal if _gps.metres() < 10 else _gps._place(_gps.gone + 18)
		var turn := wrapf((aim - here).angle() - xy(-truck.basis.z).angle(), -PI, PI)
		hint = "%s  %s  %d m" % [label, "Ahead" if absf(turn)<.4 else ("Left" if turn<0 else "Right"), maxf(_gps.metres(), here.distance_to(_goal))]
		if Game.rank("f_route"):
			hint += "   %s Route  %s" % [Controls.glyph("dash", driver.seat.pad()), "Auto" if selected == "" else sites[0].title if sites.size() else "Idle"]
	var count := 2 if Game.rank("f_fleet") else Game.rank("f_second")
	for i in 2:
		var key := "hauler%d" % i
		var state := Game.city_state(world.key)
		if i >= _jobs.size() and (i < count or state.has(key) or state.has("hauler1")):
			var model := Mats.model("res://assets/models/robots/truck.glb")
			add_child(model)
			for part in model.find_children("*", "MeshInstance3D", true, false):
				if part.name in ["Plow1", "Plow2", "Load"]:
					part.hide()
			model.hide()
			_jobs.append({"model": model, "crew": [], "path": null, "key": key, "site": null, "back": false, "wait": 0.0})
		if i >= _jobs.size():
			continue
		var job := _jobs[i]
		if job.path:
			continue
		var saved: Dictionary = state.get(key, {})
		if saved.is_empty() and (i >= count or i >= sites.size() or sites[i].pile() < 1):
			continue
		var site: Crane
		if saved.is_empty():
			site = sites[i]
		else:
			for c in world.cranes.all:
				if c.id == saved.site:
					site = c
			if not site:
				world.press_add_all(PackedFloat32Array(saved.cargo))
				state.erase(key)
				continue
		if _jobs.any(func(other): return other.site == site and other.path != null):
			continue
		job.site = site
		job.path = TruckPilot.to(world.stream, xy(truck.bay()), xy(site.drop))
		job.back = not saved.is_empty()
		job.path.gone = saved.get("distance", 0.0)


func drive(job: Dictionary, dt: float) -> void:
	var path: TruckPilot = job.path
	if not path:
		return
	if not job.back and not Game.rank("f_second"):
		job.model.hide()
		job.path = null
		for bot in job.crew:
			bot.hide()
		return
	var state := Game.city_state(world.key)
	var site: Crane = job.site
	if path.way.size() < 2:
		job.path = null
		return
	var model: Node3D = job.model
	model.visible = true
	var length := path._sum[-1]
	path.gone = clampf(path.gone + dt * (-18 if job.back else 18), 0, length)
	model.position = place(path, path.gone)
	var delta := place(path, path.gone + 1) - place(path, path.gone - 1)
	model.rotation.y = atan2(-delta.x, -delta.z) + (PI if job.back else 0)
	if job.back:
		state[job.key].distance = path.gone
		if path.gone <= 0:
			world.press_add_all(PackedFloat32Array(state[job.key].cargo))
			state.erase(job.key)
			job.path = null
			model.hide()
	elif path.gone >= length:
		job.wait += dt
		if Game.rank("f_convoy") and site.here() and job.wait < 6:
			collect_stop(job, site, dt)
			return
		for picker in job.crew:
			picker.hide()
		job.wait = 0.0
		state[job.key] = {"site": site.id, "distance": length, "cargo": Array(take(site, Truck.capacity()))}
		job.back = true


## The crew gathers into the crane pile. A truck leaving with a full load
## leaves any remaining scrap there for the next trip.
func collect_stop(job: Dictionary, site: Crane, dt: float) -> void:
	if job.crew.is_empty():
		for i in 3:
			var bot := Mats.model("res://assets/models/robots/picker_0.glb")
			add_child(bot)
			bot.scale *= .55
			job.crew.append(bot)
	var at := site.drop
	var model: Node3D = job.model
	var reach := sin(PI * job.wait / 6)
	for i in 3:
		var bot: Node3D = job.crew[i]
		if not bot.visible or bot.position.distance_to(model.position) > 40:
			bot.position = model.position
		bot.show()
		var offset := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 3) * 6
		var toward: Vector3 = (at + offset - model.position) * (1 if job.wait < 3 else -1)
		bot.rotation.y = atan2(-toward.x, -toward.z)
		var goal := model.position.lerp(at + offset, reach)
		if world.nearest(goal).position.distance_to(goal) > 80:
			bot.position = goal
			bot.position.y = world.trash.support(goal)
		else:
			var motion := goal - bot.position
			motion.y = 0
			bot.position = _travel.move(world.trash, bot.position, motion.limit_length(10 * dt), .25, Travel.STEP, .6, true)
			bot.position.y = move_toward(bot.position.y, _travel.floor_y, dt * 4)
	if job.wait >= 2 and job.wait - dt < 2:
		truck.tools.break_near(at, 8, 2, 6)
	if job.wait >= 3 and job.wait - dt < 3:
		var scrap := world.scrap
		for n in scrap.near_into(_pieces, at, 10, 32):
			scrap.pull_to(_pieces[n], world.bundles.pile_at(at))


func take(c: Crane, room: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([0, 0, 0, 0, 0])
	var b := world.bundles.closest(c.drop, ScrapBundles.JOIN)
	if not b or room <= 0:
		return out
	for m in 5:
		out[m] = minf(room, b.units[m])
		room -= out[m]
		b.units[m] -= out[m]
		b.total -= out[m]
	if b.total < .001:
		world.bundles.recycle(world.bundles.take(b), b.kind)
	return out
