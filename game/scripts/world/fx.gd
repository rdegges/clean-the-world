class_name Fx
extends Node3D
## Pooled one-shot effects: dust, sparks, debris, shockwaves, floating numbers.

var _pools := {}
var _numbers: Array[Label3D] = []
var _num_i := 0
var _last_break := 0.0
var _last_thud := 0.0

static var _dot: Texture2D


static func dot_texture() -> Texture2D:
	if _dot == null:
		var g := GradientTexture2D.new()
		g.gradient = Gradient.new()
		g.gradient.set_color(0, Color(1, 1, 1, 1))
		g.gradient.set_color(1, Color(1, 1, 1, 0))
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(.5, .5)
		g.fill_to = Vector2(.5, 0)
		g.width = 64
		g.height = 64
		_dot = g
	return _dot


static func smoke_texture() -> Texture2D:
	var n := FastNoiseLite.new()
	n.frequency = .035
	n.fractal_octaves = 4
	var im := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	for y in 96:
		for x in 96:
			var d := Vector2(x - 47.5, y - 47.5).length() / 47.5
			var a := clampf((1.0 - d) * 1.4, 0, 1) * clampf(.55 + n.get_noise_2d(x, y) * 1.3, 0, 1)
			im.set_pixel(x, y, Color(1, 1, 1, a * a * (3 - 2 * a)))
	return ImageTexture.create_from_image(im)


func _ready() -> void:
	var smoke := smoke_texture()
	_pool("dust", 14, func(): return _particles(16, 1.5, smoke, Color(.42, .36, .29, .34), .9, 2.0, Vector3(0, .25, 0), 1.0, false, true))
	_pool("spark", 12, func(): return _particles(14, .5, dot_texture(), Color(1, .62, .22), .035, 6.5, Vector3(0, -14, 0), .6, true, false))
	_pool("debris", 14, func(): return _debris())
	_pool("life", 10, func(): return _particles(12, 1.7, dot_texture(), Color(.75, 1, .5, .9), .05, 1.0, Vector3(0, 1.3, 0), 1.0, true, false))
	_pool("ring", 4, func(): return _ring())
	for i in 24:
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.fixed_size = true
		l.pixel_size = .0011
		l.font = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
		l.font_size = 40
		l.outline_size = 10
		l.outline_modulate = Color(0, 0, 0, .7)
		l.visible = false
		add_child(l)
		_numbers.append(l)


func _pool(k: String, n: int, make: Callable) -> void:
	_pools[k] = {"i": 0, "n": []}
	for i in n:
		var x: Node3D = make.call()
		add_child(x)
		_pools[k].n.append(x)


func _next(k: String) -> Node3D:
	var q: Dictionary = _pools[k]
	q.i = (q.i + 1) % q.n.size()
	return q.n[q.i]


static func _particles(n: int, life: float, tex: Texture2D, col: Color, size: float, speed: float, grav: Vector3, damp: float, add: bool, grow: bool) -> GPUParticles3D:
	var g := GPUParticles3D.new()
	g.amount = n
	g.lifetime = life
	g.one_shot = true
	g.explosiveness = .92
	g.emitting = false
	g.local_coords = false
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = .5
	m.direction = Vector3.UP
	m.spread = 85
	m.initial_velocity_min = speed * .3
	m.initial_velocity_max = speed
	m.gravity = grav
	m.damping_min = damp
	m.damping_max = damp * 2.5
	m.angle_max = 360
	m.scale_min = .5
	m.scale_max = 1.3
	var c := Curve.new()
	c.add_point(Vector2(0, .35 if grow else 1.0))
	c.add_point(Vector2(1, 1.6 if grow else .0))
	c.max_value = 2
	var ct := CurveTexture.new()
	ct.curve = c
	m.scale_curve = ct
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = gr
	m.color_ramp = gt
	g.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mt := StandardMaterial3D.new()
	mt.albedo_texture = tex
	mt.albedo_color = col
	mt.vertex_color_use_as_albedo = true
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mt.billboard_keep_scale = true
	if add:
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.albedo_color = col * 2.5
		mt.albedo_color.a = col.a
	else:
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		mt.proximity_fade_enabled = true
		mt.proximity_fade_distance = .5
	q.material = mt
	g.draw_pass_1 = q
	return g


func _debris() -> GPUParticles3D:
	var g := _particles(16, 1.1, null, Color.WHITE, .08, 4.8, Vector3(0, -13, 0), .1, false, false)
	var b := BoxMesh.new()
	b.size = Vector3(.10, .03, .07)
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(.25, .2, .16)
	mt.roughness = .9
	b.material = mt
	g.draw_pass_1 = b
	g.process_material.angular_velocity_min = -500
	g.process_material.angular_velocity_max = 500
	return g


func _ring() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = .93
	t.outer_radius = 1.0
	t.rings = 48
	t.ring_segments = 6
	var mt := StandardMaterial3D.new()
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mt.albedo_color = Color(1, .6, .25, .8)
	m.mesh = t
	m.material_override = mt
	m.visible = false
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


func _fire(k: String, at: Vector3, s := 1.0) -> void:
	var g: GPUParticles3D = _next(k)
	g.global_position = at
	g.scale = Vector3.ONE * s
	g.restart()
	g.emitting = true


func hit(at: Vector3, sound: String, strength := 1.0) -> void:
	if sound == "metal":
		_fire("spark", at, .8 + strength * .3)
	_fire("dust", at, .35 + strength * .15)
	Sfx.play_at("hit_" + sound, at, -3)


func shatter(at: Vector3, r: float, sound: String, tier: int, _from: Vector3) -> void:
	_fire("dust", at, .5 + r * .8)
	_fire("debris", at, .8 + r * .5)
	if sound == "metal":
		_fire("spark", at, 1 + r * .4)
	var now := Time.get_ticks_msec() * .001
	if now - _last_break > .035:
		_last_break = now
		Sfx.play_at("break_" + ("huge" if tier >= 5 else sound), at, clampf(-5 + tier * 1.5, -5, 3))


func thud(at: Vector3, r: float, sound: String, v: float) -> void:
	var now := Time.get_ticks_msec() * .001
	if r > .3 and now - _last_thud > .09:
		_last_thud = now
		_fire("dust", at, .4 + r * .6)
		Sfx.play_at("hit_" + sound, at, -16 + minf(v * 1.4, 9), .75)


func dissolve(at: Vector3, r: float) -> void:
	_fire("life", at, .7 + r * .5)


func life(at: Vector3) -> void:
	_fire("life", at, 1.0)


func ring(at: Vector3, radius: float, time := .45, col := Color(1, .6, .25, .8)) -> void:
	var m: MeshInstance3D = _next("ring")
	m.global_position = at + Vector3(0, .15, 0)
	m.visible = true
	m.scale = Vector3.ONE * .2
	m.material_override.albedo_color = col
	var t := create_tween().set_parallel()
	t.tween_property(m, "scale", Vector3(radius, radius * .5, radius), time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(m.material_override, "albedo_color:a", 0.0, time)
	t.chain().tween_callback(func(): m.visible = false)


func number(at: Vector3, text: String, col := Color(1, .9, .75), big := false) -> void:
	if not Game.settings.damage_numbers:
		return
	_num_i = (_num_i + 1) % _numbers.size()
	var l := _numbers[_num_i]
	l.text = text
	l.modulate = col
	l.font_size = 56 if big else 36
	l.position = at + Vector3(randf_range(-.25, .25), .3, randf_range(-.25, .25))
	l.visible = true
	var t := l.create_tween()
	t.tween_property(l, "position:y", l.position.y + .7, .6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(l, "modulate:a", 0.0, .6).set_ease(Tween.EASE_IN)
	t.tween_callback(func(): l.visible = false)
