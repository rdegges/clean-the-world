extends SceneTree
## Standalone test patch for flora and fauna.
## godot --path game -s scripts/dev/nature_test.gd -- <out prefix> <heal 0..1, or -1 = half dead, half alive> <view,view,...> [city] [seconds between shots] [shots]
## Views: wide, high, row, grass, plants, water, tree:<kind>, zoo:<model>+<model>, live:<meadow|water|sky|perch>,
##        flee:<species>:<distance>, fauna (14 s of real time), arrive (heal sweep without any spots), perf

const SIZE := 60.0


class FakeWorld extends Node3D:
	var heal := 0.0
	var heal_arg := 0.0
	var water_level := -.35
	var key := "portland"

	func heal_at(x: float, _z: float) -> float:
		return heal_arg if heal_arg >= 0.0 else smoothstep(-4.0, 4.0, x)

	func is_water(x: float, z: float) -> bool:
		return Vector2((x - 2.0) / 1.7, z - 20.0).length() < 11.0

	func height_at(x: float, z: float) -> float:
		var d := Vector2((x - 2.0) / 1.7, z - 20.0).length()
		return sin(x * .13) * .18 + cos(z * .11) * .15 - 2.2 * smoothstep(14.0, 8.5, d)


var world: FakeWorld
var flora: Node3D
var fauna: Node3D
var cam: Camera3D
var env: Environment


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	world = FakeWorld.new()
	world.heal_arg = float(a[1])
	world.heal = world.heal_arg if world.heal_arg >= 0.0 else .5
	if a.size() > 3:
		world.key = a[3]
	root.add_child(world)
	var gap := float(a[4]) if a.size() > 4 else 0.0
	var shots := int(a[5]) if a.size() > 5 else 1
	_heal_map()
	_light()
	_ground()
	_plant()
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 400
	root.add_child(cam)
	cam.current = true
	if ResourceLoader.exists("res://scripts/world/fauna.gd"):
		fauna = load("res://scripts/world/fauna.gd").new()
		world.add_child(fauna)
		fauna.species_arrived.connect(func(n: String) -> void: print("ARRIVED ", n))
		fauna.setup(world, world.key, _spots())
	for view in a[2].split(","):
		await _view(view, a[0], gap, shots)
	quit()


func _spots() -> Dictionary:
	var perch: Array[Vector3] = []
	for p: Vector3 in [Vector3(12, 4.2, -14), Vector3(8, 4.2, -14), Vector3(-9, 4.2, -14), Vector3(16, 4.2, -14), Vector3(22, 6.0, 2)]:
		perch.append(p)
	return {
		"perch": perch,
		"meadow": [Vector3(6, 0, 0), Vector3(-10, 0, 0), Vector3(15, 0, -5), Vector3(18, 0, 3)] as Array[Vector3],
		"water": [Vector3(2, -.35, 20), Vector3(-6, -.35, 20), Vector3(9, -.35, 21)] as Array[Vector3],
	}


func _view(view: String, out: String, gap: float, shots: int) -> void:
	var file := view.replace(":", "_")
	RenderingServer.global_shader_parameter_set("player_pos", Vector3(500, 0, 0))
	match view.get_slice(":", 0):
		"wide":
			_look(Vector3(-2, 1.9, 9), Vector3(1, 3.2, -20))
		"grass":
			RenderingServer.global_shader_parameter_set("player_pos", Vector3(9.5, 0, 1.5))
			_look(Vector3(9, 1.1, 6), Vector3(9.3, .25, 0))
		"plants":
			_look(Vector3(8, 1.5, -2.2), Vector3(8, .35, -7))
		"water":
			_look(Vector3(2, 1.6, 4.5), Vector3(2, -.3, 14))
		"high":
			_look(Vector3(0, 14, 34), Vector3(0, 2, -8))
		"row":
			cam.fov = 50
			_look(Vector3(0, 7, 42), Vector3(0, 7.5, -20))
		"tree":
			var kind := view.get_slice(":", 1)
			var z0 := 300.0 + 150.0 * Flora.TREES.find(kind)
			var f := Flora.new()
			world.add_child(f)
			f.add_tree(kind, Vector3(-9, 0, z0), .4)
			f.add_tree(kind, Vector3(11, 0, z0 - 4), 1.4)
			f.commit()
			var g := MeshInstance3D.new()
			var pl := PlaneMesh.new()
			pl.size = Vector2(300, 300)
			g.mesh = pl
			g.position = Vector3(0, -.01 * z0 / 150, z0)
			g.material_override = _ground_mat
			world.add_child(g)
			_look(Vector3(0, 1.8, z0 + 21), Vector3(0, 6.2, z0))
		"live":     # everybody has arrived and settled
			var v: Array = {"meadow": [Vector3(4, 1.7, 9), Vector3(6, .9, -4)], "water": [Vector3(-9, 1.7, 7.5), Vector3(3, .1, 17)], "sky": [Vector3(4, 1.7, 9), Vector3(10, 9, -12)], "perch": [Vector3(11, 2.6, -8), Vector3(11, 4.1, -14)]}[view.get_slice(":", 1)]
			_look(v[0], v[1])
			await process_frame
			for i in 1500:
				fauna.call("tick", .06)
		"flee":     # walk up to one species and watch it react
			_look(Vector3(-25, 2, 25), Vector3.ZERO)
			await process_frame
			await process_frame
			for i in 1500:
				fauna.call("tick", .06)
			for sp in fauna.get("_species"):
				if sp.id == view.get_slice(":", 1) and not sp.list.is_empty():
					var c: Vector3 = sp.list[0].pos
					var far := float(view.get_slice(":", 2))
					_look(c + Vector3(-.75, 0, .6) * far + Vector3(0, 1.5, 0), c + Vector3(0, .5, 0))
			for i in shots:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("%s_%s_%d.png" % [out, file, i])
				for k in 9:
					await process_frame
					fauna.call("tick", gap / 9)
			return
		"zoo":      # poses side by side, fauna shader, plain ground
			_zoo(view.get_slice(":", 1).split("+"))
		"fauna":
			_look(Vector3(4, 1.9, 9), Vector3(6, 1.2, -6))
	var t0 := Time.get_ticks_msec()
	var frames := 0
	while frames < 12 or (view.begins_with("fauna") and Time.get_ticks_msec() - t0 < 14000):
		await process_frame
		frames += 1
	if view == "perf":
		await _perf()
		return
	if view == "arrive":
		for city: String in Fauna.CITIES:
			var f := Fauna.new()
			world.add_child(f)
			f.setup(world, city)
			var log_: Array = []
			f.species_arrived.connect(func(n: String) -> void: log_.append("%s %.2f" % [n, world.heal]))
			for i in 4000:
				world.heal = i / 4000.0
				f.tick(.05)
			print(city, ": ", f.count(), " animals; ", ", ".join(log_))
			f.free()
		return
	for s in shots:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s_%s%s.png" % [out, file, "" if shots == 1 else "_%d" % s])
		if gap > 0.0:
			await create_timer(gap).timeout


## One row per model: standing, moving, head down / flying, seen from the side and from the front.
func _zoo(models: PackedStringArray) -> void:
	var o := Vector3(0, 0, -300 - 40 * _zoos)
	_zoos += 1
	var pl := PlaneMesh.new()
	pl.size = Vector2(60, 40)
	var g := MeshInstance3D.new()
	g.mesh = pl
	g.position = o
	g.material_override = _ground_mat
	world.add_child(g)
	for k in models.size():
		var model := models[k]
		var box := Fauna.mesh(model).get_aabb()
		var kind: int = Fauna.LOOK[model].get("kind", 0)
		var z := 1.0 / maxf(box.size.z, box.size.y)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = Fauna.mesh(model)
		mm.instance_count = 5
		var pose := [Color(0, 0, 1, 0), Color(1.2, .8, 1, 0), Color(0, 0, 1, 1), Color(1.3, 1, 0, 0), Color(5.0, 1, 0, 0)]
		var yaw := [-PI / 2, -PI / 2, -2.4, -PI / 2 - .3, PI - .5]
		for i in 5:
			var fly := 0.0 if kind != 0 or i < 3 else .3
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw[i]).scaled(Vector3.ONE * z), Vector3((i - 2) * 1.25, (models.size() - 1 - k) * 1.05 - box.position.y * z + fly, 0)))
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, pose[i])
		var n := MultiMeshInstance3D.new()
		n.multimesh = mm
		n.position = o
		n.material_override = Fauna.material(model)
		world.add_child(n)
	_look(o + Vector3(0, models.size() * .52 + .2, 1.2 + models.size() * 1.0), o + Vector3(0, models.size() * .52 - .1, 0))


var _zoos := 0


func _perf() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for v in [["wide", Vector3(-2, 1.9, 9), Vector3(1, 3.2, -20)], ["grass", Vector3(9, 1.1, 6), Vector3(9.3, .25, 0)], ["high", Vector3(0, 14, 34), Vector3(0, 2, -8)]]:
		_look(v[1], v[2])
		for on in [true, false]:
			flora.visible = on
			if fauna:
				fauna.visible = on
			for i in 30:
				await process_frame
			var gpu := 0.0
			for i in 60:
				await process_frame
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			print("PERF %s flora=%s gpu %.2f ms, prims %d, draws %d" % [v[0], on, gpu / 60, Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	flora.visible = true
	if fauna:
		var n0: int = fauna.call("count")
		for i in 1200:       # let everybody arrive
			fauna.call("tick", .1)
		var worst := 0
		var sum := 0
		for i in 600:
			var t := Time.get_ticks_usec()
			fauna.call("tick", 1.0 / 60)
			t = Time.get_ticks_usec() - t
			sum += t
			worst = maxi(worst, t)
		print("PERF fauna: %d -> %d animals incl. insects, mean %.0f us, worst %d us" % [n0, fauna.call("count"), sum / 600.0, worst])
		print("SEEN ", fauna.call("get_seen"))
	print("PERF grass clumps ", flora.call("clump_count"))


func _look(from: Vector3, to: Vector3) -> void:
	cam.look_at_from_position(from, to)


func _heal_map() -> void:
	var img := Image.create(256, 256, false, Image.FORMAT_RF)
	for z in 256:
		for x in 256:
			img.set_pixel(x, z, Color(world.heal_at(x - 127.5, z - 127.5), 0, 0))
	RenderingServer.global_shader_parameter_set("heal_map", ImageTexture.create_from_image(img))
	RenderingServer.global_shader_parameter_set("heal_all", world.heal)
	RenderingServer.global_shader_parameter_set("world_rect", Vector4(-128, -128, 256, 256))


func _light() -> void:
	var h := world.heal if world.heal_arg >= 0.0 else .85
	env = Environment.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(.30, .29, .27).lerp(Color(.20, .36, .58), h)
	sm.sky_horizon_color = Color(.50, .44, .36).lerp(Color(.68, .73, .76), h)
	sm.ground_horizon_color = sm.sky_horizon_color
	sm.ground_bottom_color = Color(.1, .09, .08)
	var sky := Sky.new()
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = .8
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_light_color = sm.sky_horizon_color
	env.fog_density = lerpf(.012, .002, h)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 52, 0)
	sun.light_energy = lerpf(1.0, 2.6, h)
	sun.light_color = Color(1, .84, .66).lerp(Color(1, .94, .84), h)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90
	root.add_child(sun)


var _ground_mat: ShaderMaterial


func _ground() -> void:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
#include "res://shaders/surf.gdshaderinc"
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz; }
void fragment() {
	float h = heal_at(wp.xz);
	vec3 a = texture(surf_albedo, vec3(wp.xz / 3., 12.)).rgb;
	vec3 b = texture(surf_albedo, vec3(wp.xz / 2.2, 13.)).rgb;
	float k = smoothstep(.0, .3, h - .55 + (fbm(wp.xz * .7) - .5) * .8);
	ALBEDO = mix(a * .75, b * .62, k);
	ROUGHNESS = .95;
}"""
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = sh
	_ground_mat.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 60
	for z in n + 1:
		for x in n + 1:
			var p := Vector3(x - n * .5, 0, z - n * .5) * SIZE / n * 1.6
			p.y = world.height_at(p.x, p.z)
			st.add_vertex(p)
	for z in n:
		for x in n:
			var i := z * (n + 1) + x
			for k: int in [i, i + 1, i + n + 1, i + 1, i + n + 2, i + n + 1]:
				st.add_index(k)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _ground_mat
	world.add_child(mi)
	var w := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(44, 26)
	w.mesh = pm
	w.position = Vector3(2, world.water_level, 20)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(.05, .055, .04).lerp(Color(.02, .06, .07), world.heal)
	m.roughness = .08
	m.metallic_specular = .6
	w.material_override = m
	world.add_child(w)
	for x: float in [8, 12, 16, -9]:       # perch posts
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(.25, 4.2, .25)
		b.mesh = bm
		b.position = Vector3(x, 2.1, -14)
		b.material_override = Mats.surf()
		world.add_child(b)


func _plant() -> void:
	var t0 := Time.get_ticks_msec()
	var f := Flora.new()
	flora = f
	f.world = world
	world.add_child(f)
	var g := RandomNumberGenerator.new()
	g.seed = 3
	var x := -26.0
	for kind in Flora.TREES + PackedStringArray(["elm", "douglas_fir", "cherry"]):
		var z := -21.0 + g.randf_range(-3, 3)
		f.add_tree(kind, Vector3(x, world.height_at(x, z), z), g.randf() * TAU)
		x += 6.6
	for i in Flora.PLANTS.size():
		var kind := Flora.PLANTS[i]
		for side: float in [-1.0, 1.0]:
			if kind == "lily_pads":
				f.add_plant(kind, Vector3(2 + side * 5, world.water_level, 14.5), i)
				f.add_plant(kind, Vector3(2 + side * 7.5, world.water_level, 15.6), i + 2)
			elif kind == "reeds":
				for k in 8:
					var rx := 2.0 + side * (2.0 + k * .8)
					f.add_plant(kind, Vector3(rx, -.45, 11.2 + absf(rx - 2) * .06), k)
			else:
				for k in 2:
					var px := side * 8.0 + (i - 3.5) * 1.25
					var pz := -6.0 - k * 1.3
					f.add_plant(kind, Vector3(px, world.height_at(px, pz), pz), i * 1.3 + k)
	f.scatter_grass(Rect2(-SIZE / 2, -SIZE / 2, SIZE, SIZE), .42, func(gx: float, gz: float) -> float:
		return 0.0 if world.height_at(gx, gz) < -.42 else (.25 if absf(gx - 8) < 4.8 and absf(gz + 6.6) < 1.6 else 1.0))
	f.commit()
	print("FLORA built in %d ms" % (Time.get_ticks_msec() - t0))
