class_name MetroWorld
extends CityWorld
## The whole of Portland as one map. CityStream loads what is near the players, and this keeps what the whole city has in common: the
## healing, the districts and the base.
##
## Healing is kept in squares of 16 m for all of the city. Only squares that are on the way to another value cost time.

const SQUARE := 16.0
const WIDE := 928
const DEEP := 800
const APART := 300.0                 ## metres between two players at most, so that what they load overlaps
const WARN := 250.0
const SPEED := 512                    ## squares for each frame

var stream: CityStream
var street_signs := preload("res://scripts/world/metro/street_signs.gd").new()
var metro: MetroTrash
var ferry := preload("res://scripts/world/metro/river_ferry.gd").new()
var works := preload("res://scripts/world/metro/city_works.gd").new()
var landmarks := {}
var fountain: YardFountain
var projects: PortlandProjects
var _next_post := 0.0
var site_by_patch: Dictionary[Vector3i, LocalBloom] = {}
var sites: Array[LocalBloom] = []
var sites_by_zone := {}
var nearby_sites: Array[LocalBloom] = []

var _open := PackedByteArray()        ## how much of the trash of a square is gone, 0 to 255
var _ground := PackedByteArray()      ## 1 = land
var _lands := 1
var _sum_all := 0.0
var _busy := PackedInt32Array()       ## squares that are not where they will be
var _next := 0
var _waits := PackedByteArray()
var _told := PackedFloat32Array()     ## progress of each district when its squares were last woken
var _squares := {}                    ## district -> all its squares, made when it is first needed


## The folder of the bake. tools/bake-city makes it.
static func folder() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--city="):
			return a.trim_prefix("--city=")
	return "res://city"


func setup(city: String) -> void:
	key = city
	compound = Compound.new()
	compound.restore()
	stream = CityStream.new()
	add_child(stream)
	stream.setup(folder())
	add_child(street_signs)
	await pace(.10)
	var d := MetroDef.new()
	d.key = city
	d.read(stream)
	def = d
	water_level = def.water_level
	_noise.seed = def.seed_ * 7919
	_noise.frequency = .11
	_ground_material = stream.ground_material()
	_ground_material.set_shader_parameter("microdetail", load("res://assets/textures/microdetail.png"))
	_ground_material.set_shader_parameter("shore", water_level)
	_init_heal()
	stream.eyes[0] = Vector2(def.spawn.x, def.spawn.z)
	stream.hurry = true
	_build_sky()
	if _petals:
		_petals.free()
		_petals = null
	flora = MetroFlora.new()
	flora.name = "Flora"
	add_child(flora)
	flora.setup(self)
	while not stream.settled():
		await pace(.30)
		await get_tree().process_frame
	yard = Transform3D(Basis(Vector3.UP, deg_to_rad(def.base_yaw)), Vector3(def.base.x, height_at(def.base.x, def.base.z), def.base.z))
	fx = Fx.new()
	fx.wrecks.world = self
	add_child(fx)
	scrap = ScrapSim.new()
	scrap.world = self
	add_child(scrap)
	bundles = ScrapBundles.new()
	bundles.world = self
	add_child(bundles)
	harvest = Harvest.new()
	harvest.world = self
	add_child(harvest)
	shards = Shards.new()
	shards.world = self
	add_child(shards)
	metro = MetroTrash.new()
	trash = metro
	metro.world = self
	metro.stream = stream
	add_child(metro)
	var st := Game.city_state(key)
	for i in def.zones.size():
		if st.restored.size() <= i:
			st.restored.append(false)
	await metro.generate()
	for z in stream.districts.size():
		sites_by_zone[z] = []
		var hearts: Array = stream.districts[z].hearts
		for i in hearts.size():
			var site := LocalBloom.new()
			site.setup_site(self, z, i, hearts[i])
			sites.append(site)
			sites_by_zone[z].append(site)
	_build_yard()
	ferry.hide()
	add_child(ferry)
	pads_unload = false
	lessons = CleanupShift.new()
	lessons.world = self
	add_child(lessons)
	_build_bay()
	fountain = YardFountain.new()
	fountain.world = self
	fountain.position = yard * Vector3(10, 0, -16)
	add_child(fountain)
	await pace(.81)
	bundles.restore()
	cranes = Cranes.new()
	cranes.world = self
	add_child(cranes)
	cranes.setup()
	school = SchoolSolar.new()
	garden = CommunityGarden.new()
	pipe = RiverPipe.new()
	bell = OldTownBell.new()
	siding = PearlSiding.new()
	repairs.assign([school, garden, pipe, bell, siding])
	for kind in RoadsideStop.Stop.values():
		var stop := RoadsideStop.new(kind)
		stops.append(stop)
		repairs.append(stop)
	for zi in sites_by_zone:
		var id: String = def.zones[zi].id
		if not Landmark.PLANS.has(id):
			continue
		var hall := Landmark.new()
		hall.district = id
		hall.site = sites_by_zone[zi][0]
		landmarks[id] = hall
		repairs.append(hall)
	for site in repairs:
		site.world = self
		add_child(site)
	works.world = self
	add_child(works)
	if unlocked("south_waterfront"):
		ferry.restore_river(self)
	check_outposts()
	_update_projects()
	capsules = MetroCapsules.new()
	capsules.world = self
	add_child(capsules)
	capsules.place()
	milestones = MetroMilestones.new()
	milestones.world = self
	add_child(milestones)
	milestones.setup()
	_warm_heal()
	fauna = MetroFauna.new()
	fauna.name = "Fauna"
	add_child(fauna)
	fauna.call("set_seen", st.species)
	fauna.call("setup", self, key, _spots_near(Vector2(def.spawn.x, def.spawn.z)))
	fauna.connect("splashed", func(pos: Vector3, length: float):
		if player and nearest(pos).position.distance_squared_to(pos) < 3600:
			fx.ripple(pos, length))
	fauna.connect("species_arrived", func(n: String):
		if not n in st.species:
			st.species.append(n)
			if not n in Game.record(key).species:
				Game.record(key).species.append(n)
			species_arrived.emit(n))
	Game.zone_restored.connect(_celebrate)
	stream.field_changed.connect(_cleared)
	await pace(.96)
	_apply_air(true)
	var b := def.bounds
	for w in [[b.get_center().x, b.position.y - 1, b.size.x + 4, 2.0], [b.get_center().x, b.end.y + 1, b.size.x + 4, 2.0],
			[b.position.x - 1, b.get_center().y, 2.0, b.size.y + 4], [b.end.x + 1, b.get_center().y, 2.0, b.size.y + 4]]:
		block(Vector3(w[0], 100, w[1]), Vector3(w[2], 600, w[3]))
	stream.hurry = false
	stream.ready_ = true
	trash.ready_ = true


func unlocked(id: String) -> bool:
	return landmarks.has(id) and landmarks[id].job.on


func arrive(p: Player, at: Vector3) -> void:
	if metro.around_ready(at):
		_take_along(p)
		return
	p.covered.emit(true)
	stream.hurry = true
	await get_tree().process_frame      # the eyes of the stream follow
	var from := Time.get_ticks_msec()
	while is_instance_valid(p) and not metro.around_ready(at) and Time.get_ticks_msec() - from < 20000:
		if metro._scan_t != 0:
			metro._scan()
		await get_tree().process_frame
	stream.hurry = false
	if is_instance_valid(p):
		p.spawn_at(at, p.cam.yaw)
		p.covered.emit(false)
		_take_along(p)


func other(p: Player) -> Player:
	return null if players.size() < 2 else players[0] if players[1] == p else players[1]


func too_far(p: Player, from: Vector3, to: Vector3) -> bool:
	var q := other(p)
	if q == null or q.truck and q.truck == p.truck:
		return false
	var c := Vector2(q.position.x, q.position.z)
	var was := c.distance_to(Vector2(from.x, from.z))
	var now := c.distance_to(Vector2(to.x, to.z))
	if was <= WARN and now > WARN:
		Game.toast.emit("Stay near each other. %d m is the most" % APART, "warn")
	return now > APART and now > was


## Who travels far takes the other player along.
func _take_along(p: Player) -> void:
	var q := other(p)
	if q == null or q.dead or q.flight or Vector2(q.position.x - p.position.x, q.position.z - p.position.z).length() < WARN:
		return
	if q.truck:
		q.truck.speed = 0
		q.truck.leave(q)
	var at := p.position + Vector3(1.3, 0, 0).rotated(Vector3.UP, p.cam.yaw)
	fx.ring(q.position, 2.5, .6, Color(.4, .8, 1, .8))
	q.spawn_at(at, p.cam.yaw)


## A slab beside the Drop-off machine for the truck.
func _build_bay() -> void:
	var slab := Mats.model("res://assets/models/robots/truck_bay.glb")
	var at := yard * Truck.BAY
	slab.position = Vector3(at.x, height_at(at.x, at.z), at.z)
	slab.rotation.y = yard.basis.get_euler().y + Truck.BAY_YAW
	add_child(slab)
	truck = Truck.new()
	truck.world = self
	add_child(truck)


## Places where animals can gather around here.
func _spots_near(at: Vector2) -> Dictionary:
	var out := {"perch": [] as Array[Vector3], "meadow": [] as Array[Vector3], "water": [] as Array[Vector3]}
	for r: float in [12.0, 24.0, 40.0, 60.0, 90.0]:
		for k in 12:
			var p := at + Vector2.from_angle(TAU * (k + r * .1) / 12) * r
			if is_water(p.x, p.y):
				if out.water.size() < 5 and r > 12:
					out.water.append(Vector3(p.x, water_level, p.y))
			elif out.meadow.size() < 8 and natural_at(p.x, p.y) > .5:
				out.meadow.append(Vector3(p.x, height_at(p.x, p.y), p.y))
	if out.meadow.is_empty():
		out.meadow.append(Vector3(at.x, height_at(at.x, at.y), at.y))
	return out


# ---- queries ------------------------------------------------------------------
## The road of a bridge counts for whoever stands on it. What is below it sees the ground.
func height_at(x: float, z: float) -> float:
	if player:
		var up := stream.deck(x, z, nearest(Vector3(x, player.position.y, z)).position.y + 1.5)
		if up > -900:
			return up
	return stream.ground(x, z)


func natural_at(x: float, z: float) -> float:
	var k := stream.kind(x, z)
	return 1.0 if k == CityStream.DIRT or k == CityStream.GRASS else 0.0


func is_water(x: float, z: float) -> bool:
	return height_at(x, z) < water_level - .05


func zone_at(x: float, z: float) -> int:
	var i := stream.zone_at(x, z)
	return i if i != CityStream.NONE else -1


func heal_at(x: float, z: float) -> float:
	var i := _cell(x, z)
	return _heal[i] if i >= 0 else heal


## The average healing within about 40 m.
func life_around(at: Vector3) -> float:
	var sum := 0.0
	for j in range(-2, 3):
		for i in range(-2, 3):
			sum += heal_at(at.x + i * SQUARE, at.z + j * SQUARE)
	return sum / 25


func _cell(x: float, z: float) -> int:
	var cx := floori((x - CityStream.EXTENT.position.x) / SQUARE)
	var cz := floori((z - CityStream.EXTENT.position.y) / SQUARE)
	return cz * WIDE + cx if cx >= 0 and cz >= 0 and cx < WIDE and cz < DEEP else -1


func _centre_of(i: int) -> Vector2:
	return CityStream.EXTENT.position + Vector2(i % WIDE + .5, i / WIDE + .5) * SQUARE


func _district(i: int) -> int:
	return stream.zones[(i / WIDE >> 1) * 464 + (i % WIDE >> 1)]


# ---- healing --------------------------------------------------------------------
func _init_heal() -> void:
	var n := WIDE * DEEP
	for a in [_heal, _boost]:
		a.resize(n)
	for a in [_bytes, _open, _ground, _waits]:
		a.resize(n)
	_told.resize(def.zones.size())
	_lands = 0
	for i in n:
		if stream.heights[i] > water_level + .3:
			_ground[i] = 1
			_lands += 1
	_img = Image.create_from_data(WIDE, DEEP, false, Image.FORMAT_R8, _bytes)
	_tex = ImageTexture.create_from_image(_img)
	var e := CityStream.EXTENT
	RenderingServer.global_shader_parameter_set("heal_map", _tex.get_rid())
	RenderingServer.global_shader_parameter_set("world_rect", Vector4(e.position.x, e.position.y, e.size.x, e.size.y))


## TrashField calls this for each item. Here the fields of the patches count, see _cleared().
func add_mass(_x: float, _z: float, _m: float, _initial: bool) -> void:
	pass


## A piece of trash went. The square heals by how much of its four fields is gone.
func _cleared(c: CityStream.Chunk, q: int, field: int) -> void:
	var at := stream.field_centre(c, q, field)
	var i := _cell(at.x, at.y)
	if i < 0:
		return
	var open := int(stream.cleared(_centre_of(i)) * 255)
	if open > _open[i]:
		_open[i] = open
		_stir(i)


func _stir(i: int) -> void:
	if _waits[i] == 0:
		_waits[i] = 1
		_busy.append(i)


func _restored(z: int) -> bool:
	var done: Array = Game.city_state(key).restored
	return z < done.size() and done[z]


func _target_heal(i: int) -> float:
	var z := _district(i)
	if z == CityStream.NONE:
		return 0.0
	if _restored(z):
		return 1.0
	var p := _zone_progress[z]
	var loc := _open[i] / 255.0
	var t := clampf(maxf(p * p * .5, loc * loc * (.52 * Game.stat.heal_spread + .48 * p)), 0, 1)
	return minf(1.0, t + _boost[i]) if loc > .5 or _boost[i] > .3 else t


func _squares_of(z: int) -> PackedInt32Array:
	if not _squares.has(z):
		var out := PackedInt32Array()
		var at := stream.zones.find(z)
		while at >= 0:
			var i := (at / 464) * 2 * WIDE + (at % 464) * 2
			for k in [i, i + 1, i + WIDE, i + WIDE + 1]:
				if _ground[k]:
					out.append(k)
			at = stream.zones.find(z, at + 1)
		_squares[z] = out
	return _squares[z]


func _warm_heal() -> void:
	_sample_progress()
	_busy.clear()
	_waits.fill(0)
	_sum_all = 0.0
	for z in def.zones.size():
		_told[z] = _zone_progress[z]
		if _zone_progress[z] > 0:
			for i in _squares_of(z):
				_heal[i] = _target_heal(i)
	for i in WIDE * DEEP:
		if _heal[i] > 0:
			_bytes[i] = int(_heal[i] * 255)
			_sum_all += _heal[i]
	heal = _sum_all / _lands
	_push_heal()


func _push_heal() -> void:
	RenderingServer.global_shader_parameter_set("heal_constant", 0.0 if _sum_all == 0 else -1.0)
	_img.set_data(WIDE, DEEP, false, Image.FORMAT_R8, _bytes)
	_tex.update(_img)
	_dirty = false


func _set_heal(i: int, h: float) -> void:
	if _ground[i]:
		_sum_all += h - _heal[i]
	_heal[i] = h
	var b := int(h * 255)
	if _bytes[i] != b:
		_bytes[i] = b
		_dirty = true


func _heal_step(dt: float) -> void:
	for z in _told.size():
		if absf(_zone_progress[z] - _told[z]) > .04 or _zone_progress[z] == 1.0 and _told[z] < 1.0:
			_told[z] = _zone_progress[z]
			for i in _squares_of(z):
				_stir(i)
	var n := mini(SPEED, _busy.size())
	if n == 0:
		return
	var k: float = dt * (_busy.size() / float(n)) * .045 * Game.stat.heal_speed
	var keep := PackedInt32Array()
	for q in n:
		var i := _busy[q]
		var t := _target_heal(i)
		var growth := garden.speed(_centre_of(i)) if garden and t > _heal[i] else 1.0
		var h := move_toward(_heal[i], t, k * growth * (.35 + absf(t - _heal[i])))
		_set_heal(i, h)
		if absf(t - h) > .002:
			keep.append(i)
		else:
			_waits[i] = 0
	_busy = _busy.slice(n)
	_busy.append_array(keep)
	heal = _sum_all / _lands
	Game.city_state(key).heal = heal


## Life runs out from the player who finished the district.
func _bloom(dt: float) -> void:
	for z: int in _blooms.keys():
		_blooms[z] += dt
		var front: float = (_blooms[z] - BLOOM_WAIT) * 45.0
		var mid: Vector2 = Vector2(player.position.x, player.position.z) if player else def.zones[z].pos
		for i in 4 if front > 0 and front < 130 else 0:
			var p := mid + Vector2.from_angle(randf() * TAU) * front
			if natural_at(p.x, p.y) > .5:
				fx._fire("life", Vector3(p.x, height_at(p.x, p.y) + .5, p.y), 3.0)
		var done := true
		for i in _squares_of(z):
			if _heal[i] < 1.0:
				done = false
				if _centre_of(i).distance_squared_to(mid) < front * absf(front):
					_set_heal(i, minf(1.0, _heal[i] + dt * .5))
		if done:
			_blooms.erase(z)


func boost_heal(x: float, z: float, radius: float, amount: float, most := .35) -> void:
	_each(x, z, radius, func(i: int):
		_boost[i] = maxf(_boost[i], minf(most, _boost[i] + amount))
		_stir(i))


func quicken(x: float, z: float, radius: float, step: float) -> void:
	_each(x, z, radius, func(i: int):
		if _heal[i] < _target_heal(i):
			_set_heal(i, minf(_target_heal(i), _heal[i] + step)))


## All squares whose middle is in a circle, and the one below its own middle.
func _each(x: float, z: float, radius: float, act: Callable) -> void:
	var a := (Vector2(x - radius, z - radius) - CityStream.EXTENT.position) / SQUARE
	var b := (Vector2(x + radius, z + radius) - CityStream.EXTENT.position) / SQUARE
	var own := _cell(x, z)
	for j in range(maxi(0, floori(a.y)), mini(DEEP, floori(b.y) + 1)):
		for i in range(maxi(0, floori(a.x)), mini(WIDE, floori(b.x) + 1)):
			var k := j * WIDE + i
			if k == own or _centre_of(k).distance_to(Vector2(x, z)) <= radius:
				act.call(k)


## How well a bloom would take here: 0 under trash, most on cleared ground that is not green yet.
func room(x: float, z: float) -> float:
	var i := _cell(x, z)
	if i < 0 or not _ground[i] or _open[i] <= 127:
		return 0.0
	return _open[i] / 255.0 * (1.0 - .75 * _target_heal(i))


func _update_projects() -> void:
	if Game.shift != 1 or Game.city != key:
		return
	var next := PortlandProjects.new(Game.record(key))
	for i in 4:
		if next.done[i] and (not projects or not projects.done[i]):
			next.build(self, i)
			if projects:
				Game.toast.emit(PortlandProjects.TITLES[i] + " • " + PortlandProjects.REWARDS[i], "sprout")
				fx.life(player.position)
	projects = next


func _celebrate(city: String, zone: int) -> void:
	if city != key:
		return
	_blooms[zone] = 0.0
	harvest.begin(zone)
	metro.finish_district(zone)


## The pad of a district is in the heart nearest to its middle, on dry ground that a robot can reach.
func outpost_point(zi: int) -> Vector2:
	var z: Dictionary = def.zones[zi]
	var was: Vector2 = z.pos
	var at := was
	var least := INF
	for h in z.hearts:
		if h.pos.distance_to(was) < least:
			least = h.pos.distance_to(was)
			at = h.pos
	var best := at
	least = INF
	for i in range(-1, 2):
		for j in range(-1, 2):
			var q := at + Vector2(i, j) * CityStream.PATCH
			var k := CityStream.patch_index(q.x, q.y)
			if k >= 0 and stream.ways[k] > 0 and stream.zones[k] == zi and q.distance_to(at) + (0.0 if stream.ways[k] == 1 else 30.0) < least:
				least = q.distance_to(at) + (0.0 if stream.ways[k] == 1 else 30.0)
				best = q
	return best


func add_pad(zi: int) -> void:
	if zi in pad_of:
		return
	var z: Dictionary = def.zones[zi]
	var was: Vector2 = z.pos
	z.pos = outpost_point(zi)
	super(zi)
	z.pos = was
	open_outpost(zi).refresh()


func open_outpost(zi: int) -> DistrictOutpost:
	if not outposts.has(zi):
		var point := outpost_point(zi)
		var post := DistrictOutpost.new()
		post.world = self
		post.zone = zi
		post.position = Vector3(point.x, stream.ground(point.x, point.y), point.y)
		outposts[zi] = post
		add_child(post)
		if player and not post.repaired() and not Game.city_state(key).restored[zi]:
			Game.toast.emit("%s • Outpost ready to repair on the map" % def.zones[zi].name, "pad")
	return outposts[zi]


func check_outposts() -> void:
	var saved: Dictionary = Game.city_state(key).get("outposts", {})
	for z in def.zones.size():
		if not outposts.has(z) and (def.zones[z].id in saved or trash.zone_progress(z) >= Milestones.MARKS[0]):
			open_outpost(z)
	for site in repairs:
		if site.job.on:
			var z := zone_at(site.position.x, site.position.z)
			if z >= 0:
				open_outpost(z)


func local_site(at: Vector3) -> LocalBloom:
	var patch := CityStream.patch_key(at.x, at.z)
	if site_by_patch.has(patch):
		return site_by_patch[patch]
	var best: LocalBloom
	var distance := 70.0 * 70.0
	for site in nearby_sites:
		var d := site.position.distance_squared_to(at)
		if d < distance:
			best = site
			distance = d
	return best


## Keep the first bench easy to find after a return trip. Once uncovered, its
## normal site marker takes over. Later shifts and the final pile have their own goals.
func opening_site() -> LocalBloom:
	if Game.shift != 1 or not fountain or fountain.cleared < YardFountain.GOAL or not sites_by_zone.has(0):
		return null
	var first: LocalBloom = sites_by_zone[0][0]
	if first.has_bench() or trash.zone_progress(0) >= DistrictPanel.NEAR:
		return null
	return first


func cluster(z: int) -> Vector2:
	var best := Vector2.INF
	var mass := 0.0
	for site: LocalBloom in sites_by_zone[z]:
		for patch: Vector3i in site.patch_mass:
			if site.patch_mass[patch] > mass:
				mass = site.patch_mass[patch]
				best = LocalBloom.middle(patch)
	return best


func _process(dt: float) -> void:
	if is_queued_for_deletion():
		return
	_next_post -= dt
	if _next_post <= 0 and player and trash.ready_:
		check_outposts()
		_update_projects()
		nearby_sites.clear()
		for site in sites:
			var close := nearest(site.position).position.distance_squared_to(site.position) < 145 * 145
			site.update_site(close)
			if close:
				nearby_sites.append(site)
		if Game.diary.file:
			for p in players:
				Game.diary.visit(p, local_site(p.position))
		_next_post = 1.0
	for i in players.size():
		if stream.eyes.size() <= i:
			stream.eyes.append(Vector2.ZERO)
			stream.speeds.append(Vector2.ZERO)
		var p := players[i].position
		stream.eyes[i] = Vector2(p.x, p.z)
		stream.speeds[i] = Vector2(players[i].velocity.x, players[i].velocity.z)
	street_signs.update_near(stream, dt)
	super(dt)
