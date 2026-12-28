extends Node
## End-to-end check of the real game flow, without a display. Run with tools/smoke. Exits 1 on failure.

var main: Node
var _failed := 0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	Game.save_path = "user://smoke_save.json"
	DirAccess.remove_absolute(Game.save_path)
	Game.has_save = false
	Game.new_game()
	_run()


func _check(what: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


## Units of scrap that lie around, loose or in bundles.
func _loose() -> float:
	var s: ScrapSim = main.world.scrap
	var n := 0.0
	for i in s.MAX:
		if s.state[i] in [1, 2, 3]:
			n += s.units[i]
	for b in main.world.bundles.all:
		n += b.total
	return n


## Trash left, without the street wreckage, which sinks by itself as a place heals.
func _left() -> int:
	var t: TrashField = main.world.trash
	var n := 0
	for i in t.count:
		if t.alive[i] and not t.wreck.has(i):
			n += 1
	return n


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _until(f: Callable, seconds := 60.0) -> void:
	var t := Time.get_ticks_msec()
	while not f.call() and Time.get_ticks_msec() - t < seconds * 1000:
		await get_tree().process_frame


func _tap(a: String) -> void:
	for on in [true, false]:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = on
		Input.parse_input_event(e)
		await _frames(3)


func _run() -> void:
	# Data sanity: every upgrade and trash type points at something real.
	for id in Data.SKILLS:
		if Game.cost(id) <= 0 and Game.core_cost(id) <= 0:
			_check("upgrade %s has a price" % id, false)
	for t in Data.trash.size():
		if not ResourceLoader.exists(Data.model_path(t)):
			_check("model for %s" % Data.trash[t].id, false)

	await main.to_title()
	_check("title opens", main.menus.stack == ["title"])
	_check("title does not write a save", not FileAccess.file_exists(Game.save_path))
	main.menus.play_new.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	_check("new game starts", main.player != null and main.world.trash.ready_)
	var full: int = main.world.trash.alive_total

	# Break the nearest small piece of trash.
	var w: CityWorld = main.world
	var p: Player = main.player
	var best := -1
	for i in w.trash.count:
		if w.trash.alive[i] and Data.trash[w.trash.type[i]].tier == 1 and (best < 0 or p.position.distance_to(w.trash.pos[i]) < p.position.distance_to(w.trash.pos[best])):
			best = i
	var at := w.trash.pos[best]
	w.trash.damage(best, 1e6, at + Vector3(1, 1, 0))
	await _frames(10)
	_check("trash breaks", w.trash.alive_total < full)
	# A pile is breakable through and through, and falls when undercut.
	var sl := -1
	for i in w.trash.count:
		if w.trash.slab[i] and not w.trash.hid[i] and w.trash.heap_height(w.trash.pos[i].x, w.trash.pos[i].z) > w.trash.pos[i].y + 3.0 and (sl < 0 or w.trash.pos[i].y < w.trash.pos[sl].y):
			sl = i
	if sl < 0:
		sl = w.trash.slab.find(1)
	var spot := w.trash.pos[sl]
	for i in w.trash.near(spot, 2.5, true):
		w.trash.damage(i, 1e6, spot)
	var fell := 0
	for q in 60:
		await _frames(2)
		fell = maxi(fell, w.trash.bodies.awake())
	_check("undercut pile falls (%d pieces)" % fell, fell > 0)
	var wr: int = w.trash.wreck.keys()[0]
	w.trash.damage(wr, 1e6, w.trash.pos[wr])
	_check("street wreckage breaks", w.trash.alive[wr] == 0)
	# With a full hopper, broken trash waits in a bundle, and none of it gets lost.
	p.hopper[2] = p.capacity()
	p.carried = p.capacity()
	var heavy := -1
	for i in w.trash.near(p.position, 40):
		if Data.trash[w.trash.type[i]].tier >= 3 and not w.trash.wreck.has(i) and w.trash.pos[i].distance_to(p.position) > 12 and (heavy < 0 or w.trash.pos[i].distance_to(p.position) < w.trash.pos[heavy].distance_to(p.position)):
			heavy = i
	var there := w.trash.pos[heavy]
	var before := _loose()
	w.trash.damage(heavy, 1e6, there + Vector3(1, 1, 0))
	await _until(func(): return w.bundles.closest(there, 8) != null and w.bundles.closest(there, 8).total > 3, 12)
	var b0 := w.bundles.closest(there, 8)
	_check("scrap left behind becomes a bundle (%.1f units)" % (b0.total if b0 else 0.0), b0 != null and _loose() >= before + 3.9)
	p.hopper.fill(0)
	p.carried = 0
	p.battery = Game.stat.battery
	p.spawn_at(b0.position, 0)
	await _until(func(): return p.carried > 3, 8)
	_check("the bundle can be picked up (%.1f units)" % p.carried, p.carried > 3)
	p.hopper.fill(0)
	p.carried = 0
	w.bundles.add(there + Vector3(20, 0, 0), 1, 7.0)
	# Unloading: the hopper empties armful by armful.
	p.spawn_at(w.reclaimer.to_global(Unloader.PLATE), 0)
	p.hopper[2] = p.capacity()
	p.carried = p.capacity()
	var t0 := Time.get_ticks_msec()
	await _until(func(): return p.carried < p.capacity() * .9, 8)
	_check("first armful leaves the hopper", p.carried > 0 and p.carried < p.capacity() * .9)
	await _until(func(): return p.carried <= 0, 20)
	_check("hopper empties (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0), p.carried <= 0)
	await _until(func(): return Game.watts > 0, 8)
	_check("scrap turns into watts", Game.watts > 0)
	p.battery = 5
	await _until(func(): return p.battery >= Game.stat.battery, 5)
	_check("ring charges the battery", p.near_base and p.battery >= Game.stat.battery)
	Game.add_watts(5000)
	var bought := 0
	for id in Data.SKILLS:
		if Game.locked_reason(id) == "" and Game.buy(id):
			bought += 1
	_check("upgrades can be bought (%d)" % bought, bought > 0)

	await _tap("upgrades")
	_check("upgrade screen opens and pauses", main.tree.visible and get_tree().paused)
	await _tap("ui_cancel")
	await _frames(5)
	_check("upgrade screen closes", not main.tree.visible and not get_tree().paused)
	await _tap("pause")
	_check("pause menu opens", main.menus.is_open() and get_tree().paused)
	await _tap("ui_cancel")
	await _frames(5)
	_check("pause menu closes", not main.menus.is_open() and not get_tree().paused)
	var third := Game.third_person
	await _tap("view")
	_check("view switches", Game.third_person != third)

	# Raw controller events, as Steam Input sends them.
	for c in [["punch", JOY_AXIS_TRIGGER_RIGHT, 1.0], ["magnet", JOY_AXIS_TRIGGER_LEFT, 1.0], ["move_forward", JOY_AXIS_LEFT_Y, -1.0], ["look_right", JOY_AXIS_RIGHT_X, 1.0]]:
		var m := InputEventJoypadMotion.new()
		m.axis = c[1]
		m.axis_value = c[2]
		Input.parse_input_event(m)
		await _frames(2)
		_check("controller: %s" % c[0], Input.is_action_pressed(c[0]))
		m = m.duplicate()
		m.axis_value = 0
		Input.parse_input_event(m)
		await _frames(2)
	for c in [["slam", JOY_BUTTON_RIGHT_SHOULDER], ["jump", JOY_BUTTON_A], ["dash", JOY_BUTTON_B], ["wave", JOY_BUTTON_Y], ["interact", JOY_BUTTON_X], ["scan", JOY_BUTTON_LEFT_SHOULDER]]:
		var b := InputEventJoypadButton.new()
		b.button_index = c[1]
		b.pressed = true
		Input.parse_input_event(b)
		await _frames(2)
		_check("controller: %s" % c[0], Input.is_action_pressed(c[0]))
		b = b.duplicate()
		b.pressed = false
		Input.parse_input_event(b)
		await _frames(2)

	# Restore a whole district the way the game does it.
	w.trash.sweep_zone(0)
	await _until(func(): return w.trash.zone_progress(0) > .97, 40)
	Game.restore_zone(w.key, 0)
	_check("district restores and pays a core", Game.city_state().restored[0] and Game.cores >= 1)
	await _frames(20)

	# Save, go to the title, continue: nothing may change.
	main.store()
	var left := _left()
	var loose := _loose()
	var had := [Game.watts, Game.cores, Game.skills.duplicate()]
	await main.to_title()
	Game.new_game()
	_check("save loads", Game.load_game())
	main._drop_world()
	main.menus.play_continue.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	_check("cleared trash stays cleared (%d left, was %d)" % [_left(), left], _left() == left)
	_check("scrap on the ground survives (%.1f, was %.1f)" % [_loose(), loose], loose >= 7 and absf(_loose() - loose) < .5)
	_check("currencies survive (%.1f, was %.1f)" % [Game.watts, had[0]], Game.watts >= had[0] - 1 and Game.cores == had[1])
	_check("upgrades survive", Game.skills == had[2])

	# A new game over an old one starts clean.
	await main.to_title()
	main.menus.play_new.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	_check("new game starts with all trash back (%d)" % main.world.trash.alive_total, main.world.trash.alive_total == full)
	_check("new game starts with no upgrades", Game.skills.is_empty() and Game.cores == 0)

	DirAccess.remove_absolute(Game.save_path)
	print("SMOKE %s" % ("PASSED" if _failed == 0 else "FAILED (%d)" % _failed))
	get_tree().quit(1 if _failed else 0)
