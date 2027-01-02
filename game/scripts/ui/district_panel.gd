class_name DistrictPanel
## The districts, under the city on the overlay. The one the player is in has a large bar while its trash goes down:
## a bright end shows what just went, and the rest of the bar catches up. After a while without progress it folds
## into a small row. A survey lists all districts. It only reads the world.

const SHOW := 6.0           ## seconds the large bar stays after the last progress
const HOLD := .35           ## seconds before the bar starts to catch up
const NEAR := .80           ## from here on the bar glows and says what is left to do
const LARGE := Vector2(280, 12)
const SMALL := Vector2(84, 5)
const LEAST := 5.0          ## width of the bright end right after a break, however little that was
const MOST_ROWS := 6       ## of a survey
const BRIGHT := Color(1, .96, .84)

# Optional route hint on the Lloyd to garden drive.
const JUNCTION := Vector2(1431.8, 555.3)
var _detour := not OS.get_cmdline_user_args().has("--no-garden-detour")
var _offered := false
var _extra := -1

var zone := -1
var at := 0.0               ## share of the district's trash that is gone
var shown := 0.0            ## the same for the bar, which follows
var open := 0.0             ## 0 the small row, 1 the large bar
var near := 0.0             ## 1 in the last stretch
var _left := 0.0
var _hold := 0.0
var _heat := 0.0            ## 1 at a break, then falls
var _time := 0.0
var _early := ""


func tick(world: CityWorld, z: int, dt: float) -> void:
	if not world.trash.ready_ or world.get_tree().paused:
		return
	if world.milestones is MetroMilestones:
		var goal := (world.milestones as MetroMilestones).next_goal()
		if goal != _early:
			_early = goal
			_left = SHOW
	var now := world.trash.zone_progress(z) if z >= 0 else 0.0
	if z != zone:      # another district: show how far it is, without a jump
		zone = z
		at = now
		shown = now
		_left = SHOW
		_heat = 0
	elif now > at:
		if shown >= at:
			_hold = HOLD
		_left = SHOW
		_heat = 1
	at = now
	_time += dt
	_left = maxf(0, _left - dt)
	_hold = maxf(0, _hold - dt)
	_heat = maxf(0, _heat - dt * 1.6)
	if _hold <= 0:
		shown = move_toward(lerpf(shown, at, 1.0 - exp(-5.0 * dt)), at, dt * .002)
	shown = minf(shown, at)
	var done: bool = z >= 0 and Game.city_state(world.key).restored[z]
	open = move_toward(open, 1.0 if (_left > 0 or (world is MetroWorld and at >= NEAR)) and z >= 0 and not done else 0.0, dt * 4)
	near = move_toward(near, 1.0 if (at >= NEAR or _early != "") and not done else 0.0, dt * 2)


## Rounded down, so that it never says 90 % too early.
static func percent(share: float) -> String:
	return "%.1f%%" % (floorf(share * 1000 + .001) / 10)


## Called by the Hud from its _draw(). `right` is the right edge of the text and `top` the first free line.
func draw(h: Hud, right: float, top: float) -> void:
	var world := h.world
	var zones: Array = world.def.zones
	var scale: float = Game.settings.text_scale
	var all := h.player.scan_cd > 0 or zone < 0
	var row_h := maxf(33, 27 * scale)
	var grow := smoothstep(0, 1, open)
	var goal := near * grow
	var goal_h := 24 * scale + 6
	var more := (LARGE.y + 10) * grow + goal_h * goal      # what the large bar adds to its row
	var list := [zone]
	if all:
		list = range(zones.size())
		if zones.size() > MOST_ROWS:      # only those around here
			var me := Vector2(h.player.position.x, h.player.position.z)
			list.sort_custom(func(a, b): return b != zone and (a == zone or me.distance_squared_to(zones[a].pos) < me.distance_squared_to(zones[b].pos)))
			list.resize(MOST_ROWS)
	var rows := list.size()
	var news := world.milestones.news      # a district milestone, on a row of its own that folds away again
	var extra: float = row_h * smoothstep(0, .3, news.t) * smoothstep(Milestones.SHOW, Milestones.SHOW - .3, news.t) if not news.is_empty() else 0.0
	var tall := rows * row_h + 10 + more
	h.draw_rect(Rect2(right - 396, top, 406, tall + extra), Color(.018, .027, .032, .69))
	h.draw_rect(Rect2(right - 396, top, 4, tall + extra), UiKit.LIFE)
	var y := top + 4 + row_h * .5
	for i: int in list:
		var here := i == zone
		var done: bool = Game.city_state(world.key).restored[i]
		var col := UiKit.LIFE if done else (UiKit.TEXT if here else UiKit.DIM)
		if not here and not done:
			col.a = .85
		h._text(Vector2(right - 96, y + 8), zones[i].name, 24 if here else 23, col, 2, h._f if here else h._fm)
		if done:
			h.draw_texture_rect(UiKit.icon("check", UiKit.LIFE), Rect2(right - 24, y - 11, 22, 22), false)
		elif here:
			var small := Rect2(right - SMALL.x, y - 1, SMALL.x, SMALL.y)
			var large := Rect2(right - LARGE.x, y + row_h * .5 + 1, LARGE.x, LARGE.y)
			_draw_bar(h, Rect2(small.position.lerp(large.position, grow), small.size.lerp(large.size, grow)))
			if grow > .01:
				h._text(Vector2(right, y + 8), percent(shown), 24, Color(UiKit.AMBER.lerp(BRIGHT, _heat), grow), 2, h._fb)
			if goal > .01:
				var guide := _guide(h.player, world as MetroWorld) if world is MetroWorld else "Life returns at %d%%" % roundi(Data.ZONE_RESTORE * 100)
				var width := h._fm.get_string_size(guide, 0, -1, int(22 * scale)).x
				h._text(Vector2(right, large.end.y + goal_h - 4), guide, int(22 * minf(1.0, 380.0 / width)), Color(UiKit.LIFE, goal), 2, h._fm)
		else:
			var r := Rect2(right - SMALL.x, y - 1, SMALL.x, SMALL.y)
			h._bar(r, world.trash.zone_progress(i), UiKit.DIM)
			_mark(h, r, Data.ZONE_RESTORE, .45)
		y += row_h + (more if here else 0.0)
	if not news.is_empty():
		var a := smoothstep(.2, .5, news.t) * smoothstep(Milestones.SHOW - .2, Milestones.SHOW - .8, news.t)
		var ny := top + tall + 2 + row_h * .5
		h._text(Vector2(right, ny), news.gift, 24, Color(UiKit.AMBER, a), 2, h._fb)
		var gw := h._fb.get_string_size(news.gift, 0, -1, int(24 * scale)).x
		var line: String = news.text if news.zone == zone else "%s is %s" % [news.name, news.text]
		var lw := h._fm.get_string_size(line, 0, -1, int(23 * scale)).x
		h._text(Vector2(right - gw - 16, ny), line, int(23 * minf(1.0, (370 - gw) / lw)), Color(UiKit.LIFE, a), 2, h._fm)

	if world is MetroWorld and not all and news.is_empty():
		# Loose trash almost always offers Pick up on the way to a bench.
		var offer := h.player.interact.best
		if not h._card.is_empty() or h.player.travel.open or (offer.get("priority", 0) > Carry.PRIORITY and offer.get("text", "") != ""):
			return
		if not _site_hint(h, world as MetroWorld, right, top + tall, row_h):
			_yard_hint(h, (world as MetroWorld).fountain, right, top + tall, row_h)


func _guide(p: Player, w: MetroWorld) -> String:
	if zone >= 0 and at >= NEAR and not Game.city_state(w.key).restored[zone]:
		var point := w.cluster(zone)
		if point.is_finite():
			var angle := Compass.bearing(p, Vector3(point.x, p.position.y, point.y)) * Compass.RANGE
			var direction := "Ahead" if absf(angle) < .2 else "Left" if angle < 0 else "Right"
			return "%s %d m • Restores at 90%%" % [direction, roundi(point.distance_to(Vector2(p.position.x, p.position.z)))]
	return _early if _early != "" else "Restores at 90%"


func garden_hint(w: MetroWorld, t: Truck) -> String:
	var here := t.routes.xy(t.position)
	var ahead := JUNCTION.y - here.y
	if ahead < 4 or ahead > 75 or absf(here.x - JUNCTION.x) > 9:
		if _offered:
			_detour = false
		return ""
	if t.speed < 1 or -t.basis.z.z < .7 or t.routes.selected != "" or t.pilot or w.garden.job.on:
		return ""
	for site in w.sites:
		if site.key != "lloyd/0" or site.share() >= 1:
			continue
		if not _offered:
			_offered = true
			var via := t.routes.xy(site.position)
			var end := t.routes.xy(w.garden.position)
			var into := TruckPilot.to(w.stream, JUNCTION, via)
			var back := TruckPilot.to(w.stream, via, end)
			var direct := TruckPilot.to(w.stream, JUNCTION, end)
			if into.metres() > 0 and back.metres() > 0 and direct.metres() > 0 and into.way[-1].distance_to(via) < 70:
				_extra = roundi(into.metres() + back.metres() - direct.metres())
				if _extra > 0:
					Game.diary.event("turnoff", site.key, "truck", _extra)
		if _extra > 0:
			return "Garden ahead • %s right (+%d m)" % [site.title, _extra]
	return ""


func _site_hint(h: Hud, w: MetroWorld, right: float, top: float, row_h: float) -> bool:
	var p := h.player
	var site := w.local_site(p.position)
	var line := garden_hint(w, p.truck) if _detour and p.truck and not site else ""
	var progress := 0.0
	if site:
		if w.fountain.cleared < YardFountain.GOAL and w.fountain.nearby(p.position) and site.share() == 0:
			return false
		var opening := site == w.opening_site()
		if opening and not w.site_by_patch.has(CityStream.patch_key(p.position.x, p.position.z)):
			return false
		progress = site.share()
		line = "%s  %d%% • %s" % [site.title, floori(progress * 100), site.goal()]
		if site.starter():
			line = "%s • %s" % [site.title, site.goal()]
			progress = minf(1, site.cleared() / 500.0)
		elif site.has_bench() and not site.ready_to_choose():
			line = "%s %d%% • Habitat or salvage at 50%%" % [site.title, floori(progress * 100)]
	if line == "":
		return false
	h.draw_rect(Rect2(right - 396, top, 406, row_h + 8), Color(.018, .027, .032, .78))
	var width := h._fm.get_string_size(line, 0, -1, int(22 * Game.settings.text_scale)).x
	h._text(Vector2(right, top + row_h - 5), line, int(22 * minf(1.0, 380.0 / width)), UiKit.LIFE, 2, h._fm)
	if site:
		h._bar(Rect2(right - 386, top + row_h, 386, 4), progress, UiKit.LIFE)
	return true


func _yard_hint(h: Hud, job: YardFountain, right: float, top: float, row_h: float) -> void:
	var p := h.player
	var line := ""
	if job.cleared < YardFountain.GOAL:
		if not job.nearby(p.position):
			return
		line = "Fountain   %d / %d nearby pieces" % [job.cleared, YardFountain.GOAL]
	else:
		var w := h.world as MetroWorld
		var first := w.opening_site()
		if not first or zone != first.zone or p.truck:
			return
		var target: Vector2 = w.def.zones[first.zone].hearts[0].pos
		var distance := target.distance_to(Vector2(p.position.x, p.position.z))
		var angle := Compass.bearing(p, Vector3(target.x, 0, target.y)) * Compass.RANGE
		var turn := "Ahead" if absf(angle) < .2 else "Left" if angle < 0 else "Right"
		line = "Uncover %s bench • %s %d m" % [first.title, turn, roundi(distance)]
	h.draw_rect(Rect2(right - 396, top, 406, row_h + 8), Color(.018, .027, .032, .78))
	var width := h._fm.get_string_size(line, 0, -1, int(22 * Game.settings.text_scale)).x
	h._text(Vector2(right, top + row_h - 5), line, int(22 * minf(1.0, 380.0 / width)), UiKit.LIFE, 2, h._fm)
	if job.cleared < YardFountain.GOAL:
		h._bar(Rect2(right - 386, top + row_h, 386, 4), float(job.cleared) / YardFountain.GOAL, UiKit.LIFE)


func _draw_bar(h: Hud, r: Rect2) -> void:
	if near > 0:
		var pulse := near * (.55 + .45 * sin(_time * 4))
		for k in 4:      # soft from the outside in
			h.draw_rect(r.grow(r.size.y * (1.0 - k * .2)), Color(UiKit.LIFE, .13 * pulse))
	r = r.grow_individual(0, 2 * _heat, 0, 2 * _heat)
	h._bar(r, shown, UiKit.AMBER.lerp(UiKit.LIFE, near))
	var end := r.size.x * clampf(at, 0, 1)
	var from := maxf(0, minf(r.size.x * shown, end - LEAST * _heat))
	h.draw_rect(Rect2(r.position + Vector2(from, 0), Vector2(end - from, r.size.y)), BRIGHT)
	for share in Milestones.MARKS:
		_mark(h, r, share, .45 if at < share else .2)
	_mark(h, r, Data.ZONE_RESTORE, .9)


func _mark(h: Hud, r: Rect2, share: float, alpha: float) -> void:
	h.draw_rect(Rect2(r.position + Vector2(r.size.x * share - 1, -3), Vector2(2, r.size.y + 6)), Color(UiKit.TEXT, alpha))
