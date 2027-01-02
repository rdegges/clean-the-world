class_name Truck
extends CharacterBody3D
## The salvage truck. It waits as a wreck in its bay beside the Drop-off machine, until a player repairs it. Then robots empty their
## hoppers into it, one player drives it, a second one can ride along, and at the bay it tips its load into the machine.
##
## It has no springs and no forces. It has a speed and a steering angle, and its wheels follow the height field like the robots do.
## What it did and carries is in Game.city_state(city).truck. Its origin is on the ground below the middle of the frame, front = -Z.

const PRICE := 40.0
const BAY := Vector3(-10.8, 0, -9.3)         ## Leave room for the trailer between the post and the Drop-off.
const BAY_YAW := PI / 2
const BAY_R := 7.0                           ## parked this close to the bay, it tips
const BED := [280, 420, 600, 850, 1200, 1700, 2300, 3100, 4200]
const SIDE_RANK := 2
const BIN_RANK := 4
const BASE_LENGTH := 3.6                     ## between the axles, m
const HALF := Vector2(1.2, 3.75)             ## from its middle to a side and to an end
const PLOW := 1.0                            ## how much further it reaches with a plow
const GAS := 6.0                             ## m/s2
const BRAKE := 15.0
const TOP := 25.0                            ## the city cannot load faster than this
const BACK := 6.0
const IN_TRASH := 8.0                        ## m/s through a pile that it can climb
const STEP := .95                            ## a higher edge stops it, m
const GRIP := 7.5                            ## m/s2 sideways: how tight it turns at speed
const REACH := 1.9                           ## from its sides to a robot that uses it
const CHARGE := 3.2                          ## the same to a robot that it charges
const TIP_TIME := 3.6
const WHEELS := {"WheelFL": Vector3(-.98, 0, -2.05), "WheelFR": Vector3(.98, 0, -2.05), "WheelBL": Vector3(-.98, 0, 1.55), "WheelBR": Vector3(.98, 0, 1.55)}
const WHEEL_R := .505

var pickup := true
var bin := FreightBin.new()
var tools := TruckTools.new()
var routes := TruckRoutes.new()
var world: CityWorld
var own := false                             ## repaired
var parcel := ""
var pending_seats: Array = []  ## held until Continue has created the real players
var _beacon: Node3D
var _confirm_fee := 0
var _confirm_cargo := ""
var _confirm_by := 0
var _confirm_seat := -2
var riders: Array[Player] = []               ## the first one drives
var load_ := PackedFloat32Array([0, 0, 0, 0, 0])
var amount := 0.0
var speed := 0.0                             ## m/s, less than 0 = backwards
var yaw := 0.0
var steer := 0.0
var pilot: TruckPilot                        ## drives instead of a player

var _shown: Node3D                           ## the model, between two steps of the physics
var _p := {}
var _was := Transform3D()
var _now := Transform3D()
var _spin := 0.0
var _relay_mouth := Vector3.INF
var _tip := -1.0                             ## 0 to 1 while it tips
var _tipped := 0.0
var _still := 0.0
var _due := 0.0
var _pile := 0.0
var _dust := 0.0
var _hit_t := 0.0
var _told := 0.0
var _shake := 0.0
var _shape := BoxShape3D.new()
var _wheel_y := {}
var _suspension := {}
var _ids := PackedInt32Array()
var _scraps := PackedInt32Array()
var _lamp := SpotLight3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


static func capacity() -> float:
	return capacity_for(Game.stat, Game.skills)


static func capacity_for(stats: Dictionary, ranks: Dictionary) -> float:
	return BED[ranks.get("f_bed", 0)] * stats.truck_bed * (1.5 if ranks.get("f_compact", 0) else 1.0) * (2 if ranks.get("f_trailer", 0) else 1)


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 1
	_ids.resize(64)
	_scraps.resize(48)
	_shape.size = Vector3(HALF.x * 2, 1.7, HALF.y * 2 - .3)
	var c := CollisionShape3D.new()
	c.shape = _shape
	c.position.y = 1.75
	add_child(c)
	_shown = Mats.model("res://assets/models/robots/truck.glb")
	_shown.top_level = true
	add_child(_shown)
	for n in _shown.find_children("*", "Node3D", true, false):
		_p[String(n.name)] = n
	for wheel in WHEELS:
		_wheel_y[wheel] = _p[wheel].position.y
	for n in ["Gate", "Sides", "Load"]:
		_p[n].reparent(_p.Bed)
	_lamp.position = Vector3(0, 1.4, -4.0)
	_lamp.rotation_degrees.x = -7
	_lamp.light_color = Color(1, .9, .7)
	_lamp.light_energy = 9
	_lamp.spot_range = 34
	_lamp.spot_angle = 34
	_lamp.visible = false
	_shown.add_child(_lamp)
	var s := CapsuleShape3D.new()
	s.radius = .6
	s.height = 1.9
	_query.shape = s
	_query.collision_mask = 1
	add_child(bin)
	add_child(tools)
	add_child(routes)
	_restore()
	tools.setup(self)
	routes.setup(self)
	_fit()
	Game.stats_changed.connect(_fit)


## Where it starts, and where a tow brings it.
func bay() -> Vector3:
	return world.yard * BAY


func _restore() -> void:
	var at := bay()
	yaw = world.yard.basis.get_euler().y + BAY_YAW
	var st: Dictionary = Game.city_state(world.key).get("truck", {})
	if st.get("own", false):
		own = true
		pending_seats = st.get("seats", []).duplicate()
		parcel = st.get("parcel", "")
		pickup = st.get("pickup", true)
		bin.restore(st.get("bin", {}))
		tools.power = clampf(st.get("power",100),0,100)
		if st.get("blocks",[]).size() == 5:
			tools.blocks = PackedInt32Array(st.blocks)
		at = Vector3(st.x, st.y, st.z)
		yaw = st.yaw
		# Older saves parked at the original bay leave the trailer in the machine.
		var old_bay: Vector3 = world.yard * Vector3(-8.6, 0, -8.4)
		if Game.rank("f_trailer") and Vector2(at.x - old_bay.x, at.z - old_bay.z).length() < .5 and absf(angle_difference(yaw, world.yard.basis.get_euler().y + BAY_YAW)) < .1:
			at = bay()
		for m in 5:
			load_[m] = maxf(0, st.load[m])
			amount += load_[m]
	put(at, yaw)


func store() -> void:
	var seats := pending_seats if not pending_seats.is_empty() else riders.map(func(p: Player): return maxi(0, p.seat.index))
	Game.city_state(world.key)["truck"] = {
		"parcel": parcel, "seats": seats, "pickup": pickup, "bin": bin.snapshot(),
		"power": tools.power, "blocks": Array(tools.blocks), "route": routes.selected,
		"own": own, "x": position.x, "y": position.y, "z": position.z, "yaw": yaw, "load": Array(load_)
	}


func put(at: Vector3, turn: float) -> void:
	yaw = turn
	steer = 0
	speed = 0
	position = Vector3(at.x, at.y, at.z)
	_stand(1.0)
	tools.reset_hitch()
	_was = _now


## Shows the parts that these ranks bring, on the model with these pieces. Returns what is above
## the ranks in `fresh`, which the popup of the upgrade web lights up. See Fittings.
static func dress(parts: Dictionary, ranks: Dictionary, mat: Material, fresh := {}, fresh_mat: Material = null) -> Array[MeshInstance3D]:
	var bed: int = ranks.get("f_bed", 0)
	var plow: int = ranks.get("f_plow", 0)
	parts.Sides.visible = bed > 0
	parts.Plow1.visible = plow == 1
	parts.Plow2.visible = plow >= 2
	var out := Fittings.mount("fit_truck", parts, ranks, mat, fresh, fresh_mat)
	for n in [["Sides", "f_bed", 1], ["Plow1", "f_plow", 1], ["Plow2", "f_plow", 2]]:
		if parts[n[0]].visible and fresh.get(n[1], 99) < n[2]:
			parts[n[0]].material_override = fresh_mat
			out.append(parts[n[0]])
	return out


## The parts of its upgrades.
func _fit() -> void:
	for f in _shown.find_children("Fit*", "MeshInstance3D", true, false):
		f.free()
	dress(_p, Game.skills if own else {}, Mats.surf())
	_show_load()


func _show_load() -> void:
	var f := clampf(volume() / capacity(), 0, 1)
	_p.Load.visible = f > .004
	_p.Load.scale = Vector3(1, lerpf(.18, 1.75 if _p.Sides.visible else 1.15, f), 1)


# ---- load ---------------------------------------------------------------------------------
func volume() -> float:
	var used := amount
	if Game.rank("f_press"):
		for m in 5:
			used -= minf(load_[m], tools.blocks[m]*20.0)*.5
	return used


func room() -> float:
	return maxf(0, capacity() - volume())


func add(units: PackedFloat32Array) -> void:
	for m in 5:
		load_[m] += units[m]
		amount += units[m]
		Game.diary.flow("load", "machine", units[m])
	_shake = minf(1, _shake + .5)
	_show_load()


## Some of the scrap that it breaks on its way flies into the bed. The wheels grind up the rest, so that driving is no work.
func collect(m: int, u: float) -> bool:
	if room() <= 0:
		return false
	u *= 1.0 if Game.rank("f_vacuum") else Game.stat.truck_scoop
	if u > room():
		return false
	load_[m] += u
	amount += u
	Game.diary.flow("load", "machine", u)
	_show_load()
	return true


func collect_point() -> Vector3:
	if tools.vortex > 0:
		return _shown.to_global(Vector3(sin(tools.vortex*6),2.5,cos(tools.vortex*6)+.9))
	return _shown.to_global(Vector3(0, 2.0, .9))


## What is thrown in lands here.
func mouth(from: Vector3) -> Vector3:
	var q := to_local(from)
	return to_global(Vector3(clampf(q.x, -.5, .5), 1.7, clampf(q.z, -.4, 2.2)))


## Metres from its nearest side.
func gap(at: Vector3) -> float:
	var q := global_transform.affine_inverse() * at
	return Vector2(maxf(0, absf(q.x) - HALF.x), maxf(0, absf(q.z) - HALF.y)).length() if absf(q.y) < 3 else INF


func can_receive() -> bool:
	return own and riders.is_empty() and not routes.travelling() and _tip < 0 and room() > .001


func takes(at: Vector3) -> bool:
	var side := Game.rank("f_bed") >= SIDE_RANK and absf(to_local(at).z) <= HALF.y
	return can_receive() and gap(at) < (5.5 if side else REACH)


func charges(at: Vector3) -> bool:
	return own and gap(at) < CHARGE


# ---- robots --------------------------------------------------------------------------------
## Source for Interact.
func offer(p: Player) -> Dictionary:
	if p.truck:
		return {"text": "Get out" if absf(speed) < 1.5 and _tip < 0 else "", "priority": 100, "at": position, "run": leave.bind(p)}
	if tow_available() and p.position.distance_to(bay()) < 5:
		var confirm := tow_confirmed(p)
		var fee := mini(_confirm_fee, tow_fee()) if confirm else tow_fee()
		var price := "%d W" % fee if fee else "Free"
		return {"text": ("Confirm tow" if confirm else "Recover Truck") + " • " + price, "priority": 12, "at": bay(), "run": request_tow.bind(p)}
	if gap(p.position) > REACH or p.carry.holding():
		return {}
	if not own:
		return {"text": "Repair the truck for %d W" % PRICE, "priority": 12, "at": position, "run": _repair.bind(p)}
	if riders.size() < 2 and _tip < 0:
		return {"text": "Drive the truck" if riders.is_empty() else "Ride along", "priority": 12, "at": position, "run": enter.bind(p)}
	return {}


func _repair(p: Player) -> void:
	if own:  # both players can have the repair prompt on the same frame
		return
	if Game.watts < PRICE:
		p.denied.emit("The repair costs %d W. Sell more scrap first" % PRICE)
		return
	own = true
	tools.refit()
	store()
	Game.add_watts(-PRICE)
	_fit()
	for n in ["WheelFL", "WheelFR", "WheelBL", "WheelBR"]:
		world.fx._fire("spark", _p[n].global_position, 1.5)
	world.fx._fire("dust", position, 2.0)
	Sfx.play("truck_start", -2)
	_shake = 1
	p.cam.kick(.08)
	p.told.emit("Stand beside the truck to charge and unload. Drive back to the bay to sell.", "watts")


func enter(p: Player) -> void:
	if riders.is_empty():
		Game.diary.event("board", "", "machine", amount)
	riders.append(p)
	p.truck = self
	p.boards(true)
	if riders.size() == 1:
		p.cam.yaw = yaw
		p.cam.pitch = -.16
		Sfx.play("truck_start", -6)
	_carry()
	p.prev_pos = p.position


func leave(p: Player) -> void:
	if _tip >= 0 and p == riders[0]:
		return
	if absf(speed) > 6 and p == riders[0]:
		p.denied.emit("Too fast to get out")
		return
	var at := beside(p)
	if p == riders[0]:
		speed = 0
	riders.erase(p)
	p.truck = null
	p.position = at
	p.prev_pos = at
	p.boards(false)
	if riders.is_empty():
		if Game.diary.file:
			Game.diary.flush()
		Game.diary.event("park", "", "machine", amount)
		Sfx.loop("truck_engine", false)


## Beside the doors, else beside the bed, at the back or in front.
func beside(p: Player) -> Vector3:
	var r := p.rig.size * .5
	for q in [Vector3(-HALF.x - .5 - r, 0, -1.4), Vector3(HALF.x + .5 + r, 0, -1.4), Vector3(-HALF.x - .5 - r, 0, 1.6), Vector3(HALF.x + .5 + r, 0, 1.6),
			Vector3(0, 0, HALF.y + .7 + r), Vector3(0, 0, -HALF.y - 1.6 - r)]:
		var at := to_global(q)
		at.y = world.trash.floor_below(at.x, at.z, position.y)
		if not Travel.wadeable(world.trash, at) or absf(at.y - position.y) > 2.2:
			continue
		var hit := world.trash.collide(at, r, .55, 1.9 * p.rig.size)
		if absf(hit.x) + absf(hit.z) > .01:
			continue
		at.y = hit.y
		_query.transform = Transform3D(Basis(), at + Vector3(0, 1.25, 0))
		if get_world_3d().direct_space_state.intersect_shape(_query, 1).is_empty():
			return at
	return position + Vector3(0, 3.2, 0)      # on its roof there is always room


func tow_available() -> bool:
	return own and _tip < 0 and riders.is_empty() and position.distance_to(bay()) > 60


func _make_beacon() -> Node3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(.2, .85, 1, .55)
	mat.emission_enabled = true
	mat.emission = Color(.1, .65, 1)
	var model := Mats.model("res://assets/models/robots/truck.glb", mat, false)
	for part in ["Plow1", "Plow2", "Sides", "Load"]:
		model.find_child(part, true, false).visible = false
	model.top_level = true
	add_child(model)
	model.global_position = bay() + Vector3.UP * 1.5
	model.scale = Vector3.ONE * .45
	var label := Label3D.new()
	label.text = "Recover Truck"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font = UiKit.font("Bold")
	label.font_size = 64
	label.position.y = 5
	label.pixel_size = .018
	label.visibility_range_end = 50
	model.add_child(label)
	return model


static func tow_cost(distance: float, balance: float) -> int:
	return mini(10 + floori(distance / 10), floori(maxf(balance, 0) / 10))


func tow_fee() -> int:
	return tow_cost(position.distance_to(bay()), Game.watts)


func tow_warning() -> String:
	var losses := PackedStringArray()
	if amount > 0:
		var units := str(int(amount)) if amount == floorf(amount) else String.num(amount, 2)
		losses.append("Leave %s scrap at the truck's location" % units)
	var blocks := 0
	for count in tools.blocks:
		blocks += count
	if blocks:
		losses.append("Lose %d block%s" % [blocks, "" if blocks == 1 else "s"])
	if not parcel.is_empty():
		losses.append("Lose parcel (12 W)")
	return " • ".join(losses)


func tow_confirmed(p: Player) -> bool:
	return _confirm_seat == p.seat.index and Time.get_ticks_msec() < _confirm_by and _confirm_cargo == tow_warning()


func request_tow(p: Player) -> void:
	if not tow_available() or p.position.distance_to(bay()) >= 5:
		return
	var warning := tow_warning()
	var fee := tow_fee()
	if (fee > 0 or warning != "") and not tow_confirmed(p):
		_confirm_fee = fee
		_confirm_by = Time.get_ticks_msec() + 5000
		_confirm_seat = p.seat.index
		_confirm_cargo = warning
		if warning != "":
			p.told.emit(warning, "tow")
		p.told.emit("Tow for %d W • %d W left • Press again within 5s" % [fee, floori(Game.watts) - fee], "tow")
		return
	# Passive income cannot raise a quote while the player is confirming.
	if fee > 0:
		Game.add_watts(-mini(_confirm_fee, fee))
	_tow()


func _tow() -> void:
	_confirm_by = 0
	parcel = ""
	routes._nav = null
	tools.blocks.fill(0)
	for m in 5:
		if load_[m] > .01:
			world.bundles.add(position, m, load_[m])
	load_.fill(0)
	amount = 0
	put(bay(), world.yard.basis.get_euler().y + BAY_YAW)
	world.fx.ring(position, 4.0, .7, Color(.4, .8, 1, .8))
	_show_load()
	Sfx.play_at("truck_start", position, -4)
	store()


func _carry() -> void:
	for p in riders:
		p.prev_pos = p.position
		p.position = position
		p.velocity = velocity
		p.speed_now = absf(speed)
		p.facing = yaw


# ---- driving --------------------------------------------------------------------------------
func _physics_process(dt: float) -> void:
	_was = _now
	if not world.trash.ready_ or world.player == null or not pending_seats.is_empty():
		return
	var driver: Player = null if riders.is_empty() else riders[0]
	if own:
		bin.tick(self, dt)
		if driver and driver.awake() and _tip < 0:
			if driver.seat.just("sprint"):
				pickup = not pickup
				store()
				driver.told.emit("Road pickup on" if pickup else "Road pickup off • Saving room", "truck")
			if driver.seat.just("recall") and Game.rank("f_bed") >= BIN_RANK:
				if not bin.detach(self):
					driver.denied.emit("Park outside the bay with cargo and an empty bin")
		tools.tick(dt, riders[1] if riders.size() > 1 else driver)
		routes.tick(dt,driver)
	if driver == null and pilot == null and _tip < 0:
		if own:
			_wait_to_tip(dt)
		if world.nearest(position).position.distance_to(position) < 40:
			_stand(1.0 - exp(-8.0 * dt))      # what it stands on can sink
		return
	var gas := 0.0
	var turn := 0.0
	if pilot and _tip < 0:
		var do := pilot.steer(self, dt)
		gas = do.x
		turn = do.y
	elif driver and not driver.locked() and _tip < 0:
		var s := driver.seat
		var wish := s.move()
		gas = clampf(-wish.y + (float(s.pressed("punch")) - float(s.pressed("magnet")) if s.pad() else 0.0), -1, 1)
		turn = wish.x
		if s.pressed("jump"):
			gas = -signf(speed) if absf(speed) > .5 else 0.0
		if s.just("wave"):
			Sfx.play_at("truck_horn", position, 2)
	_roll(gas, turn, dt)
	_wait_to_tip(dt)
	_carry()


## How fast it can go where it is now.
func _top() -> float:
	var most := minf(TOP, 17.0 * Game.stat.truck_speed)
	var k := world.natural_at(position.x, position.z)
	return lerpf(most * (1.0 - .35 * k), IN_TRASH + 1.5 * Game.stat.truck_plow + 4 * Game.rank("f_spring"), smoothstep(.10, .40, _pile))


func _roll(gas: float, turn: float, dt: float) -> void:
	var top := _top()
	if gas > 0 and speed >= -.1:
		speed = move_toward(speed, top * gas, dt * (GAS * Game.stat.truck_speed if speed < top * gas else 9.0))
	elif gas < 0 and speed > .1 or gas > 0:
		speed = move_toward(speed, 0, dt * BRAKE)
	elif gas < 0:
		speed = move_toward(speed, BACK * gas, dt * GAS)
	else:
		speed = move_toward(speed, 0, dt * 3.0)
	var most := minf(.62, atan(GRIP * BASE_LENGTH / maxf(1, speed * speed)))
	steer = lerpf(steer, -turn * most, 1.0 - exp(-7.0 * dt))
	var previous := yaw
	yaw = wrapf(yaw + speed / BASE_LENGTH * tan(steer) * dt, -PI, PI)
	if absf(steer * speed) > .01:
		var turn_pose := Transform3D(Basis(Vector3.UP, angle_difference(previous, yaw)) * basis, position)
		if test_move(turn_pose, -turn_pose.basis.z * speed * dt, null, .001, true):
			yaw = previous
	var way := Vector3(-sin(yaw), 0, -cos(yaw))
	_push(way, dt)
	if absf(speed) < .01:
		velocity = Vector3.ZERO
		_stand(1.0 - exp(-12.0 * dt))
		return
	var from := position
	var blocked := tools.trailer_blocked(way * speed * dt, dt, yaw == previous)
	if blocked and yaw != previous:
		# Unwind the steering before trying to pull the trailer straight out.
		yaw = previous
		way = Vector3(-sin(yaw), 0, -cos(yaw))
		blocked = tools.trailer_blocked(way * speed * dt, dt, true)
	# Sliding sideways along a wall invalidates the trailer sweep and can
	# wedge the cab between obstacles. Stop the whole rig before contact.
	if tools.towing() and test_move(global_transform, way * speed * dt):
		blocked = true
	if blocked or _edge(way * signf(speed)):
		yaw = previous
		_bump()
	velocity = way * speed
	move_and_slide()
	var went := Vector3(position.x - from.x, 0, position.z - from.z)
	var along := went.dot(way) / dt
	if absf(along) < absf(speed) * .6 and absf(speed) > 1.0:      # a house
		_bump()
		speed = along
	var b := world.def.bounds
	if position.y < world.water_level - .3 or not b.has_point(Vector2(position.x, position.z)) \
			or riders.any(func(p: Player): return world.too_far(p, from, position)):
		position = from
		yaw = previous
		velocity = Vector3.ZERO
		speed = 0
	if Game.diary.file and not riders.is_empty() and position != from:
		Game.diary.flow("drive" if amount > .01 else "empty", "machine", went.length())
	_spin -= speed * dt / WHEEL_R
	_stand(1.0 - exp(-14.0 * dt))


## Is there a step ahead that no wheel climbs?
func _edge(way: Vector3) -> bool:
	var side := Vector3(-way.z, 0, way.x)
	for x in [-.9, 0.0, .9]:
		var a: Vector3 = position + way * (HALF.y - 1.2) + side * x
		var b: Vector3 = position + way * (HALF.y + .2) + side * x
		var floor_a := world.trash.floor_below(a.x, a.z, position.y)
		var floor_b := world.trash.floor_below(b.x, b.z, position.y)
		# Check before the wheels go under. Once submerged, the rollback in
		# _roll would reject even a move back onto the bank.
		if floor_b < world.water_level - .3 and floor_b < floor_a:
			return true
		if floor_b - maxf(floor_a, position.y) > STEP:
			return true
	return false


func _bump() -> void:
	if absf(speed) > 3 and _hit_t <= 0:
		_hit_t = .6
		var at := to_global(Vector3(0, .9, -HALF.y * signf(speed)))
		world.fx._fire("spark", at, 1.8)
		world.fx._fire("dust", at, 1.4)
		Sfx.play_at("hit_metal", at, 2, .7)
		for p in riders:
			p.cam.kick(minf(.3, absf(speed) * .02))
			p.seat.rumble(.7, 1, .25)
	speed = 0


## Trash in front of it: the small breaks, the large stops it.
func _push(way: Vector3, dt: float) -> void:
	_hit_t -= dt
	var pace := absf(speed)
	var ahead := signf(speed) if pace > .2 else 0.0
	if ahead == 0:
		return
	var plow: float = Game.stat.truck_plow if ahead > 0 else 0.0
	var tf := world.trash
	var end := HALF.y + (PLOW if plow > 0 else 0.0)
	var wide := HALF.x + .25 + .2 * plow
	var broke := 0
	for slot in tf.near_into(_ids, position + way * ahead * (end - .6) + Vector3(0, .8, 0), wide + .3):
		var i := _ids[slot]
		if tf.held.has(i):
			continue
		var q := global_transform.affine_inverse() * tf.pos[i]
		if absf(q.x) > wide + tf.rad[i] * .6 or -q.z * ahead < end - 2.2 or -q.z * ahead > end + tf.rad[i] * .7 + pace * dt:
			continue
		var tier: int = Data.trash[tf.type[i]].tier
		if tier <= 2 + plow + (Game.rank("f_ram") if ahead > 0 else 0) and pace > (.4 if Game.rank("f_jaw") and ahead > 0 else (tier - 1) * 1.8):
			if broke < 5:
				broke += 1
				speed *= [1.0, .996, .96, .82, .72, .6][mini(tier, 5)]
				tf.damage(i, tf.hp0[i] * 2.0 + 1.0, position + way * ahead * 2.0, null, 3.0 + pace * .3, Vector3.INF, "machine")
				if tier >= 3:
					for p in riders:
						p.cam.kick(.07)
						p.seat.rumble(.5, .8, .15)
		elif tier >= 3 or tf.hgt[i] > .85 and tier == 2:
			_bump()
	if not pickup:
		return
	for slot in world.scrap.near_into(_scraps, position + way * ahead * 2.5, 3.4, 40):
		world.scrap.pull_to(_scraps[slot], self)


## Height and lean from what is below its wheels. `k` = how much of the way it moves there.
func _stand(k: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	var h := {}
	for w in WHEELS:
		var at: Vector3 = position + turn * WHEELS[w]
		h[w] = world.trash.floor_below(at.x, at.z, position.y) if world.trash else position.y
	var nose := position + turn * Vector3(0, 0, -2.05)
	_pile = maxf(0, world.trash.heap_height(nose.x, nose.z)) if world.trash and not _on_bridge(nose) else 0.0
	var front: float = (h.WheelFL + h.WheelFR) * .5
	var back: float = (h.WheelBL + h.WheelBR) * .5
	var left: float = (h.WheelFL + h.WheelBL) * .5
	var right: float = (h.WheelFR + h.WheelBR) * .5
	position.y = lerpf(position.y, lerpf(back, front, 1.55 / BASE_LENGTH), k)
	var f := turn * Vector3(0, clampf(front - back, -2, 2), -BASE_LENGTH)
	var s := turn * Vector3(1.96, clampf(right - left, -.9, .9), 0)
	var up := s.cross(f).normalized()
	var want := Basis(up.cross(-f).normalized(), up, -f.normalized())
	basis = basis.orthonormalized().slerp(want.orthonormalized(), k)
	for w in WHEELS:
		var travel := clampf(h[w] - (global_transform * WHEELS[w]).y, -.18, .18)
		_suspension[w] = lerpf(_suspension.get(w, 0.0), travel, k)
	_now = global_transform


func _on_bridge(at: Vector3) -> bool:
	return world is MetroWorld and (world as MetroWorld).stream.deck(at.x, at.z, position.y + 1.5) > -900


# ---- the bay ---------------------------------------------------------------------------------
func can_relay(at: Vector3, reach := 14.0) -> bool:
	return own and amount > .5 and _tip < 0 and riders.is_empty() and not routes.travelling() and absf(speed) < .2 and position.distance_to(at) < reach


func start_tip(mouth := Vector3.INF) -> void:
	_relay_mouth = mouth
	_tip = 0
	_tipped = 0
	Sfx.play_at("truck_tip", position, 0)


func _wait_to_tip(dt: float) -> void:
	_still = _still + dt if absf(speed) < .2 else 0.0
	if _tip < 0:
		if not parcel.is_empty() and not riders.is_empty() and _still > .5 and position.distance_to(bay()) < BAY_R:
			var delivered: Array = Game.city_state(world.key).get_or_add("parcels", [])
			if not delivered.has(parcel):
				delivered.append(parcel)
				Game.add_watts(12)
				Game.toast.emit("Neighborhood parcel delivered • +12 W", "truck")
			parcel = ""
			store()
		if amount > .5 and _still > .5 and Vector2(position.x - bay().x, position.z - bay().z).length() < BAY_R:
			start_tip()
		return
	var was := _tip
	_tip += dt / TIP_TIME
	var want := smoothstep(.34, .74, _tip)
	if want > _tipped:
		var part := amount * minf(1, (want - _tipped) / maxf(.001, 1.0 - _tipped))
		_tipped = want
		_pour(part, dt)
	if was < .36 and _tip >= .36:
		Sfx.play_at("deposit", position, 2, .8)
	if _tip >= 1:
		_tip = -1
		load_.fill(0)
		amount = 0
		_show_load()
		Sfx.play_at("land", position, -4, .8)


func _pour(part: float, dt: float) -> void:
	var out := PackedFloat32Array([0, 0, 0, 0, 0])
	var share := part / maxf(.001, amount)
	for m in 5:
		out[m] = load_[m] * share
		load_[m] -= out[m]
	amount = maxf(0, amount - part)
	Game.diary.flow("unload", "machine", part)
	for m in 5:
		world.compound.route(m, out[m], world.heal, Game.rank("f_sort") > 0)
	Game.reward_first_haul(out)
	_show_load()
	world.dropoff._due = maxf(world.dropoff._due, .9)
	_due += dt * 90
	while _due >= 1:
		_due -= 1
		var m := 0
		var r := randf() * maxf(.01, part)
		while m < 4 and r > out[m]:
			r -= out[m]
			m += 1
		world.toss(_shown.to_global(Vector3(randf_range(-.9, .9), 1.5, 3.1)), world.dropoff.mouth() if _relay_mouth == Vector3.INF else _relay_mouth, m, true, 25.0)
	if randf() < dt * 8:
		world.fx._fire("dust", _shown.to_global(Vector3(0, 1.2, 3.2)), 1.2)


## Metres of its bed over the ground: 0 to 1.
func lift() -> float:
	return smoothstep(.05, .36, _tip) * (1.0 - smoothstep(.80, 1.0, _tip)) if _tip >= 0 else 0.0


# ---- looks -------------------------------------------------------------------------------------
func _process(dt: float) -> void:
	var available := tow_available()
	if available and not _beacon:
		_beacon = _make_beacon()
	if _beacon:
		_beacon.visible = available
		if available:
			_beacon.rotate_y(dt * .65)
	var t := _was.interpolate_with(_now, Engine.get_physics_interpolation_fraction())
	_shake = move_toward(_shake, 0, dt * 2.5)
	var on := not riders.is_empty()
	var tick := Time.get_ticks_msec() * .001
	if on or _shake > 0:
		t.origin += t.basis.y * (sin(tick * 47) * .004 * float(on) - sin(_shake * PI * 3) * .03 * _shake)
	if not own:      # the wreck hangs on one side
		t.basis = t.basis * Basis.from_euler(Vector3(.015, 0, -.045))
		t.origin.y -= .05
	_shown.global_transform = t
	for w: String in WHEELS:
		_p[w].position.y = _wheel_y[w] + _suspension.get(w, 0.0)
		_p[w].basis = Basis(Vector3.UP, steer if w.begins_with("WheelF") else 0.0) * Basis(Vector3.RIGHT, _spin)
	var up := lift()
	_p.Bed.rotation.x = up * .84
	_p.Gate.rotation.x = -up * 1.0
	_lamp.visible = on
	_told -= dt
	if on:
		var pace := absf(speed)
		Sfx.loop("truck_engine", not get_tree().paused, lerpf(-13, -6, clampf(pace / 14, 0, 1)), .72 + minf(1.0, pace / 22) * .75)
		_dust -= dt * pace
		if _dust <= 0 and pace > 5:
			_dust = 3.0
			world.fx._fire("dust", _shown.to_global(Vector3(randf_range(-1, 1), .1, 2.4)), .5 + pace * .04)
		if room() <= 0 and _told <= 0:
			_told = 40
			riders[0].told.emit("The truck is full. Drive it to its bay at the Drop-off", "warn")


func _exit_tree() -> void:
	Sfx.loop("truck_engine", false)
