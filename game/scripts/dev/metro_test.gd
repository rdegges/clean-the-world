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
	return t.stream.settled() and t.blasts.burning.is_empty() and t.stream._sinking.is_empty() and t.bodies.awake() == 0 and t.blocks.values().all(func(b): return b.state == 3)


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


## Exercise the full controller, including planning and thrusters.
func _rally_routes(w: MetroWorld) -> void:
	var manager := w.bots
	var start: Vector3 = main.player.position
	# A picker already targeting the pile must still notice a bundle by its claw.
	manager._add("picker", 0)
	var picker := manager.bots.back() as BotManager.Bot
	picker.position = start
	var blocked := w.bundles._make(start + Vector3.FORWARD * 3)
	blocked.position.y = start.y + 2
	blocked.collect(2, 5)
	var near := w.bundles._make(start + Vector3.FORWARD * 2.1)
	near.position.y = start.y
	near.collect(2, 5)
	w.rally.at = blocked.position
	w.rally.left = Rally.TIME
	picker.stash = blocked
	picker._hit_t = 1
	picker._picker(1.0 / 60)
	_check("picker switches from a high pile to scrap within claw reach", picker.stash == near and picker._hit_t < 1)
	for bundle in [blocked, near]:
		w.bundles.recycle(w.bundles.take(bundle), bundle.kind)
	manager.bots.erase(picker)
	picker.free()

	# Both breakers start at the edge of their swing on a round target.
	for i in 2:
		manager._add("breaker", i)
		manager.bots[-1].position = start + Vector3.BACK.rotated(Vector3.UP, i * .1) * 1.8
	var crew := manager.bots.slice(-2)
	for frame in 60:
		for b in crew:
			w.rally.spread(b, crew, start, 1.0 / 60)
	_check("breakers separate without walking out of reach", crew[0].position.distance_to(crew[1].position) > .9 and crew.all(func(b): return b.position.distance_to(start) <= 1.8))
	for b in crew:
		manager.bots.erase(b)
		b.free()
	for direction: Vector3 in [Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD]:
		var goal := start + direction * 45
		goal.y = w.trash.support(goal)
		# East runs into the river. Call from the last dry patch.
		while w.trash.wet(goal) and goal.distance_to(start) > 5:
			goal -= direction
			goal.y = w.trash.support(goal)
		manager._add("picker", 0)
		var bot: BotManager.Bot = manager.bots[-1]
		bot.position = start
		w.rally.at = goal
		w.rally.left = Rally.TIME
		bot.answer(0)
		manager._asked = true
		var airborne := 0
		var steps := 0
		for frame in 1200:
			manager._finder.finish()
			manager._lead()
			bot._physics_process(1.0 / 60)
			steps += 1
			airborne += int(bot.position.y > w.trash.support(bot.position) + .5)
			if bot._rush == 0:
				break
		_check("rally toward %s after %d steps, %d airborne at %s" % [direction, steps, airborne, bot.position], w.rally.reached(bot.position) and airborne < steps * .5)
		manager._finder.finish()
		manager._lead()
		manager.bots.erase(bot)
		bot.free()
		w.rally.left = 0


func _pickup_route(w: MetroWorld) -> void:
	# The closer bundle is across the truck. The longer straight line on
	# this side costs less than driving around it.
	var t := w.truck
	var parked := t.position
	var angle := t.yaw
	var center: Vector3 = main.player.position
	t.put(center, 0)
	var manager := w.bots
	manager._add("picker", 0)
	var bot := manager.bots.back() as BotManager.Bot
	bot.position = center + Vector3.LEFT * 2.5
	var across := w.bundles._make(center + Vector3.RIGHT * 2.5)
	var beside := w.bundles._make(bot.position + Vector3.FORWARD * 6)
	for bundle in [across, beside]:
		bundle.collect(2, 5)
	bot.stash = across
	bot._picker(1.0 / 60)
	manager._finder.finish()
	manager._lead()
	_check("picker chooses the shorter drive before getting stuck", bot.stash == beside and not bot._route.is_empty())
	for bundle in [across, beside]:
		w.bundles.recycle(w.bundles.take(bundle), bundle.kind)
	manager.bots.erase(bot)
	bot.free()
	t.put(parked, angle)


func _contacts(w: MetroWorld) -> void:
	var t := w.trash
	var bot := BotManager.Bot.new()
	bot.world = w
	bot.position = Vector3(820, 4.0535, 1659)
	bot.kind = "picker"
	for frame in 60:
		bot._ground(1.0 / 60)
	var lean := rad_to_deg(bot.basis.y.angle_to(Vector3.UP))
	_check("collector stays upright at the ledge (%.2f degrees)" % lean, lean <= 25.01)
	_check("recovery cannot jump onto the cliff", bot.position.y < 5)
	var travel := Travel.new()
	var cliff := Vector3(820, t.floor_height(820, 1659), 1659)
	var end := travel.move(t, cliff, Vector3.LEFT, .4, Travel.STEP, 1, true)
	_check("the picker rejects the cliff before climbing it", end.x > 819.6)
	bot._retry = 10
	var peak := bot.position.y
	for tick in 240:
		bot._ground(1.0 / 60)
		bot._drive(cliff + Vector3.LEFT * 6, 1.45, 1.0 / 60)
		peak = maxf(peak, bot.position.y)
	_check("ordinary work never fires jets at the cliff", peak < 5 and bot._boost == 0)
	var shore := Vector3(834, 1.87, 1595)
	var walked := 0.0
	for n in 8:
		var dest := travel.move(t, shore, Vector3.RIGHT.rotated(Vector3.UP, n * PI / 4), .45, .55, 1.9)
		walked = maxf(walked, shore.distance_to(dest))
	_check("the player can leave shallow water", walked > .5)
	bot.position = Vector3(792, 0, 1648)
	bot.position.y = t.support(bot.position) + 19
	var high_start := bot.position.y
	for tick in 60:
		bot._hop(Vector3.RIGHT * .01, 1.0 / 60)
	_check("boosted travel descends after a high crest", bot.position.y < high_start - 4)
	bot.free()
	var field := TrashField.new()
	field.world = w
	var at := Vector3(792, 0, 1648)
	at.y = field.support(at)
	field.pos.append(at)
	field.off.append(Vector3.ZERO)
	field.rot.append(Quaternion.IDENTITY)
	field.hid.append(0)
	field.slab.append(0)
	field.moving.append(0)
	field.scl.append(1)
	field._grid_add(0)
	for k in Data.trash.size():
		if Data.trash[k].id == "beer_keg":
			field.type.append(k)
			field.hgt.append(Data.trash[k].dims[1])
			field.rad.append(field._radius(k))
	# Temporarily add two roads to this one cell. Restore both packed
	# arrays before yielding to the running city.
	var chunk: CityStream.Chunk = w.stream._chunks[CityStream.chunk_of(at.x, at.z)]
	var low := chunk.deck
	var high := chunk.deck_top
	chunk.deck = PackedFloat32Array()
	chunk.deck.resize(129 * 129)
	chunk.deck.fill(-INF)
	chunk.deck_top = chunk.deck.duplicate()
	var cell := (int(at.z) % 128) * 129 + int(at.x) % 128
	chunk.deck[cell] = at.y + 6
	chunk.deck_top[cell] = at.y + 12
	var lower := at + Vector3.UP * 6
	var upper := at + Vector3.UP * 12
	_check("each actor selects its own road", is_equal_approx(t.support(lower), lower.y) and is_equal_approx(t.support(upper), upper.y) and t.support(at) < lower.y)
	_check("rotors cannot pass through either deck", not travel.clear_path(w, upper + Vector3.UP, lower + Vector3.UP, .4, RID(), true) and not travel.clear_path(w, lower - Vector3.UP, lower + Vector3.UP, .4, RID(), true))
	var drone := BotManager.Bot.new()
	drone.world = w
	drone.position = at + Vector3.UP * 3
	var goal := upper + Vector3.UP * 3
	for tick in 600:
		var point := drone._flight_goal(goal)
		drone.position = travel.fly(t, drone.position, (point - drone.position).limit_length(.06), .5, 2.4, 3.6, 1.0 / 60)
	_check("a drone detours to a pickup above two roads", drone.position.distance_to(goal) < .5)
	drone.free()
	var city := Game.city_state(w.key)
	var rows: Array = city.get("bundles", [])
	var heights: Array = city.get("bundle_heights", [])
	var bundles := w.bundles
	var before := bundles.all.size()
	bundles.store([[lower, [1,0,0,0,0]], [upper, [0,1,0,0,0]]])
	bundles.restore()
	_check("bundles on separate roads survive save and restore", bundles.all.size() >= before + 2 and bundles.closest(lower, .5) != null and bundles.closest(upper, .5) != null)
	while bundles.all.size() > before:
		var b := bundles.all.back() as ScrapBundles.Bundle
		bundles.recycle(bundles.take(b), b.kind)
	city.bundles = rows
	city.bundle_heights = heights
	chunk.deck = low
	chunk.deck_top = high
	var start := at + Vector3.LEFT
	var stop := travel.move(field, start, Vector3.RIGHT * 2, .45, .55, 1.9)
	_check("even a dash stops at the keg", stop.x < at.x - .6 and stop.x > start.x)
	_check("a taller step reaches the top", field.collide(at, .45, .77).y > at.y + .6)
	var embedded := travel.move(field, at + Vector3.LEFT * .6, Vector3.ZERO, .45, .55, 1.9)
	_check("overlap correction is gradual and outward", embedded.x < at.x - .6 and embedded.x >= at.x - .646)
	field.rot[0] = Quaternion(Vector3.UP, PI / 4)
	var diagonal := travel.move(field, start + Vector3.FORWARD, Vector3(2, 0, 2), .45, .55, 1.9)
	_check("a diagonal dash cannot cross rotated junk", diagonal.x < at.x or diagonal.z < at.z)
	var airborne := at + Vector3.UP * 2
	var across := travel.move(field, airborne + Vector3.LEFT, Vector3.RIGHT * 2, .45, .55, 1.9)
	_check("a jump above the keg clears it", across.x > at.x + .9)
	field.free()


func _run() -> void:
	await get_tree().process_frame
	await main.start("portland")
	var w: MetroWorld = main.world
	var t: MetroTrash = w.trash
	var s := w.stream
	_check("the city has its districts", w.def.zones.size() == 36)
	_check("the robot starts on dry ground at the base", main.player.position.y > w.water_level and w.yard.origin.distance_to(main.player.position) < 30)
	await _until(_quiet)

	if OS.get_cmdline_user_args().has("--works-test"):
		var works := w.works
		var robot := w.player
		var stop := w.open_outpost(0)
		var record := Game.record(w.key)
		record.get_or_add("outposts", {})["waterfront"] = "power"
		var home := robot.position
		robot.position = stop.position
		Game.watts = 2300
		_check("construction starts locked", works.quote().is_empty())
		for index in 3:
			for i in works.NEED[index]:
				record.restored[i] = true
			var action := "build_%d" % index
			_check("construction order offered", stop.choices().any(func(row): return row.action == action))
			stop.choose(robot, action)
			stop.choose(robot, action)
			_check("order executes once", works.stage == index + 1)
		_check("three orders paid", Game.watts == 0 and w.compound.throughput == 2 and robot.travel.connected())
		var drone := BotManager.Bot.new()
		drone.kind = "hauler"
		drone.player = robot
		drone.world = w
		add_child(drone)
		drone._hauler(0)
		_check("hauler gains a cargo platform", drone.platform != null and drone._radius >= 1.2)
		drone.queue_free()
		robot.travel.open = true
		robot.travel._process(.1)
		_check("rail list stays open without relay", robot.travel.open)
		robot.travel.open = false
		robot.carried = robot.capacity()
		robot.hopper[2] = robot.carried
		Input.action_press(robot.seat.act("magnet"))
		Input.action_press(robot.seat.act("punch"))
		robot._collect(.01)
		Input.action_release(robot.seat.act("punch"))
		Input.action_release(robot.seat.act("magnet"))
		_check("shredder clears half a hopper", is_equal_approx(robot.carried, robot.capacity() * .5))
		w.truck.own = true
		w.truck.put(stop.position + Vector3.RIGHT * 7, 0)
		w.truck.add(PackedFloat32Array([0, 0, 10, 0, 0]))
		works.freight()
		_check("the train accepts a parked truck", w.truck._tip >= 0)
		w.truck._wait_to_tip(Truck.TIP_TIME + .1)
		_check("freight unloads", w.truck.amount == 0)
		robot.spawn_at(home, 0)
		var targets := t.near(home, 36)
		_check("hydraulic test has a target", not targets.is_empty())
		if not targets.is_empty():
			var slot: int = targets[0]
			var center := t.center(slot)
			robot.position = center + Vector3.RIGHT
			robot._hydraulics(slot, center, center, 1e9)
			_check("hydraulic follow-up breaks the target", await _until(func(): return not t.alive[slot], 1))
			robot.spawn_at(home, 0)
		w.truck.tools.active = "claw"
		w.truck.tools.fire(robot)
		_check("the claw deploys", w.truck.tools.claw != null)
		works.call_atlas(robot, robot.position)
		_check("Atlas drops in", works.atlas.visible)
		await _until(func(): return w.truck.tools.claw == null and not works.atlas.visible, 8)
		_check("both arms retract", w.truck.tools.claw == null and not works.atlas.visible and works.cooldown > 0)
		await _reload_shift()
		_check("construction survives reload", main.world.works.stage == 3 and main.world.compound.throughput == 2)
		await _finish_short_test()
		print("WORKS FAILED" if _failed else "WORKS PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--landmark-test"):
		_check("eight distinct landmarks", w.landmarks.size() == 8)
		var robot := w.player
		for key in w.landmarks:
			var hall: Landmark = w.landmarks[key]
			robot.position = hall.position
			hall._process(1)
			robot.position = hall.position
			hall.work(robot)
			_check("buried switch " + key, not hall.job.on)
			var old := hall.site.left
			hall.site.left = hall.site.original * .74
			hall.work(robot)
			_check("opened " + key, hall.job.on)
			hall.site.left = old
			if key == "downtown":
				_check("the roof holds the robot", is_equal_approx(w.trash.support(robot.position), hall.deck_y))
				hall.work(robot)
				_check("ride back down", robot.position.y < hall.deck_y - 9)
			if key == "goose_hollow":
				hall._scored(0, 1, null)
				_check("no machine points", hall.score == 0 and hall.round_left == 30)
		robot.spawn_at(w.def.spawn, 0)
		robot._collect(.01)
		_check("the scout follows", robot.scout != null)
		w.truck.tools.active = "monitor"
		w.truck.tools.fire(robot)
		_check("fire monitor spends charge", w.truck.tools.power == 85)
		await _reload_shift()
		_check("all landmark rewards persist", main.world.landmarks.values().all(func(h): return h.job.on) and main.world.has_node("Salmon"))
		await _finish_short_test()
		print("LANDMARK FAILED" if _failed else "LANDMARK PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--ferry-test"):
		var dock := w.open_outpost(0)
		var boat := w.ferry
		await _go(dock.position.x, dock.position.z)
		var robot := w.player
		var charge: float = robot.battery
		boat.cross(dock, robot, dock.position)
		await _until(func(): return boat.elapsed > 3, 30)
		_check("the robot rides over actual water", robot.on_ferry and w.is_water(robot.position.x, robot.position.z) and boat.position.x > boat.WEST.x and robot.battery == charge)
		await _until(func(): return not boat.sailing, 35)
		_check("the ferry releases at the requested stop", not robot.on_ferry and robot.position.distance_to(dock.position) < 5 and not boat.visible)
		await _finish_short_test()
		print("FERRY FAILED" if _failed else "FERRY PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--local-test"):
		await _local_checks(w)
		await _finish_short_test()
		print("LOCAL FAILED" if _failed else "LOCAL PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--lesson-test"):
		await _lessons(w)
		await _finish_short_test()
		print("LESSONS FAILED" if _failed else "LESSONS PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--post-test"):
		await _post_checks(w)
		await _finish_short_test()
		print("OUTPOST FAILED" if _failed else "OUTPOST PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--bed-test"):
		_bed_checks(w)
		main.store()
		MetroSave.finish()
		main._drop_world()
		await get_tree().process_frame
		_check("bed save loads", Game.load_game())
		await main._load_city("portland")
		var restored: Truck = main.world.truck
		_check("bin and pickup policy survive reload", not restored.pickup and restored.bin.left > 0 and restored.bin.cargo[2] == 700 and restored.amount == 300)
		var queued: float = main.world.compound.queued
		restored.bin.tick(restored, 100)
		restored.bin.tick(restored, 100)
		_check("one pickup per bin", is_equal_approx(main.world.compound.queued - queued, 700.0) and restored.bin.snapshot().is_empty())
		_check("immediate save sees the cargo exactly once", Game.city_state().truck.bin.is_empty() and Game.compound.queue[2] >= 700)
		await _finish_short_test()
		print("BED FAILED" if _failed else "BED PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--diary-route"):
		await _diary_route(w)
		await _finish_short_test()
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--bed-routes"):
		await _bed_routes(w)
		await _finish_short_test()
		Game.quit_game(_failed)
		return
	_contacts(w)
	if OS.get_cmdline_user_args().has("--contact-test"):
		_rally_routes(w)
		_pickup_route(w)
	if OS.get_cmdline_user_args().has("--trip-test"):
		_diary_test(w)
		_trip_test(w)
		await _finish_short_test()
		print("TRIP FAILED" if _failed else "TRIP PASSED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--fleet-test"):
		_fleet(w)
		main.store()
		MetroSave.finish()
		main._drop_world()
		await get_tree().process_frame
		_check("Fleet save loads", Game.load_game())
		await main._load_city("portland")
		var restored: Truck = main.world.truck
		_check("cargo, compressed volume and capacitor survive (%f, %f, %f)" % [restored.amount,restored.volume(),restored.tools.power], is_equal_approx(restored.amount, 30.0) and is_equal_approx(restored.volume(), 20.0) and is_equal_approx(restored.tools.power, 60.0))
		restored.routes.dispatch(null)
		_check("laden hauler resumes its trip", restored.routes._jobs[0].back)
		restored.routes.drive(restored.routes._jobs[0], 2000)
		_check("unloads once at the compound", not Game.city_state().has("hauler0") and main.world.compound.queued >= 11.9)
		await _finish_short_test()
		print("FLEET PASSED" if not _failed else "FLEET FAILED")
		Game.quit_game(_failed)
		return
	if OS.get_cmdline_user_args().has("--repair-test"):
		await _solar()
		await _garden()
		await _neighborhoods()
		await _detours()
		main.store()
		MetroSave.finish()
		_check("reload", Game.load_game())
		await main._load_city("portland")
		_check("solar survives a reload", main.world.school.job.on and main.world.school.lamps.visible)
		_check("garden survives a reload", main.world.garden.job.on and main.world.garden.plants != null)
		_neighborhood_reload(main.world)
		await _finish_short_test()
		print("REPAIR FAILED" if _failed else "REPAIR PASSED")
		Game.quit_game(_failed)
		return
	# The street cleanup belongs to both players and leaves district mass alone.
	var job := w.fountain
	var original := t.zone_mass[0]
	_check("the fountain starts dry", job.cleared == 0 and not job.visible)
	for i in t.near(main.player.position, 36):
		if job.counts(i):
			t.damage(i, 1e9, main.player.position, main.player)
			if job.cleared == YardFountain.GOAL - 1:
				_check("one piece left keeps the fountain dry", job.garden == null)
			if job.cleared == YardFountain.GOAL:
				break
	_check("the fountain flows after sixteen breaks", await _until(func(): return job.visible and job.garden != null, 4))
	_check("street scrap preserves district mass", t.zone_mass[0] == original)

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
	var checked := 0
	var drift := 0.0
	for i in t.near(spot, 25):
		var rid := t.bodies._body[i]
		if not rid.is_valid() or t.moving[i]:
			continue
		var pose: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
		drift = maxf(drift, pose.origin.distance_to(t.bodies._at(i).origin))
		checked += 1
	_check("static bodies follow the sinking heap (%d checked, %.3f m worst)" % [checked, drift], checked > 0 and drift < .01)
	if OS.get_cmdline_user_args().has("--contact-test"):
		await _overpass(w)
		await _finish_short_test()
		print("CONTACT FAILED" if _failed else "CONTACT PASSED")
		Game.quit_game(_failed)
		return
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

	await _cranes()
	await _solar()
	await _garden()
	await _neighborhoods()
	await _detours()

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
	var crane := w.cranes.all[0]
	var crane_was := [crane.own, crane.picks, snappedf(crane.lifted, .1), snappedf(crane.pile(), .1)]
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
	_check("the restored fountain survives reload", w.fountain.cleared == YardFountain.GOAL and w.fountain.visible)
	_check("the solar array survives reload", w.school.job.on and w.school.lamps.visible and w.school.rows[0].visible)
	_check("the planted garden survives reload", w.garden.job.on and w.garden.plants != null)
	_neighborhood_reload(w)
	_check("the truck still unlocks Fleet after loading", not Game.needs_truck("f_bed") and Game.rank("f_bed") == 1)
	_check("and the truck with its load (%.1f)" % cargo, w.truck.own and absf(cargo - load_) < .1 and load_ > 6.9)
	crane = w.cranes.all[0]
	var crane_is := [crane.own, crane.picks, snappedf(crane.lifted, .1), snappedf(crane.pile(), .1)]
	_check("and the crane with its pile (%s, was %s)" % [crane_is, crane_was], crane_is == crane_was and crane.own and crane.pile() > 1 and crane.state() == Crane.WORKS)
	_check("and a crane that nobody found stays hidden", w.cranes.known().size() == 1)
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
	Game.quit_game(mini(_failed, 1))


## Two players: neither can walk off, and who travels far takes the other along.
func _pair() -> void:
	var plan := TripPlan.new("s_haul")
	_check("starter fleet costs 205 W and three Chips", plan.watts == 205 and plan.chips == 3 and plan.cores == 0)
	_check("solo starter stats", Game.stat.carry == 20 and Game.stat.bot_bin == 8 and plan.stats.haulers == 1)
	var fourth := Game.derive({"s_bin": 4, "s_speed": 4})
	_check("bin and motor gains taper after three ranks", is_equal_approx(fourth.bot_bin, 33.75) and is_equal_approx(fourth.bot_speed, pow(1.25, 3) * 1.15))
	Game.skills = plan.ranks
	Controls.seat_players([0, 1])
	main._add_players()
	var w: MetroWorld = main.world
	var a: Player = main.players[0]
	var b: Player = main.players[1]
	await get_tree().process_frame
	var drones := w.bots.bots.filter(func(bot): return bot.kind == "hauler")
	_check("split screen grants two drones and larger bins", drones.size() == 2 and Game.stat.bot_bin == 15 and Game.derive({"s_haul": 2}).haulers == 3)
	if drones.size() == 2:
		a.near_base = false
		b.near_base = false
		a.carried = 12
		b.carried = 18
		for drone in drones:
			drone.position = a.position + Vector3.UP * 20
			drone._hauler(0)
		_check("drones split pickups, fuller hopper first", drones[0]._pickup == b and drones[1]._pickup == a)
		drones[1].state = "home"
		a.haul_wait = 5
		drones[0]._hauler(0)
		_check("a waiting player overtakes a fuller hopper", drones[0]._pickup == a)
		a.carried = 0
		b.carried = 0
	Game.skills = {}
	Game.recompute()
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
	for amount in [39, 40, 59, 60, 100]:
		Game.add_watts(amount - Game.watts)
		_check("Fleet waits for a working truck at %d W" % amount, not Game.buy("f_bed") and Game.watts == amount and not "f_bed" in Game.ready_upgrades())
	Game.toggle_pin("f_bed")
	Game.classic = true
	_check("Fleet pins sleep where there is no truck bay", Game.goal() != "f_bed" and not Game.uses_repair_money(Game.watts) and not Game.buy("f_bed"))
	Game.classic = false
	Game.add_watts(40 - Game.watts)
	_check("a Fleet pin protects the repair from automatic purchases", Game.goal() == "f_bed" and not Game.buy("d_pow") and Game.watts == 40)
	_check("the player can spend anyway", Game.buy("d_pow", true) and Game.watts == 32)
	Game.skills.erase("d_pow")
	Game.recompute()
	Game.add_watts(Truck.PRICE - Game.watts - 1)
	p.interact.poll()
	_check("a robot can repair the truck (%s)" % p.interact.best.get("text", ""), "Repair" in p.interact.best.get("text", ""))
	p.interact.use()
	_check("but not without Watts", not t.own)
	Game.add_watts(1)
	p.interact.use()
	_check("the repair costs its price", t.own and Game.watts < 1)
	Game.add_watts(60)
	t._repair(p)
	_check("a second repair prompt cannot charge again", is_equal_approx(Game.watts, 60.0))
	_check("repair unlocks the pinned bed", "f_bed" in Game.ready_upgrades() and Game.buy("f_bed") and Game.pin == "")
	t.put(Vector3(759.5, w.stream.ground(759.5, 1600), 1600), 0)
	await _go(759.5, 1612)
	var trail := p.way_home
	var plate := w.dropoff.to_global(Dropoff.PLATE)
	var parked := t.position
	p.battery = Game.stat.battery
	p.carried = p.capacity()
	p.hopper[0] = p.carried
	await _until(func(): return trail._unloading and not trail.way.is_empty(), 5)
	_check("the unloading trail leads to the nearer truck", trail.places().size() == 1 and t.takes(trail.places()[0]))
	t.amount = Truck.capacity()
	var sorting := Vector2(plate.x, plate.z)
	_check("a full truck redirects the trail to sorting", await _until(func(): return not trail.way.is_empty() and trail.way[-1].distance_to(sorting) < Unloader.PLATE_R, 5))
	t.amount = 0
	t.put(Vector3(759.5, w.stream.ground(759.5, 1500), 1500), 0)
	await get_tree().process_frame
	_check("sorting stays selected when the truck is farther away", trail.places() == [plate])
	t.put(parked, 0)
	_check("the trail switches back when the truck returns", await _until(func(): return trail._unloading and not trail.way.is_empty() and t.takes(trail.places()[0]), 5))
	p.take_from_hopper(p.carried)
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
		b.amount = Game.stat.bot_bin
		b.load_ = PackedFloat32Array([b.amount, 0, 0, 0, 0])
		var expected := t.amount + b.amount
		await _until(func(): return t.amount > expected - .1, 30)
		_check("a picker brings its full bin to the truck (%.1f)" % t.amount, t.amount > expected - .1)
	p.interact.poll()
	_check("a robot can drive it (%s)" % p.interact.best.get("text", ""), "Drive" in p.interact.best.get("text", ""))
	p.interact.use()
	_check("and sits in it", p.truck == t and not p.rig.visible)
	var was_third := p.cam.third
	p.cam.third = false
	t.leave(p)
	_check("getting out in first person restores the robot hands", await _until(func(): return p.cam.blend == 0 and p.cam.hands.visible, 2))
	t.enter(p)
	await get_tree().process_frame
	_check("boarding in first person hides the robot hands", not p.cam.hands.visible)
	p.cam.third = true
	await get_tree().process_frame
	p.cam.toggle()
	await get_tree().process_frame
	var eye := t._shown.to_local(p.cam.cam.global_position)
	_check("the driver looks over the hood, clear of the windshield", eye.z < -2.85 and eye.z > -3.6 and eye.y > 1.8 and eye.x < 0)
	t.put(t.position, PI / 2)
	await get_tree().process_frame
	_check("first person follows a turn immediately", p.cam.aim_dir().dot(-t._shown.global_basis.z) > .95)
	t.put(t.position, 0)
	t.speed = -4
	await get_tree().process_frame
	_check("reverse looks past the tailgate", t._shown.to_local(p.cam.cam.global_position).z > 3 and p.cam.aim_dir().dot(t._shown.global_basis.z) > .95)
	Game.skills["f_trailer"] = 1
	Game.recompute()
	t.speed = -4
	await get_tree().process_frame
	_check("reverse looks past the trailer", t._shown.to_local(p.cam.cam.global_position).z > TruckTools.TRAILER_OFFSET + 3 and p.cam.aim_dir().dot(t._shown.global_basis.z) > .95)
	Game.skills.erase("f_trailer")
	Game.recompute()
	t.speed = 0
	await get_tree().process_frame
	_check("the driver faces forward again", p.cam.aim_dir().dot(-t._shown.global_basis.z) > .95)
	p.cam.toggle()
	await get_tree().process_frame
	_check("third person returns behind the bed", t._shown.to_local(p.cam.cam.global_position).z > 3 and p.cam.aim_dir().dot(-t._shown.global_basis.z) > .95)
	p.cam.third = was_third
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


## Every site is a place where a crane can stand and has work. Then the first one: find it, dig it out, power it, let it work near and far.
func _cranes() -> void:
	var w: MetroWorld = main.world
	var p: Player = main.player
	var t := w.metro
	var all := w.cranes
	var base := w.yard.origin
	_check("eight cranes stand in the city, all more than 1 km from the base", all.all.size() == 8 and all.all.all(func(c): return c.position.distance_to(base) > 1000))
	_check("nobody knows one at the start", all.known().is_empty())
	var bad := []
	for c in all.all.slice(1):      # from outside of what a player sees, so that it stays hidden
		await _go(c.position.x + Crane.FIND + 12, c.position.z)
		await _until(func(): return c._next == c._keys.size(), 20)
		bad += _site_faults(c)
	_check("each has open ground, a pile over its foot and much in its reach %s" % [bad], bad.is_empty())
	_check("walking past at 60 m does not find one", all.known().is_empty())

	var c := all.all[0]
	await _go(c.position.x + 4, c.position.z)
	await _until(func(): return c._next == c._keys.size(), 20)
	bad = _site_faults(c)
	_check("so has the first one %s" % [bad], bad.is_empty())
	await _until(func(): return c.seen, 5)
	_check("a robot beside it finds it, buried", c.state() == Crane.BURIED and c.dug == 0 and all.known().size() == 1)
	_check("a buried crane has no switch", all.offer(p).is_empty())
	# Break only a part, then the rest.
	var foot := Array(c._at_foot)
	for n in foot.slice(0, foot.size() / 4):
		_smash(c, n)
	await _until(func(): return c.dug > 0, 5)
	_check("its foot comes free step by step (%.2f)" % c.dug, c.dug > 0 and c.dug < 1 and not c.free)
	for n in foot:
		_smash(c, n)
	await _until(func(): return c.free, 5)
	_check("then it can be powered", c.state() == Crane.READY)
	await _until(_quiet)
	await _go(c.position.x + 3, c.position.z)
	for i in w.scrap.MAX:      # what was broken here must not count as the work of the crane
		if w.scrap.state[i] != 0:
			w.scrap.remove(i)
	for b_: ScrapBundles.Bundle in w.bundles.all.duplicate():
		if b_.position.distance_to(c.position) < 60:
			w.bundles.recycle(w.bundles.take(b_), b_.kind)
	Game.watts = all.price() - 1
	all.offer(p).run.call()
	_check("but not without %d W" % all.price(), not c.own)
	Game.add_watts(1)
	var first := all.price()
	all.offer(p).run.call()
	_check("the power costs its price", c.own and Game.watts < 1 and c.state() == Crane.WORKS)
	_check("and the next one costs more (%d W, was %d W)" % [all.price(), first], all.price() > first * 1.5)

	# One grab in real time.
	var us := Time.get_ticks_usec()
	for k in 10:
		c.choose()
	print("a crane chooses in %.2f ms" % ((Time.get_ticks_usec() - us) / 10000.0))
	Engine.time_scale = 4
	var left := t.alive_total
	await _until(func(): return Array(c.load_).any(func(u): return u > 0), 40)
	var held := Array(c.load_).reduce(func(a, b): return a + b, 0.0) as float
	_check("the claw takes trash (%.0f units)" % held, held >= 1 and c.pile() == 0 and c.rig._cargo.get_child_count() > 0)
	var saved := all.in_claws()
	_check("which a save would keep", saved.any(func(e): return Array(e[1]).any(func(u): return u > 0)))
	await _until(func(): return c.pile() > 0, 40)
	Engine.time_scale = 1
	_check("and puts it on its pile (%.1f of %.1f)" % [c.pile(), held], absf(c.pile() - held) < .1 and absf(c.lifted - held) < .1)
	_check("the pile lies beside the crane, in reach of a robot", c.drop.distance_to(c.position) < 9 and c.pile() == w.bundles.closest(c.drop, 4).total)
	_check("trash outside of a heart does not count for its district", t.alive_total == left or _in_heart(c))

	# The last part of a heart is for the players.
	var key := c._keys[0]
	var chunk := w.stream.chunk_at((key.x + .5) * CityStream.CHUNK, (key.y + .5) * CityStream.CHUNK)
	var z := chunk.zone[key.z]
	var was := [chunk.heart[key.z], t.zone_mass[z]]
	chunk.heart[key.z] = 1
	t.zone_mass[z] = t.zone_mass0[z] * .2
	var yes := c._allowed(0)
	t.zone_mass[z] = t.zone_mass0[z] * .14
	_check("it leaves a heart alone from 85 % on", yes and not c._allowed(0))
	chunk.heart[key.z] = was[0]
	t.zone_mass[z] = was[1]

	# While nobody is near.
	await _go(base.x + 6, base.z)
	var had := c.pile()
	var picks := c.picks
	c.due = 0
	await _until(func(): return c.due > .2, 10)
	_check("away from it, only the time counts", c.due > .2 and c.pile() == had and not c.here())
	c.due = Crane.CYCLE * 4.5
	_check("the map tells about how much there will be (%.0f)" % c.expected(), c.expected() > had)
	await _go(c.position.x + 3, c.position.z + 14)
	await _until(func(): return c.due < Crane.CYCLE, 10)
	_check("back again, it has done %d grabs (%.0f units)" % [c.picks - picks, c.pile()], c.picks - picks in [4, 5] and c.pile() > had + 4)
	c.due = Crane.CYCLE * 500
	await _until(func(): return c.state() == Crane.FULL and c.due == 0, 20)
	_check("it stops when its pile is full (%.0f)" % c.pile(), c.pile() >= Crane.MOST and c.pile() < Crane.MOST + 80)
	var stands := c.picks
	c.t = 0
	await _until(func(): return c.picks > stands, 3)
	_check("and waits", c.picks == stands)
	# Take most of it away, as a truck would.
	var b := w.bundles.closest(c.drop, 4)
	for m in 5:
		b.units[m] *= .1
	b.total *= .1
	await _until(func(): return c.t > 0, 5)
	_check("it goes on when there is room", c.state() == Crane.WORKS and c.t > 0)
	var f := MetroFinder.new(w)
	f.find(t, c.position + Vector3(-12, 0, 0), [c.position + Vector3(12, 0, 0)] as Array[Vector3])
	await _until(func(): return not f.busy())
	_check("bots walk around it", f.way.size() > 1 and Array(f.way).all(func(q): return Vector2(q.x - c.position.x, q.y - c.position.z).length() > 1.4))


func _in_heart(c: Crane) -> bool:
	for k in c._keys:
		if main.world.stream.chunk_at((k.x + .5) * CityStream.CHUNK, (k.y + .5) * CityStream.CHUNK).heart[k.z]:
			return true
	return false


func _smash(c: Crane, n: int) -> void:
	var t: MetroTrash = main.world.trash
	var b: MetroTrash.Block = t.blocks.get(c._keys[n >> 10])
	if b and t.alive[b.number * 1024 + (n & 1023)]:
		t.damage(b.number * 1024 + (n & 1023), 1e9, c.position + Vector3.UP)


func _site_faults(c: Crane) -> Array:
	var s: CityStream = main.world.stream
	var out := []
	for q: Vector3 in [c.position, c.drop]:
		for x in range(-3, 4):
			for z in range(-3, 4):
				var chunk := s.chunk_at(q.x + x, q.z + z)
				var u := int(q.x + x - chunk.at.x * CityStream.CHUNK)
				var v := int(q.z + z - chunk.at.y * CityStream.CHUNK)
				if chunk.data.built[(v * 128 + u) >> 3] >> (u & 7) & 1 and not c.id + " is in a house" in out:
					out.append(c.id + " is in a house")
				if s.ground(q.x + x, q.z + z) < main.world.water_level and not c.id + " is in the water" in out:
					out.append(c.id + " is in the water")
	if c.had < 100:
		out.append("%s has %.0f units at its foot" % [c.id, c.had])
	var units := 0.0
	for cell in c._cells:
		for n: int in c._cells[cell]:
			if c.place_of(n).is_finite():
				units += Data.TIER_UNITS[c._tier(n) - 1]
	if units < 2000:
		out.append("%s has %.0f units in reach" % [c.id, units])
	return out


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


func _solar() -> void:
	var w: MetroWorld = main.world
	var site := w.school
	var at := site.position
	await _go(at.x, at.z)
	var p: Player = main.player
	for i in w.metro.near(at, 6):
		w.metro.damage(i, 1e9, at, p)
	await _until(_quiet)
	_check("the switch is reachable from the street", not site.offer(p).is_empty())
	for id in SchoolSolar.NEED:
		Game.compound.machines[id] = Game.new_machine()
		for i in SchoolSolar.NEED[id]:
			Game.compound.machines[id].blocks.append({"units": 20.0, "watts": 25.0})
	Game.compound.machines.foundry.blocks.append({"units": 20.0, "watts": 25.0})
	var extra := w.compound.lift("foundry")
	var held := w.compound.lift("foundry")
	var watts := Game.watts
	site.work(p)
	_check("deliveries leave lifted blocks alone and pay no Watts", not held.is_empty() and site.remaining("foundry") == 1 and site.remaining("glass_furnace") == 0 and Game.watts == watts)
	site.work(p)
	_check("the last ingot is required", not site.job.on and not site.ready_to_build())
	w.compound.put_back(held)
	w.compound.put_back(extra)
	site.work(p)
	_check("full racks supply the roof, the player switches it on", site.ready_to_build() and not site.job.on)
	var income := Game.passive_income()
	site.work(p)
	site.work(p)
	_check("the school pays once", site.job.on and is_equal_approx(Game.passive_income(), income + SchoolSolar.RATE))
	_check("a spare ingot stays on the rack", w.compound.on_rack("foundry").size() == 1)
	_check("the windows come on", await _until(func(): return site.lamps.visible, 4))
	await _until(func(): return p.flight == null, 6)


func _garden() -> void:
	var w: MetroWorld = main.world
	var g := w.garden
	var p: Player = main.player
	var at := g.position
	await _go(at.x, at.z)
	for i in w.metro.near(at, 7):
		w.metro.damage(i, 1e9, at, p)
	await _until(_quiet)
	var centre := Vector2(at.x, at.z)
	_check("garden starts empty", g.plants == null and g.speed(centre) == 1.0)
	_check("garden path sits on dry ground", absf(w.stream.ground(at.x, at.z) - at.y) < .4 and not w.is_water(at.x, at.z))
	_check("garden reachable on foot", not g.offer(p).is_empty())
	for id in CommunityGarden.NEED:
		Game.compound.machines[id] = Game.new_machine()
		for i in CommunityGarden.NEED[id]:
			Game.compound.machines[id].blocks.append({"units": 20.0, "watts": 12.0})
		g.work(p)
		_check("delivery of " + id, g.remaining(id) == 0 and w.compound.on_rack(id).is_empty())
	_check("garden waits for planting", not g.job.on and g.ready_to_build())
	g.work(p)
	_check("planted beds", g.job.on and g.plants != null and g.plants.get_child_count() == 3)
	_check("growth doubles only within 80 m", g.speed(centre + Vector2(80, 0)) == 2.0 and g.speed(centre + Vector2(81, 0)) == 1.0)
	_check("solar stays on", w.school.job.on)


func _overpass(w: MetroWorld) -> void:
	var below := Vector3(1122, 2.8, 1452)
	main.player.spawn_at(below, 0)
	await w.arrive(main.player, below)
	var deck := w.stream.deck(below.x, below.z, 50)
	_check("the Portland overpass is loaded", is_finite(deck) and deck > below.y + 4)
	if not is_finite(deck):
		return
	var drone := BotManager.Bot.new()
	drone.world = w
	drone.position = Vector3(below.x, deck + 4, below.z)
	var above := drone.position
	for goal: Vector3 in [below + Vector3.UP * 3.62, above]:
		for tick in 3600:
			var point := drone._flight_goal(goal)
			var motion := (point - drone.position).limit_length(.1)
			drone.position = drone._travel.fly(w.trash, drone.position, motion, .5, 2.4, 6, 1.0 / 60)
			if drone.position.distance_to(goal) < .6:
				break
		_check("drone reaches %s around the Portland deck from the other level (ended %s)" % [goal, drone.position], drone.position.distance_to(goal) < .6)
	drone.free()
	for spot: Vector3 in [below, Vector3(1141.35, 8.47, 1458.14)]:
		main.player.spawn_at(spot, 0)
		var road := w.stream.deck(spot.x, spot.z, 50)
		_check("a road crosses above %s" % spot, is_finite(road) and road > spot.y)
		if not is_finite(road):
			continue
		for tier in 3:
			var lost := 0
			var bot := BotManager.Bot.new()
			bot.kind = "hauler"
			bot.player = main.player
			bot.world = w
			bot.tier = tier
			add_child(bot)
			for phase in 12:
				bot.position = Vector3(spot.x, road + 4, spot.z)
				bot._t = phase * TAU / 6
				bot._vel = 0
				bot._bypass = Vector3.INF
				bot._bypass_retry = 0
				for tick in 3600:
					bot._physics_process(1.0 / 60)
					if bot.position.distance_to(spot) < 7.5:
						break
				if bot.position.distance_to(spot) >= 7.5:
					lost += 1
			_check("idle hauler tier %d rejoins at %s (%d lost, last %s)" % [tier, spot, lost, bot.position], lost == 0)
			bot.free()


func _fleet(w: MetroWorld) -> void:
	var t := w.truck
	t.own = true
	t.store()
	Game.watts = 1e8
	Game.cores = 100
	Game.chips = 100
	Game.os = 4
	for id in ["f_bed","f_motor","f_bed","f_scoop","f_motor","f_plow"]:
		_check("buy "+id, Game.buy(id))
	for id in Data.SKILLS:
		if Data.SKILLS[id][0] == "fleet" and Game.rank(id) == 0:
			for i in Data.SKILLS[id][3]:
				_check("buy "+id, Game.buy(id))
	var kit := t.tools
	_check("six pickers and a trailer", kit.bots.size() == 6 and kit._trailer.visible)
	t.put(w.yard * Vector3(-8.6, 0, -8.4), w.yard.basis.get_euler().y + Truck.BAY_YAW)
	t.store()
	t._restore()
	_check("a saved trailer clears the old bay", t.position.distance_to(t.bay()) < .5 and kit._clear_trailer(kit._trailer.global_transform))
	t.put(Vector3(792, 10.6, 1648), 0)
	t._tow()
	_check("towing restores the hitch", kit._trailer.position.distance_to(t.position) < TruckTools.TRAILER_OFFSET + .5)
	for direction in [1, -1]:
		var start := t.position
		for tick in 45:
			t._roll(direction, 0, 1.0 / 60)
			kit.tick(1.0 / 60, null)
		_check("a towed truck drives in direction %d" % direction, t.position.distance_to(start) > .5)
		t.speed = 0
	for turn in [-1.0, -.5, .5, 1.0]:
		t._tow()
		for leg in [1, -1, 1, -1]:
			for tick in 45:
				t._roll(leg, turn * leg, 1.0 / 60)
				kit.tick(1.0 / 60, null)
			t.speed = 0
		var parked := t.position
		for gas in [1, -1]:
			for tick in 90:
				t._roll(gas, 0, 1.0 / 60)
				kit.tick(1.0 / 60, null)
			if parked.distance_to(t.position) > .5:
				break
		_check("truck can leave after turning %.1f at the bay (parked %s)" % [turn, parked], parked.distance_to(t.position) > .5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 124
	var stuck := 0
	for trial in 40:
		t._tow()
		for leg in (4 if trial < 30 else 10):
			var gas := rng.randi_range(0, 1) * 2 - 1
			var turn := rng.randf_range(-1, 1)
			for tick in rng.randi_range(20, 120):
				t._roll(gas, turn, 1.0 / 60)
				kit.tick(1.0 / 60, null)
		var parked := t.position
		for steer in [0, -1, 1]:
			for gas in [1, -1]:
				for tick in 120:
					t._roll(gas, steer, 1.0 / 60)
					kit.tick(1.0 / 60, null)
					if parked.distance_to(t.position) > .5:
						break
				if parked.distance_to(t.position) > .5:
					break
			if parked.distance_to(t.position) > .5:
				break
		if parked.distance_to(t.position) <= .5:
			stuck += 1
			print("wedged ", parked, " yaw ", t.yaw)
	_check("trailer escapes seeded turns (%d stuck)" % stuck, stuck == 0)
	kit._press = 0  # Start the independent press check with a fresh cycle.
	t.put(t.bay()+Vector3(25,0,0),0)
	t.add(PackedFloat32Array([40,0,0,0,0]))
	kit.tick(.1,null)
	_check("the mobile press keeps the material", t.volume() == 30 and t.amount == 40)
	kit.active = "f_artillery"
	kit.fire(main.player)
	kit.fire(main.player)
	_check("a shot spends power and cargo just once", kit.power == 60 and t.amount == 30 and kit._shots.size() == 1)
	var c := w.cranes.all[0]
	c.own = true
	w.bundles.pile_at(c.drop).collect(2,12)
	t.routes.dispatch(null)
	var job: Dictionary = t.routes._jobs[0]
	_check("a powered crane has a road route", job.path != null)
	t.routes.drive(job,2000)
	_check("the crane load is in transit", c.pile() < .01 and Game.city_state().get("hauler0",{}).get("cargo",[]).has(12.0))


func _finish_short_test() -> void:
	main._drop_world()
	await get_tree().process_frame
	MetroSave.finish()
	for file in [Game.save_path, MetroSave.path("portland")]:
		DirAccess.remove_absolute(file)


func _neighborhoods() -> void:
	var w: MetroWorld = main.world
	var p: Player = main.player
	for site: NeighborhoodJob in [w.pipe, w.bell, w.siding]:
		var at := site.position
		await _go(at.x, at.z)
		_check(site.title + " stands on dry land", absf(w.stream.ground(at.x, at.z) - at.y) < .4 and not w.is_water(at.x, at.z))
		for i in w.metro.near(at, 12):
			w.metro.damage(i, 1e9, at, p)
		await _until(_quiet)
		p.position = at
		if site == w.pipe:
			site.work(p)
			_check("follow the pipe in order", not site.job.has("opened"))
			for offset in RiverPipe.POINTS:
				p.position = at + offset
				site.work(p)
			_check("river water charges nearby robots", site.job.on and w.pipe.charges(at) and w.pipe.charges(p.position + Vector3.UP) and not w.pipe.charges(at + Vector3.RIGHT * 8))
			var low: float = Game.stat.battery * .1
			p.battery = low
			p._power(.1, 0.0)
			_check("the last valve charges and clears the partner warning below 30%", p.near_pad and p.battery > low and p.battery < Game.stat.battery * Player.LOW and not p.needs_charge())
			p.battery = Game.stat.battery
		elif site == w.bell:
			w.bell.phase = PI / 2
			site.work(p)
			_check("catch misses away from center", not site.job.on)
			site.work(p)
			_check("the bell steadies after two misses", w.bell.aligned())
			site.work(p)
			_check("bell surveys once per ring", site.job.on and p.scan_left > 0 and site.offer(p).is_empty())
		else:
			# Loose pieces can roll back into either bay after the initial
			# cleanup. Verify that both markers are open before testing sorting.
			for bay in PearlSiding.BAYS:
				for i in w.metro.near(at + bay, 2.0):
					w.metro.damage(i, 1e9, at, p)
			# A lethal blow on volatile junk starts a fuse. Let all resulting
			# blasts and secondary movement finish before interacting.
			await _until(_quiet)
			p.position = at
			for bay in PearlSiding.BAYS:
				_check("the siding bay is clear before sorting", w.metro.near(at + bay, 2.0).is_empty())
			p.hopper = PackedFloat32Array([0, 0, 2, 0, 0])
			p.carried = 2
			site.work(p)
			_check("glass bay refuses metal", p.carried == 2 and site.job.delivered.is_empty())
			p.position = at + PearlSiding.BAYS[0]
			site.work(p)
			site.work(p)
			_check("metal bay takes one unit once", p.carried == 1 and p.hopper[2] == 1)
			p.position = at + PearlSiding.BAYS[1]
			p.hopper[3] = 1
			p.carried += 1
			site.work(p)
			_check("both materials open the siding", site.job.on and w.siding.car.visible)
			site.work(p)
			_check("siding ships the remaining load", p.carried == 0 and p.hopper[2] == 0)


func _neighborhood_reload(w: MetroWorld) -> void:
	_check("pipe, bell and siding survive reload", w.pipe.charges(w.pipe.position) and w.pipe.water.visible and w.bell.job.on and w.siding.car.visible)
	_check("all detours stay on the map after reload", w.stops.size() == RoadsideStop.LOCATIONS.size() and w.stops.all(func(stop): return stop.known() and stop.job.on and stop.signpost.visible))


func _detours() -> void:
	var w: MetroWorld = main.world
	var p: Player = main.player
	for stop in w.stops:
		var at := stop.position
		await _go(at.x, at.z)
		_check(stop.title + " is on dry ground", absf(w.stream.ground(at.x, at.z) - at.y) < .35 and at.y > w.water_level)
		p.position = at
		stop._process(.1)
		_check(stop.title + " appears on approach", stop.known() and stop.job.get("approached", false) and stop.signpost.visible)
		p.interact.poll()
		_check(stop.title + " can be used without clearing the street", p.interact.best.get("text") == stop.action)
		p.interact.use()
		stop.work(p)
		_check(stop.title + " is permanent", stop.job.on and stop.offer(p).is_empty())
		if stop.kind in [RoadsideStop.Stop.POWER, RoadsideStop.Stop.WIND]:
			_check("the outlet charges locally", stop.charges(at) and not stop.charges(at + Vector3.RIGHT * 7))
		elif stop.kind == RoadsideStop.Stop.CAMERA:
			_check("the camera is on its tripod under the bridge", stop.fixture.position.y > 1.9 and w.stream.deck(at.x, at.z, 100) > at.y + 4)
		elif stop.kind == RoadsideStop.Stop.LANE:
			_check("lane has one pair of lights per marker", stop.get_child_count() >= 30 and w.stream.kind(RoadsideStop.EXIT.x, RoadsideStop.EXIT.z) == CityStream.ASPHALT)
		p.position = at + Vector3.RIGHT * 80
		stop._process(.1)
		p.position = at
		stop._process(.1)
		_check("return to " + stop.title, stop.job.get("returned", false))


func _pinned_goals(w: MetroWorld) -> void:
	var tree: SkillTree = main.tree
	var line := GoalLine.new()
	Game.pin = "d_slam"
	Game.watts = 120
	Game.cores = 1
	var plan := TripPlan.pinned()
	_check("Slam includes all five ranks", plan.actions.size() == 6 and plan.watts == 198 and plan.cores == 1 and plan.shortfall() == "Short by 78 W")
	for r in 5:
		tree.open(main.player.seat, main.player)
		line.seen()
		_check("open on Fists %d without spending" % (r + 1), tree.cur == "d_pow" and Game.rank("d_pow") == r and line.label() == "Heavier Fists %d" % (r + 1) and line.ready and line.parts()[0][1] == Game.cost("d_pow"))
		tree._held = true
		tree.buy()
		_check("hold ends at the required rank", tree._held == (r < 4))
		tree.show_.hide_now()
		tree.visible = false
		_check("buy shared rank without losing goal", Game.rank("d_pow") == r + 1 and Game.pin == "d_slam" and TripPlan.pinned().shortfall() == "Short by 78 W")
		if r == 0:
			Game.save()
			_check("pin survives reload", Game.load_game() and TripPlan.pinned().focus() == "d_pow")
	tree.open(main.player.seat, main.player)
	line.seen()
	_check("stay on Slam with only 42 W", tree.cur == "d_slam" and Game.watts == 42 and not line.ready and line.parts().size() == 2)
	tree.visible = false
	Game.watts += 78
	Game.cores = 0
	line.seen()
	_check("last Core is still required", not line.ready and TripPlan.pinned().shortfall() == "Short by 1 Core")
	Game.cores = 1
	_check("exact route budget clears the pin", Game.buy("d_slam") and Game.pin == "" and Game.watts == 0 and Game.cores == 0)
	Game.skills.clear()
	Game.recompute()
	Game.pin = "f_convoy"
	plan = TripPlan.pinned()
	line.seen()
	_check("repair first with one bed rank shared by two paths", line.label() == "Repair truck" and plan.focus() == Game.pin and plan.actions.filter(func(a): return a.id == "f_bed").size() == 1)
	w.truck.own = true
	w.truck.store()
	plan = TripPlan.pinned()
	Game.watts = plan.watts
	Game.chips = plan.chips
	Game.cores = plan.cores
	for action in plan.actions:
		line.seen()
		var current := TripPlan.pinned()
		_check("next action is legal " + action.id, current.focus() == action.id and line.ready)
		if action.id == SkillTree.HUB:
			tree.open(main.player.seat, main.player)
			_check("hub shows the next tier and only Cores", tree.cur == SkillTree.HUB and line.parts().size() == 1 and line.parts()[0][1] == Data.OS_TIERS[Game.os].cores)
			tree.visible = false
			Game.install_os()
		else:
			Game.buy(action.id)
	_check("all three OS installs and shared ranks paid exactly once", Game.os == 4 and Game.pin == "" and Game.watts == 0 and Game.cores == 0 and Game.chips == 0)
	w.truck.own = false
	w.truck.store()
	Game.os = 1
	Game.skills.clear()
	Game.recompute()
	var shopper: Player = main.player
	var aimed := shopper.aim_item
	shopper.aim_item = -1
	_check("intact 70 HP practice pile gives ten scrap", "0.14 → 0.21" in TripPlan.new("d_pow").yield_hint(shopper))
	shopper.aim_item = aimed
	var first := Game.derive({"d_pow": 1})
	var preview := TripPlan.outcome("d_pow", first, null)
	_check("first upgrade distinguishes two common targets", "2 HP · 2 → 2" in preview and "6 HP · 6 → 4" in preview and "19 W total" in preview)
	_check("storage and pickup previews", "+7 units" in TripPlan.outcome("c_carry", Game.derive({"c_carry": 1}), null) and "0.6 m" in TripPlan.outcome("l_mag", Game.derive({"l_mag": 1}), null))
	var cell := Game.derive({"c_batt": 1})
	_check("walk estimate assumes a recharge", "70 s → 84 s" in TripPlan.outcome("c_batt", cell, null))
	var assist: bool = Game.settings.assist_battery
	Game.settings.assist_battery = true
	_check("battery assist has no countdown", "assist" in TripPlan.outcome("c_batt", cell, null))
	Game.settings.assist_battery = assist


func _trip_test(w: MetroWorld) -> void:
	var start_tree: SkillTree = main.tree
	start_tree.open(w.player.seat, w.player)
	_check("new robot starts with four purchases", start_tree._starter and start_tree.cur == "d_pow")
	start_tree._starter_select(3)
	_check("preview renders the next picker without buying it", start_tree.show_.preview and start_tree.show_.new_parts > 0 and Game.skills.is_empty())
	_check("starter picker has a chip price", start_tree.cur == "s_pick" and Game.chip_cost(start_tree.cur) == 1)
	start_tree._starter_select(4)
	start_tree._starter_accept()
	_check("full web is one choice away", not start_tree._starter and Game.skills.is_empty())
	start_tree.visible = false
	var panel := DistrictPanel.new()
	var truck := w.truck
	var old_pose := truck.transform
	truck.position = Vector3(1432, 0, 520)
	truck.rotation.y = PI
	truck.speed = 5
	var hint := panel.garden_hint(w, truck)
	_check("optional garden turnoff has a connected road", "Skaters’ Court" in hint and panel._extra > 0)
	truck.transform = old_pose
	truck.speed = 0
	var web: SkillTree = main.tree
	var reachable := [SkillTree.HUB]
	var index := 0
	while index < reachable.size():
		for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.UP]:
			web.cur = reachable[index]
			web._move(direction)
			if web.cur not in reachable:
				reachable.append(web.cur)
		index += 1
	_check("cardinal navigation reaches the entire web", reachable.size() == Data.SKILLS.size() + 1)
	web.cur = SkillTree.HUB
	for pair in Data.FORKS:
		var a := TripPlan.new(pair[0])
		var b := TripPlan.new(pair[1])
		_check("compare %s by role" % pair[0], a.result(3, main.player) != b.result(3, main.player))
	var arm := {"d_pow": 10, "d_pow2": 6, "d_big": 3, "d_wave": 1}
	for r in [4, 5, 6, 10]:
		arm.d_wavep = r
		_check("Wave %d against 900 HP" % r, TripPlan.wave_casts(Game.derive(arm), 900, 6, 0) == (2 if r == 4 else 1))
	_pinned_goals(w)
	var tree: SkillTree = main.tree
	Game.watts = Truck.PRICE
	Game.pin = "f_bed"
	_check("preview respects repair savings", "Reserving" in TripPlan.new("c_carry").guidance())
	Game.pin = ""
	tree.open(main.player.seat, main.player)
	tree.cur = "c_carry"
	tree._plan_open()
	tree._plan_click(tree._yard_tab().get_center())
	_check("yard includes every missing rank", tree._yard and tree._drills[0].ranks.d_pow == 5 and tree._drills[1].ranks.f_motor == 2 and tree._drills[1].repair)
	_check("forecast shows a district and keeps assembly gated", "Restore " in tree._next_core() and "Build the Disassembler" in tree._assembly())
	var trial := Vector2(540, tree.size.y - 50)
	tree._plan_click(trial)
	_check("loan can be tried without funds", tree._loan and Game.skills.is_empty() and Game.watts == Truck.PRICE)
	tree._plan_click(trial)
	_check("loan can be returned", not tree._loan)
	tree._plan_click(Vector2(tree.size.x * .5, 250))
	tree._plan_click(trial)
	tree._plan_click(Vector2(tree.size.x * .85, 250))
	_check("changing lanes returns the plow", tree._lane == 2 and not tree._loan and not w.truck.own)
	tree._plan_click(trial)
	tree._plan_click(Vector2(90, tree.size.y - 50))
	_check("opening OS hub leaves build intact", tree.cur == SkillTree.HUB and not tree._planning and not tree._loan and Game.os == 1 and Game.cores == 0 and Game.pin == "" and Game.skills.is_empty())
	Game.skills = {"f_plow": 2, "d_slam": 1}
	Game.os = Data.OS_TIERS.size()
	Game.recompute()
	tree._plan_open()
	tree._toggle_yard()
	tree._toggle_loan()
	_check("latest OS cannot be borrowed again", not tree._loan and tree._lane == 2)
	tree._yard_select(0)
	tree._toggle_loan()
	_check("installed slam cannot be borrowed again", not tree._loan)
	tree._yard_select(1)
	_check("broken truck still needs repair with max plow", tree._available() and tree._drills[1].watts == Truck.PRICE and tree._drills[1].repair)
	Game.compound.machines["disassembler"] = 1
	Game.chips = Data.CORE_CHIPS
	_check("assembly forecast opens with the machine and chips", "Ready" in tree._assembly())
	Game.compound.machines.erase("disassembler")
	Game.chips = 0
	Game.os = 1
	Game.skills.clear()
	Game.recompute()
	tree.cur = "c_carry"
	tree._plan_open()
	tree._plan_pin()
	_check("pin from planner without spending", Game.pin == "c_carry" and Game.watts == Truck.PRICE and Game.skills.is_empty())
	tree._plan_focus()
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = tree._to_screen(tree.pos["c_carry"])
	tree._gui_input(release)
	_check("releasing over a node after leaving the planner cannot buy it", Game.skills.is_empty() and Game.watts == Truck.PRICE)
	tree.visible = false
	Game.pin = ""
	var bed := TripPlan.new("f_bed")
	_check("broken truck includes repair", bed.repair and bed.watts == 100)
	w.truck.own = true
	w.truck.store()
	bed = TripPlan.new("f_bed")
	var hopper := TripPlan.new("c_carry")
	_check("compare storage paths", hopper.watts == 10 and bed.watts == 60 and Truck.capacity_for(hopper.stats, hopper.ranks) == 280 and Truck.capacity_for(bed.stats, bed.ranks) == 420)
	_check("no change at one hit", TripPlan.hits(hopper.stats, 1, 1, 0) == 1)
	var total := 0
	for id in ["d_pow", "d_pow2", "d_big", "d_rate", "c_batt", "c_eff", "c_batt2", "c_carry", "c_carry2", "f_bed", "f_compact", "f_trailer", "f_scoop", "f_vacuum", "s_hive", "s_over", "d_sledge", "d_flurry", "c_jug", "c_cour", "b_storm", "b_rewild", "l_smelt", "l_over"]:
		Game.skills.clear()
		Game.recompute()
		Game.os = 1
		for r in Data.SKILLS[id][3]:
			var plan := TripPlan.new(id)
			Game.watts = plan.watts
			Game.chips = plan.chips
			Game.cores = plan.cores
			for tier in range(Game.os, plan.os):
				_check("OS cost", Game.install_os())
			for key in plan.ranks:
				for n in range(Game.rank(key), plan.ranks[key]):
					_check("install " + key, Game.buy(key))
			_check("preview matches %s rank %d" % [id, r + 1], Game.stat == plan.stats and is_zero_approx(Game.watts) and Game.chips == 0 and Game.cores == 0 and Truck.capacity() == Truck.capacity_for(plan.stats, plan.ranks))
			total += 1
	print("Compared %d ranks" % total)
	Game.skills.clear()
	Game.first_doctrine = ""
	Game.recompute()
	Game.watts = 10000
	Game.cores = 20
	for i in 5:
		Game.buy("d_pow")
	Game.buy("d_slam")
	var before := [Game.watts, Game.cores, Game.skills.duplicate()]
	_check("buy the first doctrine", Game.buy("d_sledge"))
	var other := TripPlan.new("d_flurry")
	_check("the other doctrine offers free undo first", "Undo" in other.guidance())
	_check("preview both without spending", other.alternate and not other.ranks.has("d_sledge") and Game.rank("d_sledge") == 1 and Game.rank("d_flurry") == 0)
	Game.save()
	_check("free undo restores only the choice after reload", Game.load_game() and Game.undo_doctrine("d_sledge") and before == [Game.watts, Game.cores, Game.skills])
	_check("switch once", Game.buy("d_flurry"))
	Game.save()
	_check("no second refund after reload", Game.load_game() and not Game.undo_doctrine("d_flurry"))


## Sample the same six-metre swath along each mapped road, once per item.
## These are upper bounds for a clean run, not a simulation of driving collisions.
func _bed_routes(w: MetroWorld) -> void:
	var t := w.truck
	var bay := Vector2(t.bay().x, t.bay().z)
	for goal in [Vector2(722, 1120), Vector2(-144, 816), Vector2(1248, 408)]:
		var seen := {}
		var cargo := 0.0
		var samples := []
		for end in [goal, bay]:
			var route := TruckPilot.to(w.stream, bay if end == goal else goal, end)
			for d in range(0, ceili(route.metres()), 4):
				var at := t.routes.place(route, d)
				main.player.position = at
				if not w.metro.around_ready(at):
					if not await _until(func(): return w.metro.around_ready(at), 10):
						_check("route streamed at " + str(at), false)
						return
				at.y = w.stream.ground(at.x, at.z)
				var deck := w.stream.deck(at.x, at.z, 100)
				if deck > at.y:
					at.y = deck
				for i in w.metro.near(at, 3):
					var block := w.metro.by_number[i >> 10]
					var key := Vector4i(block.key.x, block.key.y, block.q, i & 1023)
					var tier: int = Data.trash[w.metro.type[i]].tier
					if tier <= 3 and not seen.has(key):
						seen[key] = true
						cargo += Data.TIER_UNITS[tier - 1] * .3
			samples.append(cargo)
			if end == goal:
				cargo += 280
				samples.append(cargo)
		print("BED ", goal, " arrival, departure, return ", samples)
		for rank in [0, 4, 8]:
			var ranks := {"f_bed": rank, "c_carry": rank}
			var stats := Game.derive(ranks)
			var bed := Truck.capacity_for(stats, ranks)
			var hybrid: float = bed * (1 + .1 * (stats.carry / Data.BASE.carry - 1))
			print("rank ", rank, " bed ", bed, " hybrid ", hybrid, " trips ", ceili(cargo / bed), " / ", ceili(cargo / hybrid))


func _bed_checks(w: MetroWorld) -> void:
	var t := w.truck
	t.own = true
	t.store()
	for r in Truck.BED.size():
		var robot := {"c_carry": 8, "c_carry2": 12, "c_jug": 1, "f_bed": r}
		_check("independent bed rank %d" % r, Truck.capacity_for(Game.derive(robot), robot) == Truck.BED[r])
	Game.skills = {"c_carry": 1, "f_bed": 1}
	Game.watts = 0
	Game.save()
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	old.erase("bed_rewire")
	var f := FileAccess.open(Game.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	_check("old cargo build earns a free rewire", Game.load_game() and Game.bed_rewire)
	Game.respec()
	_check("all 70 Watts refunded", Game.watts == 70 and not Game.bed_rewire)
	Game.buy("c_carry")
	Game.save()
	_check("free rewire stays spent", Game.load_game() and not Game.bed_rewire)
	Game.respec()
	_check("normal refunds resume", is_equal_approx(Game.watts, 68.5))
	t.put(t.bay() + Vector3.RIGHT * 25, 0)
	var side := t.to_global(Vector3(6, 0, 0))
	_check("starter bed requires close unloading", not t.takes(side))
	Game.skills = {"f_bed": 2}
	Game.recompute()
	_check("rank two extends the sides only", t.takes(side) and not t.takes(t.to_global(Vector3(0, 0, 8))))
	t.add(PackedFloat32Array([0, 0, 598, 0, 0]))
	var p: Player = main.player
	p.carried = 0
	p.hopper.fill(0)
	p.unloader._deliver(PackedFloat32Array([0, 0, 10, 0, 0]), t)
	_check("overflow stays with the robot", t.amount == 600 and is_equal_approx(p.carried, 8) and is_equal_approx(p.hopper[2], 8))
	_check("no early dispatch", not t.bin.detach(t))
	Game.skills = {"f_bed": 4}
	Game.recompute()
	t.add(PackedFloat32Array([0, 0, 400, 0, 0]))
	t.speed = 4
	_check("no moving dispatch", not t.bin.detach(t))
	t.speed = 0
	t.pickup = false
	_check("one 700-unit bin", t.bin.detach(t) and not t.bin.detach(t) and t.amount == 300 and t.bin.cargo[2] == 700)
	Game.skills.clear()
	Game.recompute()
	_check("overfull cargo retained after rewire", t.room() == 0 and t.amount == 300)


func _reload_shift() -> void:
	main.leave()
	MetroSave.finish()
	main._drop_world()
	await get_tree().process_frame
	_check("shift save loads", Game.load_game())
	await main.start("portland")


func _crew_stops(w: MetroWorld, post: DistrictOutpost) -> void:
	var t := w.truck
	var manager := w.bots
	var queued := w.compound.queued
	for kind in ["picker", "hauler"]:
		manager._add(kind, 0)
		var bot := manager.bots.back() as BotManager.Bot
		bot.state = "home"
		bot.amount = 2
		bot.load_[2] = 2
		bot.position = post.position
		_check("%s prefers a nearby bin relay over the truck" % kind, bot.home() == post.position and not bot._far_from_home())
		bot.position = t.to_global(Vector3(-2, 0, .2))
		var dock := bot.home()
		_check("%s prefers the nearer truck" % kind, bot._stops[dock] == t)
		bot._dock = dock
		t.speed = 2
		_check("%s switches when the truck leaves" % kind, bot.home() == post.position)
		t.speed = 0
		t._tip = 0
		_check("%s skips a tipping truck" % kind, bot.home() == post.position)
		t._tip = -1
		bot.amount = t.room() + 1
		_check("%s needs room for the whole load" % kind, bot.home() == post.position)
		bot.amount = 2
		bot.position = post.position
		bot.profile.loads = 19
		var chips := Game.chips
		if kind == "picker":
			bot._picker(1.0 / 60)
		else:
			bot.position += Vector3.UP * 3.4
			bot._hauler(1.0 / 60)
		_check("%s delivers through the outpost exactly once" % kind, bot.amount == 0 and is_equal_approx(w.compound.queued - queued, 2) and t.amount == 0)
		_check("%s earns a Chip on its twentieth delivery" % kind, Game.chips == chips + 1 and bot.profile.loads == 20)
		_check("the first find rides on the robot", bot.topper != null and bot.profile.get("topper") == 2)
		bot.profile.paint = 2
		bot.profile.topper = 1
		bot.refresh_badge()
		_check("a painted bot can wear a sprout", bot.topper != null and bot.badge.modulate == BotManager.INK[2] and bot._meshes[0].material_override.get_shader_parameter("crew_color") == BotManager.INK[2])
		queued = w.compound.queued
		manager.bots.erase(bot)
		bot.free()


func _post_checks(w: MetroWorld) -> void:
	var p: Player = main.player
	var z := 28
	for i in w.def.zones.size():
		var point := w.outpost_point(i)
		_check("%s has a dry local stop" % w.def.zones[i].name, w.zone_at(point.x, point.y) == i and not w.is_water(point.x, point.y))
	_check("no shortcuts on a fresh map", w.outposts.is_empty())
	w.school.job.on = true
	w.check_outposts()
	var local := w.zone_at(w.school.position.x, w.school.position.z)
	_check("finishing a local job opens its roof", w.outposts.has(local))
	var charger := w.outposts[local]
	await _go(charger.position.x, charger.position.z)
	for i in w.metro.near(charger.position, 5):
		w.metro.damage(i, 1e9, charger.position, p)
	await _until(_quiet)
	p.position = charger.position
	charger.choose(p, "power")
	p.battery = 1
	p._power(.1, 0)
	_check("charger does not take scrap", p.near_pad and p.battery > 1 and p.unloader.spot() == Vector3.INF)
	w.trash.zone_mass[z] = w.trash.zone_mass0[z] * .74
	w.check_outposts()
	var post := w.outposts[z]
	print("ST JOHNS ", post.position)
	post.choose(p, "bin")
	_check("cannot repair remotely", not post.repaired())
	await _go(post.position.x, post.position.z)
	p.position = post.position
	if post.blocked_by_scrap():
		post.choose(p, "bin")
		_check("clear the roof before repairing", not post.repaired())
	for i in w.metro.near(post.position, 5):
		w.metro.damage(i, 1e9, post.position, p)
	await _until(_quiet)
	p.position = post.position
	p.velocity = Vector3.ZERO
	p.travel.offer().run.call()
	_check("two service choices without relay tech", p.travel.open and p.travel.rows.size() == 2)
	if p.travel.rows.size() != 2:
		return
	p.travel.cur = 1
	p.travel._go()
	post.choose(p, "power")
	p._power(.1, 0)
	_check("bin only, first choice wins", not p.near_pad and p.unloader.spot() != Vector3.INF and not post.complete())
	Game.stat.relay = 1
	_check("no travel to partial projects", p.travel.places().all(func(row): return row.at != post.position))
	p.position = p.base_spot()
	var locked := w.open_outpost(1)
	Game.city_state().restored[1] = true
	w.add_pad(1)
	_check("undiscovered restored roof is absent from travel", not locked.repaired() and p.travel.places().is_empty())
	p.position = post.position
	var st := Game.city_state()
	st.restored[z] = true
	w.add_pad(z)
	_check("restoration adds both services", post.accepts() and post.charges())
	post.choose(p, "start")
	p.position = p.base_spot()
	# Separate the timing sample from the pile dropped by the demolition fixture.
	for bundle in w.bundles.all:
		if bundle.position.distance_to(post.position) < 10:
			bundle.position += Vector3.RIGHT * 20
	_check("only repaired and restored destination listed", p.travel.places().size() == 1 and p.travel.places()[0].name == "St. Johns")
	await _reload_shift()
	w = main.world
	p = main.player
	post = w.outposts[z]
	_check("resumed beside the project", post.contains(p.position) and post.is_start() and w.metro.around_ready(p.position))
	p.hopper.fill(0)
	p.hopper[0] = p.capacity()
	p.carried = p.capacity()
	var start := Engine.get_physics_frames()
	var emptied := await _until(func(): return p.carried < .001 and not p.unloader.busy() and p.unloader.flying.is_empty(), 45)
	var seconds := float(Engine.get_physics_frames() - start) / Engine.physics_ticks_per_second
	_check("a full hopper unloads at the restored outpost", emptied)
	print("OUTPOST unload %.2f s, stock speed %.2f m/s" % [seconds, Game.stat.speed])
	# Sensitivity model only. Twelve full loads in 20 minutes, level walking, no voluntary driving.
	for distance in [20, 40, 100]:
		var overhead: float = 12.0 * (seconds + 2.0 * distance / float(Game.stat.speed))
		print("OUTPOST model %d m, %.1f%% of 20 min walking and unloading" % [distance, overhead / 12.0])
	var t := w.truck
	t.own = true
	t.put(post.position + Vector3.RIGHT * 8, 0)
	_crew_stops(w, post)
	t.add(PackedFloat32Array([0, 0, 168, 0, 0]))
	var queued := w.compound.queued
	post.choose(p, "unload")
	post.choose(p, "unload")
	t._wait_to_tip(Truck.TIP_TIME + .1)
	_check("twelve hoppers ship once through the bin relay", t.amount == 0 and is_equal_approx(w.compound.queued - queued, 168.0))
	post.choose(p, "parcel")
	t.add(PackedFloat32Array([0, 0, 10, 0, 0]))
	Controls.seat_players([0, 1])
	main._add_players()
	var helper: Player = main.players[0]
	var partner: Player = main.players[1]
	helper.position = post.position + Vector3.RIGHT * 6
	partner.position = helper.position + Vector3.RIGHT
	helper.battery = 50
	partner.battery = 5
	partner.near_base = false
	partner.near_pad = false
	var offer := helper._share_offer()
	_check("a stranded partner can request power", not offer.is_empty())
	if offer:
		offer.run.call()
		_check("sharing preserves the sum of both batteries", partner.battery > 5 and helper.battery + partner.battery == 55)
	t.enter(main.players[1])
	t.enter(main.players[0])
	var deployed := t.tools.deployed
	Input.action_press(helper.seat.act("wave"))
	t._physics_process(1.0 / 60)
	Input.action_release(helper.seat.act("wave"))
	_check("passenger operates the truck tools", t.tools.deployed != deployed)
	await _reload_shift()
	t = main.world.truck
	_check("occupied truck cannot be towed", t.position.distance_to(t.bay()) > 60 and not t.tow_available())
	_check("driver order, passenger, parcel and load restored", t.riders == [main.players[1], main.players[0]] and t.amount == 10 and t.parcel == "st_johns")
	t.leave(main.players[0])
	Controls.seat_players([])
	await _reload_shift()
	t = main.world.truck
	_check("solo reload keeps a driver and the load", t.riders == [main.player] and t.amount == 10)
	Game.skills = {"f_auto": 1, "f_summon": 1}
	Game.recompute()
	t.add(PackedFloat32Array([Truck.capacity() - t.amount, 0, 0, 0, 0]))
	var parked := t.position
	await main.to_title()
	await get_tree().create_timer(2).timeout
	_check("auto return waits for Continue", main.world.truck.position.distance_to(parked) < 2)
	await main.start("portland")
	t = main.world.truck
	_check("Continue reboards the full truck at its saved location", t.riders == [main.player] and t.room() < .01 and t.position.distance_to(parked) < 2)
	Game.skills = {}
	Game.recompute()
	var before := Game.watts
	t.put(t.bay(), 0)
	t._wait_to_tip(1)
	t._wait_to_tip(1)
	_check("one parcel bonus", t.parcel.is_empty() and Game.watts == before + 12)
	t._wait_to_tip(10)
	t.leave(main.player)
	t.put(main.world.outposts[z].position, 0)
	t.add(PackedFloat32Array([10, 0, 0, 0, 0]))
	main.player.position = main.world.dropoff.position
	main.player.rebooted.emit()
	_check("base reboot points to the bay", main.hud._toasts.any(func(note): return note.text.contains("m away") and note.text.contains("truck bay")))
	t.request_tow(main.player)
	_check("tow requires a visit to the bay", t._confirm_by == 0)
	main.player.position = t.bay()
	t._process(0)
	_check("empty bay advertises recovery", t._beacon.visible and t.offer(main.player).text.contains("Recover Truck"))
	_check("tow lists only scrap on board", t.tow_warning() == "Leave 10 scrap at the truck's location")
	_check("tow charges per complete ten metres", Truck.tow_cost(109.9, 10000) == 20 and Truck.tow_cost(1000, 10000) == 110)
	_check("tow caps at whole Watts", Truck.tow_cost(5000, 209.99) == 20 and Truck.tow_cost(5000, 9.99) == 0)
	Game.watts = 200
	t.request_tow(main.player)
	_check("tow waits for confirmation", Game.watts == 200 and t.amount == 10 and t.position.distance_to(t.bay()) > 60)
	t.add(PackedFloat32Array([30, 0, 0, 0, 0]))
	t.tools.blocks[0] = 2
	t.parcel = "st_johns"
	t.request_tow(main.player)
	_check("changed cargo needs new consent", t.amount == 40 and t.tow_warning().contains("2 blocks") and t.tow_warning().contains("parcel (12 W)"))
	t.request_tow(main.player)
	t._process(0)
	_check("confirmed tow drops cargo", Game.watts == 180 and t.amount == 0 and t.position.distance_to(t.bay()) < 5 and t.tools.blocks[0] == 0 and t.parcel.is_empty())
	_check("bay clears after recovery", not t._beacon.visible and not t.tow_available())
	t.put(parked, 0)
	t.request_tow(main.player)
	_check("paid empty tow waits for confirmation", t.tow_available() and Game.watts == 180)
	t._confirm_by = 0
	t.request_tow(main.player)
	_check("expired quote requires another press", t.tow_available() and Game.watts == 180)
	Game.add_watts(30)
	t.request_tow(main.player)
	_check("passive income cannot raise the quote", Game.watts == 192 and not t.tow_available())
	t.put(parked, 0)
	Game.watts = 100
	t.request_tow(main.player)
	Game.add_watts(-80)
	t.request_tow(main.player)
	_check("lower balance reduces the charge", Game.watts == 18 and not t.tow_available())
	t.put(parked, 0)
	Game.watts = 0
	t.request_tow(main.player)
	_check("no Watts needed to recover an empty truck", not t.tow_available() and Game.watts == 0)


func _lessons(w: MetroWorld) -> void:
	var p: Player = main.player
	var t := w.truck
	var field := w.lessons
	var tf := w.metro
	t.own = true
	t.put(Vector3(795, w.height_at(795, 1627), 1627), 0)
	var at := t.position - t.basis.z * 2.5
	var keep := []
	for i in tf.near(at, 9):
		if not CleanupShift.inside(tf.center(i) - at, -t.basis.z) or not CleanupShift.safe_piece(Data.trash[tf.type[i]]):
			keep.append(i)
	for i in 12:
		field.sweep(t, .3)
	var marks := w.milestones as MetroMilestones
	_check("street sweep advances early goals", marks.firsts.get("units", 0) > 0)
	# Exercise the last two fields of a street patch without changing the live city.
	var street := w.stream.ways.find(1)
	var chunk := CityStream.Chunk.new()
	chunk.at = CityStream.FIRST + Vector2i(street % 464 / 4, street / 464 / 4)
	var patch := street % 4 + (street / 464 % 4) * 4
	chunk.left.resize(256)
	chunk.left[patch * 16 + 1] = 1
	var chips := Game.chips
	var remaining := int(not marks.firsts.has("street")) + int(not marks.firsts.has("block"))
	marks._field_cleared(chunk, patch, 0)
	chunk.left[patch * 16 + 1] = 0
	marks._field_cleared(chunk, patch, 1)
	marks._field_cleared(chunk, patch, 1)
	_check("street and block each pay one Chip", marks.firsts.has("street") and marks.firsts.has("block") and Game.chips == chips + remaining)
	var start_watts := Game.watts
	marks.cleared(1000)
	marks.cleared(1000)
	_check("early rewards pay once across thresholds", Game.watts == start_watts + 85 and marks.next_goal().is_empty())
	_check("loaner stops after twelve light pieces", not field.available() and field.logbook.get("swept") == 12)
	_check("fragile, dense and off-axis pieces stay intact", not keep.is_empty() and keep.all(func(i): return tf.alive[i] > 0))
	_check("5 metre arc", CleanupShift.inside(Vector3.FORWARD * 5, Vector3.FORWARD) and not CleanupShift.inside(Vector3.FORWARD * 5.01, Vector3.FORWARD) and not CleanupShift.inside(Vector3.RIGHT, Vector3.FORWARD))
	_check("glass and volatile material stay manual", not CleanupShift.safe_piece({"tier": 1, "mix": {"glass": .1}}) and not CleanupShift.safe_piece({"tier": 2, "mix": {}, "volatile": true}))
	Game.skills.f_scoop = 1
	_check("Side Scoops restores the arc", field.available())
	Game.skills.clear()
	p.position = t.beside(p)
	field.mark(p, t.position + Vector3.RIGHT * 12)
	var piece := w.scrap.spawn(t.position, Vector3.ZERO, 0, 1)
	w.scrap.state[piece] = 2
	field._process(.01)
	_check("a marked lane collects toward the parked truck", w.scrap.target[piece] == t and field.logbook.get("lane", false))
	field._process(21)
	_check("loaner returns after 20 seconds", not field._drone.visible and not field.can_mark(p))
	Game.stat.haulers = 1
	_check("Hauler Drones allow repeat calls", field.can_mark(p))
	var c := w.cranes.all[0]
	await _go(c.position.x + 3, c.position.z)
	await _until(func(): return c.here() and c._next == c._keys.size())
	p.position = c.position + Vector3.RIGHT * 3
	c.trial(p)
	_check("a buried crane cannot loan its claw", c.picks == 0)
	c.free = true
	c.trial(p)
	c.trial(p)
	_check("one real grab before buying", c.picks == 1 and c.pile() > 0 and not c.own)
	t.add(t.routes.take(c, t.room()))
	Game.add_watts(c.price())
	c.power(p)
	t.put(c.position + Vector3.RIGHT * 17, 0)
	c.link(p)
	_check("a distant truck cannot earn a link", not c.linked)
	t.put(c.position + Vector3.RIGHT * 8, 0)
	c.link(p)
	_check("the crane drops toward the truck", c.linked and c.drop.x > c.position.x + 7)
	var before := t.amount
	w.bundles.pile_at(c.drop).collect(2, 5)
	c._process(.1)
	_check("linked cargo reaches the bed once", is_equal_approx(t.amount - before, 5.0) and c.pile() < .01)
	var z := w.zone_at(c.position.x, c.position.z)
	field.toggle(z)
	var protected := t.tools.break_near(c.position, 10, 6, 20, true)
	_check("automatic tools respect protected targets", protected == 0)
	var clock := c.t
	c._process(2)
	_check("manual district pauses the crane", field.manual(c.position) and c.t == clock)
	var cores := Game.cores
	field.linked(c)
	field.landmark()
	_check("one crane cannot count twice", Game.cores == cores)
	var second := w.cranes.all[1]
	await _go(second.position.x + 3, second.position.z)
	await _until(func(): return second.here() and second._next == second._keys.size())
	second.free = true
	p.position = second.position + Vector3.RIGHT * 3
	Game.add_watts(second.price())
	second.power(p)
	t.put(second.position + Vector3.RIGHT * 8, 0)
	second.link(p)
	_check("second site starts the search", second.linked and Game.cores == cores)
	var count: int = Game.record().capsules.size()
	w.capsules._make(0, p.position)
	var capsule := w.capsules.all.back() as Capsules.TimeCapsule
	w.capsules._free(capsule, true)
	capsule.floor_y = p.position.y
	await _until(func(): return Game.record().capsules.size() > count, 5)
	_check("walk up and read the revealed capsule", Game.record().capsules.size() > count)
	field.landmark()
	_check("two sites and a find pay once", Game.cores == cores + 1)
	await _reload_shift()
	w = main.world
	_check("early goals survive reload", (w.milestones as MetroMilestones).next_goal().is_empty())
	_check("district choice, links and loaners persist", w.lessons.manual(w.cranes.all[0].position) and w.cranes.all[0].linked and not w.lessons.available() and w.lessons.logbook.landmark)


func _local_checks(w: MetroWorld) -> void:
	var start: LocalBloom = w.sites_by_zone[0][0]
	var titles := {}
	for site in w.sites:
		titles[site.title] = true
	_check("each cleanup site has a distinct map name", titles.size() == w.sites.size())
	for mark in [0, 39, 40, 74, 75, 124, 125, 199, 200, 299, 300, 499, 500]:
		start.left = start.original - mark
		start.update_site(true)
		_check("plaza stage at %d" % mark, start.signpost.visible == (mark >= 75) and start.ready_to_choose() == (mark >= 300) and start.covered() == (mark >= 500))
	start.left = start.original
	start.update_site(false)
	var robot := w.player
	var old := robot.position
	robot.position = start.position
	var distance := robot.position.distance_to(w.charge.middle) - w.charge.radius
	for sprint in [false, true]:
		var speed: float = Game.stat.speed * (Game.stat.sprint if sprint else 1.0)
		var required := distance / speed * Player.drain_for(Game.stat, 1, sprint, 0)
		_check("straight return from Alder Court leaves charge", robot.way_home.reserve() > required)
	_check("standing still costs no power", Player.drain_for(Game.stat, 0, false, 0) == 0)
	robot.position = old
	robot.hopper[0] = 4
	robot.carried = 4
	Game.advance_uptime(0, 120)
	var active := Game.uptime[0]
	robot._shutdown()
	_check("the first rescue keeps cargo and active time", robot.cargo_protected and robot.carried == 4 and robot.hopper[0] == 4 and Game.uptime[0] >= active)
	await _until(func(): return not robot.dead, 12)
	_check("the free rescue is spent", not robot.dead and Game.record(w.key).get("first_rescue_0", false))
	robot.position = w.dropoff.to_global(Dropoff.PLATE)
	robot.speed_now = 4
	robot.sprinting = true
	var queued := w.compound.queued
	for frame in 2:
		robot.unloader._process(1.0 / 60)
	_check("running over the plate sends the load exactly once", robot.carried == 0 and is_equal_approx(w.compound.queued, queued + 4) and not robot.unloader.busy())
	robot.sprinting = false
	robot.speed_now = 0
	await _go(-182, 872)
	w.street_signs.update_near(w.stream, 1.)
	var labels := []
	for corner: Vector2 in w.street_signs.posts:
		if corner.distance_to(Vector2(-182, 872)) < 12:
			var post: MeshInstance3D = w.street_signs.posts[corner]
			var blade0 := post.get_child(0) as MeshInstance3D
			var worn := blade0.transform
			_check("a neglected street sign leans and hangs crooked", post.rotation.length() > .05 and absf(blade0.rotation.z) > .05)
			w.street_signs._weather(post, corner, 0.)
			_check("restoration straightens the post and levels its blades", post.rotation.is_zero_approx() and is_zero_approx(blade0.rotation.z))
			w.street_signs._weather(post, corner, 1.)
			_check("the same corner retains its damage pattern", blade0.transform.is_equal_approx(worn))
			var assigned: int = post.get_meta(&"pattern")
			var silhouettes := {}
			var exposures := {}
			var scuffs := blade0.get_node("Scuffs") as MeshInstance3D
			var level := true
			w.street_signs._weather(post, corner, 0.)
			var upright := blade0.transform
			var upper := post.get_child(1) as MeshInstance3D
			var upper_upright := upper.transform
			for pattern in w.street_signs.DAMAGE.size():
				post.set_meta(&"pattern", pattern)
				w.street_signs._weather(post, corner, 1.)
				silhouettes[blade0.transform] = true
				exposures[scuffs.get_instance_shader_parameter("abrasion")] = true
				w.street_signs._weather(post, corner, 0.)
				level = level and post.rotation.is_zero_approx() and blade0.transform.is_equal_approx(upright) and upper.transform.is_equal_approx(upper_upright)
			_check("letter wear varies and disappears after cleanup", exposures.size() >= 5 and not scuffs.visible)
			_check("ten different damaged signs straighten when restored", silhouettes.size() == 10 and level)
			post.set_meta(&"pattern", assigned)
			w.street_signs._weather(post, corner, 1.)
			for blade in post.get_children():
				for face in blade.get_children():
					if face is Label3D:
						labels.append(face.text)
	_check("both sides of the Pearl corner show the right streets",
			labels.count("NW Johnson St") == 2 and labels.count("NW 11th Ave") == 2)
	var first: LocalBloom = w.sites_by_zone[0][0]
	_check("the fountain comes before the bench", w.opening_site() == null)
	w.fountain.cleared = YardFountain.GOAL
	var mass := w.metro.zone_mass[0]
	for removed in [0.0, 1.0, 74.0, 75.0, 300.0]:
		first.left = first.original - removed
		w.metro.zone_mass[0] = mass - removed
		_check("bench guidance follows local progress %s" % removed, (w.opening_site() == first) == (removed < 75))
	_check("plaza choice still leaves most of the park", first.goal() == "Choose at bench" and w.metro.zone_progress(0) < .25)
	first.left = first.original
	w.metro.zone_mass[0] = mass * .19
	_check("the final pile takes priority", w.opening_site() == null)
	w.metro.zone_mass[0] = mass
	w.fountain.cleared = 0
	for z in w.def.zones.size():
		var total := 0.0
		for site: LocalBloom in w.sites_by_zone[z]:
			total += site.original
			if w.is_water(site.position.x, site.position.z) or site.original <= 0 or w.zone_at(site.position.x, site.position.z) != z:
				_check("valid bench " + site.key, false)
		_check("site mass matches " + w.def.zones[z].name, total == w.metro.zone_mass0[z])
	var t := w.metro
	var p: Player = main.player
	var target := floori(t.zone_mass0[0] * .101)
	var cores := Game.cores
	var sites: Array = w.sites_by_zone[0].duplicate()
	sites.reverse()
	for site: LocalBloom in sites:
		await _go(site.position.x, site.position.z)
		var before := t.zone_mass[0]
		for i in t.count:
			if not t.alive[i] or t.zone[i] != 0:
				continue
			var b := t.by_number[i >> 10]
			if w.site_by_patch.get(Vector3i(b.chunk.at.x, b.chunk.at.y, b.q)) != site:
				continue
			if t.zone_mass[0] - Data.TIER_UNITS[t._kind_tier(i) - 1] < target:
				continue
			t.lift(b.chunk, b.q, i & 1023)
		_check("reverse crane clearing " + site.key, before - t.zone_mass[0] == site.original - site.left and site.share() >= .5)
		site.update_site(true)
		p.position = site.position
		site.choose(p, "salvage" if site == sites[0] else "habitat")
		site.choose(p, "habitat")
		if site == sites[0]:
			_check("first choice wins and unloads here", site.choice == "salvage" and p.unloader.spot().is_finite())
		else:
			p.battery = 1
			p._power(.1, 0)
			_check("habitat grows and recharges", site.choice == "habitat" and p.near_pad and p.battery > 1)
			p.battery = Game.stat.battery
	var left := t.zone_mass[0]
	print("Boundary ", t.zone_progress(0), " left ", left, " target ", target, " cluster ", w.cluster(0), " cores ", Game.cores, "/", cores)
	_check("remaining cluster at 89.9 percent", absf(t.zone_progress(0) - .899) < .0002 and w.cluster(0).is_finite() and Game.cores == cores)
	Controls.seat_players([0, 1])
	await _reload_shift()
	w = main.world
	t = w.metro
	var sum := 0.0
	for site: LocalBloom in w.sites_by_zone[0]:
		sum += site.left
	_check("saved masks recover exact mass and reward", t.zone_mass[0] == left and sum == left and w.sites_by_zone[0][3].choice == "salvage")
	var at := w.cluster(0)
	if at.is_finite():
		main.players[1].position = Vector3(at.x, w.stream.ground(at.x, at.y), at.y)
		await _go(at.x, at.y)
		for i in t.count:
			if t.alive[i] and t.zone[i] == 0 and t.zone_progress(0) < Data.ZONE_RESTORE:
				t._remove(i)
		t._check_zones()
		t._check_zones()
	_check("one restoration in co-op", Game.cores == cores + 1 and Game.record().memories.count(0) == 1)
	Controls.seat_players([])
	await _reload_shift()
	w = main.world
	_check("solo return keeps the bloom and pays once", Game.cores == cores + 1 and Game.record().memories.count(0) == 1 and w.sites_by_zone[0].all(func(s): return s.share() == 1))
	await _project_checks(w)
	w = main.world
	# A queued city can still draw its last frame after New Game resets the district list.
	var old_site: LocalBloom = w.sites_by_zone[0][0]
	main._drop_world()
	Game.new_game()
	_check("a departing site can still report progress during New Game", old_site.share() == 1.0)


func _project_checks(w: MetroWorld) -> void:
	var st := Game.record()
	var earned := Game.cores
	st.river_pipe.on = true
	st.restored[1] = true
	w._update_projects()
	_check("two districts leave river lights off", not w.projects.done[0])
	st.restored[2] = true
	w._update_projects()
	_check("any three and the pipe light both banks", w.projects.done[0] and not w.projects.done[1])
	await _reload_shift()
	w = main.world
	st = Game.record()
	_check("first project survives return", w.projects.done[0] and Game.cores == earned)
	for z in range(3, 9):
		st.restored[z] = true
	w._update_projects()
	_check("streetcar needs a story", not w.projects.done[1])
	st.night_camera.on = true
	w._update_projects()
	var stop := w.projects.station(w)
	var p: Player = main.player
	_check("camera opens streetcar without a capsule", w.projects.done[1] and p.travel.places().any(func(row): return row.at.distance_to(stop) < .5))
	await p.beam_to(stop)
	await get_tree().physics_frame
	_check("streetcar arrival stays on dry ground", not w.is_water(stop.x, stop.z) and not p.input_locked)
	_check("station offers return trip", p.travel.here().distance_to(stop) < .5 and p.travel.places()[0].icon == "home" and not p.travel.places().any(func(row): return row.at.distance_to(stop) < .5))
	_check("station respects the Relay upgrade", p.travel.offer().is_empty())
	Game.skills.l_relay = 1
	Game.recompute()
	var prompt := p.travel.offer()
	_check("Relay riders can interact at Pearl", prompt.get("text") == "Travel")
	if prompt.get("text") == "Travel":
		prompt.run.call()
		p.travel._go()
		_check("return trip reaches home", await _until(func(): return not p.input_locked and p.travel.here() == w.dropoff.position, 15))
	var sample := st.duplicate(true)
	sample.night_camera.on = false
	sample.capsules = [1]
	sample.river_pipe.on = false
	sample.night_lane.on = true
	sample.gardens = {"a": "habitat"}
	sample.restored.fill(true)
	_check("alternate routes qualify independently", PortlandProjects.new(sample).done.count(true) == 4)
	for z in range(9, 18):
		st.restored[z] = true
	st.community_garden.on = true
	w._update_projects()
	_check("garden opens skyline at eighteen", w.projects.done[2] and not w.projects.done[3])
	st.restored.fill(true)
	w._update_projects()
	var before := w.bell.get_child_count()
	var home := p.position
	var wallets := [Game.watts, Game.chips]
	for service in DistrictOutpost.SERVICES:
		var index := w.def.zones.find_custom(func(z): return z.id == service)
		var post := w.open_outpost(index)
		st.get_or_add("outposts", {})[service] = "bin"
		p.position = post.position
		_check("restored roof offers " + service, post.choices().any(func(row): return row.get("action") == "service"))
		if service == "cully":
			Game.watts = 100
			post.choose(p, "service")
			_check("market trades exactly 100 W for a Chip", Game.watts == 0 and Game.chips == wallets[1] + 1)
		if service == "university_park":
			post.choose(p, "service")
			_check("lab tool loan", p.trial == 120)
	Game.watts = wallets[0]
	Game.chips = wallets[1]
	p.position = w.fountain.position + Vector3.RIGHT * 4
	var festival := w.fountain.festival_offer(p)
	_check("the finished city offers a celebration", not festival.is_empty())
	if festival:
		festival.run.call()
		_check("the celebration starts once", p.flight != null and w.fountain.festival_offer(p).is_empty())
		if p.flight:
			var last: Transform3D = p.flight.path.call(1.0)
			_check("the finale returns to the opening view", last.is_equal_approx(Opening.at(w.def.opening.path, 0)))
			p.flight.skip()
			await _until(func(): return not p.flight, 3)
	p.position = home
	w._update_projects()
	_check("festival builds once without extra Cores", w.projects.done[3] and before == w.bell.get_child_count() and Game.cores == earned)
	var later := {"gardens": {"a": "habitat", "b": "habitat", "c": "habitat"}}
	_check("later goals alternate independently", "Complete" in PortlandProjects.shift_goal(2, later) and "0 / 3" in PortlandProjects.shift_goal(3, later))


## Compare the same road sample for all builds. Count each slot once, even on overlapping legs.
func _diary_route(w: MetroWorld) -> void:
	var by_tier := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var seen := {}
	var sites := {}
	var start := Vector2(w.truck.bay().x, w.truck.bay().z)
	for end in [Vector2(722, 1120), Vector2(1248, 408), Vector2(2494, 1824)]:
		var route := TruckPilot.to(w.stream, start, end)
		_check("connected road to %s" % end, route.metres() > 0)
		for d in range(0, ceili(route.metres()), 4):
			var at := w.truck.routes.place(route, d)
			main.player.position = at
			if not w.metro.around_ready(at) and not await _until(func(): return w.metro.around_ready(at), 15):
				_check("stream at " + str(at), false)
				return
			at.y = maxf(w.stream.ground(at.x, at.z), w.stream.deck(at.x, at.z, 100))
			var site: LocalBloom = w.site_by_patch.get(CityStream.patch_key(at.x, at.z))
			if site:
				sites[site.key] = true
			for nearby in w.sites:
				if nearby.position.distance_squared_to(at) < 70 * 70:
					sites[nearby.key] = true
			for i in w.metro.near(at, 3):
				var block := w.metro.by_number[i >> 10]
				var key := Vector4i(block.key.x, block.key.y, block.q, i & 1023)
				if not seen.has(key):
					seen[key] = true
					var tier: int = Data.trash[w.metro.type[i]].tier
					by_tier[tier - 1] += Data.TIER_UNITS[tier - 1]
		print("Leg ", end, " metres ", route.metres(), " cumulative sites ", sites.size(), " mass ", by_tier)
		if end == w.truck.routes.xy(w.garden.position):
			var shortest := INF
			for site in w.sites:
				var via := w.truck.routes.xy(site.position)
				var into := TruckPilot.to(w.stream, start, via)
				var out := TruckPilot.to(w.stream, via, end)
				if into.metres() <= 0 or out.metres() <= 0 or into.way[-1].distance_to(via) > 70:
					continue
				var extra := into.metres() + out.metres() - route.metres()
				var i := 0
				while i + 1 < mini(into.way.size(), route.way.size()) and into.way[i + 1] == route.way[i + 1]:
					i += 1
				if extra < shortest and i >= 2:
					shortest = extra
					print("Garden option ", site.title, " ", site.key, " via ", via, " junction ", route.way[i], " approach ", route.way[i-2], " extra ", extra)
		start = end
	for id in ["stock", "f_scoop", "f_plow", "f_ram"]:
		var plan := TripPlan.new(id) if id != "stock" else null
		var ranks := plan.ranks if plan else {}
		var stats := Game.derive(ranks)
		var limit := 2 + int(stats.truck_plow) + int(ranks.get("f_ram", 0))
		var mass := 0.0
		for tier in limit:
			mass += by_tier[tier]
		var price := "%d W" % Truck.PRICE if not plan else "%d W, %d Cores, %d Chips" % [plan.watts, plan.cores, plan.chips]
		print("Route ", id, " cost ", price, " ranks ", ranks, " tier ", limit, " eligible mass ", mass, " bed ", Truck.capacity_for(stats, ranks), " retention ", stats.truck_scoop)


func _diary_test(w: MetroWorld) -> void:
	var diary := Game.diary
	var path := "user://test-diary-%d.jsonl" % Time.get_ticks_usec()
	var p: Player = main.player
	var site := w.sites[0]
	_check("recording starts off", not diary.file)
	diary.start(path)
	_check("local session opens", diary.file != null)
	if not diary.file:
		return
	var old := p.position
	p.position = site.position
	diary.hit(p, w, site.position)
	diary.hit(p, w, site.position)
	diary.visit(p, site)
	diary.first_break(0)
	diary.depart()
	diary.first_break(0)
	diary.first_break(1)
	p.position = old
	diary.preview("d_pow")
	diary.preview("d_pow")
	diary.flow("work", "crew", 2)
	diary.flow("work", "crew", 3)
	diary.flow("work", "machine", 7)
	diary.depart()
	_check("departure clears visit and flushes previous work", diary._visits.is_empty() and diary._flows.is_empty())
	diary.event("answer", "I wanted to explore")
	Game.save()
	diary.stop()
	diary.event("after")
	var events := []
	var crew := 0.0
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		var row: Dictionary = JSON.parse_string(line)
		events.append(row.event)
		if row.actor == "crew":
			crew += row.value
	_check("the first break counts once per seat across visits", events.count("break") == 2)
	_check("visits and previews debounce", events.count("enter") == 1 and events.count("first_hit") == 1 and events.count("preview") == 1)
	_check("aggregates separate work and stop is final", crew == 5 and events.count("work") == 2 and "answer" in events and "save" in events and events.back() == "stop")
	DirAccess.remove_absolute(path)
