class_name ChargeFx
extends Node3D
## What a Ground Slam looks, sounds and feels like while it charges, and the crack it leaves. It only reads Player.slam_charge:
## costs, timing and damage stay in Player.

const FLASH := .4              ## seconds the ring is white when the charge is full
const HUM := [.7, 1.45]        ## pitch of the hum, from empty to full
const TREMBLE := .4            ## camera kick per second at full charge
const RUMBLE_GAP := .1         ## seconds between two pulses of the controller
const CRACKS := 3              ## cracks on the ground at the same time. The oldest goes first
const CRACK_HOLD := 1.0        ## seconds before a crack starts to fade
const CRACK_FADE := 1.2
const DRAW := 2.2              ## metres from which dust and sparks fly to the fists

static var _lines: Array[ImageTexture] = []      ## the crack, and the glow in it

var player: Player
var full := false
var flash := 0.0               ## 1 when the charge gets full, then falls to 0
var _dust: GPUParticles3D
var _sparks: GPUParticles3D
var _rumble := 0.0
var _cracks: Array[Decal] = []
var _ages := PackedFloat32Array()
var _next := 0


func _ready() -> void:
	top_level = true
	_dust = _stream(true)
	_sparks = _stream(false)
	add_child(_dust)
	add_child(_sparks)
	_ages.resize(CRACKS)
	for i in CRACKS:
		var d := Decal.new()
		d.texture_albedo = _picture()[0]
		d.texture_emission = _picture()[1]
		d.normal_fade = .6      # flat ground only, not the legs of the robot
		d.visible = false
		add_child(d)
		_cracks.append(d)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE:      # sound plays on in a menu
		Sfx.loop("servo_loop", false)


## Dust or sparks that fly to the middle of the node.
static func _stream(dust: bool) -> GPUParticles3D:
	var g := Fx._particles(30, .7, Fx.smoke_texture(), Color(.66, .57, .45, .55), .95, 0, Vector3.ZERO, 0, false, false) if dust \
			else Fx._particles(48, .5, Fx.dot_texture(), Color(1, .62, .22), .09, 0, Vector3.ZERO, 0, true, false)
	var m: ParticleProcessMaterial = g.process_material
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	m.emission_sphere_radius = DRAW if dust else DRAW * .6
	var speed := m.emission_sphere_radius / g.lifetime      # none flies past the middle
	m.radial_velocity_min = -speed
	m.radial_velocity_max = -speed * .7
	g.one_shot = false
	g.explosiveness = 0
	g.local_coords = true
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return g


## Draws both once before play, so the first charge does not stutter.
static func warm(camera: Camera3D) -> void:
	for dust in [true, false]:
		var g := _stream(dust)
		g.position = Vector3(0, 0, -3)
		camera.add_child(g)
		g.emitting = true


func _process(dt: float) -> void:
	var c := player.slam_charge
	var on := c >= 0
	var most := 0.0      # one hum for both players
	for q in player.world.players:
		most = maxf(most, q.slam_charge)
	Sfx.loop("servo_loop", most > 0, lerpf(-20, -8, most), lerpf(HUM[0], HUM[1], most))
	for g in [_dust, _sparks]:
		g.emitting = on
	flash = maxf(0, flash - dt / FLASH)
	if on:
		_gather(c, dt)
	else:
		full = false
		flash = 0
		_rumble = 0
	for i in CRACKS:
		_age(i, dt)


func _gather(c: float, dt: float) -> void:
	global_position = _fists()
	scale = Vector3.ONE * (.5 if player.rig.fp else player.rig.size)
	_dust.amount_ratio = lerpf(.2, 1, c)
	_sparks.amount_ratio = lerpf(.1, 1, c)
	if c >= 1 and not full:
		full = true
		flash = 1
		Sfx.play("slam_full", -5)
	if full:
		player.cam.kick(TREMBLE * dt)
	_rumble -= dt
	if _rumble <= 0:
		_rumble = RUMBLE_GAP
		player.seat.rumble(.05 + .2 * c, .5 if flash > .5 else 0.0, RUMBLE_GAP * 1.5)


## The middle between both fists, as this player sees them.
func _fists() -> Vector3:
	if player.rig.fp:
		var h := player.cam.hands
		return player.cam.cam.to_global((h._at[-1] + h._at[1]) * .5)      # not shrunk: the same place on the screen, further from the lens
	var parts := player.rig.parts
	return (parts.HandL.global_position + parts.HandR.global_position) * .5


## A slam of this charge hit the ground here.
func crack(at: Vector3, charge: float) -> void:
	var d := _cracks[_next]
	_ages[_next] = 0
	_next = (_next + 1) % CRACKS
	var wide := 2.3 * player.slam_radius(charge) * lerpf(.5, 1, charge)
	d.size = Vector3(wide, 1.6, wide)
	d.global_transform = Transform3D(Basis(Vector3.UP, randf() * TAU), at)
	d.visible = true


func _age(i: int, dt: float) -> void:
	var d := _cracks[i]
	if not d.visible:
		return
	_ages[i] += dt
	d.modulate.a = 1.0 - smoothstep(CRACK_HOLD, CRACK_HOLD + CRACK_FADE, _ages[i])
	d.emission_energy = 4.0 * exp(-2.2 * _ages[i])
	d.visible = d.modulate.a > 0


## Jagged lines from the middle outwards, with side branches. The glow is only in the inner part.
static func _picture() -> Array[ImageTexture]:
	if _lines:
		return _lines
	const N := 256
	var dark := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var glow := Image.create(N, N, false, Image.FORMAT_RGBA8)
	dark.fill(Color(.02, .015, .01, 0))
	glow.fill(Color.BLACK)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var todo := []      # start, direction, length, width
	for i in 9:
		todo.append([Vector2.ONE * N * .5, TAU * (i + rng.randf_range(-.3, .3)) / 9, N * rng.randf_range(.30, .47), rng.randf_range(3.6, 5.5)])
	while todo:
		var line: Array = todo.pop_back()
		var at: Vector2 = line[0]
		var way: float = line[1]
		var turn := 0.0
		for s in int(line[2]):
			if s % 9 == 0:
				turn = rng.randf_range(-.6, .6)
				if line[3] > 3 and s > 20 and rng.randf() < .28:
					todo.append([at, way + rng.randf_range(.5, 1.0) * (1 if rng.randf() < .5 else -1), line[2] * .4, 2.4])
			at += Vector2.from_angle(way + turn)
			var w: float = line[3] * (1.0 - s / line[2])
			var hot := 1.0 - smoothstep(.3, 1.0, at.distance_to(Vector2.ONE * N * .5) / (N * .5))
			for y in range(floori(at.y - w), ceili(at.y + w) + 1):
				for x in range(floori(at.x - w), ceili(at.x + w) + 1):
					if x < 0 or y < 0 or x >= N or y >= N:
						continue
					var a := clampf(w + .5 - at.distance_to(Vector2(x, y)), 0, 1)
					if a > dark.get_pixel(x, y).a:
						dark.set_pixel(x, y, Color(.02, .015, .01, a))
						glow.set_pixel(x, y, Color(1, .5, .15) * (a * hot))
	for im: Image in [dark, glow]:
		im.generate_mipmaps()
		_lines.append(ImageTexture.create_from_image(im))
	return _lines
