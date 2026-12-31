class_name Perch
extends Node
## A songbird that lands on HOD-7. After a while of standing still on living ground, one bird of the city's own flock comes to the
## rim of the hopper, or to a shoulder when the camera looks at the robot's face. It hops about and sings, and it pays nothing.

const BIRDS := ["songbird", "finch"]
const STILL := 6.0                   ## seconds of standing still until one comes
const HEALED := .5                   ## how alive the ground must be
const FAR := 45.0                    ## birds further away do not notice
const STAY := 24.0                   ## seconds a visit lasts at most
const RIDE := 10.0                   ## seconds of it that the robot may walk
const SLOW := .6                     ## share of the walking speed. Faster than this and it flies off
const REST := 90.0                   ## between two visits
const HOP := .24                     ## seconds
const SONG := 2.2
const SPOTS := 9                     ## places looked at along the rim

var player: Player
var bird: Fauna.Animal               ## the one that comes, or sits there
var kind: Fauna.Species
var landed := false
var _still := 0.0
var _wait := 0.0
var _left := 0.0
var _ride := 0.0
var _part: Node3D                    ## what it sits on
var _places := PackedVector3Array()  ## footholds next to each other, in the space of _part
var _at := 0
var _from := Vector3.ZERO
var _hop := 1.0                      ## progress of a hop, 1 = sits
var _sing := 0.0                     ## seconds left of its song
var _turn := 0.0                     ## where it faces, relative to the robot
var _next := 0.0
var _acts := 0


func _ready() -> void:
	player.rig.rebuilt.connect(leave)      # the part under its feet is gone


func _exit_tree() -> void:
	leave()      # the city may stay for another robot


func _process(dt: float) -> void:
	var p := player
	_wait -= dt
	var noise := p.truck != null or p.greeting.noisy() or p._dash_t > 0
	_still = _still + dt if not noise and p.speed_now < .3 else 0.0
	if bird == null:
		if _still >= STILL and _wait <= 0 and p.greeting.at < 0 and not p.rig.fp:
			_still = STILL - .5      # if none can come now, ask again soon
			if p.world.heal_at(p.position.x, p.position.z) >= HEALED:
				_invite()
		return
	if noise:
		leave(p.dead or not p.locked())
	elif p.greeting.at >= 0 or p.speed_now > SLOW * Game.stat.speed:
		leave()
	elif not landed:
		landed = bird.state == Fauna.IDLE
		bird.goal = foothold()
	else:
		_left -= dt
		if p.speed_now >= .3:
			_ride -= dt
		if _left <= 0 or _ride <= 0:
			leave()
		else:
			_act(dt)


## Where its feet are.
func foothold() -> Vector3:
	return _part.to_global(_from.lerp(_places[_at], smoothstep(0, 1, _hop))) + Vector3(0, sin(_hop * PI) * .07, 0)


## Fauna asks this for as long as the bird sits, after the robot has moved.
func pose(a: Fauna.Animal, dt: float) -> void:
	a.pos = foothold()
	a.yaw = rotate_toward(a.yaw, player.rig.body_yaw + _turn, dt * 9.0)
	a.amp = .6 if _hop < 1 else 0.0
	a.phase += dt * 14.0
	a.want_look = -.35 + .2 * sin(_sing * 24.0) if _sing > 0 else 0.0


## It flies back to its flock. Fauna finds it a place. Does nothing when there is no bird.
func leave(scared := false) -> void:
	if bird == null:
		return
	if landed:
		_wait = REST
		if scared:
			player.world.fx.feathers(bird.pos + Vector3(0, .1, 0), Color(.95, .78, .25) if kind.id == "finch" else Color(.72, .40, .24))
			Sfx.play_at("swing", bird.pos, -14, 1.7)
	bird.perch = null
	bird.state = Fauna.IDLE
	bird.t = Fauna.UP
	bird = null
	kind = null
	landed = false


func _act(dt: float) -> void:
	_hop = minf(1.0, _hop + dt / HOP)
	_sing -= dt
	_next -= dt
	if _next > 0:
		return
	_acts += 1
	if _acts % 3 == 2:
		_sing = SONG
		_next = SONG + randf_range(.3, .8)
		Sfx.play_at("birdsong", bird.pos, -7, 1.2 if kind.id == "finch" else 1.0)
		return
	_from = _places[_at]
	_at = clampi(_at + (1 if randf() < .5 else -1), 0, _places.size() - 1)
	_hop = 0.0
	_turn = wrapf(_turn + randf_range(.5, 1.3) * (1 if randf() < .5 else -1), -PI, PI)
	_next = randf_range(.6, 1.4)


## The nearest bird that is not busy with anybody.
func _invite() -> void:
	var f: Fauna = player.world.fauna
	var least := INF
	var best := []
	for q in f.around(player.position, FAR):
		var d: float = q[1].pos.distance_squared_to(player.position)
		if q[0].id in BIRDS and d < least:
			least = d
			best = q
	if best.is_empty() or not _find_places():
		return
	_at = _places.size() / 2
	_from = _places[_at]
	_hop = 1.0
	var to := foothold()
	if f._blocked(to + Vector3(0, .3, 0), to + Vector3(0, 3, 0)):      # under a roof
		return
	kind = best[0]
	bird = best[1]
	_left = STAY
	_ride = RIDE
	_sing = 0.0
	_acts = 0
	_next = .7
	_turn = PI * .5 if randf() < .5 else -PI * .5
	f.visit(kind, bird, to, self)


## Looks for level footholds on the model itself, so every module and every fitting works.
func _find_places() -> bool:
	var rig := player.rig
	_places.clear()
	if absf(angle_difference(rig.body_yaw, player.cam.yaw)) < PI * .5:      # the camera sees its back
		_part = rig.parts.Hopper
		var a: Vector3 = rig.parts.SockMast.position
		var b: Vector3 = rig.parts.SockRim.position
		var run := PackedVector3Array()
		for i in SPOTS:
			var c := _rim(a.lerp(b, i / (SPOTS - 1.0)))
			if c == Vector3.INF or not run.is_empty() and absf(c.y - run[-1].y) > .06:      # something stands there
				run.clear()
			if c != Vector3.INF:
				run.append(c)
			if run.size() > _places.size():
				_places = run.duplicate()
		if not _places.is_empty():
			return true
	# The torso carries the shoulder, so the bird does not swing with the arm.
	_part = rig.parts.Torso
	for S in ["L", "R"] if randf() < .5 else ["R", "L"]:
		var arm: Node3D = rig.parts["UpperArm" + S]
		var c := _top(arm, Vector3.ZERO)
		if c != Vector3.INF:
			_places.append(_part.to_local(arm.to_global(c)))
			return true
	return false


## The sockets lie beside the rear rim, not on it.
func _rim(c: Vector3) -> Vector3:
	for i in 16:
		var hit := _top(_part, c + Vector3(0, 0, i * .015))
		if hit != Vector3.INF and absf(hit.y - c.y) < .3:
			return hit
	return Vector3.INF


## The highest point of a part above c, in the space of that part. INF where it is not level.
func _top(part: Node3D, c: Vector3) -> Vector3:
	var out := Vector3.INF
	var level := false
	for m: MeshInstance3D in part.find_children("*", "MeshInstance3D", true, false) + ([part] if part is MeshInstance3D else []):
		if m.mesh == null or m == player.rig.parts.Load or player.rig.parts.Load.is_ancestor_of(m):
			continue
		var to := part.global_transform.affine_inverse() * m.global_transform
		var back := to.affine_inverse()
		var hit := m.mesh.generate_triangle_mesh().intersect_ray(back * (c + Vector3(0, 3, 0)), (back.basis * Vector3.DOWN).normalized())
		if hit.is_empty():
			continue
		var at: Vector3 = to * (hit.position as Vector3)
		if out == Vector3.INF or at.y > out.y:
			out = at
			level = absf((to.basis * (hit.normal as Vector3)).normalized().y) > .8
	return out if level else Vector3.INF
