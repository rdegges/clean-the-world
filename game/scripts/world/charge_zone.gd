class_name ChargeZone
extends Node3D
## Shows where the robot charges: a ring of light on the ground, posts around it, and sound when you step in or out.

var world: CityWorld
var radius := 4.6
var middle := Vector3.ZERO           ## world space
var posts := true
var _ring: MeshInstance3D
var _inside := false
var _on := 0.0
var _flash := 0.0
var _full := false
var _light: OmniLight3D


static func make(w: CityWorld, at: Vector3, r: float, with_posts: bool) -> ChargeZone:
	var z := ChargeZone.new()
	z.world = w
	z.middle = at
	z.radius = r
	z.posts = with_posts
	w.add_child(z)
	return z


func holds(p: Vector3) -> bool:
	return Vector2(p.x - middle.x, p.z - middle.z).length() < radius and absf(p.y - middle.y) < 6.0


func _ready() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEG := 96
	const RINGS := 8
	for r in RINGS + 3:      # the disc, then the curtain
		for s in SEG + 1:
			var a := TAU * s / SEG
			var k := minf(1.0, float(r) / RINGS)
			var x := middle.x + cos(a) * radius * k
			var z := middle.z + sin(a) * radius * k
			var up := .05 if r <= RINGS else (.05 if r == RINGS + 1 else .95)
			st.set_uv(Vector2(float(s) / SEG, k if r <= RINGS else (1.021 if r == RINGS + 1 else 2.02)))
			st.add_vertex(Vector3(x, world.height_at(x, z) + up, z))
	for r in RINGS + 2:
		if r == RINGS:
			continue
		for s in SEG:
			var a := r * (SEG + 1) + s
			var b := a + SEG + 1
			for i in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(i)
	_ring = MeshInstance3D.new()
	_ring.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/zone.gdshader")
	_ring.material_override = m
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_light = OmniLight3D.new()
	_light.light_color = Color(.35, .9, 1)
	_light.omni_range = radius * 1.5
	_light.position = middle + Vector3(0, 1.2, 0)
	_light.light_energy = 0
	add_child(_light)
	if posts:
		for k in 8:
			var a := TAU * (k + .5) / 8
			var at := middle + Vector3(cos(a), 0, sin(a)) * (radius + .12)
			var local := world.reclaimer.to_local(at)
			if local.z > -2.2 or absf(local.x - SortBelt.X) < .8:      # the machine itself stands here, or the sorting line
				continue
			at.y = world.height_at(at.x, at.z)
			var n := Mats.model("res://assets/models/robots/charge_post.glb")
			n.position = at
			n.rotation.y = -a - PI / 2
			add_child(n)


func _process(dt: float) -> void:
	if world.player == null:
		return
	var p := world.nearest(middle)
	var inside := holds(p.position) and not p.dead
	var full := true
	for q in world.players:      # split screen: everybody in the ring
		if holds(q.position) and not q.dead:
			inside = true
			full = full and q.battery >= Game.stat.battery * .995
	if inside != _inside:
		_inside = inside
		if inside:
			_flash = 1.0
			_full = full
			Sfx.play("charge_on", -5)
			p.seat.rumble(.15, .25, .12)
		else:
			Sfx.play("charge_off", -9)
	if inside and full and not _full:
		_full = true
		_flash = .6
		Sfx.play("charge_full", -8)
	elif not full:
		_full = false
	_on = move_toward(_on, 1.0 if inside else 0.0, dt * 3.0)
	_flash = maxf(0, _flash - dt * 1.8)
	_ring.set_instance_shader_parameter("on", _on)
	_ring.set_instance_shader_parameter("flash", _flash)
	_ring.set_instance_shader_parameter("fade", clampf(1.4 - p.position.distance_to(middle) / 90.0, .25, 1.0))
	_light.light_energy = _on * .5 + _flash * 1.6
