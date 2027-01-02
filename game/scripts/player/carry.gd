class_name Carry
extends Node
## Interact picks up a piece of trash of tier 2 or 3, plus tier 4 with Ground Slam. HOD-7 holds it overhead, and punch or interact throws it where the
## reticle points. It is the item itself, not a copy: TrashBodies keeps its body aside meanwhile and lets it fly again.

const PRIORITY := 1             ## the least of all: trash lies everywhere
const LIFT := .34               ## seconds from the ground to overhead
const SPEED := [16.0, 13.5, 11.0]     ## m/s, tier 2 through 4
const COST := 1.0               ## battery for a throw. A punch costs .3, a full Ground Slam 3
const POWER := [3.0, 5.0, 10.0]       ## a direct hit, times the damage of a punch. A full Ground Slam does 5 to everything around it
const SLOW := .85               ## walking speed with a load
const LESSONS := 3              ## throws after which the prompt stays away
const WATCH := 1.3              ## seconds in which HOD-7 keeps looking at what it threw
const DOTS := 32
const TICKS := 4                ## one sweep and one dot every four physics ticks
const RANGE := 40.0
const SEEN := 1 | TrashBodies.BIG | TrashBodies.LITTER | TrashBodies.LAND

var player: Player
var item := -1:
	set(value):
		item = value
		if item < 0 and _trail:
			_trail.hide()
var _t := 0.0
var _from := Transform3D()
var _clear := Transform3D()
var grip := 0.0                 ## 1 = narrow: the fists close on its sides. 0 = wide: it lies on top of them
var _now := false               ## throw was pressed while the item was still on its way up
var _gone := -1                ## the item thrown last
var _since := WATCH            ## seconds since then
var _trail: MultiMeshInstance3D
var _sweep := PhysicsShapeQueryParameters3D.new()
var _ids := PackedInt32Array()


## Are the hands full, with trash or with a block from a machine?
func holding() -> bool:
	return item >= 0 or player.blocks.holding()


## Does the robot face where the player looks?
func facing() -> bool:
	return holding() or _since < WATCH


## How far the load is on its way up, 0 to 1.
func lifted() -> float:
	return smoothstep(0, LIFT, _t) if item >= 0 else player.blocks.lifted()


## A second magnet can support a heavy load until the throw.
func _support() -> Player:
	for friend in player.world.players:
		if friend != player and friend.awake() and not friend.truck and not friend.carry.holding() and friend.seat.pressed("magnet") and player.position.distance_to(friend.position) <= 4:
			return friend
	return null


func can_lift(i: int) -> bool:
	var tf := player.world.trash
	if i == _gone and _since < WATCH and tf.moving[i]:      # it is just leaving the hands
		return false
	if i < 0 or not tf.alive[i] or tf.slab[i] or tf.wreck.has(i) or tf.held.has(i):
		return false
	var tier: int = Data.trash[tf.type[i]].tier
	return tier in [2, 3] or (tier == 4 and (Game.stat.slam > 0 or _support() != null))


## Source for Interact.
func offer() -> Dictionary:
	var quiet: bool = Game.throws >= LESSONS or player.seat.pressed("punch")
	if player.blocks.holding():
		return {}
	if item >= 0:
		return {"text": "" if quiet else "Throw", "priority": PRIORITY, "at": player.position, "run": toss}
	var i := player.aim_item
	if not can_lift(i) or player.slam_charge >= 0 or player.unloader.busy():
		return {}
	return {"text": "" if quiet else "Pick up", "priority": PRIORITY, "at": player.world.trash.center(i), "run": lift.bind(i)}


func lift(i: int) -> void:
	var tf := player.world.trash
	if holding() or not can_lift(i) or not tf.bodies.grab(i):
		return
	item = i
	if Data.trash[tf.type[i]].tier == 4:
		var friend := _support()
		if friend:
			friend.told.emit("Team lift! Hold Magnet and stay close", "good")
			player.told.emit("Team lift! Punch to launch", "good")
	player._punch_hit = -1      # a swing on its way does not land any more
	player.aim_help._goal = -1
	player.slam_charge = -1
	_t = 0
	_now = false
	_from = tf.bodies._at(i)
	_clear = _from
	var half := tf.box_half(i)
	grip = 1.0 - smoothstep(.32, .5, maxf(half.x, half.z))
	Sfx.play("haul_grab", -4, 1.1)
	player.seat.rumble(.2, .4, .1)
	player.world.fx._fire("dust", tf.pos[i], .5 + tf.rad[i])


func toss() -> void:
	_now = item >= 0


## Out of the hands without a throw.
func drop() -> void:
	if item >= 0:
		player.world.trash.place(item, _release_pose(item))
		player.world.trash.bodies.launch(item, Vector3.ZERO)
		item = -1


func _exit_tree() -> void:      # the city can outlive its robots, see "Loading" in ARCHITECTURE.md
	var tf := player.world.trash
	if item >= 0 and is_instance_valid(tf) and tf.bodies.is_inside_tree():
		drop()


# Runs after Rig and CamRig, so that the item stays in the hands. Punch is read here: while something is held it throws,
# also in the air and on the plate.
func _process(dt: float) -> void:
	_since += dt
	if item < 0:
		if player.world.players.size() > 1 and player.seat.pressed("magnet"):
			catch_pass()
		return
	var tf := player.world.trash
	if not tf.alive[item]:      # it blew up, or its district was restored
		item = -1
		return
	if player.dead or (Data.trash[tf.type[item]].tier == 4 and Game.stat.slam <= 0 and not _support()):
		drop()
		return
	player._punch_cd = .4      # no fist is free. This keeps up while the item is held and a moment after
	if player.awake():
		if player.seat.just("punch"):
			toss()
		elif ["slam", "wave", "magnet"].any(func(a): return player.seat.just(a)):
			player.denied.emit("Hands full. Throw it first")
	_t += dt
	var goal := overhead(tf.box_half(item))
	var k := lifted()
	var x := Transform3D(Basis(_from.basis.get_rotation_quaternion().slerp(goal.basis.get_rotation_quaternion(), k)), _from.origin.lerp(goal.origin, k))
	tf.place(item, _safe_pose(item, x))
	tf._push(item)
	if _now and _t >= LIFT:
		_throw()
	elif _t >= LIFT:
		_preview()


## A pass uses the same airborne body and the normal lift animation.
func catch_pass() -> void:
	if not player.awake() or holding() or player.truck or player.unloader.busy() or player.slam_charge >= 0:
		return
	var tf := player.world.trash
	for friend in player.world.players:
		if friend == player or friend.carry._since > WATCH:
			continue
		var i := friend.carry._gone
		if i < 0 or not tf.bodies.flying_from(i, friend) or not can_lift(i):
			continue
		if tf.center(i).distance_to(player.chest()) < 2.6 and tf.center(i).distance_to(friend.chest()) > 2:
			lift(i)
			if item == i:
				friend.carry._gone = -1
				player.told.emit("Caught! Punch to throw", "good")
			return


## Where the middle of a load with these half sizes belongs. The long side lies across both hands.
func overhead(half: Vector3) -> Transform3D:
	var rig := player.rig
	var turn := PI / 2 if half.z > half.x else 0.0
	if rig.fp:
		var eye := player.cam.cam.global_transform
		return Transform3D(eye.basis.orthonormalized() * Basis(Vector3.UP, turn), eye * Vector3(0, .62 + half.y, -1.25 - minf(half.x, half.z)))
	var hands: Vector3 = (rig.parts.HandL.global_position + rig.parts.HandR.global_position) * .5
	return Transform3D(Basis(Vector3.UP, rig.body_yaw + turn), hands + Vector3(0, lerpf(half.y + .10 * rig.size, half.y * .35, grip), 0))


## Test the entire load, including the corners when the hands turn.
func _safe_pose(i: int, x: Transform3D) -> Transform3D:
	var tf := player.world.trash
	var space := player.get_world_3d().direct_space_state
	_sweep.shape_rid = tf.bodies._shape(i)
	_sweep.collision_mask = TrashBodies.SOLID
	_sweep.transform = Transform3D(x.basis, _clear.origin)
	_sweep.motion = x.origin - _clear.origin
	if _sweep.motion.length_squared() > .000001:
		x.origin = _clear.origin + _sweep.motion * space.cast_motion(_sweep)[0]
	_sweep.motion = Vector3.ZERO
	_sweep.transform = x
	if space.intersect_shape(_sweep, 1).is_empty():
		_clear = x
	return _clear


func _release_pose(i: int) -> Transform3D:
	return _safe_pose(i, player.world.trash.bodies._at(i))


func _speed(tier: int) -> float:
	return 17.0 if tier == 4 and _support() else SPEED[tier - 2]


func _make_trail() -> void:
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color(.35, 1, 1)
	var dot := SphereMesh.new()
	dot.radial_segments = 8
	dot.rings = 4
	dot.material = ink
	var dots := MultiMesh.new()
	dots.transform_format = MultiMesh.TRANSFORM_3D
	dots.mesh = dot
	dots.instance_count = DOTS
	_trail = MultiMeshInstance3D.new()
	_trail.multimesh = dots
	_trail.layers = CamRig.hands_layer(player.seat.index)
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	add_child(_trail)


## Step as the rigid body does. Sweep its box between dots, stopping at the first contact.
func _preview() -> Vector3:
	if not _trail:
		_make_trail()
	var tf := player.world.trash
	var tier: int = Data.trash[tf.type[item]].tier
	var x := _release_pose(item)
	var v := aim(x.origin, _speed(tier))
	var spin := TrashBodies.spin(v)
	var dt := 1.0 / Engine.physics_ticks_per_second
	var gravity := _gravity() * dt
	var drag := 1.0 - float(ProjectSettings.get_setting("physics/3d/default_linear_damp")) * dt
	var damp: float = PhysicsServer3D.body_get_param(tf.bodies._body[item], PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP)
	var turn := 1.0 - (damp + float(ProjectSettings.get_setting("physics/3d/default_angular_damp"))) * dt
	var space := player.get_world_3d().direct_space_state
	_sweep.shape_rid = tf.bodies._shape(item)
	_sweep.collision_mask = TrashBodies.SOLID
	var dots := _trail.multimesh
	_trail.show()
	for i in DOTS:
		_sweep.transform = x
		var angle := 0.0
		for tick in TICKS:
			v.y -= gravity
			v *= drag
			x.origin += v * dt
			spin *= turn
			angle += spin.length() * dt
		_sweep.motion = x.origin - _sweep.transform.origin
		if angle > 0:
			x.basis = x.basis.rotated(spin.normalized(), angle)
		var fraction := space.cast_motion(_sweep)[0]
		var hit := fraction < 1.0
		var at := _sweep.transform.origin + _sweep.motion * fraction
		# Keep a close landing from covering the reticle in first person.
		var size := minf(.40 if hit else .13, player.cam.cam.global_position.distance_to(at) * (.045 if hit else .025))
		dots.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * size), at))
		if hit:
			dots.visible_instance_count = i + 1
			return at
	dots.visible_instance_count = DOTS
	return Vector3.INF


func _gravity() -> float:
	return TrashBodies.GRAVITY * float(ProjectSettings.get_setting("physics/3d/default_gravity"))


func _throw() -> void:
	var p := player
	var tf := p.world.trash
	var i := item
	var tier: int = Data.trash[tf.type[i]].tier
	item = -1
	_gone = i
	_since = 0
	tf.place(i, _release_pose(i))
	p.battery -= COST * Game.stat.drain
	p.rig.slam()      # both arms come down
	tf.bodies.launch(i, aim(tf.bodies._at(i).origin, _speed(tier)), p)
	Sfx.play("swing", -1, .75)
	Sfx.play("jump_servo", -8, .8)
	p.cam.kick(.05)
	p.cam.punch_fov(1.0)
	p.seat.rumble(.3, .6, .12)
	Game.throws = mini(Game.throws + 1, LESSONS)


## Velocity that takes the item from here to what the reticle is on. If that is too far: as far as it goes.
func aim(from: Vector3, speed: float) -> Vector3:
	var dir := player.cam.aim_dir()
	var eye := player.cam.aim_from()
	var hit := player.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + dir * RANGE, SEEN))
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	var up := maxf(asin(dir.y) + .1, .6)      # radians above the horizon
	if hit:
		var to: Vector3 = hit.position - from
		var far := maxf(.1, Vector2(to.x, to.z).length())
		var g := _gravity()
		var s := speed * speed
		var root := s * s - g * (g * far * far + 2.0 * to.y * s)
		flat = Vector3(to.x, 0, to.z) / far
		up = atan((s - sqrt(root)) / (g * far)) if root >= 0 else maxf(up, atan(s / (g * far)))
	return (flat * cos(up) + Vector3.UP * sin(up)) * speed


## What a crash costs the thrown item itself. It grows with the player too, or throwing would beat punching for all light trash.
func wear(i: int, lost: float) -> float:
	var tf := player.world.trash
	return _blow(i, lost) * tf.item_mult(i) * .5


func _blow(i: int, lost: float) -> float:
	return player._damage_now() * POWER[Data.trash[player.world.trash.type[i]].tier - 2] * minf(1.0, lost * TrashBodies.IMPACT)


## A thrown item crashed into something: lost = the speed that cost it, along = where it was going.
## What it hits takes a blow that grows with the player.
## Lighter things that are hit directly take no less than from the fall of such an item.
func land(i: int, lost: float, along: Vector3) -> void:
	var tf := player.world.trash
	var at := tf.bodies._at(i).origin
	var from := at - along.normalized()
	var tier: int = Data.trash[tf.type[i]].tier
	if Data.trash[tf.type[i]].has("volatile"):      # no fuse: it goes off where it lands
		tf.blasts.light(i, from, player, 0.0)
		return
	var hard := minf(1.0, lost * TrashBodies.IMPACT)
	var tyre: bool = Data.trash[tf.type[i]].id == "car_tyre"
	var reach := tf.rad[i] + .35
	var hits := {}      # item -> the point that was struck
	var main := -1
	var closest := INF
	var nose := at + along.normalized() * tf.rad[i] * .6
	for slot in tf.near_into(_ids, at, reach + 1.5):
		var j := _ids[slot]
		if j == i:
			continue
		var spot := tf.surface(j, at)      # the middle of a bus can be far from where it was hit
		var gap := spot.distance_to(at)
		if gap < reach:
			hits[j] = spot
			gap = spot.distance_to(nose) + (.45 if tf.slab[j] else 0.0)      # as in TrashField.pick()
			if gap < closest and Data.trash[tf.type[j]].tier > 1:      # it flies through litter
				closest = gap
				main = j
	for j in hits:
		var dmg: float = _blow(i, lost) * tf.item_mult(j) * (1.0 if j == main else .5)
		if j == main and Data.trash[tf.type[j]].tier < tier:
			dmg = maxf(dmg, tf.hp0[j] * lost * TrashBodies.IMPACT)
		if j == main:
			player.world.fx.number(hits[j], Game.fmt(dmg), Color(.95, .9, .82), hard > .8)
		if tyre and hard > .4:
			tf.bodies.wake_above(j)
		tf.damage(j, dmg, from, player, (12.0 if tyre else 5.0) * hard, hits[j])
	player.world.fx.hit(at if main < 0 else hits[main], Data.trash[tf.type[i]].sound, 1.6)
	var near := 1.0 - smoothstep(4.0, 16.0, player.position.distance_to(at))
	player.cam.kick(.10 * hard * near)
	player.seat.rumble(.3 * near, .7 * hard * near, .12)
