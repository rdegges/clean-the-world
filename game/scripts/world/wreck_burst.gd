class_name WreckBurst
extends Node3D
## The end of a wreck of tier 5 and up: panels fly off and bounce, a wall of dust rolls out, its name and its units stand in the air
## for a moment, and a mark stays on the ground for 8 s. Only for show: ScrapSim holds the real units. Everything is built once and
## moved here, without physics bodies. Two wrecks can burst at once; a third one takes over the older burst.

const TIER := 5                      ## the lowest tier that bursts
const SLOTS := 2
const PANELS := 6                    ## the most that fly off, for tier 6
const LIFE := 8.0                    ## s until the mark on the ground is gone
const PANEL_LIFE := 3.6              ## s until the panels have shrunk away
const NAME_LIFE := 2.4
const EMBER_LIFE := 4.0              ## s until the embers in the soot have gone out
const FAR := 70.0                    ## m to the nearest player: nobody would see it
const GRAVITY := 15.0
const BOUNCE := .42
const STEP := .6                     ## m. Ground that rises more than this at once stops a panel like a wall
const EMBERS := 1.6
const PAINT := ["8f3b2c", "a08a5a", "4d6670", "8d8a82", "6b4a34", "b0793a"]
const MARK := {"stone": Color(.55, .52, .48, .75), "wood": Color(.07, .045, .025, .85)}      ## dust and soil; all others leave soot
const SOOT := Color(.012, .01, .009)

class Plate:
	var mesh: MeshInstance3D
	var vel := Vector3.ZERO
	var axis := Vector3.UP
	var spin := 0.0
	var size := Vector3.ONE
	var half := .05                  ## how high its middle lies above the ground at rest
	var bounces := 0

class Burst:
	var age := LIFE
	var sound := ""
	var panels: Array[Plate] = []
	var flying := 0
	var wall: GPUParticles3D
	var sparks: GPUParticles3D
	var glitter: GPUParticles3D
	var mark: Decal
	var shade := Color.BLACK
	var title: Label3D
	var units: Label3D
	var top := 0.0

var world: CityWorld
var bursts: Array[Burst] = []
static var _patches := {}
var _shapes := {}
var _paint: Array[StandardMaterial3D] = []
var _bare := {}
var _rng := RandomNumberGenerator.new()      # its own, so that the show never changes what luck brings


func _ready() -> void:
	_shapes = {"sheet": _sheet(), "chunk": BoxMesh.new(), "plank": BoxMesh.new()}
	for c in PAINT:
		_paint.append(_solid(Color(c), .45, .5))
	_bare = {"stone": _solid(Color("8a857c"), 0.0, .95), "wood": _solid(Color("7d5a3c"), 0.0, .9)}
	var smoke := Fx.smoke_texture()
	for i in SLOTS:
		bursts.append(_build(smoke))


## What the photo mode must hide.
func labels() -> Array[Label3D]:
	var out: Array[Label3D] = []
	for b in bursts:
		out.append_array([b.title, b.units])
	return out


## Bursts that still show something.
func live() -> int:
	return bursts.filter(func(b: Burst): return b.age < LIFE).size()


## half = half the size of the wreck, d = its entry in Data.trash, from = where the last blow came from.
func burst(at: Vector3, half: Vector3, d: Dictionary, from: Vector3) -> void:
	if d.tier < TIER or world.players.is_empty() or world.nearest(at).position.distance_to(at) > FAR:
		return
	var b := bursts[0]
	for q in bursts:
		if q.age > b.age:
			b = q
	var r := maxf(half.x, half.z)
	var wet := world.is_water(at.x, at.z)
	var ground := world.trash.floor_height(at.x, at.z)
	b.age = 0.0
	b.sound = d.sound
	_throw_panels(b, at, half, d, from)

	b.wall.amount_ratio = 1.0 if d.sound == "stone" else .65
	(b.wall.draw_pass_1.surface_get_material(0) as StandardMaterial3D).albedo_color = \
		Color(.72, .74, .74, .75) if world.fx.raining or wet else (Color(.8, .76, .7, .9) if d.sound == "stone" else Color(.66, .56, .45, .85))
	_fire(b.wall, Vector3(at.x, maxf(ground, world.water_level if wet else ground) + .4, at.z), .55 + r * .2)
	if d.sound == "metal":
		_fire(b.sparks, at, 1.0 + r * .15)
	if d.sound == "glass" or d.sound != "stone" and d.mix.get("glass", 0.0) > 0:      # in rubble, "glass" stands for brick and concrete
		_fire(b.glitter, at + Vector3(0, half.y * .5, 0), 1.0 + r * .15)

	b.mark.visible = not wet
	b.mark.position = Vector3(at.x, ground, at.z)
	b.mark.size = Vector3(r * 3.2, 2.4, r * 3.2)
	b.mark.rotation.y = _rng.randf() * TAU
	var soot: bool = not MARK.has(d.sound)
	b.shade = MARK.get(d.sound, Color.WHITE)      # it tints the light too, so soot has its colour in the picture
	b.mark.texture_albedo = _splat("soot" if soot else "plain")
	b.mark.modulate = b.shade
	b.mark.texture_emission = _splat("embers") if soot else null
	b.mark.emission_energy = EMBERS

	# A truck can break several wrecks in one pass. Keep the latest caption.
	if world.nearest(at).truck:
		for previous in bursts:
			previous.title.hide()
			previous.units.hide()
	b.title.text = String(d.name).to_upper()
	b.units.text = "%d units" % Data.TIER_UNITS[d.tier - 1]
	b.top = at.y + half.y * .6 + .6
	for l in [b.title, b.units]:
		l.visible = Game.settings.damage_numbers
		l.position = Vector3(at.x, b.top, at.z)
		l.modulate.a = 1.0
		l.outline_modulate.a = .7


func _throw_panels(b: Burst, at: Vector3, half: Vector3, d: Dictionary, from: Vector3) -> void:
	b.flying = PANELS if d.tier >= 6 else PANELS - 1
	var out := atan2(at.z - from.z, at.x - from.x)
	for i in PANELS:
		var p := b.panels[i]
		p.mesh.visible = i < b.flying
		if not p.mesh.visible:
			continue
		var big := _rng.randf_range(.8, 1.25) * (1.3 if d.tier >= 6 else 1.0)
		match d.sound:
			"stone":
				p.mesh.mesh = _shapes.chunk
				p.size = Vector3(.62, .4, .5) * big
				p.half = p.size.y * .5
			"wood":
				p.mesh.mesh = _shapes.plank
				p.size = Vector3(.2, .07, 1.5) * big
				p.half = p.size.y * .5
			_:
				p.mesh.mesh = _shapes.sheet
				p.size = Vector3(.95, 1.0, 1.25) * big
				p.half = .06
		p.mesh.material_override = _bare.get(d.sound, _paint[_rng.randi() % _paint.size()])
		# A fan that opens away from the blow, so that none flies into the camera.
		var turn := out + lerpf(-1.9, 1.9, (i + _rng.randf_range(.25, .75)) / b.flying)
		var way := Vector3(cos(turn), 0, sin(turn))
		p.mesh.position = at + Vector3(way.x * half.x, half.y * _rng.randf_range(0, .7), way.z * half.z) * .6
		p.mesh.basis = Basis.from_euler(Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU).scaled_local(p.size)
		p.vel = way * _rng.randf_range(2.6, 5.2) + Vector3(0, _rng.randf_range(5.0, 8.0), 0)
		p.axis = Vector3(way.z, _rng.randf_range(-.4, .4), -way.x).normalized()
		p.spin = _rng.randf_range(6, 13)
		p.bounces = 0


func _process(dt: float) -> void:
	for b in bursts:
		if b.age >= LIFE:
			continue
		b.age += dt
		if b.age < PANEL_LIFE + dt:
			for i in b.flying:
				_move(b, b.panels[i], dt)
		var u := minf(b.age / NAME_LIFE, 1.0)
		for l in [b.title, b.units]:
			if l.visible:
				l.position.y = b.top + .9 * (1.0 - pow(1.0 - u, 3))
				l.modulate.a = 1.0 - smoothstep(.65, 1.0, u)
				l.outline_modulate.a = .7 * l.modulate.a
				l.visible = u < 1.0
		b.mark.modulate.a = b.shade.a * (1.0 - smoothstep(.4, 1.0, b.age / LIFE))
		b.mark.emission_energy = EMBERS * pow(maxf(0, 1.0 - b.age / EMBER_LIFE), 2)
		if b.age >= LIFE:
			b.mark.visible = false


func _move(b: Burst, p: Plate, dt: float) -> void:
	var m := p.mesh
	var left := PANEL_LIFE - b.age
	if left <= 0:
		m.visible = false
		return
	var turn := m.basis.orthonormalized()
	if p.vel != Vector3.ZERO:
		p.vel.y -= GRAVITY * dt
		var to := m.position + p.vel * dt
		var ground := world.trash.floor_height(to.x, to.z) + p.half
		if ground - to.y > STEP:      # the side of a pile
			p.vel.x *= -.3
			p.vel.z *= -.3
			to = Vector3(m.position.x, to.y, m.position.z)
			ground = world.trash.floor_height(to.x, to.z) + p.half
		if to.y < ground:
			to.y = ground
			p.bounces += 1
			if p.bounces == 1:
				world.fx.thud(to, .45, b.sound, 5.0)
			p.vel = Vector3(p.vel.x * .6, absf(p.vel.y) * BOUNCE, p.vel.z * .6)
			p.spin *= .55
			if p.vel.y < 1.0:
				p.vel = Vector3.ZERO
		m.position = to
		turn = Basis(p.axis, p.spin * dt) * turn
	if p.bounces > 0:      # it comes to lie flat
		var up := turn.y if turn.y.y >= 0 else -turn.y
		var lean := up.cross(Vector3.UP)
		if lean.length() > .001:
			turn = Basis(lean.normalized(), up.angle_to(Vector3.UP) * minf(1, dt * (5.0 if p.vel != Vector3.ZERO else 12.0))) * turn
	m.basis = turn.orthonormalized().scaled_local(p.size * clampf(left / .5, .01, 1.0))


func _fire(g: GPUParticles3D, at: Vector3, s: float) -> void:
	g.position = at
	g.scale = Vector3.ONE * s
	g.restart()
	g.emitting = true


func _build(smoke: Texture2D) -> Burst:
	var b := Burst.new()
	for i in PANELS:
		var p := Plate.new()
		p.mesh = MeshInstance3D.new()
		p.mesh.visible = false
		add_child(p.mesh)
		b.panels.append(p)
	b.wall = Fx._particles(40, 1.9, smoke, Color.WHITE, 1.7, 7.5, Vector3(0, .35, 0), 3.0, false, true)
	var flat: ParticleProcessMaterial = b.wall.process_material
	flat.direction = Vector3.RIGHT      # all around, but hardly up: a wall that rolls outwards
	flat.spread = 180
	flat.flatness = .93
	flat.initial_velocity_min = 5.0
	b.sparks = Fx._particles(44, .9, Fx.dot_texture(), Color(1, .62, .22), .13, 9.5, Vector3(0, -13, 0), .5, true, false)
	b.glitter = Fx._particles(48, 1.7, Fx.dot_texture(), Color(.62, .88, 1, .9), .1, 6.0, Vector3(0, -5, 0), .9, true, false)
	for g in [b.wall, b.sparks, b.glitter]:
		add_child(g)
	b.mark = Decal.new()
	b.mark.texture_albedo = _splat("soot")
	b.mark.texture_orm = _splat("matt")
	b.mark.texture_emission = _splat("embers")
	b.mark.upper_fade = .5
	b.mark.lower_fade = .5
	b.mark.normal_fade = .5
	b.mark.visible = false
	add_child(b.mark)
	b.title = _label(84, 0, Color(1, .86, .62))
	b.units = _label(56, -74, Color(1, .62, .25))
	return b


func _label(size: int, down: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = .0011
	l.font = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
	l.font_size = size
	l.outline_size = 14
	l.outline_modulate = Color(0, 0, 0, .7)
	l.modulate = col
	l.offset.y = down
	l.visible = false
	add_child(l)
	return l


static func _solid(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## A dark patch with a ragged edge and streaks that point outwards, or the embers that glow in its cracks. "matt" takes the wet shine off the
## ground under it. Each is drawn once.
static func _splat(kind: String) -> ImageTexture:
	if _patches.has(kind):
		return _patches[kind]
	const N := 96
	var n := FastNoiseLite.new()
	n.frequency = .9
	n.fractal_octaves = 3
	var im := Image.create(N, N, true, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var v := Vector2(x + .5, y + .5) / N * 2.0 - Vector2.ONE
			var way := v.normalized() * 2.2
			var edge := .68 + .42 * n.get_noise_3d(way.x, way.y, v.length() * .8)
			var a := smoothstep(edge, edge * .45, v.length()) * smoothstep(1.0, .85, v.length())
			if kind == "embers":      # light has no alpha, so it is dark to the very edge
				var hot := a * smoothstep(.13, 0, absf(n.get_noise_3d(v.x * 5, v.y * 5, 9)))
				im.set_pixel(x, y, Color(hot, hot * hot * .42, hot * hot * .08))
			elif kind == "matt":
				im.set_pixel(x, y, Color(.25, 1, 0))      # occlusion, roughness, metal
			else:
				im.set_pixel(x, y, Color(SOOT if kind == "soot" else Color.WHITE, a))
	im.generate_mipmaps()
	_patches[kind] = ImageTexture.create_from_image(im)
	return _patches[kind]


## A sheet of body metal, 1 m x 1 m, creased and with a torn edge.
static func _sheet() -> ArrayMesh:
	const N := 4
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var at := []
	for z in N + 1:
		for x in N + 1:
			var v := Vector3(float(x) / N - .5, rng.randf_range(-.07, .07), float(z) / N - .5)
			v.y += .22 * absf(v.x)
			if x in [0, N] or z in [0, N]:
				v += Vector3(rng.randf_range(-.09, .09), 0, rng.randf_range(-.09, .09))
			at.append(v)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)      # hard creases
	for z in N:
		for x in N:
			var k := z * (N + 1) + x
			for q in [k, k + 1, k + N + 2, k, k + N + 2, k + N + 1]:
				st.add_vertex(at[q])
	st.generate_normals()
	return st.commit()


## Draws every part once behind the loading screen, see Fx.warm_effects().
func warm(camera: Camera3D) -> void:
	var b := bursts[0]
	for g in [b.wall, b.sparks, b.glitter]:
		var copy := g.duplicate() as GPUParticles3D
		copy.position = Vector3(0, 0, -3)
		camera.add_child(copy)
		copy.restart()
		copy.emitting = true
	var looks := [[_shapes.sheet, _paint[0]], [_shapes.chunk, _bare.stone], [_shapes.plank, _bare.wood]]
	for i in looks.size():
		var m := MeshInstance3D.new()
		m.mesh = looks[i][0]
		m.material_override = looks[i][1]
		m.position = Vector3(i - 1, 0, -4)
		camera.add_child(m)
	var mark := b.mark.duplicate() as Decal
	mark.size = Vector3(4, 4, 4)
	mark.position = Vector3(0, 0, -4)
	camera.add_child(mark)
	mark.show()
	var i := 0
	for l in [b.title, b.units]:
		var copy := l.duplicate() as Label3D
		copy.text = "ABCDEFGHIJKLMNOPQRSTUVWXYZ- 0123456789 units"      # also fills the glyph cache
		copy.position = Vector3(0, i, -2)
		camera.add_child(copy)
		copy.show()
		i += 1
