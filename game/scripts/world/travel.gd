class_name Travel
## One per mover. The floor and the bottom of an actor are both in world metres.
## Keep the query local to the mover so split screen cannot change its road.
const WALK := .7813     # tan(38 degrees)
const DRIVE := .4663    # tan(25 degrees)
const CROSS := .3249    # tan(18 degrees)
const STEP := .2
const STRIDE := .16

var floor_y := 0.0
var requested := Vector3.ZERO
var blocked := false
var reason := ""
var _ball := SphereShape3D.new()
var _rotors := CylinderShape3D.new()
var _cast := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	_cast.shape = _ball
	_cast.collision_mask = 1


func visible_from(world: CityWorld, a: Vector3, b: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(a, b, 1)
	return world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## Streamed decks have a height surface even when no Jolt mesh is present.
## Check the interval swept by the rotor disc, including a vertical descent.
func deck_between(world: CityWorld, at: Vector3, bottom: float, top: float) -> bool:
	if not world is MetroWorld:
		return false
	var road := (world as MetroWorld).stream.deck(at.x, at.z, top)
	return road > bottom


func clear_path(world: CityWorld, a: Vector3, b: Vector3, r: float, ignore := RID(), flying := false) -> bool:
	if flying:
		var half := minf(.5, r)
		if deck_between(world, b, minf(a.y, b.y) - half, maxf(a.y, b.y) + half):
			return false
		if not is_equal_approx(_rotors.radius, r) or not is_equal_approx(_rotors.height, half * 2):
			_rotors.radius = r
			_rotors.height = 2 * half
		_cast.shape = _rotors
	else:
		_cast.shape = _ball
	if not flying and not is_equal_approx(_ball.radius, r):
		_ball.radius = maxf(.03, r)
	_cast.transform = Transform3D(Basis.IDENTITY, a)
	_cast.motion = b - a
	_cast.exclude = [ignore] if ignore.is_valid() else []
	var space := world.get_world_3d().direct_space_state
	if not _cast.motion.is_zero_approx() and space.cast_motion(_cast)[0] < 1:
		return false
	_cast.transform.origin = b
	_cast.motion = Vector3.ZERO
	if space.intersect_shape(_cast, 1).is_empty():
		return true
	# A spawn or a changing obstacle can initially overlap. Only let it move
	# out of the surface, never further into it.
	_cast.transform.origin = a
	var contact := space.get_rest_info(_cast)
	return not contact.is_empty() and (b - a).dot(contact.normal) > .00001


## A high wall is not a slope. Only use contacts inside suspension travel.
func incline(tf: TrashField, at: Vector3, forward: Vector3, span: float) -> Vector3:
	var side := forward.cross(Vector3.UP)
	var limit := span * DRIVE
	var front := clampf(tf.support(at + forward * span) - at.y, -limit, limit)
	var rear := clampf(tf.support(at - forward * span) - at.y, -limit, limit)
	limit = span * CROSS
	var right := clampf(tf.support(at + side * span) - at.y, -limit, limit)
	var left := clampf(tf.support(at - side * span) - at.y, -limit, limit)
	var grade := (forward * (front - rear) + side * (right - left)) / (2 * span)
	return (Vector3.UP - grade.limit_length(DRIVE)).normalized()


static func wadeable(tf: TrashField, at: Vector3) -> bool:
	return not tf.wet(at) or tf.base_at(at) >= tf.world.water_level - .7


func _terrain(tf: TrashField, at: Vector3, dir: Vector3, radius: float, step: float, wheels: bool) -> bool:
	if tf.wet(at, step) and (wheels or not wadeable(tf, at)):
		return false
	var y := tf.support(at, step)
	if y - at.y > step + .005:
		return false
	var ahead := at + dir * radius
	var rise := tf.support(ahead, step) - (y if wheels else at.y)
	if rise > maxf(step, radius * (DRIVE if wheels else WALK)) + .01:
		return false
	# A step levels off. A sustained slope keeps rising beyond the lip.
	if rise > radius * (DRIVE if wheels else WALK) + .01:
		var beyond := tf.support(ahead + dir * radius, step) - y
		if beyond > maxf(step, 2 * radius * (DRIVE if wheels else WALK)) + .01:
			return false
	if wheels:
		var side := dir.cross(Vector3.UP) * radius
		if rise < -maxf(STEP, radius * DRIVE) or tf.wet(ahead):
			return false
		var cross := absf(tf.support(at + side) - tf.support(at - side))
		if cross > maxf(STEP, 2 * radius * CROSS):
			return false
	return true


## Static walls are already swept by the player's character body. Wheels use
## a sphere here. Validate each segment, including both axes of a diagonal slide.
func move(tf: TrashField, start: Vector3, delta: Vector3, radius: float, step: float, height: float, wheels := false, ignore := RID()) -> Vector3:
	requested = delta
	blocked = false
	reason = ""
	var at := start
	var n := maxi(1, ceili(delta.length() / STRIDE))
	var part := delta / n
	var hit := tf.collide(at, radius, step, height)
	floor_y = hit.y
	var overlap := Vector3(hit.x, 0, hit.z)
	# Separate a stationary player gently when a rolling piece moves into it.
	# The caller sweeps the corrected segment against buildings as well.
	if not wheels and overlap.length_squared() > .0009:
		var out := at + overlap.limit_length(.045)
		var check := tf.collide(out, radius, step, height)
		if check.x * check.x + check.z * check.z < overlap.length_squared() and check.y <= at.y + step and not tf.wet(out):
			at = out
			floor_y = check.y
			overlap = Vector3(check.x, 0, check.z)
	if delta.is_zero_approx():
		return at
	for k in n:
		var accepted := false
		var tangent := Vector3.ZERO
		for attempt in 4:
			var motion := part
			if attempt == 1:
				motion = tangent
			elif attempt == 2:
				motion.z = 0
			elif attempt == 3:
				motion.x = 0
			if motion.is_zero_approx() or attempt > 0 and motion == part:
				continue
			var next := at + motion
			if not _terrain(tf, next, motion.normalized(), radius, step, wheels):
				reason = "terrain"
				continue
			hit = tf.collide(next, radius, step, height)
			var feet := maxf(hit.y, next.y)
			if deck_between(tf.world, next, feet + .01, feet + height):
				reason = "ceiling"
				continue
			var push := Vector3(hit.x, 0, hit.z)
			if push.length_squared() > .000001 and push.length() > overlap.length() + .0001:
				reason = "item"
				if attempt == 0:
					tangent = part.slide(push.normalized())
				continue
			if wheels:
				var centre := Vector3.UP * (radius + .06)
				if not clear_path(tf.world, at + centre, next + centre, radius, ignore):
					reason = "wall"
					continue
			overlap = push
			floor_y = hit.y
			accepted = true
			at = next
			break
		if not accepted:
			blocked = true
			break
	return at


## A collapse or relocation can leave a machine straddling a cliff. A valid
## recovery site must hold the whole footprint, including its downhill side.
func stable(tf: TrashField, at: Vector3, radius: float) -> bool:
	if tf.wet(at):
		return false
	for axis: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		for sign_: int in [-1, 1]:
			var foot := at + axis * radius * sign_
			if tf.wet(foot) or absf(tf.support(foot) - at.y) > maxf(STEP, radius * DRIVE):
				return false
	var hit := tf.collide(at, radius, STEP)
	var centre := at + Vector3.UP * (radius + .06)
	return absf(hit.x) + absf(hit.z) < .01 and clear_path(tf.world, centre, centre, radius)


## Look at braking distance before choosing a climb. A blocked rotor can
## climb or sidestep, never jump directly to the height of the next roof.
func fly(tf: TrashField, at: Vector3, motion: Vector3, radius: float, clearance: float, speed: float, dt: float, ignore := RID()) -> Vector3:
	requested = motion
	blocked = false
	reason = ""
	var flat := Vector3(motion.x, 0, motion.z)
	var ahead := flat.normalized() * clampf(speed * speed / 12.0 + speed * .2, radius, 8)
	var y := tf.support(at) + clearance
	for i in range(1, 5):
		y = maxf(y, tf.support(at + ahead * (i * .25)) + clearance)
	var lift := clampf(maxf(motion.y, y - at.y), -4 * dt, 5 * dt)
	var up := Vector3.UP * lift
	if (flat + up).is_zero_approx():
		return at
	if tf.support(at + flat) + radius > at.y + lift:
		flat = Vector3.ZERO
		up = Vector3.UP * 5 * dt
	var side := flat.cross(Vector3.UP)
	for v: Vector3 in [flat + up, flat, Vector3.UP * 5 * dt, side + up, up - side]:
		if v.is_zero_approx() or tf.support(at + v) + radius > at.y + v.y and v.y <= 0:
			continue
		if clear_path(tf.world, at, at + v, radius, ignore, true):
			return at + v
	blocked = true
	reason = "rotors"
	return at
