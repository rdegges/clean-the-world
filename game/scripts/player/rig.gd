class_name Rig
extends Node3D
## Poses HOD-7's rigid parts in code: walk cycle, punches, slam, aim, shutdown slump.

var player: Player
var parts := {}
var rest := {}
var body_yaw := 0.0
var phase := 0.0
var _punch := 1.0
var _punch_len := .5
var _side := 1
var _slam := 1.0
var _lean := 0.0
var _load := 0.0
var _slump := 0.0
var _breath := 0.0
var _pose := {}
var _mat: ShaderMaterial
var _eye: OmniLight3D
var _lamp: SpotLight3D
var fp := false


func _ready() -> void:
	top_level = true
	_mat = Mats.surf("robot", {"grime": .25, "tex_scale": 1.6})
	var m := Mats.model("res://assets/models/robots/hod.glb", _mat)
	add_child(m)
	for n in m.find_children("*", "MeshInstance3D", true, false):
		parts[String(n.name)] = n
		rest[String(n.name)] = n.position
	_eye = OmniLight3D.new()
	_eye.light_color = Color(1, .6, .2)
	_eye.omni_range = 2.2
	_eye.light_energy = .35
	_eye.position = Vector3(0, .1, -.55)
	parts.Head.add_child(_eye)
	_lamp = SpotLight3D.new()
	_lamp.light_color = Color(1, .84, .62)
	_lamp.spot_range = 20
	_lamp.spot_angle = 34
	_lamp.light_energy = 3.2
	_lamp.shadow_enabled = false
	_lamp.position = Vector3(-.07, .15, -.45)
	_lamp.rotation_degrees.x = -8
	parts.Head.add_child(_lamp)


func hopper_pos() -> Vector3:
	return parts.Hopper.global_position + Vector3(0, .5, 0)


func punch(side: int, time: float) -> void:
	_side = side
	_punch = 0
	_punch_len = clampf(time * .95, .09, .55)


func slam() -> void:
	_slam = 0


## Hide what would block the lens in first person, but keep its shadow.
func set_first_person(on: bool) -> void:
	if on == fp:
		return
	fp = on
	for n in ["Head", "Eye", "Torso", "Hopper", "Load", "Hips", "ThighL", "ThighR", "ShinL", "ShinR", "FootL", "FootR"]:
		parts[n].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _rot(n: String, v: Vector3, k: float) -> void:
	var c: Vector3 = _pose.get(n, Vector3.ZERO)
	c = c.lerp(v, k)
	_pose[n] = c
	parts[n].rotation = c


func _process(dt: float) -> void:
	var p := player
	position = p.shown_pos()
	var hv := Vector2(p.velocity.x, p.velocity.z)
	var spd := hv.length()
	var busy: bool = _punch < 1 or _slam < 1 or p.slam_charge >= 0 or p.pulling or Input.is_action_pressed("punch") and not p.locked()
	var want := body_yaw
	if fp or busy:
		want = p.cam.yaw
	elif spd > .4:
		want = atan2(-hv.x, -hv.y)
	var turn := angle_difference(body_yaw, want)
	body_yaw += turn * (1.0 - exp(-(22.0 if fp else 9.0) * dt))
	if fp:
		body_yaw = p.cam.yaw
	p.facing = body_yaw
	rotation = Vector3(0, body_yaw, 0)

	var fwd := hv.dot(Vector2(-sin(body_yaw), -cos(body_yaw)))
	var side := hv.dot(Vector2(cos(body_yaw), -sin(body_yaw)))
	var gait := clampf(spd / 4.3, 0, 1.5)
	var old := phase
	phase += spd * dt * (1.75 - .28 * gait) * (signf(fwd) if absf(fwd) > .3 else 1.0)
	if spd > .5 and not p._air and floorf(phase / PI) != floorf(old / PI):
		_step(gait)
	_breath += dt
	var k := 1.0 - exp(-16.0 * dt)
	var ks := 1.0 - exp(-7.0 * dt)
	_slump = move_toward(_slump, 1.0 if p.dead else 0.0, dt * (1.2 if p.dead else 1.8))
	var s := sin(phase)
	var amp := .58 * minf(gait, 1.2)
	var air := 1.0 if p._air else 0.0
	# Legs
	for q in [["L", 1.0], ["R", -1.0]]:
		var ph: float = phase + (0.0 if q[1] > 0 else PI)
		var sw := sin(ph) * amp
		var lift := maxf(0, cos(ph)) * minf(gait, 1.2)
		_rot("Thigh" + q[0], Vector3(sw + lift * .35 + air * .5 + _slump * .55, 0, side * .03 * s), k)
		_rot("Shin" + q[0], Vector3(-lift * 1.0 - .10 - air * .8 - _slump * 1.05, 0, 0), k)
		_rot("Foot" + q[0], Vector3(-sw * .55 + lift * .35 + air * .25 + _slump * .5, 0, 0), k)
	parts.Hips.position = rest.Hips + Vector3(sin(phase) * .035 * gait, -absf(sin(phase)) * .06 * gait - .02 - _slump * .26 - maxf(0, p.slam_charge) * .1, 0)
	# Torso: leans into motion, sways with weight, twists into punches
	_lean = lerpf(_lean, fwd * .022 * (1.5 if p.sprinting else 1.0), ks)
	var twist := 0.0
	var pu := {"L": Vector3.ZERO, "R": Vector3.ZERO}
	var fo := {"L": Vector3.ZERO, "R": Vector3.ZERO}
	var guard := 1.0 if fp or busy else 0.0
	for q in [["L", 1.0], ["R", -1.0]]:
		var sw := sin(phase + (PI if q[1] > 0 else 0.0)) * .42 * minf(gait, 1.2)
		pu[q[0]] = Vector3(lerpf(sw + .08, .55 + sw * .12, guard), 0, q[1] * lerpf(-.10, .06, guard))
		fo[q[0]] = Vector3(lerpf(.28 + maxf(0, sw) * .7, 1.25, guard), 0, 0)
	if _punch < 1:
		_punch = minf(1, _punch + dt / _punch_len)
		var S := "R" if _side > 0 else "L"
		var w := smoothstep(0, .22, _punch) * (1.0 - smoothstep(.22, .38, _punch))
		var hit := smoothstep(.22, .40, _punch) * (1.0 - smoothstep(.55, 1.0, _punch))
		pu[S] = pu[S].lerp(Vector3(-.75, 0, 0), w).lerp(Vector3(1.62, 0, -_side * .20), hit)
		fo[S] = fo[S].lerp(Vector3(1.9, 0, 0), w).lerp(Vector3(.06, 0, 0), hit)
		twist = _side * (hit * .55 - w * .38)
		k = 1.0 - exp(-38.0 * dt)
	if p.slam_charge >= 0:
		var c := p.slam_charge
		var sh := sin(_breath * 60) * .02 * c
		for q in [["L", 1.0], ["R", -1.0]]:
			pu[q[0]] = Vector3(2.7 * smoothstep(0, .5, c) + sh, 0, q[1] * .12)
			fo[q[0]] = Vector3(.75, 0, 0)
	if _slam < 1:
		_slam = minf(1, _slam + dt / .55)
		var d := smoothstep(0, .2, _slam) * (1.0 - smoothstep(.6, 1.0, _slam))
		for q in [["L", 1.0], ["R", -1.0]]:
			pu[q[0]] = pu[q[0]].lerp(Vector3(.75, 0, q[1] * .05), d)
			fo[q[0]] = fo[q[0]].lerp(Vector3(.1, 0, 0), d)
		_lean += d * .055
		k = 1.0 - exp(-32.0 * dt)
	if p.pulling:
		pu.R = Vector3(1.45, 0, 0)
		fo.R = Vector3(.12, 0, 0)
	for S in ["L", "R"]:
		_rot("UpperArm" + S, pu[S].lerp(Vector3(.12, 0, -.05 if S == "L" else .05), _slump), k)
		_rot("Forearm" + S, fo[S].lerp(Vector3(.15, 0, 0), _slump), k)
	var pitch := p.cam.pitch
	_rot("Torso", Vector3((pitch * .85 if fp else -_lean + pitch * .18 * guard) - _slump * .42 + sin(_breath * 1.6) * .006,
		twist + s * .07 * gait, -sin(phase) * .035 * gait - side * .010), k)
	_rot("Head", Vector3(0.0 if fp else clampf(pitch * .7, -.5, .5) - _slump * .55, 0.0 if fp else clampf(angle_difference(body_yaw, p.cam.yaw), -1.0, 1.0) * .75 * (1.0 - _slump), 0), ks)
	# Hopper load, eye and lamp
	_load = lerpf(_load, clampf(p.carried / maxf(1, p.capacity()), 0, 1), dt * 6)
	parts.Load.visible = _load > .02 and not fp
	parts.Load.scale = Vector3(1, maxf(.05, _load), 1)
	var blink := 0.0 if fmod(_breath, 4.7) < .09 else 1.0
	parts.Eye.scale = Vector3(1, maxf(.08, blink * (1.0 - _slump)), 1)
	parts.Eye.visible = _slump < .9
	var lit := (1.0 - _slump) * (.5 + .5 * clampf(p.battery / 25.0, 0, 1))
	_eye.light_energy = .35 * lit
	_lamp.light_energy = (3.2 - 2.4 * p.world.heal) * lit


func _step(gait: float) -> void:
	var h := player.world.heal_at(player.position.x, player.position.z)
	Sfx.play("step_grass" if h > .6 and player.world.natural_at(player.position.x, player.position.z) > .5 else "step_robot", -13 + gait * 3, randf_range(.92, 1.06))
	player.cam.kick(.006 + .006 * gait)
	if h < .6:
		player.world.fx._fire("dust", player.position, .28 + gait * .1)
