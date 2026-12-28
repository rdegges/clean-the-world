extends Node
## Scripted runs for screenshots, videos and playtests. Never active in normal play.
##   tools/direct <out_dir> <city> <step> <step> ...
## Steps:  clear:0.5        remove trash (easiest districts first) until this share is gone, then heal at once
##         at:x,z,yaw,pitch move the player (degrees). Add ,d to set camera distance; 0 = first person
##         cam:x,y,z,yaw,pitch[,fov]   free camera      free     back to the player camera
##         shot:name        save a PNG                  wait:s   let the game run
##         play:s           the autopilot cleans, hauls and buys upgrades
##         walk:s  punch:s  slam  wave  buy:id*n  watts:n  cores:n  tree:id  hud:0/1  ui:pause  stats  quit is implied

var main: Node
var out := ""
var _hold := {}
var _auto := false
var _target := -1
var _t := 0.0
var _buy_t := 0.0
var _stuck := 0.0
var _miss := 0.0
var _smash := 0.0
var _drift := Vector3.ZERO
var _last_hp := 0.0
var _side := 0.0
var _frames: Array[float] = []
var log_ := []


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = -10
	Game.save_enabled = false
	var a := OS.get_cmdline_user_args()
	var i := a.find("--dev")
	out = a[i + 1]
	Game.new_game()
	Game.tutorial = 99
	await get_tree().process_frame
	Game.third_person = true
	await main.start(a[i + 2])
	main.hud._cards.clear()
	main.hud._card = {}
	main.hud._fade = 0
	for s in a.slice(i + 3):
		var p := s.split(":", true, 1)
		await _step(p[0], p[1] if p.size() > 1 else "")
	get_tree().quit()


func _process(dt: float) -> void:
	_t += dt
	_frames.append(dt)
	if _auto and main.player and not main.player.dead:
		_autopilot(dt)


func _press(a: String, on: bool) -> void:
	if _hold.get(a, false) == on:
		return
	_hold[a] = on
	if on:
		Input.action_press(a)
	else:
		Input.action_release(a)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true).timeout


func _step(k: String, v: String) -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	match k:
		"clear":
			var goal := float(v)
			for z in w.def.zones.size():
				for i in w.trash.count:
					if w.trash.progress() >= goal:
						break
					if w.trash.alive[i] and w.trash.zone[i] == z:
						w.trash._remove(i)
				if w.trash.zone_progress(z) >= .99:
					w.trash.zone_mass[z] = 0
					Game.restore_zone(w.key, z)
			main.hud._cards.clear()
			main.hud._card = {}
			main.hud._toasts.clear()
			main.hud._flash = 0
			for q in 160:
				w.trash._process(.05)
			w._warm_heal()
			w._apply_air(true)
			await _wait(.4)
		"at":
			var n := v.split_floats(",")
			p.spawn_at(Vector3(n[0], 0, n[1]), deg_to_rad(n[2]))
			p.cam.pitch = deg_to_rad(n[3])
			if n.size() > 4:
				Game.third_person = n[4] > 0
				p.cam.blend = 1.0 if n[4] > 0 else 0.0
				p.cam.dist = n[4] if n[4] > 0 else 4.6
				p.cam._shown = p.cam.dist
			p.cam.override = false
			await _wait(.6)
		"cam":
			var n := v.split_floats(",")
			p.cam.override = true
			p.rig.set_first_person(false)
			p.cam.cam.global_position = Vector3(n[0], n[1], n[2])
			p.cam.cam.rotation_degrees = Vector3(n[4], n[3], 0)
			p.cam.cam.fov = n[5] if n.size() > 5 else 60.0
			await _wait(.4)
		"free":
			p.cam.override = false
		"shot":
			for q in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, v])
		"wait":
			await _wait(float(v))
		"walk":
			_press("move_forward", true)
			await _wait(float(v))
			_press("move_forward", false)
		"punch":
			_press("punch", true)
			await _wait(float(v))
			_press("punch", false)
		"slam":
			_press("slam", true)
			await _wait(1.0)
			_press("slam", false)
			await _wait(.25)
		"wave":
			p._do_wave()
			await _wait(.4)
		"play":
			_auto = true
			await _wait(float(v))
			_auto = false
			for a in _hold:
				_press(a, false)
		"buy":
			var q := v.split("*")
			for r in int(q[1]) if q.size() > 1 else 1:
				Game.skills[q[0]] = mini(Game.rank(q[0]) + 1, Data.SKILLS[q[0]][3])
			Game.recompute()
			p.battery = Game.stat.battery
		"watts": Game.add_watts(float(v))
		"cores": Game.add_cores(int(v))
		"time": Engine.time_scale = float(v)
		"tree":
			main.tree.cur = v if v != "" else "d_pow"
			get_tree().paused = true
			main.tree.open()
			await _wait(.5)
		"ui":
			if v == "":
				main.menus.close_all()
				get_tree().paused = false
				main.tree.visible = false
				main.state = "play"
				main.hud.visible = true
				p.cam.override = false
			else:
				if v == "title":
					main.state = "title"
					main.hud.visible = false
					p.cam.override = true
					p.rig.set_first_person(false)
				get_tree().paused = v != "title"
				main.menus.open(v, true)
			await _wait(.5)
		"quality":
			Game.settings.quality = int(v)
			main.menus.apply_video()
			await _wait(1.0)
		"scale": get_viewport().scaling_3d_scale = float(v)
		"sunshadow": w._sun.shadow_enabled = v == "1"
		"hide":
			for c in w.get_children():
				if c.name.to_lower().contains(v) or c.get_class().to_lower() == v:
					c.visible = false
		"idle":   # stop every script's _process under the main scene, to time the renderer alone
			for c in main.find_children("*", "", true, false):
				if c != self and c.get_script():
					c.set_process(false)
					c.set_physics_process(false)
		"where":
			var tg := w.trash.center(_target) if _target >= 0 else Vector3.ZERO
			print("WHERE pos=%s vel=%s battery=%.0f/%.0f carried=%.1f/%.1f near_base=%s watts=%.0f target=%s at %s dist=%.1f skills=%s" % [p.position, p.velocity, p.battery, Game.stat.battery, p.carried, p.capacity(), p.near_base, Game.watts,
				w.trash.type[_target] if _target >= 0 else -1, tg, p.position.distance_to(tg), Game.skills])
		"touching":
			print("WHERE locked=%s dead=%s hold=%s stuck=%.1f yaw=%.2f input=%s slope=%.2f" % [p.locked(), p.dead, _hold, _stuck, p.cam.yaw, Input.get_vector("move_left", "move_right", "move_forward", "move_back"), p._slope])
			for i in w.trash.near(p.position, 1.2):
				print("WHERE item %s at %s rad %.2f hgt %.2f d %.2f" % [Data.trash[w.trash.type[i]].id, w.trash.pos[i], w.trash.rad[i], w.trash.hgt[i], Vector2(p.position.x - w.trash.pos[i].x, p.position.z - w.trash.pos[i].z).length()])
			print("WHERE push=%s slides=%d %s" % [w.trash.collide(p.position, .45, .55), p.get_slide_collision_count(), p.get_last_slide_collision().get_collider() if p.get_slide_collision_count() else null])
		"floaters":   # items whose bottom is far above whatever holds them up
			var n := 0
			for i in w.trash.count:
				if w.trash.alive[i]:
					var top := w.trash.floor_height(w.trash.pos[i].x, w.trash.pos[i].z)
					for j in w.trash.near(w.trash.pos[i], 1.0):
						var q := w.trash.pos[j]
						if j != i and q.y < w.trash.pos[i].y and Vector2(q.x - w.trash.pos[i].x, q.z - w.trash.pos[i].z).length() < w.trash.rad[j] * .75 + w.trash.rad[i] * .25:
							top = maxf(top, q.y + w.trash.hgt[j])
					if w.trash.pos[i].y - top > .5:
						n += 1
						if n < 8:
							print("WHERE floating %.1f m: %s at %s rad %.2f" % [w.trash.pos[i].y - top, Data.trash[w.trash.type[i]].id, w.trash.pos[i], w.trash.rad[i]])
			print("WHERE floaters=%d of %d" % [n, w.trash.alive_total])
		"cpu":   # milliseconds per call of each script's _process
			for c in [main] + main.find_children("*", "", true, false):
				if c != self and c.get_script() and c.has_method("_process"):
					var t0 := Time.get_ticks_usec()
					for q in 30:
						c._process(.016)
					var ms := (Time.get_ticks_usec() - t0) / 30000.0
					if ms > .03:
						print("CPU %.2f ms %s %s" % [ms, c.get_script().resource_path.get_file(), c.name])
		"env": w._env.set(v.split("=")[0], str_to_var(v.split("=")[1]))
		"hud": main.hud.bare = v == "0"
		"stats":
			var vp := get_viewport().get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(vp, true)
			_frames = []
			await _wait(3.0)
			_frames.sort()
			var s := 0.0
			for f in _frames:
				s += f
			print("STATS gpu_ms=%.1f cpu_render_ms=%.1f %s fps=%.1f p95=%.1fms draw=%d prims=%dk trash=%d heal=%.3f progress=%.3f watts=%s total=%s broken=%d proc=%.2fms phys=%.2fms gpu=%s" % [RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp), v, _frames.size() / s, _frames[int(_frames.size() * .95)] * 1000,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				w.trash.alive_total, w.heal, w.trash.progress(), Game.fmt(Game.watts), Game.fmt(Game.total_watts), Game.broken_total,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000, RenderingServer.get_video_adapter_name()])


## A competent but not perfect player: nearest trash, unload when full, buy the cheapest upgrade.
func _autopilot(dt: float) -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	_buy_t -= dt
	if _buy_t <= 0:
		_buy_t = 2.0
		var best := ""
		for id in Data.SKILLS:
			if Game.locked_reason(id) == "" and (best == "" or Game.cost(id) < Game.cost(best)):
				best = id
		if best != "" and Game.buy(best):
			Sfx.play("upgrade", -6)
	var goal: Vector3
	var attack := false
	if p.carried >= p.capacity() * .95 or p.battery < Game.stat.battery * .25 or (p.near_base and (p.carried > 0 or p.battery < Game.stat.battery * .9)):
		goal = w.reclaimer.position + w.reclaimer.basis * Vector3(-.6, 0, -3.2)
	else:
		if _target < 0 or w.trash.alive[_target] == 0:
			_target = -1
			var bs := INF
			for r in [5.0, 12.0, 30.0, 80.0]:
				for i in w.trash.near(p.position, r):
					var s: float = p.position.distance_to(w.trash.pos[i]) + w.trash.hp[i] / Game.stat.power * .12
					if s < bs:
						bs = s
						_target = i
				if _target >= 0:
					break
		if _target < 0:
			return
		goal = w.trash.center(_target)
		attack = p.chest().distance_to(goal) < Game.stat.reach * .8 + w.trash.rad[_target]
	var d := goal - p.position
	var want := atan2(-d.x, -d.z)
	p.cam.yaw += angle_difference(p.cam.yaw, want) * minf(1, dt * 5)
	var pit := clampf(atan2(goal.y - p.position.y - 1.6, maxf(1, Vector2(d.x, d.z).length())), -.9, .3)
	p.cam.pitch = lerpf(p.cam.pitch, pit * .75 - .05, minf(1, dt * 4))
	if attack:   # aim along the camera ray, like a player with a crosshair
		var a := goal - p.cam.cam.global_position
		p.cam.yaw += angle_difference(p.cam.yaw, atan2(-a.x, -a.z)) * minf(1, dt * 6)
		p.cam.pitch = lerpf(p.cam.pitch, clampf(atan2(a.y, Vector2(a.x, a.z).length()), -1.2, .5), minf(1, dt * 8))
	_press("move_forward", not attack and absf(angle_difference(p.cam.yaw, want)) < .8)
	if attack:
		_miss = _miss + dt if is_equal_approx(w.trash.hp[_target], _last_hp) else 0.0
		_last_hp = w.trash.hp[_target]
		if _miss > 5:
			var got := w.trash.pick(p.cam.cam.global_position, -p.cam.cam.global_basis.z, p.chest(), Game.stat.reach)
			print("MISS wanted %s d=%.2f rad=%.2f reach=%.2f got %s battery=%.0f" % [Data.trash[w.trash.type[_target]].id, p.chest().distance_to(goal), w.trash.rad[_target], Game.stat.reach, Data.trash[w.trash.type[got]].id if got >= 0 else "nothing", p.battery])
			_miss = 0
			_side = 1.0
			_target = -1
			return
	# Sidestep whatever blocks the way.
	_drift = _drift.lerp(p.position, minf(1, dt * 1.5))
	_stuck = _stuck + dt if not attack and _smash <= 0 and _drift.distance_to(p.position) < .3 else 0.0
	_smash -= dt
	if _stuck > .6:
		_stuck = 0
		_side = 1.2
		_smash = 4.0
	_side -= dt
	_press("move_right", _side > 0)
	_press("punch", attack or _smash > 0)
	_press("sprint", not attack and d.length() > 14)
