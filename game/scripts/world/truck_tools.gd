class_name TruckTools
extends Node
## One shared capacitor. Only the driver can select or fire a tool.
const TRAILER_OFFSET := 4.2
const COST := {"f_pulse": 30, "f_vortex": 85, "f_gun": 12, "f_bomb": 35, "f_cluster": 55, "f_sonic": 65, "f_siege": 100, "f_implosion": 75, "f_artillery": 40}
var claw: Node3D
var truck: Truck
var active := ""
var power := 100.0
var vortex := 0.0
var cooling := 0.0
var sweep := 0.0
var deployed := false
var bots: Array[Node3D] = []
var _ids := PackedInt32Array()
var _pieces := PackedInt32Array()
var _work := 0.0
var _clock := 0.0
var _shots: Array[Dictionary] = []
var _travel := Travel.new()
var _trailer: Node3D
var _slide_from := Vector3.INF
var _press := 0.0
var blocks := PackedInt32Array([0, 0, 0, 0, 0])


func setup(t: Truck) -> void:
	truck = t
	_pieces.resize(48)
	refit()
	Game.stats_changed.connect(refit)


func refit() -> void:
	if not Game.rank(active):
		active = ""
		cycle()
	if not Game.rank("f_vortex"):
		vortex = 0
	var count := Game.rank("f_dock") + Game.rank("f_docks") if truck.own else 0
	while bots.size() > count:
		bots.pop_back().queue_free()
	while bots.size() < count:
		var bot := Mats.model("res://assets/models/robots/picker_0.glb")
		add_child(bot)
		bot.scale *= .52
		bot.position = dock(bots.size())
		bots.append(bot)
	if _trailer:
		_trailer.visible = truck.own and Game.rank("f_trailer") > 0
	elif truck.own and Game.rank("f_trailer"):
		_trailer = Mats.model("res://assets/models/robots/truck.glb")
		add_child(_trailer)
		for part in _trailer.find_children("*", "MeshInstance3D", true, false):
			part.visible = part.name in ["Bed", "Gate", "WheelBL", "WheelBR", "Sides"]
		_trailer.position = truck.to_global(Vector3(0, 0, TRAILER_OFFSET))
		_trailer.rotation.y = truck.yaw


func dock(i: int) -> Vector3:
	return truck.to_global(Vector3(-1.37 if i % 2 == 0 else 1.37, 1.73, .3 + floorf(i / 2.0) * .94))


func cycle() -> void:
	var list := COST.keys().filter(func(id): return Game.rank(id) > 0)
	if truck.world.lessons and truck.world.lessons.available():
		list.append("sweeper")
	if truck.world is MetroWorld and (truck.world as MetroWorld).unlocked("old_town"):
		list.append("monitor")
	if truck.world is MetroWorld and (truck.world as MetroWorld).works.stage >= 3:
		list.append("claw")
	if list.size():
		active = list[(list.find(active) + 1) % list.size()]


func reset_hitch() -> void:
	_slide_from = Vector3.INF
	if _trailer:
		_trailer.rotation.y = truck.yaw
		_trailer.global_transform = _hitch_pose(0, Vector3.ZERO)


func towing() -> bool:
	return _trailer != null and _trailer.visible


func trailer_blocked(motion: Vector3, dt: float, straight: bool) -> bool:
	_slide_from = Vector3.INF
	if not towing():
		return false
	var next := _hitch_pose(dt, motion)
	if _clear_trailer(next):
		return false
	# At a tight corner the hitch can pull free before the axle can turn.
	# Keep the current articulation for this step and sweep the translation.
	if straight and _clear_trailer(_trailer.global_transform.translated(motion)):
		_slide_from = truck.position
		return false
	return true


func _clear_trailer(next: Transform3D) -> bool:
	for side in [-1, 1]:
		for back in [.3, 1.45, 2.5]:
			var corner := Vector3(side * .85, .9, back)
			if not _travel.clear_path(truck.world, _trailer.to_global(corner), next * corner, .32, truck.get_rid()):
				return false
	return true


func _hitch_pose(dt: float, motion: Vector3) -> Transform3D:
	var yaw := lerp_angle(_trailer.rotation.y, truck.yaw, 1 - exp(-6 * dt))
	yaw = truck.yaw + clampf(angle_difference(truck.yaw, yaw), -.75, .75)
	var turn := Basis(Vector3.UP, yaw)
	var hitch := truck.position + motion + Basis(Vector3.UP, truck.yaw).z * Truck.HALF.y
	var at := hitch + turn.z * (TRAILER_OFFSET - Truck.HALF.y)
	var axle := at + turn.z * 1.55
	var tf := truck.world.trash
	var left := tf.support(axle - turn.x * .98, Truck.STEP)
	var right := tf.support(axle + turn.x * .98, Truck.STEP)
	var rise := (left + right) * .5 - hitch.y
	var angles := Vector3(-clampf(atan2(rise, 2), -.45, .45), yaw, clampf(atan2(right - left, 1.96), -.4, .4))
	return Transform3D(Basis.from_euler(angles), at + Vector3.UP * clampf(rise * .225, -.3, .3))


func tick(dt: float, driver: Player) -> void:
	_clock += dt
	cooling -= dt
	power = minf(100, power + dt * 6)
	vortex = maxf(0, vortex - dt)
	if _trailer and _trailer.visible:
		if _trailer.global_position.distance_to(truck.position) > TRAILER_OFFSET + 2:
			reset_hitch()
		var next := _hitch_pose(dt, Vector3.ZERO)
		if _slide_from.is_finite():
			next = _trailer.global_transform.translated(truck.position - _slide_from)
			_slide_from = Vector3.INF
		if not next.is_equal_approx(_trailer.global_transform) and _clear_trailer(next):
			_trailer.global_transform = next
	if driver and not driver.locked() and truck._tip < 0:
		if driver.seat.just("scan"):
			cycle()
		if active == "sweeper":
			if not truck.world.lessons.available():
				active = ""
				cycle()
			elif driver.seat.pressed("slam"):
				truck.world.lessons.sweep(truck, dt)
		elif driver.seat.just("slam"):
			fire(driver)
		if driver.seat.just("wave"):
			deployed = not deployed
	for index in range(_shots.size() - 1, -1, -1):
		var shot := _shots[index]
		shot.delay -= dt
		if shot.delay <= 0:
			blast(shot.at, shot.radius, shot.tier, shot.limit)
			if shot.implode:
				var b := truck.world.bundles.closest(shot.at, 3)
				if b:
					for i in 8:
						if b.total > .01:
							truck.world.bundles.give(b, truck, truck.room())
			_shots.remove_at(index)
	if truck._tip >= 0:
		for i in bots.size():
			bots[i].position = dock(i)
		blocks.fill(0)
		return
	if Game.rank("f_press"):
		_press -= dt
		if _press <= 0:
			_press = .4 if Game.rank("f_factory") else 2.0
			for m in 5:
				if truck.load_[m] >= (blocks[m] + 1) * 20:
					blocks[m] += 1
					truck._show_load()
					break
	sweep -= dt
	if sweep <= 0 and Game.rank("f_mag") and truck.room() > 0 and ((driver and truck.pickup) or vortex > 0):
		sweep = .1 if Game.rank("f_coil") else .2
		var radius := 26 if vortex > 0 else (13 if Game.rank("f_coil") else (9 if Game.rank("f_side") else 6))
		pull(truck.position, radius)
		var bundle := truck.world.bundles.closest(truck.position, radius)
		if bundle and not truck.world.cranes.all.any(func(c): return c.own and c.drop.distance_to(bundle.position) < ScrapBundles.JOIN):
			truck.world.bundles.give(bundle, truck, truck.room())
		if Game.rank("f_crusher") and not (truck.world.lessons and truck.world.lessons.manual(truck.position)):
			break_near(truck.position, radius, 3 if vortex > 0 else 1, 5 if vortex > 0 else 1, true)
		if vortex > 0:
			truck.world.fx.ring(truck.position, radius, .7, Color(.1, .9, 1, .5))
	if not bots.is_empty():
		crew(dt)


func pull(at: Vector3, radius: float, collector: Object = null) -> void:
	var s := truck.world.scrap
	for n in s.near_into(_pieces, at, radius, 48):
		s.pull_to(_pieces[n], collector if collector else truck)


func crew(dt: float) -> void:
	if absf(truck.speed) > .5:
		deployed = false
	var working := not truck.routes.travelling() and (deployed or Game.rank("f_deploy") and truck._still > .8) and truck.room() > 0
	_work -= dt
	var fly := Game.rank("f_fly") > 0
	for i in bots.size():
		var bot := bots[i]
		var goal := dock(i)
		if working:
			var a := _clock * .42 + TAU * i / bots.size()
			var reach := 15 if Game.rank("f_hive") else (9 if Game.rank("f_scavenge") else 5)
			goal = truck.position + Vector3(sin(a), 0, cos(a)) * reach
			goal.y = truck.world.trash.support(goal, Truck.STEP) + (3.0 + sin(_clock * 3 + i) * .3 if fly else .0)
		var delta := goal - bot.position
		if delta.length() > .05:
			bot.rotation.y = atan2(-delta.x, -delta.z)
		var tf := truck.world.trash
		var motion := delta.limit_length(10 * dt)
		if fly or not working or bot.position.y > tf.support(bot.position) + .45:
			bot.position = _travel.fly(tf, bot.position, motion, .24, .12 if not fly or not working else 2.4, 10, dt, truck.get_rid())
		else:
			bot.position = _travel.move(tf, bot.position, Vector3(motion.x, 0, motion.z), .25, Travel.STEP, .6, true, truck.get_rid())
			bot.position.y = move_toward(bot.position.y, _travel.floor_y, 4 * dt)
		if working and _work <= 0:
			var pile := truck.world.bundles.closest(bot.position, 6 if Game.rank("f_scavenge") else 3)
			if pile:
				truck.world.bundles.give(pile, truck, truck.room())
			pull(bot.position, 10 if Game.rank("f_mdrone") else (6 if Game.rank("f_scavenge") else 3))
			if Game.rank("f_break") and not (truck.world.lessons and truck.world.lessons.manual(bot.position)):
				var bomb := Game.rank("f_botbomb") > 0
				var point := bot.position + (bot.position - truck.position).normalized() * 3 if bomb else bot.position
				if break_near(point, 5 if bomb or fly else 2, 4 if Game.rank("f_hive") else 2, 3 if bomb else 1, true) and bomb:
					truck.world.fx.ring(point, 4)
	if _work <= 0:
		_work = .65


func break_near(at: Vector3, radius: float, tier: int, limit: int, automatic := false) -> int:
	var tf := truck.world.trash
	var count := 0
	for n in tf.near_into(_ids, at, radius):
		var i := _ids[n]
		if automatic and truck.world.lessons and truck.world.lessons.manual(tf.pos[i]):
			continue
		if tf.alive[i] and not tf.held.has(i) and Data.trash[tf.type[i]].tier <= tier:
			tf.damage(i, tf.hp0[i] * 2 + 1, at, null, 5, Vector3.INF, "machine")
			count += 1
			if count >= limit:
				break
	return count


func blast(at: Vector3, radius: float, tier: int, limit: int) -> void:
	break_near(at, radius, tier, limit)
	truck.world.fx.ring(at, radius)
	truck.world.fx._fire("dust", at, 2)
	Sfx.play_at("land", at, 1, .65)


func queue_blast(at: Vector3, radius: float, tier: int, limit: int, delay: float, implode := false) -> void:
	_shots.append({"at": at, "radius": radius, "tier": tier, "limit": limit, "delay": delay, "implode": implode})


## Follow the same arc as ScrapSim, stopping a projectile at the first wall.
func _impact(origin: Vector3, target: Vector3) -> Vector3:
	var from := origin
	var query := PhysicsRayQueryParameters3D.create(from, target, 1 | TrashBodies.BIG, [truck.get_rid()])
	for i in range(1, 25):
		var k := i / 24.0
		var at := origin.lerp(target, k) + Vector3.UP * sin(k * PI) * (.35 + origin.distance_to(target) * .22)
		query.from = from
		query.to = at
		var hit := truck.get_world_3d().direct_space_state.intersect_ray(query)
		if hit:
			return hit.position
		if at.y <= truck.world.trash.support(at):
			return at
		from = at
	return target


## Pin the base to the truck and solve each section from the live elbow.
func _grab(driver: Player) -> void:
	var w := truck.world as MetroWorld
	if not w or w.works.stage < 3 or cooling > 0 or power < 25 or claw:
		return
	cooling = 1.8
	power -= 25
	claw = Node3D.new()
	add_child(claw)
	var upper := w.siding.beam(Vector3.ZERO, Vector3(.34, .34, 1), NeighborhoodJob.BRASS, claw)
	var lower := w.siding.beam(Vector3.ZERO, Vector3(.24, .24, 1), NeighborhoodJob.IRON, claw)
	var hand := Node3D.new()
	claw.add_child(hand)
	for i in 4:
		var finger := Node3D.new()
		hand.add_child(finger)
		finger.rotation.y = i * TAU / 4
		w.siding.beam(Vector3(0, -.55, .6), Vector3(.24, 1.5, .24), NeighborhoodJob.BRASS, finger).rotation.x = -.75
		w.siding.beam(Vector3(0, -1.4, .8), Vector3(.23, .95, .23), NeighborhoodJob.IRON, finger).rotation.x = .55
	var target := truck.position + Vector3.FORWARD.rotated(Vector3.UP, driver.cam.yaw) * 8
	target.y = w.trash.support(target) + 1
	var swing := claw.create_tween()
	var pose := func(u: float):
		var base := truck.position + Vector3.UP * 2.6
		var tip := (base + Vector3.UP * 2).lerp(target + Vector3.UP * 1.4, u)
		var elbow := base.lerp(tip, .45) + Vector3.UP * 3
		_link(upper, base, elbow)
		_link(lower, elbow, tip)
		hand.position = tip
		for finger in hand.get_children():
			finger.rotation.x = -.55 * (1 - u)
	swing.tween_method(pose, 0.0, 1.0, .65)
	swing.tween_callback(func():
		blast(target, 3.8, 5, 10)
		pull(target, 5))
	swing.tween_interval(.18)
	swing.tween_method(pose, 1.0, 0.0, .65)
	swing.tween_callback(func():
		pull(target, 5)
		claw.queue_free()
		claw = null)


func _link(part: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var along := b - a
	var up := Vector3.RIGHT if absf(along.normalized().y) > .99 else Vector3.UP
	part.transform = Transform3D(Basis.looking_at(along, up).scaled_local(Vector3(1, 1, along.length())), a.lerp(b, .5))


func fire(driver: Player) -> void:
	if active == "claw":
		_grab(driver)
		return
	if active == "monitor" and truck.world is MetroWorld and (truck.world as MetroWorld).unlocked("old_town"):
		if cooling > 0 or power < 15:
			return
		cooling = .75
		power -= 15
		var jet := Vector3.FORWARD.rotated(Vector3.UP, driver.cam.yaw)
		for i in range(2, 9):
			var point := truck.position + jet * i * 2
			point.y = truck.world.trash.support(point) + .7
			truck.world.fx._fire("spray", point, 2)
			break_near(point, 2.5, 3, 4)
			(truck.world as MetroWorld).boost_heal(point.x, point.z, 7, .1)
		Sfx.play_at("scan", truck.position)
		return
	if not COST.has(active) or cooling > 0:
		return
	if power < COST[active]:
		driver.denied.emit("Truck charging")
		return
	if active == "f_artillery":
		if truck.amount < 10:
			driver.denied.emit("Needs 10 scrap")
			return
		var left := 10.0
		for m in 5:
			var used := minf(left, truck.load_[m])
			truck.load_[m] -= used
			truck.amount -= used
			left -= used
			blocks[m] = mini(blocks[m], floori(truck.load_[m] / 20))
		truck._show_load()
	power -= COST[active]
	cooling = .6
	driver.cam.kick(.1)
	driver.seat.rumble(.45, .8, .2)
	var at := truck.position
	var forward := -truck.basis.z
	if truck.riders.size() > 1 and driver == truck.riders[1]:
		forward = Vector3.FORWARD.rotated(Vector3.UP, driver.cam.yaw)
	var target := at + forward * (30 if active == "f_artillery" else 15) + Vector3.UP
	match active:
		"f_pulse", "f_vortex":
			vortex = 6 if active == "f_vortex" else 0
			break_near(at, 22, 2, 30)
			pull(at, 22)
			truck.world.fx.ring(at, 22, .6, Color(.1, .85, 1, .8))
			Sfx.play_at("scan", at)
		"f_sonic":
			for i in 6:
				queue_blast(at + forward * (6 + i * 5), 5, 4, 12, i * .09)
		_:
			var muzzle := at + Vector3.UP * 3 + forward * 4
			target = _impact(muzzle, target)
			truck.world.scrap.toss(muzzle, target, 0, false, 32, .85 if active == "f_artillery" else .4)
			match active:
				"f_gun": queue_blast(target, 3, 3, 8, .4)
				"f_siege": queue_blast(target, 20, 6, 180, .4)
				"f_artillery": queue_blast(target, 16, 5, 120, .85)
				"f_implosion":
					pull(target, 18, truck.world.bundles.pile_at(target))
					queue_blast(target, 13, 5, 100, 1, true)
				_:
					queue_blast(target, 7, 4, 40, .4)
					if active == "f_cluster":
						for i in 4:
							queue_blast(target + Vector3.RIGHT.rotated(Vector3.UP, i * PI / 2) * 8, 5, 3, 20, .6 + i * .08)
