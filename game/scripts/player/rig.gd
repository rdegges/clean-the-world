class_name Rig
extends Node3D
## Builds HOD-7 from the modules the player has earned and poses its rigid parts in code:
## walk cycle, punches, slam, aim, shutdown slump, and the moment when a module is rebuilt.

signal rebuilt

const POP_TIME := .8
const LAMP := 10.5        ## headlamp energy in full ruin
const KNEEL := [Vector3(1.5, -1.5, 0), Vector3(-.12, -1.42, -.5)]      ## the leg in front and the one on its knee: thigh, shin, foot
const TO_WHITE := Color(1, 1.35, 2.6)      ## turns the amber of _slam_rim() white
const HEAD_SIZE := [1.0, 1.05, 1.12, 1.20, 1.30]

var player: Player
var parts := {}
var rest := {}
var tiers := {}           ## arms, body, hopper: 0..4
var size := 1.0           ## height relative to the first body; everything physical follows it
var body_yaw := 0.0
var phase := 0.0
var fp := false
var gait := 0.0
var _extras := []
var _ranks := {}          ## upgrades the current model shows
var _dirty := false
var _wait := 0.0
var _pops := {}           ## module -> 0..1 progress of its rebuild moment
var _scales := {}
var _punch := 1.0
var _punch_len := .5
var _haymaker := false
var _side := 1
var _slam := 1.0
var _footprint := Decal.new()
static var _rim: ImageTexture
var _lean := 0.0
var _compression := 0.0
var _bank := 0.0
var _surge := 0.0
var _load := 0.0
var _pile: LoadPile
var _was := Vector3.ZERO     ## velocity last frame, for the jostling load
var _slump := 0.0
var asleep := false         ## powered down, before the opening wakes it
var _breath := 0.0
var _knee := 0.0             ## both follow Greeting, also when it ends early
var _hand := 0.0
var _high := 0.0
var _pose := {}
var _mat: ShaderMaterial
var _model: Node3D
var _eye: OmniLight3D
var _core: OmniLight3D
var _lamp: SpotLight3D
var _dark := 1.0            ## 1 in ruin, 0 where the ground is alive again: how much HOD-7 needs its own light
var _fill: OmniLight3D   ## keeps the robot readable in the dark, third person only


func _ready() -> void:
	top_level = true
	_footprint.visible = false
	_footprint.layers = CamRig.hands_layer(player.seat.index)
	_footprint.texture_emission = _slam_rim()
	_footprint.normal_fade = .7
	add_child(_footprint)
	var look := {"grime": .20, "tex_scale": 1.6, "edge_light": .24}
	if _second():
		look.repaint = true
	_mat = Mats.surf("robot_2" if _second() else "robot", look)
	_eye = _omni(2.2)
	_core = _omni(3.0)
	_fill = _omni(6.5)
	_fill.light_color = Color(.62, .82, 1.)
	add_child(_fill)
	_lamp = SpotLight3D.new()
	_lamp.light_color = Color(1, .87, .68)
	_lamp.spot_angle = 39
	_lamp.spot_angle_attenuation = .7      # a bright middle with a soft rim
	_lamp.spot_attenuation = .35           # carries to the next pile without burning out the arms
	_lamp.light_volumetric_fog_energy = 2.0
	_lamp.shadow_enabled = false
	_dark = _darkness()
	tiers = _wanted()
	_extras = Evolution.extras()
	_build()
	size = _goal_size()
	Game.stats_changed.connect(func(): _dirty = true)


func _second() -> bool:
	return player.seat.index == 1


## Follows the ground under the robot, not the city: a healed park needs no lamp, the next street still does.
## It fades out where the street lamps come on.
func _darkness() -> float:
	return 1.0 - smoothstep(.4, .8, player.world.heal_at(player.position.x, player.position.z))


func _omni(r: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = Color(.2, .6, 1) if _second() else Color(1, .6, .2)
	l.omni_range = r
	l.light_energy = .35
	return l


func _wanted() -> Dictionary:
	return Evolution.tiers()


func _gain() -> float:
	return Evolution.gain(tiers)


func _goal_size() -> float:
	return Data.BODY_SIZE[tiers.body] * _gain()


func _build() -> void:
	for l in [_eye, _core, _lamp]:
		if l.get_parent():
			l.get_parent().remove_child(l)
	if _model:
		_model.queue_free()
	_model = Node3D.new()
	add_child(_model)
	_ranks = Evolution.bought(true)
	parts = RobotParts.build(_model, _mat, tiers.body, tiers.arms, tiers.hopper, _extras, _ranks)
	rest = {}
	_scales = {}
	for n in parts:
		rest[n] = parts[n].position
		_scales[n] = parts[n].scale
	var h: float = HEAD_SIZE[tiers.body]
	parts.Head.add_child(_eye)
	_eye.position = Vector3(0, .1, -.55) * h
	parts.Head.add_child(_lamp)
	_lamp.position = Vector3(-.07, .15, -.45) * h
	_lamp.spot_range = 20.0 + tiers.body * 2.0
	parts.Torso.add_child(_core)
	_core.position = Vector3(0, .5, -.62) * h
	for n in _pose:
		if parts.has(n):
			parts[n].rotation = _pose[n]
	_pile = LoadPile.new()
	parts.Hopper.add_child(_pile)
	_pile.setup(parts.Load)
	player.hopper_full.mount(parts.Hopper, tiers.hopper)
	_shadows()
	rebuilt.emit()


## Swaps in what the upgrades have earned, one module at a time, so each gets its own moment.
func _evolve(dt: float) -> void:
	for k in _pops.keys():
		_pops[k] += dt / POP_TIME
		if _pops[k] >= 1:
			_pops.erase(k)
	_wait -= dt
	if not _dirty or _wait > 0:
		return
	var want := _wanted()
	for k in ["arms", "body", "hopper"]:
		if want[k] == tiers[k]:
			continue
		var better: bool = want[k] > tiers[k]
		tiers[k] = want[k]
		_build()
		if better:
			_wait = .55
			_celebrate(k)
			return
	_dirty = false
	var x := Evolution.extras()
	if x != _extras or Evolution.bought(true) != _ranks:
		_extras = x
		_build()
		player.world.fx._fire("spark", hopper_pos(), 1.0)


func _celebrate(k: String) -> void:
	_pops[k] = 0.0
	var fx := player.world.fx
	for n in {"arms": ["ForearmL", "ForearmR", "UpperArmL", "UpperArmR"], "body": ["Torso", "ThighL", "ThighR", "Head"], "hopper": ["Hopper"]}[k]:
		fx._fire("spark", parts[n].global_position, 1.0 + size * .4)
	fx._fire("dust", parts["Hopper" if k == "hopper" else "Torso"].global_position, .7 * size)
	fx._fire("dust", player.position, size)
	if not _second():      # both robots are rebuilt at once
		Sfx.play("upgrade_major", -11)
		Sfx.play("bot_build", -10, .8)
	player.cam.kick(.10)
	player.seat.rumble(.4, .7, .25)
	Game.toast.emit("%s rebuilt: %s" % [Data.EVOLVE[k].title, Evolution.mark(tiers[k])], "watts")


## 1 when at rest. A rebuilt module starts small, springs past its size and settles.
func pop(k: String) -> float:
	var x: float = _pops.get(k, 1.0)
	return 1.0 - exp(-5.0 * x) * cos(x * 13.0) * .45 if x < 1 else 1.0


## Powered down at once. Clear `asleep` and it gets up.
func sleep() -> void:
	asleep = true
	_slump = 1.0


## Height of the eye above the feet, for the first-person camera.
func eye_height() -> float:
	var h: float = rest.Hips.y + rest.Torso.y + rest.Head.y + .145 * HEAD_SIZE[tiers.body]
	return h * size / Data.BODY_SIZE[tiers.body] + (parts.Hips.position.y - rest.Hips.y) * .7 * size - _slump * .45 * size


## A piece of scrap landed in the hopper.
func gulp() -> void:
	_pile.gulp()


## The whole load hops once, as if it dropped into place.
func bounce_load() -> void:
	_pile.hop()


func hopper_pos() -> Vector3:
	return parts.Hopper.global_position + Vector3(0, .5 * size, 0)


## The open end of the hopper, wherever it is held.
func hopper_mouth() -> Vector3:
	return _pile.to_global(_pile.top)


## A haymaker is an overhand: the fist goes up behind the head, then comes down over the front. It strikes when any punch does.
func punch(side: int, time: float, haymaker := false) -> void:
	_side = side
	_haymaker = haymaker
	_punch = 0
	_punch_len = clampf(time * .95, .09, .55)
	player.cam.hands.punch(side, _punch_len, haymaker)


## A steady amber rim with a soft wash inside. The decal projects it onto slopes and piles.
static func _slam_rim() -> ImageTexture:
	if _rim:
		return _rim
	const N := 192
	var image := Image.create(N, N, true, Image.FORMAT_RGB8)
	for y in N:
		for x in N:
			var r := (Vector2(x + .5, y + .5) / N - Vector2(.5, .5)).length() * 2
			var light := (.15 + .85 * smoothstep(.93, .98, r)) * smoothstep(1, .985, r)
			image.set_pixel(x, y, Color(light, light * .68, light * .25))
	image.generate_mipmaps()
	_rim = ImageTexture.create_from_image(image)
	return _rim


func slam() -> void:
	_slam = 0
	player.cam.hands.slam()


## In first person the body is only a shadow. Hands draws the arms in front of the lens.
func set_first_person(on: bool) -> void:
	if on == fp:
		return
	fp = on
	_shadows()


## Photo mode, from first person: the body as others see it. The game is paused, so _process() cannot do this.
func show_body(on: bool) -> void:
	set_first_person(not on)
	parts.Load.visible = on and _load > .02
	_pile.visible = on
	if on:
		_pile.update(1.0, _load, player.hopper, Vector2.ZERO, 0.0)
	_fill.light_energy = 1.3 * _dark if on else 0.0


func _shadows() -> void:
	var coop := player.seat.index >= 0      # then the other player still sees the body: only our own camera leaves it out
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if fp and not coop else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		n.layers = CamRig.body_layer(player.seat.index) if fp and coop else 1
	for n in _pile.get_children():
		if n is GeometryInstance3D:
			n.layers = CamRig.body_layer(player.seat.index) if fp and coop else 1


func _rot(n: String, v: Vector3, k: float) -> void:
	var c: Vector3 = _pose.get(n, Vector3.ZERO)
	c = c.lerp(v, k)
	_pose[n] = c
	parts[n].rotation = player.idle.over(n, c)


func land(speed: float) -> void:
	_compression = maxf(_compression, clampf(speed * .016, .04, .16))


var _plants := {}


## Keep a planted foot near the same contact until the next swing. Limit the
## correction so a changing support cannot stretch a leg across a gap.
func _plant(side: String, stance: bool) -> void:
	var foot: Node3D = parts["Foot" + side]
	foot.position = rest["Foot" + side]
	if not stance:
		_plants.erase(side)
		return
	var at := foot.global_position
	var ground := player.world.trash.support(Vector3(at.x, player.ground_y, at.z), .35)
	var anchor: Vector3 = _plants.get(side, at)
	anchor.y = at.y + clampf(ground - position.y, -.14, .18) * size
	_plants[side] = anchor
	foot.global_position = at + (anchor - at).limit_length(.17 * size)


func _process(dt: float) -> void:
	var p := player
	_evolve(dt)
	size = move_toward(size, _goal_size(), dt * .8)
	_model.scale = Vector3.ONE * (size / Data.BODY_SIZE[tiers.body]) * lerpf(1.0, pop("body"), .5)
	for q in [["UpperArmL", "arms"], ["UpperArmR", "arms"], ["Hopper", "hopper"]]:
		parts[q[0]].scale = _scales[q[0]] * pop(q[1])
	var shown := p.shown_pos()
	if not p._air and not p.locked() and absf(position.y - shown.y) < .8:
		shown.y = lerpf(position.y, shown.y, 1.0 - exp(-24 * dt))
	position = shown
	var hv := Vector2(p.velocity.x, p.velocity.z)
	var spd := p.speed_now
	var busy: bool = _punch < 1 or _slam < 1 or p.slam_charge >= 0 or p.dive.state != Dive.NONE or p.pulling or p.carry.facing() or player.seat.pressed("punch") and not p.locked()
	var un := p.unloader
	var greet := p.greeting
	var want := body_yaw
	if un.busy() and not fp:      # face the press
		var at := un.spot()
		if at != Vector3.INF:
			want = atan2(position.x - at.x, position.z - at.z)
	elif greet.at >= 0 and not fp:
		want = atan2(position.x - greet.guest.pos.x, position.z - greet.guest.pos.z)
	elif fp or busy:
		want = p.cam.yaw
	elif spd > .4:
		want = atan2(-hv.x, -hv.y)
	var turn := angle_difference(body_yaw, want)
	body_yaw += turn * (1.0 - exp(-(22.0 if fp or p._dash_t > 0 else 9.0) * dt))
	if fp:
		body_yaw = p.cam.yaw
	p.facing = body_yaw
	rotation = Vector3(0, body_yaw, 0)
	transform = p.winch.pose(transform)
	_footprint.visible = p.slam_charge >= 0
	if _footprint.visible:
		var diameter := 2.0 * p.slam_radius(p.slam_charge)
		_footprint.global_position = p.slam_center()
		_footprint.size = Vector3.ONE * diameter
		_footprint.emission_energy = 1.4 + p.slam_charge + 2.5 * p.charge_fx.flash
		_footprint.modulate = Color.WHITE.lerp(TO_WHITE, p.charge_fx.flash)

	var fwd := hv.dot(Vector2(-sin(body_yaw), -cos(body_yaw)))
	var side := hv.dot(Vector2(cos(body_yaw), -sin(body_yaw)))
	var leg: float = rest.Hips.y / .86      # longer legs take longer, slower steps
	gait = clampf(spd / 4.3, 0, 1.5)
	var old := phase
	phase += spd * dt * (1.75 - .28 * gait) / (leg * _gain()) * (signf(fwd) if absf(fwd) > .3 else 1.0)
	if spd > .5 and not p._air and floorf(phase / PI) != floorf(old / PI):
		_step(gait)
	_breath += dt
	var k := 1.0 - exp(-16.0 * dt)
	var ks := 1.0 - exp(-7.0 * dt)
	_slump = move_toward(_slump, 1.0 if p.dead or asleep else 0.0, dt * (1.7 if p.dead else 1.0 if p.flight else 1.8))
	var s := sin(phase)
	var amp := .58 * minf(gait, 1.2)
	var air := 1.0 if p._air else 0.0
	# Suspension catches a landing, then unloads under the weight of the hopper.
	var accel := ((p.velocity - _was) / maxf(dt, .004)).rotated(Vector3.UP, -body_yaw)
	_compression *= exp(-11.0 * dt)
	_bank = lerpf(_bank, clampf(accel.x * .005, -.12, .12), ks)
	_surge = lerpf(_surge, clampf(-accel.z * .006, -.14, .14), ks)
	var weight := (1.0 - air) * (1.0 - _slump)
	var sink := (_compression + _load * .026) * weight
	var dv := p.dive.pose()
	var bend := sqrt(sink) * .92 + dv.z * .75
	_knee = move_toward(_knee, greet.kneel(), dt * 3.0)
	# Legs
	for q in [["L", 1.0], ["R", -1.0]]:
		var ph: float = phase + (0.0 if q[1] > 0 else PI)
		var sw := sin(ph) * amp
		var lift := maxf(0, cos(ph)) * minf(gait, 1.2)
		var down: Vector3 = KNEEL[int(q[0] == greet.side)]
		_rot("Thigh" + q[0], Vector3(lerpf(sw + bend + lift * .35 + air * .5 + _slump * .55, down.x, _knee), 0, side * .03 * s), k)
		_rot("Shin" + q[0], Vector3(lerpf(-lift - 2.0 * bend - .10 - air * .8 - _slump * 1.05, down.y, _knee), 0, 0), k)
		_rot("Foot" + q[0], Vector3(lerpf(-sw * .82 + bend + lift * .35 + .13 * sin(ph * 2.) * gait * weight + air * .25 + _slump * .5, down.z, _knee), 0, 0), k)
	var lie := p.winch.lying()
	if lie > 0:      # one leg on the cable, the other wherever it falls
		var free := "L" if Winch.FOOT == "R" else "R"
		_rot("Thigh" + Winch.FOOT, Vector3(.22 + p.winch.rattle(2.0) * .05, 0, 0), lie)
		_rot("Shin" + Winch.FOOT, Vector3(-.10, 0, 0), lie)
		_rot("Thigh" + free, Vector3(.75 + p.winch.rattle(3.0) * .22, 0, .25 if free == "R" else -.25), lie)
		_rot("Shin" + free, Vector3(-1.05 + p.winch.rattle(4.0) * .25, 0, 0), lie)
	parts.Hips.position = rest.Hips + Vector3(sin(phase) * .035 * gait, -s * s * .065 * gait * weight - sink - .02 - _slump * .26 - maxf(0, p.slam_charge) * .1, 0) * leg
	for side_name in ["L", "R"]:
		var planted := cos(phase) * (1 if side_name == "L" else -1) < 0
		_plant(side_name, planted and gait > .05 and not p._air and not p.locked() and _knee < .01 and lie == 0)
	# Torso: leans into motion, sways with weight, twists into punches
	_lean = lerpf(_lean, fwd * .022 * (1.5 if p.sprinting else 1.0), ks)
	# Action offsets are poses, not increments per rendered frame.
	var action_lean := 0.0
	var twist := 0.0
	var pu := {"L": Vector3.ZERO, "R": Vector3.ZERO}
	var fo := {"L": Vector3.ZERO, "R": Vector3.ZERO}
	var guard := 1.0 if fp or busy else 0.0
	var wide: float = .10 + .02 * tiers.arms
	for q in [["L", 1.0], ["R", -1.0]]:
		var sw := sin(phase + (PI if q[1] > 0 else 0.0)) * .42 * minf(gait, 1.2)
		pu[q[0]] = Vector3(lerpf(sw + .08, .55 + sw * .12, guard), 0, q[1] * lerpf(-wide, .06 - .03 * tiers.arms, guard))
		fo[q[0]] = Vector3(lerpf(.28 + maxf(0, sw) * .7, 1.25, guard), 0, 0)
	if _punch < 1:
		_punch = minf(1, _punch + dt / _punch_len)
		var S := "R" if _side > 0 else "L"
		var w := smoothstep(0, .22, _punch) * (1.0 - smoothstep(.22, .38, _punch))
		var hit := smoothstep(.22, .40, _punch) * (1.0 - smoothstep(.55, 1.0, _punch))
		if _haymaker:
			var O := "L" if _side > 0 else "R"
			pu[S] = pu[S].lerp(Vector3(3.0, 0, _side * .22), w).lerp(Vector3(1.30, 0, -_side * .24), hit)
			fo[S] = fo[S].lerp(Vector3(1.1, 0, 0), w).lerp(Vector3(.05, 0, 0), hit)
			pu[O] = pu[O].lerp(Vector3(1.35, 0, 0), w).lerp(Vector3(-.65, 0, _side * .35), hit)
			action_lean = hit * .40 - w * .20
		else:
			pu[S] = pu[S].lerp(Vector3(-.75, 0, 0), w).lerp(Vector3(1.62, 0, -_side * .20), hit)
			fo[S] = fo[S].lerp(Vector3(1.9, 0, 0), w).lerp(Vector3(.06, 0, 0), hit)
		var recoil := smoothstep(.40, .5, _punch) * (1.0 - smoothstep(.5, .72, _punch))
		fo[S].x += recoil * .28
		twist = _side * (hit * .55 - w * .38 - recoil * .11) * (1.6 if _haymaker else 1.0)
		k = 1.0 - exp(-38.0 * dt)
	if p.slam_charge >= 0:
		var c := p.slam_charge
		var sh := sin(_breath * 60) * (.05 if p.charge_fx.full else .02) * c
		for q in [["L", 1.0], ["R", -1.0]]:
			pu[q[0]] = Vector3(2.7 * smoothstep(0, .5, c) + sh, 0, q[1] * .12)
			fo[q[0]] = Vector3(.75, 0, 0)
	if _slam < 1:
		_slam = minf(1, _slam + dt / .55)
		var d := smoothstep(0, .2, _slam) * (1.0 - smoothstep(.6, 1.0, _slam))
		for q in [["L", 1.0], ["R", -1.0]]:
			pu[q[0]] = pu[q[0]].lerp(Vector3(.75, 0, q[1] * .05), d)
			fo[q[0]] = fo[q[0]].lerp(Vector3(.1, 0, 0), d)
		action_lean = d * .34
		k = 1.0 - exp(-32.0 * dt)
	var hip := dv.z * .22
	if p.carry.holding():
		var c := p.carry.lifted()
		for q in [["L", 1.0], ["R", -1.0]]:
			pu[q[0]] = Vector3(lerpf(.75, 2.72, c), 0, q[1] * lerpf(.02, .30, p.carry.grip) * c)
			fo[q[0]] = Vector3(lerpf(.35, .42, c), 0, 0)
		action_lean = .42 * (1.0 - c) - .05
		hip += .16 * (1.0 - c)
		k = 1.0 - exp(-26.0 * dt)
	if p.dive.state != Dive.NONE:
		var S := "R" if p.dive.side > 0 else "L"
		var O := "L" if p.dive.side > 0 else "R"
		pu[S] = pu[S].lerp(Vector3(-1.05, 0, p.dive.side * .25), dv.x).lerp(Vector3(1.5 - dv.z * .4, 0, -p.dive.side * .16), dv.y)
		fo[S] = fo[S].lerp(Vector3(2.1, 0, 0), dv.x).lerp(Vector3(.05, 0, 0), dv.y)
		pu[O] = pu[O].lerp(Vector3(1.2, 0, 0), dv.x).lerp(Vector3(-.9, 0, p.dive.side * .5), dv.y)
		fo[O] = fo[O].lerp(Vector3(.5, 0, 0), dv.y)
		twist = p.dive.side * (dv.y * .45 - dv.x * .55)
		action_lean = dv.y * .62 - dv.x * .16
		k = 1.0 - exp(-34.0 * dt)
	var dash := p.thrusters.lean()
	if dash:
		action_lean += dash.x
		k = maxf(k, 1.0 - exp(-24.0 * dt))
	var ph := Vector3.ZERO
	if un.busy():
		ph = un.phase3()
		k = 1.0 - exp(-(20.0 + 12.0 * Game.stat.unload) * dt)
		if un.mode == Unloader.TIP:
			for q in [["L", 1.0], ["R", -1.0]]:
				pu[q[0]] = pu[q[0]].lerp(Vector3(2.75, 0, q[1] * -.22), ph.y).lerp(Vector3(2.15, 0, q[1] * -.20), ph.z)
				fo[q[0]] = fo[q[0]].lerp(Vector3(.35, 0, 0), ph.y)
			action_lean = ph.y * -.14 + ph.z * .32
			hip = .10 * sin(clampf(un.u / .3, 0, 1) * PI) + .05 * ph.z
		else:
			var a := "R" if un.side > 0 else "L"
			var b := "L" if un.side > 0 else "R"
			var ia := -1.0 if un.side > 0 else 1.0
			var dig := sin(_breath * 34.0) * .10 * ph.x * smoothstep(.16, .26, un.u)      # rummaging for a grip
			pu[a] = pu[a].lerp(Vector3(2.95 + dig, 0, ia * .20), ph.x).lerp(Vector3(2.25, 0, ia * .20), ph.y).lerp(Vector3(1.22, 0, ia * .16), ph.z)
			fo[a] = fo[a].lerp(Vector3(1.75, 0, 0), ph.x).lerp(Vector3(.95, 0, 0), ph.y).lerp(Vector3(.22, 0, 0), ph.z)
			pu[b] = pu[b].lerp(Vector3(.75, 0, -ia * .02), ph.x).lerp(Vector3(2.05, 0, -ia * .20), ph.y).lerp(Vector3(1.22, 0, -ia * .16), ph.z)
			fo[b] = fo[b].lerp(Vector3(1.2, 0, 0), ph.x).lerp(Vector3(1.0, 0, 0), ph.y).lerp(Vector3(.22, 0, 0), ph.z)
			twist = -.42 * un.side * ph.x
			action_lean = ph.x * -.15 + ph.z * .38
			hip = .05 * ph.x + .11 * ph.z
	if _knee > 0:      # one hand rests on the knee, the other reaches out
		_hand = move_toward(_hand, greet.hand(), dt * 3.0)
		_high = move_toward(_high, greet.high(), dt * 3.0)
		var a := greet.side
		var b := "R" if a == "L" else "L"
		pu[b] = pu[b].lerp(Vector3(.15, 0, 0), _knee)
		fo[b] = fo[b].lerp(Vector3(.75, 0, 0), _knee)
		pu[a] = pu[a].lerp(Vector3(lerpf(1.0, 1.3, _high) + sin(_breath * 3.0) * .04, 0, .1 if a == "L" else -.1), _hand)
		fo[a] = fo[a].lerp(Vector3(.30, 0, 0), _hand)
		action_lean += .16 * _knee
		hip += .36 * _knee
	parts.Hips.position.y -= hip * leg
	if p.pulling:
		pu.R = Vector3(1.45, 0, 0)
		fo.R = Vector3(.12, 0, 0)
	for S in ["L", "R"]:
		var out := -1.0 if S == "L" else 1.0
		var loose := p.winch.rattle(5.0 + out)      # on its back the arms trail behind its head
		_rot("UpperArm" + S, pu[S].lerp(Vector3(.12, 0, .05 * out), _slump).lerp(Vector3(2.75 + loose * .20, 0, .35 * out), lie), k)
		_rot("Forearm" + S, fo[S].lerp(Vector3(.15, 0, 0), _slump).lerp(Vector3(.35 + loose * .30, 0, 0), lie), k)
		_rot("Hand" + S, Vector3.ZERO, k)
		RobotParts.pose_ram(parts["Barrel" + S], parts["Rod" + S], -rest["Hand" + S].y)
	var pitch := p.cam.pitch
	_rot("Torso", Vector3((pitch * .5 if fp else -_lean - action_lean - (_surge + _load * .055) * weight + pitch * .18 * guard) - _slump * .42 + sin(_breath * 1.6) * .006,
		twist + s * .07 * gait, -sin(phase) * .035 * gait - side * .010 - _bank * weight - dash.y), k)
	_rot("Head", Vector3(0.0 if fp else clampf(pitch * .7, -.5, .5) - _slump * .55, 0.0 if fp else clampf(angle_difference(body_yaw, p.cam.yaw), -1.0, 1.0) * .75 * (1.0 - _slump) + p.winch.rattle(7.0) * .35, 0), ks)
	if parts.has("Crane"):
		parts.Crane.rotation = Vector3(sin(_breath * 1.1) * .02 + gait * sin(phase * 2.0) * .02, sin(_breath * .55) * .10 - clampf(turn, -.5, .5) * .5, 0)
	# In the TIP movement the arms lift the whole hopper overhead and turn it over the front.
	var lift := ph.y if un.mode == Unloader.TIP else 0.0
	var pour := ph.z if un.mode == Unloader.TIP else 0.0
	var up_h: float = rest.Head.y
	parts.Hopper.position = rest.Hopper.lerp(Vector3(0, up_h + .55, .10), lift) + Vector3(0, sin(lift * PI) * .12, sin(lift * PI) * .25 + pour * -.30)
	parts.Hopper.rotation = p.idle.over("Hopper", Vector3((_surge * .46 + _compression * .36) * (1.0 - lift) - .35 * lift - 1.75 * pour + sin(_breath * 45.0) * .03 * pour, 0, 0))
	# Hopper load, eye and lamp
	_load = lerpf(_load, clampf(p.carried / maxf(1, p.capacity()), 0, 1), dt * 6)
	parts.Load.visible = _load > .02 and (not fp or p.seat.index >= 0)
	parts.Load.scale = Vector3(1, maxf(.05, minf(.92, _load * 1.3)), 1)
	_pile.visible = not fp or p.seat.index >= 0
	if _pile.visible:
		var acc := (p.velocity - _was) / maxf(dt, .004)
		var side_g := acc.rotated(Vector3.UP, -body_yaw)
		_pile.teeter = minf(gait, 1.0) if p.hopper_full.on else 0.0
		_pile.update(dt, _load, p.hopper, Vector2(-side_g.x, -side_g.z).limit_length(14.0) * .10 + Vector2(sin(phase) * gait, 0), phase * 2.0)
	_was = p.velocity
	if un.armful:
		_carry(un)
	var blink := 0.0 if fmod(_breath, 4.7) < .09 else 1.0
	parts.Eye.scale = Vector3(1, maxf(.08, blink * (1.0 - _slump)), 1)
	parts.Eye.visible = _slump < .9
	var lit := (1.0 - _slump) * (.5 + .5 * clampf(p.battery / 25.0, 0, 1))
	_eye.light_energy = .35 * lit
	_core.light_energy = .22 * tiers.body * lit
	_dark = move_toward(_dark, _darkness(), dt * 1.2)
	_lamp.light_energy = LAMP * _dark * lit * p.low_power.lamp()
	_lamp.visible = _lamp.light_energy > .01
	_aim_lamp(1.0 - exp(-12.0 * dt))
	_fill.position = Vector3(0, size * 1.5, 0) + Basis(Vector3.UP, body_yaw) * Vector3(0, 0, size * .9)
	_fill.light_energy = (.0 if fp else 1.3) * _dark * (1.0 - _slump)
	if p.winch.on and not fp:      # the rescue is there to be seen
		_fill.position = global_transform.affine_inverse() * (p.shown_pos() + p.winch.light())
		_fill.light_energy = lerpf(1.3, 3.0, _slump) * _dark


## The lamp swivels on the head towards the reticle, so what the player looks at is what is lit.
## When HOD-7 faces the camera the reticle is behind its hopper, so the lamp swings back to light the way ahead.
func _aim_lamp(k: float) -> void:
	var to := Vector3(0, -.09, -1)
	if not player.cam.override and player.flight == null and _slump <= 0:
		to = (_lamp.get_parent() as Node3D).global_basis.orthonormalized().inverse() * (player.cam.aim_from() + player.cam.aim_dir() * 8.0 - _lamp.global_position)
		var yaw := atan2(-to.x, -to.z)
		var on := 1.0 - smoothstep(1.4, 2.4, absf(yaw))
		yaw = clampf(yaw, -1.3, 1.3) * on
		to = Vector3(-sin(yaw), lerpf(-.09, clampf(to.y / maxf(.1, Vector2(to.x, to.z).length()), -1.2, 1.2), on), -cos(yaw))
	_lamp.basis = _lamp.basis.orthonormalized().slerp(Basis.looking_at(to), k)


## Keeps the armful between the hands, or in the one that pulled it out.
func _carry(un: Unloader) -> void:
	var s := un.side
	var a := un.armful
	if fp:
		if a.get_parent() != player.cam.hands:
			a.reparent(player.cam.hands, false)
			a.layer(player.cam.hands.layer)
		a.position = player.cam.hands.hold_point(s, un.phase3())
		return
	var one: Vector3 = parts["HandR" if s > 0 else "HandL"].global_position
	var two: Vector3 = parts["HandL" if s > 0 else "HandR"].global_position
	var both := smoothstep(.44, .58, un.u)
	a.global_position = one.lerp((one + two) * .5, both) + Vector3(0, .16 * size * both, 0) + Basis(Vector3.UP, body_yaw) * Vector3(0, 0, -.20 * size * both)
	a.rotation = Vector3(-un.u * 1.2, body_yaw, 0)


func _step(gait: float) -> void:
	var h := player.world.heal_at(player.position.x, player.position.z)
	Sfx.play("step_grass" if h > .6 and player.world.natural_at(player.position.x, player.position.z) > .5 else "step_robot", -13 + gait * 3, randf_range(.92, 1.06) / lerpf(1.0, size, .6))
	player.cam.kick((.006 + .006 * gait) * size * size)
	if size > 1.25:   # a heavy body adds a low thump under the servo step
		Sfx.play("land", -24 + (size - 1.25) * 22, .8)
	if h < .6:
		player.world.fx._fire("dust", player.position, (.28 + gait * .1) * size * size)
