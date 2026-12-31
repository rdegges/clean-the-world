class_name BenchRoute
extends Node
## Replays the same way through a city in every build, and measures each frame. See docs/STEAM_MACHINE.md.
## The way follows the physics clock and not an autopilot, so two builds draw the same views. tools/direct <out> <city> ultra1080 route

const EVERY := ["interval_ms", "gpu_ms", "main_ms", "draw", "prims", "rss_kib", "video_kib"]
const TICK := 1.0 / 60

## What one part does: "path" as [x, z] points, walked at "speed" m/s, there and back until "seconds" are over. "round" starts again at the
## first point instead. "do": push = break all in the way, heap = break what is near in waves, jump = one point after the other, view = "cam" turns slowly.
## The streamed Portland has its own parts, along its streets: CityStream.route. There "do" can also be burst = break "rate" pieces each second within "reach".
const PARTS := {
	"portland": [
		{"name": "walk", "seconds": 60.0, "speed": 4.3, "path": [[39, -70], [39, 88], [-3, 88], [-3, -90]]},
		{"name": "heap", "seconds": 30.0, "speed": 0.0, "path": [[-44, 24], [-44, 0]], "do": "heap"},
		{"name": "drive", "seconds": 60.0, "speed": 25.0, "path": [[39, -92], [39, 92], [-3, 92], [-48, 92], [-48, -92]], "round": true},
		{"name": "turn", "seconds": 20.0, "speed": 25.0, "path": [[-3, 92], [-3, -92]]},
		{"name": "push", "seconds": 30.0, "speed": 8.0, "path": [[-48, 92], [-48, -92], [-3, -92], [-3, 92]], "do": "push"},
		{"name": "jumps", "seconds": 20.0, "speed": 0.0, "path": [[24, -14], [20, 62], [-44, 12], [20, -76]], "do": "jump"},
		{"name": "view", "seconds": 20.0, "speed": 0.0, "path": [[18, 8]], "do": "view", "cam": [20, 45, 100, -12]},
		{"name": "loops", "seconds": 300.0, "speed": 25.0, "path": [[39, -92], [39, 92], [-3, 92], [-48, 92], [-48, -92]], "round": true},
	]}

var main: Node
var out := ""

var _part := {}
var _t := 0.0
var _way := PackedVector2Array()
var _data := {}                  ## name in EVERY -> one value for each frame
var _last := 0
var _busy := 0                   ## nanoseconds of the main thread so far
var _hits := PackedInt32Array()
var _broken := 0
var _y := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_physics_priority = 100      # after the player, whose place it sets
	set_physics_process(false)
	set_process(false)


## All parts, or only those named.
func run(only := []) -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	Game.third_person = true
	seed(1)
	var results := {"city": w.key, "version": ProjectSettings.get_setting("application/config/version"), "gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_video_adapter_api_version(), "size": [get_viewport().size.x, get_viewport().size.y], "items": w.trash.count, "parts": {}}
	for part in (w as MetroWorld).stream.route if w is MetroWorld else PARTS[w.key]:
		if not only.is_empty() and not part.name in only:
			continue
		if w is MetroWorld:      # the ground where a part begins is there before the clock starts
			p.spawn_at(Vector3(part.path[0][0], 0, part.path[0][1]), 0)
			await w.arrive(p, p.position)
		_start(part)
		while _t < part.seconds:
			await get_tree().physics_frame
		results.parts[part.name] = _stop()
	p.cam.override = false
	var f := FileAccess.open(out.path_join("route.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "\t"))


func _start(part: Dictionary) -> void:
	_part = part
	_t = 0.0
	_way.clear()
	for q in part.path:
		_way.append(Vector2(q[0], q[1]))
	if part.get("round", false):
		_way.append(_way[0])
	for k in EVERY:
		_data[k] = PackedFloat32Array()
	_broken = Game.broken_total
	_hits.clear()
	var p: Player = main.player
	var from := place(0.0)
	p.cam.override = false
	p.spawn_at(Vector3(from.x, 0, from.y), 0)
	_y = p.position.y
	if part.get("do", "") == "heap":
		_hits = main.world.trash.near(p.position, 30.0)
		_hits.sort()
	_last = 0
	_physics_process(0.0)
	set_physics_process(true)
	set_process(true)


## The place after so many metres: there and back, or round and round.
func place(at: float) -> Vector2:
	var sum := 0.0
	for i in _way.size() - 1:
		sum += _way[i].distance_to(_way[i + 1])
	if sum <= 0:
		return _way[0]
	at = fmod(at, sum) if _part.get("round", false) else pingpong(at, sum)
	for i in _way.size() - 1:
		var d := _way[i].distance_to(_way[i + 1])
		if at <= d:
			return _way[i].lerp(_way[i + 1], at / d)
		at -= d
	return _way[-1]


func _physics_process(dt: float) -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	_t += dt
	var speed: float = _part.speed
	var here := place(_t * speed)
	var ahead := place(_t * speed + maxf(speed, 1.0) * .4)
	var what: String = _part.get("do", "")
	if what == "jump":
		here = _way[mini(int(_t / _part.seconds * _way.size()), _way.size() - 1)]
		ahead = here + Vector2.from_angle(_t * .8)
	elif speed == 0:
		ahead = _way[-1] if _way.size() > 1 else here + Vector2(0, -1)
	var to := ahead - here
	var floor_y: float = w.trash.floor_height(here.x, here.y)
	_y = floor_y if what == "jump" or absf(floor_y - _y) > 6 else lerpf(_y, floor_y, minf(1, TICK * 10))
	p.position = Vector3(here.x, _y, here.y)
	p.velocity = Vector3(to.x, 0, to.y).normalized() * speed
	p.battery = Game.stat.battery
	if to.length() > .05:
		p.cam.yaw = lerp_angle(p.cam.yaw, atan2(-to.x, -to.y), 1.0 if dt == 0 or what == "jump" else TICK * 4)
	p.cam.pitch = -.12
	if what == "push":
		for i in w.trash.near(p.position, 2.6):
			w.trash.damage(i, 1e6, p.position, p)
	elif what == "heap" and fmod(_t, .7) < dt and _t < _part.seconds - 5:
		var n := 0
		while not _hits.is_empty() and n < 12:
			var i := _hits[-1]
			_hits.remove_at(_hits.size() - 1)
			if w.trash.alive[i] and w.trash.damage(i, 1e6, p.position, p):
				n += 1
	elif what == "burst" and _t < _part.seconds - 5:
		var most := int(_t * _part.rate) - int((_t - dt) * _part.rate)
		for i in w.trash.near(p.position, _part.reach):
			if most <= 0:
				break
			if w.trash.alive[i] and w.trash.damage(i, 1e6, p.position, p):
				most -= 1
	elif what == "view":
		var c: Array = _part.get("cam", [here.x, floor_y + 40.0, here.y, -12.0])
		p.cam.override = true
		p.rig.set_first_person(false)
		p.cam.cam.global_position = Vector3(c[0], c[1], c[2])
		p.cam.cam.rotation_degrees = Vector3(c[3], _t / _part.seconds * 180.0, 0)


func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	var busy := _main_thread()
	if _last:
		var vp := get_viewport().get_viewport_rid()
		_data.interval_ms.append((now - _last) * .001)
		_data.gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		_data.main_ms.append((busy - _busy) * .000001)
		_data.draw.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_data.prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		_data.rss_kib.append(_status_kib("VmRSS:") if _data.rss_kib.size() % 60 == 0 else _data.rss_kib[-1])
		_data.video_kib.append(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1024)
	_last = Time.get_ticks_usec()
	_busy = busy


## Time that the main thread really ran, in nanoseconds. Waiting for the GPU does not count.
static func _main_thread() -> int:
	var f := FileAccess.open("/proc/self/schedstat", FileAccess.READ)
	return f.get_line().get_slice(" ", 0).to_int() if f else 0


static func _status_kib(key: String) -> int:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	while f and not f.eof_reached():
		var line := f.get_line()
		if line.begins_with(key):
			return line.trim_prefix(key).strip_edges().to_int()
	return 0


func _stop() -> Dictionary:
	set_physics_process(false)
	set_process(false)
	var r := summary(_data)
	r.broken = Game.broken_total - _broken
	r.seconds = _part.seconds
	print("ROUTE %s frames=%d p50=%.2f p99=%.2f p999=%.2f worst=%.2f over=%d gpu_p99=%.2f main_p99=%.2f draw=%d prims=%dk rss=%dMB video=%dMB broken=%d" % [_part.name,
		r.frames, r.p50_ms, r.p99_ms, r.p999_ms, r.worst_ms, r.over_budget, r.gpu_p99_ms, r.main_p99_ms, r.draw_max, r.prims_max / 1000, r.rss_max_kib / 1024, r.video_max_kib / 1024, r.broken])
	return r


## The numbers for a result, from the values of each frame.
static func summary(d: Dictionary) -> Dictionary:
	var n: int = d.interval_ms.size()
	var r := {"frames": n}
	for k in [["", "interval_ms"], ["gpu_", "gpu_ms"], ["main_", "main_ms"]]:
		var v: PackedFloat32Array = d[k[1]].duplicate()
		v.sort()
		for q in [["p50", .5], ["p99", .99], ["p999", .999]]:
			r[k[0] + q[0] + "_ms"] = snappedf(v[clampi(ceili(n * q[1]) - 1, 0, n - 1)], .001)
		r[k[0] + "worst_ms"] = snappedf(v[-1], .001)
	var over := 0
	for x in d.interval_ms:
		over += int(x > 1000.0 / 60)
	r.over_budget = over
	for k in ["draw", "prims", "rss_kib", "video_kib"]:
		var most := 0.0
		for x in d[k]:
			most = maxf(most, x)
		r[{"draw": "draw_max", "prims": "prims_max", "rss_kib": "rss_max_kib", "video_kib": "video_max_kib"}[k]] = int(most)
	r.rss_growth_kib = int(d.rss_kib[-1] - d.rss_kib[0])
	return r
