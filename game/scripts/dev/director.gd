extends Node
## Scripted runs for screenshots, videos and playtests. Never active in normal play.
##   tools/direct <out_dir> <city> <step> <step> ...
## Steps:  clear:0.5        remove trash (easiest districts first) until this share is gone, then heal at once
##         at:x,z,yaw,pitch move the player (degrees). Add ,d to set camera distance; 0 = first person
##         cam:x,y,z,yaw,pitch[,fov]   free camera      free     back to the player camera
##         shot:name        save a PNG                  wait:s   let the game run
##         play:s           the autopilot cleans, hauls and buys upgrades
##         tiers:arms,body,hopper[,x_sledge+x_garden_3]   bots:tier[,count]   look:yaw,pitch  pan:yaw,pitch,s
##         launch as first step: start on the title screen, as with a saved game.  tap:action   press and release
##         coop anywhere: split screen, the steps drive player 1.  p2:x,z,yaw,pitch[,d]   places player 2
##         item:van_wreck,1   stand in front of trash of one kind   aim   look at it   stat:name,value
##         capsule:n[,away]   stand this far from time capsule n (id), looking at it.  capsules   list them
##         part:zone,share,x,z  clear one district around a point, up to a share of it, without its milestones
##         school_clear   break trash within 7 m of the school switch
##         machine:id   as if this machine of the compound was built   deliver:units   mixed scrap for the sorting line   blocks:id,n   this machine has made n blocks
##         away:hours       close the game for so long, then Continue on the title screen
##         tap:action       press and release a button, as the player would (tap:map, tap:ui_cancel)
##         hold:action,s    press, keep it down and release
##         stick:x,y,s   push the look stick (-1..1)
##         route[:part,part]   replay the way of tools/benchmark route and measure it
##         litter:n,dist[,yaw off]   put the reticle on the n-th small thing from dist m away, with nothing else in reach
##         act:name   HOD-7 does this now, as if idle (IdleActs.ACTS)
##         walk:s  punch:s  slam  wave  buy:id*n  watts:n  cores:n  chips:n  os:tier  tree:id[,2]  install:id  fits:yaw,share  hud:0/1  pad:0/1  ui:pause  bright:1.5  stats  quit is implied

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
var _skip := {}
var _same := 0.0
var _was_t := -1
var _deaths := 0
var _drift := Vector3.ZERO
var _last_hp := 0.0
var _side := 0.0
var _frames := PackedFloat64Array()
var _samples := 0
var _memory := PackedInt64Array()
var _rss := PackedInt64Array()
var _objects := PackedInt64Array()
var _statm: FileAccess
var _page_kib := 0
var _peak_awake := 0
var _peak_shards := 0
var _models := PackedInt32Array()
var _last_frame_us := 0
var _timing := false
var log_ := []
var _spots := []


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = -10
	# Keep the profiler from growing its own arrays during a sample.
	for buffer in [_frames, _memory, _rss, _objects, _models]:
		buffer.resize(8192)
	if OS.get_name() == "Linux" and FileAccess.file_exists("/proc/self/smaps"):
		var maps := FileAccess.open("/proc/self/smaps", FileAccess.READ)
		if maps:
			for i in 8:
				var line := maps.get_line()
				if line.begins_with("KernelPageSize:"):
					_page_kib = line.to_int()
					break
		if _page_kib > 0:
			_statm = FileAccess.open("/proc/self/statm", FileAccess.READ)
	Game.save_enabled = false
	var a := OS.get_cmdline_user_args()
	var i := a.find("--dev")
	out = a[i + 1]
	if a.has("ultra1080"):
		# Configure the renderer before the city creates its shadow and foliage batches.
		Game.settings = Game.DEFAULT_SETTINGS.duplicate()
		Game.settings.quality = 3
		Game.settings.taa = true
		Game.settings.vsync = false
		main.menus.apply_video()
	if a.has("lightingcheck"):
		seed(247)
	Game.new_game()
	Game.tutorial = 99
	await get_tree().process_frame
	Game.third_person = true
	if a.has("coop"):
		Controls.seat_players([0, 1])
	if a.has("launch"):
		Game.has_save = true
		await main.to_title()
	else:
		await main.start(a[i + 2])
		if "loading" in main:
			main.loading.hide()
	for h in main._huds():
		h._cards.clear()
		h._card = {}
		h._fade = 0
	for s in a.slice(i + 3):
		var p := s.split(":", true, 1)
		await _step(p[0], p[1] if p.size() > 1 else "")
	Game.quit_game()


func _process(dt: float) -> void:
	_t += dt
	if _timing:
		var now := Time.get_ticks_usec()
		if _last_frame_us:
			if _samples == _frames.size():
				push_error("Benchmark sample buffer exhausted")
				Game.quit_game(2)
				return
			_frames[_samples] = (now - _last_frame_us) * .000001
			var heap := OS.get_static_memory_usage()
			_memory[_samples] = heap if heap > 0 else -1
			_objects[_samples] = int(Performance.get_monitor(Performance.OBJECT_COUNT))
			_rss[_samples] = _resident_kib()
			var w: CityWorld = main.world
			_models[_samples] = w.bundles.visual_allocations
			_peak_awake = maxi(_peak_awake, w.trash.bodies.awake())
			_peak_shards = maxi(_peak_shards, w.shards._live.size())
			_samples += 1
		_last_frame_us = now
	if _auto and main.player and not main.player.dead:
		_autopilot(dt)


# Read the resident page count without splitting strings in the timed loop.
func _resident_kib() -> int:
	if not _statm:
		return -1
	# Force a fresh procfs read instead of rewinding within stdio's cached page.
	_statm.seek(65536)
	_statm.seek(0)
	var pages := 0
	var resident := false
	for i in 64:
		var ch := _statm.get_8()
		if ch == 32:
			if resident:
				return pages * _page_kib
			resident = true
		elif ch < 48 or ch > 57:
			break
		elif resident:
			pages = pages * 10 + ch - 48
	return -1


func _report_memory(scene: String) -> void:
	# Net deltas between frames cannot see allocations freed within the same frame.
	var peak := _memory[0]
	var rss_peak := _rss[0]
	var growth := 0
	var rss_growth := 0
	var object_growth := 0
	var model_growth := 0
	var worst := 0
	var log_file := FileAccess.open(out.path_join("frames.csv"), FileAccess.READ_WRITE)
	if log_file:
		log_file.seek_end()
	for i in _samples:
		peak = maxi(peak, _memory[i])
		rss_peak = maxi(rss_peak, _rss[i])
		if _frames[i] > _frames[worst]:
			worst = i
		if i > 0:
			growth = maxi(growth, _memory[i] - _memory[i - 1])
			rss_growth = maxi(rss_growth, _rss[i] - _rss[i - 1])
			model_growth = maxi(model_growth, _models[i] - _models[i - 1])
			object_growth = maxi(object_growth, _objects[i] - _objects[i - 1])
		if log_file:
			log_file.store_line("%s,%d,%.3f,%d,%d,%d,%d" % [scene, i, _frames[i] * 1000, _memory[i], _rss[i], _objects[i], _models[i]])
	print("MEMORY %s heap_peak_bytes=%d heap_max_rise_bytes=%d rss_peak_kib=%d rss_max_rise_kib=%d max_object_rise=%d max_new_models=%d worst_frame=%d awake_peak=%d shard_peak=%d" % [
		scene, peak, growth if peak >= 0 else -1, rss_peak, rss_growth if rss_peak >= 0 else -1, object_growth, model_growth, worst, _peak_awake, _peak_shards])


func _press(a: String, on: bool) -> void:
	if _hold.get(a, false) == on:
		return
	_hold[a] = on
	a = main.player.seat.act(a)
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
		"outpost":
			var z := int(v.get_slice(",", 0))
			var point := (w as MetroWorld).outpost_point(z)
			var at := Vector3(point.x, w.height_at(point.x, point.y), point.y)
			print("WHERE outpost ", at)
			p.spawn_at(at + Vector3.BACK * float(v.get_slice(",", 1)), 0)
			await w.arrive(p, p.position)
			if v.get_slice(",", 2) == "build":
				(w as MetroWorld).open_outpost(z)
			if v.get_slice(",", 2) == "clear":
				for i in w.trash.near(at, 6):
					w.trash.damage(i, 1e9, at, p)
		"neighborhood":  # clear a local job and use it, for screenshots
			var site: NeighborhoodJob = w.get(v)
			for i in w.trash.near(site.position, 12):
				w.trash.damage(i, 1e9, site.position, p)
			await _wait(1.5)
			if site == w.siding:
				p.hopper[2] += 1
				p.hopper[3] += 1
				p.carried += 2
			for delta in ([Vector3.ZERO] if site == w.bell else PearlSiding.BAYS if site == w.siding else RiverPipe.POINTS):
				p.position = site.position + delta
				if site == w.bell:
					while not w.bell.aligned():
						await get_tree().process_frame
				site.work(p)
			print("WHERE ", site.status())
		"works":
			var city := w as MetroWorld
			for i in 3:
				city.works._install(i)
			city.works.stage = 3
			city.works.call_atlas(p, p.position)
		"landmark":
			var hall: Landmark = (w as MetroWorld).landmarks[v]
			p.spawn_at(hall.position, 0)
			await w.arrive(p, hall.position)
			hall._process(1)
			print("HALL ", hall.position)
			var eye := hall.position + Vector3(5, 7, 28)
			await _step("cam", "%s,%s,%s,10,-4,54" % [eye.x, eye.y, eye.z])
		"ferry":
			var metro := w as MetroWorld
			var dock := metro.open_outpost(0)
			p.spawn_at(dock.position, 0)
			metro.ferry.cross(dock, p, dock.position)
			while metro.ferry.sailing and metro.ferry.elapsed < 3:
				await get_tree().process_frame
		"yard":   # break this many pieces of street trash on the edge of the compound
			var left := int(v)
			for i in w.trash.near(p.position, 36):
				if left <= 0:
					break
				if (w as MetroWorld).fountain.counts(i):
					w.trash.damage(i, 1e9, p.position, p)
					left -= 1
		"clear":
			var goal := float(v)
			for z in w.def.zones.size():
				for i in w.trash.count:
					if w.trash.progress() >= goal:
						break
					if w.trash.alive[i] and w.trash.zone[i] == z:
						w.trash._remove(i)
						if w.trash.has_method("_count"):      # as if it was broken
							w.trash._count(i)
				if w.trash.zone_progress(z) >= .99:
					w.trash.zone_mass[z] = 0
					Game.restore_zone(w.key, z)
			if p.get("flight"):
				p.flight.free()
				p.flight = null
			main.bots.skip_cheer()
			main.hud._cards.clear()
			main.hud._card = {}
			main.hud._toasts.clear()
			main.hud._flash = 0
			for q in 160:
				w.trash._process(.05)
			if "milestones" in w:
				w.get("milestones").skip()
			w._warm_heal()
			w._apply_air(true)
			await _wait(.4)
		"part":
			var n := v.split_floats(",")
			var ids := []
			for i in w.trash.count:
				if w.trash.alive[i] and w.trash.zone[i] == int(n[0]):
					ids.append(i)
			ids.sort_custom(func(a, b): return w.trash.home[a].distance_squared_to(Vector2(n[2], n[3])) < w.trash.home[b].distance_squared_to(Vector2(n[2], n[3])))
			for i in ids:
				if w.trash.zone_progress(int(n[0])) >= n[1]:
					break
				w.trash._remove(i)
			if "milestones" in w:
				w.get("milestones").skip()
			w._warm_heal()
			print("WHERE district %d at %.4f of %.0f units" % [int(n[0]), w.trash.zone_progress(int(n[0])), w.trash.zone_mass0[int(n[0])]])
		"coop", "launch": pass
		"tap":      # as a real event, so that menus get it too
			for on in [true, false]:
				var e := InputEventAction.new()
				e.action = p.seat.act(v) if p and not v.begins_with("ui_") else v
				e.pressed = on
				Input.parse_input_event(e)
				await _wait(.1)
		"key":      # action,0/1: keep a button down while the next steps run, for a tap in the middle of a walk
			_press(v.get_slice(",", 0), v.get_slice(",", 1) == "1")
		"restore":   # zone: the streamed city restores this district now
			var t: TrashField = w.trash
			t.zone_mass[int(v)] = 0.0
		"almost":   # zone,x,z[,yaw]: clear a district down to its last piece, stand in front of a crate near x,z. Then punch: it restores
			var n := v.split_floats(",")
			_almost(int(n[0]), Vector2(n[1], n[2]), deg_to_rad(n[3]) if n.size() > 3 else 0.0)
			await _wait(.6)
		"hold":   # action[*strength][+action...],seconds: hold:move_right*.5+photo_up,2
			var n := v.split(",")
			for on in [true, false]:
				for a in n[0].split("+"):
					var e := InputEventAction.new()
					e.action = a.get_slice("*", 0)
					e.pressed = on
					e.strength = (float(a.get_slice("*", 1)) if "*" in a else 1.0) if on else 0.0
					Input.parse_input_event(e)
				await _wait(float(n[1]) if on else .1)
		"pick":   # text: press the button with this text in the open menu
			var b: Array = main.menus.find_children("*", "Button", true, false).filter(func(q): return q.text == v)
			if b.is_empty():
				push_error("No button: " + v)
			else:
				b[0].grab_focus()
				await _wait(.5)
				b[0].pressed.emit()
			await _wait(.4)
		"at", "p2":
			var n := v.split_floats(",")
			if k == "p2":
				p = main.players[1]
			p.spawn_at(Vector3(n[0], 0, n[1]), deg_to_rad(n[2]))
			p.cam.pitch = deg_to_rad(n[3])
			if n.size() > 4:
				p.cam.third = n[4] > 0
				p.cam.tight = false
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
		"glide":   # x,y,z,yaw,pitch,fov, then the same six for the end, then seconds
			var n := v.split_floats(",")
			p.cam.override = true
			p.rig.set_first_person(false)
			var t := 0.0
			while t < n[12]:
				var f := smoothstep(0.0, 1.0, t / n[12])
				var c := p.cam.cam
				c.global_position = Vector3(n[0], n[1], n[2]).lerp(Vector3(n[6], n[7], n[8]), f)
				c.rotation_degrees = Vector3(lerpf(n[4], n[10], f), lerpf(n[3], n[9], f), 0)
				c.fov = lerpf(n[5], n[11], f)
				await get_tree().process_frame
				t += get_process_delta_time()
		"melt": _melt(v.split_floats(","))   # x,z,seconds: clears the whole city outwards from a point, does not wait
		"newgame":   # New game, as from the title screen, with its opening. Waits until play begins
			Game.tutorial = 0
			main.menus.play_new.emit()
			await get_tree().process_frame
			while main.state != "play" or main._busy:
				await get_tree().process_frame
		"away":   # hours: as if the game was closed this long. Goes to the title screen and presses Continue there
			Game.city_state(w.key).heal = w.heal      # else it counts only after the next sweep of the land
			Game.has_save = true
			Game.gather_away(float(v) * 3600)
			await main.to_title()
			await _wait(4)
			main.menus.play_continue.emit()
			await get_tree().process_frame
			while main.state != "play" or main._busy:
				await get_tree().process_frame
		"view": Game.third_person = v == "3"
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
		"beat":   # seconds: tap punch each time an armful lands or the hopper starts to pour
			var un := p.unloader
			var a: Node3D = null
			var tip := false
			var t := 0.0
			while t < float(v):
				await get_tree().process_frame
				t += get_process_delta_time()
				if un.armful:
					a = un.armful
				var lands: bool = a != null and is_instance_valid(a) and not a.held and (a._t > .9 or a._t < 0)
				var pours: bool = un.mode == Unloader.TIP and un.u > .40 and not tip
				tip = un.mode == Unloader.TIP and (tip or pours)
				if lands or pours:
					a = null
					_press("punch", true)
					await _wait(.07)
					_press("punch", false)
					t += .07
		"pad": Controls.pad = v == "1"
		"route":   # [part,part]: replay the benchmark way through the city, see BenchRoute
			var route := BenchRoute.new()
			route.main = main
			route.out = out
			add_child(route)
			await route.run([] if v == "" else Array(v.split(",")))
			route.queue_free()
		"stick":
			var n := v.split_floats(",")
			var push := {"look_right": n[0], "look_left": -n[0], "look_down": n[1], "look_up": -n[1]}
			for a in push:
				if push[a] > 0:
					Input.action_press(p.seat.act(a), push[a])
			await _wait(n[2])
			for a in push:
				Input.action_release(p.seat.act(a))
		"litter":
			var n := v.split_floats(",")
			var spots := _spots      # listed once, so that n means the same thing after some are broken
			for i in w.trash.count if spots.is_empty() else 0:
				if w.trash.alive[i] and Data.trash[w.trash.type[i]].tier <= 2 and not w.trash.slab[i] and not w.trash.wreck.has(i):
					var c := w.trash.center(i)
					for a in 8:
						var from := c + Vector3(sin(a * TAU / 8), 0, cos(a * TAU / 8)) * n[1]
						from.y = w.trash.floor_height(from.x, from.z)
						if absf(from.y - w.trash.pos[i].y) < .3 and not w.is_water(from.x, from.z) and w.trash.near(from + Vector3(0, 1.25, 0), 2.6).is_empty():
							var clear := true      # open sky, and nothing between the camera, the robot and the thing
							for ray in [[from + (from - c) * 1.8 + Vector3(0, 2.2, 0), c + Vector3(0, .2, 0)], [from + Vector3(0, .5, 0), c + (c - from) * .3 + Vector3(0, .4, 0)], [from + Vector3(0, 2, 0), from + Vector3(0, 30, 0)]]:
								clear = clear and not w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(ray[0], ray[1], 1))
							if clear:
								spots.append([i, from])
								break
			if spots.is_empty():
				print("WHERE no such place")
				return
			if n[0] == 0:
				for q in spots.size():
					print("WHERE place %d: %s %s" % [q, Data.trash[w.trash.type[spots[q][0]]].id, spots[q][1]])
			var at: Array = spots[int(n[0]) % spots.size()]
			var side: Vector3 = w.trash.center(at[0]) - at[1]
			print("WHERE litter %d of %d: %s from %s" % [int(n[0]), spots.size(), Data.trash[w.trash.type[at[0]]].id, at[1]])
			p.spawn_at(at[1], atan2(-side.x, -side.z))
			for q in 8:      # the camera swings round the robot, so aim a few times
				await _wait(.08)
				var to: Vector3 = w.trash.center(at[0]) - p.cam.cam.global_position
				p.cam.yaw = atan2(-to.x, -to.z)
				p.cam.pitch = atan2(to.y, Vector2(to.x, to.z).length())
			p.cam.yaw += deg_to_rad(n[2]) if n.size() > 2 else 0.0
			await _wait(.1)
		"smash":   # seconds: punch the item of the last "item" step. Aims at its weak point, in versions that have one
			await _smash_item(float(v))
		"act":
			if v == "bird":
				p.idle._bird = p.idle._passing()
				if p.idle._bird == null:
					print("WHERE no bird in the air")
					return
			p.idle._begin(v)
		"freeze": w.set_process(false)   # the city stops healing, so that a long look at one thing keeps its light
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
			if not p.shutdown_started.is_connected(_died):
				p.shutdown_started.connect(_died)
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
		"fits":   # yaw, share of the ranks[, upgrade prefix]: contact sheet of all robots with fittings
			var n := v.split(",")
			await load("res://scripts/dev/fit_sheet.gd").shoot(main, float(n[0]), float(n[1]), "%s/fits_%s.png" % [out, v.replace(",", "_")], n[2] if n.size() > 2 else "")
		"install":   # id: buy one rank in the open upgrade web, as the player would. Needs watts and cores
			main.tree.cur = v
			main.tree._goal = main.tree.pos[v]
			main.tree.buy()
		"tiers":   # arms,body,hopper[,extra+extra]: robot tiers without buying upgrades
			var n := v.split(",")
			Evolution.force.merge({"arms": int(n[0]), "body": int(n[1]), "hopper": int(n[2]), "extras": Array(n[3].split("+")) if n.size() > 3 else []}, true)
			Game.stats_changed.emit()
		"bots":   # tier[,count]: one tier for every bot, and count of each kind
			var n := v.split(",")
			for b in Data.BOT_EVOLVE:
				Evolution.force[b] = int(n[0])
			if n.size() > 1:
				for b in ["pickers", "breakers", "haulers", "sowers"]:
					Game.stat[b] = float(n[1])
			Game.stats_changed.emit()
		"look":   # yaw,pitch in degrees, without moving
			var n := v.split_floats(",")
			p.cam.yaw = deg_to_rad(n[0])
			p.cam.pitch = deg_to_rad(n[1])
		"pan":   # yaw,pitch,seconds: turn there smoothly, without waiting for it, so it combines with walk and punch
			var n := v.split_floats(",")
			var t := create_tween().set_trans(Tween.TRANS_SINE).set_parallel()
			t.tween_property(p.cam, "yaw", p.cam.yaw + angle_difference(p.cam.yaw, deg_to_rad(n[0])), n[2])
			t.tween_property(p.cam, "pitch", deg_to_rad(n[1]), n[2])
		"burst":   # id,x,z,collect(0/1): show one kind of trash breaking
			var n := v.split(",")
			for t in Data.trash.size():
				if Data.trash[t].id == n[0]:
					var o := Vector3(float(n[1]), 0, float(n[2]))
					o.y = w.trash.floor_height(o.x, o.z)
					w.shards.burst(t, Transform3D(Basis(Vector3.UP, .6), o), Vector3(.3, 0, -1) * 3.0, Vector2(.5, .5), p if n[3] == "1" else null)
		"dig":   # x,z,radius,height: take away every item in a ball, to see what the rest does
			var n := v.split_floats(",")
			var at := Vector3(n[0], w.height_at(n[0], n[1]) + n[3], n[1])
			for i in w.trash.near(at, n[2], true):
				if w.trash.alive[i] and w.trash.pos[i].distance_to(at) < n[2]:
					w.trash._break(i, at)
		"only":   # x,z,radius: quietly take away everything outside a circle
			var n := v.split_floats(",")
			w.trash.hold_zones = true
			for i in w.trash.count:
				if w.trash.alive[i] and Vector2(w.trash.pos[i].x - n[0], w.trash.pos[i].z - n[1]).length() > n[2]:
					w.trash._remove(i)
			w.trash.bodies._doubt.clear()
			w.trash.bodies._queue.clear()
		"wreck":   # name,distance: stand in front of the nearest piece of street wreckage of that kind
			var a := v.split(",")
			var best := -1
			for i in w.trash.wreck:
				if w.trash.alive[i] and w.trash.wreck[i].id == a[0]:
					if best < 0 or w.trash.pos[i].length() < w.trash.pos[best].length():
						best = i
			if best < 0:
				print("no such wreckage: ", a[0])
			else:
				var c: Vector3 = w.trash.pos[best]
				var side := Vector3(-c.x, 0, -c.z).normalized()
				var from := c + side * (w.trash.rad[best] + (float(a[1]) if a.size() > 1 else 1.2))
				print("WHERE wreck ", a[0], " ", c, " from ", from)
				p.spawn_at(Vector3(from.x, 0, from.z), atan2(side.x, side.z))
				p.cam.pitch = deg_to_rad(-12)
				await _wait(.3)
		"item":   # id,distance[,cam distance]: stand at the clearest side of a piece of trash of that kind
			var a := v.split(",")
			var best := INF
			var stand := Vector3.ZERO
			var face := Vector3.ZERO
			for i in w.trash.count:
				if not w.trash.alive[i] or w.trash.hid[i] or Data.trash[w.trash.type[i]].id != a[0]:
					continue
				for q in 8:
					var side := Vector3.FORWARD.rotated(Vector3.UP, q * TAU / 8)
					var c := w.trash.pos[i]
					var from := c - side * (w.trash.rad[i] + float(a[1]))
					var s := absf(w.trash.floor_height(from.x, from.z) - c.y) * 4 + w.trash.near(from + Vector3(0, 1, 0), 2.0).size() + c.length() * .02
					if w.is_water(from.x, from.z):
						s += 99
					if s < best:
						best = s
						stand = from
						face = side
						_target = i
			print("WHERE item ", a[0], " ", w.trash.pos[_target], " from ", stand, " score ", best)
			await _step("at", "%f,%f,%f,-14,%s" % [stand.x, stand.z, rad_to_deg(atan2(-face.x, -face.z)), a[2] if a.size() > 2 else "4.6"])
		"bring":   # id,ahead,side[,yaw]: take one such item from the far end of the city and put it down near the player
			var n := v.split(",")
			var best := -1
			for i in w.trash.count:
				if w.trash.alive[i] and not w.trash.hid[i] and Data.trash[w.trash.type[i]].id == n[0]:
					if best < 0 or w.trash.pos[i].distance_to(p.position) > w.trash.pos[best].distance_to(p.position):
						best = i
			var to := p.position + Vector3(float(n[2]), 0, -float(n[1])).rotated(Vector3.UP, p.cam.yaw)
			to.y = w.trash.floor_height(to.x, to.z) + w.trash.box_half(best).y
			w.trash.place(best, Transform3D(Basis(Vector3.UP, p.cam.yaw + deg_to_rad(float(n[3]) if n.size() > 3 else 0.0)), to))
			PhysicsServer3D.body_set_state(w.trash.bodies._body[best], PhysicsServer3D.BODY_STATE_TRANSFORM, w.trash.bodies._at(best))
			w.trash._batches.map(func(b): b.visibility_range_end = 0)      # it is far from where its batch was made
			_target = best
			print("WHERE brought ", n[0], " to ", w.trash.pos[best])
		"capsules", "capsule":
			var n := v.split_floats(",")
			for c in main.world.capsules.all:   # untyped, so that this file also runs in older versions
				if k == "capsules":
					print("WHERE capsule %d at %s buried=%s under %.1f m" % [c.id, c.position, c.buried, w.trash.floor_height(c.position.x, c.position.z) - c.position.y])
				elif c.id == int(n[0]):
					p.spawn_at(c.position + Vector3(0, 0, n[1] if n.size() > 1 else 4.0), 0)
					await _wait(.3)
		"volatile":   # distance[,cam distance]: like item, at the fuel, gas or drum with the most others close to it, on open ground
			var ids := ["jerry_can", "gas_cylinder", "oil_barrel", "toxic_drum"]
			var a := v.split(",")
			var all := range(w.trash.count).filter(func(i): return w.trash.alive[i] and not w.trash.hid[i] and Data.trash[w.trash.type[i]].id in ids)
			var most := -INF
			for i in all:
				var c := w.trash.pos[i]
				var n: float = all.filter(func(j): return w.trash.pos[j].distance_to(c) < 3.5).size()
				for q in 16:
					var side := Vector3.FORWARD.rotated(Vector3.UP, q * TAU / 16)
					var from := c - side * (w.trash.rad[i] + float(a[0]))
					var s := n - absf(w.trash.floor_height(from.x, from.z) - c.y) * 2 - (99 if w.is_water(from.x, from.z) else 0)
					if s <= most:
						continue
					var body := from + Vector3(0, 1.25, 0)
					var eye := from - side * 5.0 + Vector3(0, 2.6, 0)
					if w.trash.pick(eye, eye.direction_to(w.trash.center(i)), body, p.reach()) != i:
						continue
					for m in 6:      # nothing between the camera and the robot
						var at := from.lerp(eye, m / 5.0)
						s -= maxf(0, w.trash.floor_height(at.x, at.z) - from.y - .3) * 3
						s -= w.trash.near(at + Vector3(0, 1.2, 0), .8).size() * .7
					if not get_viewport().world_3d.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(body, eye, 1)).is_empty():
						continue
					if s > most:
						most = s
						_target = i
						_drift = from
			print("WHERE volatile ", Data.trash[w.trash.type[_target]].id, " ", w.trash.pos[_target], " from ", _drift, " score ", most)
			var f := w.trash.pos[_target] - _drift
			await _step("at", "%f,%f,%f,-14,%s" % [_drift.x, _drift.z, rad_to_deg(atan2(-f.x, -f.z)), a[1] if a.size() > 1 else "4.6"])
		"follow":   # seconds: walk along the trail of light home. x,z,s: walk there in a straight line
			var n := v.split_floats(",")
			var t := 0.0
			var trail: Node = p.get("way_home")
			while t < n[-1] and not p.near_base:
				var here := Vector2(p.position.x, p.position.z)
				var to := Vector2(n[0], n[1]) if n.size() > 1 else here
				if n.size() < 2 and trail and not trail.way.is_empty():
					to = trail.way[mini(trail.nearest() + 8, trail.way.size() - 1)]
				var d := to - here
				if n.size() > 1 and d.length() < .8:
					break
				if d.length() > .5:
					p.cam.yaw = lerp_angle(p.cam.yaw, atan2(-d.x, -d.y), minf(1, get_process_delta_time() * 4))
				_press("move_forward", d.length() > .5)
				await get_tree().process_frame
				t += get_process_delta_time()
			_press("move_forward", false)
		"top":   # x,z: height of the pile there
			var n := v.split_floats(",")
			print("WHERE top at %s = %.1f, awake=%d alive=%d" % [n, w.trash.heap_height(n[0], n[1]), w.trash.bodies.awake(), w.trash.alive_total])
		"bundles": print("WHERE bundles=%d units=%.0f loose=%d" % [w.bundles.all.size(), w.bundles.all.reduce(func(a, b): return a + b.total, 0.0), w.scrap.live])
		"awake": print("WHERE awake=%d queued=%d slabs=%d hidden=%d items=%d" % [w.trash.bodies.awake(), w.trash.bodies._queue.size(), w.trash.slab.count(1), w.trash.hid.count(1), w.trash.count])
		"load":   # share of the hopper to fill, mixed scrap
			var full: float = p.capacity() * float(v)
			p.carried = full
			for m in 5:
				p.hopper[m] = full * [.3, .25, .25, .12, .08][m]
		"aim":   # look at the item of the last "item" step
			var d := w.trash.center(_target) - p.cam.cam.global_position
			p.cam.yaw = atan2(-d.x, -d.z)
			p.cam.pitch = atan2(d.y, Vector2(d.x, d.z).length())
			await _wait(.2)
		"botsat":   # x,z: put the breakers and pickers there, in a loose group
			var n := v.split_floats(",")
			var k2 := 0
			for b in main.bots.bots:
				if b.kind in ["breaker", "picker"]:
					var at := Vector3(n[0] + (k2 % 4) * 1.5, 0, n[1] + (k2 / 4) * 1.5)
					b.position = Vector3(at.x, w.trash.floor_height(at.x, at.z), at.z)
					b.item = -1
					k2 += 1
		"stat":   # name,value: until the next purchase
			Game.stat[v.get_slice(",", 0)] = float(v.get_slice(",", 1))
		"garden_clear":
			for i in w.trash.near(w.garden.position, 7):
				w.trash.damage(i, 1e9, w.garden.position, p)
		"school_clear":
			for i in w.trash.near(w.school.position, 7):
				w.trash.damage(i, 1e9, w.school.position, p)
		"machine": Game.compound.machines[v] = Game.new_machine()      # id: as if it was built
		"blocks":
			for _i in int(v.get_slice(",", 1)):
				Game.compound.machines[v.get_slice(",", 0)].blocks.append({"units": 20.0, "watts": 15.0})
		"deliver":   # units: a mixed load for the sorting line
			for m in 5:
				w.press_add(m, float(v) * Data.trash[Data.slabs[0]].mix[Data.MATERIALS[m]])
		"truck":   # own | in | out | load,share | put,x,z,yaw | where
			var tr := w.truck
			var how := v.split(",")
			match how[0]:
				"own":
					tr.own = true
					tr.store()
					tr._fit()
				"in": tr.enter(p)
				"out": tr.leave(p)
				"load":
					for m in 5:
						tr.load_[m] = Truck.capacity() * float(how[1]) * [.2, .2, .4, .1, .1][m]
					tr.amount = Truck.capacity() * float(how[1])
					tr._show_load()
				"put": tr.put(Vector3(float(how[1]), w.height_at(float(how[1]), float(how[2])), float(how[2])), deg_to_rad(float(how[3])))
				"to":   # x,z: the pilot drives there. Then: seconds at most
					tr.pilot = TruckPilot.to((w as MetroWorld).stream, Vector2(tr.position.x, tr.position.z), Vector2(float(how[1]), float(how[2])))
					print("WHERE way of %.0f m" % tr.pilot.metres())
				"drive":
					var left := float(how[1])
					while left > 0 and tr.pilot and not tr.pilot.arrived:
						left -= .1
						await get_tree().create_timer(.1, false).timeout
				"stop": tr.pilot = null
				"where": print("WHERE truck %s yaw %.0f speed %.1f pile %.2f load %.0f/%.0f" % [tr.position, rad_to_deg(tr.yaw), tr.speed, tr._pile, tr.amount, Truck.capacity()])
		"crane":   # id,see | dig | own | pile,units | where: a scrap crane, as if a player did it
			var n := v.split(",")
			var c: Crane = (w as MetroWorld).cranes.all.filter(func(q): return q.id == n[0])[0]
			match n[1]:
				"see": c.seen = true
				"dig":
					for i in w.trash.near(c.position, Crane.FOOT + 1.0):
						w.trash._remove(i)
				"own":
					Game.add_watts(c.price())
					c.free = true
					c.power(p)
				"pile": w.bundles.pile_at(c.drop).collect(2, float(n[2]))
				"where": print("WHERE crane %s at %s state %d dug %.2f of %.0f, pile %.1f, picks %d, lifted %.0f, cycle %.1f" % [c.id, c.position, c.state(), c.dug, c.had, c.pile(), c.picks, c.lifted, c.t])
		"battery": p.battery = Game.stat.battery * float(v)      # share that is left
		"watts": Game.add_watts(float(v))
		"cores": Game.add_cores(int(v))
		"chips": Game.add_chips(int(v))
		"os": Game.os = int(v)
		"time": Engine.time_scale = float(v)
		"tree":
			var n := v.split(",")   # id[,2]: the second player opens it
			get_tree().paused = true
			main.tree.open(main.players[1].seat if n.size() > 1 else main.player.seat, main.players[1] if n.size() > 1 else main.player)
			main.tree.cur = n[0] if n[0] != "" else "d_pow"
			main.tree._goal = main.tree.pos[main.tree.cur]
			main.tree.view = main.tree._goal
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
		"taa":
			Game.settings.taa = v == "1"
			main.menus.apply_video()
			await _wait(.5)
		"quality":
			Game.settings.quality = int(v)
			main.menus.apply_video()
			await _wait(1.0)
		"bright":   # the Brightness setting
			Game.settings.brightness = float(v)
			w.apply_brightness()
		"scale": get_viewport().scaling_3d_scale = float(v)
		"prims":   # triangles in the world per group, at full detail, ignoring what the camera sees
			var sum := {}
			for g in main.find_children("*", "GeometryInstance3D", true, false):
				var m: Mesh = null
				var n := 1
				if g is MultiMeshInstance3D and g.multimesh:
					m = g.multimesh.mesh
					n = g.multimesh.instance_count
				elif g is MeshInstance3D:
					m = g.mesh
				if m == null or not g.is_visible_in_tree():
					continue
				var tri := 0
				for q in m.get_surface_count():
					var a := m.surface_get_arrays(q)
					tri += (a[Mesh.ARRAY_INDEX].size() if a[Mesh.ARRAY_INDEX] else a[Mesh.ARRAY_VERTEX].size()) / 3
				var key: String = m.resource_path.get_file() if m.resource_path else str(m)
				key = "%s | %s" % [m.resource_path.get_base_dir().get_file(), key.get_slice("::", 0)] if m.resource_path else "%s generated" % g.get_parent().name
				if g is MultiMeshInstance3D and m.resource_path.contains("/trash/"):
					key = "trash"
				var e: Array = sum.get_or_add(key, [0, 0, 0, g.cast_shadow])
				e[0] += tri * n
				e[1] += n
				e[2] += 1
			var ks := sum.keys()
			ks.sort_custom(func(a, b): return sum[a][0] > sum[b][0])
			for q in ks.slice(0, 28):
				print("PRIMS %7dk n=%d draws=%d shadow=%d %s" % [sum[q][0] / 1000, sum[q][1], sum[q][2], sum[q][3], q])
		"lod": get_viewport().mesh_lod_threshold = float(v)
		"sunshadow": w._sun.shadow_enabled = v == "1"
		"built":   # from,to,seconds: rebuild every house, whatever the healing says
			var n := v.split_floats(",")
			w._mend_hold = true
			var t := 0.0
			while true:
				for r in w._rebuilds:
					w._set_built(r, lerpf(n[0], n[1], minf(t / maxf(n[2], .01), 1)))
				if t >= n[2]:
					break
				await get_tree().process_frame
				t += get_process_delta_time()
		"hide":
			for c in w.get_children():
				if c.name.to_lower().contains(v) or c.get_class().to_lower() == v:
					c.visible = false
		"idle":   # stop every script's _process under the main scene, to time the renderer alone
			for c in main.find_children("*", "", true, false):
				if c != self and c.get_script():
					c.set_process(false)
					c.set_physics_process(false)
		"wrecks":   # wreckage that has not sunk yet
			for path in w._wreckage:
				for q in w._wreckage[path]:
					if q.gone < .99:
						print("WRECK %s %s gone=%.2f heal=%.2f" % [path.get_file(), q.x.origin, q.gone, w.heal_at(q.x.origin.x, q.x.origin.z)])
		"where":
			var tg := w.trash.center(_target) if _target >= 0 else Vector3.ZERO
			print("WHERE broken=%d deaths=%d pos=%s vel=%s battery=%.0f/%.0f carried=%.1f/%.1f near_base=%s watts=%.0f target=%s at %s dist=%.1f skills=%s" % [Game.broken_total, _deaths, p.position, p.velocity, p.battery, Game.stat.battery, p.carried, p.capacity(), p.near_base, Game.watts,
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
		"near":   # species,distance[,cam distance]: stand on open ground this far from an animal, looking at it
			var a := v.split(",")
			var most := -INF
			var stand := Vector3.ZERO
			var yaw := 0.0
			for s in w.fauna._species:
				for b in s.list if s.id == a[0] else []:
					for q in 16:
						var dir := Vector3.FORWARD.rotated(Vector3.UP, q * TAU / 16)
						var score: float = -.02 * b.pos.distance_to(Vector3(24, 0, -10))
						for m in range(-5, int(a[1])):      # nothing lies between, nor behind the robot
							var c: Vector3 = b.pos - dir * (float(a[1]) - m)
							score -= maxf(0, w.trash.floor_height(c.x, c.z) - w.height_at(c.x, c.z) - .1) * 9 + (2.0 if w.is_water(c.x, c.z) else 0.0) + absf(w.height_at(c.x, c.z) - b.pos.y)
						var from: Vector3 = b.pos - dir * (float(a[1]) + 5)
						if w.fauna._blocked(from + Vector3(0, 1.5, 0), b.pos + Vector3(0, .5, 0)):
							score -= 50
						if score > most:
							most = score
							stand = b.pos - dir * float(a[1])
							yaw = atan2(-dir.x, -dir.z)
			print("WHERE near %s at %s yaw %.0f score %.1f" % [a[0], stand, rad_to_deg(yaw), most])
			await _step("at", "%f,%f,%f,-10,%s" % [stand.x, stand.z, rad_to_deg(yaw), a[2] if a.size() > 2 else "4.6"])
		"bring":   # species,x,z: put the first animal of a species there
			var a := v.split(",")
			for s in w.fauna._species:
				if s.id == a[0] and not s.list.is_empty():
					var b = s.list[0]
					b.pos = Vector3(float(a[1]), w.height_at(float(a[1]), float(a[2])), float(a[2]))
					b.home = b.pos
					b.state = 0
					b.t = 4.0
		"met":   # species: every other one counts as met, so that this one comes
			var met := {}
			for s in w.fauna._species:
				if s.id != v and w.fauna.has_method("can_meet") and w.fauna.can_meet(s.title):
					met[s.title] = 0
			Game.record(Game.city).met = met
		"animals":   # every species of the healed city, at once
			w.fauna.set_seen(w.fauna.get_all_species())
			if w.fauna.has_method("returning"):
				Game.city_state().species = w.fauna.returning()
			for q in 900:
				w.fauna.tick(.1)
		"film":   # film:species,distance,height,seconds[,fov]   follows one animal
			var n := v.split(",")
			var sp = null
			for q in w.fauna._species:
				if q.id == n[0]:
					sp = q
			if sp == null or sp.list.is_empty():
				print("FILM no ", n[0])
				return
			p.cam.override = true
			# The animal and the side with the clearest view.
			var an = sp.list[0]
			var ang: float = an.yaw + .85
			var best := -INF
			for a in sp.list:
				for q in 12:
					var g := q * TAU / 12
					var from: Vector3 = a.pos + Vector3(sin(g), 0, cos(g)) * float(n[1])
					from.y = maxf(maxf(a.pos.y, w.water_level), w.trash.floor_height(from.x, from.z)) + float(n[2])
					var score: float = -absf(angle_difference(g, a.yaw + .85)) - .02 * a.pos.distance_to(Vector3(24, 0, -10))
					if w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, a.pos + Vector3(0, .5, 0), 1)):
						score -= 9
					for sp2 in w.fauna._species:
						for o in sp2.list:
							if "pos" in o and o != a and o.pos.distance_to(from) < 2.5:
								score -= 2
					if absf(from.x + 4.4) < 9:
						score -= 3   # the road
					if score > best:
						best = score
						an = a
						ang = g
			var at: Vector3 = an.pos
			var t := 0.0
			while t < float(n[3]):
				var dt := get_process_delta_time()
				t += dt
				at = at.lerp(an.pos, 1.0 - exp(-5.0 * dt))
				var c := at + Vector3(sin(ang + t * .07), 0, cos(ang + t * .07)) * float(n[1])
				c.y = maxf(maxf(at.y, w.water_level), w.trash.floor_height(c.x, c.z)) + float(n[2])
				p.cam.cam.global_position = c
				p.cam.cam.look_at(at + Vector3(0, an.size * .45, 0))
				p.cam.cam.fov = float(n[4]) if n.size() > 4 else 45.0
				await get_tree().process_frame
		"lightingcheck":
			main.hud.visible = false
			await _step("shot", "color")
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_SSAO
			await _step("shot", "ao")
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
			await _wait(.5)
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_SSIL
			await _step("shot", "indirect")
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
			main.hud.visible = true
		"env": w._env.set(v.split("=")[0], str_to_var(v.split("=")[1]))
		"hud":
			main.hud.bare = v == "0"
			main.hud._cards.clear()
			main.hud._card = {}
			main.hud._toasts.clear()
		"ultra1080":
			await _wait(1.)
			var vp := get_viewport()
			var size := vp.get_texture().get_size()
			var renderer := RenderingServer.get_current_rendering_method()
			print("BENCHMARK size=%dx%d scale=%.2f preset=%d taa=%s renderer=%s gpu=%s" % [
				size.x, size.y, vp.scaling_3d_scale, Game.settings.quality, vp.use_taa, renderer, RenderingServer.get_video_adapter_name()])
			if size != Vector2(1920, 1080) or vp.scaling_3d_scale != 1.0 or renderer != "forward_plus" or Game.settings.quality != 3 or not vp.use_taa:
				push_error("Benchmark requires native 1920x1080 Ultra with Forward+ and TAA")
				Game.quit_game(2)
				await get_tree().process_frame
		"stats", "playstats", "stressstats":
			var targets := PackedInt32Array()
			if k == "stressstats":
				for id in w.trash.near(p.position, 30.0):
					if not w.trash.wreck.has(id):
						targets.append(id)
				targets.sort()
			var broken_before := Game.broken_total
			var starts := w.trash.bodies.starts
			var bursts := w.shards.bursts
			var recycled := w.shards.recycled
			var vp := get_viewport().get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(vp, true)
			# Wall time includes stalls that the simulation delta can clamp.
			if _samples == 0:
				var csv := FileAccess.open(out.path_join("frames.csv"), FileAccess.WRITE)
				if csv:
					csv.store_line("scene,frame,interval_ms,heap_bytes,rss_kib,objects,bundle_models_created")
					csv.close()
			_samples = 0
			_peak_awake = 0
			_peak_shards = 0
			await get_tree().process_frame
			_timing = true
			if k == "playstats":
				await _step("play", "6")
			elif k == "stressstats":
				# Prime the interval clock before the first hit. Use real damage and physics.
				await get_tree().process_frame
				await get_tree().process_frame
				var cursor := 0
				for wave in 4:
					var hits := 0
					while cursor < targets.size() and hits < 12:
						var id := targets[cursor]
						cursor += 1
						if w.trash.damage(id, 1e6, p.position):
							hits += 1
					await _wait(.35)
				await _wait(3.0)
			else:
				await _wait(3.0)
			_timing = false
			_last_frame_us = 0
			if _samples == 0:
				push_error("No benchmark samples")
				Game.quit_game(2)
				return
			_report_memory(v)
			print("ACTIVITY %s broken=%d wakes=%d bursts=%d recycled=%d" % [v, Game.broken_total - broken_before,
				w.trash.bodies.starts - starts, w.shards.bursts - bursts, w.shards.recycled - recycled])
			var frames := _frames.slice(0, _samples)
			frames.sort()
			var s := 0.0
			for f in frames:
				s += f
			var missed := 0
			for frame in frames:
				if frame > 1.0 / 60.0:
					missed += 1
			var p95 := frames[ceili(frames.size() * .95) - 1]
			var slow_count := ceili(frames.size() * .01)
			var slow_seconds := 0.0
			for i in slow_count:
				slow_seconds += frames[-1 - i]
			print("PACING %s frames=%d p99_ms=%.2f worst_ms=%.2f low_1pct_fps=%.1f over_budget=%d target_met=%s" % [
				v, frames.size(), frames[ceili(frames.size() * .99) - 1] * 1000,
				frames[-1] * 1000, slow_count / slow_seconds, missed, missed == 0])
			print("STATS gpu_ms=%.1f cpu_render_ms=%.1f %s fps=%.1f p95=%.1fms draw=%d prims=%dk trash=%d heal=%.3f progress=%.3f watts=%s total=%s broken=%d proc=%.2fms phys=%.2fms gpu=%s" % [RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp), v, frames.size() / s, p95 * 1000,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				w.trash.alive_total, w.heal, w.trash.progress(), Game.fmt(Game.watts), Game.fmt(Game.total_watts), Game.broken_total,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000, RenderingServer.get_video_adapter_name()])


## A competent but not perfect player: nearest trash, unload when full, buy the cheapest upgrade.
func _melt(n: PackedFloat64Array) -> void:
	var w: CityWorld = main.world
	var from := Vector3(n[0], 0, n[1])
	var ids := []
	for i in w.trash.count:
		if w.trash.alive[i]:
			ids.append(i)
	ids.sort_custom(func(a, b): return w.trash.pos[a].distance_squared_to(from) > w.trash.pos[b].distance_squared_to(from))
	var per := ids.size() / n[2]
	var due := 0.0
	while not ids.is_empty():
		due += per * get_process_delta_time()
		while due >= 1 and not ids.is_empty():
			due -= 1
			var i: int = ids.pop_back()
			if w.trash.alive[i]:
				if randf() < .12:
					w.fx.dissolve(w.trash.center(i), w.trash.rad[i])
				w.trash._remove(i)
		await get_tree().process_frame
	for z in w.def.zones.size():
		w.trash.zone_mass[z] = 0.0


func _died() -> void:
	_deaths += 1
	print("WHERE died %s m from home" % main.player.position.distance_to(main.world.dropoff.position))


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
	_same = _same + dt if _target == _was_t else 0.0
	_was_t = _target
	if _same > 25 and _target >= 0 and not p.near_base:
		_skip[_target] = true
		_target = -1
	if p.carried >= p.capacity() * .95 or p.battery < 4.0 + p.position.distance_to(w.dropoff.position) / Game.stat.speed * 1.5 or (p.near_base and (p.carried > 0 or p.battery < Game.stat.battery * .9)):
		goal = w.dropoff.to_global(Dropoff.PLATE)
	else:
		if _target < 0 or w.trash.alive[_target] == 0:
			_target = -1
			var bs := INF
			for r in [5.0, 12.0, 30.0, 80.0]:
				for i in w.trash.near(p.position, r):
					if _skip.has(i):
						continue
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
	var parked: bool = not attack and Vector2(d.x, d.z).length() < 1.0
	_press("move_forward", not attack and not parked and absf(angle_difference(p.cam.yaw, want)) < .8)
	if attack:
		_miss = _miss + dt if is_equal_approx(w.trash.hp[_target], _last_hp) else 0.0
		_last_hp = w.trash.hp[_target]
		if _miss > 5:
			_skip[_target] = true
			var got := w.trash.pick(p.cam.cam.global_position, -p.cam.cam.global_basis.z, p.chest(), Game.stat.reach)
			print("MISS wanted %s d=%.2f rad=%.2f reach=%.2f got %s battery=%.0f" % [Data.trash[w.trash.type[_target]].id, p.chest().distance_to(goal), w.trash.rad[_target], Game.stat.reach, Data.trash[w.trash.type[got]].id if got >= 0 else "nothing", p.battery])
			_miss = 0
			_side = 1.0
			_target = -1
			return
	# Sidestep whatever blocks the way.
	_drift = _drift.lerp(p.position, minf(1, dt * 1.5))
	_stuck = _stuck + dt if not attack and not parked and _smash <= 0 and _drift.distance_to(p.position) < .3 else 0.0
	_smash -= dt
	if _stuck > .6:
		_stuck = 0
		_side = 1.2
		_smash = 4.0
	_side -= dt
	_press("move_right", _side > 0)
	_press("punch", attack or _smash > 0)
	_press("sprint", not attack and d.length() > 14)


func _smash_item(secs: float) -> void:
	var p: Player = main.player
	var tf: TrashField = main.world.trash
	var weak: Node = tf.get("weak")
	var t := 0.0
	while t < secs:
		var dt := get_process_delta_time()
		t += dt
		if tf.alive[_target]:
			var at := tf.center(_target)
			if weak and weak.has(_target):
				at = weak.point(_target)
			var d: Vector3 = at - p.cam.cam.global_position
			p.cam.yaw += angle_difference(p.cam.yaw, atan2(-d.x, -d.z)) * minf(1, dt * 7)
			p.cam.pitch = lerpf(p.cam.pitch, atan2(d.y, Vector2(d.x, d.z).length()), minf(1, dt * 7))
			var gap := p.chest().distance_to(at)
			_press("move_forward", weak != null and weak.has(_target) and gap > p.reach() * 1.2)
			_press("move_back", weak != null and weak.has(_target) and gap < p.reach() * .85)
		_press("punch", tf.alive[_target] == 1)
		await get_tree().process_frame
	for a in ["punch", "move_forward", "move_back"]:
		_press(a, false)


## Everything but the last tenth of a district is gone, and any one more piece restores it.
func _almost(z: int, near: Vector2, yaw: float) -> void:
	var t: TrashField = main.world.trash
	var p: Player = main.player
	var ahead := Vector3(-sin(yaw), 0, -cos(yaw)) * 1.3
	var last := -1
	var order := []
	t.hold_zones = true
	for i in t.count:
		if t.alive[i] and t.zone[i] == z and not t.wreck.has(i):
			order.append(i)
			if Data.trash[t.type[i]].tier == 2 and not t.slab[i] and (last < 0 or t.home[i].distance_to(near) < t.home[last].distance_to(near)):
				last = i
	seed(5)
	order.shuffle()
	for i in order:
		var before := t.zone_mass[z]
		if i != last and t.zone_progress(z) < Data.ZONE_RESTORE:
			t._remove(i)
			if t.zone_progress(z) >= Data.ZONE_RESTORE:      # one too many: put its mass back
				t.zone_mass[z] = maxf(before, t.zone_mass0[z] * (1.0 - Data.ZONE_RESTORE) + .01)
				break
	for q in 160:
		t._process(.05)
	main.world._warm_heal()
	main.world._apply_air(true)
	t.zone_mass[z] = t.zone_mass0[z] * (1.0 - Data.ZONE_RESTORE) + .001
	t.hold_zones = false
	var at := t.pos[last]
	p.spawn_at(at - ahead, yaw)
	p.cam.pitch = deg_to_rad(-24)
