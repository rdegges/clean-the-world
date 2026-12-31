class_name WeakSpots
extends Node3D
## The glowing weak point of every big wreck (tier 5 and 6). A punch on it is always a critical hit. It moves when the wreck
## falls below 75, 50 and 25 % HP. A point is always on the drawn model, at punching height, with free ground in front of it.
## A wreck gets its point when a player first comes near. Nothing is saved: a loaded wreck is whole again.

const TIER := 5
const HIT := .45                     ## a blow this close to the point counts, m. weak_spot.gdshader draws a ring of this size
const NEAR := 11.0                   ## points glow this close to a player, m
const LOOK := .15                    ## time between two rounds of finding points, s
const RETRY := 2.5                   ## a wreck without any free side is looked at again after this long, s
const HOP := .3                      ## the glow flies to its new place in this time, s
const TRIES := 40


class Spot:
	var at := Vector3.ZERO           ## on the model
	var out := Vector3.ZERO          ## towards the free ground in front of it, in the axes of the model
	var stage := 4                   ## quarters of HP left when it was placed
	var glow: Glow


class Glow extends Node3D:
	var quad := MeshInstance3D.new()
	var light := OmniLight3D.new()
	var power := 0.0
	var flare := 0.0
	var hop := 1.0
	var from := Vector3.ZERO


static var _mesh: QuadMesh

var tf: TrashField
var _big := PackedInt32Array()       ## all wrecks that can have a point
var _spots := {}                     ## item -> Spot
var _shut := {}                      ## item -> time until the next look, for wrecks without a free side
var _wait := 0.0
var _turn := 0
var _ids := PackedInt32Array()
var _wall := PhysicsRayQueryParameters3D.new()
var _rng := RandomNumberGenerator.new()      ## its own, so it does not disturb seeded runs


func setup(field: TrashField) -> void:
	tf = field
	_wall.collision_mask = 1
	_wall.hit_from_inside = true
	for i in tf.count:
		if tf.alive[i] and not tf.slab[i] and Data.trash[tf.type[i]].tier >= TIER:
			_big.append(i)


## One glow in front of the camera behind the loading screen, so that the first real one does not stutter.
func warm(camera: Camera3D) -> void:
	var g := _make()
	g.position = Vector3(0, 0, -3)
	camera.add_child(g)


func has(i: int) -> bool:
	return _spots.has(i)


## Where the weak point of item i is now, in the world.
func point(i: int) -> Vector3:
	return tf.pose(i) * _spots[i].at


## The wreck whose weak point an aim ray means, or -1. Something in front of the point keeps its hits.
func aimed(from: Vector3, dir: Vector3, body: Vector3, reach: float) -> int:
	for i in _spots:
		if not _stands(i) or tf.pos[i].distance_to(body) > reach * 1.5 + tf.rad[i] + tf.hgt[i] + 2.0:
			continue
		var at := point(i)
		var along := (at - from).dot(dir)
		if along > 0 and at.distance_to(from + dir * along) < HIT and at.distance_to(body) < reach * 1.5 and _seen(i, from, at):
			return i
	return -1


## This item is no longer there, see MetroTrash.
func forget(i: int) -> void:
	var at := _big.find(i)
	if at >= 0:
		_big.remove_at(at)
	_shut.erase(i)
	if _spots.has(i):
		_drop(i)


func flare(i: int) -> void:
	if _spots.has(i) and _spots[i].glow:
		_spots[i].glow.flare = 1.0


func _process(dt: float) -> void:
	if tf == null or not tf.ready_ or tf.world.players.is_empty():
		return
	for i in _spots.keys():
		var s: Spot = _spots[i]
		if not _stands(i):
			_drop(i)
		elif s.glow:
			if _stage(i) < s.stage:
				_move(i)
			if _spots.has(i):
				_show(i, dt)
	for i in _shut.keys():
		_shut[i] -= dt
		if _shut[i] <= 0:
			_shut.erase(i)
	_wait -= dt
	if _wait <= 0:
		_wait = LOOK
		_look()


## Lights the points near the players. At most one new or doubtful point per round, so it never costs a frame.
func _look() -> void:
	var near := PackedInt32Array()
	for i in _big:
		if _stands(i) and not tf.hid[i] and _away(i) < NEAR + tf.rad[i]:
			near.append(i)
	var busy := false
	for i in near:
		if not _spots.has(i):
			if not busy and not tf.moving[i] and not _shut.has(i):
				busy = true
				_place(i)
		elif _spots[i].glow == null:
			_spots[i].glow = _make()
			add_child(_spots[i].glow)
	if busy or near.is_empty():
		return
	# A wreck may have rolled, or something may have come to lie in front of its point.
	_turn = (_turn + 1) % near.size()
	var i := near[_turn]
	if _spots.has(i) and not tf.moving[i]:
		var x := tf.pose(i)
		if not _free(i, x * _spots[i].at, x.basis * _spots[i].out, .3):
			_move(i)


## Street wreckage that sinks into the healing ground has no point any more.
func _stands(i: int) -> bool:
	return tf.alive[i] and not (tf.wreck.has(i) and tf.wreck[i].gone > 0)


func _away(i: int) -> float:
	var p := tf.pos[i]
	return tf.world.nearest(p).position.distance_to(p)


func _stage(i: int) -> int:
	return ceili(tf.hp[i] / tf.hp0[i] * 4.0)


## The next point: a step or a turn away, on the side of the player when that is possible.
func _move(i: int) -> void:
	var old: Spot = _spots[i]
	var x := tf.pose(i)
	var was := x * old.at
	if not _place(i, was, 3 * TRIES):
		if _free(i, was, x.basis * old.out, .3):      # nowhere else to go
			old.stage = _stage(i)
		else:
			_drop(i)
		return
	var s: Spot = _spots[i]
	s.glow = old.glow
	if s.glow:
		s.glow.from = s.glow.position
		s.glow.hop = 0.0
		tf.world.fx._fire("spark", was, 1.4)
		Sfx.play_at("scan", was, -12, 1.7)


func _drop(i: int) -> void:
	if _spots[i].glow:
		_spots[i].glow.queue_free()
	_spots.erase(i)


## Gives item i a new point. False when no side of it is free; an old point is then left as it was.
func _place(i: int, old := Vector3.INF, tries := TRIES) -> bool:
	var x := tf.pose(i)
	var box: AABB = x * Contact.box(tf.type[i])
	var p := tf.world.nearest(box.get_center()).position + Vector3.UP
	var found := []
	for n in tries:      # from outside straight at the wreck, as a fist would come
		var side := Vector3.FORWARD.rotated(Vector3.UP, (n + _rng.randf()) * TAU / tries)
		var to := x * Contact.some(tf.type[i], _rng)
		var low := tf.floor_height(to.x + side.x * tf.rad[i], to.z + side.z * tf.rad[i])
		var from := to + side * (box.size.length() + 1.0)
		if to.y < low + .5 or to.y > low + 1.8:
			from.y = low + _rng.randf_range(.6, 1.7)
		var at := _surface(i, x, from, -side)
		if not at.is_finite():
			continue
		var score := at.distance_to(p) + _rng.randf()
		if old.is_finite():
			var d := at.distance_to(old)
			score = score * .5 + absf(d - 2.2) + (6.0 if d < 1.1 else 0.0)
		found.append([score, at, side])
	found.sort_custom(func(a, b): return a[0] < b[0])
	for f in found:
		if _solid(i, x, f[1], f[2]) and _free(i, f[1], f[2]):
			var s := Spot.new()
			s.at = x.affine_inverse() * (f[1] as Vector3)
			s.out = x.basis.inverse() * (f[2] as Vector3)
			s.stage = _stage(i)
			_spots[i] = s
			return true
	_shut[i] = RETRY
	return false


func _surface(i: int, x: Transform3D, from: Vector3, dir: Vector3) -> Vector3:
	var hit := Contact.ray(tf.type[i], x.affine_inverse() * from, x.basis.inverse() * dir)
	return x * hit if hit.is_finite() else hit


## No glow on an aerial or deep inside a cabin: the model must go on around the point.
func _solid(i: int, x: Transform3D, at: Vector3, side: Vector3) -> bool:
	var across := side.cross(Vector3.UP) * .1
	for o in [across, -across, Vector3.UP * .18]:
		var p := _surface(i, x, at + side * 2.0 + o, -side)
		if not p.is_finite() or absf((p - at).dot(side)) > .4:
			return false
	return true


## Can HOD-7 stand in front of the point and hit it? slack: how much worse than a new point an old one may be, m.
func _free(i: int, at: Vector3, out: Vector3, slack := 0.0) -> bool:
	var flat := Vector3(out.x, 0, out.z).normalized()
	if out.normalized().dot(flat) < .7:      # it rolled over
		return false
	var foot := at + flat * 1.3
	foot.y = tf.floor_height(foot.x, foot.z)
	var up := at.y - foot.y
	if up < .4 - slack or up > 1.9 + slack or tf.world.is_water(foot.x, foot.z) or not tf.world.def.bounds.has_point(Vector2(foot.x, foot.z)):
		return false
	return _seen(i, foot + Vector3(0, 1.3, 0), at)


## Nothing stands between p and the point `at` on item i: no house, no other trash and not the item itself.
func _seen(i: int, p: Vector3, at: Vector3) -> bool:
	var to := at - p
	var far := to.length()
	if far < .05:
		return true
	var dir := to / far
	var body: StaticBody3D = tf.wreck[i].body if tf.wreck.has(i) else null
	_wall.exclude = [body.get_rid()] if body else []
	_wall.from = p
	_wall.to = at - dir * minf(.3, far * .5)
	if get_world_3d().direct_space_state.intersect_ray(_wall):
		return false
	for slot in tf.near_into(_ids, p + to * .5, far * .5):
		var j := _ids[slot]
		if j != i and Data.trash[tf.type[j]].tier < 2:
			continue
		var hit := _surface(j, tf.pose(j), p, dir)
		if hit.is_finite() and (hit - p).dot(dir) < far - (.35 if j == i else .1):
			return false
	return true


func _make() -> Glow:
	if _mesh == null:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/weak_spot.gdshader")
		mat.set_shader_parameter("ring", HIT)
		_mesh = QuadMesh.new()
		_mesh.material = mat
		_mesh.custom_aabb = AABB(-Vector3.ONE, Vector3.ONE * 2)      # the shader turns it
	var g := Glow.new()
	g.quad.mesh = _mesh
	g.quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.quad.set_instance_shader_parameter("phase", _rng.randf())
	g.add_child(g.quad)
	g.light.light_color = Color(1, .30, .14)
	g.light.omni_range = 2.6
	g.light.light_specular = .3
	g.light.light_volumetric_fog_energy = 0.0
	g.add_child(g.light)
	return g


func _show(i: int, dt: float) -> void:
	var s: Spot = _spots[i]
	var g := s.glow
	var x := tf.pose(i)
	var out := (x.basis * s.out).normalized()
	g.position = x * s.at
	if g.hop < 1.0:
		g.hop = minf(1.0, g.hop + dt / HOP)
		g.position = g.from.lerp(g.position, smoothstep(0, 1, g.hop)) + out * sin(g.hop * PI) * .5
	g.light.position = out * .4
	var away := _away(i) - tf.rad[i]
	g.power = move_toward(g.power, smoothstep(NEAR, NEAR - 3.0, away), dt * 3.0)
	g.flare = maxf(0, g.flare - dt * 5.0)
	g.quad.set_instance_shader_parameter("power", g.power)
	g.quad.set_instance_shader_parameter("flare", g.flare)
	g.light.light_energy = g.power * (.8 + g.flare * 2.5)
	if away > NEAR + 1.0 and g.power <= 0:
		g.queue_free()
		s.glow = null
