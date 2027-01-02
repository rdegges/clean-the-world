class_name Unloader
extends Node3D
## Emptying the hopper is work: reach back, get a grip, heave the armful over, shove it into the Drop-off machine. Again.
## Player, Rig and Hands read `mode`, `u` and `side` from here. The units leave the hopper with the armful and count
## when it lands in the machine. From there it rides the belt to the Reclaimer, see Compound.

enum {IDLE, ARMFUL, TIP}

const CYCLE := .52                  ## seconds for one armful, before upgrades
const TIP_TIME := 1.65                ## seconds to lift the whole hopper overhead and empty it
const TIP_POUR := .40                ## the moment in it when the first scrap falls
const GRIP := .38                    ## moments in the cycle, 0..1
const LET_GO := .76
const PLATE_R := 1.9                 ## around the middle of the steel plate, in the space of the Drop-off machine

var player: Player
var mode := IDLE
var u := 0.0
var side := 1
var armful: Armful
var flying: Array[Armful] = []        ## thrown, not landed yet
var _units := PackedFloat32Array([0, 0, 0, 0, 0])
var _still := 0.0
var _passed := false
var _poured := 0.0
var _due := 0.0
var _full := 0.0
var rhythm := PressRhythm.new()
var _air := 0.0                      ## seconds until the last armful has landed and its beat is over
var _tipped := PackedFloat32Array([0, 0, 0, 0, 0])
var _guide := MeshInstance3D.new()
var _glow := 0.0


func _ready() -> void:
	rhythm.missed.connect(func():
		if player.near_base:
			player.world.reclaimer.vent())
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.4, 2.6)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/plate.gdshader")
	plane.material = mat
	_guide.mesh = plane
	_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_guide.layers = CamRig.hands_layer(player.seat.index)
	_guide.visible = false
	_guide.top_level = true
	add_child(_guide)
	_guide.global_transform = player.world.dropoff.global_transform.translated_local(Dropoff.PLATE + Vector3.UP * .16)


func _guide_plate(dt: float, at: Vector3) -> void:
	var target := 0.0
	if player.carried > 0 and not player.dead and at == Vector3.INF:
		var distance := player.position.distance_to(_guide.global_position)
		target = 1.0 - smoothstep(Data.CHARGE_R, Data.CHARGE_R * 2.0, distance)
	if _glow == target:
		return
	_glow = move_toward(_glow, target, dt * 4.0)
	_guide.visible = _glow > 0
	_guide.set_instance_shader_parameter("glow", _glow)


func busy() -> bool:
	return mode != IDLE


## Does the robot stand on the steel plate in front of the Drop-off machine?
func on_plate() -> bool:
	return player.world.dropoff.on_plate(player.position, player.rig.size)


## Where the load goes, or INF when the robot does not stand at a drop-off.
func spot() -> Vector3:
	var w := player.world
	if on_plate():
		return w.dropoff.to_global(Dropoff.MOUTH)
	var into := truck()
	if into:
		return into.mouth(player.position)
	if w is MetroWorld:
		var local := (w as MetroWorld).local_site(player.position)
		if local and local.choice == "salvage" and local.nearby(player.position):
			return local.position + Vector3(2.2, 1.4, 0)
	for post: DistrictOutpost in w.outposts.values():
		if post.accepts() and post.contains(player.position):
			return post.position + Vector3.UP * .25
	if player.near_pad and w.pads_unload:
		for p in w.pads:
			if player.position.distance_to(p) < 3.0:
				return p + Vector3(0, .25, 0)
	return Vector3.INF


## The truck that this robot can load from where it stands.
func truck() -> Truck:
	var t := player.world.truck
	return t if t and t.takes(player.position) and not on_plate() else null


## Seconds one armful takes now.
func cycle() -> float:
	return rhythm.cycle(CYCLE / Game.stat.unload)


## How hot the chain makes the furnace, 0..1. All beats of a full hopper make it 1. Better claws leave fewer beats, so each counts for more.
func heat() -> float:
	if not player.near_base:
		return 0.0
	var beats := PressRhythm.TIP_HITS if Game.stat.tip > 0 else clampi(ceili(1.0 / Game.stat.grab) - 1, 1, PressRhythm.PEAK)
	return minf(1.0, float(rhythm.chain) / beats)


## While HOD-7 unloads, punch is the beat of the machine and not a punch.
func owns_punch() -> bool:
	return not fights() and (busy() or (_air > 0 and _still > 0))


## Relay Pads can have trash right beside them. There, punch hits what the player aims at, and there is no beat.
func fights() -> bool:
	return not player.near_base and (player.aim_item >= 0 or truck() != null)


func _process(dt: float) -> void:
	var at := spot()
	_guide_plate(dt, at)
	# Sprint through the plate to trade the rhythm bonus for an instant handoff.
	if not on_plate():
		_passed = false
	elif not _passed and not busy() and _air <= 0 and player.sprinting and player.speed_now > 1 and player.carried > 0 and player.awake() and not player.truck:
		_passed = true
		rhythm.clear()
		_deliver(player.take_from_hopper(player.carried))
		player.world.dropoff.stamp()
		player.world.fx.ring(player.position, 2, .4, UiKit.AMBER)
		Sfx.play("haul_drop", -4)
	var calm: bool = player.truck == null and player.speed_now < .9 and not player.locked() and (owns_punch() or not player.seat.pressed("punch")) and player.slam_charge < 0 and not player.carry.holding()
	_still = _still + dt if calm and at != Vector3.INF else 0.0
	_listen(dt, at)
	match mode:
		IDLE:
			if _air <= 0:
				rhythm.clear()
			elif _still <= 0:      # walked away: what flies still counts, but there is nothing to press for
				rhythm.drop()
			if _still > .12 and player.carried > 0:
				_begin()
		ARMFUL:
			_armful(dt, at)
		TIP:
			_tip(dt, at)


func _listen(dt: float, at: Vector3) -> void:
	_air = maxf(0, _air - dt)
	rhythm.tick(dt)
	if fights():
		rhythm.drop()
	if not player.seat.just("punch") or at == Vector3.INF or not owns_punch() or not player.awake():
		return
	var before := heat()
	if rhythm.press(PressRhythm.TIP_HITS if mode == TIP else 1):
		if mode == TIP:      # what is already in the machine counts too
			_pay(_tipped, rhythm.bonus())
		if player.near_base:
			player.world.dropoff.stamp()
			player.world.reclaimer.stoke(heat())
			if before < 1 and heat() >= 1:
				var record := Game.record(player.world.key)
				record.hot_loads = int(record.get("hot_loads", 0)) + 1
				if record.hot_loads % 5 == 0:
					Game.add_chips(1)
					player.told.emit("Sorting line found a Chip!", "chips")
		player.world.fx._fire("spark", at, 1.6)
		Sfx.play("pickup", -3, Sfx.PENTA[mini(rhythm.chain, 5)])
		player.cam.kick(.06)
		player.seat.rumble(.4, .7, .12)


## Only scrap delivered by a player counts, not the bots or the beat bonus.
func _deliver(units: PackedFloat32Array, into: Truck = null) -> void:
	if into:      # it is worth something once the truck has tipped it
		# A second seat or another flying armful may have filled the last space.
		var mass := 0.0
		for u in units:
			mass += u
		var share := minf(1, into.room() / maxf(mass, .000001))
		if share < 1:
			for m in 5:
				var spare := units[m] * (1.0 - share)
				player.hopper[m] += spare
				player.carried += spare
				units[m] *= share
			player.load_changed.emit()
		into.add(units)
		return
	player.world.press_add_all(units)
	Game.reward_first_haul(units)
	_pay(units, rhythm.bonus())


## A well-fed press gets more out of the same scrap.
func _pay(units: PackedFloat32Array, share: float) -> void:
	for m in 5:
		var extra := units[m] * share
		if extra > 0:
			player.world.press_add(m, extra)
			# Value just this player's extra scrap at the rates when it enters the shared press.
			rhythm.extra_watts += extra * Game.unit_value(Data.MATERIALS[m], player.world.heal)


func _begin() -> void:
	u = 0.0
	_full = player.carried
	if Game.stat.tip > 0 and player.carried > player.capacity() * .15:
		mode = TIP
		_poured = 0.0
		_tipped.fill(0)
		rhythm.clear()
		rhythm.expect(TIP_POUR * _tip_time())
		Sfx.play("haul_grab", -5, .8)
	else:
		mode = ARMFUL
		side = -side


func _stop() -> void:
	if armful and armful.held:      # changed its mind: back into the hopper
		for m in 5:
			player.hopper[m] += _units[m]
			player.carried += _units[m]
		player.load_changed.emit()
		armful.queue_free()
	armful = null
	mode = IDLE
	if _air <= 0:
		rhythm.clear()


## Units of the armful that is out of the hopper but not thrown yet.
func in_hands() -> PackedFloat32Array:
	return _units if armful and armful.held else PackedFloat32Array([0, 0, 0, 0, 0])


## The robot leaves: what flies lands now, and what it holds goes back into the hopper.
func finish() -> void:
	_stop()
	for a in flying.duplicate():
		a.arrive()


func _armful(dt: float, at: Vector3) -> void:
	var was := u
	u += dt / cycle()
	var has := armful != null
	if at == Vector3.INF or player.dead or (_still <= 0 and not has and was < LET_GO):
		_stop()
		return
	if was < GRIP * .72 and u >= GRIP * .72:
		Sfx.play("haul_grab", -6, clampf(.85 + .15 * Game.stat.unload, .9, 1.3))
	if was < GRIP and u >= GRIP:
		_units = player.take_from_hopper(maxf(1.0, player.capacity() * Game.stat.grab))
		player.rig.gulp()
		player.cam.kick(.018)
		player.seat.rumble(.15, .3, .10)
		armful = Armful.new()
		armful.setup(_units, player.rig.size * (.85 + Game.stat.grab) * (1.0 + rhythm.bonus()))
		player.world.add_child(armful)
		if player.carried > 0:      # the bonus is for the next armful, so the last one has no beat
			rhythm.expect(1.0, true)
	if armful:
		rhythm.aim(maxf(0, LET_GO - u) * cycle() + armful.flight(at))
	if was < LET_GO and u >= LET_GO and armful:
		_let_go(at)
	if u >= 1.0:
		if player.carried > 0 and _still > 0:
			u = 0.0
			side = -side
		else:
			mode = IDLE


func _let_go(at: Vector3) -> void:
	var w := player.world
	var units := _units.duplicate()
	var into := truck()
	var home: bool = player.near_base and into == null
	armful.units = units
	flying.append(armful)
	armful.fly(at, func(a: Armful):
		flying.erase(a)
		_deliver(units, into)
		if fights():      # no beat, so nothing to keep the bonus going
			rhythm.chain = 0
		var near := player.position.distance_to(at) < 12
		if home:
			w.dropoff.feed(a)
		else:
			w.fx._fire("spark", at, 1.0)
			a.queue_free()
		if near:
			player.cam.kick(.05)
			player.seat.rumble(.5, .8, .16)
		Sfx.play_at("haul_drop", at, 1.0))
	_air = armful.flight(at) + PressRhythm.LATE
	rhythm.aim(armful.flight(at), true)
	armful = null
	Sfx.play("swing", -9, .7)
	player.seat.rumble(.1, .3, .08)


func _tip_time() -> float:
	return TIP_TIME / pow(Game.stat.unload, .6)


## The whole hopper goes overhead and pours.
func _tip(dt: float, at: Vector3) -> void:
	u += dt / _tip_time() * rhythm.speed()
	if at == Vector3.INF or player.dead or (_still <= 0 and u < .3):
		_stop()
		return
	var want := smoothstep(TIP_POUR, .76, u)
	if want > _poured and player.carried > 0:
		if _poured == 0.0:
			Sfx.play("deposit", -1, .85)
			player.cam.kick(.05)
			player.seat.rumble(.4, .6, .5)
		var part := _full * (want - _poured)
		_poured = want
		var units := player.take_from_hopper(part if want < .999 else player.carried)
		_deliver(units, truck())
		for m in 5:
			_tipped[m] += units[m]
		_due += dt * 70.0
		if randf() < dt * 9.0:
			player.world.fx._fire("spark" if randf() < .6 else "dust", at + Vector3(randf_range(-.7, .7), .1, 0), 1.0)
			player.cam.kick(.012)
		while _due >= 1.0:
			_due -= 1.0
			var from := player.rig.hopper_mouth() + Vector3(randf_range(-.3, .3), 0, randf_range(-.2, .2)) * player.rig.size
			player.world.toss(from, at + Vector3(randf_range(-.6, .6), 0, randf_range(-.2, .2)), _roll(), player.near_base and truck() == null, 25.0)
	if u >= 1.0:
		mode = IDLE
		Sfx.play("land", -12, 1.2)
		player.cam.kick(.03)


func _roll() -> int:
	var h := player.hopper
	var r := randf() * maxf(.01, h[0] + h[1] + h[2] + h[3] + h[4])
	for m in 5:
		r -= h[m]
		if r <= 0:
			return m
	return 2


## How far each part of the movement is, 0..1: x = reaching back, y = load overhead, z = shoving.
func phase3() -> Vector3:
	if mode == TIP:
		return Vector3(0, smoothstep(.06, .34, u) * (1.0 - smoothstep(.80, .98, u)), smoothstep(.34, .44, u) * (1.0 - smoothstep(.76, .84, u)))
	return Vector3(smoothstep(0.0, GRIP * .7, u) * (1.0 - smoothstep(GRIP + .04, .56, u)),
		smoothstep(GRIP + .02, .56, u) * (1.0 - smoothstep(.62, LET_GO, u)),
		smoothstep(.62, LET_GO, u) * (1.0 - smoothstep(.84, 1.0, u)))


## A bundle of scrap: in the hands, in the air, or in the machine.
class Armful extends Node3D:
	var held := true
	var units := PackedFloat32Array([0, 0, 0, 0, 0])
	var size := 1.0
	var _from := Vector3.ZERO
	var _to := Vector3.ZERO
	var _t := -1.0
	var _dur := .4
	var _land: Callable

	func setup(units: PackedFloat32Array, s: float) -> void:
		size = s
		var sum := maxf(.01, units[0] + units[1] + units[2] + units[3] + units[4])
		for i in 15:
			var r := randf() * sum
			var m := 0
			while m < 4 and r > units[m]:
				r -= units[m]
				m += 1
			if i < 5 and units[2] > .05:      # the big pieces are metal, so it looks as heavy as it is
				m = 2
			var n := MeshInstance3D.new()
			n.mesh = Mats.mesh("res://assets/models/robots/scrap_%s.glb" % Data.MATERIALS[m])
			n.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
			var big := 1.0 - i / 15.0
			var dir := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
			n.position = dir * Vector3(.26, .15, .17) * (1.0 - big * .8) * s
			n.rotation = Vector3(randf(), randf(), randf()) * TAU
			n.scale = Vector3.ONE * lerpf(1.5, 3.2, big) * s * (.6 if m == 3 else 1.0)
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(n)

	func layer(l: int) -> void:
		for c in get_children():
			c.layers = l

	func fly(to: Vector3, land: Callable) -> void:
		held = false
		layer(1)
		var hands := get_parent() as Hands
		if hands:      # out of the shrunk first-person space, to the same place on the screen
			var cam: Node3D = hands.get_parent()
			var at := cam.to_global(position)
			var turn := global_basis.get_rotation_quaternion()
			reparent(hands.player.world, false)
			transform = Transform3D(Basis(turn), at)
		_from = global_position
		_to = to
		_t = 0.0
		_dur = flight(to)
		_land = land

	## Seconds from the hands to the machine.
	func flight(to: Vector3) -> float:
		return .26 + global_position.distance_to(to) * .055

	func _process(dt: float) -> void:
		if _t < 0:
			return
		_t += dt / _dur
		var k := minf(_t, 1.0)
		global_position = _from.lerp(_to, k) + Vector3(0, sin(k * PI) * .35 + (1.0 - k) * k * .5, 0)
		rotation.x -= dt * 5.0
		if _t >= 1.0:
			arrive()

	func arrive() -> void:
		_t = -1.0
		_land.call(self)
