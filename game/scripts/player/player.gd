class_name Player
extends CharacterBody3D
## HOD-7. Movement, power, hopper and every attack. The rig (Rig) and camera (CamRig) only read from here.

signal load_changed
signal punch_landed(critical: bool)
signal shutdown_started
signal rebooted
signal denied(reason: String)
signal wave_refused      ## it recharges, or the battery is too low
signal covered(yes: bool)                    ## black while the place of arrival loads
signal told(text: String, kind: String)      ## a message for this player only

const SCAN_COOLDOWN := 4.0
const RUN_ACCEL := 11.0
const GRAVITY := 21.0
const COYOTE_TIME := .10       ## seconds to jump after walking off a heap
const JUMP_BUFFER := .12       ## seconds to remember a press before landing
const PAD_R := 3.0             ## of the charging ring around a Relay Pad
const HAYMAKER := 3            ## every so many punches that land in a row, one is an overhand
const HAYMAKER_GAP := .9       ## seconds between two hits that still count as in a row
const LOW := .3                ## share of the battery at which it calls for help

var world: CityWorld
var seat := Seat.new()
var view: SubViewport                 ## split screen: where this player's camera draws
var rig: Rig
var cam: CamRig
var battery := 100.0
var haul_wait := 0.0
var hopper := PackedFloat32Array([0, 0, 0, 0, 0])
var carried := 0.0
var recovery: ScrapSim.Recovery
var facing := 0.0
var input_locked := false
var dead := false
const AFK_AFTER := 30.0
var _active_left := 0.0
var mouse_moved := false
var cargo_protected := false
var reserve := 0.0
var _reserve_in := 0.0
var flight: CamFlight                 ## while the camera is away the robot is locked and uses no power
var speed_now := 0.0
var sprinting := false
var near_base := false
var near_pad := false
var combo := 0.0
var _combo_grace := 0.0
var slam_charge := -1.0
var wave_cd := 0.0
var dash_cd := 0.0
var scan_cd := 0.0
var scan_item := -1
var scan_left := 0.0                 ## another player's pulse can refresh the shared glow
var pulling := false
var aim_item := -1
var aim_help := AimHelp.new()
var aim_weak := false                 ## the next punch lands on the weak point of aim_item
var prev_pos := Vector3.ZERO
var ground_y := 0.0

var _travel := Travel.new()
var _litter := PackedInt32Array()
var _vy := 0.0
var _air := false
var _coyote := 0.0
var _jump_buffer := 0.0
var _punch_cd := 0.0
var _punch_hit := -1.0
var _haymaker := false       ## the third swing hits harder and pushes debris forward
var _landed := 0             ## punches in a row
var _since_landed := INF
var _side := 1
var _dash_t := 0.0
var _slam_window := 0.0
var _slam_at := Vector3.ZERO
var _perfect := false
var scout: Node3D
var on_ferry := false
var trial := 0.0
var _resumed := -1   # frame in which the last menu closed
var _dash_dir := Vector3.ZERO
var _full_warn := 0.0
var _take_t := 0.0
var _low_warn := false
var _low_told := 0
var unloader: Unloader
var interact := Interact.new()
var travel: PadTravel
var streak: BreakStreak
var way_home: WayHome
var low_power: LowPower
var hopper_full: HopperFull
var impact := Impact.new()
var winch := Winch.new()
var truck: Truck                      ## it sits in this one
var charge_fx := ChargeFx.new()
var carry := Carry.new()
var blocks := BlockCarry.new()
var dive := Dive.new()
var thrusters := Thrusters.new()
var greeting := Greeting.new()
var perch := Perch.new()
var idle := IdleActs.new()
var rally_call := RallyCall.new()
var _slope := 1.0
var _shape := CapsuleShape3D.new()
var _body: CollisionShape3D


var _scrap_ids := PackedInt32Array()
var _attack_ids := PackedInt32Array()
var _wave_hits := PackedByteArray()


func _ready() -> void:
	_scrap_ids.resize(80)
	_attack_ids.resize(world.trash.count)
	_wave_hits.resize(world.trash.count)
	# Height comes from the height field, so slide along everything, even when hitting it nearly head-on.
	motion_mode = MOTION_MODE_FLOATING
	wall_min_slide_angle = deg_to_rad(2)
	_body = CollisionShape3D.new()
	_body.shape = _shape
	add_child(_body)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	battery = Game.stat.battery
	collision_layer = 2          # tumbling trash passes the player; collide() keeps them apart
	collision_mask = 1
	aim_help.player = self
	rally_call.player = self
	unloader = Unloader.new()
	unloader.player = self
	add_child(unloader)
	interact.player = self
	dive.player = self
	travel = PadTravel.new()
	travel.player = self
	add_child(travel)
	interact.add(travel.offer)
	interact.add(func(): return world.truck.offer(self) if world.truck else {})
	interact.add(func(): return world.cranes.offer(self) if world.cranes else {})
	for site in world.repairs:
		interact.add(site.offer.bind(self))
	interact.add(func(): return world.sort_belt.offer(self))
	streak = BreakStreak.new()
	streak.player = self
	add_child(streak)
	way_home = WayHome.new()
	way_home.player = self
	add_child(way_home)
	low_power = LowPower.new()
	low_power.player = self
	add_child(low_power)
	greeting.player = self
	add_child(greeting)
	interact.add(greeting.offer)
	interact.add(_share_offer)
	if world is MetroWorld:
		interact.add((world as MetroWorld).fountain.festival_offer.bind(self))
	hopper_full = HopperFull.new()
	hopper_full.player = self
	add_child(hopper_full)      # before the rig, which puts its lamps on the hopper
	idle.player = self
	add_child(idle)      # before the rig, which reads it
	rig = Rig.new()
	rig.player = self
	add_child(rig)
	_fit_body()
	thrusters.player = self
	add_child(thrusters)      # after the rig, which carries the nozzles
	impact.player = self
	add_child(impact)      # before the camera, which reads it
	cam = CamRig.new()
	cam.player = self
	add_child(cam)
	perch.player = self
	add_child(perch)
	winch.player = self
	add_child(winch)
	charge_fx.player = self
	add_child(charge_fx)      # after the rig and the camera: it follows the fists
	carry.player = self
	add_child(carry)      # after the rig and the camera, which it follows
	interact.add(carry.offer)
	blocks.player = self
	add_child(blocks)      # after them too
	interact.add(blocks.offer)
	Game.stats_changed.connect(func(): battery = minf(battery, Game.stat.battery))


## The collision capsule follows the size of the robot.
func _fit_body() -> void:
	var r := .48 + (rig.size - 1.0) * .40
	if absf(_shape.radius - r) > .002 or _shape.height < 1:
		_shape.radius = r
		_shape.height = 1.9 * rig.size
		_body.position.y = _shape.height * .5 + .05


func spawn_at(p: Vector3, yaw: float) -> void:
	position = Vector3(p.x, world.trash.support(p, 1.5) if world.trash else 0.0, p.z)
	prev_pos = position
	ground_y = position.y
	_vy = 0
	_air = false
	facing = yaw
	cam.yaw = yaw
	cam.pitch = -.12
	velocity = Vector3.ZERO
	_clear_jump()
	dive.stop()


## Thrown back, for example by a blast.
func push(v: Vector3) -> void:
	if locked():
		return
	velocity += Vector3(v.x, 0, v.z)
	_vy = maxf(_vy, v.length() * .45)
	_clear_jump()
	_air = true


func capacity() -> float:
	return Game.stat.carry


func locked() -> bool:
	return on_ferry or input_locked or dead or travel.open or flight != null or get_tree().paused


## Do buttons act here? The one that closed a menu must not.
func awake() -> bool:
	return not locked() and _resumed != Engine.get_process_frames()


func shown_pos() -> Vector3:
	return prev_pos.lerp(position, Engine.get_physics_interpolation_fraction())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_clear_jump()
	if what == NOTIFICATION_UNPAUSED:
		_resumed = Engine.get_process_frames()


func _physics_process(dt: float) -> void:
	haul_wait = haul_wait + dt if carried > capacity() * .45 and not near_base and not truck else 0.0
	prev_pos = position
	if on_ferry or winch.pulls():
		return
	if truck:      # Truck moves whoever sits in it
		_power(dt, 0)
		return
	_fit_body()
	var wish := Vector2.ZERO if locked() else seat.move()
	var dir := Vector3(wish.x, 0, wish.y).rotated(Vector3.UP, cam.yaw)
	var amt := minf(1.0, wish.length())
	if not locked() and seat.just("sprint") and seat.pad():
		sprinting = not sprinting
	elif not seat.pad():
		sprinting = seat.pressed("sprint") and not locked()
	if amt < .2 or battery <= 0:
		sprinting = false
	var top: float = Game.stat.speed * (Game.stat.sprint if sprinting else 1.0) * _slope
	if slam_charge >= 0:
		top *= .45
	if carry.holding():
		top *= Carry.SLOW
	var hv := Vector3(velocity.x, 0, velocity.z)
	hv = hv.lerp(dir * top, 1.0 - exp(-(RUN_ACCEL if amt > 0 else 9.0) * dt * (.3 if _air else 1.0)))
	if _dash_t > 0:
		_dash_t -= dt
		hv = _dash_dir * (17.0 * clampf(_dash_t / .22, .35, 1))
		_dash_hits()
	var lunge := aim_help.step(dt)
	if lunge:
		hv = lunge
	hv = dive.steer(hv, dt)
	velocity = hv
	move_and_slide()
	var step := .55 * minf(rig.size, 1.4)
	var proposed := position
	var travel := Vector3(proposed.x - prev_pos.x, 0, proposed.z - prev_pos.z)
	var next := _travel.move(world.trash, prev_pos, travel, _shape.radius - .03, step, _shape.height)
	# A slide against trash can change the route that move_and_slide swept.
	if world.too_far(self, prev_pos, next) or (next != proposed and test_move(Transform3D(basis, prev_pos), next - prev_pos)):
		next = prev_pos
		_travel.move(world.trash, next, Vector3.ZERO, _shape.radius - .03, step, _shape.height)
	position = next
	ground_y = maxf(_travel.floor_y, world.water_level - .55)
	speed_now = position.distance_to(prev_pos) / dt
	if not _air and speed_now > 1 and Engine.get_physics_frames() % 8 == 0:
		var tf := world.trash
		for slot in tf.near_into(_litter, position, _shape.radius):
			var i := _litter[slot]
			if not tf.moving[i] and Data.trash[tf.type[i]].tier == 1 and travel.dot(tf.pos[i] - position) > 0:
				tf.bodies.wake(i, travel.normalized() * minf(2.0, speed_now * .3) + Vector3.UP * .55)
				break
	velocity = dir * top if lunge else (position - prev_pos) / dt
	_coyote = maxf(0, _coyote - dt)
	_jump_buffer = maxf(0, _jump_buffer - dt)
	_vy -= GRAVITY * dt
	if _vy > 0 and (test_move(transform, Vector3.UP * _vy * dt) or
			_travel.deck_between(world, position, position.y + .01, position.y + _shape.height + _vy * dt)):
		_vy = 0
	if ground_y > position.y and test_move(transform, Vector3.UP * (ground_y - position.y)):
		position = prev_pos
		ground_y = world.trash.collide(position, _shape.radius - .03, step, _shape.height).y
		velocity = Vector3.ZERO
		speed_now = 0
	position.y += _vy * dt
	if position.y <= ground_y:
		if _air and _vy < -4.5:
			rig.land(-_vy)
			Sfx.play("land", -4 + minf(-_vy, 12) * .5)
			cam.kick(minf(-_vy * .012, .16) * rig.size)
			seat.rumble(.2, .5, .12)
			world.fx._fire("dust", position, .9 * rig.size)
		position.y = ground_y
		_vy = 0
		_air = false
		if dive.flying():
			dive.land()
	elif position.y > ground_y + .12:
		if _vy <= 0 and not _air and position.y - ground_y < .6:
			position.y = ground_y
			_vy = 0
		else:
			if not _air:
				_coyote = COYOTE_TIME
			_air = true
	dive.track()
	if not awake() or dive.state != Dive.NONE:
		_clear_jump()
	elif not _air and _jump_buffer > 0:
		_jump()
	var climb := (ground_y - prev_pos.y) / maxf(dt, .001) / maxf(speed_now, .5)
	_slope = lerpf(_slope, clampf(1.0 - maxf(0, climb) * .55, .45, 1.0), dt * 6)
	_power(dt, amt)


func _share_offer() -> Dictionary:
	for friend in world.players:
		if friend != self and friend.needs_charge() and position.distance_to(friend.position) < 4 and battery > maxf(friend.battery + 1, Game.stat.battery * .4):
			return {"priority": 90, "text": "Share battery", "at": friend.position, "run": _share.bind(friend)}
	return {}


func _share(friend: Player) -> void:
	var amount := minf(Game.stat.battery * .25, (battery - friend.battery) * .5)
	if amount <= 0 or friend.dead or position.distance_to(friend.position) >= 4:
		return
	battery -= amount
	friend.battery += amount
	world.fx.ring(friend.position, 2, .5, UiKit.CORE)
	Sfx.play("pickup", -2)


func _process(dt: float) -> void:
	_slam_window = maxf(0, _slam_window - dt)
	if awake() and not truck:
		trial = maxf(0, trial - dt)
	aim_item = world.trash.pick(cam.aim_from(), cam.aim_dir(), chest(), reach()) if world.trash.ready_ and truck == null else -1
	aim_weak = aim_item >= 0 and world.trash.weak.aimed(cam.aim_from(), cam.aim_dir(), chest(), reach()) == aim_item
	aim_help.look(dt)
	_punch_cd -= dt
	_since_landed += dt
	wave_cd = maxf(0, wave_cd - dt)
	dash_cd = maxf(0, dash_cd - dt)
	scan_cd = maxf(0, scan_cd - dt)
	if scan_item >= 0:
		scan_left -= dt
		if scan_left <= 0 or not world.trash.alive[scan_item]:
			scan_item = -1
	_full_warn -= dt
	_decay_combo(dt)
	interact.poll()
	if _punch_hit >= 0:
		_punch_hit -= dt
		if _punch_hit < 0:
			_land_punch()
	rally_call.tick(dt, awake() and truck == null)
	if truck and awake():
		if seat.just("interact"):
			interact.use()
		return
	if not awake():
		_clear_jump()
		slam_charge = -1
		_set_pulling(false)
		return
	var beat := unloader.owns_punch()
	if dive.flying() or seat.just("punch") and not beat and dive.start():
		_clear_jump()
		_collect(dt)
		return
	if seat.pressed("punch") and not beat and _punch_cd <= 0 and slam_charge < 0 and battery > 0:
		_start_punch()
	_do_slam(dt)
	var up := dive.state != Dive.REST      # not while HOD-7 is still down on its fist
	if seat.just("jump") and up and battery > 1:
		if not _air or _coyote > 0:
			_jump()
		else:
			_jump_buffer = JUMP_BUFFER
	if seat.just("dash") and up:
		_do_dash()
	if seat.just("wave"):
		_do_wave()
	if seat.just("scan") and scan_cd <= 0:
		scan_cd = SCAN_COOLDOWN
		for stop in world.stops:
			if position.distance_to(stop.position) <= Game.stat.scan:
				stop.discover()
		var found := world.trash.survey(position, Game.stat.scan)
		scan_item = found.item
		scan_left = Survey.SHOW
		world.fx.ring(position, Game.stat.scan, .9, Color(.35, .8, .85, .5))
		Sfx.play("scan", -6)
		told.emit(found.text, found.kind)
	if seat.just("recall"):
		_do_recall()
	if seat.just("interact"):
		interact.use()
	_collect(dt)


func _clear_jump() -> void:
	_coyote = 0
	_jump_buffer = 0


func _jump() -> void:
	_clear_jump()
	if battery <= 1:
		return
	_vy = 6.6 * sqrt(Game.stat.jump)
	_air = true
	dive.jumped = true
	battery -= .6
	Sfx.play("jump_servo", -6)


func chest() -> Vector3:
	return position + Vector3(0, 1.25 * lerpf(1.0, rig.size, .6), 0)


## Punches start higher on a big robot. The extra length keeps the ground as far within reach as before.
func reach() -> float:
	return Game.stat.reach + (chest().y - position.y - 1.25) * .9


# ---- power and hopper ---------------------------------------------------------------
func needs_charge() -> bool:
	return battery > 0 and battery < maxf(Game.stat.battery * LOW, reserve) and not (
		near_base or near_pad or dead or flight or truck or Game.settings.assist_battery)


static func drain_for(stats: Dictionary, moving: float, sprint: bool, h: float) -> float:
	return moving * (Data.DRAIN_IDLE + (Data.DRAIN_SPRINT if sprint else Data.DRAIN_WALK)) * stats.drain * (1.0 - minf(.85, stats.heal_drain * h))


func _power(dt: float, moving: float) -> void:
	if dead:
		return
	var at_base := world.charge.holds(position)
	if at_base != near_base:
		near_base = at_base
	near_pad = false
	if world is MetroWorld:
		var site := (world as MetroWorld).local_site(position)
		near_pad = site != null and site.choice == "habitat" and site.nearby(position)
		var district := world.zone_at(position.x, position.z)
		if district >= 0 and (world as MetroWorld)._restored(district):
			near_pad = true
	for post: DistrictOutpost in world.outposts.values():
		if post.charges() and post.contains(position):
			near_pad = true
	if Game.stat.relay > 0 and world.outposts.is_empty():
		for p in world.pads:
			if position.distance_to(p) < PAD_R:
				near_pad = true
	for stop in world.stops:
		if stop.charges(position):
			near_pad = true
	if world.pipe and world.pipe.charges(position):
		near_pad = true
	if world.truck and world.truck.charges(position):
		near_pad = true
	if near_base or near_pad:
		battery = minf(Game.stat.battery, battery + dt * Game.stat.battery * .42)
	var h := world.heal_at(position.x, position.z)
	var use := drain_for(Game.stat, moving, sprinting, h)
	if flight:
		use = 0.0
	if not (near_base or near_pad):
		battery += (Game.stat.solar * (.3 + .7 * world.heal) - use) * dt
	battery = minf(battery, Game.stat.battery)
	if Game.settings.assist_battery:
		battery = maxf(battery, Game.stat.battery * .5)
	_reserve_in -= dt
	if near_base or near_pad:
		reserve = 0
		_reserve_in = 0
	elif _reserve_in <= 0:
		reserve = way_home.reserve()
		_reserve_in = .5
	if needs_charge() and not _low_warn:
		Sfx.play("battery_low", -6)
		_low_told += 1
		if _low_told <= 4:
			told.emit("Battery low. Follow the light to a charging ring.", "warn")
	# Stepping in and out of a ring shouldn't repeat the alert.
	_low_warn = battery < maxf(Game.stat.battery * LOW, reserve)
	if battery <= 0 and not flight:
		_shutdown()


func take_from_hopper(n: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([0, 0, 0, 0, 0])
	var g := minf(n, carried)
	if g <= 0:
		return out
	var share := g / carried
	for m in 5:
		out[m] = hopper[m] * share
		hopper[m] -= out[m]
	carried -= g
	Game.diary.flow("unload", "player", g)
	load_changed.emit()
	return out


func collect_point() -> Vector3:
	return position + Vector3(0, 1.1 * rig.size, 0) if rig.fp else rig.hopper_pos()


func collect(m: int, u: float) -> bool:
	var room := capacity() - carried
	if room <= 0:
		return false
	hopper[m] += u
	Game.diary.flow("load", "player", u)
	carried += u      # the last piece may overfill slightly, which feels better than leaving it
	Sfx.pickup()
	rig.gulp()
	load_changed.emit()
	return true


func _set_pulling(active: bool) -> void:
	pulling = active
	Sfx.loop("magnet_loop", world.players.any(func(q): return q.pulling), -10)


func _collect(dt: float) -> void:
	if carried >= capacity() and world is MetroWorld and (world as MetroWorld).works.stage >= 2 and not unloader.busy() and seat.pressed("magnet") and seat.just("punch"):
		world.press_add_all(take_from_hopper(carried * .5))
		world.fx._fire("spark", collect_point(), 1.2)
		told.emit("Shredder sent half a hopper home", "rail")
	if carried >= capacity():
		_set_pulling(false)
		if _full_warn <= 0 and (world.scrap.near_into(_scrap_ids, position, Game.stat.magnet, 1) > 0 or world.bundles.closest(position, Game.stat.magnet) != null):
			_full_warn = 14
			told.emit("Hopper full. What you break now waits here in a glowing bundle.", "warn")
		return
	var city := world as MetroWorld
	if not scout and city and city.unlocked("pearl"):
		scout = Mats.model("res://assets/models/robots/hauler_0.glb")
		scout.scale *= .32
		add_child(scout)
	if scout:
		scout.position = Vector3(1.2, 1.7 + .16 * sin(Time.get_ticks_msec() * .004), .6).rotated(Vector3.UP, cam.yaw)
	var boosted := streak.overdrive > 0
	var magnet: float = Game.stat.magnet + (2.5 if scout else 0.0) + (5.0 if boosted else 0.0)
	var stash := world.bundles.closest(position, magnet + .5)
	for slot in world.scrap.near_into(_scrap_ids, position + Vector3(0, .5, 0), magnet, 24):
		var i := _scrap_ids[slot]
		world.scrap.pull_to(i, self)
	var cannon: bool = seat.pressed("magnet") and battery > 0 and not carry.holding()
	var distant := false
	if cannon:
		var vortex := city != null and city.unlocked("central_eastside")
		var reach_: float = Game.stat.pull_range if Game.stat.pull > 0 or trial > 0 else 5.0
		if vortex:
			reach_ += 3
		var d := cam.aim_dir()
		for slot in world.scrap.near_into(_scrap_ids, position, reach_, 80):
			var i := _scrap_ids[slot]
			var to := (world.scrap.p[i] - position)
			if vortex or to.normalized().dot(Vector3(d.x, 0, d.z).normalized()) > .35:
				world.scrap.pull_to(i, self, true)
		for b in world.bundles.all:
			var to := b.position - position
			if stash == null and to.length() < reach_ and (vortex or to.normalized().dot(Vector3(d.x, 0, d.z).normalized()) > .35):
				stash = b
				distant = true
				break
	_take_t -= dt
	if stash and _take_t <= 0:
		_take_t = .07
		world.bundles.give(stash, self, capacity() - carried - world.scrap.coming(self), distant)
	_set_pulling(cannon and world.scrap.coming(self, true) > 0)
	if pulling:
		battery -= dt * 1.6 * Game.stat.drain


# ---- attacks -------------------------------------------------------------------------
func haymaker_next() -> bool:
	return _landed >= HAYMAKER - 1 and _since_landed + minf(.38 / Game.stat.rate, .2) <= HAYMAKER_GAP


func perfect_window() -> bool:
	var t: float = 1.0 / Game.stat.rate
	return haymaker_next() and _since_landed + minf(t * .38, .2) <= t + .14


func _start_punch() -> void:
	var t: float = 1.0 / Game.stat.rate
	_punch_cd = t
	_side = -_side
	battery -= .30 * Game.stat.drain
	_punch_hit = minf(t * .38, .2)
	_haymaker = haymaker_next()
	_perfect = seat.just("punch") and perfect_window()
	rig.punch(_side, t, _haymaker)
	aim_help.start(_punch_hit)
	Sfx.play("swing", -8 if _haymaker else -12, randf_range(.92, 1.08) * (.68 if _haymaker else 1.0))


## One increment per connected attack. Let a normal follow-up land before decay,
## independently of the haymaker counter and of how many targets the hit touched.
func build_combo() -> void:
	combo = minf(1.0, combo + .09)
	_combo_grace = minf(HAYMAKER_GAP, 1.0 / Game.stat.rate + .10)


func _decay_combo(dt: float) -> void:
	var held := minf(_combo_grace, dt)
	_combo_grace -= held
	combo = maxf(0, combo - (dt - held) * .35)


func _damage_now() -> float:
	return punch_for(Game.stat, world.heal, combo) * (2.0 if streak.overdrive > 0 else 1.0)


static func punch_for(stats: Dictionary, heal: float, chain: float) -> float:
	return stats.power * Game.damage_for(stats, heal) * (1.0 + minf(chain, 1.0) * stats.combo * 2.0)


func _land_punch() -> void:
	var tf := world.trash
	var big := _haymaker
	_haymaker = false
	if big:      # the count starts again, also after a miss
		_landed = 0
	var i := aim_help.landed()
	if i < 0:
		i = tf.pick(cam.aim_from(), cam.aim_dir(), chest(), reach())
	if i < 0:
		_landed = 0
		return
	var at := tf.center(i)
	var toward := (at - chest())
	var contact := chest() + toward.normalized() * maxf(.4, toward.length() - tf.rad[i] * .7)
	var spot := tf.struck(i, cam.aim_from(), cam.aim_dir(), chest(), reach())
	var sound: String = Data.trash[tf.type[i]].sound
	var weak := tf.weak.aimed(cam.aim_from(), cam.aim_dir(), chest(), reach()) == i
	if weak:
		spot = tf.weak.point(i)
		tf.weak.flare(i)
		if world.lessons:
			world.lessons.precision(self, spot)
		Sfx.play_at("break_glass", spot, -9, 1.35)
	var crit: bool = weak or randf() < Game.stat.crit
	var dmg: float = _damage_now() * (Game.stat.crit_mult if crit else 1.0) * (3.0 if big else 1.0)
	var splash_damage := dmg * .7
	# Aimed finishers shear a section off even a giant wreck.
	if weak and big and Data.trash[tf.type[i]].tier >= 4:
		dmg = maxf(dmg, tf.hp0[i] * .25)
		world.fx.shatter(spot, 1.2, sound, 2, position)
	var spread: float = Game.stat.splash
	if big:
		spread += 1.6 if _perfect else .65
		world.fx.ring(contact, spread, .24, UiKit.LIFE if _perfect else UiKit.AMBER)
	var broke := false
	var hits := 0
	var top := 0      # the heaviest thing this blow broke
	for slot in tf.near_into(_attack_ids, contact, spread):
		var j := _attack_ids[slot]
		if j != i and (hits > 14 or (big and (tf.center(j) - contact).dot(toward) < -.3)):
			continue
		hits += 1
		var dj: float = (dmg if j == i else splash_damage) * tf.item_mult(j)
		if tf.damage(j, dj, position, self, 6.0 if big else 1.3 if j == i else 0.0, spot if j == i else tf.surface(j, spot)):
			broke = true
			top = maxi(top, Data.trash[tf.type[j]].tier)
	if hits > 0:
		build_combo()
		punch_landed.emit(crit)
		if not big:
			_landed = _landed + 1 if _since_landed <= HAYMAKER_GAP else 1
		_since_landed = 0.0
	impact.strike(top, toward)
	world.fx.hit(spot, sound, (2.0 if weak else 1.0) + (3.0 if big else 0.0))
	world.fx.number(spot, Game.fmt(dmg * (tf.item_mult(i) if tf.alive[i] else 1.0)), Color(1, .55, .2) if crit else Color(.95, .9, .82), crit)
	cam.kick(.035 if not broke else .06)
	cam.punch_fov(3.0 if big else 1.2 if broke else .6)
	if big:
		if world is MetroWorld and (world as MetroWorld).works.stage >= 3 and tf.alive[i]:
			_hydraulics(i, at, spot, dmg * .5)
		seat.rumble(.6, 1.0, .16)
	else:
		seat.rumble(.25, .35 if not broke else .7, .09)


func _hydraulics(index: int, at: Vector3, spot: Vector3, damage: float) -> void:
	var tf := world.trash
	var pulses := create_tween()
	for delay in [.065, .075]:
		pulses.tween_interval(delay)
		pulses.tween_callback(func():
			# Streaming can recycle a slot between impacts.
			if dead or truck or not tf.alive[index] or not tf.center(index).is_equal_approx(at) or chest().distance_to(spot) > reach() + 1:
				return
			tf.damage(index, damage * tf.item_mult(index), position, self, 2, spot)
			world.fx._fire("spark", spot, .7)
			Sfx.play_at("slam", spot, -9, 1.5)
			cam.kick(.025))


func slam_center() -> Vector3:
	return position + Vector3(-sin(facing), 0, -cos(facing)) * 1.2 * rig.size


func slam_radius(charge: float) -> float:
	return (Game.stat.slam_radius if Game.stat.slam > 0 or trial > 0 else 2.2) * (.55 + .45 * charge)


func _do_slam(dt: float) -> void:
	if carry.holding():
		return
	if seat.pressed("slam") and _punch_cd <= 0 and battery > 2:
		slam_charge = minf(1.0, maxf(0, slam_charge) + dt * 1.25)
		return
	if slam_charge < 0:
		return
	var c := slam_charge
	slam_charge = -1
	if c < .22:
		return
	_punch_cd = .55
	battery -= 3.0 * Game.stat.drain * c
	rig.slam()
	await get_tree().create_timer(.12, false).timeout
	if not is_inside_tree():
		return
	var r := slam_radius(c)
	var at := slam_center()
	if c >= .99 and world is MetroWorld:
		(world as MetroWorld).works.call_atlas(self, at)
	var d: float = _damage_now() * (Game.stat.slam_power if Game.stat.slam > 0 or trial > 0 else 3.0) * c * c
	for friend in world.players:
		if friend != self and friend.awake() and not friend.truck and friend._air and friend._vy > 0 and friend.position.distance_to(at) < 4:
			friend._vy = maxf(friend._vy, 13.0)
			friend.told.emit("Launch! Punch in the air to dive", "good")
	_slam_at = at
	_slam_window = .45
	for friend in world.players:
		if friend != self and friend._slam_window > 0 and friend._slam_at.distance_to(at) < 7:
			friend._slam_window = 0
			_slam_window = 0
			at = at.lerp(friend._slam_at, .5)
			r *= 2.2
			d *= 2
			friend.told.emit("Double slam!", "good")
			told.emit("Double slam!", "good")
			break
	world.fx.ring(at, r, .4)
	world.fx._fire("dust", at, 1.4 + r * .3)
	charge_fx.crack(at, c)
	Sfx.play("slam", 0)
	if c >= .5:
		Sfx.duck(lerpf(Sfx.DUCK_LEAST, Sfx.DUCK_MOST, c * 2 - 1))
	cam.kick(.22 * c + .05)
	seat.rumble(.7, 1.0, .25)
	var top := 0
	var hit := world.trash.near_into(_attack_ids, at + Vector3(0, .5, 0), r)
	for slot in hit:
		var j := _attack_ids[slot]
		if world.trash.damage(j, d * world.trash.item_mult(j), at, self, 5.0 * c):
			top = maxi(top, Data.trash[world.trash.type[j]].tier)
	impact.shove(Vector3.DOWN, .28 * c)
	impact.strike(top, Vector3.DOWN, c if hit > 0 else 0.0)


func _do_wave() -> void:
	if carry.holding():
		return
	if wave_cd > 0 or battery < 6:
		wave_refused.emit()
		return
	wave_cd = 5.0
	battery -= 5.0 * Game.stat.drain
	rig.slam()
	Sfx.play("shockwave", 1)
	cam.kick(.3)
	seat.rumble(1, 1, .4)
	var o := position
	var d := cam.aim_dir()
	d.y = 0
	d = d.normalized()
	var dmg: float = _damage_now() * (Game.stat.wave_power if Game.stat.wave > 0 or trial > 0 else 2.0)
	var rng: float = Game.stat.wave_range if Game.stat.wave > 0 or trial > 0 else 4.5
	facing = atan2(-d.x, -d.z)
	_wave_hits.fill(0)
	for s in int(rng / 1.5):
		var at := o + d * (1.5 * s + 1.2)
		at.y = world.trash.support(at)
		var w := 1.6 + s * .28
		if s % 2 == 0:
			world.fx.ring(at, w, .35)
			world.fx._fire("dust", at, 1.3)
		var top := 0
		for slot in world.trash.near_into(_attack_ids, at + Vector3(0, .6, 0), w):
			var j := _attack_ids[slot]
			if not _wave_hits[j]:
				_wave_hits[j] = 1
				if world.trash.damage(j, dmg * world.trash.item_mult(j), o, self, 7.0):
					top = maxi(top, Data.trash[world.trash.type[j]].tier)
		impact.strike(top, d)
		await get_tree().create_timer(.035, false).timeout
		if not is_inside_tree():
			return


func _do_dash() -> void:
	if dash_cd > 0 or battery < 3:
		thrusters.cough()
		return
	dash_cd = 1.6
	_dash_t = .26 if Game.stat.dash > 0 or trial > 0 else .17
	battery -= 2.0 * Game.stat.drain
	var w := seat.move()
	_dash_dir = (Vector3(w.x, 0, w.y) if w.length() > .2 else Vector3(0, 0, -1)).normalized().rotated(Vector3.UP, cam.yaw)
	thrusters.fire()
	cam.kick(.08)
	world.fx._fire("dust", position, 1.2)


func _dash_hits() -> void:
	for slot in world.trash.near_into(_attack_ids, position + Vector3(0, .7, 0), 1.0):
		var j := _attack_ids[slot]
		if (Game.stat.dash > 0 or trial > 0) and Data.trash[world.trash.type[j]].tier <= 2:
			world.trash.damage(j, _damage_now() * 2.0, Thrusters.aside(world.trash.center(j), position, _dash_dir), self, 5.0)


func _do_recall() -> void:
	if Game.stat.recall <= 0:
		denied.emit("Unlock Homing Beacon in Upgrades")
		return
	if near_base:
		return
	beam_to(base_spot())


## Vanish here and stand there a moment later.
func beam_to(at: Vector3) -> void:
	input_locked = true
	world.fx.ring(position, 2.5, .6, Color(.4, .8, 1, .8))
	Sfx.play("scan", -2, .7)
	await get_tree().create_timer(.7, false).timeout
	if not is_inside_tree():
		return
	if flight:      # a district came back in this moment: go when the camera is here again
		await flight.finished
	spawn_at(at, cam.yaw)
	await world.arrive(self, at)
	if not is_inside_tree():
		return
	world.fx.ring(position, 2.5, .6, Color(.4, .8, 1, .8))
	input_locked = false


## On the steel plate, facing the Drop-off machine, with room for both players.
func base_spot() -> Vector3:
	return world.dropoff.to_global(Vector3(0.0 if seat.index < 1 else 1.3, 0, -2.95))


## Where the winch brings it: to the truck if that is nearer than the base.
func rescue_spot() -> Vector3:
	var t := world.truck
	var spot := base_spot()
	if t and t.own and t.riders.is_empty() and position.distance_to(t.position) < position.distance_to(world.dropoff.position):
		spot = t.beside(self)
	for q in world.players:      # split screen: back to the other player if the way would be too long
		if q != self and not q.dead and world is MetroWorld and q.position.distance_to(spot) > MetroWorld.WARN:
			spot = q.position + Vector3(1.3, 0, 0).rotated(Vector3.UP, q.cam.yaw)
	return spot


## Into the truck, or out of it.
func boards(yes: bool) -> void:
	_clear_jump()
	dive.stop()
	slam_charge = -1
	_punch_hit = -1
	sprinting = false
	_dash_t = 0
	_vy = 0
	_air = false
	velocity = Vector3.ZERO
	_set_pulling(false)
	rig.visible = not yes
	cam.hands.visible = not yes
	_body.disabled = yes


func tick_uptime(dt: float) -> void:
	if not locked():
		if mouse_moved or seat.playing():
			_active_left = AFK_AFTER
		if _active_left > 0:
			Game.advance_uptime(maxi(0, seat.index), minf(dt, _active_left))
			_active_left = maxf(0, _active_left - dt)
	mouse_moved = false


func _shutdown() -> void:
	if dead:
		return
	dead = true
	var slot := maxi(0, seat.index)
	var record := Game.record(world.key)
	var rescue := "first_rescue_%d" % slot
	cargo_protected = Game.stat.blackbox > 0 or not record.get(rescue, false)
	Game.diary.event("shutdown", "protected" if cargo_protected else "loss", str(slot), carried)
	record[rescue] = true
	_landed = 0
	_haymaker = false
	_active_left = 0
	combo = 0
	_combo_grace = 0
	battery = 0
	velocity = Vector3.ZERO
	dive.stop()
	Sfx.play("shutdown", 0)
	seat.rumble(.5, .2, .8)
	winch.start()
	shutdown_started.emit()
	if not cargo_protected:
		var drop := ScrapSim.Recovery.new()
		for m in 5:
			var lost := hopper[m] * (1.0 - Data.SHUTDOWN_KEEP)
			hopper[m] -= lost
			if lost > .2:
				world.scrap.spawn(position + Vector3(0, 1.4, 0), Vector3(randf_range(-2, 2), 3, randf_range(-2, 2)), m, lost, drop)
				recovery = drop
		carried *= Data.SHUTDOWN_KEEP
	await get_tree().create_timer(3.2, false).timeout
	if not is_inside_tree():
		return
	winch.stop()
	var at := rescue_spot()
	spawn_at(at, cam.yaw)
	await world.arrive(self, at)
	if not is_inside_tree():
		return
	position.y += Winch.DROP      # the winch lets go above the plate
	prev_pos = position
	_vy = 0
	_air = true
	battery = Game.stat.battery * .5
	dead = false
	load_changed.emit()
	Sfx.play("reboot", -2)
	rebooted.emit()
