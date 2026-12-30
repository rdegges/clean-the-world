class_name Thrusters
extends Node3D
## What a dash looks, sounds and feels like: two flames and a light at the nozzles of the Burst Thrusters, a trail of embers,
## scorched ground, a wider view and rumble. Only for show: Player._do_dash() decides about speed, cost and cooldown.

const WIDE := 9.0                ## degrees the view opens
const OPEN := .07                ## seconds until it is open
const EASE := .65                ## seconds it takes to close again after the dash
const LEAN := .30                ## radians the body leans into the dash
const SWIVEL := 1.0              ## radians a nozzle can turn away from straight back
const FLAME := Vector2(.10, 1.25)      ## radius and length for the first body
const NOZZLE := Vector3(.21, -.05, .43)      ## from the hips, for the first body: the mouth of the jets in tools/blender/fits.py
const HIP_SIZE := [1.0, 1.087, 1.2, 1.327, 1.453]      ## how much bigger each body is modelled: SHOULDER in tools/blender/robots.py
const MARKS := 4
const MARK_LIFE := 6.0           ## seconds until the scorch is gone
const GLOW := 1.8                ## seconds its embers glow
const LIFT := .5                 ## m above the ground at which the flames no longer reach it

var player: Player
var heat := 0.0                  ## 0 out .. 1 full thrust
var _jets: Array[Dictionary] = []      ## for each side: node, cone, core, embers
var _light := OmniLight3D.new()
var _marks: Array[Decal] = []
var _ages := PackedFloat32Array()
var _mark := -1                  ## the one that this dash is burning
var _from := Vector3.ZERO        ## where it starts
var _next := 0
var _age := INF                  ## seconds since the last dash began
var _sputter := 0.0
static var _smoke: Texture2D
static var _soot: ImageTexture
static var _embers: ImageTexture
static var _cone: CylinderMesh
static var _core: QuadMesh


func _ready() -> void:
	top_level = true
	for s in [-1, 1]:
		var jet := Node3D.new()
		var j := {"node": jet, "side": s, "cone": _flame(), "core": _flare(), "embers": _trail(), "puff": _cough()}
		j.cone.set_instance_shader_parameter("seed", 3.7 * s)
		for k in ["cone", "core", "embers", "puff"]:
			jet.add_child(j[k])
		j.core.position.y = .06
		j.cone.visible = false
		j.core.visible = false
		add_child(jet)
		_jets.append(j)
	_light.light_color = Color(1, .52, .18)
	_light.light_volumetric_fog_energy = 1.5
	_light.visible = false
	add_child(_light)
	_paint()
	_ages.resize(MARKS)
	for i in MARKS:
		var d := Decal.new()
		d.texture_albedo = _soot
		d.texture_emission = _embers
		d.normal_fade = .5
		d.upper_fade = .6
		d.lower_fade = .6
		d.visible = false
		add_child(d)
		_marks.append(d)


## The first dash must not wait for its shaders.
static func warm(camera: Camera3D) -> void:
	for n: Node3D in [_flame(), _flare(), _trail(), _cough()]:
		n.position = Vector3(0, 0, -3)
		camera.add_child(n)
		if n is GPUParticles3D:
			n.emitting = true


static func _flame() -> MeshInstance3D:
	if not _cone:
		_cone = CylinderMesh.new()
		_cone.top_radius = .12
		_cone.bottom_radius = 1.0
		_cone.height = 1.0
		_cone.cap_top = false
		_cone.cap_bottom = false
		_cone.radial_segments = 14
		_cone.rings = 8
		_cone.custom_aabb = AABB(Vector3(-2.5, -.5, -2.5), Vector3(5, 2, 5))
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/flame.gdshader")
		_cone.material = mat
	return _still(_cone)


static func _flare() -> MeshInstance3D:
	if not _core:
		_core = QuadMesh.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		mat.albedo_texture = Fx.dot_texture()
		mat.albedo_color = Color(1.9, 1.0, .42)
		_core.material = mat
	return _still(_core)


static func _still(mesh: Mesh) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## Fire that stays behind in the air and cools.
static func _trail() -> GPUParticles3D:
	if not _smoke:
		_smoke = Fx.smoke_texture()
	var g := Fx._particles(26, .5, _smoke, Color(1, .40, .10, .55), .42, 3.2, Vector3(0, 1.6, 0), 2.0, true, true)
	g.one_shot = false
	g.explosiveness = 0
	g.process_material.emission_sphere_radius = .07
	g.process_material.spread = 16
	return g


## The puff of a jet that does not light. Pale and unlit, as dark smoke does not show in the ruin.
static func _cough() -> GPUParticles3D:
	if not _smoke:
		_smoke = Fx.smoke_texture()
	var g := Fx._particles(9, .8, _smoke, Color(.50, .47, .44, 1), .62, 3.4, Vector3(0, 1.4, 0), 1.6, false, true)
	g.process_material.emission_sphere_radius = .06
	g.process_material.spread = 28
	g.draw_pass_1.material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	g.draw_pass_1.material.proximity_fade_enabled = false      # it starts right at the legs
	return g


## Turns a jet, which burns along its y axis, to blow backwards and a little down.
static func _frame(back: Vector3) -> Basis:
	var y := (back + Vector3.DOWN * .22).normalized()
	var x := y.cross(Vector3.UP).normalized()
	return Basis(x, y, x.cross(y))


## Two streaks of soot, dark where the thrusters lit (v = 1) and thin where they went out, and the embers in them.
static func _paint() -> void:
	if _soot:
		return
	const W := 64
	const H := 160
	var n := FastNoiseLite.new()
	n.frequency = .06
	n.fractal_octaves = 3
	var soot := Image.create(W, H, true, Image.FORMAT_RGBA8)
	var embers := Image.create(W, H, true, Image.FORMAT_RGB8)
	for y in H:
		var v := (y + .5) / H
		var thick := smoothstep(0, .75, v) * smoothstep(1, .88, v)
		for x in W:
			var u := absf((x + .5) / W * 2 - 1)
			var off := absf(u - .36) / lerpf(.26, .5, v)
			var a := clampf((1 - off) * 1.7 + n.get_noise_2d(x, y * .5) * 1.1, 0, 1) * thick * smoothstep(1, .85, u)
			var ash := Color(.42, .37, .32).lerp(Color(.012, .010, .009), smoothstep(.30, .70, a))      # a pale rim, or black soot is lost on dark asphalt
			soot.set_pixel(x, y, Color(ash, smoothstep(0, .35, a) * .95))
			var hot := pow(a, 2) * smoothstep(-.05, .35, n.get_noise_2d(x * 3 + 90, y * 3))
			embers.set_pixel(x, y, Color(hot, hot * .30, hot * .05))
	soot.generate_mipmaps()
	embers.generate_mipmaps()
	_soot = ImageTexture.create_from_image(soot)
	_embers = ImageTexture.create_from_image(embers)


## A dash begins.
func fire() -> void:
	_age = 0
	_mark = -1
	Sfx.play("thruster", -2, randf_range(.96, 1.04))
	player.seat.rumble(.55, .9, .26)


## Pressed too early, or with an empty battery: it spits and does not light.
func cough() -> void:
	_sputter = .12
	Sfx.play("thruster_cough", -5, randf_range(.94, 1.08))
	player.seat.rumble(.2, 0, .08)
	for j in _jets:
		j.node.global_transform = Transform3D(_frame(Basis(Vector3.UP, player.rig.body_yaw) * Vector3.BACK), nozzle(j.side))
		j.puff.restart()


## Degrees by which the view is wider now.
func wide() -> float:
	return WIDE * smoothstep(0, OPEN, _age) * (1.0 - smoothstep(.2, .2 + EASE, _age))


## How far the body leans now: x forwards, y to its right. Radians.
func lean() -> Vector2:
	if player._dash_t <= 0:
		return Vector2.ZERO
	var d := player._dash_dir.rotated(Vector3.UP, -player.rig.body_yaw)
	return Vector2(-d.z, d.x) * LEAN


## The mouth of one jet, in the world.
func nozzle(side: int) -> Vector3:
	var rig := player.rig
	var hips: Node3D = rig.parts.Hips
	return hips.global_transform * (NOZZLE * Vector3(side, 1, 1) * HIP_SIZE[rig.tiers.body])


## Where to hit a piece of trash from, so that it flies off to the side of the dash and not ahead of it.
static func aside(at: Vector3, robot: Vector3, dir: Vector3) -> Vector3:
	var right := dir.cross(Vector3.UP)
	return at - (right * (1.0 if (at - robot).dot(right) >= 0 else -1.0) + dir * .45)


func _process(dt: float) -> void:
	var burning := player._dash_t > 0
	_age += dt
	_sputter -= dt
	heat = move_toward(heat, 1.0 if burning else .35 if _sputter > 0 else 0.0, dt / (.03 if burning else .08))
	_flames(burning)
	_scorch(dt, burning)


func _flames(burning: bool) -> void:
	var rig := player.rig
	var coop := player.seat.index >= 0
	var on := heat > .01
	var size: float = rig.size
	_light.visible = on
	for j in _jets:
		j.cone.visible = on and (coop or not rig.fp)      # alone and in first person the body is not drawn either
		j.core.visible = j.cone.visible
		j.embers.emitting = burning
	if not on:
		return
	var back := Basis(Vector3.UP, rig.body_yaw) * Vector3.BACK
	if burning:
		back = back.rotated(Vector3.UP, clampf(back.signed_angle_to(-player._dash_dir, Vector3.UP), -SWIVEL, SWIVEL))
	var frame := _frame(back)
	var flicker := .85 + .15 * sin(Time.get_ticks_msec() * .09)
	for j in _jets:
		j.node.global_transform = Transform3D(frame, nozzle(j.side))
		var r := FLAME.x * size * (.6 + .4 * heat)
		j.cone.scale = Vector3(r, FLAME.y * size * heat * flicker, r)
		j.cone.set_instance_shader_parameter("heat", heat)
		j.core.scale = Vector3.ONE * .62 * size * heat * flicker
		for k in ["cone", "core", "embers", "puff"]:
			j[k].layers = CamRig.body_layer(player.seat.index) if rig.fp and coop else 1
	_light.global_position = (_jets[0].node.global_position + _jets[1].node.global_position) * .5 + frame.y * .5 * size
	_light.omni_range = 5.5 * size
	_light.light_energy = 5.0 * heat * flicker


## Soot on the ground, from where the dash began to the heels of the robot.
func _scorch(dt: float, burning: bool) -> void:
	for i in MARKS:
		if _marks[i].visible:
			_ages[i] += dt
			_marks[i].albedo_mix = 1.0 - smoothstep(MARK_LIFE * .5, MARK_LIFE, _ages[i])
			_marks[i].emission_energy = 3.0 * pow(1.0 - minf(1.0, _ages[i] / GLOW), 2)
			_marks[i].visible = _ages[i] < MARK_LIFE
	var low := player.position.y - player.ground_y < LIFT and player.ground_y > player.world.water_level
	if not burning or not low:
		_mark = -1
		return
	var at := player.shown_pos()
	if _mark < 0:
		_mark = _next
		_next = (_next + 1) % MARKS
		_from = at
		_ages[_mark] = 0
	var way := at - _from
	var flat := Vector3(way.x, 0, way.z)
	var d := _marks[_mark]
	d.visible = flat.length() > .3
	if not d.visible:
		return
	d.global_transform = Transform3D(Basis.looking_at(flat), _from + way * .5 - flat.normalized() * .45)
	d.size = Vector3(1.6 * player.rig.size, 1.4 + absf(way.y), flat.length() + .3)
