extends Node
## End-to-end check of the real game flow, without a display. Run with tools/smoke. Exits 1 on failure.

const POWER_TEST_SPOT := Vector3(40, 0, 17)      ## open river walk, outside the pad so charging cannot mask battery costs

var main: Node
var _failed := 0
var _landed := 0     ## armfuls of the last _unload() that landed with a beat
var _astray := 0.0   ## most seconds between such a landing and its beat
var _hottest := 0.0  ## heat of the Reclaimer during the last _unload()
var _surges := 0     ## and how often a perfect load fired the coil
var _gaps := 0       ## frames of the last _unload() in which the hint went away too soon, -1 = it never showed


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_check("compound: every lane has a setting before any save is loaded", Game.compound.lanes.keys() == Data.lanes.keys() and Data.lanes.size() == 6)
	Game.save_path = "user://smoke_save.json"
	Game.new_game()
	Game.save()
	var scrap := PackedFloat32Array([0, 0, 1, 0, 0])
	Game.reward_first_haul(scrap)
	_check("saving before delivery keeps the bonus available", Game.load_game() and not Game.first_haul_paid)
	Game.reward_first_haul(PackedFloat32Array([0, 0, 0, 0, 0]))
	_check("empty deliveries earn nothing", Game.watts == 0 and not Game.first_haul_paid)
	Game.reward_first_haul(scrap)
	Game.reward_first_haul(scrap)
	_check("two deliveries pay one shared bonus", Game.watts == Game.FIRST_HAUL and Game.total_watts == Game.FIRST_HAUL)
	_uptime()
	_pin_saved()
	DirAccess.remove_absolute(Game.save_path)
	Game.has_save = false
	Game.new_game()
	_run()


## The way of tools/benchmark route stays inside the city, and its numbers are right.
func _bench_route(w: CityWorld) -> void:
	var astray := []
	for part in BenchRoute.PARTS[w.key]:
		for q in part.path:
			if not w.def.bounds.has_point(Vector2(q[0], q[1])) or w.is_water(q[0], q[1]):
				astray.append([part.name, q])
	_check("benchmark: its way stays on dry land inside the city %s" % [astray], astray.is_empty())
	var route := BenchRoute.new()
	route._way = PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	_check("benchmark: goes there and back", route.place(15) == Vector2(10, 5) and route.place(25) == Vector2(10, 5) and route.place(40) == Vector2.ZERO)
	route._part = {"round": true}
	_check("benchmark: or round and round", route.place(25) == Vector2(5, 0))
	route.free()
	var d := {}
	for k in BenchRoute.EVERY:
		d[k] = PackedFloat32Array(range(1, 101))
	var r := BenchRoute.summary(d)
	_check("benchmark: finds the median, the slowest and those over the limit", r.frames == 100 and r.p50_ms == 50 and r.p99_ms == 99 and r.worst_ms == 100 and r.over_budget == 84
		and r.draw_max == 100 and r.rss_growth_kib == 99)


## The pin is an optional key of the save.
func _uptime() -> void:
	Game.new_game()
	Game.advance_uptime(0, 1800)
	_check("uptime: half an hour earns 5%", is_equal_approx(Game.recycling_bonus(), .05))
	Game.advance_uptime(0, 16200)
	_check("uptime: five hours earns 50%", Game.recycling_bonus() == .5)
	Game.advance_uptime(0, 3600)
	Game.advance_uptime(1, 3600)
	Controls.seat_players([Controls.KEYBOARD, 0])
	_check("uptime: average capped bonuses", is_equal_approx(Game.recycling_bonus(), .3))
	Game.uptime[1] = 0
	_check("uptime: partner keeps their half", Game.recycle(100) == 125)
	Controls.seat_players([])
	var line := Compound.new()
	line.route(0, 1, 0)
	line.press(20, 0)
	var paid := line.bale()
	_check("uptime: bale pays once at the solo rate", is_equal_approx(paid.watts, Game.unit_value(Data.MATERIALS[0], 0) * 1.5) and is_equal_approx(Game.watts, 125 + paid.watts))
	Game.compound.machines.composter = Game.new_machine()
	var machine: Dictionary = Game.compound.machines.composter
	machine.load = 20.0
	machine.load_value = 100.0
	var start := Game.watts
	line.work(60)
	var brick := line.lift("composter")
	var burned := line.burn(brick)
	_check("uptime: biogas and brick share one bonus", burned > 0 and burned < 150 and is_equal_approx(Game.watts - start, 150))
	Game.save()
	Game.new_game()
	_check("uptime: a new game clears both records", Game.best_uptime == PackedFloat64Array([0, 0]))
	_check("uptime: both seats survive save and load", Game.load_game() and Game.uptime == PackedFloat64Array([21600, 0]) and Game.best_uptime == PackedFloat64Array([21600, 3600]))


func _pin_saved() -> void:
	Game.new_game()
	Game.pin = "s_pick"
	Game.save()
	Game.pin = ""
	_check("pin: is in the save", Game.load_game() and Game.pin == "s_pick")
	var file := FileAccess.get_file_as_string(Game.save_path)
	for bad in [null, "no_such_upgrade", 7, "d_flurry"]:      # d_sledge shuts that one out
		var d: Dictionary = JSON.parse_string(file)
		d.erase("pin")
		if bad != null:
			d.pin = bad
		d.skills = {"d_sledge": 1}
		var f := FileAccess.open(Game.save_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(d))
		f.close()
		_check("pin: a save with %s loads without one" % ["no pin" if bad == null else str(bad)], Game.load_game() and Game.pin == "")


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


func _sum(d: Dictionary) -> int:
	return d.values().reduce(func(a, b): return a + b, 0)


## Trash left, without the street wreckage, which sinks by itself as a place heals.
func _left() -> int:
	var t: TrashField = main.world.trash
	var n := 0
	for i in t.count:
		if t.alive[i] and not t.wreck.has(i):
			n += 1
	return n


## Everything found is in the journal, and nothing else is named.
func _journal() -> void:
	var menus: Menus = main.menus
	var st := Game.city_state()
	await _tap("pause")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	_check("journal: opens from the pause menu", menus.stack == ["pause", "journal"])
	var j: Journal = menus._root.find_children("*", "Journal", true, false)[0]
	var read := func() -> Array: return j._scroll.find_children("*", "Label", true, false).map(func(l): return l.text)
	var said: Array = read.call()
	var fine: bool = said[0].begins_with("%d of 5 memories     %d of 15 " % [st.memories.size(), st.capsules.size()])
	for z in 5:
		var zn: Dictionary = main.world.def.zones[z]
		fine = fine and (zn.memory in said) == (z in st.memories)
		for k in Capsules.PER_ZONE:
			fine = fine and (zn.capsules[k] in said) == (z * Capsules.PER_ZONE + k in st.capsules)
	_check("journal: shows the memories and capsules that were found, and hides the others", fine and st.memories.size() == 1 and st.capsules.size() > 0)
	_check("journal: shows restoration and capsule clues", "Restored" in said and "Clear 90% of a district to restore it and uncover its memory." in said and
		said.any(func(s): return s.ends_with(" uncovered")) and said.any(func(s): return s.ends_with(" buried")))
	j._scroll.get_child(0).custom_minimum_size.y = 2000      # as if the page were long
	Input.action_press("ui_down")
	await _frames(12)
	Input.action_release("ui_down")
	_check("journal: down scrolls", j._scroll.scroll_vertical > 0 and menus.stack[-1] == "journal")
	var had: Array = st.species
	st.species = [st.met.keys()[0]]
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	said = read.call()
	_check("journal: names only the species that returned", j.page == 1 and j._scroll.scroll_vertical == 0 and st.species[0] in said and "met near The Cherry Walk" in said and said.size() == 3)
	st.species = had
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	said = read.call()
	var list := Journal.kinds(main.world, false) + Journal.kinds(main.world, true)
	_check("journal: names only the trash that was broken (%d of %d kinds)" % [list.filter(func(k): return k[1] > 0).size(), list.size()],
		j.page == 2 and list.all(func(k): return (k[0] in said) == (k[1] > 0)))
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	_check("journal: B goes back to play", not menus.is_open() and not get_tree().paused)


## The map button draws the city; the world list is one button further.
func _city_map() -> void:
	var menus: Menus = main.menus
	var w: CityWorld = main.world
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("controller: D-pad down opens the city map", menus.stack == ["map"] and get_tree().paused)
	var map: CityMap = menus._root.find_children("*", "CityMap", true, false)[0]
	_check("map: small gains are visible", CityMap.percent(0) == "0%" and CityMap.percent(.0002) == "<0.1%" and CityMap.percent(.006) == "0.6%")
	_check("map: bloom targets advance to restoration", CityMap.percent(.2499) == "24%" and CityMap.next_goal(.2499) == "Next bloom at 25%" and
			CityMap.next_goal(.25) == "Next bloom at 50%" and CityMap.next_goal(.5) == "Next bloom at 75%" and CityMap.next_goal(.75) == "Restored at 90%")
	var sum := 0.0
	for u in map.left:
		sum += u
	var due := 0.0
	for m in w.trash.zone_mass:
		due += m
	_check("the map shows all trash that counts (%.0f of %.0f)" % [sum, due], absf(sum - due) < 1)
	var own := CityMap.owners(w)
	var astray := PackedFloat32Array()
	astray.resize(w.def.zones.size())
	for i in w.trash.count:
		if w.trash.alive[i] and not w.trash.wreck.has(i) and own[w._cell(w.trash.pos[i].x, w.trash.pos[i].z)] != w.trash.zone[i]:
			astray[w.trash.zone[i]] += Data.TIER_UNITS[Data.trash[w.trash.type[i]].tier - 1] / w.trash.zone_mass0[w.trash.zone[i]]
	_check("clearing what the map shows inside a border restores that district (outside: %s)" % [Array(astray).map(func(v): return "%.1f%%" % (v * 100))],
		Array(astray).max() < 1 - Data.ZONE_RESTORE)
	var ends := [map.at(w.def.bounds.position.x, w.def.bounds.position.y), map.at(w.def.bounds.end.x, w.def.bounds.end.y)]
	_check("the whole playable area is on the map", ends.all(func(e): return Rect2(Vector2.ZERO, map.size).has_point(e)) and map.size.y > 800)
	await _press(JOY_BUTTON_A)
	_check("controller: A on the city map opens the world map", menus.stack == ["map", "world"])
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	_check("controller: B goes back to play", not menus.is_open() and not get_tree().paused)
	for open in [true, false]:
		for on in [true, false]:
			var e := InputEventKey.new()
			e.physical_keycode = KEY_M
			e.pressed = on
			Input.parse_input_event(e)
			await _frames(3)
		_check("the M key %s the city map" % ("opens" if open else "closes"), menus.stack == (["map"] if open else []) and get_tree().paused == open)


## Distance from p to the closest drawn triangle.
func _off_mesh(type: int, x: Transform3D, p: Vector3) -> float:
	var faces := x * Mats.mesh(Data.model_path(type)).get_faces()
	var best := INF
	for k in range(0, faces.size(), 3):
		var plane := Plane(faces[k], faces[k + 1], faces[k + 2])
		var on := plane.project(p)
		if not Geometry3D.ray_intersects_triangle(on + plane.normal, -plane.normal, faces[k], faces[k + 1], faces[k + 2]):
			on = Vector3.INF
			for e in 3:
				var c := Geometry3D.get_closest_point_to_segment(p, faces[k + e], faces[k + (e + 1) % 3])
				if not on.is_finite() or c.distance_to(p) < on.distance_to(p):
					on = c
		best = minf(best, on.distance_to(p))
	return best


## Look through a can towards a van, then back through the van towards the can.
func _litter_aim() -> void:
	var t := TrashField.new()
	t.weak = WeakSpots.new()
	for id in ["tin_can", "van_wreck"]:
		var k: int = Data.trash_index[id]
		t.type.append(k)
		t.rot.append(Quaternion.IDENTITY)
		t.scl.append(1)
		t.hp.append(1)
		t.hp0.append(1)
		t.rad.append(t._radius(k))
		t.hgt.append(Data.trash[k].dims[1])
		t.off.append(Vector3.ZERO)
		t.hid.append(0)
		t.slab.append(0)
	t.pos = PackedVector3Array([Vector3(0, .8, -2), Vector3(0, 0, -4)])
	t.rot[1] = Quaternion(Vector3.UP, PI / 2)
	t._grid_add(0)
	t._grid_add(1)
	var eye := Vector3(.04, t.center(0).y, 0)
	_check("a precise punch picks the exposed can in front of a van", t.pick(eye, Vector3.FORWARD, eye, 2.5) == 0)
	eye.z = -6
	_check("a precise punch cannot go through the van", t.pick(eye, Vector3.BACK, eye, 4.5) == 1)
	t.weak.free()
	t.free()


## A hit lights only the contact point, and the break event says who did it.
func _hits_ok(p: Player) -> void:
	var t: TrashField = main.world.trash
	var big := -1
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier >= 5:
			big = i
			break
	var side := t.center(big) + Vector3(20, 1, 0)
	var spot := t.surface(big, side)
	var ray := t.struck(big, side, (spot - side).normalized(), side, 40)
	_check("an aimed punch lands on the near side", ray.distance_to(spot) < .1 and spot.distance_to(side) < 20)
	var worst := 0.0
	for i in t.count:      # also on hollow, tilted and half broken wrecks
		if t.alive[i] and not t.hid[i] and not t.slab[i] and Data.trash[t.type[i]].tier >= 5:
			var was := t.hp[i]
			t.hp[i] = t.hp0[i] * .1
			var x := t.pose(i)
			var from := t.center(i) + Vector3(t.rad[i] + 1.0, .8, 0)
			var aim := (t.center(i) - from).normalized()
			worst = maxf(worst, _off_mesh(t.type[i], x, t.struck(i, from, aim, from, 3.0)))
			t.hp[i] = was
	_check("contact points lie on the drawn model (%.2f m off)" % worst, worst < .05)
	t._marked[big] = 5.0
	t.damage(big, .01, side, p, 0.0, spot)
	t._process(.01)
	var mark := t._scan_flash(big)
	var code := t._spots.code(big, mark)
	var at: Vector4 = t._spots._at[t._spots._slot[big]]
	_check("a hit glows at its contact point and keeps the survey mark", code < 0 and ceilf(-code) - 1 == t._spots._slot[big] and
		absf(code + ceilf(-code) - mark) < .001 and mark > 0 and Vector3(at.x, at.y, at.z).distance_to(spot) < .01 and at.w > .5)
	t.damage(big, t.hp0[big] * .6, side, p, 0.0, spot)
	t._process(.01)
	var lit: Vector4 = t._spots._at[t._spots._slot[big]]
	_check("the glow stays on the model that a strong blow squashes", _off_mesh(t.type[big], t.pose(big), Vector3(lit.x, lit.y, lit.z)) < .05)
	at = lit
	t.pos[big] += Vector3(3, 0, 0)
	t._process(.01)
	_check("the glow moves with the item", is_equal_approx(t._spots._at[t._spots._slot[big]].x, at.x + 3))
	t.pos[big] -= Vector3(3, 0, 0)
	t._process(1.0)
	_check("the glow of a hit ends", not t._spots._slot.has(big) and t._marked.has(big))
	t._marked.erase(big)
	var told := []
	var hear := func(i: int, tier: int, by: Player): told.append([i, tier, by])
	t.item_broken.connect(hear)
	var small := []
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.slab[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier == 1 and t.pos[i].distance_to(p.position) > 20:
			small.append(i)
			if small.size() == 2:
				break
	t.damage(small[0], 1e6, t.pos[small[0]], p)
	t.damage(small[1], 1e6, t.pos[small[1]])
	t.item_broken.disconnect(hear)
	_check("the break event names the item and the player", told == [[small[0], 1, p], [small[1], 1, null]])
	# Chain Collapse belongs to whoever broke the first item. What falls belongs to nobody.
	told.clear()
	t.item_broken.connect(hear)
	var quake: float = Game.stat.quake
	Game.stat.quake = 1.0
	t.damage(big, 1e6, side, p)
	Game.stat.quake = quake
	await get_tree().process_frame
	_check("a chain collapse keeps its player (%d items)" % told.size(), told.size() > 1 and told[0][2] == p and told[1][2] == p)
	told.clear()
	var fall := -1
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier == 4:
			fall = i
			break
	t.bodies._crash(fall, 1000.0)
	t.item_broken.disconnect(hear)
	_check("a fall is nobody's blow", told.any(func(e): return e[0] == fall) and told.all(func(e): return e[2] == null))


## A hit must not send a wreck through the ground, also with a pile on top of it, like the bus by the Reclaimer.
func _wrecks_stay_up(p: Player) -> void:
	var t: TrashField = main.world.trash
	var bus := -1
	for i in t.count:
		if t.alive[i] and Data.trash[t.type[i]].id == "city_bus" and (bus < 0 or t.pos[i].distance_to(p.base_spot()) < t.pos[bus].distance_to(p.base_spot())):
			bus = i
	for n in 4:
		t.damage(bus, 1.0, t.pos[bus] + Vector3(6, 1, -6), p, 1.3)
		await get_tree().create_timer(.6).timeout
	var ground := Vector3(t.pos[bus].x, main.world.height_at(t.pos[bus].x, t.pos[bus].z), t.pos[bus].z)
	var back := []      # it lay on the ground, or 4 m up on a pile, and is deep in the ground now
	for up in [0.0, 4.0]:
		var lay := Transform3D(Basis(), ground + Vector3(0, up + 1.2, 0))
		var sunk := lay.translated(Vector3(2, -50, 0))
		var state := {"x": lay, "from": ground + Vector3(0, up, 0)}
		back.append(t.bodies._sunk(bus, sunk, state))
		back.append(t.bodies._raised(bus, sunk, state).origin)
	_check("a sunk wreck goes back to the ground, never up on a pile", back[0] and back[2] and back[1].is_equal_approx(ground + Vector3(0, 1.2, 0)) and
		absf(back[3].y - main.world.height_at(back[3].x, back[3].z) - 1.2) < .01)
	_check("a wreck under a pile does not fall through the ground", t.alive[bus] and t.center(bus).y > main.world.height_at(t.pos[bus].x, t.pos[bus].z))


## Tier 5 and up burst apart. It is only a show: it changes no scrap, adds no physics body and never grows.
func _wrecks_burst(p: Player) -> void:
	var w: CityWorld = main.world
	var t := w.trash
	var show := w.fx.wrecks
	var parts := show.get_child_count()
	show._process(WreckBurst.LIFE)
	var at_hand := func(tier: int) -> int:
		var best := -1
		for i in t.count:
			# Use a ground-level wreck so the bounce test has a fixed fall distance, even as piles move.
			if t.pos[i].y > w.height_at(t.pos[i].x, t.pos[i].z) + .5:
				continue
			if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and not Data.trash[t.type[i]].has("volatile") and Data.trash[t.type[i]].tier == tier and \
					(best < 0 or t.pos[i].distance_to(p.position) < t.pos[best].distance_to(p.position)):
				best = i
		return best
	var small: int = at_hand.call(4)
	t.damage(small, 1e6, p.position)
	_check("wreck burst: a tier 4 item has none", not t.alive[small] and show.live() == 0)
	var big: int = at_hand.call(5)
	var loose := _loose()
	t.damage(big, 1e6, p.position)
	var b: WreckBurst.Burst = show.bursts.filter(func(q): return q.age == 0)[0]
	var d: Dictionary = Data.trash[t.type[big]]
	_check("wreck burst: a broken %s throws %d panels" % [d.id, b.flying], show.live() == 1 and b.flying in [4, 5, 6] and b.panels.filter(func(q): return q.mesh.visible).size() == b.flying)
	_check("wreck burst: names the wreck and its units", b.title.visible and b.title.text == d.name.to_upper() and b.units.text == "26 units")
	_check("wreck burst: the scrap stays the same", absf(_loose() - loose - 26) < .01)
	for k in 180:
		show._process(1.0 / 60)
	var gap := func(q) -> float: return absf(q.mesh.position.y - t.floor_height(q.mesh.position.x, q.mesh.position.z) - q.half)
	var lying := b.panels.slice(0, b.flying).all(func(q): return q.bounces > 0 and q.vel == Vector3.ZERO and gap.call(q) < .3)
	_check("wreck burst: the panels bounce and come to rest on the ground", lying)
	show._process(1.5)
	_check("wreck burst: the name is gone while the mark still fades", not b.title.visible and not b.units.visible and b.mark.visible != w.is_water(b.mark.position.x, b.mark.position.z) and
			b.mark.modulate.a < b.shade.a)
	var kind := func(id: String) -> Dictionary: return Data.trash.filter(func(q): return q.id == id)[0]
	var here := p.position + Vector3(4, 1, 0)
	var half := Vector3(1.5, 1, 2)
	show.burst(here, half, kind.call("collapsed_wall"), p.position)
	var stone: WreckBurst.Burst = show.bursts.filter(func(q): return q.age == 0)[0]
	_check("wreck burst: stone breaks into chunks without sparks or glitter", stone != b and stone.panels[0].mesh.mesh == show._shapes.chunk and not stone.sparks.emitting and not stone.glitter.emitting)
	show._process(.1)
	show.burst(here, half, kind.call("city_bus"), p.position)
	_check("wreck burst: a third one takes over the oldest", show.live() == 2 and b.age == 0 and b.title.text == "COLLAPSED CITY BUS" and b.units.text == "70 units" and b.sparks.emitting and b.glitter.emitting)
	show._process(.1)
	show.burst(here + Vector3(500, 0, 0), half, kind.call("city_bus"), p.position)
	_check("wreck burst: none where nobody sees it", show.bursts.all(func(q): return q.age > 0))
	Game.settings.damage_numbers = false
	show.burst(here, half, kind.call("city_bus"), p.position)
	Game.settings.damage_numbers = true
	_check("wreck burst: no name when damage numbers are off", show.bursts.any(func(q): return q.age == 0 and not q.title.visible and not q.units.visible))
	show._process(WreckBurst.LIFE)
	_check("wreck burst: everything goes away, and nothing was added", show.live() == 0 and show.get_child_count() == parts and
			show.get_children().all(func(n): return n is GPUParticles3D or not n.visible) and show.find_children("*", "CollisionObject3D", true, false).is_empty())


## Big wrecks have one weak point that can be reached, a punch on it is a critical hit, and it moves on the way down.
func _weak_ok(p: Player) -> void:
	var t: TrashField = main.world.trash
	var home := p.position
	var weak := t.weak
	weak.set_process(false)
	weak._rng.seed = 16
	var shown := 0
	var open := 0
	var worst := 0.0
	var slowest := 0
	var id := -1
	for i in weak._big:
		if not t.alive[i]:
			continue
		p.position = t.pos[i] + Vector3(t.rad[i] + 2.0, 0, 0)
		open += 1
		var t0 := Time.get_ticks_usec()
		weak._place(i)
		slowest = maxi(slowest, Time.get_ticks_usec() - t0)
		if weak.has(i):
			shown += 1
			worst = maxf(worst, _off_mesh(t.type[i], t.pose(i), weak.point(i)))
			if id < 0 and not t.wreck.has(i) and weak._spots.size() > 3:
				id = i
	print("      weak points on %d of %d wrecks, slowest %.1f ms" % [shown, open, slowest * .001])
	_check("most big wrecks have a weak point that can be reached (%d of %d)" % [shown, open], shown > open * .6)
	_check("weak points lie on the drawn model (%.2f m off)" % worst, worst < .05)
	_check("small trash has no weak point", weak._spots.keys().all(func(i): return Data.trash[t.type[i]].tier >= 5 and not t.slab[i]))
	# A real punch, from where a player would stand.
	var crit: float = Game.stat.crit
	Game.stat.crit = 0.0
	var at := weak.point(id)
	var out: Vector3 = t.pose(id).basis * weak._spots[id].out
	out.y = 0
	var aim := func(point: Vector3) -> void:
		var d := point - p.cam.cam.global_position
		p.cam.cam.global_basis = Basis.looking_at(d)
	p.position = at + out.normalized() * 1.5
	p.position.y = t.floor_height(p.position.x, p.position.z)
	p.cam.set_process(false)
	p.cam.cam.global_position = p.chest() + out.normalized() * .3
	aim.call(at)
	p.combo = 0
	_check("aiming at a weak point picks its wreck", t.pick(p.cam.aim_from(), p.cam.aim_dir(), p.chest(), p.reach()) == id)
	var hp := t.hp[id]
	p._land_punch()
	var full: float = p._damage_now()      # combo has grown since, but does nothing yet
	_check("a weak point lights the critical hit marker", main.hud._hit_left > 0 and main.hud._critical)
	_check("a punch on the weak point is always a critical hit", is_equal_approx(hp - t.hp[id], full * Game.stat.crit_mult * t.item_mult(id)))
	var off := func(up: float) -> int:
		aim.call(weak.point(id) + Vector3(0, up, 0))
		return weak.aimed(p.cam.cam.global_position, p.cam.aim_dir(), p.chest(), p.reach())
	_check("a hit well beside it is not", off.call(WeakSpots.HIT * .5) == id and off.call(WeakSpots.HIT * 1.6) != id)
	weak._look()
	var moves := 0
	var early := 0
	var t0 := 0
	var tests := weak._spots.keys().filter(func(i): return i != id and not t.wreck.has(i)).slice(0, 8)
	for i in tests:
		p.position = t.pos[i] + weak._spots[i].out * (t.rad[i] + 1.0)
		weak._spots[i].glow = weak._make()
		weak.add_child(weak._spots[i].glow)
		for share in [.74, .49, .24]:
			if not weak.has(i):
				break
			at = weak._spots[i].at
			t.damage(i, t.hp[i] - t.hp0[i] * (share + .1), p.position, p)
			weak._process(.01)
			early += int(not weak.has(i) or weak._spots[i].at != at)
			t.damage(i, t.hp[i] - t.hp0[i] * share, p.position, p)
			t0 = Time.get_ticks_usec()
			weak._process(.01)
			slowest = maxi(slowest, Time.get_ticks_usec() - t0)
			moves += int(weak.has(i) and weak._spots[i].at.distance_to(at) > .3)
	_check("weak points move at 75, 50 and 25%% HP, and only then (%d of %d, %d early)" % [moves, tests.size() * 3, early], moves > tests.size() * 2 and early == 0)
	print("      slowest move %.1f ms" % (slowest * .001))
	t.damage(id, 1e6, p.position, p)
	weak._process(.01)
	_check("it is gone with its wreck", not weak.has(id) and weak.aimed(p.cam.aim_from(), p.cam.aim_dir(), p.chest(), p.reach()) != id)
	Game.stat.crit = crit
	p.cam.set_process(true)
	p.position = home
	weak.set_process(true)
	await _frames(3)


## Pause menu, photo mode, a photo, and back to play with nothing changed.
func _photo_mode() -> void:
	var menus: Menus = main.menus
	var w: CityWorld = main.world
	var p: Player = main.player
	var eye: Camera3D = p.cam.cam
	await _press(JOY_BUTTON_START)
	var was := [p.position, eye.global_transform, p.battery, get_viewport().scaling_3d_scale]
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	_check("photo mode opens from the pause menu, without the HUD", menus.stack == ["pause", "photo"] and get_tree().paused and not main.hud.visible)
	if menus.stack != ["pause", "photo"]:
		return
	var photo: PhotoMode = menus._root.find_children("*", "PhotoMode", true, false)[0]
	_check("photo mode starts with the player's view", get_viewport().get_camera_3d() == photo.cam and photo.cam.global_position.distance_to(eye.global_position) < .1)
	if w.trash._render_cells.is_empty():
		w.trash._build_visibility()
	photo.yaw += PI
	await _frames(3)
	var planes: Array[Plane] = photo.cam.get_frustum()
	var seen_ok := true
	for j in w.trash._render_cells.size():
		if w.trash._culled[j] and range(2, 6).all(func(k): return planes[k].distance_to(w.trash._centres[j]) <= 0):
			seen_ok = false
	_check("photo mode draws the trash behind the player", seen_ok and _draw_slots_ok(w.trash))
	var from := [photo.cam.position, photo.fov]
	_stick(JOY_AXIS_LEFT_Y, -1, 1)
	_stick(JOY_AXIS_TRIGGER_RIGHT, 1, 1)
	for a in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_RIGHT]:
		_hold_button(a, true)
	await get_tree().create_timer(.5).timeout
	_check("controller: the photo camera flies, zooms and rolls", photo.cam.position.y > from[0].y + .3 and photo.cam.position.distance_to(from[0]) > .8 and photo.fov < from[1] - 5 and photo.roll < -.1)
	for a in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_RIGHT]:
		_hold_button(a, false)
	_stick(JOY_AXIS_LEFT_Y, 0, 1)
	_stick(JOY_AXIS_TRIGGER_RIGHT, 0, 1)
	var near_ok := true
	for d in [Vector3(1, .2, 0), Vector3(0, -1, 0), Vector3(-1, 0, .3), Vector3.UP]:
		for i in 80:
			photo._go(d)
			var c := photo.cam.position
			near_ok = near_ok and c.distance_to(p.chest()) < PhotoMode.RANGE + 5 and c.y > w.trash.floor_height(c.x, c.z) + .2 and c.y > w.water_level
	_check("the photo camera stays near the robot and above ground and water", near_ok)
	# Along the edge of its range the camera must not end up in a house.
	var at := PhysicsPointQueryParameters3D.new()
	at.collision_mask = 1
	var inside := 0
	for i in 48:
		photo.cam.position = from[0]
		var out := Vector3(sin(i * TAU / 24), .06 * (i / 24), cos(i * TAU / 24))
		for d in [out, out.rotated(Vector3.UP, PI / 4), out.rotated(Vector3.UP, -PI / 4)]:
			for k in 80:
				photo._go(d * .5)
			at.position = photo.cam.position
			inside += w.get_world_3d().direct_space_state.intersect_point(at, 1).size()
	_check("the photo camera stays out of walls (%d inside)" % inside, inside == 0)
	await _press(JOY_BUTTON_Y)
	_check("controller: Y puts the photo camera back", photo.cam.position.distance_to(from[0]) < .1 and photo.roll == 0 and photo.fov == from[1])
	photo.roll = .2
	photo.fov = 49
	await _frames(2)
	var custom := photo.cam.transform
	await _press(JOY_BUTTON_RIGHT_STICK)
	_check("R3 frames the robot in city view", photo.cam.position.distance_to(custom.origin) > .5 and photo.cam.is_position_in_frustum(p.chest()) and photo.roll == 0)
	await _key(KEY_V)
	_check("V restores the previous photo composition", photo.cam.transform.is_equal_approx(custom) and is_equal_approx(photo.fov, 49))
	await _key(KEY_V)
	await _press(JOY_BUTTON_Y)
	_check("reset leaves city view", photo._previous.is_empty() and photo.cam.position.distance_to(from[0]) < .1 and photo.fov == from[1])
	PhotoMode.folder = "user://smoke_photos"
	var im := Image.create(8, 8, false, Image.FORMAT_RGB8)
	var made := [PhotoMode.keep(im, "portland"), PhotoMode.keep(im, "portland")]
	_check("photos are saved under names of their own (%s)" % made[0].get_file(), made[0] != made[1] and made.all(func(f): return f.is_absolute_path() and Image.load_from_file(f) != null))
	for f in made:
		DirAccess.remove_absolute(f)
	_check("a photo that fails is not called saved", PhotoMode.keep(null, "portland") == "")
	photo.take()
	await _press(JOY_BUTTON_Y)
	await _press(JOY_BUTTON_B)
	_check("controller: no button disturbs a photo that is being taken", menus.stack == ["pause", "photo"])
	await _until(func(): return not photo.busy(), 10)
	_check("a photo ends with a message", photo._told > 0 and photo._note.text == ("Saved to " + photo.saved if photo.saved else "The photo could not be saved") and photo.visible)
	if photo.saved:
		DirAccess.remove_absolute(photo.saved)
	DirAccess.remove_absolute(PhotoMode.folder)
	PhotoMode.folder = ""
	await _press(JOY_BUTTON_B)
	_check("controller: B leaves photo mode for the pause menu", menus.stack == ["pause"] and main.hud.visible and get_viewport().get_camera_3d() == eye and get_viewport().scaling_3d_scale == was[3])
	_check("photo mode changes nothing in play", p.position == was[0] and eye.global_transform == was[1] and p.battery == was[2])
	await _press(JOY_BUTTON_B)
	_check("back in play after photo mode", not menus.is_open() and not get_tree().paused)
	# From first person: the camera steps out, and the robot wears what it carries.
	var third := Game.third_person
	var had := p.carried
	Game.third_person = false
	p.hopper[2] += 5
	p.carried += 5
	await _until(func(): return p.rig.fp and p.rig._load > .1, 5)
	await _press(JOY_BUTTON_START)
	menus.open("photo", true)
	await _frames(3)
	photo = menus._root.find_children("*", "PhotoMode", true, false)[0]
	var pieces := 0
	for mm in p.rig._pile._mm:
		pieces += mm.visible_instance_count
	_check("photo mode from first person shows the robot and its load (%d pieces)" % pieces, not p.rig.fp and p.rig._pile.visible and p.rig.parts.Load.visible and pieces > 0 and photo.cam.position.distance_to(p.chest()) > 1.5)
	await _press(JOY_BUTTON_B)
	_check("and goes back to first person", p.rig.fp and not p.rig._pile.visible)
	await _press(JOY_BUTTON_B)
	Game.third_person = third
	p.hopper[2] -= 5
	p.carried = had
	await _until(func(): return not p.rig.fp, 5)


## Interact picks up a real item, and punch or interact throws it.
func _throwing(p: Player) -> void:
	var t: TrashField = main.world.trash
	var c := p.carry
	var spot := p.position
	var third := Game.third_person
	var tutorial := Game.tutorial
	Game.tutorial = 99
	Game.throws = 0
	Game.third_person = true
	p.cam.third = true
	await _until(func(): return not p.rig.fp, 3)
	var used := {}
	var free := func(tier: int, volatile := false) -> int:
		for i in t.count:
			if not used.has(i) and t.alive[i] and not t.hid[i] and not t.slab[i] and not t.wreck.has(i) and not t.moving[i] and Data.trash[t.type[i]].tier == tier and Data.trash[t.type[i]].has("volatile") == volatile and t.pos[i].distance_to(spot) > 12:
				return i
		return -1
	var put := func(i: int, at: Vector3):
		at.y = t.floor_height(at.x, at.z) + t.box_half(i).y
		t.place(i, Transform3D(Basis(), at))
		used[i] = true
		PhysicsServer3D.body_set_state(t.bodies._body[i], PhysicsServer3D.BODY_STATE_TRANSFORM, t.bodies._at(i))
	var face := func(at: Vector3):
		for k in 4:
			var d: Vector3 = at - p.cam.cam.global_position
			p.cam.yaw = atan2(-d.x, -d.z)
			p.cam.pitch = atan2(d.y, Vector2(d.x, d.z).length())
			await _frames(2)
	p.spawn_at(POWER_TEST_SPOT, 0)      # open ground
	p.battery = Game.stat.battery
	await _frames(10)
	var slab := t.slab.find(1)
	_check("throw: packed scrap, wreckage, litter and big things stay where they are", not c.can_lift(slab) and not c.can_lift(t.wreck.keys()[0])
		and not c.can_lift(free.call(1)) and not c.can_lift(free.call(4)) and c.can_lift(free.call(2)) and c.can_lift(free.call(3)))
	var i: int = free.call(3)
	var target: int = free.call(5)
	put.call(target, p.position + Vector3(0, 0, -8))
	put.call(i, p.position + Vector3(0, 0, -1.4))
	await face.call(t.center(i))
	_check("throw: the prompt offers the item in front (%s)" % main.hud._hint, p.aim_item == i and main.hud._hint.ends_with("Pick up"))
	var alive := t.alive_total
	await _tap("interact")
	_check("throw: interact takes the item itself, and no query finds it", c.item == i and t.alive_total == alive and not i in t.near(t.center(i), 1.0) and p.aim_item != i)
	await get_tree().create_timer(.5).timeout
	_check("throw: it is held overhead", t.pos[i].y > p.position.y + 1.5 and Vector2(t.pos[i].x - p.position.x, t.pos[i].z - p.position.z).length() < 1.0)
	var walk := t.pos[i]
	Input.action_press("move_back")
	await get_tree().create_timer(.4).timeout
	Input.action_release("move_back")
	_check("throw: and comes along", t.pos[i].distance_to(walk) > .5 and c.holding())
	var side := p._side
	Game.stat.slam = 1.0
	Input.action_press("slam")
	await _frames(5)
	Input.action_release("slam")
	Game.stat.slam = 0.0
	p.hopper[2] = 5.0
	p.carried = 5.0
	p.spawn_at(p.base_spot(), 0)
	await get_tree().create_timer(.5).timeout
	_check("throw: no slam and no unloading with full hands", p.slam_charge < 0 and not p.unloader.busy() and c.holding())
	p.hopper.fill(0)
	p.carried = 0
	p.spawn_at(POWER_TEST_SPOT, 0)
	await face.call(t.center(target))
	var end := c._preview()
	_check("throw: the guide stops at the obstacle", c._trail.visible and c._trail.layers == p.cam.hands.layer
		and end.distance_to(t.center(target)) < t.box_half(target).length() + t.box_half(i).length() + .5)
	var hp := t.hp[target]
	var power := p.battery
	var told := []
	var hear := func(k: int, _tier: int, by: Player): told.append([k, by])
	t.item_broken.connect(hear)
	await _tap("jump")
	await _tap("punch")
	_check("throw: the guide goes away on release", not c._trail.visible)
	_check("throw: punch throws, also in the air, and does not punch", not c.holding() and p._side == side and p.battery < power - .9)
	await _until(func(): return t.hp[target] < hp, 3)
	var dealt := hp - t.hp[target]
	_check("throw: it hurts what it hits (%.1f, %.1f punches)" % [dealt, dealt / p._damage_now() / t.item_mult(target)], dealt > p._damage_now() and dealt < p._damage_now() * t.item_mult(target) * 5.1)
	await _until(func(): return not t.alive[i] or not t.moving[i], 14)
	_check("throw: what breaks counts for the thrower", told.all(func(e): return e[1] == p or e[0] != i))
	i = free.call(2)
	put.call(i, p.position + Vector3(0, 0, -1.3))
	await _frames(3)
	c.lift(i)
	await _tap("interact")
	_check("throw: interact throws too, once the item is up", c.holding())
	await _until(func(): return not c.holding(), 2)
	_check("throw: then its body flies, and a second press does not catch it", t.moving[i] == 1 and not t.held.has(i) and not c.can_lift(i))
	# What a throw does, in punches. A lighter piece beside the direct hit gets half, and so does the item itself.
	await _until(func(): return not t.alive[i] or not t.moving[i], 14)
	var tv: int = free.call(3)
	put.call(tv, p.position + Vector3(0, 0, -4))
	var hit: int = free.call(2)
	put.call(hit, t.pos[tv] + Vector3(0, 0, -.7))
	var beside: int = free.call(2)
	put.call(beside, t.pos[tv] + Vector3(.8, 0, .1))
	for k in [tv, hit, beside]:
		t.hp0[k] = 1000.0
		t.hp[k] = 1000.0
	var punch := p._damage_now()
	c.land(tv, 100.0, Vector3(0, 0, -13))
	t.damage(tv, c.wear(tv, 100.0), p.position, p)
	_check("throw: the item itself loses at most 2.5 punches (%.1f)" % ((1000.0 - t.hp[tv]) / punch), t.hp[tv] < 1000 and 1000.0 - t.hp[tv] <= punch * 2.51)
	_check("throw: a light piece beside the direct hit gets half a blow, whatever its toughness (%.1f)" % ((1000.0 - t.hp[beside]) / punch),
		t.hp[hit] < 1 and t.hp[beside] < 1000 and 1000.0 - t.hp[beside] <= punch * t.item_mult(beside) * 2.51)
	for k in [tv, hit, beside]:
		if t.alive[k]:
			t._remove(k)
	var edge: int = free.call(3)
	Game.third_person = false
	p.cam.third = false
	p.spawn_at(Vector3(18, 0, main.world.def.bounds.end.y - .6), PI)
	await _until(func(): return p.rig.fp, 3)
	c.lift(edge)
	await get_tree().create_timer(.5).timeout
	c.drop()
	_check("throw: dropping clears the guide", not c._trail.visible)
	_check("throw: nothing gets through the edge of the city", main.world.def.bounds.has_point(Vector2(t.pos[edge].x, t.pos[edge].z)))
	Game.third_person = true
	p.cam.third = true
	p.spawn_at(POWER_TEST_SPOT, 0)
	await _until(func(): return not p.rig.fp, 3)
	var drum: int = free.call(3, true)
	put.call(drum, p.position + Vector3(0, 0, -1.4))
	c.lift(drum)
	await face.call(t.center(target))
	told.clear()
	await _tap("punch")
	await _until(func(): return not t.alive[drum], 4)
	_check("throw: a drum blows up where it lands, for the thrower (%.1f m away, %d broken)" % [t.pos[drum].distance_to(p.position), told.size()], [drum, p] in told and t.pos[drum].distance_to(p.position) > 3)
	_check("throw: the prompt has done its work after three", Game.throws == Carry.LESSONS)
	await _until(func(): return t.blasts.burning.is_empty(), 6)
	i = free.call(3)
	put.call(i, p.position + Vector3(0, 0, -1.4))
	await face.call(t.center(i))
	_check("throw: but the button still works", main.hud._hint == "" and p.interact.best.get("priority", 0) == Carry.PRIORITY)
	c.lift(i)
	await _frames(3)
	t._remove(i)
	await _frames(3)
	_check("throw: an item that is swept away leaves the hands", not c.holding() and t.held.is_empty())
	i = free.call(3)
	c.lift(i)
	await _frames(3)
	c.drop()
	_check("throw: a dropped item is nobody's blow", t.bodies._item[i].by == null and not t.held.has(i))
	_check("throw: everything is still drawn once", _draw_slots_ok(t))
	t.item_broken.disconnect(hear)
	Game.third_person = third
	p.cam.third = third
	Game.tutorial = tutorial
	p.battery = Game.stat.battery
	p.spawn_at(spot, 0)
	await _until(func(): return t.bodies.awake() == 0 and t.bodies._queue.is_empty() and t.blasts.burning.is_empty(), 15)


## Volatile trash hisses, blows up and takes its neighbours along, but only after a real blow.
func _blasts_ok(p: Player) -> void:
	var t: TrashField = main.world.trash
	var b := t.blasts
	var spot := p.position
	_check("gas, fuel, oil and toxic waste are volatile", Data.trash.filter(func(d): return d.has("volatile")).map(func(d): return d.id) ==
		["jerry_can", "gas_cylinder", "oil_barrel", "toxic_drum"])
	var is_volatile := func(i: int) -> bool: return t.alive[i] and not t.hid[i] and Data.trash[t.type[i]].has("volatile")
	await _until(func(): return t.bodies.awake() == 0 and t.bodies._queue.is_empty() and b.burning.is_empty(), 15)      # what fell in the checks before this one
	var all := range(t.count).filter(is_volatile)
	var a := -1
	var next := -1
	var plain := -1
	for i in all:      # one with another volatile item and some light trash well inside its blast
		next = -1
		plain = -1
		for j in t.near(t.center(i), b.radius(i) * .8):
			if j != i and is_volatile.call(j):
				next = j
			elif Data.trash[t.type[j]].tier <= 2 and not is_volatile.call(j):
				plain = j
		if next >= 0 and plain >= 0:
			a = i
			break
	_check("a chain of volatile items exists (%d volatile)" % all.size(), a >= 0)
	if a < 0:
		return
	var far := all.filter(func(i): return t.alive[i] and t.pos[i].distance_to(t.pos[a]) > 30)
	var kept := t._sweep
	t._sweep = [far[0]]
	t._sweep_wait = 9.0
	t._process(.01)
	t.bodies._crash(far[1], 1000.0)      # a sweep makes piles fall
	t._sweep_wait = 0.0
	t._process(.01)
	_check("a sweep lights no fuse", b.burning.is_empty() and not t.alive[far[0]] and not t.alive[far[1]])
	t._sweep = kept
	t._hush = 0.0
	var told := {}
	var order := []
	var hear := func(i: int, _tier: int, by: Player):
		told[i] = by
		order.append([i, Engine.get_process_frames()])
	t.item_broken.connect(hear)
	p.spawn_at(t.pos[a] + Vector3(2, 0, 0), 0)
	var power := p.battery
	var broke := t.damage(a, 1e6, p.position)
	t.damage(a, 1e6, p.position, p)
	_check("a blow on a hissing item only claims it", t.hp[a] > 0 and b.burning[a].by == p)
	await _frames(3)
	_check("a volatile item hisses first", not broke and t.alive[a] and b.burning.has(a) and told.is_empty())
	var pushed := [0.0]
	await _until(func():
		pushed[0] = maxf(pushed[0], p.velocity.length())
		return b.burning.is_empty(), 6)
	t.item_broken.disconnect(hear)
	_check("the blast breaks what is around it, for the same player (%d items)" % told.size(), not t.alive[a] and told.get(a) == p and told.get(plain) == p)
	var frame := {}
	for e in order:
		frame[e[0]] = e[1]
	_check("the next volatile item follows a moment later", told.get(next) == p and frame[next] > frame[a])
	_check("a blast pushes the player and takes no power", pushed[0] > 1.0 and p.battery > power - 3 and not p.dead)
	await _until(func(): return not p._air, 3)
	p.spawn_at(spot, 0)


## Every third punch that lands in a row is an overhand, with the time and damage of any other.
func _combo_check(p: Player) -> void:
	var saved := Game.stat
	for ranks in [{"d_combo": 1, "d_rate": 2}, {"d_flurry": 1}, {"d_flurry": 1, "d_rate": 8}]:
		Game.stat = Game.derive(ranks)
		for fps in [30, 60, 120]:
			p.combo = 0
			var base := p._damage_now()
			for hit in 12:
				p.build_combo()
				for frame in ceili(fps / Game.stat.rate):
					p._decay_combo(1.0 / fps)
				if hit == 2:
					_check("combo: three connected hits build damage at %d fps" % fps, p.combo > .2 and p._damage_now() > base)
			_check("combo: full after twelve hits at %d fps" % fps, p.combo == 1 and is_equal_approx(p._damage_now(), base * (1 + 2 * Game.stat.combo)))
			p._decay_combo(4.2)
			_check("combo: a pause between hits clears the chain", p.combo == 0)
	Game.stat = saved


func _haymaker_ok(p: Player, target: int) -> void:
	_combo_check(p)
	var t: TrashField = main.world.trash
	var crit: float = Game.stat.crit
	Game.stat.crit = 0.0
	p.cam.set_process(false)      # the kick must not move the aim, and fov_kick stays readable
	var swings := []
	var dealt := []
	var waits := []
	var fov := []
	var swing := func(gap: float, land := true) -> void:
		p._since_landed = gap
		p._start_punch()
		waits.append([p._punch_cd, p._punch_hit])
		swings.append(p._haymaker and p.rig._haymaker and p.cam.hands._haymaker)
		p._punch_hit = -1      # lands by hand, so that a slow machine changes nothing
		p.combo = 0
		p.cam._fov_kick = 0
		var hp := t.hp[target]
		var from := p.cam.cam.global_basis
		if not land:
			p.cam.cam.global_basis = Basis.looking_at(Vector3.UP, Vector3.RIGHT)
		p._land_punch()
		p.cam.cam.global_basis = from
		dealt.append(hp - t.hp[target])
		fov.append(p.cam._fov_kick)
	p._landed = 0
	for i in 7:
		swing.call(INF if i == 0 else .5)
	_check("haymaker: every third punch in a row %s" % [swings], swings == [false, false, true, false, false, true, false])
	_check("haymaker: triple damage every third hit", range(7).all(func(i): return dealt[i] > 0 and is_equal_approx(dealt[i], dealt[0] * (3 if swings[i] else 1))))
	_check("haymaker: the same timing as any punch", waits.all(func(w): return w == waits[0]))
	_check("haymaker: it kicks the view harder", fov[2] == 3.0 and fov[5] == 3.0 and fov[0] < 1 and fov[3] < 1)
	_check("haymaker: leaves time alone", Engine.time_scale == 1.0 and p.impact._throw == Vector3.ZERO)
	swings.clear()
	p._landed = 2
	for gap in [1.0, .5, .5]:
		swing.call(gap)
	_check("haymaker: a pause starts the count again %s" % [swings], swings == [false, false, true])
	swings.clear()
	p._landed = 2
	swing.call(.5, false)
	for i in 3:
		swing.call(.5)
	_check("haymaker: a miss uses it up %s" % [swings], swings == [true, false, false, true] and dealt[-4] == 0)
	# Drawn: the fist goes up over the shoulder in both views, and only for a haymaker.
	var high := []
	p.set_process(false)
	for big in [false, true]:
		p.rig._punch = 1
		await _until(func(): return p.cam.hands._punch >= 1, 2)
		p.rig.punch(1, .5, big)
		var top := -INF
		while p.rig._punch < 1:
			await get_tree().process_frame
			top = maxf(top, p.rig._pose.UpperArmR.x)
		high.append(top)
	p.set_process(true)
	_check("haymaker: the arm swings over the top (%.2f, %.2f)" % high, high[1] > high[0] + .3)
	t.hp[target] = t.hp0[target]
	p._landed = 0
	p.combo = 0
	Game.stat.crit = crit
	p.cam.set_process(true)
	await _frames(3)


## Heavy blows stop time for a moment, and always give it back.
func _weight_ok(p: Player) -> void:
	var t: TrashField = main.world.trash
	var was := p.position
	var look := Vector2(p.cam.yaw, p.cam.pitch)
	var im := p.impact
	# A real punch on a tier 6 wreck that is nearly gone.
	var target := -1
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier == 6:
			var c := t.center(i)
			for q in 8:
				var side := Vector3.FORWARD.rotated(Vector3.UP, q * TAU / 8)
				p.spawn_at(c - side * (t.rad[i] + 1.0), atan2(-side.x, -side.z))
				await _frames(3)
				var d := c - p.cam.aim_from()
				p.cam.yaw = atan2(-d.x, -d.z)
				p.cam.pitch = atan2(d.y, Vector2(d.x, d.z).length())
				await _frames(3)
				if t.pick(p.cam.aim_from(), p.cam.aim_dir(), p.chest(), p.reach()) == i:
					target = i
					break
		if target >= 0:
			break
	_check("weight: a tier 6 wreck can be aimed at", target >= 0)
	if target < 0:
		return
	var power: float = Game.stat.power
	Game.stat.power = 1.0 / 64.0      # exactly representable in the wreck’s float32 health
	await _haymaker_ok(p, target)
	p._land_punch()
	await _frames(1)
	_check("weight: a punch that breaks nothing leaves time alone", t.alive[target] and t.hp[target] < t.hp0[target] and Engine.time_scale == 1.0 and im._throw == Vector3.ZERO)
	t.hp[target] = .0001
	p._land_punch()
	_check("weight: the punch broke it", not t.alive[target])
	_check("mix: a tier 6 break ducks the score", Sfx._dip() > Sfx.DUCK_LEAST)
	await _frames(1)      # one frame: a slow machine may be past the stop after two
	_check("weight: a tier 6 break stops time and throws the camera", Engine.time_scale < .1 and im._throw.length() > .3)
	await _until(func(): return Engine.time_scale > .2, 1)
	_check("weight: then slow motion", Engine.time_scale > .2 and Engine.time_scale < .6)
	await _until(func(): return Engine.time_scale == 1.0, 2)
	_check("weight: then normal time", Engine.time_scale == 1.0 and not im._on)
	im._since_stop = INF
	im.strike(6, Vector3.FORWARD)
	await _frames(1)
	var stopped := Engine.time_scale < .1
	await _until(func(): return Engine.time_scale > .1, 1)
	_check("weight: no second slow motion within 20 s", stopped and Engine.time_scale == 1.0)
	im.strike(5, Vector3.FORWARD)
	await _frames(2)
	_check("weight: no second stop within .4 s", Engine.time_scale == 1.0)
	im._since_stop = INF
	im.strike(3, Vector3.FORWARD)
	await _frames(2)
	_check("weight: light trash has none", Engine.time_scale == 1.0)
	# A pause in the middle.
	im._since_slow = INF
	im.strike(6, Vector3.FORWARD)
	await _frames(1)
	stopped = Engine.time_scale < .1
	get_tree().paused = true
	await _frames(2)
	_check("weight: a menu gets normal time", stopped and Engine.time_scale == 1.0)
	get_tree().paused = false
	await _frames(2)
	_check("weight: and it stays normal", Engine.time_scale == 1.0)
	# A district comes back with the blow: the camera must not return from the flight to a tilted view.
	im._since_stop = INF
	im.strike(6, Vector3.FORWARD)
	await _frames(1)
	main._fly_over(main.world.key, 0)
	await _until(func(): return im._throw.length() < .01, 2)
	_check("weight: a camera flight ends it, and the throw fades meanwhile", p.flight != null and im._throw.length() < .01 and Engine.time_scale == 1.0)
	if p.flight:
		p.flight.free()
		p.flight = null
	# Only the player's own hands: not a collapse, which carries their name, and not a bot.
	var heavy := []
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier == 4:
			heavy.append(i)
			if heavy.size() == 2:
				break
	im._since_stop = INF
	im._since_slow = INF
	im._throw = Vector3.ZERO
	var quake: float = Game.stat.quake
	Game.stat.quake = 1.0
	t.damage(heavy[0], 1e6, t.pos[heavy[0]], p)
	Game.stat.quake = quake      # at once, or the chain runs through the whole pile
	t.damage(heavy[1], 1e6, t.pos[heavy[1]])
	await _frames(1)
	var calm := Engine.time_scale == 1.0
	await _frames(1)
	_check("weight: a chain collapse and a bot have none", calm and Engine.time_scale == 1.0 and im._throw == Vector3.ZERO)
	# Kinetic Wave.
	var wave: float = Game.stat.wave
	Game.stat.wave = 1.0
	p.battery = Game.stat.battery
	p.wave_cd = 0
	var open := -1      # one that lies in the open, where the wave runs at its height
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and Data.trash[t.type[i]].tier == 4 and absf(t.pos[i].y - t.floor_height(t.pos[i].x, t.pos[i].z)) < .5:
			open = i
			break
	p.spawn_at(t.pos[open] + Vector3(0, 0, t.rad[open] + 1.5), 0)
	await _frames(3)
	im._since_stop = INF
	t.hp[open] = .0001
	p._do_wave()
	await _until(func(): return Engine.time_scale < .1, 1)
	_check("weight: a wave that breaks something heavy stops time", not t.alive[open] and Engine.time_scale < .1)
	await _until(func(): return Engine.time_scale == 1.0, 2)
	await get_tree().create_timer(.6).timeout
	var hud: Hud = main.hud
	var left := p.battery
	var idle := hud._wave_no
	p._do_wave()
	_check("wave: refused while it recharges, and its icon shakes", p.wave_cd > 0 and idle == 0 and hud._wave_no == 1 and p.battery == left)
	hud._wave_no = 0
	p.wave_cd = 0
	p.battery = 5
	p._do_wave()
	_check("wave: refused on a low battery too", p.wave_cd == 0 and hud._wave_no == 1 and p.battery == 5)
	p.battery = left
	Game.stat.wave = wave
	Game.stat.power = power
	# The setting.
	var shake: float = Game.settings.shake
	Game.settings.shake = 0.0
	im._since_stop = INF
	im._since_slow = INF
	im._throw = Vector3.ZERO
	im.strike(6, Vector3.FORWARD, 1.0)
	im.shove(Vector3.DOWN, .3)
	await _frames(2)
	_check("weight: Camera shake at 0 turns all of it off", Engine.time_scale == 1.0 and im._throw == Vector3.ZERO)
	Game.settings.shake = shake
	# A slam stops only when it hits something.
	var slam: float = Game.stat.slam
	Game.stat.slam = 1.0
	p.battery = Game.stat.battery
	p._punch_cd = 0
	var near := t.near(p.position, 6.0)
	if near.is_empty():
		p.spawn_at(t.pos[target], 0)
	im._since_stop = INF
	Input.action_press("slam")
	await _frames(3)
	# process_frame runs after physics but before the rig places the decal. Compare both at frame end.
	await get_tree().create_timer(0).timeout
	var footprint := p.rig._footprint
	var start := footprint.size.x
	var fx := p.charge_fx
	_check("slam: a charge hums and draws dust and sparks, and is not full yet", Sfx._loops.servo_loop.on and fx._dust.emitting and fx._sparks.emitting and not fx.full)
	var low: float = Sfx._loops.servo_loop.p.pitch_scale
	_check("slam: footprint follows the fists", footprint.visible and footprint.global_position.is_equal_approx(p.slam_center()))
	await _until(func(): return p.slam_charge >= 1, 2)
	_check("slam: footprint grows to the equipped diameter", footprint.size.x > start and is_equal_approx(footprint.size.x, 2.0 * Game.stat.slam_radius))
	await get_tree().create_timer(0).timeout
	_check("slam: a full charge flashes, and the hum is at its top", fx.full and fx.flash > .5 and Sfx._loops.servo_loop.p.pitch_scale > low + .3)
	await _until(func(): return fx.flash == 0, 2)
	await _frames(3)
	_check("slam: it flashes once, then trembles while held", fx.full and fx.flash == 0 and p.cam._kick > 0 and p.slam_charge == 1)
	var charge_before := p.battery
	im._since_stop = INF
	Input.action_release("slam")
	await _until(func(): return Engine.time_scale < .1, 1)
	_check("slam: a full one ducks the score", Sfx._duck_db == Sfx.DUCK_MOST and Sfx._dip() > 0)
	_check("slam: a full one costs what it did", absf(charge_before - p.battery - 3.0 * Game.stat.drain) < .3)
	_check("slam: release ends the hum and the dust", not Sfx._loops.servo_loop.on and not fx._dust.emitting and not fx.full)
	var cracks := fx._cracks.filter(func(d): return d.visible)
	_check("slam: it leaves one crack", cracks.size() == 1)
	_check("slam: release clears the footprint", not footprint.visible)
	_check("weight: a slam that hits stops time", Engine.time_scale < .1)
	await _until(func(): return Engine.time_scale == 1.0, 2)
	Game.stat.slam = slam
	fx.crack(p.position, .3)
	var sizes := fx._cracks.filter(func(d): return d.visible).map(func(d): return d.size.x)
	_check("slam: a weaker one leaves a smaller crack %s" % [sizes], sizes.size() == 2 and sizes.min() < sizes.max() * .6)
	await _until(func(): return not fx._cracks.any(func(d): return d.visible), 5)
	_check("slam: cracks fade away", not fx._cracks.any(func(d): return d.visible))
	p.hopper.fill(0)
	p.carried = 0
	p.battery = Game.stat.battery
	p.spawn_at(was, look.x)
	p.cam.pitch = look.y
	await _frames(3)


# A long wreck can reach the lens even when its centre is outside the old point query.
func _wreck_view(t: TrashField) -> bool:
	for i in t.count:
		if not t.alive[i] or t.hid[i] or Data.trash[t.type[i]].id != "crushed_container":
			continue
		var box := t.slot_mm[i].mesh.get_aabb()
		for corner in 8:
			var lens := t.pose(i) * box.get_endpoint(corner)
			if i in t.near(lens, 1.15):
				continue
			t.veil(lens, lens, .15)
			var hidden := t._veiled.has(i) and t.slot_i[i] < 0
			var clear := lens + Vector3.UP * 15
			t.veil(clear, clear, .15)
			return hidden and not t._veiled.has(i) and _draw_slots_ok(t)
	return false


# The visible prefix must be a bijection after removal, exposure and reload.
func _draw_slots_ok(t: TrashField) -> bool:
	var expected := 0
	for i in t.count:
		if not t.alive[i] or t.wreck.has(i) or t.hid[i] or t._outside[i] or t._veiled.has(i):
			continue
		var mm := t.slot_mm[i]
		var slot := t.slot_i[i]
		if mm == null or slot < 0 or slot >= mm.visible_instance_count or mm.get_meta("ids")[slot] != i:
			return false
		expected += 1
	for batch in t._batches:
		expected -= batch.multimesh.visible_instance_count
	return expected == 0


# Compare incremental invalidation against a full scan of all resting slabs.
func _heights_ok(t: TrashField) -> bool:
	var full := PackedFloat32Array()
	full.resize(t._top.size())
	for i in t.count:
		if not t.slab[i] or not t.alive[i] or t.moving[i]:
			continue
		var cells := t._cells(i)
		for z in range(cells.position.y, cells.end.y):
			for x in range(cells.position.x, cells.end.x):
				var k := z * t._tw + x
				full[k] = maxf(full[k], t._dome(i, x, z))
	for k in full.size():
		if not t._queued[k] and full[k] != t._top[k]:
			return false
	return true


# A triangle must always move as a unit, even at material or fracture seams.
func _indexed_shards_ok(shards: Shards) -> bool:
	var corners := 0
	var vertices := 0
	for mesh: ArrayMesh in shards._meshes.values():
		var streams := mesh.surface_get_arrays(0)
		var ids: PackedInt32Array = streams[Mesh.ARRAY_INDEX]
		var data: PackedFloat32Array = streams[Mesh.ARRAY_CUSTOM0]
		var bounds: PackedFloat32Array = streams[Mesh.ARRAY_CUSTOM1]
		var points: PackedVector3Array = streams[Mesh.ARRAY_VERTEX]
		if ids.is_empty() or ids.size() % 3 or data.size() != points.size() * 4 or bounds.size() != points.size():
			return false
		for k in range(0, ids.size(), 3):
			var base := ids[k] * 4
			var center := Vector3(data[base], data[base + 1], data[base + 2])
			for j in 3:
				var id := ids[k + j]
				if data[id * 4 + 3] != data[base + 3] or points[id].distance_to(center) > bounds[id] + .0001:
					return false
		corners += ids.size()
		vertices += points.size()
	print("SHARDS vertices=%d corners=%d" % [vertices, corners])
	return vertices < corners


## The survey pulse says what the trash around a time capsule is worth.
func _survey_ok(w: CityWorld, cap: Capsules.TimeCapsule) -> void:
	var t := w.trash
	var s := t._survey
	for key in ["trash", "crust"]:      # whoever asks for a material first decides how it looks
		var mat := Mats.surf(key)
		_check("%s keeps its own texture scale and has the mark colours" % key, mat.get_shader_parameter("tex_scale") == {"trash": 1.7, "crust": 1.1}[key] and mat.get_shader_parameter("mark_color") != null)
	var of := func(id: String) -> int: return Data.trash_index[id]
	_check("survey marks: more worth is brighter", s.glow[of.call("apple_core")] < s.glow[of.call("fridge")] and s.glow[of.call("fridge")] < s.glow[of.call("city_bus")])
	_check("survey marks stay within the range of the shader", Array(s.glow).all(func(g): return g > 0 and g < 1))
	_check("survey marks: the main material gives the colour", s.kind[of.call("fridge")] == 3 and s.kind[of.call("laptop")] == 5 and s.kind[of.call("gas_cylinder")] == Survey.VOLATILE)
	_check("survey marks: packed scrap is the faintest", s.glow[Data.slabs[0]] <= s.glow[of.call("apple_core")])
	var said := t.survey(cap.position, 12)
	var loose := t._marked.keys().filter(func(i): return not t.slab[i])
	var rich: int = loose.reduce(func(a, b): return b if s.total[t.type[b]] > s.total[t.type[a]] else a)
	_check("the survey counts and names the richest item (%s)" % said.text, said.text.begins_with("%d items" % loose.size()) and
		said.item == rich and Data.trash[t.type[rich]].name in said.text and said.kind in Data.MATERIALS and "time capsule" in said.text)
	_check("the survey lights a buried time capsule", w.capsules._hints.has(cap) and cap.buried and not cap.visible)
	var empty := t.survey(Vector3(0, 500, 0), 5)
	_check("a survey of nothing has no target", empty.text == "No trash in range" and empty.item == -1)
	t._marked.clear()


## Can the robot walk to within reach of every buried capsule, once the trash is gone? Fills the city from the spawn, scenery only.
func _capsules_reachable() -> Array[int]:
	var w: CityWorld = main.world
	var shape := SphereShape3D.new()
	shape.radius = .5
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	var space := w.get_world_3d().direct_space_state
	var todo: Array[Vector2i] = [Vector2i(int(w.def.spawn.x), int(w.def.spawn.z))]
	var seen := {todo[0]: true}
	var missing: Array[int] = []
	for c in w.capsules.all:
		missing.append(c.id)
	while todo.size():
		var at: Vector2i = todo.pop_back()
		for c in w.capsules.all:
			if Vector2(c.position.x, c.position.z).distance_to(at) < Capsules.REACH - .8:
				missing.erase(c.id)
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var to: Vector2i = at + d
			if seen.has(to) or not w.def.bounds.has_point(to) or w.is_water(to.x, to.y):
				continue
			seen[to] = true
			q.transform.origin = Vector3(to.x, w.height_at(to.x, to.y) + 1.0, to.y)
			if space.intersect_shape(q, 1).is_empty():
				todo.append(to)
	return missing


## Unloads one full hopper and returns [scrap the press got as a share of it, seconds, a punch was thrown].
## how: "idle", "beat" (a press as each armful lands), "mash" (a press every other frame) or "hold".
func _unload(how: String) -> Array:
	var p: Player = main.player
	var w: CityWorld = main.world
	var un := p.unloader
	await _until(func(): return not un.owns_punch() and w.compound.queued <= 0, 20)
	Game.stat.press = 0.0      # so that everything stays in the queue, where it can be counted
	p.battery = Game.stat.battery
	p.hopper.fill(0)
	p.hopper[2] = p.capacity() * .75
	p.hopper[4] = p.capacity() * .25
	var load_units := p.hopper.duplicate()
	p.carried = p.capacity()
	var side := p._side
	var t := Time.get_ticks_msec()
	var down := false
	_gaps = -1
	_landed = 0
	_astray = 0.0
	_hottest = 0.0
	_surges = 0
	w.reclaimer.heat = 0.0
	w.reclaimer._flare = 0.0
	var flare := 0.0
	var got := 0.0
	un.rhythm._hits = 0
	un.rhythm._loads = 0
	var shown := false
	while (p.carried > 0 or un.owns_punch() or un._air > 0) and Time.get_ticks_msec() - t < 20000:
		await get_tree().process_frame
		var beat := un.rhythm.beats
		_hottest = maxf(_hottest, w.reclaimer.heat)
		_surges += int(w.reclaimer._flare > flare)
		flare = w.reclaimer._flare
		if w.compound.queued > got and beat.size():
			_landed += 1
			_astray = maxf(_astray, absf(beat[0]))
		got = w.compound.queued
		var hint: bool = main.hud._hint.ends_with("ring closes")
		if hint and not shown:
			shown = true
			_gaps = 0
		_gaps += int(shown and not hint and p.carried > 0)
		var want: bool = {"idle": false, "beat": beat.size() > 0 and beat[0] < .02, "mash": not down, "hold": true}[how] and un.busy()
		if want != down:
			down = want
			if down:
				Input.action_press("punch")
			else:
				Input.action_release("punch")
	Input.action_release("punch")
	var out := [w.compound.queued / p.capacity(), (Time.get_ticks_msec() - t) / 1000.0, p._side != side]
	await get_tree().process_frame      # the Tipping Frame returns to idle before the rhythm clears
	if how == "beat":
		var extra := 0.0
		for m in 5:
			extra += (w.compound.queue[m] - load_units[m]) * Game.unit_value(Data.MATERIALS[m], w.heal)
		_check("press recap matches the extra scrap in the queue", un.rhythm._recap_t > 0 and absf(un.rhythm._recap - extra) < .001)
	else:
		_check("no press recap without extra scrap", un.rhythm._recap_t == 0)
	w.compound.queue.fill(0)
	w.compound.queued = 0
	w.compound._riding.fill(0)
	w.compound._loads.clear()
	Game.stat.press = Data.BASE.press
	return out


## Pressing punch on the beat of the press.
func _rhythm() -> void:
	var r := PressRhythm.new()
	r.expect(.5)
	r.tick(.37)
	_check("rhythm: a press .13 s early is too soon", not r.press() and r.bonus() == 0)
	var hits := 0
	for off in [-.11, 0.0, .11, .11]:
		r.expect(.5)
		r.tick(.5 + off)
		hits += int(r.press())
	_check("rhythm: the window is over 200 ms, and four hits pay +15%%, not more (%d)" % hits, hits == 4 and is_equal_approx(r.bonus(), .15))
	r.expect(.1)
	r.tick(.3)
	_check("rhythm: a missed beat ends the bonus", r.bonus() == 0 and r.beats.is_empty())
	_check("rhythm: a press just after it is late", not r.press() and r._word == "Too late")
	r.expect(.1)
	r.expect(.5)
	r.tick(.3)
	_check("rhythm: a late press leaves the next beat alone", not r.press() and r._word == "Too late" and r.beats.size() == 1)
	r.tick(.2)
	_check("rhythm: and that beat can be hit", r.press())
	var misses := [0]
	r.missed.connect(func(): misses[0] += 1)
	for i in 6:
		r.expect(.1)
		r.tick(.1)
		r.press()
	_check("rhythm: the chain counts to 5, but pay and speed stop at 3", r.chain == PressRhythm.PEAK and is_equal_approx(r.bonus(), .15) and is_equal_approx(r.speed(), 1.45))
	r.clear()
	r.expect(.1)
	r.tick(.3)
	_check("rhythm: the end of a load is no miss, and neither is a beat without a chain", misses[0] == 0)
	for soon in [true, false]:
		r.chain = 2
		r.expect(.3)
		r.tick(.1 if soon else .5)
		r.press()
	_check("rhythm: a chain that breaks, by a bad press or none, is one miss (%d of 2)" % misses[0], misses[0] == 2 and r.chain == 0)
	r.clear()
	r.chain = PressRhythm.TOP
	var fastest: float = Unloader.CYCLE / Game.derive({"l_hand": 8}).unload
	_check("rhythm: windows never touch, and a hit never slows an armful", r.cycle(fastest) > PressRhythm.EARLY + PressRhythm.LATE + .05 and r.cycle(fastest) < fastest and r.cycle(.2) == .2)
	var unload: float = Game.stat.unload
	var plain := await _unload("idle")
	_check("unloading without a press pays exactly the load (%.3f)" % plain[0], absf(plain[0] - 1) < .001)
	_check("furnace: stays cold without a press on the beat", _hottest == 0 and _surges == 0)
	_check("each beat is the moment an armful lands (%d, %.3f s off at most)" % [_landed, _astray], _landed >= 4 and _astray < .06)
	_check("the hint stays from the first armful to the last (%d frames without)" % _gaps, _gaps == 0 and main.player.unloader.rhythm._loads == 1)
	var record := Game.record(main.world.key)
	record.hot_loads = 4
	var chips := Game.chips
	var good := await _unload("beat")
	_check("sorting: the fifth full heat chain uncovers one Chip", record.hot_loads == 5 and Game.chips == chips + 1)
	_check("on the beat it pays more and goes faster (x%.3f, %.1f s instead of %.1f s)" % [good[0], good[1], plain[1]], good[0] > 1.06 and good[0] <= 1.15 and good[1] < plain[1] * .9)
	_check("furnace: a whole load on the beat heats it up, to one surge (%.2f, %d)" % [_hottest, _surges], _hottest >= 1 and _surges == 1)
	_check("the press takes the punch button", not good[2])
	await _furnace()
	var mash := await _unload("mash")
	_check("hammering the button pays nothing (x%.3f)" % mash[0], absf(mash[0] - 1) < .001 and not mash[2])
	var hold := await _unload("hold")
	_check("holding the button does not stop the work (%.1f s)" % hold[1], absf(hold[0] - 1) < .001 and hold[1] < plain[1] * 1.2 and not hold[2])
	var p: Player = main.player
	p.near_base = false
	p.unloader.mode = Unloader.ARMFUL
	p.aim_item = -1
	var owned := p.unloader.owns_punch()
	p.aim_item = 0
	_check("on a Relay Pad, trash in reach gets the punch", owned and not p.unloader.owns_punch())
	p.near_base = true
	_check("on the plate the press keeps it", p.unloader.owns_punch())
	p.unloader.mode = Unloader.IDLE
	Game.stat.unload = Game.derive({"l_hand": 8}).unload
	plain = await _unload("idle")
	_check("so it is with every Quick Hands rank (%d, %.3f s off at most)" % [_landed, _astray], _landed >= 4 and _astray < .06)
	good = await _unload("beat")
	_check("the beat can be hit with every Quick Hands rank (x%.3f)" % good[0], good[0] > 1.06 and good[0] <= 1.15)
	var grab: float = Game.stat.grab
	for more in [.10, .25]:
		Game.stat.grab = grab + more
		good = await _unload("beat")
		_check("furnace: so it does with Wide Claws, which leave fewer beats (%.2f, %d)" % [_hottest, _surges], _hottest >= 1 and _surges == 1)
	Game.stat.grab = grab
	Game.stat.tip = 1.0
	good = await _unload("beat")
	_check("furnace: and with the one beat of the Tipping Frame (%.2f, %d)" % [_hottest, _surges], _hottest >= 1 and _surges == 1)
	_check("the Tipping Frame has one beat for the whole load (x%.3f)" % good[0], absf(good[0] - 1.1) < .001)
	Game.stat.tip = 0.0
	Game.stat.unload = unload
	await _frames(2)
	var side: int = main.player._side
	main.player.battery = Game.stat.battery
	await _tap("punch")
	_check("with an empty hopper, punch is a punch again", main.player._side != side)
	# A press that began while the hopper emptied, and is still down after it.
	p.hopper[2] = 2.0
	p.carried = 2.0
	await _until(func(): return p.unloader.busy(), 3)
	Input.action_press("punch")
	await _until(func(): return not p.unloader.busy(), 5)
	side = p._side
	await _until(func(): return p._side != side, 2)
	_check("punch held through the last armful goes on as punches", p._side != side and p.carried <= 0)
	Input.action_release("punch")
	await _pad_fight()


## The heat of the Reclaimer follows the chain of whoever unloads at the Drop-off machine.
func _furnace() -> void:
	var p: Player = main.player
	var press: Reclaimer = main.world.reclaimer
	var rhythm := p.unloader.rhythm
	# _unload clears the accounts, but pieces still on the belt light the coil as the drums bite.
	var line: SortBelt = main.world.sort_belt
	await _until(func(): return _units(line._waiting.values()) <= .01 and not line.pieces.any(func(n): return n.visible), 30)
	await _until(func(): return press.heat <= 0 and press._chew == 0 and not p.unloader.owns_punch(), 10)
	p.unloader.set_process(false)      # so that nothing but this check moves the chain
	var fire := []
	for hits in [2, 4]:
		rhythm.chain = hits
		await _until(func(): return is_equal_approx(press.heat, p.unloader.heat()), 2)
		fire.append(press._fire.light_energy)
	_check("furnace: burns brighter with each step (%.1f, %.1f)" % fire, press.heat > .7 and fire[1] > fire[0] + 1.0 and press._glow.visible and main.world.dropoff._light.visible)
	var cools := []
	for miss in [false, true]:
		rhythm.chain = 4
		await _until(func(): return is_equal_approx(press.heat, p.unloader.heat()), 2)
		if miss:
			rhythm.expect(0)
			rhythm.tick(.2)
		else:
			rhythm.clear()
		var t := Time.get_ticks_msec()
		await _until(func(): return press.heat <= 0, 8)
		cools.append((Time.get_ticks_msec() - t) / 1000.0)
	_check("furnace: cools slowly after a load (%.1f s), and within a second after a miss (%.1f s)" % cools, cools[0] > 3 and cools[1] < 1.2 and not press._glow.visible)
	rhythm.chain = 4
	p.near_base = false
	_check("furnace: a chain on a Relay Pad does not heat it", p.unloader.heat() == 0)
	p.near_base = true
	rhythm.clear()
	p.unloader.set_process(true)


## Punching big trash on a Relay Pad while scrap keeps coming in.
func _pad_fight() -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	var home := p.position
	var i := -1
	for j in w.trash.near(home, 60):
		if Data.trash[w.trash.type[j]].tier >= 4 and not w.trash.wreck.has(j) and w.trash.pos[j].y < w.height_at(w.trash.pos[j].x, w.trash.pos[j].z) + 1.5 and w.trash.pos[j].distance_to(w.charge.middle) > w.charge.radius + w.trash.rad[j] + 3.0 and (i < 0 or w.trash.pos[j].distance_to(home) < w.trash.pos[i].distance_to(home)):
			i = j
	var there := w.trash.pos[i]
	var out := (home - there) * Vector3(1, 0, 1)
	p.spawn_at(there + out.normalized() * (w.trash.rad[i] + 1.0), atan2(out.x, out.z))
	w.trash.hp[i] = 1e6
	w.pads.append(p.position)
	var relay: float = Game.stat.relay
	Game.stat.relay = 1.0
	await _until(func(): return p.near_pad and p.unloader.fights(), 3)
	_check("a Relay Pad beside trash (tier %d)" % Data.trash[w.trash.type[i]].tier, p.near_pad and not p.near_base and p.aim_item >= 0)
	for how in ["tap", "hold"]:
		var punches := 0
		var side := p._side
		var t := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t < 4000:
			var s := (Time.get_ticks_msec() - t) / 1000.0
			if how == "hold" or fmod(s, .33) < .1:
				Input.action_press("punch")
			else:
				Input.action_release("punch")
			p.hopper[2] += .01
			p.carried += .01
			await get_tree().process_frame
			punches += int(p._side != side)
			side = p._side
		Input.action_release("punch")
		_check("%s punch there and it punches (%d in 4 s)" % [how, punches], punches >= 5)
	p.hopper.fill(0)
	p.hopper[2] = p.capacity()
	p.carried = p.capacity()
	await _until(func(): return p.unloader.armful != null, 4)
	p.unloader.rhythm.chain = PressRhythm.TOP
	await _until(func(): return p.unloader.rhythm.chain == 0, 3)
	_check("without a beat the bonus ends with the next landing", p.unloader.rhythm.chain == 0 and p.unloader.fights())
	Game.stat.relay = relay
	w.pads.pop_back()
	p.hopper.fill(0)
	p.carried = 0
	w.trash.hp[i] = w.trash.hp0[i]
	p.spawn_at(home, 0)
	await _until(func(): return p.near_base, 3)


## True when nothing holds the music or the ambience down, and every bus has the volume of the settings.
func _mix_rests() -> bool:
	return Sfx._duck.volume_db == 0 and Sfx._hush.volume_db == 0 and Sfx._muffle.cutoff_hz == Sfx.MUFFLE_OPEN \
		and not AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index("Music"), 0) and _volumes_kept()


func _volumes_kept() -> bool:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Score")) == 0 and \
		[["Master", "master"], ["Music", "music"], ["SFX", "sfx"], ["Ambience", "ambience"]].all(func(b):
			var v: float = Game.settings[b[1]]
			return is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(b[0])), linear_to_db(maxf(v * v, .0001))))


## The music gives way to big moments and to menus, and pickups play a tune.
func _living_mix(p: Player) -> void:
	var w: CityWorld = main.world
	var user: float = Game.settings.music
	Game.settings.music = .5
	Sfx.apply_volumes()
	await _until(_mix_rests, 5)
	_check("mix: at rest while nothing happens", _mix_rests())

	Sfx.duck(4)
	Sfx.duck(7)
	Sfx.duck(4)
	Sfx._mix(0)
	_check("mix: the deepest dip counts", is_equal_approx(Sfx._duck.volume_db, -7) and _volumes_kept())
	Sfx._mix(.4)
	_check("mix: the dip is half over after half its time", is_equal_approx(Sfx._duck.volume_db, -3.5))
	Sfx._mix(.41)
	_check("mix: the score is back after .8 s", _mix_rests())
	var dip := func(what: Callable) -> float:      # depth in dB of what one event does
		Sfx._duck_t = 0
		what.call()
		return Sfx._dip()
	var near := p.position + Vector3(3, 0, 0)
	_check("mix: an explosion ducks the score", is_equal_approx(dip.call(func(): w.trash.blasts._show(near, 2.0)), 7))
	_check("mix: a far explosion does not", dip.call(func(): w.trash.blasts._show(p.position + Vector3(60, 0, 0), 2.0)) == 0)
	_check("mix: a restored district ducks the score", is_equal_approx(dip.call(func(): main.hud._on_zone(w.key, 0)), 7))
	main.hud._cards.clear()
	Engine.time_scale = .03
	Sfx.duck(7)
	await _until(func(): return Sfx._dip() == 0, 5)      # a busy computer loses time. If the stop held the dip, it would take 27 s
	_check("mix: a stop in time does not hold the dip", Sfx._dip() == 0)
	Engine.time_scale = 1.0

	await _tap("pause")
	await _until(func(): return Sfx._menu == 1, 3)
	_check("mix: a menu muffles the music and lowers the ambience", get_tree().paused and is_equal_approx(Sfx._muffle.cutoff_hz, 900) and \
		AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index("Music"), 0) and Sfx._hush.volume_db == Sfx.MUFFLE_AMB and _volumes_kept())
	main.menus.open("settings", true)
	await _until(func(): return Sfx._menu == 0, 3)
	_check("mix: the settings let you hear the volumes", get_tree().paused and _mix_rests())
	main.menus.back()
	await _until(func(): return Sfx._menu == 1, 3)
	_check("mix: muffled again behind the settings", Sfx._menu == 1)
	main.menus.back()
	await _until(_mix_rests, 3)
	_check("mix: opens again after the menu", not get_tree().paused and _mix_rests())
	Game.settings.music = user
	Sfx.apply_volumes()
	_check("mix: all buses return to rest", _mix_rests())

	var steps := range(18).map(func(i): return Sfx.tune_step(i))
	_check("pickups: climb the scale first", steps == [0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 5])
	var tune := range(18, 48).map(func(i): return Sfx.tune_step(i))
	_check("pickups: then a phrase that repeats", tune == range(48, 78).map(func(i): return Sfx.tune_step(i)) and \
		range(5).all(func(s): return s in tune))
	_check("pickups: a chord every 15", range(80).filter(func(i): return not Sfx.tune_chord(i).is_empty()) == [18, 33, 48, 63, 78])
	Sfx._chain_t = 0
	var played := true
	for i in 20:
		Sfx.pickup()
		if i < 18:      # the chord comes after
			var a: AudioStreamPlayer = Sfx._p2[Sfx._i2]
			played = played and a.stream.resource_path.ends_with("pickup_%d.ogg" % (steps[i] % 5)) and a.pitch_scale == (2.0 if steps[i] == 5 else 1.0)
	_check("pickups: each step sounds as its own note", played)
	Sfx._chain_t = 0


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


## A real pad button, not an action. Steam Input can present the pad as any device number.
func _press(button: JoyButton, device := 1) -> void:
	for on in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = device
		e.button_index = button
		e.pressed = on
		Input.parse_input_event(e)
		await _frames(3)


func _hold_button(button: JoyButton, on: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 1
	e.button_index = button
	e.pressed = on
	Input.parse_input_event(e)


func _stick(axis: JoyAxis, value: float, device: int) -> void:
	var m := InputEventJoypadMotion.new()
	m.device = device
	m.axis = axis
	m.axis_value = value
	Input.parse_input_event(m)


func _key(code: Key, shift := false) -> void:
	for on in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.shift_pressed = shift
		e.physical_keycode = code
		e.pressed = on
		Input.parse_input_event(e)
		await _frames(3)


func _team_lift(a: Player, b: Player) -> void:
	var tf := a.world.trash
	var old := b.position
	var slam: float = Game.stat.slam
	Game.stat.slam = 0
	b.position = a.position + Vector3.RIGHT * 2.5
	var heavy := -1
	var small := -1
	for i in tf.count:
		if not tf.alive[i] or tf.slab[i] or tf.wreck.has(i) or tf.moving[i] or tf.hid[i]:
			continue
		if Data.trash[tf.type[i]].tier == 4:
			heavy = i
		elif Data.trash[tf.type[i]].tier == 2:
			small = i
		if heavy >= 0 and small >= 0:
			break
	_check("team lift: a heavy item needs help", heavy >= 0 and not a.carry.can_lift(heavy))
	Input.action_press(b.seat.act("magnet"))
	_check("team lift: a nearby magnet supports the load and adds range", a.carry.can_lift(heavy) and a.carry._speed(4) > Carry.SPEED[2])
	b.position += Vector3.RIGHT * 2
	_check("team lift: both players have to stay close", not a.carry.can_lift(heavy))
	b.position -= Vector3.RIGHT * 2
	if small >= 0:
		a.carry.lift(small)
		if a.carry.item == small:
			tf.place(small, Transform3D(Basis(), b.chest()))
			a.carry._clear = tf.bodies._at(small)
			a.carry._throw()
			b.carry.catch_pass()
	_check("catch: the same thrown body ends up in the other player's hands", small >= 0 and b.carry.item == small and tf.held.has(small) and a.carry.item == -1)
	b.carry.drop()
	Input.action_release(b.seat.act("magnet"))
	# Keep the partner in the rising phase of a jump until the impact.
	b.set_physics_process(false)
	b.position = a.slam_center() + Vector3.UP
	b._air = true
	b._vy = 2
	b._slam_at = b.position
	b._slam_window = .45
	a.slam_charge = 1
	await a._do_slam(0)
	_check("the slam launches a rising partner", b._vy >= 13)
	_check("two nearby slams consume both windows", a._slam_window == 0 and b._slam_window == 0)
	b.set_physics_process(true)
	b.position = old
	Game.stat.slam = slam


## Two controllers on one city, from the title screen and back.
func _coop() -> void:
	var menus: Menus = main.menus
	await main.to_title()
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	_check("co-op: opening the lobby assigns neither seat", menus.stack == ["title", "coop"] and menus._joined == [Menus.VACANT, Menus.VACANT])
	var mode := Controls.game_mode
	Controls.game_mode = true
	await _key(KEY_ENTER)
	_check("co-op: an emulated Enter in Game Mode claims no seat", menus._joined == [Menus.VACANT, Menus.VACANT])
	await _key(KEY_ENTER, true)
	Controls.game_mode = false
	await _press(JOY_BUTTON_A, 2)
	_check("co-op: keyboard first and controller second", menus._joined == [Controls.KEYBOARD, 2])
	await _key(KEY_ESCAPE)
	_check("co-op: leaving keeps player 2 in place", menus._joined == [Menus.VACANT, 2])
	await _press(JOY_BUTTON_A, 1)
	_check("co-op: a pad replaces the keyboard in seat one", menus._joined == [1, 2])
	Input.joy_connection_changed.emit(2, false)
	await _frames(2)
	await _press(JOY_BUTTON_A)
	_check("co-op: one player cannot start", menus._joined == [1, Menus.VACANT] and main.state == "title")
	await _key(KEY_ENTER)
	Controls.game_mode = mode
	_check("co-op: the keyboard can join", menus._joined == [1, Controls.KEYBOARD])
	await _key(KEY_ESCAPE)
	_check("co-op: player 2 can step out", menus._joined == [1, Menus.VACANT] and menus.stack == ["title", "coop"])
	await _press(JOY_BUTTON_A, 2)
	await _press(JOY_BUTTON_A, 3)
	# Where bundles lie differs from run to run. Player 1 would pick up one at their feet, and the checks below need an empty hopper.
	for q in main.world.bundles.all:
		if q.position.distance_to(main.world.def.spawn) < 8:
			q.position += Vector3(0, 0, -16)
	_check("co-op: a second controller joins, a third does not", menus._joined == [1, 2] and main.state == "title")
	await _press(JOY_BUTTON_A, 2)
	var shown: CityWorld = main.world
	await _until(func(): return main.state == "play" and not main._busy)
	_check("co-op: goes on in the city of the title screen", main.world == shown)
	_check("co-op: has no opening", main.players.all(func(q): return q.flight == null and not q.rig.asleep))
	_check("co-op: two players start with a view and an overlay each", main.players.size() == 2 and main.split.views.size() == 2 and main._huds().size() == 2 and get_tree().root.disable_3d)
	if main.players.size() != 2:
		return
	var a: Player = main.players[0]
	var b: Player = main.players[1]
	_check("co-op: each camera draws in its own half", a.cam.cam.get_viewport() == main.split.views[0] and b.cam.cam.get_viewport() == main.split.views[1] and a.cam.cam.current and b.cam.cam.current)
	_check("co-op: only the other camera leaves out a player's arms", a.cam.cam.cull_mask & a.cam.hands.layer and not b.cam.cam.cull_mask & a.cam.hands.layer and b.cam.cam.cull_mask & b.cam.hands.layer and not a.cam.cam.cull_mask & b.cam.hands.layer)
	_check("co-op: only its owner sees a trail home", [a, b].all(func(q): return q.way_home._lights.all(func(d): return d.layers & q.cam.cam.cull_mask and not d.layers & (b if q == a else a).cam.cam.cull_mask)))
	await _frames(10)
	var from := [a.position, b.position, a.cam.yaw, b.cam.yaw]
	_stick(JOY_AXIS_LEFT_Y, -1, 2)
	_stick(JOY_AXIS_RIGHT_X, 1, 2)
	await get_tree().create_timer(.6).timeout
	_stick(JOY_AXIS_LEFT_Y, 0, 2)
	_stick(JOY_AXIS_RIGHT_X, 0, 2)
	_check("co-op: controller 2 moves and turns only player 2", b.position.distance_to(from[1]) > .3 and b.cam.yaw != from[3] and a.position.distance_to(from[0]) < .1 and a.cam.yaw == from[2])
	await _frames(20)
	await _press(JOY_BUTTON_A, 1)
	_check("co-op: controller 1 jumps only player 1", a._air and not b._air)
	var third := [a.cam.third, b.cam.third]
	await _press(JOY_BUTTON_RIGHT_STICK, 2)
	_check("co-op: each player has their own view", a.cam.third == third[0] and b.cam.third != third[1] and Game.third_person == third[0])
	b.cam.third = false
	await _until(func(): return b.rig.fp, 3)
	var body: MeshInstance3D = b.rig._model.find_children("*", "MeshInstance3D", true, false)[0]
	_check("co-op: a player in first person stays visible to the other", b.rig.fp and a.cam.cam.cull_mask & body.layers and not b.cam.cam.cull_mask & body.layers and body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	a.impact.strike(6, Vector3.FORWARD, 1.0)
	var thrown := a.impact._throw.length()
	await _frames(2)
	_check("co-op: a heavy blow throws only that camera and never stops time", Engine.time_scale == 1.0 and thrown > .3 and b.impact._throw == Vector3.ZERO)
	b.cam.third = true
	var field: TrashField = main.world.trash
	if field._render_cells.is_empty():
		field._build_visibility()
	b.cam.yaw = a.cam.yaw + PI
	await _frames(5)
	main.bots._add("hauler", 0)
	var drone: BotManager.Bot = main.bots.bots[-1]
	drone.set_physics_process(false)
	drone.position = a.cam.cam.global_position
	for q in 6:
		drone._fade(.1)
	_check("co-op: a drone in front of one lens fades for that player only", is_equal_approx(drone._ghost.x, .75) and drone._ghost.y == 0)
	main.bots.bots.erase(drone)
	drone.queue_free()
	field._cull_groups()
	var hidden := 0
	var seen_ok := true
	for j in field._render_cells.size():
		var seen := false
		for p in main.players:
			var planes: Array[Plane] = p.cam.cam.get_frustum()
			seen = seen or range(2, 6).all(func(k): return planes[k].distance_to(field._centres[j]) <= 0)
		if field._culled[j]:
			hidden += 1
			seen_ok = seen_ok and not seen
	_check("co-op: debris in either view is drawn (%d cells hidden)" % hidden, hidden > 0 and seen_ok and _draw_slots_ok(field))
	Game.zone_restored.emit(main.world.key, 0)
	await _frames(3)
	_check("co-op: a restored district shows only the card", a.flight == null and b.flight == null and not main.hud._card.is_empty())
	# Player 2 calls the bots with their own button.
	Game.stat.pickers = 1.0
	for y in 12:
		b.cam.yaw = y * TAU / 12
		b.cam.pitch = -.05
		await _frames(2)
		if Rally.pick(main.world, b.cam.aim_from(), b.cam.aim_dir(), Game.stat.scan) >= 0:
			break
	var call := InputEventJoypadButton.new()
	call.device = 2
	call.button_index = JOY_BUTTON_LEFT_SHOULDER
	call.pressed = true
	Input.parse_input_event(call)
	await _until(func(): return main.world.rally.on(), 3)
	_check("co-op: player 2 calls the bots", main.world.rally.on() and a.scan_cd == 0 and b.scan_cd > 0)
	call = call.duplicate()
	call.pressed = false
	Input.parse_input_event(call)
	main.world.rally.left = 0
	Game.recompute()
	field.item_broken.emit(field.alive.find(1), 1, b)
	_check("co-op: each player has their own streak", b.streak.count == 1 and a.streak.count == 0)
	# Player 2 collects and unloads on their own; the watts are shared.
	var plate: Vector3 = main.world.dropoff.to_global(Dropoff.PLATE)
	b.spawn_at(plate + Vector3.RIGHT * 3, 0)
	b.hopper[2] = 5
	b.carried = 5
	await _until(func(): return b.unloader._glow == 1.0, 2)
	_check("co-op: only the loaded player sees the plate lit", b.unloader._guide.visible and not a.unloader._guide.visible and b.unloader._guide.layers == CamRig.hands_layer(b.seat.index))
	b.spawn_at(plate, 0)
	var watts := Game.watts
	await _until(func(): return not b.unloader._guide.visible, 2)
	_check("co-op: the plate fades while there is still scrap to unload", not b.unloader._guide.visible and b.carried > 0)
	await _until(func(): return b.carried <= 0 and Game.watts > watts + 1, 20)
	_check("co-op: player 2 unloads for both (%.1f left, player 1 has %.1f)" % [b.carried, a.carried], b.carried <= 0 and Game.watts > watts and a.carried == 0)
	var far: Dictionary = main.world.def.zones[0]
	for z in main.world.def.zones:
		if main.world.dropoff.position.distance_to(Vector3(z.pos.x, 0, z.pos.y)) > main.world.dropoff.position.distance_to(Vector3(far.pos.x, 0, far.pos.y)):
			far = z
	b.spawn_at(Vector3(far.pos.x, 0, far.pos.y), 0)
	b.battery = Game.stat.battery
	b.carried = b.capacity()
	b.hopper[2] = b.carried
	await _until(func(): return b.way_home.on and b.way_home._unloading, 3)
	_check("co-op: a full hopper gives directions without a battery warning", b.way_home.on and main.hud._partner_warning().is_empty())
	b.hopper.fill(0)
	b.carried = 0
	b.battery = Game.stat.battery * .29
	await _until(func(): return not b.way_home._unloading and not b.way_home.way.is_empty(), 5)
	_check("co-op: player 2 gets their own trail", b.way_home.on and not b.way_home.way.is_empty() and not a.way_home.on)
	_check("co-op: only player 1 sees the partner warning", main.hud._partner_warning() == "P2 LOW BATTERY" and main.hud_2._partner_warning().is_empty())
	b.battery = Game.stat.battery * Player.LOW
	_check("co-op: the warning clears at 30% even with the trail still on", b.way_home.on and main.hud._partner_warning().is_empty())
	b.battery = Game.stat.battery * .29
	b.near_pad = true
	_check("co-op: no partner warning while charging", main.hud._partner_warning().is_empty())
	b.near_pad = false
	b.hopper.fill(0)
	b.hopper[2] = 6
	b.carried = 6
	Game.advance_uptime(0, 60)
	Game.advance_uptime(1, 120)
	# Exercise recovery after the free first rescue.
	Game.record(b.world.key).first_rescue_1 = true
	b.battery = 0
	await _until(func(): return b.dead, 3)
	_check("uptime: both seats retain their bonuses", Game.uptime[0] >= 60 and Game.uptime[1] >= 120)
	_check("co-op: only the player without power shuts down", b.dead and not a.dead)
	await _until(func(): return b.winch.away, 3)
	_check("co-op: only the view of the player without power changes", b.winch.away and not a.winch.on and a.rig.global_basis.y.y > .9 and
		main.hud._fade < .01 and a.cam.cam.global_position.distance_to(a.chest()) < 10)
	await _until(func(): return main.hud_2._fade == 1, 4)
	_check("co-op: only their half goes black", main.hud_2._fade == 1 and main.hud._fade < .01)
	var drop := b.recovery
	_check("co-op: only player 2 tracks their lost scrap", a.recovery == null and drop != null and drop.location(main.world.scrap) != Vector3.INF)
	await _press(JOY_BUTTON_START, 1)
	_check("co-op: the other can still pause", menus.stack == ["pause"] and get_tree().paused)
	await _press(JOY_BUTTON_B, 1)
	await _until(func(): return not b.dead, 8)
	_check("co-op: and gets back up", not b.dead)
	_check("co-op: reboot clears the partner warning", main.hud._partner_warning().is_empty())
	if drop:
		await _until(func(): return not drop.bundles.is_empty(), 8)
		var lost := drop.location(main.world.scrap)
		_check("co-op: the beacon follows the settled bundle", lost != Vector3.INF and drop.pieces.is_empty())
		if lost != Vector3.INF and drop.pieces.is_empty():
			# This city was restored from a save. The load can join scrap already on the ground.
			var stash := drop.bundles[0]
			var total := stash.total
			var incoming: float = main.world.scrap.coming(a)
			stash.position = a.position + Vector3.RIGHT
			main.world.bundles.give(stash, a, 1)
			_check("co-op: taking part of the load keeps the beacon", stash.total < total and drop.location(main.world.scrap) == stash.position)
			while stash.total > .01:
				var left := stash.total
				main.world.bundles.give(stash, a, left)
				if stash.total >= left:
					break
			var taken: float = main.world.scrap.coming(a) - incoming
			_check("co-op: player 1 takes the full bundle (%.2f of %.2f)" % [taken, total], absf(taken - total) <= .01)
			_check("co-op: taking the rest clears player 2's beacon", drop.location(main.world.scrap) == Vector3.INF)
	# Player 2 keeps playing with their thumbs while player 1 shops.
	Game.add_watts(50)
	Game.skills.d_pow = 1
	Game.recompute()
	_stick(JOY_AXIS_LEFT_X, 1, 2)
	var hold := InputEventJoypadButton.new()
	hold.device = 2
	hold.button_index = JOY_BUTTON_Y
	hold.pressed = true
	Input.parse_input_event(hold)
	await _press(JOY_BUTTON_BACK, 1)
	var cursor: String = main.tree.cur
	await _press(JOY_BUTTON_RIGHT_SHOULDER, 2)
	await get_tree().create_timer(1.6).timeout
	_check("co-op: held buttons of player 2 do not touch the upgrades of player 1", main.tree.visible and main.tree.cur == cursor and Game.rank("d_pow") == 1)
	hold = hold.duplicate()
	hold.pressed = false
	Input.parse_input_event(hold)
	_stick(JOY_AXIS_LEFT_X, 0, 2)
	await _press(JOY_BUTTON_RIGHT_SHOULDER, 1)
	_check("co-op: only the shopper cycles ready upgrades", main.tree.cur == Game.ready_upgrades()[1])
	await _press(JOY_BUTTON_LEFT_SHOULDER, 1)
	_check("co-op: the left shoulder cycles back", main.tree.cur == cursor)
	await _press(JOY_BUTTON_DPAD_RIGHT, 1)
	_check("co-op: player 1 moves in the upgrades", main.tree.cur != cursor)
	await _press(JOY_BUTTON_B, 1)
	# Each player travels alone, and the other one keeps playing.
	main.world.add_pad(0)
	Game.stat.relay = 1
	a.spawn_at(a.base_spot(), 0)
	b.spawn_at(b.base_spot(), 0)
	await _frames(20)
	await _press(JOY_BUTTON_X, 2)
	_check("co-op: only the player who asks gets the list", b.travel.open and not a.travel.open and b.locked() and not a.locked() and not get_tree().paused)
	await _press(JOY_BUTTON_X, 1)
	await _press(JOY_BUTTON_A, 1)
	await _press(JOY_BUTTON_A, 2)
	await _until(func(): return a.near_pad and b.near_pad, 5)
	_check("co-op: both stand side by side on one pad", a.near_pad and b.near_pad and a.position.distance_to(b.position) > 1.2)
	Game.recompute()
	# The compound belongs to both, so its screen stops both.
	Game.compound.machines.composter = Game.new_machine()
	b.spawn_at(main.world.sort_belt.to_global(SortBelt.DESK), 0)
	await _frames(20)
	await _press(JOY_BUTTON_X, 2)
	_check("co-op: the Compound screen of player 2 pauses both", menus.stack == ["compound"] and get_tree().paused and a.locked() and b.locked())
	var before: String = Game.compound.lanes.organics
	await _press(JOY_BUTTON_DPAD_RIGHT, 2)
	_check("co-op: the lanes are shared", Game.compound.lanes.organics != before)
	await _press(JOY_BUTTON_B, 2)
	_check("co-op: and both go on", not menus.is_open() and not get_tree().paused)
	# A machine arrives without taking the camera from anybody.
	var had_watts := Game.watts
	var had_chips := Game.chips
	Game.watts = 1e4
	Game.chips = 20
	main._open_screen("compound")
	await _frames(3)
	menus._root.find_children("*", "CompoundScreen", true, false)[0].rows.shredder.button.grab_focus()
	await _press(JOY_BUTTON_A, 1)
	_check("co-op: a new machine arrives, and both play on", not menus.is_open() and not get_tree().paused and main.world.sort_belt.plants.shredder.arrival != null and [a, b].all(func(q): return q.flight == null and not q.locked() and not q._air))
	Game.watts = had_watts
	Game.chips = had_chips
	# Both take a block from one rack. The two are worth the same, but they are two.
	for i in 12:
		Game.compound.machines.shredder.blocks.append({"units": 20.0, "watts": 26.0})
	var shredder: Plant = main.world.sort_belt.plants.shredder
	a.spawn_at(shredder.to_global(shredder.rack + Vector3(1.2, 0, .5)), -PI / 2)      # west of the belt, so its rack lies to the east
	b.spawn_at(shredder.to_global(shredder.rack + Vector3(1.2, 0, -.3)), -PI / 2)
	await _frames(20)
	var sees := func(q: Player) -> bool: return shredder._label.visible and shredder._label.layers & q.cam.cam.cull_mask != 0
	_check("co-op: both see the label of a full rack", sees.call(a) and sees.call(b))
	await _press(JOY_BUTTON_X, 1)
	await _until(func(): return a.blocks.holding(), 2)
	await _frames(2)
	_check("co-op: it is gone only for the one who carries a block", not sees.call(a) and sees.call(b))
	Game.compound.machines.shredder.blocks = Game.compound.machines.shredder.blocks.slice(9)
	await _press(JOY_BUTTON_X, 2)
	await _until(func(): return a.blocks.lifted() >= 1 and b.blocks.lifted() >= 1, 3)
	_check("co-op: each player holds a block of their own", a.blocks.holding() and b.blocks.holding() and not is_same(a.blocks.block, b.blocks.block) and main.world.compound.on_rack("shredder").size() == 1)
	a.spawn_at(main.world.reclaimer.to_global(Reclaimer.HEARTHS[0]), 0)      # one on each side of the belt
	b.spawn_at(main.world.reclaimer.to_global(Reclaimer.HEARTHS[1]), 0)
	await _frames(10)
	var had := Game.total_watts
	b.cam.yaw = PI      # away from the mouth of the Reclaimer
	var sparks := [[], []]      # where they start, in the view of each player
	var note := func(_watts, _at):
		for q in 2:
			for s in main._huds()[q]._flow.sparks:
				sparks[q].append(s.from)
	main.world.reclaimer.burned.connect(note)
	await _press(JOY_BUTTON_X, 1)
	await _press(JOY_BUTTON_X, 2)
	await _until(func(): return Game.compound.machines.shredder.blocks.size() == 1, 3)
	_check("co-op: and both burn (%.2f W)" % (Game.total_watts - had), Game.compound.machines.shredder.blocks.size() == 1 and Game.total_watts - had >= 52)
	main.world.reclaimer.burned.disconnect(note)
	_check("co-op: the Watts fly to both counters, for each from their own view of the fire", not sparks[0].is_empty() and not sparks[1].is_empty() and sparks[0][0] != sparks[1][0])
	Game.compound.machines.erase("shredder")
	await _press(JOY_BUTTON_BACK, 1)
	Input.joy_connection_changed.emit(2, false)
	await _press(JOY_BUTTON_B, 1)
	_check("co-op: a controller lost during upgrades pauses afterwards", not main.tree.visible and menus.stack == ["pause"] and get_tree().paused)
	await _press(JOY_BUTTON_A, 3)
	_check("co-op: a spare controller takes over", Controls.seats == [1, 3] and not Controls.seat_lost() and not menus.is_open())
	Input.joy_connection_changed.emit(3, false)
	await _frames(3)
	_check("co-op: losing a controller pauses", menus.stack == ["pause"])
	Input.joy_connection_changed.emit(4, true)
	await _press(JOY_BUTTON_B, 1)
	await _frames(20)
	await _press(JOY_BUTTON_A, 4)
	_check("co-op: a new controller takes the free seat", Controls.seats == [1, 4] and b._air and not a._air)
	await _aim_help(b, "co-op: aim help of player 2")
	await _shy(a, b)
	await _team_lift(a, b)
	await main.to_title()
	_check("co-op: the title is for one player again", main.players.size() == 1 and Controls.seats.is_empty() and main._huds().size() == 1 and not get_tree().root.disable_3d)
	# Player 2 on the keyboard.
	Controls.seat_players([1, Controls.KEYBOARD])
	await main.start("portland")
	await _frames(10)
	await _key(KEY_SPACE)
	_check("co-op: overlays stay in their own half", main._huds().all(func(h): return h.clip_contents) and absf(main.hud.size.x - main.hud_2.size.x) < 1 and absf(main.hud_2.position.x - main.hud.size.x) < 1)
	_check("co-op: aim help is for the player with the controller", main.players[0].aim_help.on() and not main.players[1].aim_help.on())
	_check("co-op: keyboard and controller play together", main.players[1]._air and not main.players[0]._air)


## The interact button, and travel between the Reclaimer and the Relay Pads.
func _travel() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var list := p.travel
	w.add_pad(4)
	w.add_pad(1)      # restored out of order
	var end := w.pads[w.pad_of.find(4)]
	for i in w.trash.count:      # a restored district has no trash left on its pad
		if w.trash.alive[i] and Vector2(w.trash.pos[i].x - end.x, w.trash.pos[i].z - end.z).length() < 9:
			w.trash._remove(i)
	var lesson := Game.tutorial
	Game.tutorial = 7
	Game.stat.relay = 0
	p.spawn_at(p.base_spot(), 0)
	await _frames(20)
	await _tap("interact")
	_check("no travel without the Relay Pads upgrade", p.interact.best.get("text") != "Travel" and not list.open)
	Game.stat.relay = 1
	await _frames(3)
	_check("the overlay shows what the interact button does", main.hud._hint.ends_with("]  Travel"))
	var line: GoalLine = main.hud._goal_line
	var watts := Game.watts
	var had := Game.skills.duplicate()
	Game.skills = {"d_pow": 1}      # past the lesson on the first purchase
	Game.watts = 0
	line.seen()
	Game.watts = 1000
	line.alpha = 1
	await _until(func(): return line.alpha == 0 and line.ready, 3)
	_check("goal line: waits behind the travel prompt, and so does its pulse", line.alpha == 0 and line.ready and line.pulse == GoalLine.PULSE)
	await _press(JOY_BUTTON_X)
	_check("travel lists the other places in order", list.open and p.locked() and main.hud._hint == "" and
		list.rows.map(func(r): return r.name) == [w.def.zones[0].name, w.def.zones[1].name, w.def.zones[4].name])
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("controller: the D-pad moves in the list and leaves the map closed", list.cur == 1 and not main.menus.is_open())
	_check("goal line: waits behind the travel list", list.open and line.alpha == 0 and line.pulse == GoalLine.PULSE)
	await _press(JOY_BUTTON_START)
	Game.stat.relay = 0      # as if the player stepped away: no prompt
	await _until(func(): return line.alpha >= 1, 3)
	_check("goal line: comes back after the prompt", line.alpha >= 1)
	Game.stat.relay = 1
	Game.skills = had
	Game.watts = watts
	_check("the pause button closes the list first", not list.open and not main.menus.is_open() and not get_tree().paused)
	await _press(JOY_BUTTON_X)
	p.dash_cd = 0
	Game.stat.dash = 1
	await _press(JOY_BUTTON_B)
	_check("controller: B closes the list without a dash", not list.open and p.dash_cd <= 0)
	await _key(KEY_E)
	await _key(KEY_S)
	await _key(KEY_S)
	_check("keyboard: W and S move in the list", list.open and list.cur == 2)
	await _key(KEY_E)
	await _until(func(): return p.near_pad, 5)
	_check("travel ends on the chosen pad", p.near_pad and not p.locked() and p.position.distance_to(end) < 1)
	await _press(JOY_BUTTON_X)
	_check("a pad leads home first, and not to itself", list.rows.size() == 3 and list.rows[0].name == "Drop-off" and list.rows.all(func(r): return r.name != w.def.zones[4].name))
	await _press(JOY_BUTTON_A)
	await _until(func(): return p.near_base, 5)
	_check("and home, without a jump", p.near_base and not p._air)
	p.hopper[2] = 5
	p.carried = 5
	await _press(JOY_BUTTON_X)
	Game.tutorial = 3
	await get_tree().create_timer(1.6).timeout
	_check("no hint shows under the list", list.open and p.carried > 0 and main.hud._hint == "")
	Game.tutorial = 7
	await _press(JOY_BUTTON_B)
	p.hopper.fill(0)
	p.carried = 0
	p.spawn_at(w.def.spawn + Vector3(0, 0, -20), 0)
	await _frames(20)
	_check("no travel away from a pad", p.interact.best.get("text") != "Travel")
	# A bot restores a district while the list is open: the button that skips the flight must not also travel.
	p.spawn_at(p.base_spot(), 0)
	await _frames(20)
	await _press(JOY_BUTTON_X)
	var was_open := list.open
	main._fly_over(w.key, 0)
	await _until(func(): return p.flight == null or p.flight.can_skip(), 3)
	await _press(JOY_BUTTON_A)
	await _until(func(): return p.flight == null, 3)
	await get_tree().create_timer(1.0).timeout
	_check("flight: closes the travel list", was_open and not list.open and p.near_base and not p.locked())
	# Sent home in the moment a district comes back: the trip waits for the camera.
	p.spawn_at(w.def.spawn + Vector3(0, 0, -20), 0)
	var start := p.position
	p.beam_to(p.base_spot())
	main._fly_over(w.key, 0)
	await get_tree().create_timer(1.5).timeout
	_check("flight: a trip home waits for the camera", p.flight != null and p.position.distance_to(start) < 1)
	p.flight.skip()
	await _until(func(): return p.flight == null, 3)
	await _frames(5)
	_check("flight: and then goes on", p.position.distance_to(p.base_spot()) < 2 and not p.locked())
	p.spawn_at(start, 0)
	await _frames(20)
	# The arbiter: priority first, then distance.
	var used := []
	var sources := p.interact._sources.size()
	for o in [["far", 5, 9.0], ["near", 5, 2.0], ["low", 1, 0.0]]:
		p.interact.add(func(): return {"text": o[0], "priority": o[1], "at": p.position + Vector3(o[2], 0, 0), "run": func(): used.append(o[0])})
	await _press(JOY_BUTTON_X)
	_check("interact runs the best offer once", used == ["near"])
	p.interact._sources.resize(sources)
	Game.tutorial = lesson
	Game.recompute()


## Takes the animals of the city away. Returns what to put back.
func _no_animals() -> Dictionary:
	var all := {}
	for q in main.world.fauna._species:
		all[q] = q.list
		q.list = [] as Array[Fauna.Animal]
	return all


## An animal that waits for one player still flees from the other.
func _shy(p: Player, other: Player) -> void:
	var w: CityWorld = main.world
	var all := _no_animals()
	var met: Dictionary = Game.record(Game.city).met
	var g := p.greeting
	for id in ["pigeon", "duck", "rabbit"]:
		var s: Fauna.Species = w.fauna._species.filter(func(q): return q.id == id)[0]
		other.spawn_at(Vector3(24, 0, 20), 0)
		p.spawn_at(Vector3(30, 0, -6), 0)
		var a := Fauna.Animal.new()
		a.fade = 1.0
		a.pos = Vector3(50, w.water_level, -6) if id == "duck" else Vector3(30, 0, -16)
		a.home = a.pos
		a.t = 60.0
		s.list = [a] as Array[Fauna.Animal]
		g._let_go()      # one may have come already
		var had := met.duplicate()
		met.erase(s.title)
		g._wait = 0
		await _until(func(): return g.here, 20)
		var came := g.here
		if came:
			g.begin()
			other.spawn_at(a.pos + Vector3(1, 0, 0), 0)
			other.greeting.calm = 0
			await _until(func(): return g.guest == null, 3)
		_check("co-op: a %s flees from the other robot, and was not met" % id, came and g.guest == null and a.state != Fauna.IDLE and not met.has(s.title))
		met.merge(had)
		s.list = [] as Array[Fauna.Animal]
	for q in all:
		q.list = all[q]


## A songbird lands on a robot that stands still on living ground, rides along at a slow walk, and flies off when it gets loud.
func _perch() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var c := p.perch
	var all := _no_animals()
	for q in all:
		q.wait = 1e9      # nor do new ones arrive
	var s: Fauna.Species = all.keys().filter(func(q): return q.id == "songbird")[0]
	var a := Fauna.Animal.new()
	a.fade = 1.0
	var met: Dictionary = Game.city_state().met.duplicate()
	var third := Game.third_person
	p.cam.third = true
	var put := func() -> void:
		p.spawn_at(Vector3(24, 0, -6), 0)
		c.leave()
		c._wait = 0
		c._still = 0
		p.greeting._let_go()
		p.greeting._wait = 99      # it must not become a guest
		a.pos = p.position + Vector3(0, 0, -14)
		a.pos.y = w.height_at(a.pos.x, a.pos.z)
		a.state = Fauna.IDLE
		a.t = 60.0
		s.list = [a] as Array[Fauna.Animal]
	await _until(func(): return not p.rig.fp and p.greeting.at < 0, 3)
	put.call()
	await get_tree().create_timer(4.0).timeout
	_check("songbird: none comes at once", c.bird == null)
	await _until(func(): return c.landed, 12)
	await _frames(2)
	var rim: float = p.rig.parts.SockRim.global_position.y
	_check("songbird: one of the flock lands on the hopper rim (%d footholds)" % c._places.size(), c.bird == a and a.perch == c and s.list.size() == 1 and c._part == p.rig.parts.Hopper and absf(a.pos.y - rim) < .35 * p.rig.size)
	_check("songbird: it is nobody's guest meanwhile", w.fauna.around(p.position, 30).is_empty())
	var yaw: float = p.rig.body_yaw + c._turn      # where it settles before the first hop. It may land facing the way it will turn to
	await _until(func(): return c._sing > 0, 6)
	_check("songbird: it hops, turns and sings", c._sing > 0 and absf(angle_difference(yaw, a.yaw)) > .1 and Sfx._banks.has("birdsong"))
	var from := p.position
	c._ride = 1.5
	Input.action_press("move_left", .6)
	await _until(func(): return p.position.distance_to(from) > 1.0, 4)
	_check("songbird: it rides along at a slow walk", c.bird == a and a.pos.distance_to(c.foothold()) < .1 and p.speed_now < Perch.SLOW * Game.stat.speed)
	await _until(func(): return c.bird == null, 4)
	Input.action_release("move_left")
	_check("songbird: a long walk ends the visit, and the next has to wait", c.bird == null and a.perch == null and c._wait > Perch.REST - 5)
	await _until(func(): return a.state == Fauna.FLY, 2)
	_check("songbird: it flies back to the flock", a.state == Fauna.FLY and a.goal.distance_to(p.position) > float(s.d.flee))
	c._still = Perch.STILL
	await _frames(5)
	_check("songbird: none comes before that", c.bird == null)
	for how in ["punch", "dash", "blast", "greeting"]:
		await _until(func(): return not p._air and p._dash_t <= 0 and p.speed_now < .05, 3)      # any movement starts the wait again
		put.call()
		c._still = Perch.STILL
		p.battery = Game.stat.battery
		await _until(func(): return c.landed, 8)
		var sat := c.landed
		var used: int = w.fx._pools.feather.i
		match how:
			"punch":
				Input.action_press("punch")
			"dash":
				p._dash_dir = Vector3.LEFT
				p._dash_t = .26
			"blast":
				p.push(Vector3(3, 0, 0))
			"greeting":
				p.greeting.guest = Fauna.Animal.new()
				p.greeting.kind = s
				p.greeting.at = 0
		await _until(func(): return c.bird == null, 1)
		Input.action_release("punch")
		p.greeting._let_go()
		p.greeting._wait = 99
		_check("songbird: a %s sends it off %s feathers" % [how, "without" if how == "greeting" else "with"], sat and c.bird == null and (w.fx._pools.feather.i != used) == (how != "greeting"))
	p.cam.yaw = p.rig.body_yaw + PI
	_check("songbird: a shoulder will do when the camera sees the robot's face", c._find_places() and c._part == p.rig.parts.Torso)
	p.cam.yaw = p.rig.body_yaw
	# Every module, with all its fittings, has a place to sit.
	var worn := p.rig.tiers.duplicate()
	var skills := Game.skills.duplicate()
	var bare := []
	for full in [false, true]:
		if full:
			for id in Data.SKILLS:
				Game.skills[id] = Data.SKILLS[id][3]
		for t in 5:
			p.rig.tiers = {"arms": t, "body": t, "hopper": t}
			p.rig._build()
			if not c._find_places() or c._part != p.rig.parts.Hopper:
				bare.append([t, full])
	_check("songbird: every hopper has a rim to sit on %s" % [bare], bare.is_empty())
	Game.skills = skills
	p.rig.tiers = worn
	p.rig._build()
	_check("songbird: it brings no reward", Game.city_state().met == met)
	c._wait = 0
	p.greeting._wait = 0
	p.cam.third = third
	for q in all:
		q.wait = 0
		q.list = all[q]


## An animal runs from a moving robot, comes to one that stands still, and is greeted.
func _greeting() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var g := p.greeting
	var st := Game.city_state()
	var s: Fauna.Species = w.fauna._species.filter(func(q): return q.id == "rabbit")[0]
	var others := _no_animals()
	g._let_go()
	var a := Fauna.Animal.new()
	a.fade = 1.0
	s.list.append(a)
	var told := []
	var hear := func(text: String, _kind: String):
		if "meeting" in text:
			told.append(text)
	p.told.connect(hear)
	p.spawn_at(Vector3(24, 0, -6), 0)
	await _frames(10)
	var put := func(far: float) -> void:
		a.pos = p.position + Vector3(0, 0, -far)
		a.home = a.pos
		a.state = Fauna.IDLE
		a.t = 5.0
	g._wait = 0
	g.calm = 0
	put.call(5.0)
	Input.action_press("move_left")
	await _until(func(): return a.state == Fauna.FLEE and "Stand still" in main.hud._hint, 3)
	Input.action_release("move_left")
	_check("animals: a fleeing animal prompts the robot to stop", a.state == Fauna.FLEE and "Stand still" in main.hud._hint)
	p.spawn_at(Vector3(24, 0, -6), 0)
	put.call(11.0)
	_check("animals: nothing to greet yet", g.offer().is_empty())
	await _until(func(): return s.title in main.hud._hint, 5)
	_check("animals: the cue follows the approaching rabbit", g.guest == a and s.title in main.hud._hint and "Stand still" in main.hud._hint and g.offer().is_empty())
	await _until(func(): return g.here, 20)
	await _frames(3)
	_check("animals: one comes to a robot that stands still (%.1f m)" % a.pos.distance_to(p.position), g.here and a.host == g and a.pos.distance_to(p.position) < 3 and main.hud._hint.ends_with("]  Greet"))
	await _press(JOY_BUTTON_X)
	_check("animals: the greeting begins, without a prompt", g.at >= 0 and main.hud._hint == "" and st.met.is_empty())
	await _until(func(): return g.kneel() >= 1 and g.touching(), 4)
	var knee: float = p.rig.parts["Shin" + g.side].global_position.y - p.position.y
	_check("animals: HOD-7 is down on its knee (%.2f m)" % knee, knee < .3)
	_check("animals: the first meeting goes into the journal", st.met == {s.title: 0} and told.size() == 1 and s.title in told[0])
	Input.action_press("move_back")
	await _until(func(): return g.at < 0, 2)
	Input.action_release("move_back")
	_check("animals: walking away ends it, and the animal stays calm", g.guest == null and a.host == null and a.trust > 0 and a.state != Fauna.FLEE)
	a.trust = 0
	g._wait = 0
	p.spawn_at(Vector3(24, 0, -6), 0)
	put.call(8.0)
	await _until(func(): return g.here, 20)
	await _press(JOY_BUTTON_X)
	await _until(func(): return g.touching(), 4)
	_check("animals: later meetings are not announced", g.touching() and told.size() == 1)
	await _until(func(): return g.at < 0, 5)
	p.told.disconnect(hear)
	var herd: Fauna.Species = w.fauna._species.filter(func(q): return q.id == "deer")[0]
	for z in [-9.0, -5.0]:
		var d := Fauna.Animal.new()
		d.pos = p.position + Vector3(0, 0, z)
		d.home = d.pos
		d.t = 5.0
		herd.list.append(d)
	herd.list[0].trust = 5.0
	g.calm = 0
	await _until(func(): return herd.list[1].state == Fauna.FLEE, 3)
	await _frames(3)
	_check("animals: one that was greeted does not run with its herd", herd.list[1].state == Fauna.FLEE and herd.list[0].state != Fauna.FLEE)
	g._let_go()
	herd.list.clear()
	p.spawn_at(p.base_spot(), 0)
	await _until(func(): return p.near_base, 3)
	put.call(8.0)
	g.calm = 1
	g._wait = 0
	await _frames(5)
	_check("animals: none comes to a charging ring", p.near_base and g.guest == null and g._wait > 0)
	p.spawn_at(Vector3(24, 0, -6), 0)
	for q in others:
		q.list = others[q]
	st.species.append(s.title)      # it came back, so the journal lists it


## Left alone, HOD-7 plays small acts. Any input ends them, and they change nothing but the pose.
func _idle_acts() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var d := p.idle
	var others := _no_animals()
	var third := p.cam.third
	p.cam.third = true
	p.spawn_at(Vector3(24, 0, -6), 0)
	p.greeting._let_go()
	p.greeting._wait = 99
	await _until(func(): return not p.rig.fp and p.speed_now < .05 and not p._air, 3)
	await _tap("scan")
	await get_tree().create_timer(6.0).timeout
	_check("idle: nothing in the first 6 seconds", d.act == "")
	await _until(func(): return d.act != "", 2)
	var first := d.act
	_check("idle: then HOD-7 does something (%s)" % first, first in IdleActs.ACTS)
	await _until(func(): return d.act == "", 6)
	_check("idle: the next act waits 6 to 12 seconds", d.act == "" and d._next >= 6 and d._next <= 12 and d._quiet < 1 and d.last == first)
	# Whatever ends an act, the pose is free of it within a tenth of a second.
	var ends := {
		"walking": func(on: bool): Input.action_press("move_left") if on else Input.action_release("move_left"),
		"a button": func(on: bool): Input.action_press("scan") if on else Input.action_release("scan"),
		"a punch": func(on: bool): Input.action_press("punch") if on else Input.action_release("punch"),
		"the mouse": func(on: bool): p.cam.yaw += .01 if on else 0.0,
		"the menu": func(on: bool): get_tree().paused = on}
	for how in ends:
		await _until(func(): return p.speed_now < .05 and p.rig._punch >= 1 and not d._busy(), 3)
		await _frames(2)
		d._begin("rain")
		await get_tree().create_timer(.8).timeout
		var posed: bool = d._level == 1 and p.rig.parts.HandR.rotation.y > 2
		ends[how].call(true)
		if how == "the menu":
			await _frames(3)
			ends[how].call(false)
		await get_tree().create_timer(.1).timeout
		_check("idle: %s ends an act within 0.1 s" % how, posed and d.act == "" and d._level == 0 and absf(p.rig.parts.HandR.rotation.y) < .01 and d._next == IdleActs.QUIET and d._quiet < .5)
		ends[how].call(false)
	# Not while it is busy.
	await _until(func(): return p.speed_now < .05 and not d._busy(), 3)
	var free := not d._busy()
	p.carry.item = 0
	var carrying := d._busy()
	p.carry.item = -1
	p.unloader.mode = Unloader.ARMFUL
	var unloading := d._busy()
	p.unloader.mode = Unloader.IDLE
	p.greeting.at = 0
	var greeting := d._busy()
	p.greeting.at = -1
	_check("idle: none while carrying, unloading or greeting", free and carrying and unloading and greeting and not d._busy())
	# What there is to choose from. No frame passes in between, so nothing resets the rain.
	var raining: bool = w.fx.raining
	var heal: PackedFloat32Array = w._heal.duplicate()
	var acts := func() -> Dictionary:
		var seen := {}
		for i in 400:
			d.last = d._choose()
			seen[d.last] = seen.get(d.last, 0) + 1
		return seen
	w.fx.raining = false
	w._heal.fill(0)
	_no_animals()      # new ones came meanwhile
	var dull: Dictionary = acts.call()
	var bird := Fauna.Animal.new()
	bird.fade = 1.0
	bird.state = Fauna.FLY
	bird.pos = p.position + Vector3(-8, 6, -8)
	var crows: Fauna.Species = w.fauna._species.filter(func(q): return q.id == "crow")[0]
	crows.list = [bird] as Array[Fauna.Animal]
	var birds: Dictionary = acts.call()
	bird.state = Fauna.IDLE
	var landed: Dictionary = acts.call()
	p.perch.bird = bird
	var perched: Dictionary = acts.call()
	p.perch.bird = null
	w._heal.fill(1)
	var alive: Dictionary = acts.call()
	w.fx.raining = true
	var wet: Dictionary = acts.call()
	w.fx.raining = raining
	w._heal = heal
	_check("idle: four acts for any place", dull.size() == 4 and not "bird" in dull)
	_check("idle: a fifth when a bird flies past", birds.size() == 5 and "bird" in birds and landed.size() == 4)
	_check("idle: the hopper is not shaken out under a songbird", perched.size() == 3 and not "shake" in perched)
	_check("idle: the sky on living ground, the palm in rain", alive.get("sky", 0) > 80 and not "rain" in alive and wet.get("rain", 0) > 80 and not "sky" in wet)
	var twice := 0
	for i in 400:
		var was := d.last
		d.last = d._choose()
		twice += int(d.last == was)
	_check("idle: never the same act twice in a row", twice == 0)
	# Every act plays to its end, and costs what standing still costs.
	bird.state = Fauna.FLY
	bird.from = bird.pos
	bird.goal = bird.pos
	bird.dur = 1000.0
	d._bird = bird
	p.battery = Game.stat.battery * .8
	var drain := func() -> float:
		await get_tree().physics_frame
		var had: float = p.battery
		for i in 20:
			await get_tree().physics_frame
		return had - p.battery
	d._stop()
	var still: float = await drain.call()
	var played := []
	var looks := false
	for what in IdleActs.ACTS:
		d._begin(what)
		await get_tree().create_timer(1.0).timeout
		if d.act == what and d._level == 1:
			played.append(what)
		if what == "bird":
			looks = p.rig.parts.Head.rotation.y > .1 and p.rig.parts.Head.rotation.x > .1
	d._begin("tap")
	var acting: float = await drain.call()
	_check("idle: every act plays %s" % [played], played.size() == IdleActs.ACTS.size())
	_check("idle: the head follows the bird", looks)
	_check("idle: no drain while standing or acting (%.4f, %.4f)" % [still, acting], d.act == "tap" and is_zero_approx(still) and is_zero_approx(acting))
	d._stop()
	p.cam.third = third
	p.greeting._wait = 0
	for q in others:
		q.list = others[q]


## The camera flight over a restored district: when it can be skipped, and that the robot is safe meanwhile.
func _flight() -> void:
	var p: Player = main.player
	if p.flight:      # the district above may have started one
		p.flight.skip()
		await _until(func(): return p.flight == null, 3)
	p.spawn_at(Vector3(24, 0, -6), 0)
	p.battery = 1.0
	p.cam.third = false
	await _until(func(): return p.rig.fp, 3)
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	Input.parse_input_event(trigger)      # still punching when the district comes back
	await _frames(2)
	main._fly_over(main.world.key, 0)
	var had := p.battery
	await _frames(3)
	_check("flight: starts and takes the controls", p.flight != null and p.locked())
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_START)
	_check("flight: ignores buttons in the first second", p.flight != null and not p.flight._legs.has("back") and not main.menus.is_open())
	await _until(func(): return p.flight == null or p.flight.can_skip(), 3)
	trigger = trigger.duplicate()
	trigger.axis_value = .9
	Input.parse_input_event(trigger)
	await _frames(3)
	_check("flight: a trigger held since before does not skip", p.flight != null and p.flight.can_skip())
	await _until(func(): return p.flight == null or p.flight._t > 1.8, 3)
	_check("flight: the camera is away and the robot can be seen", p.cam.cam.global_position.distance_to(p.position) > 8 and not p.rig.fp)
	trigger = trigger.duplicate()
	trigger.axis_value = 0
	Input.parse_input_event(trigger)
	await _frames(2)
	_check("flight: costs no power (%.2f, was %.2f)" % [p.battery, had], p.battery >= had and not p.dead)
	await _press(JOY_BUTTON_START)
	_check("flight: a fresh press skips and opens nothing", p.flight != null and p.flight._legs.has("back") and not main.menus.is_open())
	await _until(func(): return p.flight == null, 3)
	await _frames(2)
	_check("flight: ends at the player's own view", not p.locked() and p.cam.cam.global_position.distance_to(p.position) < 4 and p.rig.fp)
	var t0 := Time.get_ticks_msec()
	main._fly_over(main.world.key, 3)      # far away and behind houses: a cut
	var darkest := 0.0
	while p.flight and Time.get_ticks_msec() - t0 < 9000:
		darkest = maxf(darkest, p.flight.dark)
		await get_tree().process_frame
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	_check("flight: ends by itself (%.1f s) and cuts where it cannot glide" % took, p.flight == null and took > 5.5 and took < 7 and darkest > .9)
	p.battery = Game.stat.battery
	p.cam.third = true
	# Most piles still stand here, which is the worst case for a camera.
	var blocked := []
	var space := main.world.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	for z in main.world.def.zones:
		var up: Vector3 = main.world.trash.lift_over(z.shot[0], z.shot[1])
		for k in 20:
			var from: Vector3 = z.shot[0].lerp(z.shot[1], k / 20.0) + up
			var to: Vector3 = z.shot[0].lerp(z.shot[1], (k + 1) / 20.0) + up
			if main.world.trash.floor_height(to.x, to.z) > to.y - 1.0 or space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)):
				blocked.append([z.name, k])
	_check("flight: no path goes through a pile or a house %s" % [blocked], blocked.is_empty())


## The scrap of a restored district is delivered at once, all of it, except what a player lost in a shutdown.
func _harvest_home() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var mid: Vector2 = w.def.zones[0].pos
	var here := func() -> Array: return w.bundles.all.filter(func(b): return w.zone_at(b.position.x, b.position.z) == 0)
	_check("harvest: a restored district is due", w.harvest.due_at(Vector3(mid.x, 0, mid.y)))
	w.harvest.settle()      # what the sweep left, so that the numbers below are known
	_check("harvest: leaving the city delivers what waits", here.call().is_empty() and not w.harvest.due_at(Vector3(mid.x, 0, mid.y)))
	for k in 49:
		var b := w.bundles._make(Vector3(mid.x + (k % 7 - 3) * 3.5, 0, mid.y + (k / 7 - 3) * 3.5))
		b.collect(k % 5, 1.0 + k * .25)
	var bundles: int = here.call().size()
	var lost: ScrapBundles.Bundle = here.call()[24]
	var held := p.recovery
	p.recovery = ScrapSim.Recovery.new()
	p.recovery.bundles.append(lost)
	var outside := w.bundles._make(w.reclaimer.position + Vector3(0, 0, 25))
	outside.collect(1, 5.0)
	w.scrap.spawn(Vector3(mid.x, 3, mid.y), Vector3.ZERO, 2, 3.0)      # still falls
	var due := PackedFloat32Array([0, 0, 3, 0, 0])
	for b in here.call():
		for m in 5 if b != lost else 0:
			due[m] += b.units[m]
	var seen := w.compound._seen.duplicate()
	var lines := []
	var hear := func(text: String, _kind: String): lines.append(text)
	p.told.connect(hear)
	var units := w.harvest.collect(0)
	var off := absf(units - Array(due).reduce(func(a, b): return a + b))
	for m in 5:
		off = maxf(off, absf(w.compound._seen[m] - seen[m] - due[m]))
	_check("harvest: every unit is delivered at once (%.1f units, off by %.3f)" % [units, off], units > 100 and off < .01)
	_check("harvest: what a shutdown lost stays, and so do other districts", here.call() == [lost] and lost.total > 0 and outside in w.bundles.all)
	_check("harvest: at most %d bundles fly (%d of %d)" % [Harvest.MOST, w.harvest._flying, w.harvest._show.size()], bundles > Harvest.MOST + 1 and w.harvest._flying == Harvest.MOST and w.harvest._show.size() == bundles - 1)
	w.dropoff._due = 0.0
	var last := Vector3.INF
	var until := Time.get_ticks_msec() + 15000
	while not w.harvest._show.is_empty() and Time.get_ticks_msec() < until:
		for it in w.harvest._show:
			if it.flies and it.t > Harvest.LIFT:
				last = it.body.global_position
		await get_tree().process_frame
	_check("harvest: the bundles end in the Drop-off machine", last.distance_to(w.dropoff.to_global(Dropoff.MOUTH)) < 1.0 and w.dropoff._due > 0)
	var said := lines.filter(func(l): return l.begins_with("Harvest home"))
	_check("harvest: ends with one line %s" % [said], said == ["Harvest home: %s scrap" % Game.fmt(roundf(units))])
	_check("harvest: the models go back to the pool", w.bundles._spares.reduce(func(a, b): return a + b.size(), 0) + w.bundles.all.size() == w.bundles.visual_allocations and w.harvest._flying == 0 and w.harvest.get_child_count() == 0)
	p.told.disconnect(hear)
	p.recovery = held
	# From the restored district on, it runs by itself.
	w.harvest.begin(0)
	await _until(func(): return here.call().is_empty() and w.harvest._show.is_empty(), 15)
	_check("harvest: starts by itself once the trash is gone", here.call().is_empty() and not w.harvest.due_at(Vector3(mid.x, 0, mid.y)))
	w.bundles.recycle(w.bundles.take(outside), outside.kind)


## A district gives something at a quarter, half and three quarters, once.
func _milestones() -> void:
	const Z := 3
	var w: CityWorld = main.world
	var ms := w.milestones
	var ids := range(w.trash.count).filter(func(i): return w.trash.alive[i] and w.trash.zone[i] == Z and not w.trash.wreck.has(i))
	ids.sort_custom(func(a, b): return w.trash.home[a].x < w.trash.home[b].x)      # from one side, so there is clear ground
	var clear := func(share: float) -> void:
		while w.trash.zone_progress(Z) < share:
			w.trash._remove(ids.pop_front())
	var past: Array = Game.city_state().milestones
	_check("milestones: nothing yet in an untouched district", past.size() == w.def.zones.size() and past[Z].is_empty())
	var had := Game.watts
	var heard := []
	var hear := func(): heard.append(1)
	ms.reached.connect(hear)
	clear.call(.25)
	var us := Time.get_ticks_usec()
	var at := ms._best_ground(Z)
	print("MILESTONES search=%d us, gifts %s" % [Time.get_ticks_usec() - us, range(w.def.zones.size()).map(ms.gift)])
	_check("milestones: the bloom is on cleared ground", w._mass[w._cell(at.x, at.y)] < w._mass0[w._cell(at.x, at.y)] * .5)
	var healed := w.heal_at(at.x, at.y)
	await _frames(3)
	# The checks before this one can bring another district to a quarter as well, and then its line shows first.
	var told := ([ms.news] + ms._waiting).filter(func(n): return n.get("zone", -1) == Z)
	_check("milestones: a quarter gives Watts and a line %s" % [told], past[Z].size() == 1 and Game.watts >= had + 1 and
		told.size() == 1 and told[0].name == "Old Town" and told[0].text == "25% cleared")
	var line: GoalLine = main.hud._goal_line
	await get_tree().create_timer(.5).timeout
	_check("milestones: the goal line waits until the milestone is read", line.id != "" and line.alpha == 0)
	await _until(func(): return ms._blooms.is_empty(), 8)
	at = Vector2(past[Z][0][0], past[Z][0][1])
	_check("milestones: the place comes alive (%.2f, was %.2f)" % [w.heal_at(at.x, at.y), healed], w.heal_at(at.x, at.y) > healed + .25)
	clear.call(.5)
	await _frames(5)
	_check("milestones: half the district is the second one, in another place", past[Z].size() == 2 and past[Z][1] != past[Z][0])
	main.player.input_locked = true
	clear.call(.75)
	await _frames(5)
	_check("milestones: nothing is paid while nobody plays", past[Z].size() == 2)
	main.player.input_locked = false
	await _frames(5)
	_check("milestones: three quarters is the last one, and its line waits its turn", past[Z].size() == 3 and ms.news.text != "75% cleared" and ms._waiting[-1].text == "75% cleared")
	ms.reached.disconnect(hear)
	_check("milestones: each one tells the robots (%d)" % heard.size(), heard.size() >= 3)
	ms.news.clear()
	ms._waiting.clear()


## The large bar of the district the player is in. Its mass is set by hand, and put back at the end.
func _district_panel() -> void:
	const Z := 3
	var w: CityWorld = main.world
	var t := w.trash
	var mass := t.zone_mass[Z]
	var held := t.hold_zones
	t.hold_zones = true
	var clear := func(share: float) -> void: t.zone_mass[Z] = t.zone_mass0[Z] * (1.0 - share)
	var d := DistrictPanel.new()
	clear.call(.72)
	d.tick(w, Z, .1)
	_check("district panel: a district you enter shows how far it is, without a jump", d.open > 0 and absf(d.shown - .72) < .0001 and d._heat == 0)
	clear.call(.73)
	d.tick(w, Z, .1)
	_check("district panel: a break leaves a bright end, and the bar waits", absf(d.at - .73) < .0001 and absf(d.shown - .72) < .0001 and d._heat > .8)
	for i in 20:
		d.tick(w, Z, .1)
	_check("district panel: then the bar catches up (%.4f)" % d.shown, absf(d.shown - .73) < .0005 and d.open == 1 and d.near == 0)
	for i in 45:
		d.tick(w, Z, .1)
	_check("district panel: it folds after %d s without progress" % DistrictPanel.SHOW, d.open == 0)
	clear.call(.81)
	for i in 10:
		d.tick(w, Z, .1)
	_check("district panel: progress opens it again, and it glows from 80%", d.open == 1 and d.near == 1)
	_check("district panel: tenths of a percent, never too early", DistrictPanel.percent(.72) == "72.0%" and DistrictPanel.percent(.7214) == "72.1%" and DistrictPanel.percent(.89999) == "89.9%")
	# The overlay draws it, large and in the last stretch, and with the list of a survey.
	var hud: Hud = main.hud
	var p: Player = main.player
	var was := p.position
	p.spawn_at(Vector3(w.def.zones[Z].pos.x, 0, w.def.zones[Z].pos.y), 0)
	clear.call(.85)
	await _until(func(): return hud._district.open == 1 and hud._district.near == 1, 5)
	_check("district panel: the overlay follows the player's district", hud._district.zone == Z and hud._district.open == 1 and hud._district.near == 1)
	p.scan_cd = .1
	await _frames(3)
	p.spawn_at(was, 0)
	t.zone_mass[Z] = mass
	t.hold_zones = held


## A new game begins with a short flight to the robot. Call it right after New game, with the controller only.
func _opening() -> void:
	var p: Player = main.player
	var f := p.flight
	_check("opening: a new game starts with it, and without the city card", f != null and p.rig.asleep and p.locked() and main.hud._card.is_empty() and main.hud._cards.is_empty())
	if f == null:
		return
	_check("opening: starts far above the city", p.cam.cam.global_position.distance_to(p.position) > 60)
	await _press(JOY_BUTTON_START)
	_check("opening: ignores buttons in the first second", p.flight != null and not f._legs.has("back") and not main.menus.is_open())
	await _until(func(): return p.flight == null or f.can_skip() and f.caption != "", 4)
	_check("opening: tells its first line", p.flight != null and f.caption == p.world.def.opening.lines[0][2])
	await _press(JOY_BUTTON_START)
	await _until(func(): return p.flight == null, 3)
	await _frames(3)
	_check("opening: a fresh press skips to an awake robot and one city card", p.flight == null and not p.rig.asleep and not p.locked() and not main.menus.is_open()
		and main.hud._card.get("title", "") == Data.CITIES[Game.city].title and main.hud._cards.is_empty())
	await _until(func(): return p.rig._slump <= 0, 2)
	_check("opening: HOD-7 stands up", p.rig._slump <= 0)
	# All piles still stand, so this is the worst case for the camera.
	var o: Dictionary = p.world.def.opening
	var blocked := []
	var space := p.get_world_3d().direct_space_state
	var inside: Rect2 = p.world.def.bounds.grow(-.1)      # the walls that keep the robot in are no obstacle to see
	for k in 150:
		var from := Opening.at(o.path, o.seconds * k / 150.0).origin
		var to := Opening.at(o.path, o.seconds * (k + 1) / 150.0).origin
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))
		if p.world.trash.floor_height(to.x, to.z) > to.y - .6 or h and inside.has_point(Vector2(h.position.x, h.position.z)):
			blocked.append(snappedf(o.seconds * k / 150.0, .1))
	_check("opening: the camera touches no pile or house %s" % [blocked], blocked.is_empty())


## The same without a press.
func _opening_whole() -> void:
	var p: Player = main.player
	var f := p.flight
	if f == null:
		_check("opening: plays again for a new game over an old one", false)
		return
	var had := p.battery
	var told := []
	var card_at := -1.0
	var left := had
	while p.flight:
		left = p.battery
		if f.caption != "" and not f.caption in told:
			told.append(f.caption)
		if card_at < 0 and not main.hud._card.is_empty():
			card_at = f._t
		if f._t > 14.5 and p.flight and f.dark > 0:
			told.append("cut")
		await get_tree().process_frame
	_check("opening: three lines, then the card as the camera comes home (%.1f s) %s" % [card_at, told], told.size() == 3 and card_at > 13)
	_check("opening: costs no power and leaves the robot up", left >= had and not p.rig.asleep and not p.locked() and main.hud._cards.is_empty())


## Is the ground level where the robot will stand to try something on an item? At the foot of a pile it would be pushed away.
func _level(at: Vector3, dir: Vector3) -> bool:
	var tf: TrashField = main.world.trash
	for back in 13:
		for side: float in [-1.2, 0.0, 1.2]:
			var q := at - dir * (back * .5) + dir.cross(Vector3.UP) * side
			if absf(tf.floor_height(q.x, q.z) - at.y) > .4:
				return false
	return true


## A small thing alone on open ground, one step out of reach.
func _aim_help(p: Player, who := "aim help") -> void:
	var w: CityWorld = main.world
	var tf := w.trash
	var help := p.aim_help
	var pick := -1
	var dir := Vector3.ZERO
	const FAR := 1.0
	for i in tf.count:
		if pick < 0 and tf.alive[i] and Data.trash[tf.type[i]].tier <= 2 and not tf.slab[i] and not tf.wreck.has(i) and tf.pos[i].distance_to(w.yard * Vector3(0, 0, -5.6)) > 15:
			for a in 8:
				var d := Vector3(sin(a * TAU / 8), 0, cos(a * TAU / 8))
				var from := tf.pos[i] - d * 5.0
				p.spawn_at(from, 0)
				if tf.near(p.chest(), 7.0).size() < 30 and absf(p.position.y - tf.pos[i].y) < .2 and absf(tf.floor_height(tf.pos[i].x, tf.pos[i].z) - p.position.y) < .2 and not w.is_water(from.x, from.z) and not p.test_move(p.global_transform, d * 5.0) and _level(tf.pos[i], d):
					pick = i
					dir = d
					break
	if pick < 0:
		_check(who + ": a place to try it", false)
		return
	tf.hold_zones = true
	var other := -1      # a second small thing, for a cluttered place
	for i in tf.near(tf.pos[pick], 12.0, true):
		if other < 0 and i != pick and not tf.slab[i] and not tf.wreck.has(i) and tf.rad[i] < .3:
			other = i
		elif i != pick:
			tf._remove(i)
	_check(who + ": a second thing to try it with", other >= 0)
	if other < 0:
		return
	tf.hp0[other] = 1e6
	tf.hp[other] = 1e6
	var put := func(at: Vector3) -> void:
		tf.place(other, Transform3D(Basis(tf.rot[other]), at + Vector3(0, tf.hgt[other] / 2.1, 0)))
	put.call(tf.pos[pick] + dir * 12.0)
	tf.hp0[pick] = 1e6
	tf.hp[pick] = 1e6
	var away := func(extra: float) -> Vector3:      # so far that the thing lies `extra` metres out of reach
		p.spawn_at(tf.pos[pick] - dir * 3.0, atan2(-dir.x, -dir.z))
		return p.position - dir * (extra - help._gap(pick))
	var punch := func() -> void:
		p._punch_cd = 0
		p._start_punch()
		await get_tree().create_timer(.4).timeout
	var place := func(extra: float) -> void:
		await _until(func(): return tf._ease_count == 0 and tf.bodies.awake() == 0, 6)
		for i in tf.near(tf.pos[pick], 10.0, true):      # pieces of the piles around can roll in
			if i != pick and i != other:
				tf._remove(i)
		for q in 8:      # a pile that comes down beside it can push the robot off, or lift it out of reach
			var to: Vector3 = away.call(extra)
			if to.is_finite():
				p.spawn_at(to, atan2(-dir.x, -dir.z))
				p._vy = 0
				await _until(func(): return not p._air, 3)
			await get_tree().create_timer(.4).timeout
			if to.is_finite() and absf(help._gap(pick) - extra) < .08:
				break
		p.battery = Game.stat.battery
		tf.hp[pick] = 1e6
	var aim := func() -> void:
		# The shoulder moves as the camera pitches down. Aim again from the new lens position.
		for q in 20:
			var to := tf.center(pick) - p.cam.cam.global_position
			p.cam.yaw = atan2(-to.x, -to.z)
			p.cam.pitch = atan2(to.y, Vector2(to.x, to.z).length())
			await get_tree().create_timer(.1).timeout
			if help._miss(pick) <= 0:
				break
		_check(who + ": the reticle reaches the target", help._miss(pick) <= 0)
	var was_third := p.cam.third
	p.cam.third = true
	Controls.pad = true
	var lost := [false]
	var see := func(): lost[0] = lost[0] or not p.position.is_finite()
	get_tree().physics_frame.connect(see)
	await place.call(FAR)
	var from := p.position
	_check(who + ": offers what is one step away", p.aim_item < 0 and help.item == pick)
	var hud: Hud = main.hud if p == main.player else main.hud_2
	var marked: Array[bool] = []
	var record := func(_critical: bool):
		marked.append(hud._hit_left > 0 and not hud._critical and (hud == main.hud or main.hud._hit_left == 0))
	p.punch_landed.connect(record)
	var crit: float = Game.stat.crit
	Game.stat.crit = 0.0
	await punch.call()
	Game.stat.crit = crit
	_check(who + ": a normal hit marks only this player's view", marked == [true])
	_check(who + ": the punch steps up and hits (%.2f m)" % p.position.distance_to(from), tf.hp[pick] < 1e6 and p.position.distance_to(from) > .5 and p.position.distance_to(from) < AimHelp.LUNGE + .2)
	tf.hp[pick] = 1e6
	await place.call(AimHelp.LUNGE + .6)
	from = p.position
	await punch.call()
	_check(who + ": leaves alone what is further away", help.item < 0 and tf.hp[pick] == 1e6 and p.position.distance_to(from) < .05)
	p.punch_landed.disconnect(record)
	_check(who + ": the marker expires and a miss leaves it off", hud._hit_left == 0 and marked.size() == 1)
	await place.call(FAR)
	from = p.position
	Input.action_press(p.seat.act("move_back"))
	await get_tree().create_timer(.05).timeout
	await punch.call()
	var shown := help.target()
	Input.action_release(p.seat.act("move_back"))
	_check(who + ": no step while backing off, and the reticle knows", shown < 0 and tf.hp[pick] == 1e6 and (p.position - from).dot(dir) < 0)
	# The reticle on the thing, and another one in reach at the side.
	await place.call(FAR)
	await aim.call()
	var right := dir.cross(Vector3.UP)
	put.call(p.position + (dir * .7 + right * .7) * 1.8)
	await get_tree().create_timer(.1).timeout
	_check(who + ": goes for the thing under the reticle, not for one at the side", p.aim_item == other and help.item == pick)
	tf.hp[other] = 1e6
	await punch.call()
	_check(who + ": and hits only that", tf.hp[pick] < 1e6 and tf.hp[other] == 1e6)
	tf.hp[pick] = 1e6
	await place.call(FAR)
	put.call(p.position + dir * 1.9)
	await get_tree().create_timer(.1).timeout
	_check(who + ": a thing in reach under the reticle comes first", p.aim_item == other and help.item < 0)
	put.call(tf.pos[pick] + dir * 12.0)
	for act in ["dash", "jump"]:
		await place.call(FAR)
		p._punch_cd = 0
		p._start_punch()
		if act == "dash":
			p._dash_dir = right
			p._dash_t = .26
		else:
			p._vy = 6.6
			p._air = true
		await get_tree().create_timer(.1).timeout
		_check(who + ": a %s ends the step" % act, help._goal < 0)
		await get_tree().create_timer(.8).timeout
	tf.hp[pick] = 1e6
	for off in [["with the mouse", false, true], ["when switched off", true, false]]:
		if not off[1] and p.seat.index >= 0:      # split screen: the seat decides
			continue
		Controls.pad = off[1]
		Game.settings.aim_help = off[2]
		await place.call(FAR)
		from = p.position
		await punch.call()
		_check(who + ": no step %s" % off[0], help.item < 0 and tf.hp[pick] == 1e6 and p.position.distance_to(from) < .05 and help.slow(.5) == 1.0)
	Controls.pad = true
	Game.settings.aim_help = true
	await place.call(0.0)
	await aim.call()
	var slow := help.slow(.5)
	p.cam.yaw += .6
	await get_tree().create_timer(.4).timeout
	_check(who + ": the stick slows down over a small thing only (%.2f, %.2f)" % [slow, help.slow(.5)], slow < .75 and help.slow(.5) > .95)
	_check(who + ": a full push still turns fast", help.slow(1.0) == 1.0)
	get_tree().physics_frame.disconnect(see)
	_check(who + ": the robot never leaves the world", not lost[0])
	p.cam.third = was_third
	tf._remove(pick)
	tf._remove(other)
	tf.hold_zones = false


## Looking down in third person, the robot must not cover the reticle. A wall on that side brings the camera back.
func _target_in_view(p: Player) -> void:
	var w: CityWorld = main.world
	var cam := p.cam
	var was := [cam.third, cam.dist, cam.yaw, cam.pitch, p.position, Evolution.force.duplicate()]
	cam.third = true
	cam.dist = 4.6
	var aside := func() -> float:      # of the lens, seen from the robot
		return (Basis(Vector3.UP, cam.yaw).inverse() * (cam.cam.global_position - p.shown_pos())).x
	var plain := func() -> float:
		return .62 + (p.rig.size - 1.0) * .9 + p.rig.tiers.arms * .05
	var look := func(degrees: float) -> void:
		cam.pitch = deg_to_rad(degrees)
		await get_tree().create_timer(1.2).timeout
	for tier in [0, 4]:
		Evolution.force.merge({"arms": tier, "body": tier, "hopper": tier}, true)
		Game.stats_changed.emit()
		await _until(func(): return p.rig.tiers.values().all(func(t): return t == tier) and is_equal_approx(p.rig.size, p.rig._goal_size()), 10)
		# An open place: nothing beside or behind the robot.
		var found := false
		for k in 400:
			var at := w.reclaimer.position + Vector3(sin(k * 2.4), 0, cos(k * 2.4)) * (6.0 + k * .15)
			if w.is_water(at.x, at.z) or w.trash.near(at, 9.0, true).size() > 0:
				continue
			p.spawn_at(at, 0)
			await look.call(-45.0)
			if not cam.tight and cam.blend == 1.0 and cam._aside > .99 and cam._shown > 4.5:
				found = true
				break
		_check("target in view: an open place for tier %d" % tier, found)
		var covered := {}
		# The guard hand can cross the reticle for just one frame during recoil.
		var meshes := p.rig._model.find_children("*", "MeshInstance3D", true, false)
		for side in [0, 1, 1, -1]:
			if side:
				p.rig.punch(side, .5)
			var window := get_tree().create_timer(.6 if side else .15)
			while window.time_left > 0:
				await get_tree().process_frame
				var from := cam.cam.global_position
				for m: MeshInstance3D in meshes:
					var into := m.global_transform.affine_inverse()
					if m.is_visible_in_tree() and m.mesh and m.mesh.get_aabb().intersects_ray(into * from, into.basis * cam.aim_dir()) != null:
						covered[m.name] = true
		_check("target in view: the reticle misses the robot at -45 degrees, tier %d %s" % [tier, covered.keys()], covered.is_empty())
		var wide: float = aside.call()
		await look.call(-12.0)
		_check("target in view: looking ahead keeps the usual shoulder, tier %d" % tier, absf(aside.call() - plain.call()) < .02 and wide > aside.call() + .3)
		var wall := StaticBody3D.new()
		var box := CollisionShape3D.new()
		box.shape = BoxShape3D.new()
		box.shape.size = Vector3(.4, 12, 24)
		wall.add_child(box)
		w.add_child(wall)
		wall.global_position = p.position + Basis(Vector3.UP, cam.yaw) * Vector3(plain.call() + .5, 0, 0)
		await look.call(-45.0)
		_check("target in view: a wall on that side brings the camera back, tier %d (%.2f m)" % [tier, aside.call()], absf(aside.call() - plain.call()) < .05)
		wall.queue_free()
		await look.call(-45.0)
		_check("target in view: and it steps aside again without the wall, tier %d" % tier, absf(aside.call() - wide) < .05)
	Evolution.force = was[5]
	Game.stats_changed.emit()
	await _until(func(): return not p.rig._dirty and is_equal_approx(p.rig.size, p.rig._goal_size()), 10)
	cam.third = was[0]
	cam.dist = was[1]
	p.spawn_at(was[4], was[2])
	cam.pitch = was[3]
	await _frames(5)


## Quick breaks count up, pay when they end, and belong to one player.
func _streaks(p: Player) -> void:
	var t: TrashField = main.world.trash
	var s := p.streak
	var watts := Game.watts
	s.finish()
	s._paid_t = 0
	s._bursts.clear()      # measure a fixed number of breaks without electrical cascades
	s.overdrive = 0
	s.charge = 0
	var small := []
	var big := -1
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.wreck.has(i) and t.pos[i].distance_to(p.position) > 25:
			if Data.trash[t.type[i]].tier <= 2 and small.size() < 60 and not Data.trash[t.type[i]].has("volatile") and Data.trash[t.type[i]].mix.get("circuits", 0.0) < .2:
				small.append(i)
			elif Data.trash[t.type[i]].tier >= 5 and t.hp[i] == t.hp0[i]:
				big = i
	s.set_process(false)      # this test moves the clock itself
	var quake: float = Game.stat.quake
	Game.stat.quake = 0
	var smash := func(n: int, by: Player) -> void:
		for q in n:
			var i: int = small.pop_back()
			if not t.damage(i, 1e6, t.pos[i], by):
				_check("streak: test trash breaks", false)
	smash.call(4, null)
	_check("streak: bots do not count", s.count == 0)
	smash.call(2, p)
	s._process(2.0)
	_check("streak: two breaks leave time to earn Watts", s.count == 2 and is_equal_approx(s.left, .5) and s.worth() == 0 and s._note == -1)
	var had := Game.watts
	s._process(.5)
	_check("streak: two breaks expire without a payout", s.count == 0 and s._paid_t == 0 and Game.watts == had)
	smash.call(2, p)
	s._process(2.0)
	smash.call(1, p)
	_check("streak: the third break starts the bonus and resets the clock", s.left == BreakStreak.WINDOW and s.worth() > 0)
	smash.call(7, p)
	s._process(2.0)
	_check("streak: a break in time adds to it", s.count == 10 and is_equal_approx(s.share(), .10))
	t.damage(big, .01, t.pos[big], p)
	s._process(2.0)
	t.damage(big, .01, t.pos[big])
	_check("streak: a hit on something big keeps it alive, a bot's does not", s.count == 10 and is_equal_approx(s.left, .5))
	p.flight = CamFlight.new()
	s._process(9.0)
	p.flight.free()
	p.flight = null
	_check("streak: waits while the camera is away", s.count == 10)
	var due := s.worth()
	had = Game.watts
	s._process(1.0)
	_check("streak: pays its share when it ends (%.2f W)" % due, s.count == 0 and due > 1 and absf(Game.watts - had - due) < .01 and s.paid == due)
	s.finish()
	_check("streak: pays once", absf(Game.watts - had - due) < .01)
	smash.call(30, p)
	_check("chains fill Overdrive and double damage", s.overdrive == BreakStreak.BOOST and is_equal_approx(p._damage_now(), 2 * Player.punch_for(Game.stat, main.world.heal, p.combo)))
	_check("streak: the bonus stops at a quarter", s.count == 30 and s.share() == BreakStreak.CAP)
	s._process(.1)
	_check("streak: the top note sounds", s._note == BreakStreak.TOP and not s._ring)
	main.store(false)
	_check("streak: an autosave does not end it", s.count == 30)
	had = Game.watts
	main.store()
	_check("streak: leaving pays it out first", s.count == 0 and Game.watts > had)
	Game.stat.quake = quake
	Game.watts = watts
	s.set_process(true)


## The trail of light that shows the way to a charging ring, and that a robot can really walk it.
func _full_hopper_route() -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	var trail := p.way_home
	var relay: float = Game.stat.relay
	Game.stat.relay = 0
	p.spawn_at(Vector3(-13.6, 0, -12.9), 0)      # the parkway, behind a pile
	p.hopper.fill(0)
	var plate := w.dropoff.to_global(Dropoff.PLATE)
	p.carried = p.capacity()
	p.hopper[0] = p.carried
	p.battery = Game.stat.battery * .35
	await _frames(2)
	await _until(func(): return not trail.way.is_empty(), 5)
	_check("a full hopper leads to the plate above low power", trail.places() == [plate] and not trail.way.is_empty() and trail.way[-1].distance_to(Vector2(plate.x, plate.z)) < Unloader.PLATE_R)
	p.battery = Game.stat.battery * .29
	await _frames(3)
	_check("low power takes priority over unloading", trail.on and trail.places() == [w.charge.middle])
	p.spawn_at(plate + Vector3(3.5, 0, 0), 0)
	await _frames(4)
	_check("inside the charging ring the full hopper still needs the plate", p.near_base and trail.on and trail.places() == [plate])
	p.spawn_at(plate, 0)
	await _frames(3)
	_check("the unloading trail ends on the plate", not trail.on and trail.way.is_empty())
	Game.stat.relay = 1
	var pad: Vector3 = w.pads[0]
	p.spawn_at(pad + Vector3(6, 0, 0), 0)
	p.battery = Game.stat.battery
	await _until(func(): return not trail.way.is_empty(), 5)
	_check("a full hopper can use a nearby Relay Pad", trail.on and not trail.way.is_empty() and trail.way[-1].distance_to(Vector2(pad.x, pad.z)) < 2)
	p.take_from_hopper(p.carried)
	Game.stat.relay = relay


## The compass names one district at a time. Everything happens within one frame, stepped by hand.
func _named_compass() -> void:
	var h: Hud = main.hud
	var p: Player = main.player
	var w: CityWorld = main.world
	var at := p.position
	var yaw := p.cam.yaw
	var scale_: float = Game.settings.text_scale
	var area := h.area
	var restored: Array = Game.city_state().restored
	var c := Compass.new()
	var turn := func(to: Vector3) -> void:
		p.cam.yaw = atan2(p.position.x - to.x, p.position.z - to.z)
	var run := func(secs: float) -> void:
		for i in roundi(secs * 100):
			c.tick(h, .01)
	h.area = Vector2(1920, 1080)
	p.position = Vector3(14, 0, 12)
	var wrong := []
	for i in w.def.zones.size():
		turn.call(c._pos(h, i))
		run.call(.5)
		if (c.named == i) == restored[i]:      # exactly the unrestored ones have a name
			wrong.append(w.def.zones[i].name)
	_check("compass: names the district in the centre of view, but no restored one %s" % [wrong], wrong.is_empty() and restored.has(true) and restored.has(false))
	turn.call(c._pos(h, 3))
	run.call(.5)
	_check("compass: the name comes with the distance (%s)" % c.text(h, c.named), c.named == 3 and c.alpha == 1 and c.text(h, 3) == "Old Town  58 m")
	turn.call(c._pos(h, 1))
	p.cam.yaw += .5 * signf(angle_difference(p.cam.yaw, atan2(p.position.x + 44, p.position.z - 12)))      # both on the strip
	var steps := 0
	var least := 1.0
	c.named = 3
	c.alpha = 1.0
	while steps < 100 and (c.named == 3 or c.alpha < 1):
		c.tick(h, .01)
		least = minf(least, c.alpha)
		steps += 1
	_check("compass: one name fades out before the next fades in (%d ms)" % (steps * 10), c.named == 1 and least < .01 and absi(steps - 20) <= 2)
	p.position = Vector3(0, 0, 400)
	p.cam.yaw = PI
	run.call(.5)
	_check("compass: no name when no district is ahead", c.named == -1 and c.alpha == 0)
	var mass := w.trash.zone_mass[3]
	w.trash.zone_mass[3] = w.trash.zone_mass0[3] * (1.0 - Data.ZONE_RESTORE * .5)
	_check("compass: a ring is full when its district is restored", absf(Compass.progress(w, 3) - .5) < .001 and Compass.progress(w, 0) == 1)
	w.trash.zone_mass[3] = mass
	# The name must stay readable, in its space and off the distance to the Drop-off machine, wherever the player looks.
	var partner := h.partner
	var bad := []
	var smallest := 1.0
	for split in [false, true]:
		h.partner = p if split else null
		h.area = Vector2(Hud.HALF_W if split else 1920.0, 1080)
		for big in [.8, 1.0, 1.5]:
			Game.settings.text_scale = big
			for spot in [Vector3(14, 0, 12), Vector3(-60, 0, 30), Vector3(20, 0, -100), Vector3(10, 0, 90)]:
				p.position = spot
				for k in 180:
					p.cam.yaw = k * TAU / 180
					run.call(.3)
					if c.named < 0:
						continue
					var r := c.label(h, c.named, c._side)
					var home := c._home(h)
					if minf(c.label(h, c.named, 1).size.x, c.label(h, c.named, -1).size.x) < 40:      # also while it still fades out on the wrong side
						bad.append(["no room", split, big, spot, k])
					smallest = minf(smallest, big * r.size.x / c._width(h, c.text(h, c.named), int(r.size.y)))
					if absf(r.get_center().x - home.x) < r.size.x * .5 + home.y - .1 or r.position.x < h.area.x * .5 - Compass.WIDTH * .5 - .1 or r.end.x > h.area.x * .5 + Compass.WIDTH * .5 + .1:
						bad.append([split, big, spot, k])
	_check("compass: the name stays in its space at every text size, also in split screen (smallest %.2f) %s" % [smallest, bad.slice(0, 3)], bad.is_empty() and smallest >= .75)
	h.partner = partner
	h.area = area
	Game.settings.text_scale = scale_
	p.position = at
	p.cam.yaw = yaw


## The last seconds before a shutdown: glow, heartbeat and headlamp. Steps the effect by hand, so no frame rate matters.
func _low_power() -> void:
	var p: Player = main.player
	var low := p.low_power
	var relay: float = Game.stat.relay
	var shake: float = Game.settings.shake
	var assist: bool = Game.settings.assist_battery
	Game.stat.relay = 0
	p.spawn_at(Vector3(-13.6, 0, -12.9), 0)
	p.battery = Game.stat.battery
	await _frames(3)
	p.set_physics_process(false)      # keeps the battery where it is put
	low.set_process(false)
	var run := func(secs: float) -> Array:      # [beats, darkest lamp]
		var beats := 0
		var least := 1.0
		for i in roundi(secs * 100):
			var before := low._phase
			low._process(.01)
			beats += int(low.on and low._phase < before)
			least = minf(least, low.lamp())
		return [beats, least]
	run.call(1)
	_check("low power: nothing while the battery is fine", not low.on and low.glow == 0 and low.lamp() == 1)
	Game.settings.shake = 1.0
	p.battery = Game.stat.battery * Player.LOW * .999
	var calm: Array = run.call(10)
	p.battery = .0001
	var fast: Array = run.call(10)
	_check("low power: the pulse quickens from 1 to 2.5 Hz (%d and %d beats in 10 s)" % [calm[0], fast[0]], absi(calm[0] - 10) <= 1 and absi(fast[0] - 25) <= 1)
	_check("low power: the edge glows, the headlamp dips and has its heartbeat", low.glow == 1 and fast[1] < .7 and Sfx._banks.has("low_pulse"))
	low._dip = 1.0
	low._phase = .12
	p.rig._process(.001)
	var dim := p.rig._lamp.light_energy
	low._dip = 0.0
	p.rig._process(.001)
	_check("low power: the dip reaches the lamp on the robot", dim < p.rig._lamp.light_energy * .6)
	Game.settings.shake = 0.0
	_check("low power: Camera shake at 0 keeps the headlamp steady, and the glow stays", run.call(3)[1] == 1.0 and low.on and low.glow == 1)
	Game.settings.shake = 1.0
	p.near_base = true
	low._process(.01)
	_check("low power: a ring wipes the glow away", not low.on and low.sweep < .1 and low.lamp() == 1)
	run.call(1)
	_check("low power: and then the view is clear", low.sweep == 1 and low.glow == 0)
	p.near_base = false
	run.call(1)
	Game.settings.assist_battery = true
	low._process(.01)
	_check("low power: the battery assist turns it off at once", not low.on and low.glow == 0 and low.sweep == 1 and low.lamp() == 1)
	Game.settings.assist_battery = assist
	run.call(1)
	p.dead = true
	low._process(.01)
	_check("low power: a shutdown ends it without the sweep", not low.on and low.sweep == 1)
	p.dead = false
	Game.settings.shake = shake
	Game.stat.relay = relay
	p.battery = Game.stat.battery
	low.set_process(true)
	p.set_physics_process(true)
	await _frames(2)


## The horn sounds once when the hopper fills, and again only after the load was below 90 %.
func _full_hopper_moment() -> void:
	var p: Player = main.player
	var full := p.hopper_full
	var heard := [0]
	var hear := func(): heard[0] += 1
	var fill := func(share: float):      # to this share of the hopper, one material
		p.take_from_hopper(p.carried)
		p.hopper[2] = p.capacity() * share
		p.carried = p.hopper[2]
		await _frames(3)
	p.battery = Game.stat.battery
	p.spawn_at(Vector3(18, 0, 13), 0)      # the open ground of the start, outside the ring
	await fill.call(0.0)
	full.filled.connect(hear)
	await fill.call(.98)
	_check("full hopper: silent and dark just below full", heard[0] == 0 and not full.on and not full._lamps[0].visible)
	p.collect(2, p.capacity() * .03)
	await _frames(3)
	_check("full hopper: the piece that fills it sounds the horn and lights the lamps", heard[0] == 1 and full.on and full._lamps.all(func(m): return m.visible))
	_check("full hopper: the load hops", p.rig._pile._hop < 1)
	await _frames(20)
	_check("full hopper: the horn sounds once", heard[0] == 1)
	p.take_from_hopper(p.capacity() * .08)
	await _frames(3)
	var dark: bool = not full.on and not full._lamps[0].visible and not full._glow.visible
	p.collect(2, p.capacity() * .1)
	await _frames(3)
	_check("full hopper: no second horn after a dip to 95 %", dark and full.on and heard[0] == 1)
	p.take_from_hopper(p.capacity() * .2)
	await _frames(3)
	p.collect(2, p.capacity() * .25)
	await _frames(3)
	_check("full hopper: a new horn after a dip below 90 %", heard[0] == 2)
	var red := range(5).all(func(t): return _tail_covered(t))
	_check("full hopper: the lamps cover the tail lights of every hopper", red)
	full.filled.disconnect(hear)
	p.take_from_hopper(p.carried)
	await _frames(3)


## Does each blinking lamp of this hopper tier hide a red light of the model? Lights have a code above .5 in UV.y.
func _tail_covered(tier: int) -> bool:
	var model: Node3D = load(RobotParts.DIR + "hod_hopper_%d.glb" % tier).instantiate()
	var parts := model.find_children("Hopper", "MeshInstance3D", true, false)
	var ok := parts.size() == 1
	if ok:
		var a: Array = parts[0].mesh.surface_get_arrays(0)
		for side in [-1, 1]:
			var size: Vector3 = HopperFull.TAIL_SIZE[tier]
			var box := AABB(HopperFull.TAIL[tier] * Vector3(side, 1, 1) - size * .5, size)
			var near := box.grow(.04)
			var seen := 0
			for i in a[Mesh.ARRAY_VERTEX].size():
				var v: Vector3 = a[Mesh.ARRAY_VERTEX][i]
				if a[Mesh.ARRAY_TEX_UV][i].y > .5 and a[Mesh.ARRAY_TEX_UV][i].y < .75 and near.has_point(v):
					seen += 1
					ok = ok and v.z <= box.end.z and absf(v.x - box.get_center().x) <= size.x * .5 and absf(v.y - box.get_center().y) <= size.y * .5
			ok = ok and seen > 0
	model.free()
	return ok


## Test the same routes in a fresh city. Earlier demolition and rally checks
## can throw a car into the only gap, or block the hauler's approach.
func _navigation() -> void:
	var w: CityWorld = main.world
	var had := Game.tutorial
	Game.tutorial = 99
	await _clear_lens(main.player)
	w.trash.sweep_zone(0)
	await _until(func(): return w.trash.zone_progress(0) > .97, 40)
	Game.restore_zone(w.key, 0)
	await _until(func(): return main.player.flight == null and not w.pads.is_empty(), 25)
	var capacity: float = Game.stat.carry
	Game.stat.carry = 1000000    # pickups must not start an unloading trail
	await _way_home()
	Game.stat.carry = capacity
	Game.tutorial = had
	_materials(main.player)


func _materials(p: Player) -> void:
	var tf := p.world.trash
	var s := p.streak
	s._bursts.clear()
	var cylinder := -1
	var screen := -1
	for i in tf.count:
		if not tf.alive[i] or tf.hid[i] or tf.moving[i] or tf.wreck.has(i):
			continue
		var d: Dictionary = Data.trash[tf.type[i]]
		if d.id == "gas_cylinder":
			cylinder = i
		if d.tier >= 2 and d.mix.get("circuits", 0.0) >= .2:
			screen = i
		if cylinder >= 0 and screen >= 0:
			break
	_check("a charged device and a cylinder remain", screen >= 0 and cylinder >= 0)
	if cylinder < 0 or screen < 0:
		return
	var at := tf.center(cylinder)
	tf.place(screen, Transform3D(Basis(), at + Vector3.UP * .65))
	tf.damage(screen, 1e8, tf.center(screen), p)
	_check("electronics queue a pulse", s._bursts.size() == 1 and s._bursts[0].electric)
	s._pulse_in = 0
	s._process(.01)
	_check("the pulse lights nearby fuel without scheduling another pulse", tf.blasts.burning.has(cylinder) and s._bursts.is_empty())
	tf.damage(cylinder, 1e8, at - Vector3.RIGHT, p, 6)
	var v: Vector3 = tf.bodies._queue.get(cylinder, Vector3.ZERO)
	_check("a haymaker sends a hissing gas cylinder forward", v.x > 10 and v.y > 0)


func _way_home() -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	var trail := p.way_home
	var relay: float = Game.stat.relay
	Game.stat.relay = 0
	var start := Vector3(-13.6, 0, -12.9)      # the parkway, behind a pile
	p.spawn_at(start, 0)
	p.battery = Game.stat.battery * .5
	await _frames(10)
	_check("no trail while the battery is fine, but all is ready for it", not trail.on and trail.way.is_empty() and trail._finder != null)
	p.battery = Game.stat.battery * .29
	var t0 := Time.get_ticks_msec()
	await _until(func(): return not trail.way.is_empty(), 5)
	_check("low battery: a trail home (%d ms)" % (Time.get_ticks_msec() - t0), trail.on and not trail.way.is_empty() and trail._finder.clear)
	if trail.way.is_empty():
		return
	var ring := Vector2(w.charge.middle.x, w.charge.middle.z)
	_check("the trail goes from the robot to the ring (%.1f m and %.1f m off)" % [trail.way[0].distance_to(Vector2(p.position.x, p.position.z)), trail.way[-1].distance_to(ring)], trail.way[0].distance_to(Vector2(p.position.x, p.position.z)) < 2 and trail.way[-1].distance_to(ring) < Data.CHARGE_R - 1)
	await _until(func(): return trail._glow[4] > .5, 3)
	_check("its arrows light up", trail._lights.any(func(d): return d.visible))
	var first := trail.way.duplicate()
	var dark := func() -> bool: return not trail._lights.any(func(d): return d.visible)
	main._fly_over(w.key, 0)
	await _until(dark, 3)
	_check("the trail is dark during a camera flight", p.flight != null and dark.call())
	await _until(func(): return p.flight == null or p.flight.can_skip(), 3)
	p.flight.skip()
	await _until(func(): return p.flight == null and not dark.call(), 5)
	_check("and the same trail comes back", p.flight == null and not dark.call() and trail.way == first)
	var lost := false
	var stay := get_tree().create_timer(30)
	while not p.near_base and stay.time_left > 0:      # no punch and no jump
		p.battery = Game.stat.battery * .29
		if not trail.way.is_empty():
			lost = lost or trail.way != first
			var to := first[mini(trail.nearest() + 6, first.size() - 1)] - Vector2(p.position.x, p.position.z)
			p.cam.yaw = atan2(-to.x, -to.y)
		Input.action_press("move_forward")
		await get_tree().process_frame
	Input.action_release("move_forward")
	_check("a robot can walk along it, and it is worked out only once", p.near_base and not lost)
	await _until(func(): return not trail._lights.any(func(d): return d.visible), 3)
	_check("the trail fades in the ring", not trail.on and not trail._lights.any(func(d): return d.visible))
	# Next to a Relay Pad that works, the pad is nearer. Away from the way, it is worked out again.
	Game.stat.relay = 1
	var pad: Vector3 = w.pads[0]
	p.spawn_at(pad + Vector3(6, 0, 0), 0)
	p.battery = Game.stat.battery * .29
	await _until(func(): return not trail.way.is_empty(), 5)
	_check("a Relay Pad counts as a charging place", not trail.way.is_empty() and trail.way[-1].distance_to(Vector2(pad.x, pad.z)) < 2)
	var old := trail.way.duplicate()
	p.spawn_at(pad + Vector3(-7, 0, 0), 0)
	p.battery = Game.stat.battery * .29
	await _until(func(): return trail.way != old, 5)
	_check("leaving the trail finds a new one", not trail.way.is_empty() and trail.way != old and trail.way[0].distance_to(Vector2(p.position.x, p.position.z)) < 2)
	Game.stat.relay = relay
	# Wreckage closes the way only while it is there.
	p.battery = Game.stat.battery
	await _until(func(): return not trail.on and not trail._finder.busy(), 5)
	var f := trail._finder
	var big: Array = []
	for path in w._wreckage:
		for q in w._wreckage[path]:
			for s in f._scenery:
				if q.body and s[0] == q.body and q.gone == 0 and (big.is_empty() or s[1].size() > big[1].size()):
					big = s
	var shut := func() -> int:
		f.find(w.trash, p.position, trail.places())
		f.finish()
		return Array(big[1]).filter(func(k): return f.is_point_solid(Vector2i(k % f._w, k / f._w))).size()
	var there: int = shut.call()
	big[0].process_mode = Node.PROCESS_MODE_DISABLED      # what the city does when it sinks
	var gone: int = shut.call()
	big[0].process_mode = Node.PROCESS_MODE_INHERIT
	_check("wreckage that sank does not close the way (%d cells, then %d)" % [there, gone], there == big[1].size() and gone < there * .5)
	var broken := StaticBody3D.new()      # a body that is freed, as when the player breaks a wreck
	var spot := f._open(w.dropoff.to_global(Dropoff.PLATE))      # shut() has just closed what the scenery covers
	_check("a robot can walk onto the steel plate", Vector2(f._t0.x + spot.x, f._t0.y + spot.y).distance_to(Vector2(w.dropoff.to_global(Dropoff.PLATE).x, w.dropoff.to_global(Dropoff.PLATE).z)) < 1.0)
	f._scenery.append([broken, PackedInt32Array([spot.y * f._w + spot.x])])
	shut.call()
	var closed := f.is_point_solid(spot)
	broken.free()
	shut.call()
	_check("nor does wreckage that broke", closed and not f.is_point_solid(spot))
	# From the middle of closed ground the way starts at the robot, and is not worked out again and again.
	var mid := -1
	var deep := 0.0
	for s in f._scenery:
		for k: int in s[1]:
			var c := Vector2i(k % f._w, k / f._w)
			if big[0] != s[0] and s[1].size() > 60 and f.is_point_solid(c) and w.def.bounds.grow(-8).has_point(f._t0 + Vector2(c)):
				var d := Vector2(f._open(Vector3(f._t0.x + c.x, 0, f._t0.y + c.y)) - c).length()
				if d > deep:
					deep = d
					mid = k
	p.spawn_at(Vector3(f._t0.x + mid % f._w, 0, f._t0.y + mid / f._w), 0)
	p.set_physics_process(false)
	p.battery = Game.stat.battery * .29
	await _until(func(): return not trail.way.is_empty(), 5)
	var searches := 0
	var end := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < end:
		searches += int(trail._asked)
		await get_tree().process_frame
	_check("standing still %.1f m deep in closed ground does not search again" % deep, deep > WayHome.STRAY and not trail.way.is_empty() and searches == 0)
	p.set_physics_process(true)


## Start on the same open patch as the dive checks.
func _jumps(p: Player) -> void:
	p.position.y += 1.5      # the ground drops away under the feet
	await _until(func(): return p._air, 1)
	await _tap("jump")
	_check("jump: a late press after stepping off still launches", p._vy > 0 and p.dive.jumped)
	await _tap("jump")
	_check("jump: takeoff spends the grace period", p._coyote == 0 and p._jump_buffer > 0)
	await _until(func(): return not p._air, 3)
	_check("jump: an early second press expires before landing", not p._air and p._jump_buffer == 0)
	for pause in [false, true]:
		await _tap("jump")
		await _until(func(): return p._vy < 0 and p.position.y - p.ground_y < .5, 3)
		Input.action_press("jump")
		await _frames(1)
		Input.action_release("jump")
		if pause:
			get_tree().paused = true
			await _frames(2)
			get_tree().paused = false
		await get_tree().create_timer(.2).timeout
		if pause:
			_check("jump: pause cancels a pending jump", not p._air)
		else:
			_check("jump: a tap just before landing launches once", p._air and p._vy > 0 and p._jump_buffer == 0)
		await _until(func(): return not p._air, 3)


## A dash burns for as long as it pushes, a refused one only coughs, and light trash flies off to the sides.
func _dash() -> void:
	var p: Player = main.player
	var t: TrashField = main.world.trash
	var th := p.thrusters
	var dash: float = Game.stat.dash
	var magnet: float = Game.stat.magnet
	var stand := POWER_TEST_SPOT
	Game.stat.dash = 1
	Game.stat.magnet = 0
	for i in t.count:
		if t.alive[i] and t.pos[i].distance_to(stand) < 6:
			t._remove(i)
	p.spawn_at(stand, 0)
	p.battery = Game.stat.battery
	await _until(func(): return not p._air and p.dash_cd == 0 and p.dive.state == Dive.NONE and th.heat == 0, 4)
	await get_tree().create_timer(.8).timeout
	_check("dash: the thrusters have sounds of their own", Sfx._banks.has("thruster") and Sfx._banks.has("thruster_cough"))
	# One light thing on each side of the way, too tough to break.
	var pair: Array[int] = []
	for i in t.count:
		if pair.size() < 2 and t.alive[i] and not t.hid[i] and not t.slab[i] and not t.wreck.has(i) and not t.moving[i] and Data.trash[t.type[i]].tier == 2 and not Data.trash[t.type[i]].has("volatile"):
			pair.append(i)
	for k in 2:
		var i := pair[k]
		var at := p.position + Vector3(-.75 if k == 0 else .75, 0, -2.2)
		t.place(i, Transform3D(Basis(), Vector3(at.x, t.floor_height(at.x, at.z) + t.box_half(i).y, at.z)))
		PhysicsServer3D.body_set_state(t.bodies._body[i], PhysicsServer3D.BODY_STATE_TRANSFORM, t.bodies._at(i))
		t.hp[i] = 1e6
	var off := pair.map(func(i): return t.center(i).x - p.position.x)
	var out := pair.map(func(i): return Thrusters.aside(t.center(i), p.position, Vector3.FORWARD) - t.center(i))
	_check("dash: trash is pushed away from its line, a little ahead", out[0].x > 0 and out[1].x < 0 and out.all(func(v): return v.z > 0 and v.z < absf(v.x)))
	var fov := p.cam.cam.fov
	var had := p.battery
	var most := [0.0, 0.0, 0.0]      # width of the view, lean, seconds with the flames on
	var seen := [false, false]       # light, embers
	var see := func():
		most[0] = maxf(most[0], p.cam.cam.fov - fov)
		most[1] = maxf(most[1], -p.rig.parts.Torso.rotation.x)
		most[2] += get_process_delta_time() if p._dash_t > 0 else 0.0
		seen[0] = seen[0] or th._light.visible and th._light.light_energy > 2
		seen[1] = seen[1] or th._jets.all(func(j): return j.embers.emitting)
	get_tree().process_frame.connect(see)
	await _tap("dash")
	_check("dash: costs and cooldown are the same as ever", absf(had - p.battery - 2.0 * Game.stat.drain) < .3 and p.dash_cd > 1.4 and p.dash_cd <= 1.6)
	await _until(func(): return p._dash_t <= 0, 2)
	_check("dash: flames, light and embers at the back (%.2f s)" % most[2], seen == [true, true] and most[2] > .2 and most[2] < .36)
	_check("dash: the body leans into it (%.2f)" % most[1], most[1] > .2)
	_check("dash: soot on the ground behind it", th._marks.any(func(d): return d.visible and d.size.z > 1.5))
	await _frames(2)
	# Refused: it coughs, and nothing else happens.
	var wait := p.dash_cd
	had = p.battery
	await _tap("dash")
	_check("dash: a press during the cooldown only coughs", th.heat > 0 and th._jets.all(func(j): return j.puff.emitting) and p._dash_t <= 0 and p.dash_cd < wait and absf(had - p.battery) < .3)
	await _until(func(): return p.cam.cam.fov - fov < .3, 2)
	_check("dash: the view opens by 9 degrees and closes again (%.1f)" % most[0], most[0] > 7.5 and most[0] < 9.6 and p.cam.cam.fov - fov < .3)
	_check("dash: then the thrusters are out", th.heat == 0 and not th._light.visible and th._jets.all(func(j): return not j.cone.visible and not j.embers.emitting))
	get_tree().process_frame.disconnect(see)
	var moved := [off[0] - (t.center(pair[0]).x - stand.x), t.center(pair[1]).x - stand.x - off[1]]
	_check("dash: light trash scatters to both sides (%.1f m, %.1f m)" % moved, moved[0] > .3 and moved[1] > .3)
	await _until(func(): return p.dash_cd == 0, 3)
	p.battery = 2.5
	await _tap("dash")
	_check("dash: an empty battery coughs too", th.heat > 0 and p._dash_t <= 0 and p.dash_cd == 0)
	for i in pair:
		t._remove(i)
	p.battery = Game.stat.battery
	Game.stat.dash = dash
	Game.stat.magnet = magnet


## A shutdown is shown: slump, cable, a slide on its back, black, and a drop onto the plate. It costs and takes what it always did.
func _winch() -> void:
	var p: Player = main.player
	var w: CityWorld = main.world
	Game.record(w.key).first_rescue_0 = true
	var wi := p.winch
	var third := p.cam.third
	for first in [false, true]:
		var who := "winch, first person" if first else "winch"
		p.cam.third = not first
		p.cam.blend = 0.0 if first else 1.0
		p.cam.dist = 4.6
		p.spawn_at(Vector3(24, 0, -10), deg_to_rad(20))
		await _frames(10)
		# The previous shutdown dropped scrap here. Start with no pickups in flight.
		await _until(func(): return w.scrap.coming(p) == 0, 3)
		p.hopper = PackedFloat32Array([4, 0, 0, 0, 0])
		p.carried = 4
		p.recovery = null
		p.mouse_moved = true
		p.tick_uptime(1)
		var before := Game.uptime[0]
		Input.action_press(p.seat.act("pin"))
		p.tick_uptime(60)
		p.tick_uptime(1)
		Input.action_release(p.seat.act("pin"))
		_check("uptime: idle time stops counting", is_equal_approx(Game.uptime[0], before + Player.AFK_AFTER - 1))
		Game.advance_uptime(0, 3600)
		# A last pickup arrives just as the magnet loses power.
		p.shutdown_started.connect(func():
			var piece := w.scrap.spawn(p.collect_point(), Vector3.ZERO, 1, 1)
			_check("%s: a loose pickup is available" % who, piece >= 0)
			if piece >= 0:
				w.scrap.pull_to(piece, p)
		, CONNECT_ONE_SHOT)
		p.battery = 0
		await _until(func(): return p.dead, 3)
		_check("uptime: shutdown keeps earned time", Game.uptime[0] >= before + 3600 and Game.best_uptime[0] >= Game.uptime[0])
		var begun := Engine.get_physics_frames()
		var from := p.position
		_check("%s: half the load stays behind" % who, is_equal_approx(p.carried, 2) and p.recovery != null)
		await _until(func(): return wi.t >= .5, 3)
		_check("%s: no pickup enters the unpowered hopper" % who, p.hopper[1] == 0 and is_equal_approx(p.carried, 2))
		_check("%s: it slumps before the cable comes, and the screen stays clear" % who, p.rig._slump > .7 and not wi._cable.visible and main.hud._fade < .01 and p.position.distance_to(from) < .3)
		await _until(func(): return wi.t >= 1.6, 3)
		var foot: Vector3 = p.rig.parts["Foot" + Winch.FOOT].global_position
		_check("%s: the cable holds its foot" % who, wi._cable.visible and wi._cable.multimesh.visible_instance_count > 0 and wi._hook.global_position.distance_to(foot) < .3)
		_check("%s: it lies on its back" % who, (-p.rig.global_basis.z).normalized().y > .6 and p.rig.global_basis.y.normalized().dot(wi.dir) < -.6)
		var lens := p.cam.cam
		var at := p.position - wi.dir + Vector3.UP * .5
		_check("%s: the camera shows it" % who, wi.away and not p.rig.fp and lens.is_position_in_frustum(at))
		await _until(func(): return main.hud._fade == 1, 3)
		var slid := Vector2(p.position.x - from.x, p.position.z - from.z)
		_check("%s: the slide is 4 to 6 m long (%.1f), towards home" % [who, slid.length()], slid.length() > 4 and slid.length() < 6 and
			slid.normalized().dot(Vector2(w.dropoff.position.x - from.x, w.dropoff.position.z - from.z).normalized()) > .1)
		await _until(func(): return not p.dead, 3)
		var took := float(Engine.get_physics_frames() - begun) / Engine.physics_ticks_per_second
		_check("%s: drops onto the plate with half a battery after 3.2 s (%.2f)" % [who, took], absf(took - 3.2) < .4 and p.position.y > p.base_spot().y + .5 and absf(p.battery - Game.stat.battery * .5) < 3)
		await _until(func(): return not p._air, 2)
		_check("%s: and everything is as before" % who, not p._air and p.position.distance_to(p.base_spot()) < 1 and not wi.on and not wi.away and not wi._cable.visible)
		await _until(func(): return main.hud._fade == 0 and p.rig._slump == 0 and p.rig.fp == first, 3)
		_check("%s: the view is back" % who, main.hud._fade == 0 and p.rig.global_basis.y.y > .9 and p.rig.fp == first)
	p.cam.third = third
	p.cam.blend = 1.0 if third else 0.0
	# Wherever it happens, the robot is not dragged through a wall or into water.
	var bad := 0
	var shut := 0
	for z in w.def.zones:
		for k in 8:
			var q := Vector2(z.pos.x, z.pos.y) + Vector2.from_angle(k * TAU / 8) * 9
			if w.is_water(q.x, q.y):
				continue
			p.spawn_at(Vector3(q.x, 0, q.y), 0)
			wi._from = p.position
			wi._plan()
			if wi.length < Winch.ENOUGH:
				shut += 1
			for i in int(wi.length / Winch.STEP):
				var a := p.position + wi.dir * i * Winch.STEP
				var b := a + wi.dir * Winch.STEP
				a.y = wi._ground(i * Winch.STEP) + .8
				b.y = wi._ground((i + 1) * Winch.STEP) + .8
				if wi._wall(a, b) or w.is_water(b.x, b.z):
					bad += 1
	_check("winch: no slide goes through a wall or into water, and few are short (%d)" % shut, bad == 0 and shut < 12)
	p.hopper.fill(0)
	p.carried = 0
	p.battery = Game.stat.battery
	p.spawn_at(p.base_spot(), 0)
	await _frames(3)


## Punch in the air: when it dives, what it hits, and what it must not do.
func _dive() -> void:
	var p: Player = main.player
	var t: TrashField = main.world.trash
	if p.flight:
		p.flight.skip()
		await _until(func(): return p.flight == null, 3)
	# Open ground away from the Reclaimer: beside it a robot with scrap in the hopper unloads, and then punch belongs to the press.
	var stand: Vector3 = main.world.def.spawn
	for i in t.count:
		if t.alive[i] and t.pos[i].distance_to(stand) < 6:
			t._remove(i)
	p.spawn_at(stand, 0)
	await _frames(20)
	stand = p.position
	var item := -1
	for i in t.count:
		if t.alive[i] and not t.hid[i] and not t.slab[i] and not t.wreck.has(i) and not t.moving[i] and Data.trash[t.type[i]].tier == 4:
			item = i
			break
	t.bodies.free_body(item)      # or the first blow sends it rolling
	t.place(item, Transform3D(Basis(t.rot[item]), p.position + Vector3(0, .8, -t.rad[item] - 1.0)))
	t.hp0[item] *= 100.0
	t.hp[item] = t.hp0[item]
	Game.stat.battery = 1000.0      # none of this is about running dry
	p.battery = 1000.0
	await _jumps(p)
	var dived := [0]
	var ticks := [0, 0]      # physics steps: all of them, and those spent on the fist. Game time, whatever the frame rate
	var see := func():
		dived[0] += int(p.dive.flying())
		ticks[0] += 1
		ticks[1] += int(p.dive.state == Dive.REST)
	get_tree().physics_frame.connect(see)
	var jump := func():
		p.spawn_at(stand, 0)
		await get_tree().create_timer(.5).timeout
		dived[0] = 0
		p.combo = 0
		t.hp[item] = t.hp0[item]
	var hold := func(on: bool):
		if on:
			Input.action_press("punch")
		else:
			Input.action_release("punch")
	await jump.call()
	hold.call(true)
	await _frames(5)
	await _tap("jump")
	await _until(func(): return not p._air, 3)
	hold.call(false)
	_check("dive: punch held through a jump keeps punching", dived[0] == 0)
	await jump.call()
	_check("dive: the test robot is not at the press", not p.unloader.owns_punch() and p.unloader.spot() == Vector3.INF)
	await _tap("jump")
	await _tap("punch")
	ticks[1] = 0
	await _until(func(): return p.dive.state == Dive.REST, 3)
	var low := t.hp0[item] - t.hp[item]
	var blow: float = p._damage_now() * t.item_mult(item)      # of a punch, a little high because the dive built up combo
	_check("dive: a fresh press in a jump hits what it lands on, harder than a punch (x%.2f)" % (low / blow), dived[0] > 3 and low > blow * 1.2)
	Game.stat.dash = 1
	p.dash_cd = 0
	var slipped := false
	while p.dive.state == Dive.REST:      # hammer both buttons until HOD-7 is up
		for a in ["jump", "dash"]:
			Input.action_press(a)
		await get_tree().process_frame
		for a in ["jump", "dash"]:
			Input.action_release(a)
		slipped = slipped or p.dive.state == Dive.REST and (p._air or p.dash_cd > 0)
		await get_tree().process_frame
	_check("dive: no jump or dash out of the landing (%d steps)" % ticks[1], not slipped and ticks[1] >= int(Dive.CROUCH * 60) - 1)
	await _until(func(): return not p._air and p.dash_cd == 0, 4)
	await _until(func(): return p.dive.state == Dive.NONE, 2)
	await _tap("jump")
	_check("dive: and then HOD-7 can jump again", p._air)
	# Dives in a row, played as fast as the game allows, against slams in a row: .8 s to charge and .55 s before the next one.
	var slams: float = Data.BASE.slam_power / (.8 + .55)
	for way in ["alone", "with a punch cut short", "with a whole punch"]:
		await jump.call()
		ticks[0] = 0
		while ticks[0] < 300:
			var a := ""
			if p.dive.state == Dive.NONE and not p._air:
				a = "jump" if way == "alone" or p._punch_hit >= 0 else "punch"
			elif p.dive.state == Dive.NONE and (way != "with a whole punch" or p._punch_hit < 0):
				a = "punch"
			if a != "":
				Input.action_press(a)
			await get_tree().process_frame
			if a != "":
				Input.action_release(a)
				await get_tree().process_frame
		var rate: float = (t.hp0[item] - t.hp[item]) / (ticks[0] / 60.0) / (p._damage_now() * t.item_mult(item))
		_check("dive: dives in a row %s stay below slams in a row (%.1f, slam %.1f)" % [way, rate, slams], rate > 1.5 and rate < slams)
	p.spawn_at(stand, 0)
	p._air = true
	p.dive.jumped = true
	var had := p.battery
	var paid: bool = p.dive.start() and is_equal_approx(had - p.battery, Data.DIVE_COST * Game.stat.drain)
	p.dive.stop()
	p.battery = .5
	p.dive.jumped = true
	_check("dive: costs battery, and needs it", paid and not p.dive.start())
	p.battery = 1000.0
	# Stepping off something low is not a fall, and a held punch never dives.
	for q in [[.9, false], [4.0, true], [4.0, false]]:
		await jump.call()
		if q[1]:
			hold.call(true)
			await _frames(5)
		p.position.y += q[0]
		p._air = true
		p.dive.top = p.position.y
		await _until(func(): return p.dive.top - p.position.y > minf(q[0] * .5, 1.1), 3)
		if not q[1]:
			await _tap("punch")
		await _until(func(): return not p._air, 6)
		hold.call(false)
		var dealt := t.hp0[item] - t.hp[item]
		if q[0] < 1:
			_check("dive: not after a small step down", dived[0] == 0)
		elif q[1]:
			_check("dive: not when punch is held over an edge", dived[0] == 0)
		else:
			_check("dive: a higher fall hits harder (%.1f, was %.1f)" % [dealt, low], dived[0] > 0 and dealt > low * 1.1)
	var wide: float = maxf(Data.DIVE_RADIUS, Data.BASE.splash + Data.SKILLS.d_splash[3] * Data.SKILLS.d_splash[8].splash[1])
	_check("dive: at most half of a full Ground Slam, on a smaller area than any slam", Dive.strength(50.0) <= Data.BASE.slam_power * .5 and wide < Data.BASE.slam_radius * (.55 + .45 * .22))
	# With something in the hands punch throws it, also in the air.
	await jump.call()
	for i in t.count:
		if i != item and p.carry.can_lift(i) and not t.hid[i] and not Data.trash[t.type[i]].has("volatile"):
			p.carry.lift(i)
			break
	_check("dive: the test robot holds something", p.carry.holding())
	await _until(func(): return p.carry.lifted() >= 1, 2)
	await _tap("jump")
	await _tap("punch")
	await _until(func(): return not p._air, 3)
	_check("dive: not with something in the hands: punch throws it", dived[0] == 0 and not p.carry.holding())
	await _until(func(): return p._punch_cd <= 0, 2)
	await jump.call()
	await _tap("jump")
	Input.action_press("punch")
	await _until(func(): return p.dive.flying(), 2)
	hold.call(false)
	p.spawn_at(stand, 0)
	_check("dive: a trip elsewhere ends it", not p.dive.flying())
	ticks[0] = 0
	await _until(func(): return ticks[0] > 40, 5)
	_check("dive: and nothing is hit", t.hp[item] == t.hp0[item])
	await jump.call()
	t.hp[item] = .1
	p.impact._since_stop = INF
	await _tap("jump")
	await _tap("punch")
	await _until(func(): return not t.alive[item], 3)
	_check("dive: breaking something heavy has weight", not t.alive[item] and p.impact._since_stop < 1.0)
	get_tree().physics_frame.disconnect(see)
	# Take its scrap away again: the players of the co-op round start here and would pick it up.
	var scrap: ScrapSim = main.world.scrap
	var clean := func() -> bool:      # every frame, before it can gather into a bundle
		for i in scrap.MAX:
			if scrap.state[i] in [1, 2] and scrap.p[i].distance_to(stand) < 15:
				scrap.remove(i)
		return main.world.shards._live.is_empty() and scrap.coming(p) == 0
	await _until(clean, 8)
	await _frames(5)
	clean.call()
	p.hopper.fill(0)
	p.carried = 0
	Game.recompute()
	p.battery = Game.stat.battery


## Hold survey on a wreck: breakers and pickers come running, stay for a while, and go back to their own work.
func _rally(p: Player) -> void:
	var w: CityWorld = main.world
	var t := w.trash
	var r := w.rally
	var stat := Game.stat.duplicate()
	var third: bool = p.cam.third
	var denied := []
	var hear := func(why: String): denied.append(why)
	p.denied.connect(hear)
	var goal := -1
	var stand := Vector3.ZERO
	p.cam.third = false
	p.cam.blend = 0
	var aim := func(i: int) -> void:
		var to := t.center(i) - p.cam.cam.global_position
		p.cam.yaw = atan2(-to.x, -to.z)
		p.cam.pitch = atan2(to.y, Vector2(to.x, to.z).length())
	var finder := WayFinder.new(w)
	for i in t.count:      # a wreck in plain view, out of reach of a punch
		if goal >= 0:
			break
		if not t.alive[i] or t.hid[i] or t.slab[i] or t.wreck.has(i) or Data.trash[t.type[i]].tier < 4 or Data.trash[t.type[i]].has("volatile"):
			continue
		for q in 8:
			var from := t.pos[i] + Vector3.FORWARD.rotated(Vector3.UP, q * TAU / 8) * (t.rad[i] + 12.0)
			from.y = t.floor_height(from.x, from.z)
			var eye := from + Vector3(0, 1.6, 0)
			var back := from + (from - t.pos[i]).normalized() * 6.0      # where the bots will wait
			# An open place: what lies close by would push the robot aside, or hang between it and the sky.
			if w.is_water(from.x, from.z) or w.is_water(back.x, back.z) or not w.def.bounds.grow(-10).has_point(Vector2(back.x, back.z)) or not t.near(from, 3.5).is_empty() or absf(from.y - t.pos[i].y) >= 1.0 or Rally.pick(w, eye, eye.direction_to(t.center(i)), 30) != i:
				continue
			# The robot has grown with its upgrades, so what counts is the view from its own eyes.
			p.battery = Game.stat.battery
			p.spawn_at(from, 0)
			for k in 40:
				aim.call(i)
				await _frames(1)
			if not t.alive[i] or Vector2(p.position.x - from.x, p.position.z - from.z).length() > .1 or Rally.pick(w, p.cam.aim_from(), p.cam.aim_dir(), 40) != i:
				continue
			var mid := t.center(i)
			finder.find_all(t, [back, mid + (from - t.pos[i]).normalized() * (Rally.AREA + 6.0)] as Array[Vector3], mid)      # the pickers start further out
			await _until(func(): return not finder.busy(), 5)
			if finder.busy() or finder.ways.any(func(way): return way.is_empty() or way.size() * WayFinder.STEP > 40):      # walled in
				continue
			goal = i
			stand = from
			break
	finder.finish()
	_check("rally: finds a wreck far out of reach of a punch", goal >= 0)
	if goal < 0:
		return
	var eyes := stand + Vector3(0, 1.6, 0)
	_check("rally: not beyond its range, and never the sky", Rally.pick(w, eyes, eyes.direction_to(t.center(goal)), 4) != goal and Rally.pick(w, eyes, Vector3.UP, 60) == -1)
	p.battery = Game.stat.battery
	var hold := func(s: float) -> void:
		for on in [false, true]:
			_hold_button(JOY_BUTTON_LEFT_SHOULDER, on)
			var from := Time.get_ticks_msec()
			while Time.get_ticks_msec() - from < (s * 1000 if on else 100.0):
				aim.call(goal)
				await _frames(1)
		_hold_button(JOY_BUTTON_LEFT_SHOULDER, false)
		await _frames(3)
	for k in ["breakers", "pickers"]:
		Game.stat[k] = 0.0
	Game.stats_changed.emit()
	await hold.call(.8)
	_check("rally: without bots it names the upgrade", not r.on() and denied.size() == 1 and "Picker" in denied[0])
	for k in ["breakers", "pickers"]:
		Game.stat[k] = 3.0
	Game.stat.scan = 40.0
	Game.stats_changed.emit()
	var crew: Array = main.bots.bots.filter(func(b): return b.kind in ["breaker", "picker"])
	var bin: float = Game.stat.bot_bin
	Game.stat.bot_bin = 1e6      # a picker that fills its bin before the call would go home first
	for b in crew:      # some way off, busy with their own things
		b.position = stand + (stand - t.pos[goal]).normalized() * 6.0
		b.amount = 0
		b.load_.fill(0)
		b.state = "seek"
	t._marked.clear()
	p.scan_cd = 0
	await hold.call(.2)
	_check("rally: a short press is only the survey pulse", not r.on() and p.scan_cd > 0 and not t._marked.is_empty())
	_check("the survey points to a marked item", t._marked.has(p.scan_item))
	p.scan_left = .01
	await _frames(3)
	_check("the pointer expires independently of the shared glow", p.scan_item == -1 and not t._marked.is_empty())
	# Count each breaker's own direct hit. A bot can be repositioning between
	# swings at the ten-second mark, and splash damage alone proves too little.
	var hits := {}
	var record := func(target: int, bot: BotManager.Bot):
		if r.on() and target == goal and bot._stuck == 0:
			hits[bot.index] = true
	for bot in crew:
		if bot.kind == "breaker":
			bot.struck.connect(record.bind(bot))
	await hold.call(.8)
	_check("rally: holding calls every breaker and picker to the wreck (%s)" % Data.trash[t.type[goal]].name, r.on() and r.item == goal and crew.size() == 6 and
		crew.all(func(b): return b._rush >= Rally.RUSH) and denied.size() == 1)
	t.hp[goal] = 1e5      # it must outlast this check
	await _until(func(): return crew.all(func(b): return b._rush == 0), 12)
	# The first ones there may already be after scrap that lies around it.
	_check("rally: they run there (%.1f s left)" % r.left, r.left > Rally.TIME - 9 and crew.all(func(b): return b._rush == 0 and b.position.distance_to(r.at) < r.size + Rally.AREA + 4))
	Game.stat.bot_bin = bin
	var breakers := crew.filter(func(b): return b.kind == "breaker")
	var pickers := crew.filter(func(b): return b.kind == "picker")
	await _until(func(): return r.left < Rally.TIME - 10, 10)
	for bot in breakers:
		bot.struck.disconnect(record.bind(bot))
	_check("rally: all breakers hit the wreck (%d of %d, %.1f damage)" % [hits.size(), breakers.size(), 1e5 - t.hp[goal]],
		breakers.size() == 3 and breakers.all(func(b): return b.item == goal and hits.has(b.index)) and t.hp[goal] < 1e5)
	var close := INF
	for a in breakers:
		for b in breakers:
			if a != b:
				close = minf(close, a.position.distance_to(b.position))
	_check("rally: they do not stand inside each other (%.1f m)" % close, close > .7)
	r.left = .01
	await _until(func(): return breakers.all(func(b): return b.item >= 0 and b.item != goal), 5)
	_check("rally: when it ends, the breakers leave the wreck for their own work", not r.on() and t.alive[goal] and breakers.all(func(b): return b.item != goal and not b._sent))
	# Pickers a little outside the place, on top of other scrap: they must leave that and take what lies at the wreck.
	var out := (stand - t.pos[goal]).normalized()
	var aside := r.at + out * (Rally.AREA + 6.0)
	for b in pickers:
		b.position = aside
		b.amount = 0
		b.load_.fill(0)
		b.state = "seek"
		b._rush = 0
	r.start(t, goal)
	for b in pickers:
		b._rush = 0      # as if they had been there: only the choice of scrap counts
	var baits := []
	for q in 3:
		baits.append(w.bundles._make(aside + out * q * 5.0))
		baits[-1].collect(2, 50.0)
	var prize := w.bundles._make(r.at + out * (t.rad[goal] + 1.0))
	prize.collect(2, 500.0)
	var after := func(b) -> Vector3:
		return b.stash.position if is_instance_valid(b.stash) else (w.scrap.p[b.item] if b.item >= 0 else Vector3.INF)
	await _until(func(): return pickers.all(func(b): return after.call(b).is_finite()), 5)
	_check("rally: the pickers go for the scrap at the place, not for what they stand on", r.on() and pickers.all(func(b):
		return after.call(b).distance_to(r.at) < Rally.AREA + 1 and b.position.distance_to(aside) < 8) and baits.all(func(b): return b.total >= 50.0))
	r.start(t, goal)      # now they run
	var bins := func() -> float: return pickers.reduce(func(n, b): return n + b.amount, 0.0)
	await _until(func(): return bins.call() > 1, 12)
	_check("rally: and fill their bins there (%.1f units)" % bins.call(), r.on() and bins.call() > 1)
	pickers[0].amount = Game.stat.bot_bin
	pickers[0].load_[2] = Game.stat.bot_bin
	pickers[1].amount = 0
	r.start(t, goal)
	_check("rally: a picker with a full bin goes home first, without an answer", pickers[0]._reply < 0 and pickers[0]._rush > 0 and pickers[1]._reply >= 0)
	p.scan_item = goal
	p.scan_left = Survey.SHOW
	t.damage(goal, 1e10, t.pos[goal] + Vector3(1, 0, 0))
	await _frames(2)
	_check("breaking the survey target clears the pointer", p.scan_item == -1)
	await _until(func(): return breakers.all(func(b): return b.item >= 0 and b.item != goal), 5)
	_check("rally: then they clear what lies around it", r.on() and r.item == -1 and breakers.all(func(b): return b.item >= 0 and t.pos[b.item].distance_to(r.at) < Rally.AREA + 6))
	var far := 0.0      # from the Drop-off machine and from the middle of each district, past walls and piles
	var late := 0
	for from: Vector3 in [w.dropoff.tray(0)] + w.def.zones.map(func(z): return Vector3(z.pos.x, 0, z.pos.y)):
		r.at = t.pos[goal]
		r.left = Rally.TIME
		for b in crew:
			b.position = from + Vector3(b.index * 1.5 - 1.5, 0, 0 if b.kind == "picker" else 2)
			b.amount = Game.stat.bot_bin if b == pickers[0] and far == 0 else 0.0      # one brings its load home first
			far = maxf(far, b.position.distance_to(r.at))
		r.called.emit()
		# The rally expires on game time. A slow headless worker may run
		# fewer than 60 physics ticks per wall second during a collapse.
		var deadline := get_tree().create_timer(17, false, true)
		while deadline.time_left > 0 and crew.any(func(b): return b._rush > 0):
			await get_tree().physics_frame
		for b in crew.filter(func(q): return q._rush > 0 or q.position.distance_to(r.at) > r.size + Rally.AREA + 4):
			late += 1
			print("late: %s from %s is at %s" % [b.kind, from.round(), b.position.round()])
	# The piles lie differently in each run, and about one bot in fifty gets stuck on them. Without a way around them 14 of 36 are late.
	_check("rally: bots from all over the city get there in time (%d m, %d late)" % [far, late], far > 60 and late <= 2)
	Game.stat.breakers = 0.0
	Game.stat.pickers = 0.0
	await _frames(3)
	_check("rally: ends without bots", not r.on())
	Game.stat.breakers = 3.0
	get_tree().paused = true
	_hold_button(JOY_BUTTON_LEFT_SHOULDER, true)      # down while a menu closes
	await _frames(3)
	get_tree().paused = false
	await get_tree().create_timer(.8).timeout
	_hold_button(JOY_BUTTON_LEFT_SHOULDER, false)
	await _frames(3)
	_check("rally: a button held since a menu calls nobody", not r.on())
	p.denied.disconnect(hear)
	Game.stat = stat
	Game.stats_changed.emit()
	p.cam.third = third
	p.cam.blend = 1.0 if third else 0.0


## Helpers stay out of the line between lens and robot, and carry as much as before.
func _clear_lens(p: Player) -> void:
	var bots: BotManager = main.bots
	var lens := bots.lens
	var third: bool = p.cam.third
	var had := [p.hopper.duplicate(), p.carried, p.position, p.cam.yaw]
	# An open place far from the base. Nearby, a trip is so short that the way to the waiting place counts for much more than 5%.
	# Old Town at (-20, -54.6) has a 21.8 m roof above the hopper.
	p.spawn_at(Vector3(-20, 0, -61), 0)
	var pad := p.position + Vector3.UP * 5
	var roof := Vector3(-20, 5, -54.6)
	_check("lens: rotors cannot descend through Old Town", not Travel.new().clear_path(p.world, roof + Vector3.UP * 25, roof, 2.1, RID(), true))
	_check("lens: the pickup has an open approach", Travel.new().clear_path(p.world, pad + Vector3.UP * 25, pad, 2.1, RID(), true))
	p.cam.third = true
	p.cam.tight = false
	p.cam.blend = 1.0
	await _frames(30)
	var add := func(kind: String, n: int) -> BotManager.Bot:
		bots._add(kind, n)
		var b: BotManager.Bot = bots.bots[-1]
		b.set_physics_process(false)      # stepped by hand
		b.rebuild(3, false)
		return b
	var crew: Array = range(4).map(func(n): return add.call("hauler", n))
	var inside := func(b) -> bool: return lens.depth(p, b.middle(), b._radius, b.kind != "hauler") > 0
	# All around the player, looking level and down. They get 6 s to move after each turn.
	var blocked := 0
	var seen := 0
	p.carried = 0
	for look in 8:
		p.battery = Game.stat.battery
		p.cam.yaw = look * TAU / 8
		p.cam.pitch = -.12 if look % 2 else -.7
		await _frames(4)
		for step in 540:
			for b in crew:
				b._physics_process(1 / 30.0)
				if step >= 180:
					seen += 1
					blocked += int(inside.call(b))
	_check("lens: waiting haulers stay out of the shot (%d of %d)" % [blocked, seen], ClearLens.watches(p) and seen > 0 and blocked == 0)
	# Away from the Reclaimer with a full hopper. An overridden camera has no zone, so that is how haulers fly without all this.
	p.cam.pitch = -.12
	await _frames(4)
	# Timed over whole trips: in a fixed time, one that is almost done would count for nothing.
	var secs := []
	var done := true
	for free in [true, false]:
		p.cam.override = free
		var steps := 0
		for b in crew:
			b._t = 0
			b.state = "seek"
			b._vel = 0
			b.position = p.position + Vector3(0, 6, 0)
			var left := 8
			for step in 18000:
				p.carried = p.capacity()
				p.hopper.fill(0)
				p.hopper[0] = p.carried
				var was: String = b.state
				b._physics_process(1 / 30.0)
				b.load_.fill(0)      # nothing gets paid
				b.amount = 0
				steps += 1
				left -= int(was == "home" and b.state == "seek")
				if left == 0:
					break
			if left:
				print("Hauler ", b.index, " missed ", left, " trips in ", b.state, " at ", b.position, " heading for ", b.home(), " or ", p.rig.hopper_pos())
			done = done and left == 0
		secs.append(steps / 30.0 / (8 * crew.size()))
	p.cam.override = false
	_check("lens: haulers deliver as often as without a camera in the way (%.1f and %.1f s a trip)" % [secs[1], secs[0]], done and not p.near_base and absf(secs[1] - secs[0]) <= secs[0] * .05)
	# A robot on the ground that has to cross the line of sight, and one that cannot leave.
	await _frames(4)
	var b: BotManager.Bot = add.call("breaker", 0)
	var eye := p.cam.cam.global_position
	var right := p.cam.cam.global_basis.x
	var under := Vector3(eye.x, p.position.y, eye.z)
	b.position = under + right * .3
	var went: float = lens.steer(-right, b.middle(), b._radius, true).dot(-right)
	var out: float = lens.steer(right, b.middle(), b._radius, true).dot(right)
	var back := p.cam.cam.global_basis.z
	_check("lens: a robot on the ground turns aside and still gets closer to its goal", went > 0 and out > .99 and lens.steer(-back, b.middle(), b._radius, true).dot(right) > .3
		and lens.steer(-back, under + right * 8, b._radius, true) == -back)
	b._fade(.2)
	var early := b._ghost
	for q in 4:
		b._fade(.1)
	var mat: Material = b._meshes[0].material_override
	_check("lens: after 0.3 s in the way it fades to 25%", early == Vector2.ZERO and is_equal_approx(b._ghost.x, .75) and b._ghost.y == 0 and mat == BotManager.Bot.faded_material())
	b.position = under + right * 8
	for q in 10:
		b._fade(.1)
	_check("lens: and comes back once it is out", b._ghost == Vector2.ZERO and b._meshes[0].material_override != mat)
	# At work it goes around its item, never away from it.
	var item := under + right * 2.0
	b.position = under + back.slide(Vector3.UP).normalized() * .5
	_check("lens: at work it walks around its item", absf(lens.swing(b.middle(), item, b._radius)) > 0 and lens.swing(under + right * 9, item, b._radius) == 0)
	for q in crew + [b]:
		bots.bots.erase(q)
		q.queue_free()
	p.hopper = had[0]
	p.carried = had[1]
	p.spawn_at(had[2], had[3])
	p.battery = Game.stat.battery
	p.cam.third = third
	p.cam.blend = 1.0 if third else 0.0
	await _frames(2)


## The robots celebrate the district that has just come back, and go on with their work after that.
func _crew_cheers(p: Player) -> void:
	var w: CityWorld = main.world
	var bots: BotManager = main.bots
	var kinds := ["picker", "breaker", "hauler", "sower"]
	var crew: Array[BotManager.Bot] = []
	for i in 5:      # one of each kind near the player, and one too far away
		bots._add(kinds[i % 4], i)
		var b: BotManager.Bot = bots.bots[-1]
		b.set_physics_process(false)      # stepped by hand
		b.rebuild(3, false)
		b.position = p.position + Vector3(3.0 + i * 3, 0, 0)
		b.position.y = w.trash.floor_height(b.position.x, b.position.z) + (4.0 if b.kind == "hauler" else 0.0)
		crew.append(b)
	var far: BotManager.Bot = crew.pop_back()
	far.position = p.position + Vector3(Cheer.NEAR + 5, 0, 0)
	p.battery = Game.stat.battery
	if p.flight:      # the one of the restoration may still run, or be over with its party
		p.flight.skip()
		await _until(func(): return p.flight == null, 3)
	for b in bots.bots:
		b.stop_cheer()
	main._fly_over(w.key, 0)
	bots._celebrate(w.key, 0)
	await _frames(5)
	_check("cheer: waits for the camera to come back", p.flight != null and bots._party == Cheer.FULL and bots.bots.all(func(b): return b.cheer == null))
	await _until(func(): return p.flight == null or p.flight.can_skip(), 3)
	if p.flight:
		p.flight.skip()
	await _until(func(): return p.flight == null, 3)
	await _frames(3)
	_check("cheer: then robots within 40 m join in, and no others", bots._party == 0 and crew.all(func(b): return b.cheer != null and b.cheer.seconds == Cheer.FULL) and far.cheer == null)
	for b in bots.bots:
		b.stop_cheer()

	# Each kind on its own, in the middle of its work.
	for time: float in [Cheer.FULL, Cheer.SHORT]:
		_check("cheer: all four take part", Cheer.party(w, crew, time) == 4)
		var waits := crew.map(func(b): return b.cheer._wait)
		var notes := crew.map(func(b): return b.cheer._note)
		_check("cheer: one after the other, the closest first, each with its own note", waits[0] == 0 and waits[1] > 0 and waits[2] > waits[1] and waits[3] > waits[2] and
			waits[3] <= Cheer.SPREAD * time / Cheer.FULL + .001 and notes == [0, 1, 2, 3])
		for b in crew:
			b.cheer._wait = 0
			b.item = 7
			b.state = "home" if b.kind == "hauler" else "seek"
			b.amount = 1.5
			var at := b.position
			var arm: float = b._parts.Arm.rotation.x if b.kind == "breaker" else 0.0
			var high := 0.0
			var turned := 0.0
			var raised := 0.0
			var steps := 0
			while b.cheer and steps < 200:
				b._physics_process(1 / 60.0)
				steps += 1
				high = maxf(high, b.cheer.off.y if b.cheer else 0.0)
				turned += b._model.basis.get_rotation_quaternion().get_angle()
				if b.kind == "breaker":
					raised = maxf(raised, b._parts.Arm.rotation.x)
			var moved := raised > 1.0 if b.kind == "breaker" else high > (.05 if b.kind == "sower" else .3)
			if b.kind in ["picker", "hauler"]:
				moved = moved and turned > 1
			_check("cheer: %s moves for %.1f s" % [b.kind, time], moved and absf(steps / 60.0 - time) < .05)
			_check("cheer: %s goes on where it stopped" % b.kind, Vector2(b.position.x, b.position.z).is_equal_approx(Vector2(at.x, at.z)) and b.item == 7 and b.amount == 1.5 and
				b.state == ("home" if b.kind == "hauler" else "seek") and b._model.transform.is_equal_approx(Transform3D.IDENTITY) and
				(b.kind != "breaker" or b._parts.Arm.rotation.x == arm))
	Cheer.party(w, crew, Cheer.FULL)
	var party: Cheer = crew[0].cheer
	_check("cheer: a milestone does not cut a big party short", Cheer.party(w, crew, Cheer.SHORT) == 0 and crew[0].cheer == party)
	crew[0]._physics_process(.3)
	crew[0].answer(0)
	_check("cheer: a call from the player ends it", crew[0].cheer == null and crew[0]._model.transform.is_equal_approx(Transform3D.IDENTITY))
	for b in bots.bots:
		b.stop_cheer()
	w.milestones.reached.emit()
	await _frames(2)
	_check("cheer: a milestone starts the short one", crew.all(func(b): return b.cheer != null and b.cheer.seconds == Cheer.SHORT))
	for b in crew + [far]:
		bots.bots.erase(b)
		b.queue_free()
	await _frames(2)


## The stations and machines, and that a mistake in them would be found.
func _compound_data() -> void:
	_check("compound: the catalogues are sound", Data.compound_problems(Data.sorters, Data.machines).is_empty())
	_check("compound: seven stations in order, six machines", Data.sorters.map(func(s): return s.id) == ["trommel", "magnet", "eddy", "optical", "arm", "pick", "residue"]
		and Data.machines.keys() == ["composter", "foundry", "shredder", "glass_furnace", "disassembler", "reclaimer"])
	var bad: Array = Data.sorters.duplicate(true)
	bad[0].gates[0].machine = "oven"
	bad[-1].gates.pop_back()
	_check("compound: the streams of each material add up to all of it", Data.MATERIALS.all(func(m): return is_equal_approx(1.0,
		Data.STREAMS.values().reduce(func(a, s): return a + (s.part if s.material == m else 0.0), 0.0))))
	_check("yard: the plan is sound, and every machine has a bay", Yard.problems(Data.yard, Data.sorters, Data.machines).is_empty() and Data.machines.keys().all(func(id): return id == "reclaimer" or Data.bay_of(id).machine == id))
	_check("yard: three bays are free", Data.yard.bays.filter(func(b): return b.machine == "").size() == 3)
	# A machine of the future: an entry, a gate at the station that takes nothing yet, and a free bay. Nothing moves for it.
	var plan: Dictionary = Data.yard.duplicate(true)
	var plant: Dictionary = Data.machines.duplicate(true)
	plant.greenhouse = {"id": "greenhouse", "cost": 5000}
	_check("yard: a machine without a bay is found", Yard.problems(plan, Data.sorters, plant) == ["greenhouse has no bay"])
	plan.bays.filter(func(b): return b.id == "west_4")[0].machine = "greenhouse"
	var stations: Array = Data.sorters.duplicate(true)
	stations[5].gates.append({"material": "organics", "stream": "seedlings", "capture": .6, "machine": "greenhouse"})
	_check("yard: a Greenhouse fits in a free bay, beside the free station", Yard.problems(plan, stations, plant).is_empty())
	plan.bays[0].machine = "greenhouse"
	plan.bays[2].z = plan.bays[0].z + 1
	plan.stations.arm = -9.0
	_check("yard: two bays for one machine, bays that overlap and a station out of order are found", Yard.problems(plan, stations, plant).size() >= 4)
	_check("compound: a gate to nowhere and scrap that stays on the belt are found", Data.compound_problems(bad, Data.machines).size() == 3)      # and nothing feeds the Composter


func _units(a: Array) -> float:
	return a.reduce(func(x, y): return x + y, 0.0)


## The scrap that the saved state of this city holds in bundles.
func _bundled() -> float:
	return Game.city_state().bundles.reduce(func(a, b): return a + _units(b.slice(2)), 0.0)


## No unit may get lost between the plate, the machines and the save, and the sorter may not change what scrap is worth.
func _compound() -> void:
	var playing := func(): return main.state == "play" and not main._busy
	var load_ := PackedFloat32Array([3.0, 5.5, 7.25, 2.0, 1.5])
	var worth := func(units: Array) -> float: return range(5).reduce(func(a, m): return a + units[m] * Game.unit_value(Data.MATERIALS[m], main.world.heal), 0.0)
	# Isolate base-price conservation from the Uptime payout tested above.
	Game.uptime.fill(0)
	var c := Compound.new()
	for m in 5:
		c.route(m, load_[m], main.world.heal)
	_check("compound: without machines all scrap goes to the Reclaimer", c.queue == load_ and is_equal_approx(c.queued, 19.25) and Data.lanes.keys().all(func(s): return c.gate(s) == Compound.MISSING))
	var had := Game.watts
	var pressed := 0.0
	var bales := []
	for i in 4000:
		pressed += c.press(1.0 / 60, main.world.heal)
		var b := c.bale()
		if not b.is_empty():
			bales.append(b)
	_check("compound: every unit is pressed (%.3f)" % pressed, absf(pressed - 19.25) < .01 and c.queued < .01)
	_check("compound: for exactly the plain price (%.3f W)" % (Game.watts - had), absf(Game.watts - had - worth.call(load_)) < .02)
	_check("compound: bales show the main material and carry all the Watts", bales.size() > 1 and bales[0].m == 2 and absf(bales.reduce(func(a, b): return a + b.watts, 0.0) - (Game.watts - had)) < .001)
	Game.watts = had
	# What the next steps build on: a machine takes its share until it is full, and the rest rides on.
	Game.compound = Game.clean_compound({"machines": {"foundry": {"buffer": {"steel": 100.0}}, "oven": {}}, "lanes": {"nonferrous": "machine"}})
	c = Compound.new()
	c.route(2, 10.0, main.world.heal)      # 8 steel, 60% caught, half of it kept. 2 non-ferrous, 60% caught, all kept
	var buffer: Dictionary = Game.compound.machines.foundry.buffer
	_check("compound: magnet and eddy current split the metals", is_equal_approx(buffer.steel, 102.4) and is_equal_approx(buffer.nonferrous, 1.2) and is_equal_approx(c.queued, 6.4) and c.gate("steel") == Compound.OPEN)
	Game.compound.lanes.steel = "burn"
	Game.compound.lanes.nonferrous = "burn"
	c.route(2, 10.0, main.world.heal)
	_check("compound: Burn sends all to the Reclaimer, machine or not", is_equal_approx(c.held("foundry"), 103.6) and is_equal_approx(c.queued, 16.4) and c.gate("steel") == Compound.SHUT and c.routed(0.0) == 0)
	Game.compound.lanes.steel = "machine"
	c.route(2, 100.0, main.world.heal)
	_check("compound: what a full machine cannot take goes to the Reclaimer", is_equal_approx(c.held("foundry"), 120) and is_equal_approx(c.queued, 100) and c.gate("steel") == Compound.FULL and c.gate("nonferrous") == Compound.SHUT)
	_check("compound: a machine that no longer exists is left out", Game.compound.machines.keys() == ["foundry"])
	Game.compound = Game.clean_compound({})
	_lanes(load_, worth)
	_composter()
	_machines()
	_chips()
	await _cores()

	# The line itself.
	var w: CityWorld = main.world
	var p: Player = main.player
	var line := w.sort_belt
	p.spawn_at(p.base_spot(), 0)
	p.hopper.fill(0)
	p.carried = 0
	await _until(func(): return line.running and w.compound.queued <= 0, 20)
	_check("sorter: few pieces, and no bodies", line.pieces.size() <= 80 and line.find_children("*", "CollisionObject3D", true, false).is_empty())
	_check("sorter: a gate at every station that takes something, open only to the Reclaimer", line.gates.map(func(g): return g.state) == [0, 0, 0, 0, 0, 0, 1])
	Game.stat.press = 0.0
	main.bots._add("picker", 9)
	var bot: BotManager.Bot = main.bots.bots[-1]
	bot.set_physics_process(false)
	bot.load_ = load_.duplicate()
	bot.amount = 19.25
	var queued := w.compound.queued
	bot._deliver(bot.home())
	_check("sorter: what a bot delivers comes in", absf(w.compound.queued - queued - 19.25) < .01)
	await _until(func(): return line.pieces.any(func(n): return n.visible), 3)
	_check("sorter: and rides on the belt", line.pieces.any(func(n): return n.visible))
	p.spawn_at(w.dropoff.position + Vector3(0, 0, -65), 0)
	await _until(func(): return not line.running, 3)
	var still: float = line._belt.uv1_offset.y
	w.press_add(0, 1.0)
	await _frames(10)
	_check("sorter: stands still while nobody is near, but counts", not line.running and line._belt.uv1_offset.y == still and _units(line._waiting.values()) == 0 and w.compound.queued > queued + 20)

	await _yard()
	await _belt_gates(line)
	await _composter_stands(line)
	await _machines_stand(line)
	await _machine_arrives(line)
	await _rack_calls(line)
	await _burn_blocks()
	await _watts_flow()
	await _compound_screen()
	Game.compound.lanes.steel = "burn"
	Game.compound.lanes.glass = "machine"
	var lanes: Dictionary = Game.compound.lanes.duplicate()

	# An autosave: nothing changes in the city, and the save holds everything.
	p.hopper = load_.duplicate()
	p.carried = 19.25
	bot.load_ = load_.duplicate()
	var loose := _loose()
	queued = w.compound.queued
	main.store(false)
	var others := 0.0
	for b in main.bots.bots:
		others += _units(b.load_)
	_check("autosave: the robot keeps its load", p.carried == 19.25 and p.hopper == load_ and w.compound.queued == queued)
	var before := Game.compound.duplicate(true)
	Game.compound = {}
	var known := _bundled()
	_check("autosave: the save has the load in a bundle (%.2f)" % known, absf(known - loose - 19.25 - others) < .1)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	Game.compound = Game.clean_compound(saved.compound)
	c = Compound.new()
	c.restore()
	_check("autosave: and the lane settings", Game.compound.lanes == lanes)
	_check("autosave: and what waits for the press", absf(c.queued - queued) < .01 and absf(_units(before.queue) - queued) < .01)
	Game.compound = before

	# Quitting to the title and travelling, with an armful in the air.
	for how in ["quit", "travel"]:
		w = main.world
		p = main.player
		Game.stat.press = 0.0
		main.bots._add("picker", 9)
		bot = main.bots.bots[-1]
		bot.set_physics_process(false)
		p.spawn_at(w.dropoff.to_global(Dropoff.PLATE), 0)
		p.battery = Game.stat.battery
		p.hopper = PackedFloat32Array([0, 0, p.capacity(), 0, 0])
		p.carried = p.capacity()
		for id in w.sort_belt.plants:
			Game.compound.machines[id] = _some_compost(Data.machines[id].accepts[0])
		Game.compound.lanes.organics = "machine"
		lanes.organics = "machine"
		Game.compound.lanes.nonferrous = "burn"      # or the Foundry takes its share of the armful
		lanes.nonferrous = "burn"
		w.press_add_all(load_)
		await _until(func(): return not p.unloader.flying.is_empty(), 8)
		_check("%s: an armful is in the air" % how, p.unloader.flying.size() == 1)
		p.blocks.take("composter")
		_check("%s: and a brick in the hands" % how, p.blocks.holding() and w.compound.on_rack("composter").size() == 1)
		bot.load_ = load_.duplicate()
		var stays := _loose() + p.carried + _units(p.unloader.in_hands())
		for b in main.bots.bots:
			stays += _units(b.load_)
		var pays := Array(w.compound.queue)
		for a in p.unloader.flying:
			for m in 5:
				pays[m] += a.units[m]
		var due: float = Game.watts + Game.recycling_value(w.compound._paid + worth.call(pays)) + (0 if p.streak.count == 0 else p.streak.worth())
		Game.chips = 17
		Game.salvage = 3.5
		Game.cores = 3
		Game.os = 2
		if how == "quit":
			main.to_title()      # both save before their first pause, so nothing can move in between
		else:
			main.menus.travel.emit(Game.city, Game.shift)
		_check("%s: the press pays all it holds (%.2f W, due %.2f)" % [how, Game.watts, due], absf(Game.watts - due) < .05)
		_check("%s: every load waits in the city (%.2f units, was %.2f)" % [how, _bundled(), stays], absf(_bundled() - stays) < .1)
		_check("%s: nothing is counted twice" % how, _units(Game.compound.queue) == 0 and Game.compound.owed == 0 and p.carried == 0)
		var plant: Dictionary = Game.compound.machines.composter.duplicate(true)
		_check("%s: the Composter took its share and keeps its bricks (%.2f units wait)" % [how, _units(plant.buffer.values())], _units(plant.buffer.values()) >= 8.79 and plant.load == 20 and plant.blocks.size() == 2)
		var plants: Dictionary = Game.compound.machines.duplicate(true)
		var watts := Game.watts
		await _until(func(): return not main._busy and main.state == ("title" if how == "quit" else "play") and main.player != null)
		if how == "quit":
			Game.new_game()
			_check("quit: the save has it too", Game.load_game() and absf(_bundled() - stays) < .1 and absf(Game.watts - watts) < 1)
			_check("quit: and the Composter as it was", _same_plant(Game.compound.machines.get("composter"), plant))
			_check("quit: and the other machines", plants.size() == 5 and plants.keys().all(func(id): return _same_plant(Game.compound.machines.get(id), plants[id])))
			main._drop_world()
			main.menus.play_continue.emit()
			await _until(playing)
		_check("%s: the lane settings stay" % how, Game.compound.lanes == lanes)
		_check("%s: and the Cores and the OS" % how, Game.cores == 3 and Game.os == 2)
		_check("%s: and the Chips" % how, Game.chips >= 17 and Game.salvage >= 3.5 and Game.chips * Data.CHIP_SALVAGE + Game.salvage < 18 * Data.CHIP_SALVAGE)
		var after: Dictionary = Game.compound.machines.composter
		_check("%s: the batch goes on where it was, and the bricks lie on the rack" % how, after.load == 20 and is_equal_approx(after.load_value, plant.load_value) and after.batch >= plant.batch - .001 and after.batch < 19
			and is_equal_approx(main.world.compound.stock("composter"), 27.5) and main.world.sort_belt.plants.composter.visible and _on_rack(main.world.sort_belt) == 2)
		var there: float = _loose() + main.player.carried + main.world.compound.queued
		for q in main.bots.bots:
			there += _units(q.load_)
		_check("%s: and it is there afterwards (%.2f)" % [how, there], absf(there - stays) < 1)

	# Closing the window. Far from where the robot starts, or it would pick the load up in one of the next tests.
	main.player.spawn_at(main.world.dropoff.position + Vector3(0, 0, -65), 0)
	main.player.hopper = load_.duplicate()
	main.player.carried = 19.25
	main.store(false)
	var stays := _bundled()
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check("closing the window: the load waits in the city", main.player.carried == 0 and absf(_bundled() - stays) < .1 and Game.compound.owed == 0)

	# A save from before the compound.
	main.store()
	var past: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	past.erase("compound")
	var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(past))
	file.close()
	Game.compound = {}
	_check("compound: an older save starts with an empty one", Game.load_game() and Game.compound == {"queue": [0.0, 0.0, 0.0, 0.0, 0.0], "owed": 0.0, "machines": {},
		"lanes": {"organics": "half", "steel": "half", "nonferrous": "half", "polymers": "half", "glass": "half", "ewaste": "half"}})
	for junk in [null, 5, {"queue": "x", "machines": []}, {"machines": {"foundry": 1}}, {"lanes": 3}, {"lanes": {"steel": 1, "glass": ["burn"], "gold": "burn"}}]:
		if Game.clean_compound(junk) != Game.compound:
			_check("compound: a broken entry %s loads as empty" % [junk], false)
	for junk in [{}, {"buffer": 3, "value": "x", "load": [], "load_value": null, "batch": {}, "blocks": 7}, {"buffer": [], "value": -5, "batch": -1, "blocks": ["x", null]}]:
		if Game.clean_compound({"machines": {"composter": junk}}).machines != {"composter": Game.new_machine()}:
			_check("composter: a broken entry %s loads as an empty machine" % [junk], false)


## The split of the metals, and what the settings of the lanes pay.
func _lanes(load_: PackedFloat32Array, worth: Callable) -> void:
	var exact := true
	for u in [1.0, .1, 1.0 / 3, 7.25, 19.37, 1e-6, 123456.789]:
		var parts := Compound.sort(2, u)
		exact = exact and parts.keys() == ["steel", "nonferrous"] and parts.steel + parts.nonferrous == u and is_equal_approx(parts.steel, u * .8)
	_check("compound: metals are 80% steel and 20% non-ferrous, to the last bit", exact)
	_check("compound: circuits are sorted as e-waste, the others stay whole", Compound.sort(4, 1.7) == {"ewaste": 1.7} and Compound.sort(0, 1.7) == {"organics": 1.7} and Compound.sort(1, 1.7) == {"polymers": 1.7} and Compound.sort(3, 1.7) == {"glass": 1.7})
	var due: float = worth.call(load_)
	var had := Game.watts
	var full := {"machines": {}}
	for id in Data.machines:
		if id != "reclaimer":
			full.machines[id] = {"buffer": {}}
	for built in [false, true]:
		var paid := {}
		for setting in Data.LANE_SHARE:
			Game.compound = Game.clean_compound(full if built else {})
			for s in Game.compound.lanes:
				Game.compound.lanes[s] = setting
			var c := Compound.new()
			var fed := {}
			c.fed.connect(func(s, u, _taken): fed[s] = fed.get(s, 0.0) + u)
			for m in 5:
				c.route(m, load_[m], main.world.heal)
			var kept: float = Game.compound.machines.keys().reduce(func(a, id): return a + c.held(id), 0.0)
			_check("compound: %s, machines %s: every unit is somewhere (%.4f burns, %.4f kept)" % [setting, built, c.queued, kept], absf(c.queued + kept - 19.25) < 1e-4 and absf(_units(fed.values()) - 19.25) < 1e-4
				and is_equal_approx(kept, 19.25 * .6 * Data.LANE_SHARE[setting] if built else 0.0))
			var goes := c.routed(main.world.heal)
			Game.watts = 0
			c.settle(main.world.heal)
			paid[setting] = Game.watts
			_check("compound: %s, machines %s: the screen's estimate is what is paid" % [setting, built], absf(Game.watts - due * (1 - goes)) < .001)
		if built:
			_check("compound: no setting beats Burn %s" % paid, absf(paid.burn - due) < .001 and paid.half < paid.burn and paid.machine < paid.half)
		else:
			_check("compound: without machines every setting pays the Watts of Burn %s" % paid, absf(paid.burn - due) < .001 and paid.half == paid.burn and paid.machine == paid.burn)
	Game.watts = had
	Game.compound = Game.clean_compound({})


## A Composter in the middle of its work.
func _some_compost(stream := "organics") -> Dictionary:
	return {"buffer": {stream: 7.0}, "value": 9.0, "load": 20.0, "load_value": 22.0, "batch": 1.5, "blocks": [{"units": 20.0, "watts": 12.5}, {"units": 20.0, "watts": 15.0}]}


func _same_plant(a: Variant, b: Dictionary) -> bool:
	return a is Dictionary and ["value", "load", "load_value", "batch"].all(func(k): return absf(a[k] - b[k]) < 1e-6) and absf(_units(a.buffer.values()) - _units(b.buffer.values())) < 1e-6 and (
		a.blocks.size() == b.blocks.size() and range(a.blocks.size()).all(func(i): return ["units", "watts"].all(func(k): return absf(a.blocks[i][k] - b.blocks[i][k]) < 1e-6)))


func _on_rack(line: SortBelt) -> int:
	return line.plants.composter.blocks.filter(func(n): return n.visible).size()


## The Composter: no unit gets lost in it, and it never pays more than the fire.
func _composter() -> void:
	var heal: float = main.world.heal
	var had := [Game.watts, Game.shift]
	var spec: Dictionary = Data.machines.composter
	var price: float = Game.unit_value("organics", heal)
	# Units, and the Watts they were worth, wherever they are.
	var units := func(c: Compound) -> float:
		var it: Dictionary = Game.compound.machines.composter
		return c.queued + c.held("composter") + it.load + it.blocks.reduce(func(a, b): return a + b.units, 0.0)
	var kept := func(c: Compound) -> float:
		var it: Dictionary = Game.compound.machines.composter
		return it.value + it.load_value + c.stock("composter")
	var fresh := func(setting: String) -> Compound:
		Game.compound = Game.clean_compound({"lanes": {"organics": setting}, "machines": {"composter": {}}})
		Game.watts = 0
		return Compound.new()

	Game.compound = Game.clean_compound({})
	Game.watts = spec.cost - 1
	_check("composter: cannot be built without the Watts", not Game.build("composter") and Game.watts == spec.cost - 1 and Game.compound.machines.is_empty())
	Game.watts = spec.cost + 5
	_check("composter: is built for its price, once", Game.build("composter") and Game.watts == 5 and not Game.build("composter") and Game.watts == 5 and Game.compound.machines.composter == Game.new_machine())
	Game.watts = 1e9
	_check("compound: the Reclaimer cannot be built", not Game.build("reclaimer") and Game.watts == 1e9)

	# 100 units on each setting. The books must balance at every step.
	var paid := {}
	for setting in Data.LANE_SHARE:
		var c: Compound = fresh.call(setting)
		c.route(0, 100.0, heal)
		var takes: float = 60.0 * Data.LANE_SHARE[setting]
		_check("composter: %s sends it %d of 100 units" % [setting, takes], is_equal_approx(c.held("composter"), takes) and is_equal_approx(c.queued, 100 - takes) and c.gate("organics") == (Compound.SHUT if setting == "burn" else Compound.OPEN))
		var astray := 0.0
		for i in 80 * 4:      # 80 s, time for three batches
			c.work(.25)
			astray = maxf(astray, maxf(absf(units.call(c) - 100), absf(kept.call(c) + Game.watts - takes * price)))
		var blocks: Array = Game.compound.machines.composter.blocks
		_check("composter: %s: every unit and every Watt is somewhere, always (%f astray)" % [setting, astray], astray < 1e-6)
		_check("composter: %s: makes %d bricks and keeps what is no full batch" % [setting, blocks.size()], blocks.size() == int(takes / 20) and is_equal_approx(c.held("composter"), fmod(takes, 20)))
		_check("composter: %s: biogas pays its share" % setting, absf(Game.watts - blocks.size() * 20 * price * spec.biogas) < 1e-6)
		c.settle(heal)
		paid[setting] = [Game.watts, Game.watts + kept.call(c)]
	_check("composter: Burn pays the Watts of the plain fire, and no setting beats it, even with all bricks burned %s" % paid, absf(paid.burn[0] - 100 * price) < 1e-6
		and paid.half[0] < paid.burn[0] and paid.machine[0] < paid.half[0] and paid.values().all(func(p): return p[1] <= 100 * price + 1e-6))

	# The timer.
	var c: Compound = fresh.call("machine")
	var it: Dictionary = Game.compound.machines.composter
	c.route(0, 19.0 / .6, heal)
	c.work(60)
	_check("composter: does not start with less than a batch", it.load == 0 and it.batch == 0 and is_equal_approx(c.held("composter"), 19) and Game.watts == 0)
	c.route(0, 2.0 / .6, heal)
	c.work(19.5)
	_check("composter: nothing comes out before the time is up", is_equal_approx(it.load, 20) and is_equal_approx(c.held("composter"), 1) and it.blocks.is_empty() and Game.watts == 0)
	Game.compound.lanes.organics = "burn"
	_check("composter: a started batch is not paid back", Game.watts == 0 and is_equal_approx(it.load, 20))
	var told := []
	c.finished.connect(func(id, gas): told.append([id, gas]))
	c.work(.6)
	_check("composter: then there is a brick", it.blocks.size() == 1 and it.load == 0 and is_equal_approx(it.blocks[0].units, 20) and is_equal_approx(it.blocks[0].watts, 20 * price * (1 - spec.biogas)) and told.size() == 1 and is_equal_approx(told[0][1], Game.watts))

	# A full hopper, then a full rack.
	c = fresh.call("machine")
	it = Game.compound.machines.composter
	c.route(0, 1000.0, heal)
	_check("composter: a full input shuts the gate, and the rest burns", is_equal_approx(c.held("composter"), spec.capacity) and is_equal_approx(c.queued, 1000 - spec.capacity) and c.gate("organics") == Compound.FULL)
	c.route(0, 50.0, heal)
	_check("composter: then all of it burns", is_equal_approx(c.queued, 1050 - spec.capacity) and absf(units.call(c) - 1050) < 1e-6)
	c.work(.1)
	_check("composter: the next batch makes room again", c.gate("organics") == Compound.OPEN and is_equal_approx(c.room("composter"), 20))
	for i in 400:
		c.route(0, 10.0, heal)
		c.work(5)
	_check("composter: the rack fills up, and the machine stops", it.blocks.size() == spec.storage and it.load == 0 and c.gate("organics") == Compound.FULL and absf(units.call(c) - 5050) < 1e-5)
	it.buffer.clear()
	it.value = 0.0
	var queued := c.queued
	c.route(0, 10.0, heal)
	c.work(100)
	_check("composter: with a full rack all burns, even if the input is empty", is_equal_approx(c.queued, queued + 10) and c.held("composter") == 0 and it.blocks.size() == spec.storage and c.gate("organics") == Compound.FULL)

	# Scrap from the first shift is worth no more in the second.
	Game.shift = 1
	c = fresh.call("machine")
	it = Game.compound.machines.composter
	price = Game.unit_value("organics", heal)
	c.route(0, 50.0, heal)      # 30 units: one batch that runs, and 10 that wait
	c.work(1)
	Game.shift = 2
	_check("composter: the second shift pays more for scrap", is_equal_approx(Game.unit_value("organics", heal), price * 6))
	c.work(20)
	_check("composter: but not for a batch from the first", is_equal_approx(c.stock("composter") + Game.watts, 20 * price) and is_equal_approx(it.value, 10 * price))
	c.route(0, 10.0 / .6, heal)      # 10 more, at the new price
	c.work(1)
	c.work(20)
	_check("composter: each unit in a mixed batch keeps its own price", is_equal_approx(c.stock("composter") + Game.watts, (20 + 10 + 10 * 6) * price))
	Game.compound = Game.clean_compound({"machines": {"composter": _some_compost()}})
	_check("composter: a save keeps all of it", _same_plant(Game.clean_compound(JSON.parse_string(JSON.stringify(Game.compound))).machines.composter, _some_compost()))
	Game.watts = had[0]
	Game.shift = had[1]
	Game.compound = Game.clean_compound({})


## What holds for every machine: the books balance, waiting never pays, and burning its blocks never beats burning the scrap.
func _machines() -> void:
	var heal: float = main.world.heal
	var had := [Game.watts, Game.shift, Game.chips]
	var last := 0.0
	for id: String in Data.BLOCKS.keys().map(func(b): return Data.machines.keys().filter(func(k): return Data.machines[k].product == b)[0]):
		var spec: Dictionary = Data.machines[id]
		var streams: Array = Data.lanes.keys().filter(func(s): return Data.lanes[s].machine == id)
		var m := Data.MATERIALS.find(Data.STREAMS[streams[0]].material)
		var price: float = Game.unit_value(Data.MATERIALS[m], heal)
		var setup := func(setting: String) -> Compound:
			Game.compound = Game.clean_compound({"machines": {id: {}}})
			for s in streams:
				Game.compound.lanes[s] = setting
			Game.watts = 0
			return Compound.new()
		var units := func(c: Compound) -> float:
			var it: Dictionary = Game.compound.machines[id]
			return c.queued + c.held(id) + it.load + it.blocks.reduce(func(a, b): return a + b.units, 0.0)
		var burn_all := func(c: Compound) -> bool:      # does each block pay exactly what it kept?
			var exact := true
			while true:
				var b := c.lift(id)
				if b.is_empty():
					return exact
				var before := Game.watts
				exact = c.burn(b) == b.watts and Game.watts == before + b.watts and c.burn(b) < 0 and exact
			return false

		Game.compound = Game.clean_compound({})
		Game.watts = spec.cost - 1
		Game.chips = int(spec.get("chip_cost", 0))
		var broke := Game.build(id)
		Game.watts = spec.cost + 5
		_check("%s: is built for %d W, more than the one before" % [id, spec.cost], not broke and Game.build(id) and Game.watts == 5 and not Game.build(id) and spec.cost > last)
		last = spec.cost

		# 200 units on each setting, and every block burned.
		var paid := {}
		for setting in Data.LANE_SHARE:
			var c: Compound = setup.call(setting)
			c.route(m, 200.0, heal)
			var takes: float = minf(spec.capacity, 120.0 * Data.LANE_SHARE[setting])
			var astray := absf(c.held(id) - takes)
			for i in 400 * 2:
				c.work(.5)
				var it: Dictionary = Game.compound.machines[id]
				astray = maxf(astray, maxf(absf(units.call(c) - 200), absf(it.value + it.load_value + c.stock(id) + Game.watts - takes * price)))
			var blocks: Array = Game.compound.machines[id].blocks.duplicate()
			var exact: bool = burn_all.call(c)
			c.settle(heal)
			paid[setting] = Game.watts
			_check("%s: %s: %d units become %d blocks, nothing is astray, and each pays its price" % [id, setting, takes, blocks.size()], astray < 1e-6 and exact and blocks.size() == int(takes / spec.batch) and blocks.all(func(b): return is_equal_approx(b.units, spec.batch)))
		_check("%s: no setting pays more than Burn %s" % [id, paid], absf(paid.burn - 200 * price) < 1e-6 and paid.values().all(func(w): return w <= paid.burn + 1e-6))

		# Full input, then full rack.
		var c: Compound = setup.call("machine")
		c.route(m, 1000.0, heal)
		_check("%s: a full input shuts the gate, and the rest burns" % id, is_equal_approx(c.held(id), spec.capacity) and is_equal_approx(c.queued, 1000 - spec.capacity) and streams.all(func(s): return c.gate(s) == Compound.FULL))
		for i in 200:
			c.route(m, 40.0, heal)
			c.work(spec.seconds)
		var it: Dictionary = Game.compound.machines[id]
		var burning := c.queued
		c.route(m, 10.0, heal)
		_check("%s: a full rack does too, and all burns" % id, it.blocks.size() == spec.storage and it.load == 0 and is_equal_approx(c.queued, burning + 10) and streams.all(func(s): return c.gate(s) == Compound.FULL) and absf(units.call(c) - 9010) < 1e-4)
		var block := c.lift(id)
		_check("%s: a block in the hands keeps its place" % id, c.on_rack(id).size() == spec.storage - 1 and c.stocked(id) and it.blocks.size() == spec.storage)
		c.put_back(block)
		var back := c.on_rack(id).size()
		c.lift(id)
		c.burn(block)
		it.buffer.clear()
		it.value = 0.0
		_check("%s: burning one opens the gate again" % id, back == spec.storage and it.blocks.size() == spec.storage - 1 and streams.all(func(s): return c.gate(s) == Compound.OPEN))

		# Blocks and scrap from the first shift, burned in the second.
		Game.shift = 1
		c = setup.call("machine")
		price = Game.unit_value(Data.MATERIALS[m], heal)
		c.route(m, 90.0, heal)      # 54 units: at least one batch waits
		c.work(spec.seconds)
		Game.shift = 2
		for i in 10:
			c.work(spec.seconds)
		it = Game.compound.machines[id]
		var kept: Dictionary = Game.clean_compound(JSON.parse_string(JSON.stringify(Game.compound))).machines[id]
		_check("%s: a save keeps all of it" % id, not it.blocks.is_empty() and _same_plant(kept, it))
		var units_done: float = it.blocks.reduce(func(a, b): return a + b.units, 0.0)
		burn_all.call(c)
		_check("%s: the second shift pays 6 times as much for scrap, but not for old blocks (%.2f W)" % [id, Game.watts], is_equal_approx(Game.unit_value(Data.MATERIALS[m], heal), price * 6)
			and is_equal_approx(Game.watts, units_done * price) and is_equal_approx(it.value, c.held(id) * price))
		Game.shift = had[1]
	Game.watts = had[0]
	Game.chips = had[2]
	Game.compound = Game.clean_compound({})


## Chips: found in the city, made by the Disassembler, and spent on robots and machines.
func _chips() -> void:
	var tf: TrashField = main.world.trash
	var before := {}
	for k in ["watts", "total_watts", "cores", "chips", "total_chips", "salvage", "skills", "compound", "broken_total"]:
		before[k] = Game.get(k)
	var told := []
	var hear := func(v, d): told.append([v, d])
	var reset := func(ranks := {}):
		Game.watts = 0.0
		Game.cores = 0
		Game.chips = 0
		Game.total_chips = 0
		Game.salvage = Data.CHIP_SALVAGE - Data.CHIP_FIRST
		Game.skills = ranks
		Game.compound = Game.clean_compound({})
		Game.recompute()
	Game.chips_changed.connect(hear)

	# In the city: things with circuits in them, whoever breaks them.
	reset.call()
	var find := func(circuits: bool) -> int:
		for i in tf.count:
			var d: Dictionary = Data.trash[tf.type[i]]
			if tf.alive[i] and not tf.hid[i] and not tf.slab[i] and not tf.wreck.has(i) and not d.has("volatile") and (d.mix.get("circuits", 0.0) > 0) == circuits:
				return i
		return -1
	var plain: int = find.call(false)
	Game.salvage = Data.CHIP_SALVAGE - .001
	tf.damage(plain, 1e6, tf.center(plain) + Vector3.ONE)
	_check("chips: trash without circuits has none", tf.alive[plain] == 0 and Game.chips == 0 and told.is_empty())
	var device: int = find.call(true)
	tf.damage(device, 1e6, tf.center(device) + Vector3.ONE)
	_check("chips: breaking electronics finds one, and says so", tf.alive[device] == 0 and Game.chips == 1 and Game.total_chips == 1 and told == [[1, 1]] and Game.salvage < Data.CHIP_SALVAGE
		and main.hud._chip_pulse == 1 and main.hud._toasts.any(func(t): return t.text == "Rare salvage  +1 Chip"))
	_check("chips: the first one is explained", main.hud._cards.any(func(c): return c.title == "RARE SALVAGE"))
	var swept: int = find.call(true)
	Game.salvage = Data.CHIP_SALVAGE - .001
	tf._break(swept, tf.center(swept), null, true)
	_check("chips: what sinks into a restored district gives none", tf.alive[swept] == 0 and Game.chips == 1)
	reset.call()
	var units := 0.0
	while Game.chips == 0 and units < 1000:
		Game.break_circuits(.5)
		units += .5
	Game.break_circuits(Data.CHIP_SALVAGE * 2.5)
	_check("chips: the first comes early, and no circuits get lost", units == Data.CHIP_FIRST and Game.chips == 3 and is_equal_approx(Game.salvage, Data.CHIP_SALVAGE * .5))

	# No dead end from a new save: the trash around the base has the first Chip, and the city more than the way to the Disassembler takes.
	reset.call()
	var order := range(tf.count).filter(func(i): return not tf.wreck.has(i))
	var base := Vector2(main.world.dropoff.position.x, main.world.dropoff.position.z)
	order.sort_custom(func(a, b): return tf.home[a].distance_squared_to(base) < tf.home[b].distance_squared_to(base))
	var first_at := -1
	for k in order.size():
		var d: Dictionary = Data.trash[tf.type[order[k]]]
		Game.break_circuits(Data.TIER_UNITS[d.tier - 1] * d.mix.get("circuits", 0.0))
		if first_at < 0 and Game.chips > 0:
			first_at = k + 1
	var city := Game.chips
	_check("chips: the first lies within %d pieces of trash, and the city has %d" % [first_at, city], first_at > 0 and first_at <= 300 and city * .5 > Data.machines.disassembler.chip_cost + 10)
	_check("chips: the first robot and the Disassembler are the cheapest of their kind, and the Composter needs none", Data.CHIP_COST.s_pick == 1 and Data.CHIP_COST.values().min() == 1 and not Data.machines.composter.has("chip_cost")
		and Data.machines.values().all(func(m): return m.get("chip_cost", 99) >= Data.machines.disassembler.chip_cost))

	# The Disassembler. Its Chips come on top of the Watts that the block keeps.
	reset.call()
	told.clear()
	var heal: float = main.world.heal
	var price: float = Game.unit_value("circuits", heal)
	Game.compound = Game.clean_compound({"machines": {"disassembler": {}, "shredder": {}}, "lanes": {"ewaste": "machine", "polymers": "machine"}})
	var c := Compound.new()
	c.route(4, 40.0, heal)      # 60% are caught: 2 batches of 10, and 4 units that wait
	c.route(1, 40.0, heal)
	c.work(Data.machines.disassembler.seconds - .1)
	_check("chips: none before a batch of e-waste is done, and none from other machines", Game.chips == 0 and Game.compound.machines.shredder.blocks.size() == 1)
	for i in 100:
		c.work(1.0)
	_check("chips: the Disassembler makes one per batch", Game.chips == 2 and Game.total_chips == 2 and told == [[1, 1], [2, 1]] and Game.compound.machines.disassembler.blocks.size() == 2)
	_check("chips: and they cost no Watts", Game.watts == 0 and is_equal_approx(c.stock("disassembler"), 20 * price) and is_equal_approx(Game.unit_value("circuits", heal), price))
	var block := c.lift("disassembler")
	c.burn(block)
	_check("chips: burning the crate pays its Watts and no second Chip", is_equal_approx(Game.watts, 10 * price) and Game.chips == 2)
	for i in 30:
		c.route(4, 1000.0, heal)
		c.work(1000.0)
	_check("chips: a full rack stops them", Game.compound.machines.disassembler.blocks.size() == 12 and Game.chips == 13)

	# Robots.
	reset.call({"s_pick": 1})
	Game.watts = 1e6
	_check("chips: robots cannot be bought without them", not Game.buy("s_pick") and Game.rank("s_pick") == 1 and Game.watts == 1e6 and Game.locked_reason("s_pick") == "Needs 2 Chips" and not "s_pick" in Game.ready_upgrades())
	_check("chips: other upgrades need none", Game.buy("s_bin") and Game.chips == 0)
	Game.chips = 5
	Game.watts = 0
	_check("chips: nor with Chips but no Watts", not Game.buy("s_pick") and Game.chips == 5 and Game.locked_reason("s_pick") == "Needs %s W" % Game.fmt(Game.cost("s_pick")))
	Game.chips = 1
	_check("chips: all that is missing is named", Game.locked_reason("s_pick") == "Needs 2 Chips and %s W" % Game.fmt(Game.cost("s_pick")))
	Game.watts = 1e6
	Game.chips = 5
	var pay := Game.cost("s_pick")
	_check("chips: with both, a robot is bought for both", Game.buy("s_pick") and Game.chips == 3 and Game.watts == 1e6 - pay and Game.stat.pickers == 2 and Game.chip_cost("s_pick") == 3)
	_check("chips: every upgrade that adds a robot needs them", Data.SKILLS.keys().all(func(id): return (Game.chip_cost(id, 0) > 0) == (id in ["f_dock","f_docks","f_deploy","f_scavenge","f_break","f_fly","f_hive","f_second","f_fleet","f_convoy","f_botbomb","f_mdrone"] or ["pickers", "breakers", "haulers", "sowers"].any(func(b): return Data.SKILLS[id][8].has(b)))))
	Game.respec()
	_check("chips: Rewire gives them back", Game.chips == 6 and Game.skills.is_empty())      # 1 + 2 for the pickers, and 3 were left

	# Machines.
	for id in Data.machines:
		var need := int(Data.machines[id].get("chip_cost", 0))
		if need == 0:
			continue
		reset.call()
		Game.watts = 1e6
		Game.chips = need - 1
		var refused: bool = not Game.build(id) and Game.watts == 1e6 and Game.chips == need - 1 and Game.build_reason(id) == "Needs %s" % Game.chips_text(need)
		Game.chips = need + 1
		_check("chips: the %s takes %d, and is refused for less" % [id, need], refused and Game.build(id) and Game.chips == 1 and Game.watts == 1e6 - Data.machines[id].cost)

	# Saves, now and before there were Chips.
	reset.call({"s_pick": 3, "s_break": 1, "s_hive": 1})
	Game.chips = 7
	Game.total_chips = 9
	Game.salvage = 12.25
	Game.compound.machines.foundry = Game.new_machine()
	Game.compound.machines.disassembler = _some_compost("ewaste")
	var path := Game.save_path
	Game.save_path = "user://smoke_chips.json"
	Game.save()
	var states := {}
	for k in ["city", "cities", "shift", "shifts", "unlocked", "kinds", "play_time", "tutorial", "hinted", "throws", "first_haul_paid", "third_person", "cam_dist"]:
		states[k] = Game.get(k)
	Game.new_game()
	_check("chips: a new game has none", Game.chips == 0 and Game.total_chips == 0 and Game.salvage == Data.CHIP_SALVAGE - Data.CHIP_FIRST)
	_check("chips: a save keeps them", Game.load_game() and Game.chips == 7 and Game.total_chips == 9 and Game.salvage == 12.25)
	var past: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	for old in [{}, {"chips": "x", "total_chips": -4, "salvage": null}]:
		for k in ["chips", "total_chips", "salvage"]:
			past.erase(k)
		past.merge(old)
		var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(past))
		file.close()
		_check("chips: a save %s starts with none, and keeps its robots and machines" % ["from v0.36" if old.is_empty() else "with broken Chips"], Game.load_game() and Game.chips == 0 and Game.total_chips == 0
			and Game.skills == {"s_pick": 3, "s_break": 1, "s_hive": 1} and Game.stat.pickers == 5 and Game.stat.breakers == 3 and Game.compound.machines.size() == 2 and Game.compound.machines.has("foundry")
			and _same_plant(Game.compound.machines.disassembler, _some_compost("ewaste")))
	DirAccess.remove_absolute(Game.save_path)
	Game.save_path = path
	Game.chips_changed.disconnect(hear)
	for h in main._huds():
		h._cards = h._cards.filter(func(card): return card.title != "RARE SALVAGE")
	for k in states:
		Game.set(k, states[k])
	for k in before:
		Game.set(k, before[k])
	Game.recompute()


## Cores, and the OS they pay for: more ranks for the robots, and better stations.
func _cores() -> void:
	var before := {}
	for k in ["watts", "total_watts", "cores", "os", "chips", "total_chips", "salvage", "skills", "compound"]:
		before[k] = Game.get(k)
	var states := {}
	for k in ["city", "cities", "shift", "shifts", "unlocked", "kinds", "play_time", "tutorial", "hinted", "throws", "first_haul_paid", "third_person", "cam_dist", "broken_total"]:
		states[k] = Game.get(k)
	var reset := func(ranks := {}):
		Game.watts = 0.0
		Game.cores = 0
		Game.os = 1
		Game.chips = 0
		Game.skills = ranks
		Game.compound = Game.clean_compound({})
		Game.recompute()
	var told := []
	var hear := func(v, d): told.append([v, d])
	Game.cores_changed.connect(hear)
	var last := Data.OS_TIERS.size()
	var swarm: Array = Data.SKILLS.keys().filter(func(id): return Data.SKILLS[id][0] == "swarm")

	# The tiers.
	_check("os: each tier costs more, catches more and opens more ranks than the one before", last == 4 and Data.OS_TIERS[0].cores == 0
		and ["cores", "capture", "ranks"].all(func(k): return range(1, last).all(func(i): return Data.OS_TIERS[i][k] > Data.OS_TIERS[i - 1][k])))
	_check("os: the newest opens every rank, and robots and advanced Fleet tools wait for it", Data.SKILLS.keys().all(func(id): return Data.max_rank(id, last) == Data.SKILLS[id][3] and (id in swarm or id in Data.FLEET_OS or Data.max_rank(id, 1) == Data.SKILLS[id][3])))
	_check("os: every prerequisite is reachable by its upgrade tier", Data.SKILLS.keys().all(func(id): return Data.SKILLS[id][7].all(func(q): return q[1] <= Data.max_rank(q[0], Data.os_for(id, 1)))))
	_check("os: one clean city pays for the second and the third", Data.OS_TIERS[1].cores + Data.OS_TIERS[2].cores <= 7)

	# A Core out of Chips.
	reset.call()
	Game.chips = 100
	_check("cores: assembling one takes the Disassembler", not Game.assemble_core() and Game.assemble_reason() == "Needs the Disassembler" and Game.chips == 100 and Game.cores == 0)
	Game.compound.machines.disassembler = Game.new_machine()
	Game.chips = Data.CORE_CHIPS - 1
	_check("cores: and enough Chips", not Game.assemble_core() and Game.assemble_reason() == "Needs %d Chips" % Data.CORE_CHIPS and Game.cores == 0)
	Game.chips = Data.CORE_CHIPS * 2 + 3
	main.hud._toasts.clear()
	told.clear()
	_check("cores: then it takes the Chips and no Watts", Game.assemble_core() and Game.cores == 1 and Game.chips == Data.CORE_CHIPS + 3 and Game.watts == 0 and told == [[1, 1]] and main.hud._core_pulse == 1 and main.hud._toasts.is_empty())
	_check("cores: the one that is enough for the next OS says so", Game.assemble_core() and Game.cores == 2 and main.hud._toasts.any(func(t): return t.text == "OS 2 can be installed"))
	# From nothing to the newest OS, on the scrap of the line alone.
	reset.call()
	Game.compound = Game.clean_compound({"machines": {"disassembler": {}}, "lanes": {"ewaste": "machine"}})
	var c := Compound.new()
	var batches := 0
	while Game.os < last and batches < 1000:
		batches += 1
		c.route(4, 40.0, 0)
		c.work(1000)      # starts a batch and ends it
		c.burn(c.lift("disassembler"))
		Game.assemble_core()
		Game.install_os()
	_check("cores: the line alone leads to the newest OS (%d batches)" % batches, Game.os == last and batches == 12 * Data.CORE_CHIPS)

	# Installing.
	reset.call()
	Game.cores = 1
	_check("os: refused with too few Cores", not Game.install_os() and Game.os == 1 and Game.cores == 1 and Game.os_reason() == "Needs 2 Cores" and not SkillTree.HUB in SkillTree.ready_nodes())
	Game.cores = 13
	_check("os: ready to install", SkillTree.ready_nodes() == [SkillTree.HUB])
	main.hud._core_pulse = 0.0
	told.clear()
	_check("os: takes its Cores, and the overlay says what is new", Game.install_os() and Game.os == 2 and Game.cores == 11 and told == [[11, 0]] and main.hud._core_pulse == 0 and main.hud._cards.any(func(card): return card.title == "OS 2" and card.sub == "STATIONS CATCH 70%"))
	_check("os: the newest is the end", Game.install_os() and Game.install_os() and Game.os == 4 and Game.cores == 1 and not Game.install_os() and Game.cores == 1 and Game.os_reason() == "NEWEST")

	# Ranks of the robots.
	reset.call({"s_pick": 3})
	Game.watts = 1e9
	Game.chips = 500
	_check("os: refuses the next rank of a robot", not Game.buy("s_pick") and Game.locked_reason("s_pick") == "Needs OS 2" and Game.watts == 1e9 and Game.chips == 500 and not "s_pick" in Game.ready_upgrades())
	for tier in range(2, last + 1):
		Game.os = tier
		var most := Data.max_rank("s_pick", tier)
		while Game.buy("s_pick"):
			pass
		_check("os: OS %d allows %d Picker Bots" % [tier, most], Game.rank("s_pick") == most and Game.stat.pickers == most and Game.locked_reason("s_pick") == ("MAXED" if tier == last else "Needs OS %d" % (tier + 1)))
	Game.respec()
	_check("os: Rewire keeps it", Game.os == last and Game.skills.is_empty() and Game.cores == 0)

	# The stations.
	var heal: float = main.world.heal
	for tier in range(1, last + 1):
		reset.call()
		Game.os = tier
		var rate: float = [.6, .7, .8, .9][tier - 1]
		var pays := {}
		var kept := {}
		for setting in Data.LANE_SHARE:
			Game.compound = Game.clean_compound({"machines": {"composter": {}, "foundry": {}, "shredder": {}, "glass_furnace": {}, "disassembler": {}}})
			for s in Game.compound.lanes:
				Game.compound.lanes[s] = setting
			c = Compound.new()
			Game.watts = 0
			for m in 5:
				c.route(m, 10.0, heal)
			var inside := 0.0
			for id in Game.compound.machines:
				inside += c.held(id)
				Game.watts += Game.compound.machines[id].value
			kept[setting] = inside
			_check("os: OS %d, %s: no unit is lost" % [tier, setting], absf(inside + c.queued - 50) < 1e-4)
			c.settle(heal)
			pays[setting] = Game.watts
		_check("os: with OS %d the stations catch %d%%" % [tier, rate * 100], Data.lanes.keys().all(func(s): return is_equal_approx(Compound.capture(s), rate)) and is_equal_approx(kept.machine, 50 * rate) and is_equal_approx(kept.half, 25 * rate) and kept.burn == 0)
		_check("os: and scrap is worth the same %s" % pays, absf(pays.machine - pays.burn) < .001 and absf(pays.half - pays.burn) < .001)

	# On the belt.
	var line: SortBelt = main.world.sort_belt
	for tier in [1, 4]:
		Game.os = tier
		var caught := 0
		line._luck.steel = 0.0
		for i in 40:
			for s in line._waiting:
				line._waiting[s] = 0.0
			line._waiting.steel = .5
			var slot := line._next
			line._put()
			caught += int(line._fate[slot] != SortBelt.MISSED)
		_check("os: OS %d lights up %d of 40 pieces on the belt" % [tier, caught], absi(caught - [24, 36][int(tier == 4)]) <= 1)
	for s in line._waiting:
		line._waiting[s] = 0.0
	for n in line.pieces:
		n.visible = false

	# In the middle of the upgrade web, with the controller.
	reset.call({"d_pow": 1})
	Game.cores = 7
	var tree: SkillTree = main.tree
	await _press(JOY_BUTTON_BACK)
	_check("os: the web opens on it when nothing else is ready", tree.visible and tree.cur == SkillTree.HUB)
	await _frames(3)
	await _press(JOY_BUTTON_DPAD_UP)
	_check("os: the D-pad leaves the middle", tree.cur == "d_pow")
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("os: and comes back to it", tree.cur == SkillTree.HUB)
	_hold_button(JOY_BUTTON_A, true)
	await get_tree().create_timer(1.2).timeout
	_hold_button(JOY_BUTTON_A, false)
	await _frames(3)
	_check("os: A installs one tier, however long it is held", Game.os == 2 and Game.cores == 5 and tree.visible)
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_A)
	_check("os: and no more than the Cores pay for", Game.os == 3 and Game.cores == 1)
	Game.skills = {"s_pick": 5}
	tree.cur = "s_pick"
	await _frames(3)
	await _press(JOY_BUTTON_A)
	_check("os: a locked rank cannot be bought there", Game.rank("s_pick") == 5)
	Game.save_enabled = false
	await _press(JOY_BUTTON_B)
	await _frames(5)
	Game.save_enabled = true
	_check("os: the web closes", not tree.visible and not get_tree().paused)

	# Saves, now and before there was an OS.
	reset.call({"s_pick": 2, "d_slam": 1})
	Game.cores = 5
	Game.os = 3
	var path := Game.save_path
	Game.save_path = "user://smoke_cores.json"
	Game.save()
	Game.new_game()
	_check("os: a new game starts with the first", Game.os == 1 and Game.cores == 0)
	_check("os: a save keeps it and the Cores", Game.load_game() and Game.os == 3 and Game.cores == 5 and is_equal_approx(Compound.capture("glass"), .8))
	var past: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	var load_old := func(os: Variant, ranks: Dictionary) -> bool:
		past.erase("os")
		if os != null:
			past.os = os
		past.skills = ranks
		var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(past))
		file.close()
		return Game.load_game() and Game.skills == ranks and Game.cores == 5
	_check("os: a save from v0.37 starts with the first, and keeps its Cores", load_old.call(null, {"s_pick": 3, "d_pow": 10}) and Game.os == 1)
	_check("os: with many robots it gets the tier that they need", load_old.call(null, {"s_pick": 4}) and Game.os == 2 and load_old.call(null, {"s_pick": 6, "s_break": 1}) and Game.os == 4 and Game.stat.pickers == 6)
	for junk in ["x", -3, 0, [], {}]:
		if not load_old.call(junk, {"s_pick": 1}) or Game.os != 1:
			_check("os: a broken entry %s loads as the first" % [junk], false)
	_check("os: a tier that does not exist loads as the newest", load_old.call(99, {}) and Game.os == last)
	DirAccess.remove_absolute(Game.save_path)
	Game.save_path = path
	Game.cores_changed.disconnect(hear)
	for h in main._huds():
		h._cards = h._cards.filter(func(card): return not card.title.begins_with("OS "))
		if h._card.get("title", "").begins_with("OS "):
			h._card = {}
	for k in states:
		Game.set(k, states[k])
	for k in before:
		Game.set(k, before[k])
	Game.recompute()


## All five machines beside the line: hidden, waiting, at work and full.
func _machines_stand(line: SortBelt) -> void:
	_check("machines: five of them, hidden until they are built", line.plants.keys() == Data.machines.keys().filter(func(id): return id != "reclaimer") and line.plants.values().all(func(n): return not n.visible))
	_check("machines: without bodies, with a block for each place", line.find_children("*", "CollisionObject3D", true, false).is_empty() and line.plants.values().all(func(n): return n.blocks.size() == Data.machines[n.id].storage))
	for id in line.plants:
		var plant: Plant = line.plants[id]
		var gates: Array = line.gates.filter(func(g): return g.stream != "residue" and Data.lanes[g.stream].machine == id)
		var seen := func(): return plant.blocks.filter(func(n): return n.visible).size()
		Game.compound.machines[id] = Game.new_machine()
		await _until(func(): return gates.all(func(g): return g.flap.rotation.z < -1.8), 3)
		plant.settle()
		var idle: bool = plant.visible and plant.state == Plant.IDLE and gates.all(func(g): return g.state == Compound.OPEN)
		var it: Dictionary = Game.compound.machines[id]
		it.load = 20.0
		it.load_value = 30.0
		await _frames(5)
		var runs := plant.state == Plant.RUNS
		it.batch = Data.machines[id].seconds - .001
		await _until(func(): return seen.call() == 1, 3)
		var made: bool = seen.call() == 1 and it.blocks.size() == 1
		while it.blocks.size() < plant.blocks.size():
			it.blocks.append({"units": 20.0, "watts": 15.0})
		await _until(func(): return gates.all(func(g): return g.flap.rotation.z == 0), 3)
		_check("%s: stands there once built, works, makes a block and stops when its rack is full" % id, idle and runs and made and plant.state == Plant.FULL and seen.call() == 12 and gates.all(func(g): return g.state == Compound.FULL and g.flap.rotation.z == 0))
		Game.compound.machines.erase(id)
	await _frames(3)
	_check("machines: and are gone again", line.plants.values().all(func(n): return not n.visible))


## A machine that is new in the books is put together from its parts. It counts from the first moment.
func _machine_arrives(line: SortBelt) -> void:
	var c: Compound = main.world.compound
	for id in line.plants:
		var plant: Plant = line.plants[id]
		var spec: Dictionary = Data.machines[id]
		Game.compound.machines[id] = Game.new_machine()
		await _until(func(): return plant.arrival != null, 1)
		var show := plant.arrival
		if show == null:
			_check("arrival: the %s has one" % id, false)
			continue
		var count := show._parts.size()
		var frame := AABB()
		var copies := plant.parts()
		for i in plant._frame_shapes.size():      # the parts lie where the machine has them
			frame = copies[i].get_aabb() if i == 0 else frame.merge(copies[i].get_aabb())
		for n in copies:
			n.free()
		var fits := frame.is_equal_approx(plant._frame.get_aabb())
		_check("arrival: the %s comes in %d parts, the light last" % [id, count], not plant.visible and count > 20 and fits
			and show._parts[-1].n.material_override == line.lamp(Compound.MISSING) and show._parts.all(func(q): return q.lands <= PlantArrival.BUILD))
		var stream: String = spec.accepts[0]
		var had: String = Game.compound.lanes[stream]
		Game.compound.lanes[stream] = "machine"
		var works: bool = c.gate(stream) == Compound.OPEN
		main.world.press_add(Data.MATERIALS.find(Data.STREAMS[stream].material), 200.0)
		await _frames(5)
		_check("arrival: the %s works meanwhile" % id, works and plant.arrival == show and not show.done and Game.compound.machines[id].load > 0 and plant.state == Plant.RUNS)
		Game.compound.lanes[stream] = had
		Game.compound.machines.erase(id)
		await _frames(3)
		_check("arrival: and ends with the machine", plant.arrival == null and not plant.visible)
	var fresh := Foundry.new()
	fresh.line = line
	line.add_child(fresh)
	_check("arrival: no part glows before there is scrap", not fresh._melt.visible and not fresh.visible)
	fresh.queue_free()
	var shredder: Shredder = line.plants.shredder
	Game.compound.machines.shredder = Game.new_machine()
	await _until(func(): return shredder.arrival != null, 1)
	var t0 := Time.get_ticks_msec()
	await _until(func(): return shredder.visible, 6)
	var took := (Time.get_ticks_msec() - t0) * .001
	var turned := shredder._shafts[0].rotation.z
	await _frames(5)
	_check("arrival: after %.1f s the light turns green and the shafts turn, without scrap" % took, took > 2.2 and took < 3.5 and shredder.arrival != null and shredder.state == Plant.IDLE
		and shredder._light.material_override == line.lamp(Compound.OPEN) and shredder._shafts[0].rotation.z > turned)
	await _until(func(): return shredder.arrival == null, 3)
	await _frames(2)
	turned = shredder._shafts[0].rotation.z
	await _frames(5)
	_check("arrival: then it waits for scrap", shredder.arrival == null and shredder.visible and shredder._light.material_override == line.lamp(Compound.SHUT) and shredder._shafts[0].rotation.z == turned)
	# As when a city loads: the machine is in the save already.
	var loaded := Shredder.new()
	loaded.line = line
	line.add_child(loaded)
	await _frames(2)
	_check("arrival: a machine from the save is just there", loaded.visible and loaded.arrival == null)
	loaded.queue_free()
	Game.compound.machines.erase("shredder")
	await _until(func(): return c.queued <= 0, 1)
	await _frames(3)


## A rack that is nearly full glows, and has a label for players who are close and have free hands.
func _rack_calls(line: SortBelt) -> void:
	var p: Player = main.player
	var chime: AudioStream = Sfx._banks.rack_full[0]
	var rings := func(): return Sfx._p3.filter(func(a): return a.stream == chime).size()
	for id in line.plants:
		var plant: Plant = line.plants[id]
		var it: Dictionary = Game.new_machine()
		Game.compound.machines[id] = it
		await _at_rack(p, id)
		plant.settle()
		for a in Sfx._p3:
			a.stream = null
		var glow := []
		for n in range(1, 13):
			it.load = 20.0
			it.load_value = 15.0
			it.batch = Data.machines[id].seconds
			main.world.compound.work(0.0)
			await _frames(2)
			glow.append(plant._glow.material_override.emission_energy_multiplier if plant._glow.visible else 0.0)
			if n == 8:
				_check("%s: a rack with 8 blocks is dark and has no label" % id, glow.max() == 0 and not plant._label.visible)
			if n == 11:
				_check("%s: no chime before the rack is full" % id, rings.call() == 0)
		_check("%s: from 9 blocks on it glows, brightest at 12" % id, glow[8] > 0 and range(9, 12).all(func(i): return glow[i] > glow[i - 1]))
		_check("%s: one chime from the full rack" % id, rings.call() == 1 and Sfx._p3.any(func(a): return a.stream == chime and a.global_position.is_equal_approx(plant.to_global(plant.rack))))
		var watts := Game.fmt(12 * 15.0 * (1.0 - Data.machines[id].biogas))
		_check("%s: the label says what waits (%s)" % [id, plant._label.text], plant._label.visible and plant._label.text == "12 %s, %s W" % [Data.BLOCKS[Data.machines[id].product][1].to_lower(), watts])
		Game.compound.machines.erase(id)
	var foundry: Plant = line.plants.foundry
	var composter: Plant = line.plants.composter
	for id in ["foundry", "composter"]:
		Game.compound.machines[id] = Game.new_machine()
		for i in 12:
			Game.compound.machines[id].blocks.append({"units": 20.0, "watts": 15.0})
	for a in Sfx._p3:
		a.stream = null
	var labels := func() -> Array: return [foundry._label.visible, composter._label.visible]
	p.spawn_at(main.world.dropoff.to_global(Dropoff.PLATE), PI)
	foundry.settle()
	composter.settle()
	await _frames(5)
	_check("racks: from the steel plate, both sides of the line have their label", labels.call() == [true, true])
	await _at_rack(p, "foundry")
	_check("racks: beside the line, only the racks of that side", labels.call() == [true, false])
	await _press(JOY_BUTTON_X)
	await _until(func(): return p.blocks.lifted() >= 1, 2)
	_check("racks: no label with a block in the hands, but the rack still glows", p.blocks.holding() and labels.call() == [false, false] and foundry._glow.visible)
	await _press(JOY_BUTTON_X)
	await _until(func(): return main.world.compound.on_rack("foundry").size() == 12, 3)
	await _frames(3)
	_check("racks: the label is back with the block, without a chime", labels.call() == [true, false] and foundry._label.text.begins_with("12 ") and rings.call() == 0)
	for far in [11.5, 12.5]:
		p.spawn_at(foundry.to_global(foundry.rack + Vector3(far, 0, 0)), 0)
		await _frames(3)
		_check("racks: %.1f m away, the label is %s" % [far, "there" if far < 12 else "gone"], foundry._label.visible == (far < 12) and foundry._glow.visible)
	Game.compound.machines.clear()
	await _frames(3)


## In front of the rack of a machine, looking at it.
func _at_rack(p: Player, id: String) -> void:
	var plant: Plant = main.world.sort_belt.plants[id]
	var at := plant.to_global(plant.rack + Vector3(1.0, 0, 0))
	var to := plant.to_global(plant.rack) - at
	p.spawn_at(at, atan2(-to.x, -to.z))
	await _frames(20)


## A block goes from its rack through the hands into the Reclaimer.
func _burn_blocks() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var c := w.compound
	var lesson := Game.tutorial
	# Check the rate at the moment of payment. The living city also pays every second.
	var paid := []
	var note := func(_all, v):
		if is_equal_approx(v, Game.recycling_value(17.5)):
			paid.append(v)
	Game.watts_changed.connect(note)
	Game.tutorial = 7
	Game.stat.relay = 1      # some racks are inside the ring where travel is on offer
	p.hopper.fill(0)
	p.carried = 0
	for id in w.sort_belt.plants:
		var plant: Plant = w.sort_belt.plants[id]
		Game.compound.machines[id] = Game.new_machine()
		Game.compound.machines[id].blocks = [{"units": 20.0, "watts": 11.25}, {"units": 20.0, "watts": 17.5}, {"units": 20.0, "watts": 17.5}]
		await _at_rack(p, id)
		_check("%s: its rack offers a block (%s)" % [id, p.interact.best.get("text", "")], "Take a %s" % Data.BLOCKS[Data.machines[id].product][0] in p.interact.best.get("text", ""))
		await _press(JOY_BUTTON_X)
		await _until(func(): return p.blocks.lifted() >= 1, 2)
		_check("%s: Interact takes it off the rack" % id, p.blocks.holding() and p.carry.holding() and plant.blocks.filter(func(n): return n.visible).size() == 2 and Game.compound.machines[id].blocks.size() == 3)
		var side := int(plant.position.x > 0)
		p.spawn_at(w.reclaimer.to_global(Reclaimer.HEARTHS[side]), 0)
		await _until(func(): return w.reclaimer._guide >= 1, 2)
		_check("%s: the hearths of the Reclaimer light up for it" % id, w.reclaimer._guides.all(func(g): return g.visible))
		paid.clear()
		await _press(JOY_BUTTON_X)
		await _until(func(): return Game.compound.machines[id].blocks.size() == 2, 3)
		_check("%s: at the hearth on its side, Interact burns it for its stored Watts plus Uptime" % id, paid.size() == 1 and not p.blocks.holding() and not p.travel.open and Game.compound.machines[id].blocks.size() == 2 and c.on_rack(id).size() == 2)
	# Anywhere else it goes back.
	var blocks: Array = Game.compound.machines.composter.blocks
	paid.clear()
	await _at_rack(p, "composter")
	await _press(JOY_BUTTON_X)
	await _until(func(): return p.blocks.lifted() >= 1, 2)
	main.store(false)
	var saved: Dictionary = Game.clean_compound(JSON.parse_string(FileAccess.get_file_as_string(Game.save_path)).compound)
	_check("blocks: a save counts the one in the hands", saved.machines.composter.blocks == blocks and blocks.size() == 2)
	p.spawn_at(w.dropoff.to_global(Dropoff.PLATE), 0)
	await _frames(10)
	_check("blocks: away from the hearths, even on the steel plate, it can only go back", p.interact.best.get("text", "") == "Put the compost brick back")
	await _press(JOY_BUTTON_X)
	await _until(func(): return c.on_rack("composter").size() == 2, 3)
	_check("blocks: and it does, unpaid", not p.blocks.holding() and c.on_rack("composter").size() == 2 and paid.is_empty())
	# Punch burns too, at the old price while scrap is worth more.
	await _at_rack(p, "composter")
	await _press(JOY_BUTTON_X)
	await _until(func(): return p.blocks.lifted() >= 1, 2)
	p.spawn_at(w.reclaimer.to_global(Reclaimer.HEARTHS[0]), 0)
	Game.stat.value *= 6
	await _frames(10)
	await _tap("punch")
	await _until(func(): return blocks.size() == 1, 3)
	_check("blocks: punch throws it in as well, and pays no more for it once scrap is worth more", blocks.size() == 1 and paid.size() == 1)
	Game.stat.value /= 6
	# A robot that shuts down on the way.
	await _at_rack(p, "composter")
	await _press(JOY_BUTTON_X)
	await _frames(3)
	var held := p.blocks.holding()
	p.dead = true
	await _until(func(): return c.on_rack("composter").size() == 1, 3)
	p.dead = false
	_check("blocks: a robot that shuts down loses none", held and not p.blocks.holding() and c.on_rack("composter").size() == 1 and blocks[0].watts == 11.25)
	Game.watts_changed.disconnect(note)
	Game.compound.machines.clear()
	Game.tutorial = lesson
	Game.recompute()
	Game.stat.press = 0.0
	p.spawn_at(p.base_spot(), 0)
	await _frames(3)


## What burns flies to the counter of the player.
func _watts_flow() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var hud: Hud = main.hud
	_check("watts flow: a payment sends 3 to 8 sparks", WattsFlow.count(.1) == 3 and WattsFlow.count(4) == 5 and WattsFlow.count(1e9) == 8)
	_check("watts flow: the counter pops at 10, 100, 1000 ...", WattsFlow.tenfold(9.5, 10) and WattsFlow.tenfold(12, 1500) and not WattsFlow.tenfold(10, 99.9) and WattsFlow.tenfold(999, 1000) and not WattsFlow.tenfold(1000, 1001) and not WattsFlow.tenfold(0, 9))
	# Alone, so that no other payment comes between.
	var flow := WattsFlow.new()
	for i in 9:
		flow.pay(100, Vector2.ONE * .5)
	_check("watts flow: never more than %d sparks, and what has none counts at once" % WattsFlow.MOST, flow.sparks.size() == WattsFlow.MOST and flow.sum == 600)
	flow.tick(WattsFlow.FLIGHT - .01)
	_check("watts flow: they take half a second", flow.sparks.size() == WattsFlow.MOST)
	flow.tick(.02)
	_check("watts flow: and each brings its share", flow.sparks.size() == WattsFlow.MOST - 3 and absf(flow.sum - 637.5) < .001 and flow.bump == 1)
	for i in 30:
		flow.tick(.02)
	_check("watts flow: until the sum is all that was paid", flow.sparks.is_empty() and absf(flow.sum - 900) < .001)
	flow.tick(2)
	flow.pay(50, Vector2.ZERO)
	for i in 50:
		flow.tick(.02)
	_check("watts flow: the next payment adds to it", absf(flow.sum - 950) < .001)
	flow.tick(WattsFlow.HOLD + WattsFlow.FADE)
	_check("watts flow: then it goes away", flow.sum == 0)
	# In the game: a bale, then the same from too far away.
	w.compound.settle(w.heal)
	p.spawn_at(w.dropoff.to_global(Dropoff.PLATE), PI)
	await _until(func(): return w.reclaimer._bales.is_empty() and hud._flow.sum == 0 and hud._flow.sparks.is_empty(), 8)
	var fire := w.reclaimer.to_global(Reclaimer.FIRE)
	var burned := []
	var note := func(watts: float, at: Vector3): burned.append([watts, at, hud._flow.sparks.size()])
	w.reclaimer.burned.connect(note)
	w.reclaimer.bale(2, .5, 6.0)
	await _until(func(): return not burned.is_empty(), 5)
	_check("watts flow: a bale in the fire sends sparks from there", burned.size() == 1 and burned[0][0] == 6.0 and burned[0][1].is_equal_approx(fire) and burned[0][2] == 5)
	_check("reclaimer: the coil fires when the bale pays out", w.reclaimer._arcs.visible and w.reclaimer._pulse > 0)
	var from := WattsFlow.seen(p.cam.cam, fire)
	_check("watts flow: which start where the player sees it %s" % from, from.x > .1 and from.x < .9 and from.y > .1 and from.y < .9 and hud._flow.sparks.all(func(s): return s.from.distance_to(from) < .05))
	await _until(func(): return hud._flow.sparks.is_empty(), 3)
	_check("reclaimer: the discharge ends", w.reclaimer._pulse == 0 and not w.reclaimer._arcs.visible)
	_check("watts flow: and add up beside the total", absf(hud._flow.sum - 6) < .001)
	var cam := p.cam.cam
	var behind := cam.to_global(Vector3(-3, 0, 5))
	_check("watts flow: what is out of sight is at the edge on its side", WattsFlow.seen(cam, behind) == Vector2(0, .5) and WattsFlow.seen(cam, cam.to_global(Vector3(3, 0, 5))) == Vector2(1, .5) and WattsFlow.seen(cam, cam.to_global(Vector3(50, 0, -5))).x == 1)
	await _until(func(): return hud._flow.sum == 0, 5)
	p.spawn_at(w.reclaimer.position + Vector3(0, 0, -WattsFlow.REACH - 15), 0)
	burned.clear()
	w.reclaimer.bale(2, .5, 6.0)
	await _until(func(): return not burned.is_empty(), 5)
	_check("watts flow: nothing flies to a player who is far away", burned.size() == 1 and burned[0][2] == 0 and hud._flow.sum == 0)
	w.reclaimer.burned.disconnect(note)
	p.spawn_at(p.base_spot(), 0)
	await _frames(3)


## The machine beside the line, and its gate.
func _composter_stands(line: SortBelt) -> void:
	var w: CityWorld = main.world
	var it: Composter = line.plants.composter
	var gate: Dictionary = line.gates.filter(func(g): return g.stream == "organics")[0]
	_check("composter: is not there before it is built", not it.visible and gate.state == Compound.MISSING)
	_check("composter: has no bodies, and a brick for each place", it.find_children("*", "CollisionObject3D", true, false).is_empty() and it.blocks.size() == Data.machines.composter.storage)
	Game.compound.machines.composter = Game.new_machine()
	Game.compound.lanes.organics = "machine"
	await _until(func(): return gate.flap.rotation.z < -1.8, 3)
	it.settle()
	_check("composter: stands there once it is built, with an open gate", it.visible and gate.state == Compound.OPEN and it.state == Composter.IDLE and _on_rack(line) == 0)
	w.press_add(0, 50.0)
	await _frames(3)
	var turned := it._drum.rotation.z
	await _frames(5)
	_check("composter: its drum turns while a batch runs", it.state == Composter.RUNS and it._drum.rotation.z > turned and is_equal_approx(Game.compound.machines.composter.load, 20))
	Game.compound.machines.composter.batch = Data.machines.composter.seconds - .01
	await _frames(5)
	_check("composter: a brick comes out", _on_rack(line) == 1 and Game.compound.machines.composter.blocks.size() == 1)
	await _until(func(): return it._slide == 0, 3)
	_check("composter: and slides onto the rack", it.blocks[0].position.is_equal_approx(it.place(0)))
	while Game.compound.machines.composter.blocks.size() < it.blocks.size():
		Game.compound.machines.composter.blocks.append({"units": 20.0, "watts": 15.0})
	await _until(func(): return gate.flap.rotation.z == 0, 3)
	var queued := w.compound.queued
	w.press_add(0, 10.0)
	_check("composter: a full rack stops it and shuts the gate, and organics burn", it.state == Composter.FULL and gate.state == Compound.FULL and gate.flap.rotation.z == 0 and _on_rack(line) == 12 and absf(w.compound.queued - queued - 10) < .001)
	Game.compound.machines.erase("composter")
	Game.compound.lanes.organics = "half"
	await _frames(3)


## Scrap comes in at the Drop-off machine, rides the belt past the machines, and burns in the Reclaimer at its end.
func _yard() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var c := w.compound
	var line := w.sort_belt
	var drop := w.yard.affine_inverse() * w.dropoff.to_global(Dropoff.MOUTH)
	var press := w.yard.affine_inverse() * w.reclaimer.to_global(Reclaimer.MOUTH)
	_check("yard: the belt runs from below the Drop-off machine into the Reclaimer", absf(drop.x) < .1 and absf(press.z - Yard.AXIS) < .1 and drop.z > SortBelt.START and drop.z < SortBelt.START + .6 and press.x > Yard.END and press.x < Yard.END + 1.0
		and Data.yard.bays.all(func(b): return b.z > drop.z and b.z < Yard.TURN))
	var ends := [SortBelt.on_line(0).origin, SortBelt.on_line(SortBelt.LENGTH).origin]
	_check("yard: it is twice as long as in v0.43 (%.1f m), without a gap in its turn" % SortBelt.LENGTH, SortBelt.LENGTH > 22 and ends[0].is_equal_approx(Vector3(0, SortBelt.TOP, Yard.START)) and ends[1].is_equal_approx(Vector3(Yard.END, SortBelt.LIP, Yard.AXIS))
		and range(int(SortBelt.LENGTH * 10)).all(func(k): return absf(SortBelt.on_line(k * .1).origin.distance_to(SortBelt.on_line(k * .1 + .1).origin) - .1) < .005))
	_check("yard: a full belt has pieces to spare", SortBelt.GAP * SortBelt.POOL > SortBelt.RIDE)
	_check("yard: the machines are larger than their models, and stand in their bays", [w.dropoff, w.reclaimer].all(func(n): return is_equal_approx(n.scale.x, Yard.SIZE)) and Yard.SIZE >= 1.4 and Data.yard.bays.all(func(b):
		return b.machine == "" or line.plants[b.machine].position.is_equal_approx(Vector3(b.side * Yard.BAY_X, 0, b.z)) and is_equal_approx(line.plants[b.machine].scale.x, Yard.SIZE)))
	_charging_ring()
	_bays_are_open(line)
	_check("yard: signs on the bays without a machine", line.bays.size() == Data.yard.bays.size() and line.bays.values().all(func(n): return n.visible))
	# The helper robots of earlier checks stand still, or one could deliver before HOD-7 does.
	main.bots.process_mode = PROCESS_MODE_DISABLED
	# Only the steel plate takes scrap.
	Game.compound = Game.clean_compound({})
	c.settle(w.heal)
	Game.recompute()
	Game.stat.press = 1000.0
	p.hopper.fill(0)
	p.spawn_at(w.reclaimer.to_global(Reclaimer.HEARTHS[0]), 0)
	p.battery = Game.stat.battery * .5
	await _frames(5)
	_check("yard: the Reclaimer charges the robot without unloading", p.unloader.spot() == Vector3.INF and p.near_base and p.battery > Game.stat.battery * .5)
	# Pieces of earlier deliveries would still fall into the Reclaimer.
	await _until(func(): return line.running and _units(line._waiting.values()) <= .01 and not line.pieces.any(func(n): return n.visible), 30)
	p.spawn_at(w.dropoff.to_global(Dropoff.PLATE), 0)
	p.hopper[2] = 1.0
	p.carried = 1.0
	await _frames(3)
	_check("yard: the plate leads to the mouth of the Drop-off machine", p.near_base and p.unloader.spot().is_equal_approx(w.dropoff.to_global(Dropoff.MOUTH)))
	var chewed := w.reclaimer._chew
	await _until(func(): return c.queued > 0, 5)
	var ride := Time.get_ticks_msec()
	var watts := Game.watts
	_check("yard: an armful lands on the belt and not in the Reclaimer", c.queued >= .99 and c.waiting() < .001 and w.dropoff._due > 0 and w.reclaimer._chew <= chewed and w.reclaimer._meals.is_empty())
	# A save while it rides. Loading it puts the scrap at the mouth of the Reclaimer.
	var known := Game.compound.duplicate(true)
	main.store(false)
	Game.compound = Game.clean_compound(JSON.parse_string(FileAccess.get_file_as_string(Game.save_path)).compound)
	var later := Compound.new()
	later.restore()
	_check("yard: a save has what rides on the belt", absf(later.queued - c.queued) < .001 and absf(later.waiting() - c.queued) < .001)
	Game.compound = known
	await _until(func(): return line.pieces.any(func(n): return n.visible), 2)
	var bays: Array = Data.yard.bays.map(func(b): return b.z)
	var passed := {}
	var turns := false
	var climbs := false
	var end := Time.get_ticks_msec() + 12000
	while c.waiting() < .001 and c._paid <= 0 and Time.get_ticks_msec() < end:
		for n in line.pieces:
			if n.visible:
				for z in bays:
					if absf(n.position.z - z) < 1.0 and absf(n.position.x) < SortBelt.HALF:
						passed[z] = true
				turns = turns or absf(n.position.z - Yard.AXIS) < SortBelt.HALF and n.position.x > Yard.BEND
				climbs = climbs or n.position.y > SortBelt.TOP + .5
		await get_tree().process_frame
	var took := (Time.get_ticks_msec() - ride) / 1000.0
	_check("yard: it rides past every bay, around the turn and up to the Reclaimer (%d rows, %.1f s)" % [passed.size(), took], passed.size() == 4 and turns and climbs and absf(took - SortBelt.RIDE) < 1.0)
	await _until(func(): return c.queued <= .001 and c._paid <= 0, 5)
	_check("yard: which turns it into Watts", c.queued <= .001 and Game.watts > watts + Game.unit_value("metals", w.heal) * .9)
	await _until(func(): return not line.pieces.any(func(n): return n.visible), 5)
	_check("yard: and leaves the belt empty", not line.pieces.any(func(n): return n.visible))
	# Settling pays what rides, once.
	Game.stat.press = 0.0
	w.press_add(2, 10.0)
	watts = Game.watts
	c.settle(w.heal)
	var paid := Game.watts - watts
	c.press(60, w.heal)
	_check("yard: leaving the city pays for what is still on the belt, once", absf(paid - Game.recycling_value(10 * Game.unit_value("metals", w.heal))) < .01 and c.queued == 0 and c.waiting() == 0 and c._paid == 0)
	main.bots.process_mode = PROCESS_MODE_INHERIT
	# A helper robot from the far side of the Reclaimer brings its load around the line.
	main.bots._add("picker", 9)
	var bot: BotManager.Bot = main.bots.bots[-1]
	bot.position = w.reclaimer.to_global(Vector3(.5, 0, 6))
	bot.load_[2] = Game.stat.bot_bin
	bot.amount = Game.stat.bot_bin
	bot.state = "home"
	Game.stat.bot_speed = 3.0
	var from := bot.position.distance_to(bot.home())
	await _until(func(): return bot.amount <= 0, 25)
	_check("yard: a Picker Bot finds the tray of the Drop-off machine from behind the Reclaimer (%.0f m), beside the plate" % from, bot.amount <= 0 and bot.position.distance_to(w.dropoff.tray(bot.index)) < 1.7 and c.queued >= Game.stat.bot_bin * .99
		and not w.dropoff.on_plate(w.dropoff.tray(bot.index)))
	main.bots.bots.erase(bot)
	bot.queue_free()
	c.settle(w.heal)
	# Scrap that an older version left where a machine stands now lies beside the line.
	var state: Dictionary = Game.city_state()
	var had: Array = state.get("bundles", [])
	_check("yard: whatever is moved from under the base lands on free ground", _spots_beside().all(func(q): return Yard.beside(q[1]).is_equal_approx(q[1]) and q[0].distance_to(q[1]) < 8.0))
	var there := w.yard * Vector3(-1.2, 0, 1.0)
	state.bundles = [[there.x, there.z, 0.0, 0.0, 4.0, 0.0, 0.0]]
	var before := w.bundles.all.size()
	w.bundles.restore()
	var b: ScrapBundles.Bundle = w.bundles.all[-1]
	_check("yard: scrap of an old save is moved out of the machines", w.bundles.all.size() == before + 1 and b.units[2] == 4 and not Yard.LINE.has_point(Vector2((w.yard.affine_inverse() * b.position).x, (w.yard.affine_inverse() * b.position).z)))
	w.bundles.all.erase(b)
	b.queue_free()
	state.bundles = had
	Game.recompute()
	Game.stat.press = 0.0


## Places all over the base, each with where Yard.beside() puts it.
func _spots_beside() -> Array:
	var out := []
	for x in range(-6, 16):
		for z in range(-10, 13):
			var at := Vector3(x + .1, 0, z + .1)
			out.append([at, Yard.beside(at)])
	return out


## Charging covers the whole compound up to the lit edge.
func _charging_ring() -> void:
	var ring: ChargeZone = main.world.charge
	_check("ring: all four floodlight masts fit inside", Court.MASTS.all(func(at): return ring.holds(main.world.yard * at)))
	var edge := func(k: int) -> bool:
		var dir := Vector3(cos(k * PI / 4), 0, sin(k * PI / 4))
		return ring.holds(ring.middle + dir * (ring.radius - .1)) and not ring.holds(ring.middle + dir * (ring.radius + .1))
	_check("ring: the lit edge bounds the charge area and the plate fits inside", ring.radius == Data.CHARGE_R and range(8).all(edge)
		and ring.holds(main.world.dropoff.to_global(Dropoff.PLATE + Vector3(Dropoff.PLATE_HALF.x, 0, -Dropoff.PLATE_HALF.y))))


## Every rack, free bay, hearth and the desk can be reached: a robot fits there.
func _bays_are_open(line: SortBelt) -> void:
	var w: CityWorld = main.world
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = SphereShape3D.new()
	q.shape.radius = .6
	q.exclude = main.players.map(func(p): return p.get_rid())
	var shut := []
	var spots := {"desk": line.to_global(SortBelt.DESK), "north hearth": w.reclaimer.to_global(Reclaimer.HEARTHS[1]), "south hearth": w.reclaimer.to_global(Reclaimer.HEARTHS[0])}
	for b in Data.yard.bays:
		spots[b.id] = line.to_global(Vector3(b.side * (Yard.BAY_X + 2.8), 0, b.z))
		spots[b.id + " inside"] = line.to_global(Vector3(b.side * (Yard.BAY_X + .3), 0, b.z))
	for id in spots:
		var at: Vector3 = spots[id]
		q.transform.origin = Vector3(at.x, w.height_at(at.x, at.z) + 1.0, at.z)
		if not w.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			shut.append(id)
	_check("yard: a robot fits at every bay, both hearths and the desk %s" % [shut], shut.is_empty())


## The gates follow the settings and the machines, and the pieces follow the gates.
func _belt_gates(line: SortBelt) -> void:
	var p: Player = main.player
	p.spawn_at(p.base_spot(), 0)
	await _until(func(): return line.running, 3)
	var steel: Dictionary = line.gates.filter(func(g): return g.stream == "steel")[0]
	var angle := func(): return steel.flap.rotation.z
	Game.compound.machines.foundry = Game.new_machine()
	Game.compound.lanes.steel = "machine"
	await _until(func(): return angle.call() < -1.8, 3)
	_check("sorter: a gate opens to a machine with room", steel.state == Compound.OPEN and angle.call() < -1.8)
	main.world.press_add(2, 40.0)
	await _until(func(): return line.pieces.any(func(n): return n.visible and absf(n.position.x) > .4), 8)
	_check("sorter: caught pieces leave through it, in the colour of the station", line.pieces.any(func(n): return n.visible and n.position.x * steel.side > .4 and n.material_overlay == line._glow.steel))
	Game.compound.lanes.steel = "burn"
	await _until(func(): return angle.call() == 0, 3)
	_check("sorter: Burn shuts the gate", steel.state == Compound.SHUT and angle.call() == 0)
	Game.compound.lanes.steel = "machine"
	Game.compound.machines.foundry.buffer.steel = 120.0
	await _frames(3)
	_check("sorter: so does a full machine", steel.state == Compound.FULL and angle.call() == 0)
	Game.compound.machines.erase("foundry")


## The Compound screen: from the desk at the line, and from the pause menu.
func _compound_screen() -> void:
	var w: CityWorld = main.world
	var p: Player = main.player
	var menus: Menus = main.menus
	var lesson := Game.tutorial
	Game.tutorial = 7
	Game.compound.lanes.steel = "half"
	Game.stat.relay = 1
	p.spawn_at(p.base_spot(), 0)
	await _frames(20)
	_check("compound screen: the steel plate still offers travel", p.interact.best.get("text") == "Travel")
	p.spawn_at(w.sort_belt.to_global(SortBelt.DESK), 0)
	await _frames(20)
	_check("compound screen: at the desk it goes before travel", not p.travel.offer().is_empty() and SortBelt.PRIORITY > PadTravel.PRIORITY and p.interact.best.get("text") == "Compound" and main.hud._hint.ends_with("]  Compound"))
	_check("compound screen: nobody unloads at the desk", p.unloader.spot() == Vector3.INF)
	await _press(JOY_BUTTON_X)
	_check("compound screen: Interact opens it and stops the city", menus.stack == ["compound"] and get_tree().paused and not p.travel.open)
	if menus.stack != ["compound"]:
		return
	var find := func() -> CompoundScreen: return menus._root.find_children("*", "CompoundScreen", true, false)[0]
	var screen: CompoundScreen = find.call()
	var on := func(s: String) -> bool: return find.call().lanes.has(s) and find.call().lanes[s].button.has_focus()
	var at := func(id: String) -> bool: return not find.call().rows[id].built and find.call().rows[id].button.has_focus()
	var tags := func(it: Dictionary) -> Array: return it.tags.get_children().map(func(t): return t.get_child(0).text)
	var short := func(it: Dictionary) -> Array: return it.tags.get_children().map(func(t): return t.get_child(0).get_theme_color("font_color") == UiKit.WARN.lightened(.2))
	var text := func(id: String) -> Array: return ["state", "input", "batch", "rack"].map(func(k): return find.call().rows[id][k].text)
	var watts := Game.watts
	var chips := Game.chips
	Game.watts = 10
	Game.chips = 0
	screen.refresh()
	_check("compound screen: a row for each machine, starting on the first", screen.rows.keys() == ["composter", "foundry", "shredder", "glass_furnace", "disassembler"] and at.call("composter"))
	_check("compound screen: no lane settings while there is no machine", screen.lanes.is_empty() and not "Change setting" in menus._foot.text)
	_check("compound screen: no machine, so all Watts burn", screen._sum.text.begins_with("Machines get 0% of your Watts, 100% burn"))
	_check("compound screen: price tags turn red when short", tags.call(screen.rows.foundry) == ["800 W", "4 Chips"] and short.call(screen.rows.foundry) == [true, true])
	_check("compound screen: the line at the bottom says what is missing", screen.detail.text == "20 units become a compost brick in 20 s.      Needs 400 W.")
	await _press(JOY_BUTTON_A)
	_check("compound screen: without the Watts the Composter cannot be built", Game.compound.machines.is_empty() and Game.watts == 10 and at.call("composter"))
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("compound screen: down goes to the next machine, and opens no map", at.call("foundry") and menus.stack == ["compound"] and "metal ingot" in screen.detail.text)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check("compound screen: right changes no hidden setting", at.call("foundry") and Game.compound.lanes.steel == "half")
	# The settings of the lanes.
	Game.compound.machines.foundry = Game.new_machine()
	screen.refresh()
	_check("compound screen: a machine shows the lanes that feed it", screen.lanes.keys() == ["steel", "nonferrous"] and screen.rows.foundry.built)
	screen.rows.composter.button.grab_focus()
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("compound screen: down leads into its first lane", on.call("steel") and "Change setting" in menus._foot.text
		and screen.detail.text == "Drum magnet catches 60%: 30% to the Foundry, 70% burned.")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check("compound screen: right turns Half into Machine", Game.compound.lanes.steel == "machine" and on.call("steel") and screen.lanes.steel.text.text == "<  MACHINE  >"
		and "60% to the Foundry, 40% burned" in screen.detail.text)
	await _press(JOY_BUTTON_DPAD_LEFT)
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check("compound screen: left goes back, to Burn", Game.compound.lanes.steel == "burn" and Game.compound.lanes.organics == "half" and "0% to the Foundry, 100% burned" in screen.detail.text)
	await _key(KEY_DOWN)
	await _key(KEY_RIGHT)
	_check("compound screen: the arrow keys do the same", on.call("nonferrous") and Game.compound.lanes.nonferrous == "machine")
	await _press(JOY_BUTTON_DPAD_DOWN)
	var below: bool = at.call("shredder")
	await _press(JOY_BUTTON_DPAD_UP)
	_check("compound screen: down leaves the lanes, and up comes back", below and on.call("nonferrous"))
	Game.compound.machines.foundry.buffer = {"steel": 60.0, "nonferrous": 60.0}
	screen.refresh()
	_check("compound screen: says that a full machine lets all burn", screen.detail.text == "Eddy-current separator catches 60%: the Foundry is full, so all of it burns."
		and screen.rows.foundry.input_bar.parts.map(func(q): return q[0]) == [.5, .5])
	Game.compound.machines.foundry = _some_compost("steel")
	for _i in 10:
		Game.compound.machines.foundry.blocks.append({"units": 20.0, "watts": 15.0})
	Game.compound.machines.foundry.load = 0.0
	screen.refresh()
	_check("compound screen: shows a full rack", text.call("foundry") == ["Rack full", "Input 7 / 120", "Batch stopped", "Rack 12 / 12      177 W"] and screen.rows.foundry.rack_bar.filled == 12)
	screen.install.button.grab_focus()
	_check("compound screen: a Core takes the Disassembler first", tags.call(screen.core) == ["Disassembler", "12 Chips"] and short.call(screen.core) == [true, true])
	Game.compound.machines.erase("foundry")
	# Building the Composter.
	# The city resumes during _press(). Passive income can land before the button is released.
	var balances := {}
	var record_purchase := func(id: String): balances[id] = Game.watts
	w.machine_bought.connect(record_purchase)
	Game.watts = 450
	screen.refresh()
	_check("compound screen: without a machine its lanes are gone again", screen.lanes.is_empty() and short.call(screen.rows.composter) == [false])
	screen.rows.composter.button.grab_focus()
	await _press(JOY_BUTTON_A)
	var stands: Plant = w.sort_belt.plants.composter
	_check("compound screen: the Composter costs exactly 400 W", balances.get("composter") == 50)
	_check("compound screen: A builds it and closes the screen, and the camera goes to watch it arrive", Game.compound.machines.has("composter") and not menus.is_open()
		and not get_tree().paused and p.flight != null and stands.arrival != null and not stands.visible)
	await _until(func(): return p.flight == null or p.flight.can_skip(), 3)
	await _press(JOY_BUTTON_A)
	_check("compound screen: any button skips to the finished machine", stands.visible and p.flight != null and p.flight._legs.has("back") and not menus.is_open())
	await _until(func(): return p.flight == null, 3)
	_check("compound screen: and the player has the controls again", p.flight == null and not p.locked() and not p._air)
	main._open_screen("compound")
	await _frames(3)
	screen = find.call()
	_check("compound screen: opens again on the lane of the Composter", on.call("organics") and screen.detail.text == "Trommel and air knife catches 60%: 30% to the Composter, 70% burned.")
	_check("compound screen: shows an empty Composter", text.call("composter") == ["Needs scrap", "Input 0 / 120", "Batch of 20 units", "Rack 0 / 12      0 W"] and screen.rows.composter.rack_bar.slots == 12)
	Game.compound.machines.composter = _some_compost()
	screen.refresh()
	_check("compound screen: shows its input, batch and bricks", text.call("composter") == ["Running", "Input 7 / 120", "Batch 1 of 20 s", "Rack 2 / 12      27 W"] and screen.rows.composter.rack_bar.filled == 2
		and is_equal_approx(screen.rows.composter.batch_bar.parts[0][0], .075) and screen.detail.text.ends_with("Burn its blocks at the Reclaimer for Watts."))
	screen.install.button.grab_focus()
	Game.compound.machines.erase("composter")
	# The other machines, in the order of their price.
	balances.clear()
	Game.watts = 1e4
	Game.chips = 2
	screen.refresh()
	screen.rows.disassembler.button.grab_focus()
	_check("compound screen: shows the Chips, and what is short", screen._chips.text == "2 Chips" and short.call(screen.rows.foundry) == [false, true] and tags.call(screen.rows.disassembler) == ["3.20K W", "3 Chips"]
		and screen.detail.text == "10 units become a crate of parts and 1 Chip in 25 s.      Needs 3 Chips.")
	Game.chips = 21
	screen.refresh()
	for id in screen.rows.keys():
		screen.rows[id].button.grab_focus()
		var due: float = Game.watts - Data.machines[id].cost
		await _press(JOY_BUTTON_A)
		var closed: bool = not menus.is_open() and p.flight != null
		p.flight.skip()
		await _until(func(): return p.flight == null, 3)
		main._open_screen("compound")
		await _frames(3)
		screen = find.call()
		_check("compound screen: builds the %s, and shows it when it opens again" % id, closed and Game.compound.machines.has(id) and balances.get(id) == due and screen.rows[id].built)
	w.machine_bought.disconnect(record_purchase)
	_check("compound screen: all five take %d Chips" % (21 - Game.chips), Game.chips == 0 and screen._chips.text == "0 Chips")
	var seen := []
	screen.lanes.organics.button.grab_focus()
	for _i in 6:
		seen.append(screen.lane())
		await _press(JOY_BUTTON_DPAD_DOWN)
	_check("compound screen: down goes through all six lanes to the OS", seen == Data.lanes.keys() and screen.install.button.has_focus())
	# The OS and the Cores.
	var had := [Game.cores, Game.os]
	Game.cores = 1
	Game.os = 1
	Game.chips = 0
	screen.refresh()
	_check("compound screen: shows the Cores, and what is short", screen._cores.text == "1 Core" and screen.install.text.text == "Install OS 2" and tags.call(screen.install) == ["2 Cores"] and short.call(screen.install) == [true]
		and screen.detail.text == "Stations catch 70% instead of 60%, and more robot ranks.      Needs 2 Cores." and tags.call(screen.core) == ["12 Chips"] and short.call(screen.core) == [true])
	await _press(JOY_BUTTON_A)
	_check("compound screen: without the Cores the OS stays", Game.os == 1 and Game.cores == 1)
	Game.chips = Data.CORE_CHIPS
	screen.refresh()
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check("compound screen: right leads to the button that assembles a Core", screen.core.button.has_focus())
	await _press(JOY_BUTTON_A)
	_check("compound screen: A assembles it", Game.cores == 2 and Game.chips == 0 and short.call(screen.core) == [true] and screen._cores.text == "2 Cores")
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check("compound screen: left goes back to the OS", screen.install.button.has_focus())
	await _press(JOY_BUTTON_A)
	_check("compound screen: A installs OS 2, and every station catches more", Game.os == 2 and Game.cores == 0 and "catch 80% instead of 70%" in screen.detail.text)
	await _press(JOY_BUTTON_DPAD_UP)
	_check("compound screen: up leads back to the last lane", on.call("ewaste") and "catches 70%: 35% to the Disassembler, 65% burned" in screen.detail.text)
	# The longest line there is, to see whether all fits.
	Game.compound.machines.disassembler = _some_compost("ewaste")
	screen.refresh()
	Game.os = 4
	screen.refresh()
	screen.install.button.grab_focus()
	_check("compound screen: the newest OS is the end", screen.install.text.text == "OS 4, the newest" and tags.call(screen.install).is_empty() and screen.detail.text == "Stations catch 90%.")
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("compound screen: down ends on Back", get_viewport().gui_get_focus_owner().text == "Back")
	screen.lanes.ewaste.button.grab_focus()
	var need := screen.get_combined_minimum_size()
	_check("compound screen: fits on a 1080p screen (%d high, %d wide)" % [need.y, need.x], need.y < 900 and need.x <= CompoundScreen.WIDE)
	var small := menus._root.find_children("*", "Label", true, false).filter(func(l): return l.get_theme_font_size("font_size") < 24)
	_check("compound screen: no text under 24 px", small.is_empty())
	Game.cores = had[0]
	Game.os = had[1]
	Game.compound.machines.clear()
	Game.watts = watts
	Game.chips = chips
	p.dash_cd = 0
	await _press(JOY_BUTTON_B)
	_check("compound screen: B closes it", not menus.is_open() and not get_tree().paused and p.dash_cd <= 0)
	await _tap("pause")
	for b in menus._buttons():
		if b.text == "Compound":
			b.pressed.emit()
	_check("compound screen: opens from the pause menu", menus.stack == ["pause", "compound"])
	await _press(JOY_BUTTON_B)
	_check("compound screen: and leads back there", menus.stack == ["pause"] and get_tree().paused)
	await _press(JOY_BUTTON_B)
	p.spawn_at(p.base_spot(), 0)
	Game.tutorial = lesson
	Game.recompute()
	Game.stat.press = 0.0


## The settings are open, with a controller in use.
func _settings_tabs() -> void:
	var t: SettingsTabs = main.menus._root.find_children("*", "SettingsTabs", true, false)[0]
	var user: Dictionary = Game.settings.duplicate()
	var known := {}
	var small: Array[String] = []
	var silent: Array[String] = []
	var sizes := {}
	t.turn_to(SettingsTabs.TABS.size() - 1)
	for i in SettingsTabs.TABS.size():
		await _press(JOY_BUTTON_RIGHT_SHOULDER)
		_check("settings: RB opens tab %d on its first setting" % i, t.tab == i and get_viewport().gui_get_focus_owner() == t._page.get_child(1))
		for s in t._rows():
			known[s[0]] = true
			t._page.find_child(s[0], true, false).grab_focus()
			await _frames(1)
			if t._help.text != s[2] or t._help.text == "":
				silent.append(s[0])
			var panel: Control = t.get_parent().get_parent()
			sizes[panel.size] = true      # a line of help that is too long would widen it
		for c in main.menus._root.find_children("*", "Control", true, false):
			if (c is Label or c is Button) and c.text != "" and c.get_theme_font_size("font_size") < 26:
				small.append(c.text)
	_check("settings: every setting has its help %s" % [silent], silent.is_empty())
	_check("settings: all text is at least 26 px %s" % [small], small.is_empty())
	_check("settings: the panel fits the screen and keeps its size %s" % [sizes.keys()], sizes.size() == 1 and sizes.keys()[0].y < 1000)
	var lost := Game.DEFAULT_SETTINGS.keys().filter(func(k): return not known.has(k) and k != "scale")
	_check("settings: every saved setting is on a tab %s" % [lost], lost.is_empty() and known.keys().all(func(k): return Game.DEFAULT_SETTINGS.has(k)))

	t.turn_to(0)
	var i2: int = Sfx._i2
	t._page.find_child("music", true, false).value = .5
	_check("settings: music plays no sample", Sfx._i2 == i2)
	t._page.find_child("sfx", true, false).value = .5
	_check("settings: sound effects play one as they change", Sfx._i2 != i2 and Sfx._p2[Sfx._i2].stream in Sfx._banks.hit_metal and _volumes_kept())

	t.turn_to(2)
	var rumble: CheckButton = t._page.find_child("rumble", true, false)
	rumble.button_pressed = false
	Input.stop_joy_vibration(Controls.pad_id)
	rumble.button_pressed = true
	_check("settings: Rumble shakes the controller when turned on", Input.get_joy_vibration_strength(Controls.pad_id).length() > 0)
	Input.stop_joy_vibration(Controls.pad_id)
	rumble.button_pressed = false
	_check("settings: and not when turned off", Input.get_joy_vibration_strength(Controls.pad_id) == Vector2.ZERO)

	for b: Button in main.menus._buttons():
		if b.text == "Reset this tab":
			b.grab_focus()
	await _press(JOY_BUTTON_A)
	_check("settings: Reset puts back this tab only", Game.settings.rumble and t._page.find_child("rumble", true, false).button_pressed and Game.settings.sfx == .5)
	_check("settings: and keeps the focus", get_viewport().gui_get_focus_owner().text == "Reset this tab")

	# An older file still holds two settings that did nothing.
	var had := FileAccess.get_file_as_string(Game.SETTINGS) if FileAccess.file_exists(Game.SETTINGS) else ""
	FileAccess.open(Game.SETTINGS, FileAccess.WRITE).store_string('{"gyro": true, "hold_punch": false, "shake": 0.3}')
	Game.load_settings()
	_check("settings: an old file loads without the dead ones", Game.settings.shake == .3 and not Game.settings.has("gyro") and not Game.settings.has("hold_punch"))
	if had != "":
		FileAccess.open(Game.SETTINGS, FileAccess.WRITE).store_string(had)
	else:
		DirAccess.remove_absolute(Game.SETTINGS)
	Game.settings = user
	t._apply()


func _run() -> void:
	# Data sanity: every upgrade and trash type points at something real.
	for id in Data.SKILLS:
		if Game.cost(id) <= 0 and Game.core_cost(id) <= 0:
			_check("upgrade %s has a price" % id, false)
	for t in Data.trash.size():
		if not ResourceLoader.exists(Data.model_path(t)):
			_check("model for %s" % Data.trash[t].id, false)
	_compound_data()

	# The loading screen follows the real work. Frames must get through, or its bar would stand still.
	var bar: LoadScreen = main.loading
	var seen: Array[float] = []
	var watch := func(): if bar.visible and bar._settle < 0: seen.append(bar.share)
	get_tree().process_frame.connect(watch)
	var early := [false]
	bar.lifted.connect(func(): early[0] = main.menus.is_open(), CONNECT_ONE_SHOT)
	await main.to_title()
	get_tree().process_frame.disconnect(watch)
	_check("loading: hides no menu that already works", not early[0] and main.menus.is_open())
	var rising := range(1, seen.size()).all(func(k): return seen[k] >= seen[k - 1])
	_check("loading: the bar rises in steps (%d frames)" % seen.size(), seen.size() > 8 and rising and seen[0] == 0 and seen[-1] > .8)
	_check("loading: names the city and gives a tip", bar._city == Data.CITIES[Game.city] and bar.tip >= 0 and bar.share == 1)
	await _until(func(): return not bar.visible, 3)
	_check("loading: the screen goes away", not bar.visible)
	_check("title opens", main.menus.stack == ["title"])
	_check("title does not write a save", not FileAccess.file_exists(Game.save_path))
	var texts := func(): return main.menus._root.find_children("*", "Label", true, false).map(func(l): return l.text)
	_check("title names the source of the map data", texts.call().any(func(t): return Menus.MAP_CREDIT in t))
	main.menus.open("credits")
	_check("credits name the map data and link to its licence", texts.call().any(func(t): return Menus.MAP_CREDIT in t)
		and main.menus._buttons().any(func(b): return "openstreetmap.org/copyright" in b.text))
	main.menus.back()
	await get_tree().process_frame
	# Work the title screen with a controller only: New game, Split screen co-op, Settings, Controls, Credits, Quit.
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	_check("controller: A opens settings", main.menus.stack == ["title", "settings"])
	await _press(JOY_BUTTON_B)
	_check("controller: B goes back", main.menus.stack == ["title"])
	var focus := func() -> Control: return get_viewport().gui_get_focus_owner()
	_check("controller: focus returns to Settings", focus.call() is Button and focus.call().text == "Settings")
	_check("controller: prompts name the pad buttons", Controls.pad and main.menus._foot.text.contains("[A]"))
	await _press(JOY_BUTTON_A)
	# The graphics list is a popup: A opens it, B closes only the popup.
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	var list: OptionButton = main.menus._root.find_children("*", "OptionButton", true, false)[0]
	var was: int = Game.settings.quality
	list.grab_focus()
	await _press(JOY_BUTTON_A)
	_check("controller: A opens a list", list.get_popup().visible)
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_check("controller: the tabs wait for an open list", list.get_popup().visible and list.is_inside_tree())
	await _press(JOY_BUTTON_B)
	_check("controller: B closes only the list", not list.get_popup().visible and main.menus.stack == ["title", "settings"])
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_DPAD_UP)
	await _press(JOY_BUTTON_A)
	_check("controller: a list entry can be chosen", not list.get_popup().visible and Game.settings.quality == posmod(was - 1, 4))
	Game.settings.quality = was
	var bright: HSlider = main.menus._root.find_child("brightness", true, false)
	bright.grab_focus()
	var exposure: float = main.world._env.tonemap_exposure
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check("controller: Brightness lights the world behind the menu", main.world._env.tonemap_exposure > exposure and Game.settings.brightness > 1)
	main.world._apply_air(true)
	_check("the air keeps the Brightness setting", main.world._env.tonemap_exposure > exposure)
	bright.value = 1.0
	_check("Brightness 1 is the original look", is_equal_approx(main.world._env.tonemap_exposure, exposure))
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	var slider: HSlider = main.menus._root.find_child("master", true, false)
	_check("controller: LB goes back a tab, to its first setting", focus.call() == slider)
	var volume := slider.value
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check("controller: D-pad moves a slider", slider.value < volume)
	slider.value = volume
	var e := InputEventJoypadButton.new()
	e.device = 1
	e.button_index = JOY_BUTTON_DPAD_DOWN
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().create_timer(.9).timeout
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await _frames(3)
	_check("controller: a held direction keeps moving", focus.call() is Button and focus.call().text in ["Reset this tab", "Done"])
	await _settings_tabs()
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_DPAD_UP)
	await _press(JOY_BUTTON_DPAD_UP)
	await _press(JOY_BUTTON_A)
	await _until(func(): return main.state == "play" and not main._busy, 20)
	_check("controller: A starts a new game", main.state == "play")
	if main.state != "play":
		main.menus.play_new.emit()
		await _until(func(): return main.state == "play" and not main._busy)
	_check("new game starts", main.player != null and main.world.trash.ready_)
	var full: int = main.world.trash.alive_total
	# Check before physics can turn an item and change its horizontal radius.
	var initial: TrashField = main.world.trash
	var pad: ChargeZone = main.world.charge
	var pad_center := Vector2(pad.middle.x, pad.middle.z)
	_check("yard: no trash starts on the pad", range(initial.count).all(func(i): return initial.home[i].distance_to(pad_center) >= pad.radius + initial.rad[i]))
	await _opening()

	# Time capsules: hidden well, and dug free one at a time.
	var caps: Capsules = main.world.capsules
	var places := {}
	for c in caps.all:
		places[c.id] = c.position
	_check("every time capsule is buried", places.size() == main.world.def.zones.size() * Capsules.PER_ZONE and caps.all.all(func(c): return c.buried and not c.visible))
	_check("the map keeps buried capsules secret", CityMap._uncovered(main.world).is_empty())
	_survey_ok(main.world, caps.all[0])
	var cut_off := _capsules_reachable()
	_check("every time capsule can be reached on foot %s" % [cut_off], cut_off.is_empty())

	# The animated piston pins are separate meshes on both sides at every tier.
	for t in RobotParts.FIST_WIDTH.size():
		var arms: Node3D = load(RobotParts.DIR + "hod_arms_%d.glb" % t).instantiate()
		var valid := true
		for side in ["L", "R"]:
			var barrel := arms.find_child("Barrel" + side, true, false)
			var rod := arms.find_child("Rod" + side, true, false)
			valid = valid and barrel != null and rod != null and barrel.get_parent().name == "UpperArm" + side and rod.get_parent().name == "Forearm" + side
		_check("arm tier %d has both hydraulic assemblies" % t, valid)
		arms.free()
	for t in Data.trash:
		if not TrashBodies.RESPONSE.has(t.sound):
			_check("impact response for %s" % t.id, false)

	# Break the nearest small piece of trash.
	var w: CityWorld = main.world
	var p: Player = main.player
	# The headlamp follows the ground under the robot, not the city average.
	var cell := w._cell(p.position.x, p.position.z)
	var ruin := w._heal[cell]
	await _until(func(): return p.rig._lamp.light_energy > 5 and p.rig._fill.light_energy > 0, 10)
	_check("headlamp is on in ruin", p.rig._lamp.visible and p.rig._lamp.light_energy > 5 and p.rig._fill.light_energy > 0)
	var beam := func(turn: float) -> Vector3:      # where the lamp points when HOD-7 is turned this far from the view
		p.rig.rotation.y = p.cam.yaw + turn
		p.rig._aim_lamp(1.0)
		return -p.rig._lamp.global_basis.z.normalized()
	p.rig.parts.Head.rotation = Vector3.ZERO
	var aim := p.cam.aim_from() + p.cam.aim_dir() * 8.0
	var hits := true
	for turn in [-.8, 0.0, .8]:
		hits = hits and beam.call(turn).dot(p.rig._lamp.global_position.direction_to(aim)) > .99
	_check("headlamp points at the reticle", hits)
	var ahead := true
	for turn in [PI - .1, PI + .1]:
		var shine: Vector3 = beam.call(turn)
		ahead = ahead and shine.dot(-p.rig.global_basis.z) > .9
	_check("headlamp lights the way when HOD-7 runs at the camera", ahead)
	var average := w.heal
	w.heal = 1.0
	w._apply_air(true)
	var bloom := w._env.tonemap_exposure
	w.apply_quality()      # what a graphics toggle does, with the world paused
	w.apply_brightness()
	_check("Brightness keeps the exposure of a healed city", is_equal_approx(w._env.tonemap_exposure, bloom))
	w.heal = average
	w._apply_air(true)
	w.set_process(false)      # or the city mends the cell back to ruin
	w._heal[cell] = 1.0
	await _until(func(): return p.rig._dark == 0.0, 10)
	_check("headlamp goes off on healed ground", not p.rig._lamp.visible and p.rig._fill.light_energy == 0 and w.heal < .1)
	w._heal[cell] = ruin
	w.set_process(true)
	await _until(func(): return p.rig._dark == 1.0, 10)
	_check("headlamp comes back in the next ruin", p.rig._lamp.visible)
	var field := w.trash
	if field._render_cells.is_empty():
		field._build_visibility()
	var cam := p.cam.cam
	var original_view := cam.global_transform
	field._cull_groups()
	var view := cam.get_camera_transform()
	var projection := cam.get_camera_projection()
	_check("visibility cache reuses small moves and expires on travel, turns and zoom",
		field._can_reuse_view(view.translated(Vector3.RIGHT * .05), projection) and
		not field._can_reuse_view(view.translated(Vector3.RIGHT * .3), projection) and
		not field._can_reuse_view(view.rotated_local(Vector3.UP, .1), projection) and
		not field._can_reuse_view(view, Projection()))
	field._update_visibility(cam.get_frustum())
	var hidden := field._outside.duplicate()
	_check("offscreen debris compacts without losing visible slots", hidden.has(1) and _draw_slots_ok(field))
	cam.rotate_y(PI)
	field._update_visibility(cam.get_frustum())
	_check("turning restores previously hidden debris", hidden != field._outside and _draw_slots_ok(field))
	cam.global_transform = original_view
	field._update_visibility(cam.get_frustum())
	_check("camera round trip preserves draw membership", hidden == field._outside and _draw_slots_ok(field))
	_check("a distant container corner clears the lens and returns", _wreck_view(field))
	_check("indexed shards keep triangle ownership and bounds", _indexed_shards_ok(w.shards))
	_bench_route(w)
	# Removing a non-tail piece must preserve the transform of its replacement,
	# including a resting piece that won't redraw on the next physics tick.
	var scrap := w.scrap
	var a_id := scrap.spawn(Vector3.UP, Vector3.ZERO, 0, 1.0)
	var b_id := scrap.spawn(Vector3.RIGHT, Vector3.ZERO, 0, 1.0)
	var nearby := PackedInt32Array()
	nearby.resize(8)
	_check("collection honors buffer limit and ignores stale entries",
		scrap.near_into(nearby, Vector3.ZERO, 2.0, 1) == 1 and nearby[0] == a_id and
		scrap.near_into(nearby, Vector3.ZERO, .1, 8) == 0)
	var draw := scrap._mm[0]
	var original := draw.get_instance_transform(scrap.slot[b_id])
	var vacant := scrap.slot[a_id]
	var previous := draw.visible_instance_count
	var queued := scrap._motion_count
	scrap._queue_motion(b_id)
	scrap._queue_motion(b_id)
	_check("multiple physics ticks queue one scrap update", scrap._motion_count == queued + 1)
	scrap.remove(a_id)
	_check("loose scrap compacts without moving its replacement", scrap.slot[b_id] == vacant and
			draw.visible_instance_count == previous - 1 and draw.get_instance_transform(vacant).is_equal_approx(original))
	scrap._process(0.)
	_check("queued scrap survives compaction", not scrap._moving[b_id] and scrap.slot[b_id] == vacant and
			draw.get_instance_transform(vacant).is_equal_approx(original))
	scrap.remove(b_id)
	_check("loose scrap returns both slots", draw.visible_instance_count == previous - 2)
	_magnet_ok(p)
	var best := -1
	for i in w.trash.count:
		if w.trash.alive[i] and Data.trash[w.trash.type[i]].tier == 1 and (best < 0 or p.position.distance_to(w.trash.pos[i]) < p.position.distance_to(w.trash.pos[best])):
			best = i
	var at := w.trash.pos[best]
	w.trash.damage(best, 1e6, at + Vector3(1, 1, 0))
	await _frames(10)
	_check("trash breaks", w.trash.alive_total < full)
	_litter_aim()
	await _hits_ok(p)
	_streaks(p)
	await _weak_ok(p)
	await _wrecks_stay_up(p)
	_wrecks_burst(p)
	# A pile is breakable through and through, and falls when undercut.
	var sl := -1
	for i in w.trash.count:
		if w.trash.slab[i] and not w.trash.hid[i] and w.trash.heap_height(w.trash.pos[i].x, w.trash.pos[i].z) > w.trash.pos[i].y + 3.0 and (sl < 0 or w.trash.pos[i].y < w.trash.pos[sl].y) and w.trash._top_owner.has(i):
			sl = i
	if sl < 0:
		sl = w.trash.slab.find(1)
	w.trash._lift(sl)
	var pending := w.trash._pending
	w.trash._lift(sl)
	_check("overlapping terrain updates queue each cell once", pending > 0 and w.trash._pending == pending)
	var spot := w.trash.pos[sl]
	var candidates := w.trash.near(spot, 2.5, true)
	var scratch := PackedInt32Array()
	scratch.resize(w.trash.count)
	var found := w.trash.near_into(scratch, spot, 2.5, true)
	_check("reused spatial search preserves order and length", candidates == scratch.slice(0, found) and
		w.trash.near_into(scratch, Vector3(0, 10000, 0), 1) == 0)
	for i in w.trash.near(spot, 2.5, true):
		w.trash.damage(i, 1e6, spot)
	var fell := 0
	for q in 60:
		await _frames(2)
		fell = maxi(fell, w.trash.bodies.awake())
	_check("undercut pile falls (%d pieces)" % fell, fell > 0)
	_check("incremental pile heights match a full rebuild", _heights_ok(w.trash))
	# process_frame resumes after physics but before TrashField._process
	# puts newly detached pieces back into the visible draw slots.
	await get_tree().create_timer(0).timeout
	_check("draw slots after pile collapse", _draw_slots_ok(w.trash))
	var bodies := w.trash.bodies
	_check("wake pool accounts for every state", bodies.starts > 0 and
		bodies.awake() + bodies._available == TrashBodies.MAX_AWAKE + TrashBodies.HANDS)
	_check("shard pool retains its capacity", w.shards._live.size() + w.shards._pool.size() == Shards.POOL)
	var image_ok := true
	for idx in w.trash._shown.size():
		if w.trash._shown[idx] != w.trash._top_image.get_pixel(idx % w.trash._tw, idx / w.trash._tw).r:
			image_ok = false
			break
	_check("pile image matches every simulated height", image_ok)
	var wr: int = w.trash.wreck.keys()[0]
	var piece: Dictionary = w.trash.wreck[wr]
	var batch: MultiMesh = piece.batch
	var before_break := batch.visible_instance_count
	w.trash.damage(wr, 1e6, w.trash.pos[wr])
	_check("street wreckage breaks", w.trash.alive[wr] == 0)
	var slots_ok: bool = piece.slot == -1 and batch.visible_instance_count == before_break - 1
	for j in batch.visible_instance_count:
		var member: Dictionary = w._wreckage[piece.path][batch.get_meta("ids")[j]]
		slots_ok = slots_ok and member.slot == j and member.batch == batch
	_check("street wreckage keeps stable gameplay IDs after compaction", slots_ok)
	await _blasts_ok(p)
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
	p.spawn_at(w.dropoff.to_global(Dropoff.PLATE), 0)
	p.hopper[2] = p.capacity()
	p.carried = p.capacity()
	var t0 := Time.get_ticks_msec()
	await _until(func(): return p.carried < p.capacity() * .9, 8)
	_check("first armful leaves the hopper", p.carried > 0 and p.carried < p.capacity() * .9)
	_check("first haul waits for the landing", not Game.first_haul_paid)
	for q in BreakStreak.LEAST:
		w.trash.item_broken.emit(best, 1, p)
	p.streak.left = .1
	await _until(func(): return p.streak.count == 0, 3)
	_check("streak: ends and pays behind the ring of the press", p.unloader.owns_punch() and p.streak.count == 0 and p.streak._paid_t > 0)
	var extra := p.streak.paid
	await _until(func(): return p.carried <= 0, 20)
	_check("hopper empties (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0), p.carried <= 0)
	_check("first haul pays on delivery", Game.first_haul_paid)
	await _frames(2)
	_check("lessons: the first haul ends those on collecting and carrying (%d)" % Game.tutorial, Game.tutorial >= Lessons.SPEND)
	await _until(func(): return Game.watts > extra + Game.FIRST_HAUL, 8)
	_check("scrap turns into watts", Game.watts > extra + Game.FIRST_HAUL)
	await _rhythm()
	p.battery = 5
	await _until(func(): return p.battery >= Game.stat.battery, 5)
	_check("ring charges the battery", p.near_base and p.battery >= Game.stat.battery)
	Game.add_watts(5000)
	var bought := 0
	for id in Data.SKILLS:
		if Game.locked_reason(id) == "" and Game.buy(id):
			bought += 1
	_check("upgrades can be bought (%d)" % bought, bought > 0)

	await _check_goal(p)
	_check_lessons(p)
	await _weight_ok(p)
	await _living_mix(p)
	Game.add_watts(5000)
	main.tree.cur = "b_mem"
	var cheap := Game.ready_upgrades()
	await _tap("upgrades")
	_check("upgrade screen opens and pauses", main.tree.visible and get_tree().paused)
	_check("the web opens on the cheapest upgrade that is ready", main.tree.cur == cheap[0] and cheap.all(func(id): return Game.cost(id) >= Game.cost(cheap[0])))
	await _tap("ui_tab_left")
	_check("cycle back wraps to the last ready upgrade", main.tree.cur == cheap.back() and main.tree._goal == main.tree.pos[cheap.back()])
	await _tap("ui_tab_right")
	_check("cycle forward wraps to the cheapest ready upgrade", main.tree.cur == cheap.front())
	var saved_watts := Game.watts
	Game.watts = 0
	await _tap("ui_tab_right")
	_check("cycling with nothing ready keeps focus", main.tree.cur == cheap.front())
	Game.watts = saved_watts
	var show: UpgradeShow = main.tree.show_
	Game.add_watts(1e6)
	main.tree.cur = "c_batt"
	main.tree.buy()
	await _frames(3)
	_check("popup shows the old robot first", show.visible and not show.swapped and show._before.visible and not show._after.visible)
	await _until(func(): return show.swapped, 8)
	_check("popup shows the upgraded robot next", show._after.visible and not show._before.visible)
	await _tap("ui_cancel")
	await _until(func(): return not show.visible, 3)
	_check("cancel closes only the popup", not show.visible and main.tree.visible)
	_check_looks(show)
	_check_picker()
	await _tap("ui_cancel")
	await _frames(5)
	_check("upgrade screen closes", not main.tree.visible and not get_tree().paused)
	# On a controller, walking and jumping share the stick and button of the web.
	var ranks := Game.skills.duplicate()
	var opens_on := Game.ready_upgrades()[0]
	_stick(JOY_AXIS_LEFT_Y, -1, 0)
	var jump := InputEventJoypadButton.new()
	jump.button_index = JOY_BUTTON_A
	jump.pressed = true
	Input.parse_input_event(jump)
	await _frames(3)
	await _press(JOY_BUTTON_BACK)
	await get_tree().create_timer(1.2).timeout
	_check("a held stick and jump button do nothing in the web", main.tree.visible and main.tree.cur == opens_on and Game.skills == ranks)
	jump = jump.duplicate()
	jump.pressed = false
	Input.parse_input_event(jump)
	_stick(JOY_AXIS_LEFT_Y, 0, 0)
	await _frames(3)
	jump = jump.duplicate()
	jump.pressed = true
	Input.parse_input_event(jump)
	await get_tree().create_timer(1.2).timeout
	jump = jump.duplicate()
	jump.pressed = false
	Input.parse_input_event(jump)
	await _frames(3)
	_check("holding the button in the web buys further ranks", Game.rank(opens_on) > ranks.get(opens_on, 0) + 1)
	main.tree.close()
	await _until(func(): return not p._air, 3)      # that button made it jump before the web opened
	await _until(func(): return p.rig._ranks == Evolution.bought(true), 5)
	_check("the robot in play wears the new parts", p.rig._ranks.c_batt == Game.rank("c_batt") and p.rig.parts.Torso.has_node("Fit"))
	await _tap("pause")
	_check("pause menu opens", main.menus.is_open() and get_tree().paused)
	await _tap("ui_cancel")
	await _frames(5)
	_check("pause menu closes", not main.menus.is_open() and not get_tree().paused)
	var dash: float = Game.stat.dash
	Game.stat.dash = 1
	p.dash_cd = 0
	await _press(JOY_BUTTON_START)
	await _press(JOY_BUTTON_B)
	_check("controller: B closes the pause menu without a dash", not main.menus.is_open() and not get_tree().paused and p.dash_cd <= 0)
	await _press(JOY_BUTTON_B)
	_check("controller: B dashes in play", p.dash_cd > 0)
	Game.stat.dash = dash
	await _press(JOY_BUTTON_START)
	await _press(JOY_BUTTON_A)
	_check("controller: A resumes without a jump", not main.menus.is_open() and not get_tree().paused and not p._air)
	Input.joy_connection_changed.emit(Controls.pad_id, false)
	await _frames(3)
	_check("controller: losing the pad pauses the game", main.menus.stack == ["pause"] and get_tree().paused)
	_check("controller: after a disconnect prompts follow the remaining devices", Controls.pad == (not Input.get_connected_joypads().is_empty()))
	await _press(JOY_BUTTON_START)
	await _city_map()
	p.spawn_at(w.yard * Vector3(8, 0, -3), 0)      # in the court, where Interact finds nothing to pick up
	await _photo_mode()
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

	# Dig out a time capsule of the second district. It waits until the robot is there.
	var cap: Capsules.TimeCapsule = caps.all.filter(func(c): return c.id == Capsules.PER_ZONE)[0]
	p.spawn_at(cap.position + Vector3(0, 0, 9), 0)
	for i in w.trash.near(cap.position, 30, true):
		if w.trash.slab[i] and Vector2(w.trash.pos[i].x - cap.position.x, w.trash.pos[i].z - cap.position.z).length() < 3:
			w.trash._remove(i)
	await _until(func(): return not cap.buried, 8)
	await _frames(80)
	_check("a time capsule comes free and waits", not cap.buried and cap.visible and Capsules.found(w.key).is_empty())
	_check("the map shows a free time capsule", cap in CityMap._uncovered(w))
	var rich := Game.watts
	p.battery = Game.stat.battery
	p.spawn_at(cap.position + Vector3(0, 0, 1.5), 0)
	await _until(func(): return not Game.city_state().capsules.is_empty(), 5)
	_check("the robot opens it for a line and watts", Capsules.found(w.key).map(func(f): return f.line) == [w.def.zones[1].capsules[0]] and Game.watts >= rich + Game.power_cell(5) and not cap in caps.all)
	_check("a time capsule is no memory", Game.total_memories() == 0)
	_check("the map drops an opened time capsule", not cap in CityMap._uncovered(w))
	await _milestones()
	await _district_panel()


	await _aim_help(p)
	await _target_in_view(p)
	await _rally(p)

	# Restore a whole district the way the game does it.
	w.trash.sweep_zone(0)
	await _until(func(): return w.trash.zone_progress(0) > .97, 40)
	Game.restore_zone(w.key, 0)
	_check("district restores and pays a core", Game.city_state().restored[0] and Game.cores >= 1)
	_check("cheer: a restored district calls a party", main.bots._party == Cheer.FULL)
	await _harvest_home()
	await _crew_cheers(p)
	await _flight()
	await _frames(20)
	await _until(func(): return caps.all.all(func(c): return not c.buried or c.id >= Capsules.PER_ZONE), 5)
	_check("time capsules surface in a restored district", caps.all.filter(func(c): return not c.buried).size() >= Capsules.PER_ZONE)
	_check("the journal counts every piece broken", _sum(Game.kinds) == Game.broken_total and Game.broken_total > 0)
	await _greeting()
	await _perch()
	await _idle_acts()
	await _journal()
	await _travel()
	var opened: Array = Game.city_state().capsules.duplicate()
	var hidden_left: int = places.size() - opened.size()
	await _full_hopper_route()
	await _full_hopper_moment()
	# Loose scrap along the walk must not start an unloading trail in the charging tests.
	var capacity: float = Game.stat.carry
	Game.stat.carry = 1000000
	_named_compass()
	await _low_power()
	Game.stat.carry = capacity
	await _winch()
	await _throwing(main.player)
	await _dive()
	await _dash()
	await _compound()

	# Save, go to the title, continue: nothing may change.
	main.world.pack_up()      # else the load is on the robot now and in a bundle after
	main.store()
	var left := _left()
	var loose := _loose()
	var had := [Game.watts, Game.cores, Game.skills.duplicate()]
	var kinds := Game.kinds.duplicate()
	await main.to_title()
	Game.new_game()
	_check("save loads", Game.load_game())
	_check("first haul stays paid", Game.first_haul_paid)
	_check("the journal's counts survive", Game.kinds == kinds)
	_check("first meetings survive", Game.record(Game.city).met.size() == 1)
	var past: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	past.erase("kinds")      # as in a save from before the journal
	past.erase("first_haul_paid")
	past.cities.portland.erase("met")
	var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(past))
	file.close()
	Game.new_game()
	Game.load_game()
	_check("older saves skip the first haul bonus", Game.first_haul_paid)
	main._drop_world()
	# The first physics tick can move scrap into a hopper. Sample after
	# bundles.restore(), when the city gets its crew, before anyone moves.
	var restored_scrap := []
	var sample_scrap := func(node: Node):
		if node is BotManager and node.get_parent() == main.world:
			restored_scrap.append(_loose())
	get_tree().node_added.connect(sample_scrap)
	main.menus.play_continue.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	get_tree().node_added.disconnect(sample_scrap)
	var recovered: float = restored_scrap[0] if restored_scrap.size() == 1 else -1.0
	_check("scrap on the ground survives (%.1f, was %.1f)" % [recovered, loose], loose >= 7 and absf(recovered - loose) < .5)
	_check("draw slots after reload", _draw_slots_ok(main.world.trash))
	_check("loading lights no fuse", main.world.trash.blasts.burning.is_empty())
	_check("cleared trash stays cleared (%d left, was %d)" % [_left(), left], _left() == left)
	var gone := {}
	for i in main.world.trash.count:
		if not main.world.trash.alive[i] and not main.world.trash.wreck.has(i):
			var id: String = Data.trash[main.world.trash.type[i]].id
			gone[id] = gone.get(id, 0) + 1
	_check("an old save gets its counts from the trash that is gone (%d)" % _sum(gone), Game.kinds == gone and _sum(gone) > 0)
	main.world.trash._load_dead()
	_check("and only once", Game.kinds == gone)
	caps = main.world.capsules
	_check("time capsules survive in their places", Game.city_state().capsules == opened and caps.all.size() == hidden_left and
		caps.all.all(func(c): return Vector2(c.position.x, c.position.z).distance_to(Vector2(places[c.id].x, places[c.id].z)) < .01))
	_check("currencies survive (%.1f, was %.1f)" % [Game.watts, had[0]], Game.watts >= had[0] - 1 and Game.cores == had[1])
	_check("upgrades survive", Game.skills == had[2])
	var ms: Milestones = main.world.milestones
	var grown: Array = Game.city_state().milestones[3][0]
	await _frames(5)
	_check("milestones: not paid again after a reload", Game.city_state().milestones[3].size() == 3 and ms.news.is_empty())
	_check("milestones: the bloom is still there", main.world.heal_at(grown[0], grown[1]) > .5)
	Game.city_state().erase("milestones")      # as in a save from before there were milestones
	ms.setup()
	await _frames(5)
	_check("milestones: an older save passes them silently", Game.city_state().milestones[3] == [[], [], []] and ms.news.is_empty())

	# Continue on the title screen goes on in the city it shows, instead of building it again.
	await main.to_title()
	await _until(func(): return not bar.visible, 3)
	var shown: CityWorld = main.world
	var old: Player = main.player
	var bots: int = main.bots.bots.size()
	main.player.battery = 1
	main.menus.play_continue.emit()
	await _until(func(): return main.state == "play" and not main._busy, 5)
	await _frames(5)
	p = main.player
	_check("continue: takes over the city of the title screen", main.world == shown and not bar.visible and _left() == left and main.bots.bots.size() == bots)
	_check("continue: has no opening", p.flight == null and not p.rig.asleep)
	_check("continue: with one new robot, ready to go", not is_instance_valid(old) and main.players == [p] and main.world.players == [p] and main.bots.player == p and
		not p.locked() and not p.cam.override and p.cam.cam.current and p.battery > 5 and main.hud.visible and main.hud.player == p)

	await _welcome_back()
	await _coop()
	await _second_shift(full)

	# A new game over an old one starts clean.
	await main.to_title()
	main.menus.play_new.emit()
	await _until(func(): return main.state == "play" and not main._busy)
	_check("new game starts with all trash back (%d)" % main.world.trash.alive_total, main.world.trash.alive_total == full)
	_check("new game starts with no upgrades", Game.skills.is_empty() and Game.cores == 0 and Game.os == 1 and Game.chips == 0)
	await _opening_whole()
	await _navigation()
	await main.to_title()
	await _press(JOY_BUTTON_DPAD_DOWN)
	main.menus.play_new.emit()
	await _until(func(): return bar.share > .3)
	Input.joy_connection_changed.emit(Controls.pad_id, false)
	await _until(func(): return main.state == "play" and not main._busy)
	_check("controller: losing the pad during loading pauses the game", main.menus.stack == ["pause"] and get_tree().paused)

	DirAccess.remove_absolute(Game.save_path)
	print("SMOKE %s" % ("PASSED" if _failed == 0 else "FAILED (%d)" % _failed))
	if _failed:
		Game.quit_game(1)
	else:
		# Exercise the window close path while the game is paused.
		get_window().close_requested.emit()


## What the city gathered while the game was closed is paid once, and told when play begins again.
func _welcome_back() -> void:
	var hud: Hud = main.hud
	var playing := func(): return main.state == "play" and not main._busy
	var shown := func() -> Array: return ([hud._card] if not hud._card.is_empty() else []) + hud._cards
	var titles := func() -> Array: return shown.call().map(func(c): return c.title)
	await main.to_title()
	main.store()
	# As if the game was closed for six hours, and then for one minute.
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	var load_after := func(seconds: float):
		saved.at = Time.get_unix_time_from_system() - seconds
		var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(saved))
		file.close()
		Game.load_game()
	load_after.call(60)
	_check("welcome: a short break pays nothing", Game.away_gain == 0 and is_equal_approx(Game.watts, saved.watts))
	load_after.call(6 * 3600)
	var gain := Game.away_gain
	var due := Game.passive_income() * 3 * 3600
	_check("welcome: six hours pay half the income (%.0f W)" % gain, gain > 1 and absf(gain - due) < due * .001 and is_equal_approx(Game.watts, saved.watts + gain))
	load_after.call(48 * 3600)
	_check("welcome: eight hours are the most", is_equal_approx(Game.away_gain, Game.passive_income() * 4 * 3600))
	load_after.call(6 * 3600)
	gain = Game.away_gain
	await _until(func(): return hud._toasts.is_empty(), 6)      # as long as a player may look at the title screen
	main.menus.play_continue.emit()
	await _until(playing)
	await _frames(3)
	var cards: Array = shown.call()
	_check("welcome: one card tells it when play begins %s" % [titles.call()], cards.size() == 1 and cards[0].title == "WELCOME BACK" and cards[0].sub == "+%s W" % Game.fmt(gain)
		and cards[0].body == "Portland is %d%% alive" % int(main.world.heal * 100))
	_check("welcome: and then forgets it", Game.away_gain == 0)
	await main.to_title()
	main.menus.play_continue.emit()
	await _until(playing)
	await _frames(3)
	_check("welcome: the next Continue shows the city again %s" % [titles.call()], titles.call() == ["PORTLAND"])
	Game.away_gain = gain
	Game.new_game()
	_check("welcome: a new game has none", Game.away_gain == 0)
	Game.load_game()


## A restored city offers a later shift beside itself. That one is a fresh, tougher city, and takes nothing from the first.
func _second_shift(full: int) -> void:
	var menus: Menus = main.menus
	var rows := func() -> Array: return menus._buttons().map(func(b): return b.text)
	var click := func(start: String): for b in menus._buttons(): if b.text.begins_with(start): b.pressed.emit(); return
	var playing := func(): return main.state == "play" and not main._busy
	await main.to_title()
	menus.play_continue.emit()
	await _until(playing)
	main._open_screen("map")
	menus.open("world", true)
	_check("shift: not offered before the city is restored", Game.shift_open("portland") == 0 and rows.call() == ["Back"])
	menus.close_all()
	main._resume()
	main.world.trash.hold_zones = true
	for z in 5:
		Game.restore_zone("portland", z)
	main.world.heal = .9
	Game.city_state().heal = .9
	Game.city_state().species = ["Mallards", "Bees"]
	var first := Game.record()
	var opened: Array = first.capsules.duplicate()
	var cores := Game.cores
	var skills := Game.skills.duplicate()
	Game.os = 3
	Game.stat.photo = 1.0
	Game.stat.zone_power = .06
	var income := Game.passive_income()
	var worth := Game.power_cell(3)
	var sample := [main.world.trash.hp0[0] / Data.TIER_HP[Data.trash[main.world.trash.type[0]].tier - 1], main.world.trash.home.slice(0, 400)]
	main._open_screen("map")
	menus.open("world", true)
	_check("shift: the world map offers the second one next to the restored city", rows.call().size() == 2 and rows.call()[0].begins_with("PORTLAND, SHIFT 2     Buried")
		and menus._root.find_children("*", "Button", true, false).any(func(b): return b.disabled and b.text.begins_with("PORTLAND, RESTORED") and b.text.ends_with("You are here")))
	click.call("PORTLAND, SHIFT 2")
	_check("shift: asks first, with the safe answer in front", menus.stack[-1] == "confirm_shift" and rows.call() == ["Not now", "Start shift 2"] and Game.shifts.is_empty())
	click.call("Not now")
	_check("shift: No leads back", menus.stack[-1] == "world" and Game.shift == 1)
	click.call("PORTLAND, SHIFT 2")
	main.world.compound.queue[2] = 100.0
	main.world.compound.queued = 100.0
	main.player.hopper[1] = 9.0
	main.player.carried = 9.0
	var due := Game.watts + 100 * Game.unit_value("metals", main.world.heal)
	click.call("Start shift 2")
	_check("shift: pays what the press still holds", Game.watts >= due - .1)
	await _until(func(): return playing.call() and Game.shift == 2)
	_check("shift: the load waits in the restored city, which heals to the end", first.bundles.reduce(func(a, b): return a + b[3], 0.0) >= 8.9 and first.heal == 1.0)
	var kept: Dictionary = first.duplicate(true)
	var tf: TrashField = main.world.trash
	_check("shift: the city is buried again (%d of %d)" % [tf.alive_total, full], tf.alive_total == tf.count and absf(float(tf.count) / full - 1) < .1 and main.world.heal < .1 and Game.zones_restored("portland") == 0)
	_check("shift: in other piles", tf.home.slice(0, 400) != sample[1])
	_check("shift: tougher and richer", is_equal_approx(tf.hp0[0] / Data.TIER_HP[Data.trash[tf.type[0]].tier - 1], sample[0] * Data.SHIFT_HP[0]) and is_equal_approx(Game.power_cell(3), worth * Data.SHIFT_VALUE[0]))
	_check("shift: no opening, and its number on the screen", main.player.flight == null and main.hud._card.get("title", main.hud._cards[0].title if main.hud._cards.size() else "") == "PORTLAND, SHIFT 2")
	_check("shift: keeps cores, the OS, upgrades and the first city", Game.cores == cores and Game.os == 3 and Game.skills == skills and first.restored == [true, true, true, true, true])
	Game.stat.photo = 1.0
	Game.stat.zone_power = .06
	Game.stat.species = 0.0
	_check("shift: the restored city still pays and still counts", Game.passive_income() >= income * .99 and Game.total_restored() == 5 and is_equal_approx(Game.damage_mult(0), 1.3) and Game.total_memories() == 5 and Game.total_species() == 2)
	_check("shift: hides only the time capsules that nobody opened", main.world.capsules.all.size() == 15 - opened.size() and main.world.capsules.all.all(func(c): return not c.id in opened and c.buried))
	_check("shift: milestones start again", Game.city_state().milestones == [[], [], [], [], []] and first.milestones != Game.city_state().milestones)
	var said := []
	menus.world = main.world
	main._open_screen("pause")
	menus.open("journal", true)
	for l in menus._root.find_children("*", "Label", true, false):
		said.append(l.text)
	_check("shift: the journal keeps the memories", said.has("5 of 5 memories     %d of 15 time capsules" % opened.size()) and said.has(main.world.def.zones[3].memory))
	_check("shift: the journal shows current cleanup alongside old memories", "0% cleared" in said and not "Restored" in said)
	menus.close_all()
	main._resume()
	# A district, then save and continue.
	tf.hold_zones = true
	Game.restore_zone("portland", 0)
	_check("shift: a district pays a core and is no new memory", Game.cores == cores + 1 and Game.total_memories() == 5 and Game.total_restored() == 6 and first.restored.count(true) == 5)
	for i in 300:
		if tf.alive[i]:
			tf._remove(i)
	main.store()
	_check("shift: nothing in it changes the first city", Game.record() == kept)
	var left := _left()
	await main.to_title()
	Game.new_game()
	_check("shift: a new game forgets it", Game.shift == 1 and Game.shifts.is_empty())
	Game.load_game()
	main._drop_world()
	menus.play_continue.emit()
	await _until(playing)
	_check("shift: continue goes on with it (%d left, was %d)" % [_left(), left], Game.shift == 2 and _left() == left and Game.zones_restored("portland") == 1 and is_equal_approx(main.world.trash.hp0[0] / Data.TIER_HP[Data.trash[main.world.trash.type[0]].tier - 1], sample[0] * Data.SHIFT_HP[0]))
	# Back to the restored city, which is as it was.
	main._open_screen("map")
	menus.open("world", true)
	_check("shift: the map shows its progress and the way back", rows.call().size() == 2 and rows.call()[0].begins_with("PORTLAND, RESTORED") and Game.shift_begun("portland"))
	click.call("PORTLAND, RESTORED")
	await _until(func(): return playing.call() and Game.shift == 1)
	_check("shift: the restored city is untouched", Game.zones_restored("portland") == 5 and Game.record().capsules == opened and Game.shifts.portland.restored.count(true) == 1)
	# The next shift needs the end of this one.
	_check("shift: the one that was begun stays on offer", Game.shift_open("portland") == 2)
	Game.shifts.portland.restored = [true, true, true, true, true]
	_check("shift: then comes the third", Game.shift_open("portland") == 3 and not Game.shift_begun("portland") and Game.total_restored() == 10)
	main._open_screen("map")
	menus.open("world", true)
	_check("shift: the finished one stays on the map until then", rows.call().size() == 3 and rows.call()[0].begins_with("PORTLAND, SHIFT 2") and rows.call()[0].ends_with("5 districts restored") and rows.call()[1].begins_with("PORTLAND, SHIFT 3     Buried"))
	click.call("PORTLAND, SHIFT 3")
	_check("shift: says that the finished one goes", menus._root.find_children("*", "Label", true, false).any(func(l): return "Shift 2 is cleared away" in l.text))
	menus.back()
	click.call("PORTLAND, SHIFT 2")
	await _until(func(): return playing.call() and Game.shift == 2)
	_check("shift: and can be visited", Game.shift == 2 and Game.zones_restored("portland") == 5 and Game.shifts.portland.shift == 2)
	Game.enter("portland", 3)
	_check("shift: the third starts empty, and nothing is forgotten", Game.total_restored() == 10 and Game.zones_restored("portland") == 0 and is_equal_approx(Game.city_hp(), Data.SHIFT_HP[0] * Data.SHIFT_HP[1]))
	Game.enter("portland")


func _magnet_ok(p: Player) -> void:
	var scrap := p.world.scrap
	var initial := p.battery
	var charge := initial
	var unlock: float = Game.stat.pull
	Game.stat.pull = 1.0
	Input.action_press(p.seat.act("magnet"))
	p._collect(.1)
	_check("empty cannon is idle", not p.pulling and p.battery == charge)
	var near := scrap.spawn(p.position + Vector3.UP, Vector3.ZERO, 0, 1)
	p._collect(.1)
	_check("automatic pickup stays free", scrap.target[near] == p and not p.pulling and p.battery == charge)
	scrap.remove(near)
	var d := p.cam.aim_dir()
	var front := p.position + Vector3(d.x, 0, d.z).normalized() * 5
	var far := scrap.spawn(front, Vector3.ZERO, 0, 1)
	p._collect(.1)
	_check("cannon pulls loose scrap", p.pulling and p.battery < charge and scrap.target[far] == p)
	scrap.remove(far)
	charge = p.battery
	p._collect(.1)
	_check("cannon stops while held", not p.pulling and p.battery == charge)
	var bundle := p.world.bundles._make(front)
	bundle.position = front
	bundle.collect(0, 1)
	p._collect(.1)
	_check("cannon pulls a distant bundle", p.pulling and p.battery < charge and bundle.total == 0)
	Input.action_release(p.seat.act("magnet"))
	p._collect(.1)
	_check("release ends cannon feedback", not p.pulling)
	for i in ScrapSim.MAX:
		if scrap.state[i] == 3 and scrap._cannon[i] and is_same(scrap.target[i], p):
			scrap.remove(i)
	Game.stat.pull = unlock
	p.battery = initial


## The line under the Watts must always name what the player works toward, and say once when it can be bought.
func _check_goal(p: Player) -> void:
	var line: GoalLine = main.hud._goal_line
	var tree: SkillTree = main.tree
	var had := Game.skills.duplicate()
	var watts := Game.watts
	var chips := Game.chips
	var cores := Game.cores
	var os := Game.os
	var at := p.position
	var lesson := Game.tutorial
	Game.skills = {}
	Game.tutorial = 4
	Game.watts = 9
	Game.recompute()
	await _frames(40)
	_check("goal line: silent while the first purchase is taught", line.alpha == 0)
	Game.skills = {"d_pow": 5}
	Game.tutorial = 99
	Game.watts = 0
	Game.chips = 0
	Game.cores = 0
	Game.os = 1
	p.spawn_at(p.world.charge.middle + Vector3.RIGHT * (Data.CHARGE_R + 3.0), 0)
	await _until(func(): return line.alpha >= 1 and line.id == "c_carry" and not p.near_base, 3)
	_check("goal line: without a pin it names the cheapest upgrade, away from the Drop-off machine too", line.alpha >= 1 and not p.near_base and
		Game.pin == "" and line.id == "c_carry" and line.text(p.seat).ends_with(" / 10 W") and line._fill[0] < .1)      # healed land may pay a little
	Game.add_watts(5)
	await _until(func(): return line._fill[0] > .49, 3)
	_check("goal line: Watts fill the bar", absf(line._fill[0] - .5) < .02 and not line.ready and line.pulse == 0 and line.text(p.seat) == "5 / 10 W")
	Game.add_watts(5)
	await _until(func(): return line.ready, 3)
	_check("goal line: pulses and reads Ready when it can be bought", line.pulse > 0 and line.text(p.seat).ends_with("]  Ready"))
	await _tap("pause")
	var left := line.pulse
	await _frames(10)
	_check("goal line: a pause does not use up the pulse", left > 0 and line.pulse == left)
	await _tap("ui_cancel")
	await _until(func(): return line.pulse == 0, 3)
	Game.add_watts(1)
	await _frames(20)
	_check("goal line: pulses only once, and stays", line.ready and line.pulse == 0 and line.alpha >= 1)

	# Pin another one in the web, with the controller and the keyboard.
	await _press(JOY_BUTTON_BACK)
	tree._focus_node("c_batt")
	await _press(JOY_BUTTON_Y)
	_check("pin: a tap on Y pins, and does not rewire", Game.pin == "c_batt" and Game.skills == {"d_pow": 5} and tree.visible)
	await _key(KEY_P)
	_check("pin: P takes it off again", Game.pin == "")
	await _key(KEY_P)
	_check("pin: P pins", Game.pin == "c_batt")
	tree._focus_node("l_mag")
	await _press(JOY_BUTTON_Y)
	_check("pin: there is only one", Game.pin == "l_mag")
	tree._focus_node(SkillTree.HUB)
	await _press(JOY_BUTTON_Y)
	_check("pin: the OS cannot be pinned", Game.pin == "l_mag")
	tree._focus_node("s_pick")
	await _press(JOY_BUTTON_Y)
	_hold_button(JOY_BUTTON_Y, true)
	await get_tree().create_timer(1.5).timeout
	_hold_button(JOY_BUTTON_Y, false)
	await _frames(3)
	_check("pin: holding Y rewires and leaves the pin alone", Game.skills.is_empty() and Game.pin == "s_pick")
	Game.skills = {"d_pow": 5}
	Game.watts = 25
	Game.recompute()
	await _press(JOY_BUTTON_B)
	_check("goal line: shows the pin, though cheaper ones are ready", line.id == "s_pick" and Game.ready_upgrades().size() > 0 and not line.ready)
	_check("goal line: has a bar for Chips too", line.parts().size() == 2 and line._fill == [1.0, 0.0] and line.text(p.seat) == "25 / 25 W   0 / 1 Chip")
	Game.skills = {"d_pow": 4}
	Game.chips = 1
	Game.watts = 1000
	Game.cores = 1
	Game.recompute()
	Game.toggle_pin("d_slam")
	line.seen()
	_check("goal line: focus and price refer to the required rank", line.id == "d_slam" and line.ready and line.label() == "Heavier Fists 5" and line.parts().size() == 1 and line.parts()[0][1] == 26)
	Game.buy("d_pow")
	await _until(func(): return line.ready and line.label() == "Ground Slam", 3)
	_check("goal line: buying the prerequisite reveals the Core cost", line.parts().size() == 2 and line.parts()[0][1] == 120)
	await _press(JOY_BUTTON_BACK)
	_check("pin: the web opens on it when it is ready", tree.cur == "d_slam" and Game.ready_upgrades()[0] != "d_slam")
	tree.buy()
	_check("pin: buying it takes the pin off", Game.rank("d_slam") == 1 and Game.pin == "")
	tree.close()
	_check("goal line: goes on to the next upgrade without a pulse", line.id == Game.ready_upgrades()[0] and line.ready and line.pulse == 0)
	Game.watts = 1e4
	Game.cores = 1
	Game.toggle_pin("d_flurry")
	Game.buy("d_sledge")
	_check("pin: a doctrine that is shut out loses it", Game.rank("d_sledge") == 1 and Game.pin == "" and not Game.toggle_pin("d_flurry"))
	for id in Data.SKILLS:
		Game.skills[id] = Data.SKILLS[id][3]
	line.seen()
	await _until(func(): return line.alpha == 0, 3)
	_check("goal line: goes away when nothing is left to buy", line.id == "" and line.alpha == 0 and Game.goal() == "")
	p.spawn_at(at, 0)
	Game.skills = had
	Game.tutorial = lesson
	Game.watts = watts
	Game.chips = chips
	Game.cores = cores
	Game.os = os
	Game.recompute()
	line.seen()


## The lessons follow what the player did. No frame passes here, so the overlay does not teach meanwhile.
func _check_lessons(p: Player) -> void:
	var before := {}
	for k in ["watts", "skills", "tutorial", "hinted", "first_haul_paid", "broken_total", "cities"]:
		before[k] = Game.get(k)
	var was := [p.position, p.hopper.duplicate(), p.carried, p.speed_now, p.scan_cd, p.cam.third, p._air, p.dive.state]
	var open := func(state: Dictionary) -> Lessons:
		var s := {"watts": 0.0, "skills": {}, "tutorial": 0, "hinted": [], "first_haul_paid": false, "broken_total": 0, "cities": {}}
		s.merge(state, true)
		for k in s:
			Game.set(k, s[k])
		var l := Lessons.new(p)
		for n in 2:      # shown, then read
			l.tick(p, .1, n > 0)
		return l
	p.position = p.base_spot()
	p.speed_now = 0
	p.carried = 0
	p.scan_cd = 0
	p._air = false
	p.dive.state = Dive.NONE
	var l: Lessons = open.call({})
	_check("lessons: a new game starts with moving", "Move with" in l.text)
	var was_pad := Controls.pad
	var old_id := Controls.pad_id
	Controls._use(false)
	var mode := Controls.game_mode
	if Input.get_connected_joypads().is_empty():
		Controls.game_mode = true
		l.tick(p, .1, true)
		_check("controller: Game Mode explains how to reconnect a missing pad", "No gamepad" in l.text)
		Controls.game_mode = false
		l.tick(p, .1, true)
		_check("controller: desktop still teaches the movement keys", "W A S D" in l.text)
		Controls.game_mode = mode
	var stick := InputEventJoypadMotion.new()
	stick.device = 2
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = -.21
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	_check("controller: drift leaves the keyboard prompt alone", not Controls.pad)
	stick = stick.duplicate()
	stick.axis = JOY_AXIS_LEFT_X
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	l.tick(p, .1, true)
	_check("controller: a gentle diagonal moves and teaches the left stick", p.seat.move().y < 0 and "left stick" in l.text and Controls.pad_id == 2)
	for axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		stick = stick.duplicate()
		stick.axis = axis
		stick.axis_value = 0
		Input.parse_input_event(stick)
	Input.flush_buffered_events()
	Controls._use(was_pad, old_id)
	p.speed_now = 3
	l.tick(p, .1, true)
	_check("lessons: a finished one gets a tick", l.ticked and "Move with" in l.text and Game.tutorial == Lessons.BREAK)
	l.tick(p, Lessons.TICK * 2, false)
	_check("lessons: the tick waits until it can be seen", l.ticked)
	l.tick(p, Lessons.TICK * 2, true)
	_check("lessons: then the next one follows", not l.ticked and "Break trash apart" in l.text)
	p.speed_now = 0
	l = open.call({"broken_total": 9, "tutorial": 0})
	_check("lessons: those already learned are left out, without a tick", not l.ticked and "Walk over scrap" in l.text and Game.tutorial == Lessons.COLLECT)
	p.carried = p.capacity() * .6
	l.tick(p, .1, true)
	_check("lessons: a hopper that is not full yet does not end collecting", not l.ticked and Game.tutorial == Lessons.COLLECT)
	p.carried = 0
	Game.first_haul_paid = true
	Game.watts = 5
	l.tick(p, .1, true)
	_check("lessons: a paid unload ends collecting and carrying, with one tick", l.ticked and "Walk over scrap" in l.text and Game.tutorial == Lessons.SPEND)
	l.tick(p, Lessons.TICK * 2, true)
	_check("lessons: too few Watts for an upgrade explain the belt", "The belt takes scrap" in l.text)
	Game.watts = Lessons.FIRST_PRICE
	l.tick(p, .1, true)
	_check("lessons: enough Watts ask for the first upgrade", "Spend Watts" in l.text and "ready" in l.text)
	_check("lessons: which is what the cheapest one costs", Data.SKILLS.values().map(func(d): return d[4]).min() == Lessons.FIRST_PRICE)
	Game.skills = {"d_pow": 1}
	l.tick(p, .1, true)
	_check("lessons: buying it gets a tick", l.ticked and "Spend Watts" in l.text and Game.tutorial == Lessons.VIEW)
	l.tick(p, Lessons.TICK * 2, true)
	p.cam.third = not p.cam.third
	l.tick(p, .1, true)
	_check("lessons: switching the view ends that lesson", l.ticked and "first and third person" in l.text and Game.tutorial == Lessons.RESTORE)
	l = open.call({"broken_total": 9, "watts": 9.0})
	_check("lessons: Watts from elsewhere ask for the upgrade first", "Spend Watts" in l.text and Game.tutorial == Lessons.COLLECT)
	Game.skills = {"d_pow": 1}
	l.tick(p, .1, true)
	l.tick(p, Lessons.TICK * 2, true)
	_check("lessons: and collecting is still taught after it", "Walk over scrap" in l.text)
	# The hints that show once.
	var first := {"tutorial": Lessons.COLLECT, "broken_total": Lessons.SURVEY_AFTER - 1}
	l = open.call(first)
	_check("hints: no survey yet after %d breaks" % Game.broken_total, "Walk over scrap" in l.text)
	Game.broken_total += 1
	l.tick(p, .1, true)
	_check("hints: the survey comes after %d breaks" % Game.broken_total, "Survey" in l.text)
	l.tick(p, Lessons.HINT + 1, false)
	_check("hints: one that is covered waits", "Survey" in l.text and Game.hinted.is_empty())
	l.tick(p, Lessons.HINT + 1, true)
	l.tick(p, .1, true)
	_check("hints: it shows once, and then the lesson comes back", not l.ticked and "Walk over scrap" in l.text and Game.hinted == ["survey"])
	first.broken_total = Lessons.SURVEY_AFTER
	l = open.call(first)
	p.scan_cd = 1
	l.tick(p, .1, true)
	_check("hints: a survey gets a tick", l.ticked and "Survey" in l.text and Game.hinted == ["survey"])
	first.broken_total = 9
	l = open.call(first)
	_check("hints: who has used the survey needs no hint", not l.ticked and Game.hinted == ["survey"])
	p.scan_cd = 0
	var t: TrashField = main.world.trash
	var pile := -1
	for i in t.count:
		if t.alive[i] and t.heap_height(t.pos[i].x, t.pos[i].z) > Lessons.PILE:
			pile = i
			break
	l = open.call(first)
	_check("hints: no dive on open ground", "Walk over scrap" in l.text)
	p.position = t.pos[pile]
	p._air = true
	l.tick(p, .1, true)
	_check("hints: nor in the air", "Walk over scrap" in l.text)
	p._air = false
	l.tick(p, .1, true)
	_check("hints: standing on a pile brings the dive", pile >= 0 and "dive fist first" in l.text)
	p.dive.state = Dive.DROP
	l.tick(p, .1, true)
	_check("hints: a dive gets a tick", l.ticked and Game.hinted == ["dive"])
	p.dive.state = Dive.NONE
	l = open.call({"tutorial": 99, "broken_total": 500})
	_check("hints: none in a save from before the lessons", l.text == "" and Game.tutorial == 99)
	# The hints in the save.
	var path := Game.save_path
	var states := {}
	for k in ["city", "unlocked", "shift", "shifts", "kinds", "play_time", "throws", "third_person", "cam_dist", "total_watts", "cores", "os", "chips", "total_chips", "salvage", "compound"]:
		states[k] = Game.get(k)
	Game.save_path = "user://smoke_lessons.json"
	Game.tutorial = Lessons.CARRY
	Game.hinted = ["dive"]
	Game.save()
	_check("lessons: a save keeps them and the hints", Game.load_game() and Game.tutorial == Lessons.CARRY and Game.hinted == ["dive"])
	var past: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	past.erase("hinted")
	var file := FileAccess.open(Game.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(past))
	file.close()
	_check("hints: an older save has seen them", Game.load_game() and Game.hinted == Lessons.HINTS.values())
	DirAccess.remove_absolute(Game.save_path)
	Game.save_path = path
	for k in states:
		Game.set(k, states[k])
	for k in before:
		Game.set(k, before[k])
	p.position = was[0]
	p.hopper = was[1]
	p.carried = was[2]
	p.speed_now = was[3]
	p.scan_cd = was[4]
	p.cam.third = was[5]
	p._air = was[6]
	p.dive.state = was[7]
	Game.recompute()


func _check_picker() -> void:
	var rig := PickerRig.new()
	for rank in range(5):
		rig.solar = rank
		rig.power(120, true, 1)
		_check("picker solar rank %d: charge and boost" % rank, is_equal_approx(rig.charge, [0.,6.,6.,18.,30.][rank]) and is_equal_approx(rig.boost(), 1.0 + .05 * rank))
		rig.power(31, false, 1)
		_check("picker keeps working in shade", rig.charge == 0 and rig.boost() == 1)
	for tier in 4:
		var bot := BotManager.Bot.new()
		bot.kind = "picker"
		bot.tier = tier
		bot.world = main.world
		add_child(bot)
		bot.set_physics_process(false)
		var arm: Node3D = bot._parts.LiftL
		var ok := not bot.picker._pile.visible and bot.collect(1, 1)
		bot.picker.tick(bot, .16 / Game.stat.bot_speed, .5)
		ok = ok and bot.picker._piece.visible and not arm.basis.is_equal_approx(Basis.IDENTITY)
		bot.waits = true
		bot._physics_process(1.0)
		ok = ok and bot.picker._pile.visible and not bot.picker._piece.visible and arm.basis.is_equal_approx(Basis.IDENTITY)
		bot.picker.tick(bot, .1, 0)
		_check("picker tier %d: lift, load, reset without duplicating cargo" % tier, ok and not bot.picker._pile.visible and bot.amount == 1 and bot.load_[1] == 1)
		if tier == 3:
			bot.position = Vector3.UP * 500
			bot.picker.solar = 4
			bot.picker.tick(bot, 1.1, 0)
			_check("picker charges under open sky", bot.picker.charge > 0 and bot.picker._gauge.visible)
			var roof := StaticBody3D.new()
			var box := CollisionShape3D.new()
			box.shape = BoxShape3D.new()
			roof.add_child(box)
			roof.position = bot.position + Vector3.UP * 5
			add_child(roof)
			bot.picker.tick(bot, 31, 0)
			_check("picker reserve runs down under a roof", bot.picker.boost() == 1 and not bot.picker._gauge.visible)
			roof.free()
		bot.free()


## Every rank of every upgrade must change a robot, at every tier that robot can have, and the popup must point it out.
func _check_looks(show: UpgradeShow) -> void:
	var missing := []
	for id in Data.SKILLS:
		var ranks: int = Data.SKILLS[id][3]
		if id in UpgradeShow.SQUADS or Evolution.DOCTRINES.has(id):
			continue
		var files: Array = ["body", "arms", "hopper"] if Data.SKILLS[id][0] != "swarm" else UpgradeShow.SHOWN_ON.get(id, UpgradeShow.BOTS.keys())
		var tiers := 5 if Data.SKILLS[id][0] != "swarm" else 4
		if Data.SKILLS[id][0] == "fleet":
			if Fittings.ranks_shown("fit_truck", id) != ranks:
				missing.append(id)
			continue
		for t in tiers:
			var on: Array = files.filter(func(f): return Fittings.ranks_shown("fit_%s_%d" % [f, t], id) == ranks)
			if on.is_empty() or (tiers == 4 and on.size() < files.size()):
				missing.append("%s@%d" % [id, t])
	_check("every upgrade rank has a visible part %s" % [missing], missing.is_empty())
	var silent := []
	for id in Data.SKILLS:
		for r in [1, Data.SKILLS[id][3]]:
			var to := {"s_pick": 2, "s_break": 1, "s_haul": 1, "s_sow": 1}
			to[id] = r
			var from := to.duplicate()
			from[id] = r - 1
			show.present(id, from, to)
			if show.new_parts == 0:
				silent.append("%s %d" % [id, r])
			show.hide_now()
	_check("the popup has something new to show for every upgrade %s" % [silent], silent.is_empty())
