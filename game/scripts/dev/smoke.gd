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
	for t in Data.trash:
		if not ResourceLoader.exists("res://assets/models/trash/%s.glb" % t.id):
			_check("model for %s" % t.id, false)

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
	var left: int = main.world.trash.alive_total
	var had := [Game.watts, Game.cores, Game.skills.duplicate()]
	await main.to_title()
	Game.new_game()
	_check("save loads", Game.load_game())
	main._drop_world()
	main.menus.play_continue.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	_check("cleared trash stays cleared (%d of %d left)" % [main.world.trash.alive_total, full], main.world.trash.alive_total == left)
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
