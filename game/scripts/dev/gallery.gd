extends SceneTree
## Model contact sheet. godot --path game -s scripts/dev/gallery.gd -- <out.png> <heal 0..1> <yaw, 0 = front> <glob or path> ...
## Each model is scaled to fill its cell; its name and real size are printed beneath.

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var out := a[0]
	var heal := float(a[1])
	var yaw := float(a[2])
	var files: PackedStringArray = []
	for p in a.slice(3):
		if p.ends_with("*"):
			var dir := p.get_base_dir()
			for f in DirAccess.get_files_at("res://assets/models/" + dir):
				if f.ends_with(".glb") and f.begins_with(p.get_file().trim_suffix("*")):
					files.append(dir + "/" + f)
		else:
			files.append(p + ".glb")
	RenderingServer.global_shader_parameter_set("heal_all", heal)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(.35, .38, .42)
	sm.sky_horizon_color = Color(.62, .60, .56)
	sm.ground_horizon_color = Color(.3, .28, .26)
	sm.ground_bottom_color = Color(.1, .09, .08)
	sky.sky_material = sm
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(.12, .12, .125)
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ambient_light_energy = .8
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = true
	e.glow_enabled = true
	we.environment = e
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -38, 0)
	sun.light_energy = 2.4
	sun.light_color = Color(1, .93, .82)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60
	root.add_child(sun)
	var cols := ceili(sqrt(files.size() * 1.6))
	var rows := ceili(float(files.size()) / cols)
	var i := 0
	for f in files:
		var m := Mats.model("res://assets/models/" + f, Mats.surf("gal", {"heal_override": heal, "grime": .8}))
		var box := _aabb(m, Transform3D())
		var s := 1.0 / maxf(box.size.x * .8 + box.size.z * .5, maxf(box.size.y, .001))
		var piv := Node3D.new()
		piv.position = Vector3((i % cols) * 1.25, -(i / cols) * 1.35, 0)
		root.add_child(piv)
		piv.rotation_degrees.x = 20
		var turn := Node3D.new()
		turn.rotation_degrees.y = yaw + 180
		piv.add_child(turn)
		m.scale = Vector3.ONE * s
		m.position = -box.get_center() * s
		turn.add_child(m)
		var l := Label3D.new()
		l.text = "%s  %.2fm" % [f.get_file().trim_suffix(".glb"), box.get_longest_axis_size()]
		l.font_size = 30
		l.pixel_size = .0025
		l.position = piv.position + Vector3(0, -.62, .7)
		root.add_child(l)
		i += 1
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(rows * 1.35, cols * 1.25 * 9 / 16.0)
	cam.position = Vector3((cols - 1) * .625, -(rows - 1) * .675 - .04, 20)
	root.add_child(cam)
	cam.current = true
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	quit()


func _aabb(n: Node, t: Transform3D) -> AABB:
	var tt: Transform3D = t * n.transform if n is Node3D else t
	var b := AABB()
	if n is MeshInstance3D:
		b = tt * n.get_aabb()
	for c in n.get_children():
		var cb := _aabb(c, tt)
		b = cb if b.size == Vector3.ZERO else (b if cb.size == Vector3.ZERO else b.merge(cb))
	return b
