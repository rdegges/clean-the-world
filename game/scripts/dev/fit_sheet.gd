extends Node
## Contact sheet of robots with every upgrade fitted: started by the director step "fits:<yaw>,<ranks 0..1>".

static func shoot(host: Node, yaw: float, share: float, path: String, only := "") -> void:
	var v := SubViewport.new()
	v.size = Vector2i(2600, 1300)
	v.own_world_3d = true
	v.msaa_3d = Viewport.MSAA_4X
	host.add_child(v)
	var s := UpgradeShow.new()
	s._view = v
	s._stage()
	s._disc.visible = false
	s._table.free()
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var ranks := {}
	for id in Data.SKILLS:
		if only == "" or id.begins_with(only):
			ranks[id] = ceili(Data.SKILLS[id][3] * share)
	var mat := Mats.surf("fits", {"grime": .2, "tex_scale": 1.6, "edge_light": .24, "heal_override": .45})
	for t in 5:
		var r := Node3D.new()
		r.position.x = (t - 2) * 2.9
		r.rotation.y = deg_to_rad(yaw + 180)
		v.add_child(r)
		var parts := RobotParts.build(r, mat, t, t, t, [], ranks)
		for S in ["L", "R"]:
			RobotParts.pose_ram(parts["Barrel" + S], parts["Rod" + S], -parts["Hand" + S].position.y)
	var i := 0
	for k in ["picker", "breaker", "hauler", "sower"]:
		for t in 4:
			var m := Mats.model("res://assets/models/robots/%s_%d.glb" % [k, t], mat)
			m.position = Vector3((i - 7.5) * .92, -2.6 + (.9 if k == "hauler" else 0.0), 2)
			m.scale = Vector3.ONE * .55
			m.rotation.y = deg_to_rad(yaw + 180)
			v.add_child(m)
			var parts := {}
			for n in m.find_children("*", "MeshInstance3D", true, false):
				parts[String(n.name)] = n
			Fittings.mount("fit_%s_%d" % [k, t], parts, ranks, mat)
			i += 1
	s._cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	s._cam.size = 7.3
	s._cam.position = Vector3(0, 3.6, 12)
	s._cam.look_at(Vector3(0, .35, 0))
	for k in 6:
		await host.get_tree().process_frame
	await RenderingServer.frame_post_draw
	v.get_texture().get_image().save_png(path)
	s.free()
	v.queue_free()
