class_name CityWorld
extends Node3D
## Builds a city from its CityDef and runs its healing. See docs/ARCHITECTURE.md.

signal species_arrived(name: String)
signal compound_asked                 ## a player wants the Compound screen
signal machine_bought(id: String)      ## on the Compound screen
signal progress(share: float)         ## while loading, 0 to 1

const CELL := 2.0                     ## side of a cell of the healing grid, m
const SWEEP := 128                    ## cells in a row that heal at full pace around the player; the others take their turn

var def: CityDef
var plan: CityPlan
var half := 128.0                     ## half the side of the world square, m
var cells := 128                      ## cells of the healing grid in a row
var key := ""
var heal := 0.0
var water_level := -100.0
var spots := {"perch": [] as Array[Vector3], "meadow": [] as Array[Vector3], "water": [] as Array[Vector3]}
var trash: TrashField
var milestones: Milestones
var scrap: ScrapSim
var fx: Fx
var flora: Node3D
var fauna: Node3D
var player: Node3D
var players: Array[Player] = []       ## more than one in split screen
var yard := Transform3D()             ## the space of the base: x = 0 is the belt, and it runs towards +z
var dropoff: Dropoff                  ## where all scrap comes in
var reclaimer: Reclaimer              ## at the other end of the belt
var charge: ChargeZone                ## in front of the Drop-off machine
var pad_zones: Array[ChargeZone] = []
var shards: Shards
var bundles: ScrapBundles
var harvest: Harvest
var capsules: Capsules
var compound: Compound
var sort_belt: SortBelt
var bots: BotManager                  ## once the robots are here
var rally := Rally.new()               ## where the player called the bots
var sowers: Array[Vector3] = []
var pads: Array[Vector3] = []
var pad_of: Array[int] = []            ## the district of each pad

var _noise := FastNoiseLite.new()
var _heal := PackedFloat32Array()
var _boost := PackedFloat32Array()
var _mass0 := PackedFloat32Array()
var _mass := PackedFloat32Array()
var _zone_of := PackedByteArray()
var _zone_w := PackedFloat32Array()
var _land := PackedByteArray()
var _bytes := PackedByteArray()
var _img: Image
var _tex: ImageTexture
var _cursor := 0                      ## of the sweep near the player
var _far_cursor := 0                  ## of the one through the rest of a large city
var _near := Rect2i()                 ## cells of the running sweep near the player
var _changed := Rect2i()              ## cells that changed since the shaders last saw them
var _sweeps := 0
var _dirty := true
var _sum := 0.0
var _sum_n := 0
var _env: Environment
var _sky: ShaderMaterial
var _sun: DirectionalLight3D
var _lamps: Array = []
var _petals: GPUParticles3D
var _local_life := 0.0
var _air_mix := -1.0
var _exposure := 1.15      ## before the player's Brightness setting
var _rain: GPUParticles3D
var _ash: GPUParticles3D
var _motes: GPUParticles3D
var _many := {}
var _t := 0.0
var _drawn := 0                       ## while loading: when the last frame went through, ms


static func load_def(city: String) -> CityDef:
	var path := "res://scripts/world/cities/%s.gd" % city
	var d: CityDef = load(path).new() if ResourceLoader.exists(path) else load("res://scripts/world/cities/portland.gd").new()
	d.key = city
	return d


## Loading: report how much is done, and let a frame through if the last one is old. The shares below are
## measured times, so the bar runs evenly. Nothing in the city acts until setup() is over.
func pace(share: float) -> void:
	progress.emit(share)
	if Time.get_ticks_msec() - _drawn > 80:
		await get_tree().process_frame
		_drawn = Time.get_ticks_msec()


func setup(city: String) -> void:
	key = city
	compound = Compound.new()
	compound.restore()
	def = load_def(city)
	half = def.half
	await pace(.002)
	plan = CityPlan.of(def)
	cells = plan.cells
	water_level = def.water_level
	_noise.seed = def.seed_ * 7919
	_noise.frequency = .11
	_init_heal()
	await pace(.01)
	_build_terrain()
	await pace(.05)
	_build_sky()
	flora = Flora.new()
	flora.name = "Flora"
	add_child(flora)
	if "world" in flora:
		flora.set("world", self)
	def.build(self)
	await pace(.10)
	_flush_many()
	_flush_wreckage()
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
	trash = TrashField.new()
	trash.world = self
	add_child(trash)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await trash.generate()
	_build_yard()
	await pace(.81)
	bundles.restore()
	flora.call("scatter_grass", Rect2(def.bounds.position - Vector2(10, 10), def.bounds.size + Vector2(20, 20)), .42, natural_at)
	await pace(.84)
	flora.call("commit")
	await pace(.92)
	var st := Game.city_state(key)
	for i in def.zones.size():
		if st.restored.size() <= i:
			st.restored.append(false)
	capsules = Capsules.new()
	capsules.world = self
	add_child(capsules)
	capsules.place()
	milestones = Milestones.new()
	milestones.world = self
	add_child(milestones)
	milestones.setup()
	_warm_heal()
	if ResourceLoader.exists("res://scripts/world/fauna.gd"):
		fauna = load("res://scripts/world/fauna.gd").new()
		fauna.name = "Fauna"
		add_child(fauna)
		fauna.call("set_seen", st.species)
		fauna.call("setup", self, key, spots)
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
	await pace(.96)
	_apply_air(true)
	# World edge: invisible walls.
	var b := def.bounds
	for w in [[b.get_center().x, b.position.y - 1, b.size.x + 4, 2.0], [b.get_center().x, b.end.y + 1, b.size.x + 4, 2.0],
			[b.position.x - 1, b.get_center().y, 2.0, b.size.y + 4], [b.end.x + 1, b.get_center().y, 2.0, b.size.y + 4]]:
		block(Vector3(w[0], 20, w[1]), Vector3(w[2], 80, w[3]))
	trash.ready_ = true


# ---- the press ----------------------------------------------------------------------------
var _income_t := 0.0


## Everything that players, bots and Relay Pads deliver.
func press_add(m: int, u: float) -> void:
	compound.route(m, u, heal)


func press_add_all(a: PackedFloat32Array) -> void:
	for m in 5:
		press_add(m, a[m])


func _press(dt: float) -> void:
	_income_t += dt
	if _income_t >= 1.0:
		_income_t -= 1.0
		var w := Game.passive_income()
		if w > 0:
			Game.add_watts(w)
	Sfx.loop("press_loop", compound.waiting() > .01 and player != null and nearest(reclaimer.position).position.distance_to(reclaimer.position) < 26, -14)
	reclaimer.busy = compound.waiting() > .01
	compound.work(dt)
	var n := compound.press(dt, heal)
	if n > 0 and Game.stat.charge_on_deposit > 0:
		for p in players:
			p.battery = minf(Game.stat.battery, p.battery + n * Game.stat.charge_on_deposit)
	var bale := compound.bale()
	if not bale.is_empty():
		reclaimer.bale(bale.m, clampf(log(1.0 + bale.units) / 5.0, 0, 1), bale.watts)


## Before the robots leave, to another city or to the title: what the press and the belt still hold is paid now, and what they and the
## bots carry waits here in a bundle.
func pack_up() -> void:
	harvest.settle()
	for p in players:
		p.unloader.finish()
		for m in 5:
			if p.hopper[m] > 0:
				bundles.add(p.position, m, p.hopper[m])
		p.hopper.fill(0)
		p.carried = 0
	for b in bots.bots if bots else []:
		for m in 5:
			if b.load_[m] > 0:
				bundles.add(b.position, m, b.load_[m])
		b.load_.fill(0)
		b.amount = 0
		b.state = "seek"
	compound.settle(heal)


## Writes all scrap of this city into Game, wherever it is now. Changes nothing here, so an autosave can do it too.
func store_scrap() -> void:
	var landing := PackedFloat32Array([0, 0, 0, 0, 0])
	var carried := []      # [where, units]
	for p in players:
		carried.append([p.position, p.hopper])
		carried.append([p.position, p.unloader.in_hands()])
		for a in p.unloader.flying:
			for m in 5:
				landing[m] += a.units[m]
	for b in bots.bots if bots else []:
		carried.append([b.position, b.load_])
	bundles.store(carried)
	compound.store(landing)


## Cosmetic: a piece of scrap of material m arcs from a to b. chew: it falls into the Drop-off machine.
func toss(a: Vector3, b: Vector3, m := -1, chew := false, big := 1.0) -> void:
	scrap.toss(a, b, m if m >= 0 else randi() % 5, chew, big)


## The base: the Drop-off machine, the belt with the bays, and the Reclaimer at its end. It is built after the trash, which is placed
## around what stands there already: anything built earlier would move it, and old saves would clear the wrong items.
func _build_yard() -> void:
	dropoff = Dropoff.new()
	dropoff.world = self
	reclaimer = Reclaimer.new()
	reclaimer.world = self
	for part in [[dropoff, Dropoff.AT], [reclaimer, Reclaimer.AT]]:
		var at: Vector3 = yard * part[1]
		part[0].position = Vector3(at.x, height_at(at.x, at.z), at.z)
		part[0].rotation_degrees.y = def.base_yaw
		add_child(part[0])
	reclaimer.burned.connect(func(watts: float, at: Vector3):
		if player and nearest(reclaimer.position).position.distance_to(reclaimer.position) < 30:
			fx.number(Vector3(at.x, reclaimer.position.y + 2.3, at.z), "+%s W" % Game.fmt(watts), Color(1, .78, .35), true))
	block(dropoff.to_global(Vector3(0, 1.1, -.05)), Vector3(2.7, 2.2, 1.6), def.base_yaw)
	for b in [[Vector3(-.6, 2.1, .35), Vector3(3.4, 4.2, 3.3)], [Vector3(2.42, 1.4, -.9), Vector3(.9, 2.8, 1.5)], [Vector3(1.45, .4, -.9), Vector3(1.1, .8, 1.1)]]:
		block(reclaimer.to_global(b[0]), b[1], def.base_yaw)      # body, furnace, chute
	charge = ChargeZone.make(self, dropoff.to_global(Dropoff.RING), Data.CHARGE_R, true)
	var plate := Mats.model("res://assets/models/robots/unload_plate.glb")
	plate.position = dropoff.to_global(Dropoff.PLATE + Vector3(0, .05, 0))
	plate.rotation.y = dropoff.rotation.y
	add_child(plate)
	# Two lamps at the Drop-off machine, and one at the Reclaimer that shines along the belt.
	for lamp in [[dropoff, Vector3(-1.0, 3.4, -.1), -14.0], [dropoff, Vector3(1.0, 3.4, -.1), 14.0], [reclaimer, Vector3(-.6, 3.6, -1.6), 0.0]]:
		var spot := SpotLight3D.new()
		spot.position = lamp[0].to_global(lamp[1])
		spot.rotation_degrees = Vector3(-35, def.base_yaw - lamp[2], 0)
		spot.light_color = Color(1, .72, .42)
		spot.light_energy = 9
		spot.spot_range = 17
		spot.spot_angle = 46
		spot.light_volumetric_fog_energy = 1.5
		add_child(spot)
	sort_belt = SortBelt.new()
	sort_belt.world = self
	add_child(sort_belt)


## What a large city has outside its core. TrashField asks for it once the core is filled.
func build_rest() -> void:
	def.build_rest(self)
	_flush_many()
	_flush_wreckage()
	await get_tree().physics_frame
	await get_tree().physics_frame


## The nearest place where nothing of the base stands. Saves from before the Drop-off machine can hold scrap where something stands now.
func beside_yard(at: Vector3) -> Vector3:
	var p := yard.affine_inverse() * at
	if absf(p.x) > 3.6 or p.z < Dropoff.AT.z - 1.0 or p.z > Reclaimer.AT.z + 2.4:
		return at
	return yard * Vector3(3.8 if p.x > 0 else -3.8, p.y, p.z)


func add_pad(zi: int) -> void:
	var z: Vector2 = def.zones[zi].pos
	var at := Vector3(z.x, height_at(z.x, z.y), z.y)
	for r in 12:   # find a dry, open spot near the middle of the district
		if not is_water(at.x, at.z):
			break
		at.x = lerpf(at.x, def.base.x, .1)
		at.z = lerpf(at.z, def.base.z, .1)
		at.y = height_at(at.x, at.z)
	pads.append(at)
	pad_of.append(zi)
	pad_zones.append(ChargeZone.make(self, at, Player.PAD_R, false))
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.5
	c.bottom_radius = 1.65
	c.height = .16
	m.mesh = c
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(.075, .07, .065)
	mt.metallic = .5
	mt.roughness = .55
	m.material_override = mt
	m.position = at + Vector3(0, .06, 0)
	add_child(m)
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 1.22
	t.outer_radius = 1.30
	t.rings = 48
	t.ring_segments = 6
	ring.mesh = t
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color.BLACK
	glow.emission_enabled = true
	glow.emission = Color(.25, .85, .9)
	glow.emission_energy_multiplier = 1.6
	ring.material_override = glow
	ring.position.y = .075
	m.add_child(ring)
	var l := OmniLight3D.new()
	l.light_color = Color(.3, .9, .95)
	l.light_energy = .35
	l.omni_range = 3.5
	l.position.y = .7
	m.add_child(l)


# ---- queries ------------------------------------------------------------------
## The player closest to a place.
func nearest(at: Vector3) -> Player:
	var best: Player = player
	for p in players:
		if p.position.distance_squared_to(at) < best.position.distance_squared_to(at):
			best = p
	return best


## The music makes room for something big at this place, less so when it is far from every robot.
func duck_music(at: Vector3, db: float) -> void:
	if player:
		Sfx.duck(db * (1.0 - smoothstep(15, 45, nearest(at).position.distance_to(at))))


func height_at(x: float, z: float) -> float:
	return def.height(x, z)


func natural_at(x: float, z: float) -> float:
	if def.height(x, z) < water_level + .15:
		return 0.0
	var g := def.ground(x, z)
	return clampf(1.0 - g.r - g.g - g.b, 0, 1)


func is_water(x: float, z: float) -> bool:
	return def.height(x, z) < water_level


func heal_at(x: float, z: float) -> float:
	var i := _cell(x, z)
	return _heal[i] if i >= 0 else heal


func _cell(x: float, z: float) -> int:
	var cx := int((x + half) / CELL)
	var cz := int((z + half) / CELL)
	return cz * cells + cx if cx >= 0 and cz >= 0 and cx < cells and cz < cells else -1


func zone_at(x: float, z: float) -> int:
	var best := -1
	var bd := INF
	for i in def.zones.size():
		var d := Vector2(x, z).distance_to(def.zones[i].pos) / float(def.zones[i].radius)
		if d < bd:
			bd = d
			best = i
	return best if bd < 1.35 else -1


# ---- builder API (used by CityDef.build) ----------------------------------------
func city_model(model: String) -> String:
	return "res://assets/models/cities/%s/%s.glb" % [key, model]


## Place one model. collide: "box" (its bounding box), "mesh" (exact) or "none". y is above the ground unless absolute.
func place(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0, collide := "box", absolute := false) -> Node3D:
	var n := Mats.model(city_model(model), Mats.surf("arch", {"ivy": .84}))
	n.position = pos if absolute else Vector3(pos.x, height_at(pos.x, pos.z) + pos.y, pos.z)
	n.rotation_degrees.y = yaw
	n.scale = Vector3.ONE * scale_
	add_child(n)
	if collide != "none":
		for mi in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			var body := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			if collide == "mesh":
				cs.shape = mi.mesh.create_trimesh_shape()
				cs.shape.backface_collision = true
			else:
				var bb: AABB = def.collision_boxes.get(model, mi.mesh.get_aabb())
				var bx := BoxShape3D.new()
				bx.size = bb.size
				cs.shape = bx
				cs.position = bb.get_center()
			body.add_child(cs)
			mi.add_child(body)
	return n


## Something people bring back: absent in the ruins, it comes up once the place has healed. radius: collision, 0 for none.
func renew(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0, radius := 0.0) -> void:
	var n := Mats.model(city_model(model), Mats.surf("street", {"grime": .4}))
	n.position = Vector3(pos.x, height_at(pos.x, pos.z) + pos.y, pos.z)
	n.rotation_degrees.y = yaw
	n.visible = false
	add_child(n)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
		mi.visibility_range_end = 120
	var body: StaticBody3D
	if radius > 0:
		body = StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = CylinderShape3D.new()
		cs.shape.radius = radius
		cs.shape.height = 3
		cs.position.y = 1.5
		body.add_child(cs)
		body.position = n.position
		body.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(body)
	_renewed.append({"n": n, "size": scale_, "v": 0.0, "body": body})


## A building that stands in ruins until its surroundings heal. Uses <model>_ruin next to <model>.
func place_ruined(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0) -> Node3D:
	var whole := place(model, pos, yaw, scale_)
	if not ResourceLoader.exists(city_model(model + "_ruin")):
		return whole
	var ruin := place(model + "_ruin", pos, yaw, scale_, "none")
	var bb: AABB = Mats.mesh(city_model(model)).get_aabb()
	# Look up the healing in front of the facade: the cells below the house itself never held trash.
	var at := whole.position + whole.basis * Vector3(bb.get_center().x, 0, bb.position.z - 5.0)
	_rebuilds.append({"at": at, "whole": whole, "ruin": ruin, "box": bb, "tall": bb.size.y * scale_, "built": -1.0, "far": false})
	_set_built(_rebuilds[-1], 0.0)
	return whole

var _renewed: Array[Dictionary] = []
var _rebuilds: Array[Dictionary] = []
var _mend_hold := false   ## development only


func _built_mat(far: bool, half: String) -> Material:
	var p := {"tex_scale": .35} if far else {"ivy": .84}
	if half == "":
		return Mats.surf("far" if far else "arch", p)
	p.whole = half == "rebuild_whole"
	return Mats.surf(half + ("_far" if far else ""), p)


func _set_built(r: Dictionary, v: float) -> void:
	if is_equal_approx(r.built, v):
		return
	var was: float = r.built
	r.built = v
	var mid := v > .001 and v < .999
	for q in [[r.ruin, "rebuild_ruin", v < .999], [r.whole, "rebuild_whole", v > .001]]:
		q[0].visible = q[2]
		for m in q[0].find_children("*", "MeshInstance3D", true, false) + ([q[0]] if q[0] is MeshInstance3D else []):
			if mid != (was > .001 and was < .999) or was < 0:
				m.material_override = _built_mat(r.far, q[1] if mid else "")
			if mid:
				m.set_instance_shader_parameter("built", v)
				m.set_instance_shader_parameter("foot", r.at.y)
				m.set_instance_shader_parameter("tall", r.tall)


## Wreckage on the ground: broken slabs, toppled lamps. Sinks away as the place heals. y is above the ground, tilt in degrees.
## model: a name in assets/models/ruins, or a full path. radius: cylinder collider, 0 = none, -1 = the shape of the mesh.
func ruin_prop(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0, radius := 0.0, tilt := Vector2.ZERO) -> void:
	var path := model if model.begins_with("res://") else "res://assets/models/ruins/%s.glb" % model
	if not _wreckage.has(path):
		_wreckage[path] = []
	var b := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(tilt.x)) * Basis(Vector3.BACK, deg_to_rad(tilt.y))
	var p := Vector3(pos.x, height_at(pos.x, pos.z) + pos.y, pos.z)
	var body: StaticBody3D = null
	if radius != 0:
		body = StaticBody3D.new()
		var cs := CollisionShape3D.new()
		if radius < 0:
			cs.shape = Mats.mesh(path).create_trimesh_shape()
			body.basis = b.scaled(Vector3.ONE * scale_)
		else:
			cs.shape = CylinderShape3D.new()
			cs.shape.radius = radius
			cs.shape.height = 3
			cs.position.y = 1.5
		body.add_child(cs)
		body.position = p
		add_child(body)
	_wreckage[path].append({"x": Transform3D(b.scaled(Vector3.ONE * scale_), p), "body": body, "gone": 0.0, "id": path.get_file().get_basename(), "path": path, "n": _wreckage[path].size(), "item": -1, "broken": false})

var _wreckage := {}
# Keep authoring order in _wreckage for save IDs. Only draw slots move.
const PROP_CELL := 48.0


func _prop_batches(mesh: Mesh, entries: Array, wrecks: bool) -> void:
	var cells := {}
	for entry in entries:
		var x: Transform3D = entry.x if wrecks else entry
		var cell := Vector2i(floori(x.origin.x / PROP_CELL), floori(x.origin.z / PROP_CELL))
		cells.get_or_add(cell, []).append(entry)
	for cell in cells:
		var group: Array = cells[cell]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = group.size()
		mm.visible_instance_count = group.size()
		for i in group.size():
			var entry = group[i]
			if wrecks:
				entry.batch = mm
				entry.slot = i
				mm.set_instance_transform(i, entry.x)
			else:
				mm.set_instance_transform(i, entry)
		if wrecks:
			# Store indices into the path list, avoiding a reference cycle.
			var ids: Array[int] = []
			for w in group:
				ids.append(w.n)
			mm.set_meta("ids", ids)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf("arch", {"ivy": .84})
		add_child(mi)


func _flush_wreckage() -> void:
	for path in _wreckage:
		if not ResourceLoader.exists(path):
			push_warning("Missing ruin model " + path)
			continue
		_prop_batches(Mats.mesh(path), _wreckage[path].filter(func(w): return not w.has("batch")), true)


func _wreck_visible(w: Dictionary, show_piece: bool) -> void:
	if (w.slot >= 0) == show_piece:
		return
	var mm: MultiMesh = w.batch
	var ids: Array[int] = mm.get_meta("ids")
	var n := mm.visible_instance_count
	if show_piece:
		w.slot = n
		ids[n] = w.n
		mm.visible_instance_count = n + 1
	else:
		n -= 1
		if w.slot != n:
			ids[w.slot] = ids[n]
			_wreckage[w.path][ids[n]].slot = w.slot
			mm.set_instance_transform(w.slot, mm.get_instance_transform(n))
		w.slot = -1
		mm.visible_instance_count = n


## Shakes a piece of wreckage that was hit.
func wreck_shake(w: Dictionary, by: Vector3) -> void:
	if w.has("batch") and not w.broken and w.gone < .01:
		var x: Transform3D = w.x
		x.origin += by
		w.batch.set_instance_transform(w.slot, x)


func wreck_break(w: Dictionary) -> void:
	w.broken = true
	if w.has("batch"):
		_wreck_visible(w, false)
	if w.body:
		w.body.queue_free()
		w.body = null


## Buildings rise and wreckage sinks. Called a few times per second.
func _mend(dt: float, snap := false) -> void:
	if _mend_hold:
		return
	for r in _rebuilds:
		var h := smoothstep(.25, .85, heal) if r.far else smoothstep(.42, .80, heal_at(r.at.x, r.at.z))
		if absf(h - r.built) > .002:
			if not snap and r.built <= .001 and h > 0 and player and nearest(r.at).position.distance_to(r.at) < 60:
				Sfx.play_at("bot_build", r.at + Vector3(0, 4, 0), -6, .6)
			_set_built(r, h if snap else move_toward(r.built, h, dt * .16))
	for r in _renewed:
		var h := smoothstep(.72, .90, heal_at(r.n.position.x, r.n.position.z))
		if absf(h - r.v) < .002:
			continue
		r.v = h if snap else move_toward(r.v, h, dt * .7)
		r.n.visible = r.v > .01
		r.n.scale = Vector3.ONE * r.size * maxf(.01, r.v + sin(r.v * PI) * .12)      # a little past its size, then settles
		if r.body:
			r.body.process_mode = Node.PROCESS_MODE_INHERIT if r.v > .5 else Node.PROCESS_MODE_DISABLED
	for path in _wreckage:
		var l: Array = _wreckage[path]
		for i in l.size():
			var w: Dictionary = l[i]
			if w.broken or not w.has("batch"):
				continue
			var goal := smoothstep(.30, .62, heal_at(w.x.origin.x, w.x.origin.z))
			if goal == w.gone or (goal < 1.0 and absf(goal - w.gone) < .004):
				continue
			w.gone = goal if snap else move_toward(w.gone, goal, dt * .3)
			if w.gone > .3 and w.item >= 0 and trash:
				trash.sink(w.item)
				w.item = -1
			var x: Transform3D = w.x
			x.origin.y -= w.gone * 3.5
			x.basis = x.basis.scaled(Vector3.ONE * maxf(.001, 1.0 - w.gone * w.gone))
			_wreck_visible(w, w.gone < 1.0)
			if w.slot >= 0:
				w.batch.set_instance_transform(w.slot, x)
			if w.body:
				w.body.process_mode = Node.PROCESS_MODE_DISABLED if w.gone > .4 else Node.PROCESS_MODE_INHERIT


## Distant scenery: no collision, no shadow, no ivy.
## With a <model>_ruin next to it, it starts as the ruin and is rebuilt as the whole city heals.
func backdrop(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0) -> Node3D:
	var n := _far(model, pos, yaw, scale_)
	if ResourceLoader.exists(city_model(model + "_ruin")):
		var tall: float = Mats.mesh(city_model(model)).get_aabb().size.y * scale_
		_rebuilds.append({"at": pos, "whole": n, "ruin": _far(model + "_ruin", pos, yaw, scale_), "tall": tall, "built": -1.0, "far": true})
		_set_built(_rebuilds[-1], 0.0)
	return n


func _far(model: String, pos: Vector3, yaw: float, scale_: float) -> Node3D:
	var n := Mats.model(city_model(model), Mats.surf("far", {"tex_scale": .35}), false)
	n.position = pos
	n.rotation_degrees.y = yaw
	n.scale = Vector3.ONE * scale_
	add_child(n)
	return n


## Many copies of a small prop, drawn in one call. y is above the ground. radius > 0 adds a cylinder collider.
func many(model: String, pos: Vector3, yaw := 0.0, scale_ := 1.0, radius := 0.0, absolute := false) -> void:
	var p := pos if absolute else Vector3(pos.x, height_at(pos.x, pos.z) + pos.y, pos.z)
	if not _many.has(model):
		_many[model] = []
	_many[model].append(Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)).scaled(Vector3.ONE * scale_), p))
	if radius > 0:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = CylinderShape3D.new()
		cs.shape.radius = radius
		cs.shape.height = 5
		cs.position.y = 2.5
		body.add_child(cs)
		body.position = p
		add_child(body)


func _flush_many() -> void:
	for m in _many:
		_prop_batches(Mats.mesh(city_model(m)), _many[m], false)
	_many.clear()


## Invisible box collider.
func block(center: Vector3, size: Vector3, yaw := 0.0) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	body.add_child(cs)
	body.position = center
	body.rotation_degrees.y = yaw
	add_child(body)


## Painted line on the ground: lane markings, crossings, kerbs (thickness > 0.03).
func strip(a: Vector2, b: Vector2, width: float, color := Color(.62, .60, .52), layer := 0, thick := .02) -> void:
	var L := a.distance_to(b)
	var n := maxi(1, int(L / 4))
	for i in n:
		var p := a.lerp(b, (i + .5) / n)
		var k := "strip_%s_%s_%s" % [color.to_html(), layer, thick]
		if not _strips.has(k):
			_strips[k] = [color, layer, thick, []]
		var dir := (b - a).normalized()
		var h0 := height_at(p.x - dir.x * .5, p.y - dir.y * .5)
		var h1 := height_at(p.x + dir.x * .5, p.y + dir.y * .5)
		var f := Vector3(dir.x, h1 - h0, dir.y).normalized()
		var r := f.cross(Vector3.UP).normalized()
		_strips[k][3].append(Transform3D(Basis(r * width, r.cross(f), -f * (L / n)), Vector3(p.x, height_at(p.x, p.y) + thick * .5, p.y)))
	if _strips.size() and not _strip_pending:
		_strip_pending = true
		_flush_strips.call_deferred()

var _strips := {}
var _strip_pending := false


func _flush_strips() -> void:
	_strip_pending = false
	for k in _strips:
		var s: Array = _strips[k]
		var box := BoxMesh.new()
		box.size = Vector3(1, s[2], 1)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var arr := box.get_mesh_arrays()
		for i in arr[Mesh.ARRAY_INDEX]:
			st.set_normal(arr[Mesh.ARRAY_NORMAL][i])
			st.set_uv(Vector2((s[1] + .5) / 16.0, 0))
			st.set_color(Color(s[0], 1))
			st.add_vertex(arr[Mesh.ARRAY_VERTEX][i])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		st.index()
		mm.mesh = st.commit()
		mm.instance_count = s[3].size()
		for i in s[3].size():
			mm.set_instance_transform(i, s[3][i])
			mm.set_instance_custom_data(i, Color(0, 0, fmod(i * .37, 1.0) * 5, 0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_strips.clear()


## A light that comes back on when its surroundings have healed. y is above the ground.
func lamp(pos: Vector3, color := Color(1, .75, .45), energy := 4.0, range_ := 12.0) -> void:
	var l := OmniLight3D.new()
	l.position = pos + Vector3(0, height_at(pos.x, pos.z), 0)
	l.light_color = color
	l.light_energy = 0
	l.omni_range = range_
	l.visible = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 60
	add_child(l)
	_lamps.append([l, energy])


func tree(kind: String, x: float, z: float, scale_ := 1.0, yaw := -1.0, trunk_radius := -1.0) -> void:
	var y := yaw if yaw >= 0 else fmod(absf(x * 37.1 + z * 91.7), 360.0)
	flora.call("add_tree", kind, Vector3(x, height_at(x, z), z), deg_to_rad(y), scale_)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = CylinderShape3D.new()
	cs.shape.radius = trunk_radius if trunk_radius > 0 else .35 * scale_
	cs.shape.height = 4
	cs.position.y = 2
	body.add_child(cs)
	body.position = Vector3(x, height_at(x, z), z)
	add_child(body)


func plant(kind: String, x: float, z: float, scale_ := 1.0, yaw := -1.0) -> void:
	if def.in_yard(x, z):
		return
	flora.call("add_plant", kind, Vector3(x, height_at(x, z), z), deg_to_rad(yaw if yaw >= 0 else fmod(absf(x * 57.1 + z * 31.7), 360.0)), scale_)


## Where animals may gather. kind: "perch" (roofs, rails, absolute y), "meadow" or "water".
func spot(kind: String, pos: Vector3) -> void:
	spots[kind].append(pos)


## Mountain of garbage on the horizon. It sinks and turns into a green hill as the whole city heals.
func garbage_hill(x: float, z: float, radius: float, h: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = heap_mesh(radius, h, x * 13 + z, 40, 16)
	mi.material_override = _heap_mat(true)
	mi.position = Vector3(x, minf(height_at(x, z), 2) - .5, z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---- heaps ------------------------------------------------------------------------
func heap_profile(dx: float, dz: float, radius: float, sd: float) -> float:
	var wob := _noise.get_noise_2d(dx * 1.1 + sd, dz * 1.1 - sd)
	var d := sqrt(dx * dx + dz * dz) / radius + wob * .22
	if d >= 1.0:
		return 0.0
	var k := 1.0 - d * d
	return maxf(0, k * sqrt(k) * (1.0 + _noise.get_noise_2d(dx * 2.3 - sd, dz * 2.3 + sd) * .55))


func heap_mesh(radius: float, h: float, sd: float, seg := 28, rings := 10, land := Callable()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings + 1:
		for s in seg:
			var a := TAU * s / seg
			var q := pow(float(r) / rings, .8) * radius * 1.25
			var x := cos(a) * q
			var z := sin(a) * q
			st.add_vertex(Vector3(x, heap_profile(x, z, radius, sd) * h - (.25 if r == rings else 0.0) if land.is_null() else land.call(x, z), z))
	for r in rings:
		for s in seg:
			var a := r * seg + s
			var b := r * seg + (s + 1) % seg
			# Ring zero collapses to a single point. Its first triangle
			# has no area, even after sampling the pile height texture.
			if r > 0:
				st.add_index(a)
				st.add_index(b)
				st.add_index(a + seg)
			st.add_index(b)
			st.add_index(b + seg)
			st.add_index(a + seg)
	st.generate_normals()
	return st.commit()


var _ground_material: ShaderMaterial
var _heap_mats := {}
func _heap_mat(far: bool) -> ShaderMaterial:
	if not _heap_mats.has(far):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/heap.gdshader")
		m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
		m.set_shader_parameter("surf_detail", load("res://assets/textures/surf_detail.png"))
		m.set_shader_parameter("far", far)
		_heap_mats[far] = m
	return _heap_mats[far]


# ---- terrain, water, sky -------------------------------------------------------------
const TERRAIN_FAR := 200.0            ## m from which a tile uses its simple mesh

func _build_terrain() -> void:
	var m := ShaderMaterial.new()
	_ground_material = m
	m.shader = load("res://shaders/ground.gdshader")
	m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
	m.set_shader_parameter("surf_detail", load("res://assets/textures/surf_detail.png"))
	m.set_shader_parameter("microdetail", load("res://assets/textures/microdetail.png"))
	m.set_shader_parameter("control", plan.control)
	m.set_shader_parameter("shore", water_level)
	m.set_shader_parameter("cherry_walk", key == "portland")
	var n := plan.tiles()
	for tz in n:
		for tx in n:
			var near := _ground_tile(tx * CityPlan.TILE, tz * CityPlan.TILE, 2)
			if n > 2:
				near.visibility_range_end = TERRAIN_FAR
				_ground_tile(tx * CityPlan.TILE, tz * CityPlan.TILE, 8).visibility_range_begin = TERRAIN_FAR
	_ground_skirt()
	if water_level > -50:
		var pm := PlaneMesh.new()
		pm.size = Vector2(3000, 3000)
		pm.subdivide_width = 2
		pm.subdivide_depth = 2
		var w := MeshInstance3D.new()
		w.mesh = pm
		w.position.y = water_level
		var wm := ShaderMaterial.new()
		wm.shader = load("res://shaders/water.gdshader")
		wm.set_shader_parameter("clean_color", def.water_color)
		wm.set_shader_parameter("portland", key == "portland")
		w.material_override = wm
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(w)


## One tile of the ground with a vertex every `step` metres. x0 and z0 count from the corner of the world square.
func _ground_tile(x0: int, z0: int, step: int) -> MeshInstance3D:
	var n := CityPlan.TILE / step
	var mid := Vector3(x0 + CityPlan.TILE * .5 - half, 0, z0 + CityPlan.TILE * .5 - half)
	var st := PackedVector3Array()
	var nr := PackedVector3Array()
	var ix := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var a := x0 + i * step
			var b := z0 + j * step
			st.append(Vector3(a - half, plan.land_at(a, b), b - half) - mid)
			nr.append(Vector3(plan.land_at(a - 1, b) - plan.land_at(a + 1, b), 2, plan.land_at(a, b - 1) - plan.land_at(a, b + 1)).normalized())
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			ix.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	if step > 2:      # a rim that hangs down hides the gap to a finer neighbour
		for edge in [[0, 1], [n * (n + 1), 1], [0, n + 1], [n, n + 1]]:
			for k in n:
				var a: int = edge[0] + k * edge[1]
				var b: int = a + edge[1]
				var c := st.size()
				st.append_array([st[a] - Vector3(0, 1.5, 0), st[b] - Vector3(0, 1.5, 0)])
				nr.append_array([nr[a], nr[b]])
				ix.append_array([a, b, c, b, c + 1, c, a, c, b, b, c, c + 1])
	var mi := MeshInstance3D.new()
	mi.mesh = _surface(st, nr, ix)
	mi.position = mid
	mi.material_override = _ground_material
	add_child(mi)
	return mi


## Around the world square, so that the horizon never shows an edge.
func _ground_skirt() -> void:
	var st := PackedVector3Array()
	var nr := PackedVector3Array()
	var ix := PackedInt32Array()
	for c in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
		for e in [half - 1.0, half + 1272.0]:      # starts below the terrain, so no gap can show
			var x: float = c[0] * e
			var z: float = c[1] * e
			st.append(Vector3(x, def.land(clampf(x, -half, half), clampf(z, -half, half)) - (.02 if e < half else 0.0), z))
			nr.append(Vector3.UP)
	for k in 4:
		var a := k * 2
		var b := ((k + 1) % 4) * 2
		ix.append_array([a, a + 1, b, b, a + 1, b + 1])
	var mi := MeshInstance3D.new()
	mi.mesh = _surface(st, nr, ix)
	mi.material_override = _ground_material
	add_child(mi)


static func _surface(st: PackedVector3Array, nr: PackedVector3Array, ix: PackedInt32Array) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = st
	arr[Mesh.ARRAY_NORMAL] = nr
	arr[Mesh.ARRAY_INDEX] = ix
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _build_sky() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_sky = ShaderMaterial.new()
	_sky.shader = load("res://shaders/sky.gdshader")
	var s := Sky.new()
	s.sky_material = _sky
	s.radiance_size = Sky.RADIANCE_SIZE_128
	s.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.sky = s
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = _exposure
	_env.glow_enabled = true
	_env.glow_intensity = .55
	_env.glow_bloom = .03
	_env.glow_hdr_threshold = 1.1
	_env.fog_enabled = true
	_env.fog_sky_affect = .35
	_env.fog_aerial_perspective = .35
	_env.fog_sun_scatter = .12
	_env.adjustment_enabled = true
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = def.air.sun_dir
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 130
	_sun.directional_shadow_split_1 = .1
	_sun.directional_shadow_split_2 = .24
	_sun.directional_shadow_split_3 = .45
	_sun.shadow_blur = 1.3
	_sun.light_angular_distance = .6
	add_child(_sun)
	apply_quality()
	_ash = _weather("ash")
	_motes = _weather("motes")
	if key == "portland":
		_petals = _weather("ash")
		_petals.emitting = false
		_petals.amount = 680
		_petals.lifetime = 5.5
		_petals.process_material.emission_box_extents = Vector3(3, 1.3, 19)
		_petals.process_material.direction = Vector3(-1, -.35, .25)
		_petals.process_material.gravity = Vector3(-.28, -.34, .14)
		_petals.process_material.angular_velocity_max = 170
		var petal := _petals.draw_pass_1 as QuadMesh
		petal.size = Vector2(.095, .058)
		petal.material.albedo_color = Color(1, .66, .74, .95)
		petal.material.albedo_texture = Fx.dot_texture()
	if def.air.rain[0] > 0 or def.air.rain[1] > 0:
		_rain = _weather("rain")


func apply_quality() -> void:
	_air_mix = -1.0
	var q: int = Game.settings.quality
	_env.ssao_enabled = q >= 2   # needs a second pass over all geometry; vertex colours already hold baked AO
	_env.ssao_radius = 1.1
	_env.ssao_intensity = 1.65
	_env.ssil_enabled = q >= 2
	_env.ssil_radius = 2.6
	_env.ssil_intensity = 1.35
	_env.ssil_normal_rejection = .78
	_env.ssr_enabled = q >= 3
	_env.ssr_max_steps = 80
	if trash:
		trash.apply_quality(q)
	if flora:
		flora.call("apply_quality", q)
	_env.volumetric_fog_enabled = q >= 1
	_env.volumetric_fog_length = 70
	_env.volumetric_fog_gi_inject = .6
	_env.volumetric_fog_ambient_inject = .25
	_sun.directional_shadow_max_distance = [32, 48, 76, 135][q]
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q <= 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	if is_inside_tree():
		get_viewport().mesh_lod_threshold = [7.0, 5.0, 3.0, 1.5][q]


## The player's Brightness setting scales the exposure, so highlights still roll off softly.
func apply_brightness() -> void:
	_env.tonemap_exposure = _exposure * Game.settings.brightness


func _weather(kind: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.turbulence_enabled = kind != "rain"
	var quad := QuadMesh.new()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if kind == "motes" else BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	match kind:
		"rain":
			p.amount = 5000
			p.lifetime = .9
			m.emission_box_extents = Vector3(16, 1, 16)
			m.direction = Vector3(.06, -1, .02)
			m.spread = 1
			m.initial_velocity_min = 15
			m.initial_velocity_max = 19
			quad.size = Vector2(.008, .42)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			mat.albedo_color = Color(.7, .75, .8, .22)
			mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA   # drops next to the lens would be thick bars
			mat.distance_fade_min_distance = 1.5
			mat.distance_fade_max_distance = 4.5
		"ash":
			p.amount = 900
			p.lifetime = 9
			m.emission_box_extents = Vector3(22, 5, 22)
			m.direction = Vector3(.6, -1, .2)
			m.spread = 25
			m.gravity = Vector3(.15, -.12, 0)
			m.initial_velocity_min = .2
			m.initial_velocity_max = .9
			m.angle_max = 360
			m.angular_velocity_max = 60
			m.turbulence_noise_strength = .6
			m.scale_min = .4
			quad.size = Vector2(.035, .028)
			mat.albedo_color = Color(.32, .29, .26, .75)
		_:
			p.amount = 260
			p.lifetime = 12
			m.emission_box_extents = Vector3(18, 3, 18)
			m.gravity = Vector3.ZERO
			m.initial_velocity_min = .05
			m.initial_velocity_max = .35
			m.turbulence_noise_strength = .5
			m.scale_min = .4
			quad.size = Vector2(.03, .03)
			mat.albedo_color = Color(1, .95, .7, .5)
			mat.albedo_texture = Fx.dot_texture()
	quad.material = mat
	p.draw_pass_1 = quad
	p.process_material = m
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-25, -25, -25), Vector3(50, 50, 50))
	p.amount_ratio = 0
	add_child(p)
	return p


## A pool of sunlight travels across the district as it wakes up.
func _celebrate(city: String, zone: int) -> void:
	if city != key:
		return
	var at: Vector2 = def.zones[zone].pos
	_blooms[zone] = 0.0
	harvest.begin(zone)
	var light := OmniLight3D.new()
	light.position = Vector3(at.x, 8, at.y + 16)
	light.omni_range = 24
	light.light_color = Color("ffdda4")
	light.light_energy = 0
	add_child(light)
	var tween := light.create_tween()
	tween.tween_property(light, "position:z", at.y - 16, 6.0)
	tween.parallel().tween_property(light, "light_energy", 14.0, 1.2)
	tween.parallel().tween_property(light, "light_energy", 0.0, 2.0).set_delay(4.0).from(14.0)
	tween.tween_callback(light.queue_free)


func _apply_air(snap := false) -> void:
	var h := smoothstep(0.0, 1.0, heal)
	if player:
		var here := heal_at(player.position.x, player.position.z)
		if players.size() > 1:      # there is one sky for both players
			here = (here + heal_at(players[1].position.x, players[1].position.z)) * .5
		_local_life = here if snap else lerpf(_local_life, here, .12)
		# Let a recovered block breathe while distant districts remain hazy.
		h = maxf(h, .40 * smoothstep(.2, .95, _local_life))
	# Rain depends on local recovery even when the sky is unchanged.
	RenderingServer.global_shader_parameter_set("heal_all", heal)
	if _rain:
		var rain: Array = def.air.rain
		_rain.amount_ratio = clampf(lerpf(rain[0], rain[1], h), 0, 1) * (1.0 - smoothstep(.3, .94, _local_life))
		if _ground_material:
			_ground_material.set_shader_parameter("rainfall", _rain.amount_ratio)
		fx.raining = _rain.amount_ratio > .25
		_rain.emitting = _rain.amount_ratio > .02
	if not snap and h == _air_mix:
		return
	_air_mix = h
	var a := def.air
	var L := func(k: String): return lerp(a[k][0], a[k][1], h)
	_sky.set_shader_parameter("top_color", L.call("sky_top"))
	_sky.set_shader_parameter("horizon_color", L.call("sky_horizon"))
	_sky.set_shader_parameter("sun_color", L.call("sun_color"))
	_sky.set_shader_parameter("clouds", L.call("clouds"))
	_sky.set_shader_parameter("ruin", 1.0 - h)
	_sky.set_shader_parameter("stars", a.stars * h)
	_sun.light_color = L.call("sun_color")
	_sun.light_energy = L.call("sun_energy")
	_env.ambient_light_energy = L.call("ambient")
	_exposure = lerpf(def.air.exposure[0], def.air.exposure[1], h)
	apply_brightness()
	_env.fog_light_color = L.call("fog_color")
	_env.fog_light_energy = .55 + .35 * h
	_env.fog_density = L.call("fog_density")
	_env.volumetric_fog_density = L.call("volumetric")
	_env.volumetric_fog_albedo = L.call("fog_color")
	_env.volumetric_fog_enabled = Game.settings.quality >= 1 and _env.volumetric_fog_density > .001
	_env.adjustment_saturation = L.call("saturation")
	_env.adjustment_contrast = 1.06
	_ash.amount_ratio = clampf(L.call("ash"), 0, 1)
	_ash.emitting = _ash.amount_ratio > .02
	_motes.amount_ratio = smoothstep(.35, .9, h)
	RenderingServer.global_shader_parameter_set("wetness", L.call("wet"))


# ---- healing -----------------------------------------------------------------------------
func _init_heal() -> void:
	var n := cells * cells
	for a in [_heal, _boost, _mass0, _mass]:
		a.resize(n)
	_bytes.resize(n)
	_zone_of = plan.zone_of
	_zone_w = plan.zone_w
	_land = plan.dry
	_img = Image.create_from_data(cells, cells, false, Image.FORMAT_R8, _bytes)
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set("heal_map", _tex.get_rid())
	RenderingServer.global_shader_parameter_set("world_rect", Vector4(-half, -half, half * 2, half * 2))


## Called by TrashField for every item: spreads its mass over nearby cells.
func add_mass(x: float, z: float, m: float, initial: bool) -> void:
	var r := 3
	var cx := int((x + half) / CELL)
	var cz := int((z + half) / CELL)
	for j in range(maxi(0, cz - r), mini(cells, cz + r + 1)):
		for i in range(maxi(0, cx - r), mini(cells, cx + r + 1)):
			var w := 1.0 - ((i - cx) * (i - cx) + (j - cz) * (j - cz)) / 13.0
			if w > 0:
				if initial:
					_mass0[j * cells + i] += w * m
				_mass[j * cells + i] += w * m if initial else -w * m


# A sweep runs synchronously. Progress is constant across every cell in
# the batch, including the full-map pass when loading a save.
var _zone_progress := PackedFloat64Array()
var _overall_progress := 0.0


func _sample_progress() -> void:
	var restored: Array = Game.city_state(key).restored
	_overall_progress = trash.progress()
	_zone_progress.resize(def.zones.size())
	for z in _zone_progress.size():
		_zone_progress[z] = 1.0 if z < restored.size() and restored[z] else trash.zone_progress(z)


## What a cell heals towards. Blooms and sower bots add to it, but not where most of the trash still lies.
func _target_heal(i: int) -> float:
	var t := _cleared_heal(i)
	return minf(1.0, t + _boost[i]) if _mass0[i] <= .3 or _mass[i] / _mass0[i] < .5 else t


func _cleared_heal(i: int) -> float:
	var zp := _zone_progress[_zone_of[i]]
	if _mass0[i] > .3:
		var loc := 1.0 - clampf(_mass[i] / _mass0[i], 0, 1)
		return clampf(maxf(zp * zp, loc * loc * (.32 * Game.stat.heal_spread + .68 * zp)), 0, 1)
	return clampf(pow(lerpf(_overall_progress, zp, _zone_w[i]), 1.4), 0, 1)


func _warm_heal() -> void:
	_sample_progress()
	# Discard a partial sweep from the previous state when snapping restoration.
	_cursor = 0
	_far_cursor = 0
	_sum = 0.0
	_sum_n = 0
	_changed = Rect2i(0, 0, cells, cells)
	for i in cells * cells:
		_heal[i] = _target_heal(i)
		_bytes[i] = int(_heal[i] * 255)
	var s := 0.0
	var n := 0
	for i in cells * cells:
		if _land[i]:
			s += _heal[i]
			n += 1
	heal = s / maxf(1, n)
	_push_heal()
	_mend(1, true)


func _push_heal() -> void:
	# Constant endpoints survive linear filtering exactly. Keep the real map
	# synchronized for other consumers and switch back on the first mixed frame.
	var constant_value := -1.0
	if (_bytes[0] == 0 or _bytes[0] == 255) and _bytes.count(_bytes[0]) == _bytes.size():
		constant_value = _bytes[0] / 255.0
	RenderingServer.global_shader_parameter_set("heal_constant", constant_value)
	_img.set_data(cells, cells, false, Image.FORMAT_R8, _bytes)
	_tex.update(_img)
	_dirty = false
	flora.update_growth_visibility(_bytes, _changed)


const BLOOM_WAIT := 1.2      ## seconds until the camera of a restored district is in place
const BLOOM_TIME := 3.0      ## seconds for life to run from its middle to its edge
var _blooms := {}            ## restored district -> seconds since

## A restored district heals in one wave, fast enough to watch, instead of over the next minute.
func _bloom(dt: float) -> void:
	for z: int in _blooms.keys():
		_blooms[z] += dt
		var mid: Vector2 = def.zones[z].pos
		var r: float = def.zones[z].radius * 1.35
		var front: float = r * (_blooms[z] - BLOOM_WAIT) / BLOOM_TIME
		for i in 4 if front > 0 and front < r else 0:
			var p := mid + Vector2.from_angle(randf() * TAU) * front
			if natural_at(p.x, p.y) > .5:
				fx._fire("life", Vector3(p.x, height_at(p.x, p.y) + .5, p.y), 3.0)
		var a := _cell_near(mid - Vector2(r, r))
		var b := _cell_near(mid + Vector2(r, r))
		for j in range(a.y, b.y + 1):
			for i in range(a.x, b.x + 1):
				var c := j * cells + i
				if _zone_of[c] == z and Vector2((i + .5) * CELL - half, (j + .5) * CELL - half).distance_to(mid) < minf(front, r):
					_set_heal(c, move_toward(_heal[c], _target_heal(c), dt * .5))
		if _blooms[z] > BLOOM_WAIT + BLOOM_TIME + 2.0:
			_blooms.erase(z)


func _cell_near(p: Vector2) -> Vector2i:
	return Vector2i(((p + Vector2(half, half)) / CELL).clamp(Vector2.ZERO, Vector2(cells - 1, cells - 1)))


func boost_heal(x: float, z: float, radius: float, amount: float, most := .35) -> void:
	var r := int(radius / CELL)
	var cx := int((x + half) / CELL)
	var cz := int((z + half) / CELL)
	for j in range(maxi(0, cz - r), mini(cells, cz + r + 1)):
		for i in range(maxi(0, cx - r), mini(cells, cx + r + 1)):
			if (i - cx) * (i - cx) + (j - cz) * (j - cz) <= r * r:
				_boost[j * cells + i] = maxf(_boost[j * cells + i], minf(most, _boost[j * cells + i] + amount))


## Heals a circle at once by up to `step`, instead of in its own time.
func quicken(x: float, z: float, radius: float, step: float) -> void:
	var r := ceili(radius / CELL)
	var c := Vector2i(int((x + half) / CELL), int((z + half) / CELL))
	for j in range(maxi(0, c.y - r), mini(cells, c.y + r + 1)):
		for i in range(maxi(0, c.x - r), mini(cells, c.x + r + 1)):
			var k := j * cells + i
			if Vector2(i - c.x, j - c.y).length() * CELL <= radius and _heal[k] < _target_heal(k):
				_set_heal(k, minf(_target_heal(k), _heal[k] + step))


## How well a bloom would take in a cell of a district: 0 under trash, most on cleared ground that is not green yet,
## little where no trash ever lay.
func openness(cx: int, cz: int, zone: int) -> float:
	if cx < 0 or cz < 0 or cx >= cells or cz >= cells:
		return 0.0
	var i := cz * cells + cx
	if _zone_of[i] != zone or not _land[i]:
		return 0.0
	var gone := 1.0 - _mass[i] / _mass0[i] if _mass0[i] > .3 else .35
	return 0.0 if _mass0[i] > .3 and gone <= .5 else gone * (1.0 - .75 * _target_heal(i))


const SHARE := 512                    ## cells per frame around the player
const FAR_SHARE := 256                ## and in the rest of a large city

## Heals the cells around the player in turn. A city of up to SWEEP cells in a row is all of it.
func _sweep_near(dt: float) -> void:
	if _cursor == 0:
		_sweeps += 1
		var mid := Vector2i(cells / 2, cells / 2)
		if player and cells > SWEEP:      # two players take turns
			var at: Vector3 = players[_sweeps % players.size()].position if players.size() else player.position
			mid = _cell_near(Vector2(at.x, at.z))
		var n := mini(SWEEP, cells)
		_near = Rect2i((mid - Vector2i(n / 2, n / 2)).clamp(Vector2i.ZERO, Vector2i(cells - n, cells - n)), Vector2i(n, n))
	var all := _near.size.x * _near.size.y
	var k: float = dt * (all / float(SHARE)) * .045 * Game.stat.heal_speed
	for q in SHARE:
		var i := (_near.position.y + _cursor / _near.size.x) * cells + _near.position.x + _cursor % _near.size.x
		_heal_cell(i, k)
		_cursor += 1
		if cells <= SWEEP and _land[i]:
			_sum += _heal[i]
			_sum_n += 1
		if _cursor >= all:
			_cursor = 0
			if cells <= SWEEP:
				_new_average()


## Goes through the whole city, slowly, and also takes the average.
func _sweep_far(dt: float) -> void:
	var k: float = dt * (cells * cells / float(FAR_SHARE)) * .045 * Game.stat.heal_speed
	for q in FAR_SHARE:
		var i := _far_cursor
		if not _near.has_point(Vector2i(i % cells, i / cells)):
			_heal_cell(i, k)
		if _land[i]:
			_sum += _heal[i]
			_sum_n += 1
		_far_cursor += 1
		if _far_cursor >= cells * cells:
			_far_cursor = 0
			_new_average()


func _heal_cell(i: int, k: float) -> void:
	var h := _heal[i]
	var t := _target_heal(i)
	if absf(t - h) > .002:
		h = move_toward(h, t, k * (.35 + absf(t - h)))
		_set_heal(i, h)


func _set_heal(i: int, h: float) -> void:
	_heal[i] = h
	var v := int(h * 255)
	if _bytes[i] != v:
		_bytes[i] = v
		var at := Rect2i(i % cells, i / cells, 1, 1)
		_changed = _changed.merge(at) if _dirty else at
		_dirty = true


func _new_average() -> void:
	heal = _sum / maxf(1, _sum_n)
	_sum = 0
	_sum_n = 0
	Game.city_state(key).heal = heal


func _process(dt: float) -> void:
	if trash == null or not trash.ready_:
		return
	_press(dt)
	_sample_progress()
	_sweep_near(dt)
	if cells > SWEEP:
		_sweep_far(dt)
	_t += dt
	if _t > .2:
		_bloom(_t)
		_mend(_t)
		_t = 0
		if _dirty:
			_push_heal()
		_apply_air()
		for l in _lamps:
			var on := smoothstep(.45, .8, heal_at(l[0].position.x, l[0].position.z))
			l[0].visible = on > .01
			l[0].light_energy = l[1] * on
	if player:
		var p := player.global_position
		RenderingServer.global_shader_parameter_set("player_pos", p)
		_ash.global_position = p + Vector3(0, 4, 0)
		_motes.global_position = p + Vector3(0, 2, 0)
		if _petals:
			var z := clampf(p.z, -48, 65)
			_petals.position = Vector3(32, 5, z)
			_petals.amount_ratio = smoothstep(.4, .9, heal_at(32, z))
			_petals.emitting = _petals.amount_ratio > .01 and absf(p.x - 32) < 35
		if _rain:
			_rain.global_position = p + Vector3(0, 11, 0)
		if players.size() > 1:
			_follow_second(players[1].global_position)


var _weather_2 := []                  ## copies around the second player: [original, copy, height]

func _follow_second(p: Vector3) -> void:
	if _weather_2.is_empty():
		for q in [[_ash, 4.0], [_motes, 2.0], [_rain, 11.0]]:
			if q[0]:
				var copy: GPUParticles3D = q[0].duplicate()
				add_child(copy)
				_weather_2.append([q[0], copy, q[1]])
	RenderingServer.global_shader_parameter_set("player_pos_2", p)
	for q in _weather_2:
		q[1].global_position = p + Vector3(0, q[2], 0)
		q[1].amount_ratio = q[0].amount_ratio
		q[1].emitting = q[0].emitting
	if _petals and absf(p.x - 32) < 35 and absf(player.position.x - 32) >= 35:
		_petals.position.z = clampf(p.z, -48, 65)
		_petals.amount_ratio = smoothstep(.4, .9, heal_at(32, _petals.position.z))
		_petals.emitting = _petals.amount_ratio > .01


func _exit_tree() -> void:
	if players.size() > 1:
		RenderingServer.global_shader_parameter_set("player_pos_2", Vector3(1e5, 0, 1e5))
