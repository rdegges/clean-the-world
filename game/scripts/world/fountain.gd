class_name Fountain
extends Node3D
## Water of a ring fountain. Dry in the ruins; it starts to run when the ground around it heals.

var world: CityWorld
var _mat := ShaderMaterial.new()
var _pool: MeshInstance3D
var _mist: GPUParticles3D
var _sound: AudioStreamPlayer3D
var _flow := 0.0


func _ready() -> void:
	_mat.shader = load("res://shaders/jet.gdshader")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 18:      # from the ring of nozzles to the middle
		var a := TAU * i / 18
		var d := Vector3(cos(a), 0, sin(a))
		_arc(st, d * 3.05, d * .7, 2.3 + .35 * (i % 2), .20, fmod(i * .618, 1.0))
	for i in 9:       # the tall ones
		var a := TAU * i / 9 + .2
		var d := Vector3(cos(a), 0, sin(a))
		_arc(st, d * .5, d * 1.7, 4.4, .30, fmod(i * .37 + .2, 1.0))
	var jets := MeshInstance3D.new()
	jets.mesh = st.commit()
	jets.material_override = _mat
	jets.position.y = .55
	jets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	jets.visibility_range_end = 130
	add_child(jets)
	_pool = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 6.48
	disc.bottom_radius = 6.48
	disc.height = .02
	disc.radial_segments = 40
	_pool.mesh = disc
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/water.gdshader")
	wm.set_shader_parameter("clean_color", Color(.16, .42, .50))
	_pool.material_override = wm
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pool)
	_mist = Fx._particles(70, 1.3, Fx.smoke_texture(), Color(.9, .95, 1, .10), 1.3, .8, Vector3(0, -.6, 0), .5, false, true)
	_mist.process_material.emission_sphere_radius = 1.65
	_mist.one_shot = false
	_mist.explosiveness = 0
	_mist.position.y = .7
	add_child(_mist)
	_sound = AudioStreamPlayer3D.new()
	var au: AudioStreamOggVorbis = load("res://assets/audio/amb/water_clean.ogg").duplicate()
	au.loop = true
	_sound.stream = au
	_sound.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	_sound.unit_size = 5
	_sound.max_distance = 45
	_sound.pitch_scale = 1.25
	add_child(_sound)
	_step(0.0)


## One stream: two crossed ribbons along a parabola.
static func _arc(st: SurfaceTool, a: Vector3, b: Vector3, h: float, w: float, sd: float) -> void:
	const N := 14
	var dir := (b - a).normalized()
	for side: Vector3 in [dir.cross(Vector3.UP), dir]:
		for i in N:
			for q: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var t := (i + q.y) / N
				var p := a.lerp(b, t) + Vector3.UP * h * 4.0 * t * (1.0 - t)
				st.set_uv(Vector2(q.x, t))
				st.set_uv2(Vector2(sd, 0))
				st.set_normal(Vector3.UP)
				st.add_vertex(p + side * (q.x - .5) * w * (.5 + t))


func _process(dt: float) -> void:
	var want := smoothstep(.45, .75, world.heal_at(position.x, position.z))
	if want != _flow:
		_step(move_toward(_flow, want, dt * .35))


func _step(f: float) -> void:
	_flow = f
	_mat.set_shader_parameter("flow", f)
	visible = f > .001
	_pool.position.y = lerpf(.09, .36, minf(1.0, f * 2.0))
	_mist.emitting = f > .5
	_sound.volume_db = linear_to_db(maxf(.001, f)) - 2.0
	if _sound.is_inside_tree() and _sound.playing != visible:
		_sound.playing = visible
