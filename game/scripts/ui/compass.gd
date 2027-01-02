class_name Compass
## Thin bearing strip at the top of the overlay: the Drop-off machine, districts, relay pads, scrap left behind.
## A district is a ring that fills with its progress, or a leaf once it is restored. The one nearest the centre of view has its name.

const RANGE := 1.25            ## bearing at the end of the strip, in radians
const WIDTH := 560.0
const SPLIT_WIDTH := 340.0     ## with half a screen
const FADE := .2               ## seconds from one name to the next
const HOLD := .04              ## another district must be this much closer to the centre to take the name, as a share of the strip
const GAP := 14.0              ## between a name and the distance to the Drop-off machine
const RING := 7.0
const FAR := 1000.0            ## a district further away than this is not on the strip, m

var named := -1                ## district whose name shows, or -1
var alpha := 0.0
var _side := 1                 ## the name keeps to this side of the distance to the Drop-off machine


func tick(h: Hud, dt: float) -> void:
	var goal := _nearest(h)
	if named >= 0 and (absf(_at(h, named)) > 1 or _done(h, named) or not _close(h, named)):      # nothing left to fade out at
		named = -1
		alpha = 0
	var side := _free_side(h, goal) if goal >= 0 else _side
	if alpha <= 0:
		named = goal
		_side = side
	alpha = move_toward(alpha, 1.0 if goal >= 0 and goal == named and side == _side else 0.0, dt / (FADE * .5))


## Where a place is on the strip: 0 = centre of view, -1 and 1 = the ends.
static func bearing(p: Player, at: Vector3) -> float:
	var d := at - p.position
	return angle_difference(atan2(-d.x, -d.z), p.cam.yaw) / RANGE


## 0..1, where 1 restores the district.
static func progress(w: CityWorld, zone: int) -> float:
	return clampf(w.trash.zone_progress(zone) / Data.ZONE_RESTORE, 0, 1)


func text(h: Hud, zone: int) -> String:
	return "%s  %d m" % [h.world.def.zones[zone].name, int(_flat(_pos(h, zone) - h.player.position))]


## Where the name goes, with its font size as the height: under its ring, on the overlay, and clear of the distance to the Drop-off machine.
func label(h: Hud, zone: int, side: int) -> Rect2:
	var px := _px()
	var w := minf(_width(h, text(h, zone), px), WIDTH)
	var mid := h.area.x * .5
	var x := clampf(mid + _at(h, zone) * _strip(h) * .5, mid - (WIDTH - w) * .5, mid + (WIDTH - w) * .5)
	var home := _home(h)
	if absf(x - home.x) < w * .5 + home.y:
		w = clampf(_room(h, side), w * .5, w)      # after a jump, a name that fades out can have no room left
		x = home.x + side * (w * .5 + home.y)
	return Rect2(x - w * .5, 0, w, px)


## Left end of the strip, or of the name where that reaches further.
func left(h: Hud) -> float:
	var end := (h.area.x - _strip(h)) * .5
	return minf(end, label(h, named, _side).position.x) if named >= 0 else end


func draw(h: Hud, top: float) -> void:
	var p := h.player
	var w := h.world
	var cw := _strip(h)
	var cx := h.area.x * .5
	var y := top + 8
	h.draw_rect(Rect2(cx - cw / 2, y + 14, cw, 1.5), Color(1, 1, 1, .16))
	for b in w.bundles.all:      # scrap left behind
		var far: float = b.position.distance_to(p.position)
		var f := bearing(p, b.position)
		if absf(f) < 1 and far < 70:
			var at := Vector2(cx + f * cw * .5, y + 15)
			var r := clampf(3.0 + b.size_ * 1.6, 3.5, 6.5)
			h.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]),
				Color(UiKit.AMBER, (1.0 - absf(f) * .55) * smoothstep(70, 45, far)))
	for i in w.def.zones.size():
		var f := _at(h, i)
		if absf(f) <= 1 and _close(h, i):
			_district(h, i, Vector2(cx + f * cw * .5, y - 3), 1.0 - absf(f) * .55)
	var marks: Array = [[w.dropoff.position, "home", UiKit.AMBER]]
	for post: DistrictOutpost in w.outposts.values():
		if _flat(post.position - p.position) < FAR:
			marks.append([post.position, "pad", UiKit.CORE if post.repaired() else UiKit.AMBER])
	for pad in w.pads:
		if Game.stat.relay > 0 and w.outposts.is_empty():
			marks.append([pad, "pad", UiKit.CORE])
	if w.truck and not w.truck.own and Game.needs_truck(Game.pin) and p.truck == null:
		marks.append([w.truck.position, "truck", UiKit.AMBER.lightened(.2)])
	for site in w.repairs:
		if site is RoadsideStop and not site.known():
			continue
		if _flat(site.position - p.position) < FAR:
			marks.append([site.position, site.icon, UiKit.LIFE if site.job.on else UiKit.AMBER])
	for c: Crane in w.cranes.known() if w.cranes else []:
		if _flat(c.position - p.position) < FAR:
			marks.append([c.position, "crane", UiKit.LIFE if c.own else UiKit.AMBER])
	if h.partner:
		marks.append([h.partner.position, "bot", h._partner_color()])
	for t in w.capsules.all:      # time capsules that came free
		if not t.buried and t.position.distance_to(p.position) < 45:
			marks.append([t.position, "", UiKit.CORE])
	for m in marks:
		var f := bearing(p, m[0])
		if absf(f) > 1:
			if m[1] != "home":
				continue
			f = signf(f)
		var x := cx + f * cw * .5
		var al := 1.0 - absf(f) * .55
		if m[1] != "":
			var r := 14.0
			if m[1] == "home" and p.hopper_full.on:      # a full load belongs there
				var beat := .5 + .5 * sin(Time.get_ticks_msec() * .001 * 7)
				r += 7.0 * beat
				al = lerpf(al, 1.0, .4 + .6 * beat)
			h.draw_texture_rect(UiKit.icon(m[1], m[2]), Rect2(x - r, y - 4 - r, r * 2, r * 2), false, Color(1, 1, 1, al))
			if m[1] == "home":
				h._text(Vector2(x, y + 36), _home_text(h), 23, Color(UiKit.DIM, al), 1, h._fm)
		else:
			h.draw_colored_polygon(PackedVector2Array([Vector2(x, y + 8), Vector2(x - 6, y - 2), Vector2(x + 6, y - 2)]), Color(m[2], al))
	if named >= 0 and alpha > 0:
		var r := label(h, named, _side)
		var full := _width(h, text(h, named), int(r.size.y))
		h._text(Vector2(r.get_center().x, y + 36), text(h, named), int(23 * minf(1, r.size.x / full)), Color(UiKit.TEXT, alpha), 1, h._fm)
	if w.truck and w.truck.own and not p.truck:
		# A separate row keeps the truck visible even directly behind the home marker.
		var offset := bearing(p, w.truck.position)
		var distance := "%d m" % roundi(p.position.distance_to(w.truck.position))
		var half := (36 + _width(h, distance, int(21 * Game.settings.text_scale))) * .5
		var center := Vector2(cx + clampf(offset, -1, 1) * (cw * .5 - half - 20), y + 70)
		var tint := UiKit.AMBER.lightened(.2)
		h.draw_texture_rect(UiKit.icon("truck", tint), Rect2(center - Vector2(half, 15), Vector2(30, 30)), false)
		h._text(center + Vector2(36 - half, 8), distance, 21, tint, 0, h._fm)
		if absf(offset) > 1:
			var tip := center + Vector2((half + 18) * signf(offset), 0)
			var back := tip - Vector2(9 * signf(offset), 0)
			h.draw_polyline(PackedVector2Array([back + Vector2.UP * 8, tip, back + Vector2.DOWN * 8]), tint, 4, true)


func _district(h: Hud, zone: int, at: Vector2, al: float) -> void:
	if _done(h, zone):
		h.draw_circle(at, 12, Color(0, 0, 0, .45 * al), true, -1, true)
		h.draw_texture_rect(UiKit.icon("leaf", UiKit.LIFE), Rect2(at - Vector2.ONE * 9, Vector2.ONE * 18), false, Color(1, 1, 1, al))
		return
	var lit := alpha if zone == named else 0.0
	var r := RING + 2 * lit
	h.draw_circle(at, r + 3, Color(0, 0, 0, .45 * al), true, -1, true)
	h.draw_arc(at, r, 0, TAU, 32, Color(UiKit.DIM.lerp(UiKit.TEXT, 1.0 if zone == h._zone else lit), lerpf(.5, .75, lit) * al), 2, true)
	var p := progress(h.world, zone)
	if p > 0:
		h.draw_arc(at, r, -PI / 2, -PI / 2 + TAU * p, 32, Color(UiKit.AMBER, al), 4, true)


## The unrestored district nearest the centre of view, or -1.
func _nearest(h: Hud) -> int:
	var best := -1
	var least := 1.0
	for i in h.world.def.zones.size():
		var off := absf(_at(h, i))
		if _done(h, i) or off > 1 or not _close(h, i):
			continue
		if i == named:
			off -= HOLD
		if off <= least:
			least = off
			best = i
	return best


## The side of the Drop-off machine's distance that the ring is on, unless the name has no room there.
func _free_side(h: Hud, zone: int) -> int:
	var home := _home(h)
	var w := minf(_width(h, text(h, zone), _px()), WIDTH)
	var side := 1 if h.area.x * .5 + _at(h, zone) * _strip(h) * .5 >= home.x else -1
	return -side if _room(h, side) < w and _room(h, -side) > _room(h, side) else side


func _room(h: Hud, side: int) -> float:
	var home := _home(h)
	return WIDTH * .5 - side * (home.x - h.area.x * .5) - home.y


## Middle of the distance to the Drop-off machine, and how far a name must stay from there.
func _home(h: Hud) -> Vector2:
	var x := h.area.x * .5 + clampf(bearing(h.player, h.world.dropoff.position), -1, 1) * _strip(h) * .5
	return Vector2(x, _width(h, _home_text(h), _px()) * .5 + GAP)


func _home_text(h: Hud) -> String:
	return "%d m" % int(_flat(h.world.dropoff.position - h.player.position))


func _strip(h: Hud) -> float:
	return SPLIT_WIDTH if h.partner else WIDTH


func _px() -> int:
	return int(23 * Game.settings.text_scale)


func _width(h: Hud, s: String, px: int) -> float:
	return h._fm.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _flat(d: Vector3) -> float:
	return Vector2(d.x, d.z).length()


func _pos(h: Hud, zone: int) -> Vector3:
	var at: Vector2 = h.world.def.zones[zone].pos
	return Vector3(at.x, 0, at.y)


func _at(h: Hud, zone: int) -> float:
	return bearing(h.player, _pos(h, zone))


## The way to the nearest edge of the district counts.
func _close(h: Hud, zone: int) -> bool:
	return zone == h._zone or _flat(_pos(h, zone) - h.player.position) - float(h.world.def.zones[zone].radius) < FAR


func _done(h: Hud, zone: int) -> bool:
	return Game.city_state(h.world.key).restored[zone]
