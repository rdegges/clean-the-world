extends Node
## Plays in the streamed Portland without a display: breaking, sinking piles, travel, saving, and a restored district.
## Started by tools/stream-city --check with --city-test. Exits 1 on failure.

var main: Node
var _failed := 0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	Game.save_path = "user://metro_test.json"
	Game.new_game()
	Game.tutorial = 99
	_run()


func _check(what: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _until(f: Callable, seconds := 30.0) -> bool:
	var t := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t > seconds * 1000:
			return false
		await get_tree().process_frame
	return true


func _quiet() -> bool:
	var t: MetroTrash = main.world.trash
	var p: Vector3 = main.player.position
	for x in [-24, 0, 24]:
		for z in [-24, 0, 24]:
			if not t.blocks.has(CityStream.patch_key(p.x + x, p.z + z)):
				return false
	return t.stream.settled() and t.stream._sinking.is_empty() and t.bodies.awake() == 0 and t.blocks.values().all(func(b): return b.state == 3)


func _go(x: float, z: float) -> void:
	var p: Player = main.player
	p.position = Vector3(x, main.world.stream.ground(x, z) + 1.0, z)
	p.velocity = Vector3.ZERO
	await get_tree().process_frame
	await get_tree().process_frame
	await _until(_quiet, 20)
	p.position.y = maxf(p.position.y, main.world.trash.floor_height(x, z))


## What the save has to keep.
func _facts() -> Array:
	var t: MetroTrash = main.world.trash
	var gone := {}
	for c in t.stream.states:
		var s: CityStream.State = t.stream.states[c]
		gone[c] = [s.clean, s.gone.duplicate(true), s.moved.duplicate(true)]
	return [gone, Array(t.zone_mass).slice(0, -1).map(func(m): return snappedf(m, .01)), Array(t.zone_left), t.alive_total, (main.world as MetroWorld)._open.duplicate()]


func _run() -> void:
	await get_tree().process_frame
	await main.start("portland")
	var w: MetroWorld = main.world
	var t: MetroTrash = w.trash
	var s := w.stream
	_check("the city has its districts", w.def.zones.size() == 36)
	_check("the robot starts on dry ground at the base", main.player.position.y > w.water_level and w.yard.origin.distance_to(main.player.position) < 30)
	await _until(_quiet)

	# Break the pieces of one place.
	var spot := _heap()
	await _go(spot.x, spot.z)
	var high := t.heap_height(spot.x, spot.z)
	var units := t.zone_mass[_zone_of(spot)]
	var broken := 0
	for i in t.near(spot, 11.0):
		t.damage(i, 1e9, spot + Vector3.UP)
		broken += 1
	await _until(_quiet)
	_check("pieces break (%d)" % broken, broken > 50 and Game.broken_total >= broken)
	_check("their pile comes down (%.2f m, was %.2f m)" % [t.heap_height(spot.x, spot.z), high], t.heap_height(spot.x, spot.z) < high * .5)
	_check("the district has less trash", t.zone_mass[_zone_of(spot)] < units)
	_check("the ground heals there", w._open[w._cell(spot.x, spot.z)] > 60)
	var high_up := 0
	for i in t.near(spot, 14.0):
		if t.pos[i].y > t.floor_height(t.pos[i].x, t.pos[i].z) + 4.0:
			high_up += 1
	_check("nothing hangs in the air (%d)" % high_up, high_up == 0)

	# A piece that is thrown stays where it falls.
	var thrown := -1
	for i in t.near(spot, 20.0):
		if Data.trash[t.type[i]].tier in [2, 3]:
			thrown = i
			break
	var from := t.pos[thrown]
	t.bodies.wake(thrown, Vector3(5, 6, 0))
	await _until(func(): return t.bodies.awake() > 0, 5)
	await _until(_quiet)
	var there := t.pos[thrown]
	var kind := t.type[thrown]
	_check("a thrown piece lands elsewhere (%.1f m)" % from.distance_to(there), from.distance_to(there) > .5)
	var key := t.by_number[thrown >> 10].key
	var slot := thrown & 1023

	# Go away and come back.
	await _go(1408, 1800)
	_check("its patch is let go", not t.blocks.has(key))
	await _go(spot.x, spot.z)
	var b: MetroTrash.Block = t.blocks.get(key)
	var again := b.number * 1024 + slot if b else -1
	if again >= 0 and t.pos[again].distance_to(there) >= .1:
		print("it lies %s, and fell %s" % [t.pos[again], there])
	_check("after a trip the thrown piece is where it fell", again >= 0 and t.alive[again] and t.type[again] == kind and t.pos[again].distance_to(there) < .1)
	_check("and what was broken is gone", t.near(spot, 11.0).size() < broken * .1)

	# The way home from the other side of the river, over a bridge.
	await _ways()

	await _truck()

	# Restore a district.
	var z := _zone_of(spot)
	t.zone_mass[z] = t.zone_mass0[z] * (1.0 - Data.ZONE_RESTORE) * .5
	await _until(func(): return Game.city_state().restored[z], 5)
	_check("a district with 90 % of its trash gone is restored", Game.city_state().restored[z])
	await _until(func(): return t._ends.is_empty() and t.zone_mass[z] == 0, 40)
	await _until(_quiet)
	var kept := 0
	for i in t.near(spot, 40.0):
		if w.zone_at(t.pos[i].x, t.pos[i].z) == z:
			kept += 1
	_check("and the rest of its trash goes (%d stay)" % kept, kept == 0)
	await _until(func(): return w.heal_at(spot.x, spot.z) > .95, 40)
	_check("and it is green (%.2f)" % w.heal_at(spot.x, spot.z), w.heal_at(spot.x, spot.z) > .95)

	# Save, load.
	await _go(spot.x + 200, spot.z)
	for i in t.near(main.player.position, 9.0):
		t.damage(i, 1e9, main.player.position)
	await _until(_quiet)
	main.store()
	MetroSave.finish()
	var before := _facts()
	var load_ := w.truck.amount
	var size := FileAccess.get_file_as_bytes(MetroSave.path("portland")).size()
	_check("the city is saved (%d KB)" % (size / 1024), size > 100)
	_check("the save loads", Game.load_game())
	await main._load_city("portland")
	w = main.world
	var cargo := w.truck.amount
	t = w.trash
	var after := _facts()
	for k in 5:
		_check("the loaded city has the same %s" % ["pieces", "mass", "count", "total", "open ground"][k], before[k] == after[k])
	_check("and the truck with its load (%.1f)" % cargo, w.truck.own and absf(cargo - load_) < .1 and load_ > 6.9)
	_check("a restored district is green at once", w.heal_at(spot.x, spot.z) > .95)

	# A save of the small Portland stays on the disk, and a new game begins.
	var own := Game.save_path
	Game.save_path = "user://metro_old.json"
	var f_ := FileAccess.open(Game.save_path, FileAccess.WRITE)
	f_.store_string(JSON.stringify({"v": 1, "skills": {}, "watts": 5}))
	f_.close()
	_check("a save from before this city does not load", not Game.load_game() and Game.outdated and not FileAccess.file_exists(Game.save_path) and FileAccess.file_exists("user://metro_old-v1.json"))
	DirAccess.remove_absolute("user://metro_old-v1.json")
	Game.save_path = own

	# A file of another game counts for nothing.
	main._drop_world()
	Game.new_game()
	Game.tutorial = 99
	await main._load_city("portland")
	t = main.world.trash
	_check("a new game has all of its trash", t.stream.states.is_empty() and t.progress() == 0)
	await _pair()
	main._drop_world()
	await get_tree().process_frame
	MetroSave.finish()
	for f in [Game.save_path, MetroSave.path("portland")]:
		DirAccess.remove_absolute(f)
	print("METRO %s" % ("PASSED" if _failed == 0 else "FAILED (%d)" % _failed))
	get_tree().quit(mini(_failed, 1))


## Two players: neither can walk off, and who travels far takes the other along.
func _pair() -> void:
	Controls.seat_players([0, 1])
	main._add_players()
	var w: MetroWorld = main.world
	var a: Player = main.players[0]
	var b: Player = main.players[1]
	await get_tree().process_frame
	var at := a.position
	var far := at + Vector3(0, 0, MetroWorld.APART + 1)
	_check("two players: 300 m is the limit, and the way back is free", w.too_far(b, at + Vector3(0, 0, MetroWorld.APART - 1), far) and not w.too_far(b, far, at + Vector3(0, 0, MetroWorld.APART + .5)))
	var goal := Vector3(1500, 0, 1500)
	goal.y = w.stream.ground(goal.x, goal.z)
	a.beam_to(goal)
	await _until(func(): return not a.input_locked and a.position.distance_to(goal) < 30, 30)
	await get_tree().process_frame
	_check("two players: they travel together (%.1f m apart)" % a.position.distance_to(b.position), a.position.distance_to(goal) < 30 and a.position.distance_to(b.position) < 6)
	_check("two players: a robot without power comes back beside the other", b.rescue_spot().distance_to(a.position) < 6)
	Controls.seat_players([])


## Repair it, fill it, drive it over a bridge, and tip its load at the base.
func _truck() -> void:
	var w: MetroWorld = main.world
	var p: Player = main.player
	var t := w.truck
	Controls.pad = false
	var bay := t.bay()
	await _go(bay.x + 1, bay.z + 2.8)
	Game.add_watts(Truck.PRICE - Game.watts - 1)
	p.interact.poll()
	_check("a robot can repair the truck (%s)" % p.interact.best.get("text", ""), "Repair" in p.interact.best.get("text", ""))
	p.interact.use()
	_check("but not without Watts", not t.own)
	Game.add_watts(1)
	p.interact.use()
	_check("the repair costs its price", t.own and Game.watts < 1)
	t.put(Vector3(759.5, w.stream.ground(759.5, 1600), 1600), 0)
	await _go(759.5 + Truck.HALF.x + 1.2, 1600)
	p.hopper = PackedFloat32Array([2, 2, 6, 2, 1])
	p.carried = 13
	await _until(func(): return p.carried == 0 and t.amount > 12.9, 30)
	_check("a robot beside it empties its hopper into it (%.1f)" % t.amount, absf(t.amount - 13) < .1)
	_check("and it charges the battery", p.near_pad)
	Game.skills["s_pick"] = 1
	Game.recompute()
	await _until(func(): return w.bots and w.bots.bots.size() > 0, 5)
	if w.bots and w.bots.bots.size():
		var b: BotManager.Bot = w.bots.bots[0]
		b.position = t.position + Vector3(8, 0, 0)
		b.load_ = PackedFloat32Array([4, 0, 0, 0, 0])
		b.amount = 4
		await _until(func(): return t.amount > 16.9, 30)
		_check("a picker brings its scrap to it (%.1f)" % t.amount, t.amount > 16.9)
	p.interact.poll()
	_check("a robot can drive it (%s)" % p.interact.best.get("text", ""), "Drive" in p.interact.best.get("text", ""))
	p.interact.use()
	_check("and sits in it", p.truck == t and not p.rig.visible)
	Input.action_press("move_forward")
	var start := t.position
	var top := 0.0
	var until := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		top = maxf(top, t.speed)
	Input.action_release("move_forward")
	_check("it drives (%.0f m/s, %.0f m, %s to %s)" % [top, start.distance_to(t.position), start, t.position], top > 6)
	# Over the river and back to the bay.
	for goal: Vector2 in [Vector2(1500, 1500), Vector2(bay.x, bay.z)]:
		t.pilot = TruckPilot.to(w.stream, Vector2(t.position.x, t.position.z), goal)
		var far := t.pilot.metres()
		var from := Time.get_ticks_msec()
		var late := 0
		while not t.pilot.arrived and Time.get_ticks_msec() - from < 240000:
			if not w.metro.around_ready(p.position):
				late += 1
			await get_tree().process_frame
		_check("the pilot drives %.0f m in %d s (load %.0f, %d frames without ground)" % [far, (Time.get_ticks_msec() - from) / 1000, t.amount, late], t.pilot.arrived)
	t.pilot = null
	var line := Game.compound.duplicate(true)
	var had := t.amount
	await _until(func(): return t.amount == 0, 20)
	_check("at its bay it tips %.0f units onto the line" % had, t.amount == 0 and w.compound.queued + Game.watts > 5 and not line.is_empty())
	t.leave(p)
	await get_tree().process_frame
	_check("a robot gets out onto free ground", p.truck == null and p.rig.visible and absf(p.position.y - w.trash.floor_height(p.position.x, p.position.z)) < 1.5)
	# Away from the bay, where it would tip.
	t.put(Vector3(759.5, w.stream.ground(759.5, 1600), 1600), 0)
	t.add(PackedFloat32Array([0, 0, 7, 0, 0]))
	Game.skills.erase("s_pick")
	Game.recompute()


func _ways() -> void:
	var w: MetroWorld = main.world
	var p: Player = main.player
	var f := MetroFinder.new(w)
	var home := w.charge.middle
	var road := f.long_way(Vector2(1408, 1800), Vector2(home.x, home.z))
	var wet := 0
	for q in road:
		if w.stream.ways[CityStream.patch_index(q.x, q.y)] == 0:
			wet += 1
	_check("a way over the river uses a bridge (%d squares)" % road.size(), road.size() > 20 and road.size() < 90 and wet == 0)
	var at := p.position
	f.find(w.trash, at, [home] as Array[Vector3])
	await _until(func(): return not f.busy())
	var start := Time.get_ticks_msec()
	var steps := 0
	while f.way.size() > 1 and steps < 8 and Vector2(at.x - home.x, at.z - home.z).length() > 6:
		steps += 1
		var end := f.way[-1]
		if not f.partial:
			at = Vector3(end.x, 0, end.y)
			break
		await _go(end.x, end.y)
		at = p.position
		f.find(w.trash, at, [home] as Array[Vector3])
		await _until(func(): return not f.busy())
	_check("the fine way gets home in %d parts" % steps, Vector2(at.x - home.x, at.z - home.z).length() < 8)


## A high pile in a heart near the base.
func _heap() -> Vector3:
	var w: MetroWorld = main.world
	var best := Vector3.ZERO
	var most := 0.0
	for i in range(-40, 41):
		for j in range(-40, 41):
			var x: float = w.def.base.x + i * 4
			var z: float = w.def.base.z + j * 4
			var c := w.stream.chunk_at(x, z)
			var h := w.stream.pile(x, z)
			if c and h > most and c.heart[(CityStream.patch_key(x, z)).z] and w.zone_at(x, z) >= 0:
				most = h
				best = Vector3(x, w.stream.ground(x, z), z)
	return best


func _zone_of(p: Vector3) -> int:
	return main.world.zone_at(p.x, p.z)
