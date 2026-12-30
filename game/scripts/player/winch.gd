class_name Winch
extends Node3D
## What a shutdown looks like: HOD-7 slumps, a cable from the Drop-off machine bites its foot and drags it off on its back, the
## screen cuts to black, and it wakes up at home. Only a show: Player._shutdown() decides what is lost and how long it all takes.
## The slide has no physics. It is worked out once, over ground a robot could walk on if there is any.

signal cut                     ## the screen goes black

# Seconds after the shutdown.
const HOOK := .6               ## the cable flies in
const BITE := .82              ## it has the foot
const PULL := .95              ## the slide begins
const CUT := 2.6
const SLIDE := 5.5             ## metres. It stops short of a wall, water or the face of a pile
const ENOUGH := 4.0            ## a way of this length is taken before the ones that turn further away from home
const TURNS := [0.0, .3, -.3, .6, -.6, .95, -.95, 1.4, -1.4]
const STEP := .5
const CABLE := 40.0            ## metres of cable that are drawn
const SPAN := 1.25             ## between two places where it can lie on a pile
const BEHIND := 5              ## steps of the way that lie behind the robot, under its back
const DROP := 1.5              ## metres that it falls onto the plate at home
const FOOT := "R"

var player: Player
var on := false
var away := false              ## the camera has left the robot, so a first-person player must see the body
var t := 0.0
var slid := 0.0
var length := 0.0
var dir := Vector3.FORWARD     ## level, towards home if nothing is in the way
var _from := Vector3.ZERO
var _way := PackedFloat32Array()      ## height of the ground, a value for each STEP
var _piles := PackedFloat32Array()    ## the same under the cable, for each SPAN
var _shot := Vector3.ZERO      ## the lens, from the feet
var _glide := false            ## it can get there without going through something
var _scrape_t := 0.0
var _cable := MultiMeshInstance3D.new()
var _hook := MeshInstance3D.new()
var _sparks: GPUParticles3D
var _dust: GPUParticles3D


func _ready() -> void:
	top_level = true
	process_priority = 1       # after the rig has posed the foot and CamRig has placed the camera
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(.55, .56, .58)
	steel.metallic = .6
	steel.roughness = .45
	steel.emission_enabled = true      # it has to be seen in the dark, against rubble
	steel.emission = Color(.30, .28, .24)
	var rope := CylinderMesh.new()
	rope.top_radius = .035
	rope.bottom_radius = .035
	rope.height = 1.0
	rope.radial_segments = 6
	rope.rings = 1
	rope.material = steel
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rope
	mm.instance_count = int(CABLE / SPAN) + 2
	_cable.multimesh = mm
	add_child(_cable)
	var clamp_ := TorusMesh.new()
	clamp_.inner_radius = .13
	clamp_.outer_radius = .20
	clamp_.rings = 16
	clamp_.ring_segments = 8
	var paint := steel.duplicate() as StandardMaterial3D
	paint.albedo_color = Color(.9, .5, .12)
	paint.emission = Color(.5, .22, .03)
	clamp_.material = paint
	_hook.mesh = clamp_
	add_child(_hook)
	_sparks = Fx._particles(120, .55, Fx.dot_texture(), Color(1, .42, .08), .11, 6.5, Vector3(0, -12, 0), .5, true, false)
	_dust = Fx._particles(36, 1.3, Fx.smoke_texture(), Color(.74, .64, .52, .8), 1.5, 1.8, Vector3(0, .3, 0), 1.0, false, true)
	for trail in [_sparks, _dust]:      # a stream while it slides, not one burst
		trail.one_shot = false
		trail.explosiveness = 0
		add_child(trail)
	_cable.hide()
	_hook.hide()


func start() -> void:
	on = true
	away = false
	t = 0.0
	slid = 0.0
	_scrape_t = 0.0
	_from = player.position
	_plan()
	_frame()


func stop() -> void:
	on = false
	away = false
	_sparks.emitting = false
	_dust.emitting = false
	_cable.hide()
	_hook.hide()


## From here on the slide moves the robot, and nothing else does.
func pulls() -> bool:
	return on and t >= PULL


## 0 on its feet .. 1 flat on its back.
func lying() -> float:
	return smoothstep(BITE, BITE + .32, t) if on else 0.0


## Shakes a loose limb as the robot bumps along.
func rattle(n: float) -> float:
	return sin(slid * 7.0 + n * 2.1) * lying() if pulls() else 0.0


## Where the light hangs that shows the robot, from its feet: on the side of the camera.
func light() -> Vector3:
	return (_shot * .4 - dir * lying()).limit_length(2.4 * player.rig.size)


## Where the rig stands, or lies: feet first, on its hopper.
func pose(stand: Transform3D) -> Transform3D:
	var k := lying()
	if k <= 0:
		return stand
	var size := player.rig.size
	var along := (dir * 2.0 + Vector3.UP * clampf(_ground(slid) - _ground(slid - 2.0), -1.2, 1.2)).normalized()
	var side := along.cross(Vector3.UP).normalized()
	var up := side.cross(along)
	var flat := Basis(side, -along, -up).rotated(along, rattle(0.0) * .13)
	var b := Basis(stand.basis.get_rotation_quaternion().slerp(flat.get_rotation_quaternion(), k))
	return Transform3D(b, stand.origin + up * k * size * (.72 + absf(rattle(1.0)) * .07))


# ---- the plan -------------------------------------------------------------------------
func _plan() -> void:
	var home := player.world.dropoff.position - _from
	home.y = 0
	var far := home.length()
	home = home.normalized() if far > .1 else Vector3.FORWARD
	var most := clampf(far - 2.0, 0, SLIDE)
	var best: Array[float] = []
	var score := -INF
	for loose in [false, true]:      # first a way around big items, else through them
		for a: float in TURNS:
			var d := home.rotated(Vector3.UP, a)
			var way := _march(d, most, loose)
			var s := (way.size() - 1) * STEP - absf(a)
			if s > score:
				score = s
				best = way
				dir = d
			if (way.size() - 1) * STEP >= minf(ENOUGH, most):
				break
		if (best.size() - 1) * STEP >= minf(ENOUGH, most):
			break
	length = minf(most, (best.size() - 1) * STEP)
	var tf := player.world.trash
	_way.clear()
	for i in range(-BEHIND, 0):
		var q := _from + dir * i * STEP
		_way.append(tf.floor_height(q.x, q.z))
	for y in best:
		_way.append(y)
	_piles.clear()
	for i in int(minf(CABLE, maxf(far, SLIDE + 2.0)) / SPAN) + 1:
		var q := _from + dir * i * SPAN
		_piles.append(tf.floor_height(q.x, q.z) + .1)
	_piles[-1] += 3.0      # the drum, on top of the machine


## Heights along a way, one for each step the robot can be dragged. The first is where it stands.
func _march(d: Vector3, most: float, loose: bool) -> Array[float]:
	var w := player.world
	var at := Vector3(_from.x, w.trash.floor_height(_from.x, _from.z), _from.z)
	var out: Array[float] = [at.y]
	for i in ceili(most / STEP):
		var to := _from + d * (i + 1) * STEP
		to.y = at.y
		var hit := w.trash.collide(to, .45, .8)
		var item := Vector2(hit.x, hit.z).length() > .05
		if w.is_water(to.x, to.z) or hit.y - at.y > .8 or item and not loose:
			break
		to.y = hit.y
		if _wall(at + Vector3.UP * .8, to + Vector3.UP * .8 + d * .5):
			break
		out.append(to.y)
		at = to
	return out


func _wall(a: Vector3, b: Vector3) -> bool:
	return not player.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1, [player.get_rid()])).is_empty()


## Height of the ground this many metres along the way.
func _ground(m: float) -> float:
	var x := clampf(m / STEP + BEHIND, 0, _way.size() - 1)
	var i := mini(int(x), _way.size() - 2)
	return lerpf(_way[i], _way[i + 1], x - i)


# ---- the camera -----------------------------------------------------------------------
## Takes the first place from which the whole slide is in view, or the one that sees the most of it.
func _frame() -> void:
	var size := player.rig.size
	var least := INF
	for high: float in [1.3, 2.3, 3.8]:
		for a: float in [.95, -.95, 1.35, -1.35, .55, -.55, 1.9, -1.9]:      # from behind its head, round to its feet
			var from := (-dir).rotated(Vector3.UP, a) * 3.5 + Vector3.UP * high
			var hidden := 0
			for m: float in [0.0, length]:
				var feet := _from + dir * m
				feet.y = _ground(m)
				var lens := feet + from * size
				for spot: Vector3 in [feet + Vector3.UP * size, feet - dir * 1.6 * size + Vector3.UP * .5]:
					hidden += _hidden(lens, spot)
			if hidden < least:
				least = hidden
				_shot = from * size
			if hidden == 0:
				break
		if least == 0:
			break
	var home := player.cam.cam.global_position
	_glide = _hidden(home, _from + _shot) == 0


## How much of the straight line between two points runs through walls and piles.
func _hidden(a: Vector3, b: Vector3) -> int:
	var n := 0
	for i in 8:
		var q := a.lerp(b, i / 8.0)
		if player.world.trash.floor_height(q.x, q.z) > q.y - .15:
			n += 1
	return n + (8 if _wall(b, a) else 0)


func _look() -> void:
	var cam := player.cam.cam
	var feet := player.shown_pos()
	var size := player.rig.size
	var k := lying()
	var lens := feet + _shot - dir * slid * .3      # it slides a little ahead of the camera
	lens.y = maxf(lens.y, player.world.trash.floor_height(lens.x, lens.z) + .5)
	var at := (feet + Vector3.UP * 1.1 * size).lerp(feet - dir * .7 * size + Vector3.UP * .5 * size, k)
	var goal := Basis.looking_at(at - lens)
	var w := smoothstep(.05, .65, t) if _glide else float(t > .3)
	var home := cam.global_transform
	cam.global_transform = Transform3D(Basis(home.basis.get_rotation_quaternion().slerp(goal.get_rotation_quaternion(), w)), CamFlight._between(home.origin, lens, w))
	away = cam.global_position.distance_to(player.chest()) > 1.6
	if away:
		player.world.trash.veil(cam.global_position, cam.global_position.lerp(at, .8), .15, player.seat.index)


# ---- the show -------------------------------------------------------------------------
func _process(dt: float) -> void:
	if not on:
		return
	var was := t
	t += dt
	var foot: Node3D = player.rig.parts["Foot" + FOOT]
	if t >= CUT:
		if was < CUT:
			_sparks.emitting = false
			_dust.emitting = false
			cut.emit()
		return
	if was < HOOK and t >= HOOK:
		Sfx.play_at("haul_grab", foot.global_position, 0, .8)
	if was < BITE and t >= BITE:
		player.world.fx._fire("spark", foot.global_position, 1.0)
		Sfx.play_at("hit_metal", foot.global_position, 2, .8)
		player.cam.kick(.12)
		player.seat.rumble(.6, .9, .12)
	if was < PULL + .15 and t >= PULL + .15:      # its back hits the ground
		player.world.fx._fire("dust", player.position - dir * player.rig.size, 1.5 * player.rig.size)
		Sfx.play_at("land", player.position, 2, .8)
		player.seat.rumble(.35, .5, CUT - t)
	if t >= PULL:
		_drag(dt)
	if not player.cam.override and not player.flight:
		_look()
	_lay(foot)


func _drag(dt: float) -> void:
	var u := (t - PULL) / (CUT - PULL)
	slid = length * lerpf(u, 1.0 - (1.0 - u) * (1.0 - u), .5)      # a jerk first
	var p := player
	p._vy = 0
	p._air = false
	var at := _from + dir * slid
	at.y = lerpf(p.position.y, _ground(slid), 1.0 - exp(-14.0 * dt))      # it may have run out of power in the air
	p.position = at
	p.prev_pos = at
	var back: Vector3 = p.rig.parts.Hopper.global_position      # what it slides on
	_sparks.global_position = back
	_dust.global_position = back - dir * .5
	_sparks.emitting = length > 0
	_dust.emitting = length > 0
	_scrape_t -= dt
	if _scrape_t <= 0 and length > 0:
		_scrape_t = .13
		Sfx.play_at("hit_metal", back, -11, randf_range(.6, .8))


## The cable is taut: straight from the foot to the drum, or over the top of the piles between them.
func _lay(foot: Node3D) -> void:
	_cable.visible = t >= HOOK
	_hook.visible = _cable.visible
	if not _cable.visible:
		return
	var from := foot.global_position
	var line := PackedVector3Array([from])
	var i := int(maxf(0, (from - _from).dot(dir)) / SPAN) + 1
	while i < _piles.size():
		var last := line[-1]
		var best := i
		var steep := -INF
		for j in range(i, _piles.size()):
			var q := _spot(j)
			var s := (q.y - last.y) / maxf(.01, Vector2(q.x - last.x, q.z - last.z).length())
			if s >= steep:
				steep = s
				best = j
		line.append(_spot(best))
		i = best + 1
	# Before the bite only the far part is there: its tip flies in.
	var gap := 1.0 - smoothstep(HOOK, BITE, t)
	var total := 0.0
	for k in line.size() - 1:
		total += line[k].distance_to(line[k + 1])
	var skip := total * gap
	var tip := line[0]
	var way := line[-1] - line[0]
	var mm := _cable.multimesh
	var n := 0
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var l := a.distance_to(b)
		if l <= skip or l < .01:
			skip -= l
			continue
		if skip > 0:
			a = a.lerp(b, skip / l)
			skip = 0
		if n == 0:
			tip = a
			way = b - a
		mm.set_instance_transform(n, Transform3D(_along(b - a).scaled_local(Vector3(1, a.distance_to(b), 1)), (a + b) * .5))
		n += 1
	mm.visible_instance_count = n
	_hook.global_transform = Transform3D(_along(way).scaled_local(Vector3.ONE * player.rig.size), tip)


func _spot(i: int) -> Vector3:
	return Vector3(_from.x, 0, _from.z) + dir * i * SPAN + Vector3.UP * _piles[i]


## Turns Y towards d.
static func _along(d: Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP, d.normalized())) if d.length() > .001 else Basis.IDENTITY
