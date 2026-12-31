class_name StreamRun
extends BenchRoute
## Runs the route of the plan through CityStream alone, without the game, and measures it. Started by tools/stream-city:
##   --stream <out folder> <folder of the bake> [part,part] [headless=check counts only] [shot:<seconds>]

const LIMITS := {"p99_ms": 16.67, "worst_ms": 25.0, "gpu_p99_ms": 14.0, "main_p99_ms": 12.0, "stream_p99_ms": 2.0, "stream_max_ms": 4.0, "over_per_minute": 2.0, "late": 0}

var city: CityStream
var cam: Camera3D
var _items := [0, 0, 0, 0]
var _look := 0.0
var _shot := -1.0
var _count_t := 0


func _ready() -> void:
	super()
	process_priority = 100              # after the city, whose time it reads
	var a := OS.get_cmdline_user_args()
	var i := a.find("--stream")
	out = a[i + 1]
	Game.save_enabled = false
	Game.settings = Game.DEFAULT_SETTINGS.duplicate()
	Game.settings.quality = 3
	Game.settings.taa = true
	Game.settings.vsync = false
	main.menus.apply_video()
	for c in main.get_children():
		if c is CanvasLayer:
			c.hide()
	var only := []
	for s in a.slice(i + 3):
		if s.begins_with("shot:"):
			_shot = s.get_slice(":", 1).to_float()
		else:
			only = Array(s.split(",", false))
	seed(1)
	var from := Time.get_ticks_msec()
	city = CityStream.new()
	add_child(city)
	cam = Camera3D.new()
	cam.far = 12000
	cam.fov = 75
	city.add_child(cam)
	cam.make_current()
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(.55, .62, .68)
	sky.environment.ambient_light_color = Color(.6, .65, .7)
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 118, 0)
	sun.shadow_enabled = true
	add_child(sun)
	city.setup(a[i + 2])
	var parts: Array = city.route.filter(func(p): return only.is_empty() or p.name in only)
	await _travel(Vector2(parts[0].path[0][0], parts[0].path[0][1]))
	var start := (Time.get_ticks_msec() - from) * .001
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	var vp := get_viewport()
	var results := {"city": "stream", "version": ProjectSettings.get_setting("application/config/version"), "gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_video_adapter_api_version(), "size": [vp.size.x, vp.size.y], "start_s": start, "limits": LIMITS, "parts": {}}
	print("STREAM start=%.1fs size=%s gpu=%s" % [start, vp.size, results.gpu])
	for part in parts:
		await _start_part(part)
		if part.get("do", "") == "jump":
			for q in part.path:
				_travel_s.append(await _travel(Vector2(q[0], q[1])))
				var until: float = _t + part.seconds / part.path.size()
				_resume()
				while _t < until:
					await get_tree().physics_frame
				_pause()
			_resume()
		while _t < part.seconds:
			await get_tree().physics_frame
		results.parts[part.name] = _stop()
	var f := FileAccess.open(out.path_join("route.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "\t"))
	f.close()
	get_tree().quit()


var _travel_s := []
var _at := Vector2.ZERO


## Fast travel: the loading screen stays until all is there.
func _travel(to: Vector2) -> float:
	var from := Time.get_ticks_msec()
	city.ready_ = false
	city.hurry = true
	_at = to
	city.eyes[0] = to
	city.speeds[0] = Vector2.ZERO
	for i in 14:
		await get_tree().process_frame
	while not city.settled():
		await get_tree().process_frame
	city.hurry = false
	for i in 10:
		await get_tree().physics_frame
	city.ready_ = true
	return (Time.get_ticks_msec() - from) * .001


func _start_part(part: Dictionary) -> void:
	_part = part
	_t = 0.0
	_way.clear()
	for q in part.path:
		_way.append(Vector2(q[0], q[1]))
	if part.get("round", false):
		_way.append(_way[0])
	_pause()
	if _way[0].distance_to(_at) > 1:
		await _travel(_way[0])
	for k in EVERY + ["stream_ms"]:
		_data[k] = PackedFloat32Array()
	city.late.clear()
	city.read_bytes = 0
	city.longest.clear()
	_items = [0, 0, 0, 0]
	_travel_s = []
	_y = _floor(_way[0], 200.0)
	var ahead := place(1.0) - _way[0]
	_look = atan2(-ahead.x, -ahead.y)
	if part.get("do", "") != "jump":
		_resume()


func _resume() -> void:
	_last = 0
	set_physics_process(true)
	set_process(true)


func _pause() -> void:
	set_physics_process(false)
	set_process(false)


func _floor(at: Vector2, from: float) -> float:
	var top := Vector3(at.x, from, at.y)
	var q := PhysicsRayQueryParameters3D.create(top, top - Vector3(0, from + 100, 0))
	var hit := city.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit else 0.0


func _physics_process(dt: float) -> void:
	_t += dt
	var speed: float = _part.speed
	var what: String = _part.get("do", "")
	var here := _at if what == "jump" else place(_t * speed)
	var ahead := place(_t * speed + maxf(speed, 1.0) * .4) - here
	if speed == 0:
		ahead = Vector2.from_angle(_t * .3)
	_at = here
	city.eyes[0] = here
	city.speeds[0] = ahead.normalized() * speed
	_y = lerpf(_y, _floor(here, _y + 3.0), minf(1, TICK * 10))
	if ahead.length() > .05:
		_look = lerp_angle(_look, atan2(-ahead.x, -ahead.y), TICK * 4)
	var back := Vector3(sin(_look), 0, cos(_look))
	cam.position = Vector3(here.x, _y + 3.0, here.y) + back * 5.5
	cam.rotation = Vector3(-.14, _look, 0)
	if what == "view":
		cam.position.y += 25


func _process(dt: float) -> void:
	super(dt)
	while _data.stream_ms.size() < _data.interval_ms.size():
		_data.stream_ms.append(city.stream_ms)
	_count_t += 1
	if _count_t % 60 == 0:
		var c := city.counts()
		_items = [maxi(_items[0], c.items), maxi(_items[1], c.single), maxi(_items[2], c.chunks), maxi(_items[3], c.live)]
	if _shot >= 0 and _t >= _shot:
		_shot = -1
		_save_shot()


func _save_shot() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("%s.png" % _part.name))


func _stop() -> Dictionary:
	_pause()
	var r := summary(_data)
	var s: PackedFloat32Array = _data.stream_ms.duplicate()
	s.sort()
	r.seconds = _part.seconds
	r.stream_p99_ms = snappedf(s[clampi(ceili(s.size() * .99) - 1, 0, s.size() - 1)], .001)
	r.stream_max_ms = snappedf(s[-1], .001)
	r.over_per_minute = r.over_budget * 60.0 / _part.seconds
	r.late = city.late.size()
	r.items_live = _items[0]
	r.items_single = _items[1]
	r.chunks_near = _items[2]
	r.chunks_live = _items[3]
	r.read_mb = city.read_bytes / 1e6
	r.travel_s = _travel_s.max() if _travel_s else 0.0
	r.longest_jobs_ms = city.longest.duplicate()
	var over := LIMITS.keys().filter(func(k): return r[k] > LIMITS[k])
	print("STREAM %s frames=%d p50=%.2f p99=%.2f worst=%.2f over=%d gpu_p99=%.2f main_p50=%.2f main_p99=%.2f stream_p99=%.2f stream_max=%.2f late=%d items=%d single=%d chunks=%d/%d draw=%d prims=%dk rss=%dMB video=%dMB read=%.0fMB travel=%.1fs over_limit=%s" % [_part.name,
		r.frames, r.p50_ms, r.p99_ms, r.worst_ms, r.over_budget, r.gpu_p99_ms, r.main_p50_ms, r.main_p99_ms, r.stream_p99_ms, r.stream_max_ms, r.late, r.items_live, r.items_single, r.chunks_live, r.chunks_near,
		r.draw_max, r.prims_max / 1000, r.rss_max_kib / 1024, r.video_max_kib / 1024, r.read_mb, r.travel_s, ",".join(over)])
	return r
