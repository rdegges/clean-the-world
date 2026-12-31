class_name Hands
extends Node3D
## First-person arms. Copies of the robot's own arms, posed in camera space with two-bone IK, so both fists sit
## at the lower left and right of the frame at every arms tier and field of view.
## Screen positions: x and y from -1 to 1, then distance. The whole node is shrunk towards the lens, which looks the
## same but keeps the fists out of nearby walls.

const SHRINK := .42
const LAYER := 2                                   ## only our own lamp uses this render layer; the second player has another
const DIST := [1.02, 1.12, 1.28, 1.48, 1.66]       ## per arms tier
const REST := [Vector2(.56, -.76), Vector2(.56, -.76), Vector2(.57, -.75), Vector2(.58, -.74), Vector2(.60, -.73)]
const PUNCH := [1.62, 1.55, 1.46, 1.38, 1.32]      ## how far a punch goes, times the distance

var player: Player
var layer := LAYER
var _tier := 0
var _arms := {}            ## -1 / 1 -> {upper, fore, hand, out, a, b, h}
var _at := {-1: Vector3.ZERO, 1: Vector3.ZERO}
var _dir := {-1: Vector3.FORWARD, 1: Vector3.FORWARD}
var _punch := 1.0
var _punch_len := .5
var _haymaker := false
var _side := 1
var _slam := 1.0
var _t := 0.0
var _lag := Vector2.ZERO
var _look := Vector2.ZERO
var _drop := 0.0
var _light: OmniLight3D


func _ready() -> void:
	scale = Vector3.ONE * SHRINK
	layer = CamRig.hands_layer(player.seat.index)
	_light = OmniLight3D.new()
	_light.light_color = Color(.82, .92, 1.)
	_light.omni_range = 2.4
	_light.omni_attenuation = .6
	_light.light_cull_mask = layer
	_light.position = Vector3(.25, .9, .1)
	add_child(_light)
	player.rig.rebuilt.connect(_copy)
	_copy()


func punch(side: int, time: float, haymaker := false) -> void:
	_side = side
	_haymaker = haymaker
	_punch = 0
	_punch_len = time


func slam() -> void:
	_slam = 0


func _copy() -> void:
	for s in _arms:
		for k in ["upper", "fore", "hand"]:
			_arms[s][k].queue_free()
	var parts: Dictionary = player.rig.parts
	_tier = player.rig.tiers.arms
	for q in [[-1, "L"], [1, "R"]]:
		var u: Node3D = parts["UpperArm" + q[1]].duplicate()
		var f: Node3D = u.find_child("Forearm" + q[1], true, false)
		var h: Node3D = f.find_child("Hand" + q[1], true, false)
		var fist: Node3D = h.find_child("SockFist" + q[1], true, false)
		_arms[q[0]] = {"upper": u, "fore": f, "hand": h, "out": f.position.x, "a": -f.position.y, "b": -h.position.y, "h": -fist.position.y}
		_arms[q[0]].barrel = u.find_child("Barrel" + q[1], true, false)
		_arms[q[0]].rod = f.find_child("Rod" + q[1], true, false)
		var pad := u.find_child("Pad" + q[1], true, false)
		if pad:   # shoulder armour would swing through the corner of the frame
			pad.free()
		f.get_parent().remove_child(f)
		h.get_parent().remove_child(h)
		for n in [u, f, h]:
			n.scale = Vector3.ONE
			add_child(n)
			for m in [n] + n.find_children("*", "MeshInstance3D", true, false):
				if m is MeshInstance3D:
					m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					m.layers = layer


## A limb is modelled hanging along -Y with its front at -Z. Point it along d, front towards up.
static func _aim(d: Vector3, up: Vector3) -> Basis:
	var z := -(up - d * up.dot(d)).normalized()
	return Basis((-d).cross(z), -d, z)


func _process(dt: float) -> void:
	var p := player
	var rig := p.rig
	visible = rig.fp and not p.cam.override and p.truck == null
	_t += dt
	_punch = minf(1, _punch + dt / _punch_len)
	_slam = minf(1, _slam + dt / .55)
	var look := Vector2(p.cam.yaw, p.cam.pitch)
	var turn := Vector2(angle_difference(_look.x, look.x), look.y - _look.y) / maxf(p.impact.real, .001)      # the view turns at full speed in slow motion
	_look = look
	_lag = _lag.lerp(turn.limit_length(6.0), 1.0 - exp(-9.0 * dt))
	if not visible:
		return
	var th := tan(deg_to_rad(p.cam.cam.fov) * .5)
	var size := get_viewport().get_visible_rect().size
	var asp := minf(size.x / maxf(1, size.y), 1.9)
	var d0: float = DIST[_tier]
	var g := 0.0 if p._air else minf(rig.gait, 1.4)
	# Out of the way while the robot is down, and while the arms are being swapped.
	_drop = lerpf(_drop, 1.0 if p.dead else 0.0, 1.0 - exp(-5.0 * dt))
	var low := _drop * 1.2 + (1.0 - minf(1.0, rig.pop("arms"))) * 1.6
	for s in [-1, 1]:
		var home: Vector2 = REST[_tier]
		var step := rig.phase + (0.0 if s > 0 else PI)
		var q := Vector3(home.x, home.y, d0)
		var aim := Vector3(-.16, .16, -1)
		q.x += sin(_t * .9 + s) * .006 + sin(rig.phase) * .018 * g * s
		q.y += sin(_t * 1.7 + s * .5) * .012 - absf(cos(step)) * .035 * g + (.05 if p._air else 0.0)
		q.z += sin(step) * .10 * g * (1.6 if p.sprinting else 1.0)
		if p.sprinting:
			q.y -= .05
		if p.pulling and s > 0:
			q = Vector3(.36, -.46, d0 * 1.35)
			q.y += sin(_t * 47.0) * .004
			aim = Vector3(-.10, .12, -1)
		if s > 0:      # an open hand for an animal
			var out := p.greeting.hand()
			q = q.lerp(Vector3(.12, -.42, d0 * 1.45), out)
			aim = aim.lerp(Vector3(-.05, .05, -1), out)
		if p.slam_charge >= 0:
			var c := smoothstep(0, .5, p.slam_charge)
			q = q.lerp(Vector3(.50, .66, d0 * .95), c)
			q.x += sin(_t * 60.0 + s) * (.014 if p.charge_fx.full else .006) * p.slam_charge
			aim = aim.lerp(Vector3(-.25, .9, -.35), c)
		var fast := 14.0
		if _slam < 1:
			var h := smoothstep(0, .16, _slam) * (1.0 - smoothstep(.5, 1.0, _slam))
			q = q.lerp(Vector3(.27, -.52, d0 * 1.25), h)
			aim = aim.lerp(Vector3(-.1, -.55, -.8), h)
			fast = 34.0
		if p.carry.holding():
			var c := p.carry.lifted()
			q = q.lerp(Vector3(.40, lerpf(-.35, .52, c), d0 * 1.1), minf(1.0, c * 4.0))
			aim = aim.lerp(Vector3(-.1, .95, -.35), c)
			fast = 24.0
		var dv := p.dive.pose()
		if p.dive.state != Dive.NONE:
			if s == p.dive.side:
				q = q.lerp(Vector3(home.x + .14, home.y + .30, d0 * .74), dv.x).lerp(Vector3(.12, -.42, d0 * PUNCH[_tier]), dv.y)
				aim = aim.lerp(Vector3(-.1, -.45, -.9), dv.y)
			else:
				q.y -= .25 * dv.y
			fast = 40.0
		var un := p.unloader
		if un.busy():
			var ph := un.phase3()
			fast = 16.0 + 10.0 * Game.stat.unload
			if un.mode == Unloader.TIP:
				q = q.lerp(Vector3(.62, 1.05, d0 * .8), ph.y).lerp(Vector3(.60, .82, d0 * 1.1), ph.z)
				aim = aim.lerp(Vector3(0, .9, -.4), ph.y)
			elif s == un.side:
				q = q.lerp(Vector3(1.02, 1.25, d0 * .62), ph.x).lerp(Vector3(.40, -.02, d0 * .95), ph.y).lerp(Vector3(.34, -.26, d0 * 1.42), ph.z)
				aim = aim.lerp(Vector3(.1, .8, .5), ph.x).lerp(Vector3(-.25, .25, -1), maxf(ph.y, ph.z))
			else:
				q = q.lerp(Vector3(.40, -.10, d0 * .95), ph.y).lerp(Vector3(.34, -.30, d0 * 1.42), ph.z)
				aim = aim.lerp(Vector3(-.25, .25, -1), maxf(ph.y, ph.z))
		if _punch < 1 and s == _side:
			var w := smoothstep(0, .22, _punch) * (1.0 - smoothstep(.22, .38, _punch))
			var h := smoothstep(.20, .38, _punch) * (1.0 - smoothstep(.55, 1.0, _punch))
			if _haymaker:      # up past the top of the view, then down through the middle
				q = q.lerp(Vector3(home.x - .04, .80, d0 * .90), w).lerp(Vector3(.06, -.36, d0 * PUNCH[_tier] * 1.06), h)
				aim = aim.lerp(Vector3(-.2, .9, -.35), w).lerp(Vector3(-.10, -.50, -.9), h)
			else:
				q = q.lerp(Vector3(home.x + .10, home.y - .06, d0 * .78), w).lerp(Vector3(.15, -.33, d0 * PUNCH[_tier]), h)
			var recoil := smoothstep(.39, .49, _punch) * (1.0 - smoothstep(.49, .69, _punch))
			q.z -= d0 * .15 * recoil
			if not _haymaker:
				aim = aim.lerp(Vector3(-.10, .10 + .18 * recoil, -1), h)
			fast = 60.0
		elif _punch < 1:   # the other fist pulls back a little, like a boxer
			var far := 2.5 if _haymaker else 1.0
			q.z -= .10 * far * sin(_punch * PI)
			q.y -= .03 * far * sin(_punch * PI)
		q.x *= s
		aim.x *= s
		q.x += _lag.x * .012
		q.y -= _lag.y * .010 + low + p.cam._kick * .25
		var goal := Vector3(q.x * th * asp * q.z, q.y * th * q.z, -q.z)
		_at[s] = _at[s].lerp(goal, 1.0 - exp(-fast * dt))
		_dir[s] = _dir[s].lerp(aim.normalized(), 1.0 - exp(-fast * dt))
		_pose(s, _at[s], _dir[s].normalized())
	_light.light_energy = lerpf(1.5, 1.0, p.world.heal)


## Where an armful of scrap is, in this node's space.
func hold_point(side: int, ph: Vector3) -> Vector3:
	var mid: Vector3 = (_at[-1] + _at[1]) * .5 + Vector3(0, .13, -.10) * (1.0 + _tier * .2)
	return (_at[side] as Vector3).lerp(mid, smoothstep(0.0, .8, ph.y + ph.z))


## fist = centre of the fist, d = where the knuckles point.
func _pose(s: int, fist: Vector3, d: Vector3) -> void:
	var m: Dictionary = _arms[s]
	var a: float = m.a
	var b: float = m.b
	var len := a + b
	var wrist: Vector3 = fist - d * m.h * .55
	var shoulder := Vector3(s * .62 * len, -1.0 * len, .10 * len)
	var to := wrist - shoulder
	var far := len * .97
	if to.length() > far:   # the shoulder follows a long punch
		shoulder = wrist - to.normalized() * far
		to = wrist - shoulder
	var l := to.length()
	var n := to / l
	var x := (a * a - b * b + l * l) / (2 * l)
	var pole := Vector3(s * .75, -.8, .5)
	pole = (pole - n * pole.dot(n)).normalized()
	var elbow := shoulder + n * x + pole * sqrt(maxf(0, a * a - x * x))
	var up := Vector3(-s * .22, 1, .25)
	var bu := _aim((elbow - shoulder).normalized(), up)
	m.upper.transform = Transform3D(bu, shoulder - bu.x * m.out)
	m.fore.transform = Transform3D(_aim((wrist - elbow).normalized(), up), elbow)
	m.hand.transform = Transform3D(_aim(d, up), wrist)
	RobotParts.pose_ram(m.barrel, m.rod, b)
