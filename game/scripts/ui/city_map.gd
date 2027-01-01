class_name CityMap
extends Control
## The current city from above, north up: districts with their progress, trash, water, the Drop-off machine and the players.
## Made fresh each time the map opens; the game is paused meanwhile. The ground itself is shaders/city_map.gdshader.
## It shows only the trash that counts towards a district, so nothing hidden in the city is given away.

const MARGIN := 9.0                  ## of ground around the playable area, m
const RIVER := 26.0                  ## the same on a side with water
const PILE := 110.0                  ## trash in one 2 m cell that counts as a mountain, in Data.TIER_UNITS
const RUST: Array[Color] = [Color(.36, .12, .07), Color(.58, .21, .10), Color(.80, .30, .12), Color(1, .62, .34)]   ## as in the shader
const PLAYER_COLOR := [UiKit.AMBER, Color(.42, .70, 1.)]

var world: CityWorld
var view := Rect2()                  ## the part of the world on the map, m
var left := PackedFloat32Array()     ## trash per heal cell
var _capsules: Array[Capsules.TimeCapsule]
var _font := UiKit.font("Bold")
var _t := 0.0

static var _owners := PackedByteArray()      ## they never change, so work them out once per loaded city
static var _owners_of := 0


static func of(w: CityWorld, height: float) -> CityMap:
	return MetroMap.new(w, height) if w is MetroWorld else CityMap.new(w, height)


func _init(w: CityWorld, height: float) -> void:
	world = w
	var b := w.def.bounds
	view = b.grow(MARGIN)
	var mid := b.get_center()
	for s in [[SIDE_LEFT, Vector2(b.position.x, mid.y)], [SIDE_RIGHT, Vector2(b.end.x, mid.y)], [SIDE_TOP, Vector2(mid.x, b.position.y)], [SIDE_BOTTOM, Vector2(mid.x, b.end.y)]]:
		if w.is_water(s[1].x, s[1].y):
			view = view.grow_side(s[0], RIVER - MARGIN)
	custom_minimum_size = Vector2(height * view.size.x / view.size.y, height)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE


func _ready() -> void:
	left = measure(world)
	_capsules = _uncovered(world)
	var ground := ColorRect.new()
	ground.show_behind_parent = true
	ground.mouse_filter = MOUSE_FILTER_IGNORE
	ground.set_anchors_preset(PRESET_FULL_RECT)
	ground.material = _paint()
	add_child(ground)


func _process(dt: float) -> void:
	_t += dt
	queue_redraw()


## Units of trash in each cell of the healing grid, where the items lie now. Street wreckage does not count.
static func measure(w: CityWorld) -> PackedFloat32Array:
	var t := w.trash
	var out := PackedFloat32Array()
	out.resize(CityWorld.CELLS * CityWorld.CELLS)
	for i in t.count:
		if t.alive[i] and not t.wreck.has(i):
			var c := w._cell(t.pos[i].x, t.pos[i].z)
			if c >= 0:
				out[c] += Data.TIER_UNITS[Data.trash[t.type[i]].tier - 1]
	return out


## The district that owns each cell, 255 for none. Trash counts for the district it was made for, which is not always the nearest
## one, so the borders follow the trash. Where there never was any, the nearest district owns the ground.
static func owners(w: CityWorld) -> PackedByteArray:
	if _owners_of == w.get_instance_id():
		return _owners
	var t := w.trash
	var n := CityWorld.CELLS
	var zones := w.def.zones.size()
	var votes := {}      # cell -> share of each district's trash, so that a small one keeps its ground where two overlap
	for i in t.count:
		if not t.wreck.has(i):
			var c := w._cell(t.home[i].x, t.home[i].y)
			if c >= 0:
				if not votes.has(c):
					var none := PackedFloat32Array()
					none.resize(zones)
					votes[c] = none
				votes[c][t.zone[i]] += Data.TIER_UNITS[Data.trash[t.type[i]].tier - 1] / t.zone_mass0[t.zone[i]]
	var out := PackedByteArray()
	out.resize(n * n)
	for c in n * n:
		var best := -1
		var most := 0.0
		if votes.has(c):
			for z in zones:
				if votes[c][z] > most:
					most = votes[c][z]
					best = z
		else:      # close the gaps between the pieces
			for d in [1, -1, n, -n, n + 1, n - 1, 1 - n, -1 - n]:
				var v: PackedFloat32Array = votes.get(c + d, PackedFloat32Array())
				for z in v.size():
					if v[z] > most:
						most = v[z]
						best = z
		if best < 0:
			best = w.zone_at((c % n + .5) * CityWorld.CELL - CityWorld.HALF, (c / n + .5) * CityWorld.CELL - CityWorld.HALF)
		out[c] = best if best >= 0 else 255
	_owners = out
	_owners_of = w.get_instance_id()
	return out


func _paint() -> ShaderMaterial:
	var n := CityWorld.CELLS
	var land := Image.create(n, n, false, Image.FORMAT_RH)
	var junk := Image.create(n, n, false, Image.FORMAT_RH)
	for i in n * n:
		junk.set_pixel(i % n, i / n, Color(left[i] / PILE, 0, 0))
		var x := (i % n + .5) * CityWorld.CELL - CityWorld.HALF
		var z := (i / n + .5) * CityWorld.CELL - CityWorld.HALF
		land.set_pixel(i % n, i / n, Color(world.height_at(x, z) - world.water_level, 0, 0))
	var own := [PackedByteArray(), PackedByteArray()]
	for o in own:
		o.resize(n * n * 4)
	var owner_of := owners(world)
	for i in n * n:
		if owner_of[i] < 8:
			own[owner_of[i] / 4][i * 4 + owner_of[i] % 4] = 255
	var done := PackedFloat32Array()
	done.resize(8)
	for i in world.def.zones.size():
		done[i] = 1.0 if Game.city_state(world.key).restored[i] else 0.0
	var b := world.def.bounds
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/city_map.gdshader")
	m.set_shader_parameter("control", world._ground_material.get_shader_parameter("control"))
	m.set_shader_parameter("terrain", ImageTexture.create_from_image(land))
	m.set_shader_parameter("trash", ImageTexture.create_from_image(junk))
	m.set_shader_parameter("view", Vector4(view.position.x, view.position.y, view.size.x, view.size.y))
	m.set_shader_parameter("bounds", Vector4(b.position.x, b.position.y, b.size.x, b.size.y))
	m.set_shader_parameter("alive", world.heal)
	for i in 2:
		m.set_shader_parameter(["owner_a", "owner_b"][i], ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, own[i])))
	m.set_shader_parameter("restored", done)
	var stand := world._cell(world.player.position.x, world.player.position.z)
	m.set_shader_parameter("here", owner_of[stand] if world.players.size() < 2 and stand >= 0 else -1)
	m.set_shader_parameter("water", world.def.water_color)
	return m


## From world metres to a point on the map.
func at(x: float, z: float) -> Vector2:
	return (Vector2(x, z) - view.position) / view.size * size


func _draw() -> void:
	var m := size.y / view.size.y      # pixels per metre
	for r in world._rebuilds:
		if not r.far:
			_house(r)
	for b in world.def.bridges:
		_bridge(Rect2(at(b.position.x, b.position.y), b.size * m))
	for b in world.bundles.all:
		mark(self, "bundle", at(b.position.x, b.position.z), clampf(4.5 + b.size_ * 2.0, 5, 8))
	for post: DistrictOutpost in world.outposts.values():
		var q := at(post.position.x, post.position.z)
		mark(self, "pad" if post.repaired() else "socket_off", q, 15)
		if m > .15:
			_text(q + Vector2(0, -34), post.status(), 18, UiKit.CORE if post.repaired() else UiKit.AMBER)
	if Game.stat.relay > 0 and world.outposts.is_empty():
		for p in world.pads:
			mark(self, "pad", at(p.x, p.z), 15)
	var base := world.dropoff.position
	draw_arc(at(world.charge.middle.x, world.charge.middle.z), Data.CHARGE_R * m, 0, TAU, 40, Color(UiKit.AMBER, .7), 2, true)
	mark(self, "home", at(base.x, base.z), 17)
	if world.truck and (world.truck.own or world.truck.position.distance_to(world.player.position) < 400):
		mark(self, "truck", at(world.truck.position.x, world.truck.position.z), 14)
	for site in world.repairs:
		if site is RoadsideStop and not site.known():
			continue
		var q := at(site.position.x, site.position.z)
		if not Rect2(Vector2.ZERO, size).has_point(q):
			continue
		if site is RoadsideStop and site.kind == RoadsideStop.Stop.LANE and site.job.on:
			draw_line(q, at(RoadsideStop.EXIT.x, RoadsideStop.EXIT.z), UiKit.LIFE, 4, true)
		mark(self, site.icon if site.job.on else site.icon + "_off", q, 14)
		if m > .15 and not site is RoadsideStop:
			var label := q + Vector2(0, 42)
			for zone in world.def.zones:
				var offset := label - at(zone.pos.x, zone.pos.y)
				if absf(offset.x) < 260 and absf(offset.y - 12) < 62:
					label.y = q.y - 28 if q.y > 62 else q.y + 110
					break
			_text(label, site.status(), 20, UiKit.LIFE if site.job.on else UiKit.AMBER)
	for c: Crane in world.cranes.known() if world.cranes else []:
		var q := at(c.position.x, c.position.z)
		mark(self, "crane" if c.own else "crane_off", q, 14)
		if c.own and m > .15:
			_text(q + Vector2(0, 38), "Pile full" if c.state() == Crane.FULL else "About %d scrap" % int(c.expected()), 20, UiKit.AMBER)
	for i in world.def.zones.size():
		_name_zone(i)
	for capsule in _capsules:
		mark(self, "capsule", at(capsule.position.x, capsule.position.z), 13)
	for i in world.players.size():
		var p := world.players[i]
		var c := at(p.position.x, p.position.z)
		var beat := fmod(_t * .7 + i * .5, 1.0)
		draw_arc(c, 14 + beat * 20, 0, TAU, 40, Color(PLAYER_COLOR[i], (1 - beat) * .8), 2.5, true)
		mark(self, "player_%d" % i, c, 15, p.cam.yaw)
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.LINE, false, 2)
	var n := Vector2(size.x - 30, 44)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -26), n + Vector2(8, -8), n + Vector2(-8, -8)]), UiKit.TEXT)
	_text(n + Vector2(0, 16), "N", 24, UiKit.TEXT)


func _house(r: Dictionary) -> void:
	var whole: Node3D = r.whole
	var bb: AABB = r.box.grow(-1.2)      # without the awnings, which hang over trash
	var pts := PackedVector2Array()
	for c in [bb.position, bb.position + Vector3(bb.size.x, 0, 0), bb.position + Vector3(bb.size.x, 0, bb.size.z), bb.position + Vector3(0, 0, bb.size.z)]:
		var q: Vector3 = whole.transform * c
		pts.append(at(q.x, q.z))
	draw_colored_polygon(pts, Color(.085, .085, .09).lerp(Color(.50, .37, .30), r.built))
	pts.append(pts[0])
	draw_polyline(pts, Color(.30, .29, .28).lerp(Color(.74, .60, .48), r.built), 1.5, true)


func _bridge(r: Rect2) -> void:
	draw_rect(r, Color(.17, .18, .19, .4))      # there is trash below it
	var n := int(r.size.x / r.size.y)
	for i in n:      # trusses
		var a := r.position + Vector2(r.size.x * i / n, 0)
		draw_line(a, a + Vector2(r.size.x / n, r.size.y), Color(.42, .43, .43), 1.5, true)
		draw_line(a + Vector2(0, r.size.y), a + Vector2(r.size.x / n, 0), Color(.42, .43, .43), 1.5, true)
	draw_rect(r, Color(.55, .55, .54), false, 2)


func _name_zone(i: int) -> void:
	var z: Dictionary = world.def.zones[i]
	var c := at(z.pos.x, z.pos.y)
	var done: bool = Game.city_state(world.key).restored[i]
	if done and Game.stat.relay > 0:      # its relay pad is in the middle
		c.y += 44
	# Move the label, never the find. Leave room for both lines at large text sizes.
	for dy in [0, 76, -80]:
		var label := Rect2(c + Vector2(-110, dy - 46), Vector2(220, 110))
		if label.position.y < 0 or label.end.y > size.y:
			continue
		if not _capsules.any(func(cap): return label.has_point(at(cap.position.x, cap.position.z))):
			c.y += dy
			break
	_text(c, z.name, 25, UiKit.LIFE.lightened(.25) if done else UiKit.TEXT)
	if done:
		_text(c + Vector2(0, 27), "Restored", 23, UiKit.LIFE)
		return
	var p := world.trash.zone_progress(i)
	_text(c + Vector2(0, 27), "%s cleared" % percent(p), 23, UiKit.TEXT)
	_progress(self, Rect2(c + Vector2(-60, 36), Vector2(120, 6)), p)


## Keep the first pickups visible without rounding up to a milestone.
static func percent(p: float) -> String:
	if p <= 0:
		return "0%"
	if p < .001:
		return "<0.1%"
	if p < .1:
		return "%.1f%%" % (floorf(p * 1000) / 10)
	return "%d%%" % int(p * 100)


static func next_goal(p: float) -> String:
	for mark in Milestones.MARKS:
		if p < mark:
			return "Next bloom at %d%%" % int(mark * 100)
	return "Restored at %d%%" % int(Data.ZONE_RESTORE * 100)


## The tick marks where a district is restored.
static func _progress(on: CanvasItem, r: Rect2, p: float) -> void:
	on.draw_rect(r.grow(2), Color(0, 0, 0, .7))
	on.draw_rect(Rect2(r.position, Vector2(r.size.x * p, r.size.y)), UiKit.LIFE)
	on.draw_rect(Rect2(r.position + Vector2(r.size.x * Data.ZONE_RESTORE - 1, -4), Vector2(2, 14)), UiKit.TEXT)


func _text(c: Vector2, s: String, px: int, col: Color) -> void:
	px = int(px * clampf(Game.settings.text_scale, .8, 1.3))
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var q := Vector2(clampf(c.x - w / 2, 8, maxf(8, size.x - w - 8)), c.y)
	draw_string_outline(_font, q, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 9, Color(.02, .02, .02, .9))
	draw_string(_font, q, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


## Opened capsules have already left the list. A survey hint alone must not reveal a buried one.
static func _uncovered(w: CityWorld) -> Array[Capsules.TimeCapsule]:
	return w.capsules.all.filter(func(c): return not c.buried)


## What the symbols mean. Only those that are on the map now.
static func legend(w: CityWorld) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	var rows := []
	var owner_of := owners(w) if not w is MetroWorld else PackedByteArray()
	for i in w.players.size():
		var who := "You" if w.players.size() < 2 else "Player %d" % (i + 1)
		var pos := w.players[i].position
		var cell := w._cell(pos.x, pos.z)
		var z := owner_of[cell] if cell >= 0 and not w is MetroWorld else w.zone_at(pos.x, pos.z) & 255
		if z < w.def.zones.size():
			who += " · " + w.def.zones[z].name
			if Game.city_state(w.key).restored[z]:
				who += "\nRestored"
			else:
				who += "\n" + next_goal(w.trash.zone_progress(z))
		rows.append(["player_%d" % i, who, 11])
	rows.append(["home", "Drop-off", 12])
	if w.truck:
		rows.append(["truck", "Truck", 12])
	for site in w.repairs:
		if site is RoadsideStop and not site.known():
			continue
		rows.append([site.icon, site.title, 12])
	if w.cranes and not w.cranes.known().is_empty():
		rows.append(["crane", "Scrap crane, green when it runs", 12])
	if not w.outposts.is_empty():
		rows.append(["pad", "Outpost", 12])
	elif Game.stat.relay > 0 and not w.pads.is_empty():
		rows.append(["pad", "Relay Pad", 12])
	if not w.bundles.all.is_empty():
		rows.append(["bundle", "Scrap left behind", 7])
	if not _uncovered(w).is_empty():
		rows.append(["capsule", "Time capsule", 12])
	if Game.zones_restored(w.key) < w.def.zones.size():
		rows.append(["trash", "Clear these places to restore a district" if w is MetroWorld else "Trash: brighter is deeper", 0])
		rows.append(["goal", "Restored at %d%%" % int(Data.ZONE_RESTORE * 100), 0])
	# Make room for co-op and late-game markers above the navigation buttons.
	var compact := rows.size() > 10
	if compact:
		v.add_theme_constant_override("separation", 1)
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(56, 32 if compact else 38)
		if r[0] == "trash":
			icon.draw.connect(func():
				for k in RUST.size():
					icon.draw_rect(Rect2(k * 14, 10, 14, 18), RUST[k]))
		elif r[0] == "goal":
			icon.draw.connect(func(): _progress(icon, Rect2(0, 16, 56, 6), .5))
		else:
			icon.draw.connect(func(): mark(icon, r[0], Vector2(28, 19), r[2]))
		row.add_child(icon)
		row.add_child(UiKit.label(r[1], 22 if compact else 24, UiKit.TEXT, "Medium"))
		v.add_child(row)
	return v


## One symbol, for the map and its legend.
static func mark(on: CanvasItem, kind: String, c: Vector2, r: float, yaw := 0.0) -> void:
	var ink := Color(.03, .03, .03, .92)
	match kind:
		"capsule":
			on.draw_circle(c, r + 3, ink, true, -1, true)
			on.draw_circle(c, r, Capsules.GLOW, true, -1, true)
			on.draw_polyline(PackedVector2Array([c + Vector2(0, -.65 * r), c, c + Vector2(.5 * r, .3 * r)]), ink, 3, true)
		"bundle":
			for k in [[r + 2.5, ink], [r, UiKit.AMBER.lightened(.35)]]:
				on.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -k[0]), c + Vector2(k[0], 0), c + Vector2(0, k[0]), c + Vector2(-k[0], 0)]), k[1])
		"home", "pad", "truck", "crane", "crane_off", "solar", "solar_off", "sprout", "sprout_off", "valve", "valve_off", "bell", "bell_off", "rail", "rail_off", "socket", "socket_off", "viewfinder", "viewfinder_off", "lane", "lane_off":
			var col: Color = UiKit.CORE if kind == "pad" else UiKit.LIFE if kind in ["crane", "solar", "sprout", "valve", "bell", "rail", "socket", "viewfinder", "lane"] else UiKit.AMBER
			on.draw_circle(c, r + 3, ink)
			on.draw_arc(c, r + 3, 0, TAU, 40, col, 2, true)
			on.draw_texture_rect(UiKit.icon(kind.trim_suffix("_off"), col), Rect2(c - Vector2.ONE * r * .8, Vector2.ONE * r * 1.6), false)
		_:      # a player: an arrow that points where the camera looks
			for k in [[r + 5, ink], [r, PLAYER_COLOR[int(kind.right(1))]]]:
				var pts := PackedVector2Array()
				for q in [Vector2(0, -1.15), Vector2(.8, .85), Vector2(0, .45), Vector2(-.8, .85)]:
					pts.append(c + (q * k[0]).rotated(-yaw))
				on.draw_colored_polygon(pts, k[1])
