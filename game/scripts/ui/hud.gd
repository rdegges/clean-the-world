class_name Hud
extends Control
## In-game overlay, drawn in code. Shows only what the player needs right now.

const CARD_Y := .74            ## lower third, clear of what the player looks at
const HALF_W := 1200.0         ## least width of the virtual area in split screen

var world: CityWorld
var player: Player
var partner: Player            ## the other player in split screen
var area := Vector2.ZERO       ## what _draw() lays out on
var _watts := 0.0
var _load := 0.0
var _batt := 1.0
var _pulse := 0.0
var _core_pulse := 0.0
var _chip_pulse := 0.0
var _toasts: Array[Dictionary] = []
var _card := {}                ## big announcement: {title, sub, body, t, color}
var _cards: Array[Dictionary] = []
var _fade := 1.0               ## black overlay
var _fade_goal := 0.0
var _zone := -1
var _zone_t := 0.0
var _hint := ""
var _idle := 0.0
var _hauled := false           ## this player once filled the hopper
var _flash := 0.0
var _hit_left := 0.0
var _critical := false
var _ready_line := ReadyLine.new()
var _f := UiKit.font()
var _fb := UiKit.font("Bold")
var _fm := UiKit.font("Medium")
var _fs := UiKit.spaced("SemiBold", 5)
var _title := UiKit.spaced("Bold", 12)
var bare := false              ## hide everything for cinematic captures


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("hud")
	_watts = Game.watts
	Game.watts_changed.connect(func(_v, d):
		if d > 0: _pulse = 1.0)
	Game.cores_changed.connect(func(_v, d):
		if d > 0: _core_pulse = 1.0)
	Game.os_installed.connect(func(tier):
		card("OS %d" % tier, "STATIONS CATCH %d%%" % SkillTree.catches(tier), "More ranks for your helper robots are open in the upgrades.", UiKit.CORE))
	Game.chips_changed.connect(func(_v, d):
		if d > 0:
			_chip_pulse = 1.0
			if Game.total_chips == d:      # the first ones
				card("RARE SALVAGE", "+" + Game.chips_text(d).to_upper(), "Robots and machines are built with Chips. Break electronics to find more.", UiKit.CHIP))
	Game.toast.connect(toast)
	Game.zone_restored.connect(_on_zone)
	Game.city_unlocked.connect(func(c):
		card("%s IS WITHIN REACH" % Data.CITIES[c].title, "Open the world map to travel, or stay and finish here." if ResourceLoader.exists("res://scripts/world/cities/%s.gd" % c) else "The road there is not open in this preview. Keep healing this one.", "", UiKit.CORE))


func bind(w: CityWorld, p: Player) -> void:
	world = w
	player = p
	partner = null
	_ready_line = ReadyLine.new()
	for o in w.players:
		if o != p:
			partner = o
	p.shutdown_started.connect(func(): _fade_goal = .93)
	p.rebooted.connect(func():
		_fade_goal = 0
		toast("Rebooted at the Drop-off", "info"))
	p.denied.connect(func(r):
		toast(r, "warn")
		Sfx.play("denied", -10))
	p.told.connect(toast)
	_hit_left = 0.0
	p.punch_landed.connect(func(critical: bool):
		_hit_left = .26
		_critical = critical)
	w.species_arrived.connect(func(n):
		toast("%s returned to the city" % n, "life")
		if p.seat.index < 1:
			Sfx.play("memory_found", -10))
	w.capsules.opened.connect(func(line, watts): card("TIME CAPSULE", "+%s W" % Game.fmt(watts), line, UiKit.AMBER))
	_card = {}      # of the game before
	_cards.clear()
	_fade = 1
	_fade_goal = 0


func toast(text: String, kind := "info") -> void:
	for t in _toasts:
		if t.text == text:
			t.t = 0.0
			return
	_toasts.append({"text": text, "kind": kind, "t": 0.0})
	if _toasts.size() > 4:
		_toasts.pop_front()


func card(title: String, sub := "", body := "", col := UiKit.AMBER) -> void:
	_cards.append({"title": title, "sub": sub, "body": body, "t": 0.0, "color": col})


## Play begins again, and the living city hands over what it gathered meanwhile.
func welcome(gain: float) -> void:
	card("WELCOME BACK", "+%s W" % Game.fmt(gain), "%s is %d%% alive" % [Data.CITIES[world.key].title.capitalize(), int(world.heal * 100)], UiKit.LIFE)


func _on_zone(key: String, z: int) -> void:
	var zn: Dictionary = world.def.zones[z]
	var full: bool = Game.zones_restored(key) == world.def.zones.size()
	if player == null or player.seat.index < 1:
		Sfx.play("city_restored" if full else "district_restored", -2)
		Sfx.duck(Sfx.DUCK_MOST)
	card(String(zn.name).to_upper(), "DISTRICT RESTORED     +1 CORE", zn.memory if Game.shift == 1 else "", UiKit.LIFE)      # a memory is found only once
	if full and Game.shift > 1:
		card(Game.city_title(), "SHIFT DONE     +2 CORES", "The same bench, the same river. You sit down for a minute before you look at the world map.", UiKit.LIFE)
	elif full:
		card(Data.CITIES[key].title + " LIVES", "CITY RESTORED     +2 CORES", "Something is singing in the trees. You stop to listen. It takes you a while to notice you have stopped.", UiKit.LIFE)
		card("SHIFT 2 IS OPEN", "The world map has it. This city stays as it is.", "", UiKit.CORE)
	_flash = 1


func _process(dt: float) -> void:
	_watts = lerpf(_watts, Game.watts, 1.0 - exp(-8.0 * dt))
	if absf(_watts - Game.watts) < 1:
		_watts = Game.watts
	_pulse = maxf(0, _pulse - dt * 2.5)
	_core_pulse = maxf(0, _core_pulse - dt * .8)
	_chip_pulse = maxf(0, _chip_pulse - dt * .8)
	_flash = maxf(0, _flash - dt * .7)
	_hit_left = maxf(0, _hit_left - dt)
	_fade = move_toward(_fade, _fade_goal, dt * .9)
	_zone_t += dt
	for t in _toasts.duplicate():
		if player == null or player.flight == null:      # they wait until the camera is back
			t.t += dt
		if t.t > 4.2:
			_toasts.erase(t)
	if _card.is_empty() and _cards.size():
		_card = _cards.pop_front()
	elif not _card.is_empty() and not get_tree().paused:      # nothing is drawn behind a menu
		_card.t += dt
		if _card.t > (8.0 if _card.body != "" else 4.5):
			_card = {}
	if player:
		_load = lerpf(_load, player.carried / maxf(1, player.capacity()), 1.0 - exp(-12.0 * dt))
		_batt = lerpf(_batt, player.battery / Game.stat.battery, 1.0 - exp(-8.0 * dt))
		var z := world.zone_at(player.position.x, player.position.z)
		if z != _zone:
			_zone = z
			_zone_t = 0
		_hauled = _hauled or player.carried >= player.capacity() * .8
		_hint = _tutorial()
		var un := player.unloader
		_idle = _idle + dt if player.near_base and player.carried > 0 and not un.busy() and not player.locked() and not player.carry.holding() else 0.0
		if _idle > 1.0:
			_hint = "Stand still to unload" if un.spot() != Vector3.INF else "Step onto the steel plate to unload"
		var ask: String = player.interact.best.get("text", "")
		if ask != "" and (_hint == "" or _idle > 1.0):      # a lesson goes first, the unload reminder does not
			_hint = "[%s]  %s" % [player.seat.glyph("interact"), ask]
		var beat := un.rhythm.hint(player.seat, un.mode == Unloader.ARMFUL and player.carried > 0 and not un.fights())
		if beat != "":
			_hint = beat
		if _hint == "":
			_hint = player.greeting.hint()
		if player.travel.open:
			_hint = ""
		_ready_line.tick(player, dt)
	queue_redraw()


func _tutorial() -> String:
	var g := player.seat.glyph
	match Game.tutorial:
		0:
			if player.speed_now > 1.5: Game.tutorial = 1
			return "Move with the left stick" if player.seat.pad() else "Move with W A S D"
		1:
			if Game.broken_total >= 3: Game.tutorial = 2
			return "[%s]  Break trash apart" % g.call("punch")
		2:
			if player.carried >= player.capacity() * .8: Game.tutorial = 3
			return "Walk over scrap to collect it.  Fill your hopper."
		3:
			if player.near_base and player.carried < player.capacity() * .3 and (_hauled or not partner): Game.tutorial = 4
			return "Carry it to the Drop-off machine.  Stand on the plate to unload.  The ring charges you."
		4:
			if Game.skills.size() > 0: Game.tutorial = 5
			return "[%s]  Spend Watts on upgrades" % g.call("upgrades") if Game.watts >= 8 else "The belt takes scrap to the Reclaimer, which turns it into Watts."
		5:
			if Game.broken_total > 60: Game.tutorial = 6
			return "[%s]  Switch between first and third person" % g.call("view")
		6:
			if Game.total_restored() > 0: Game.tutorial = 7
			return "Clear 90% of a district and life will do the rest." if Game.broken_total < 110 else ""
	return ""


func _text(p: Vector2, s: String, size_: int, col: Color, al := 0, font: Font = null, shadow := .75) -> void:
	var f := font if font else _f
	size_ = int(size_ * Game.settings.text_scale)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x
	if partner and al == 1 and w > area.x - 64:      # long lines must fit in half a screen
		size_ = int(size_ * (area.x - 64) / w)
		w = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x
	var q := p - Vector2(w * [0.0, .5, 1.0][al], 0)
	draw_string_outline(f, q, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_, 8, Color(.02, .02, .02, col.a * shadow))
	draw_string(f, q, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_, col)


func _bar(r: Rect2, v: float, col: Color, seg := 0) -> void:
	draw_rect(r.grow(2), Color(0, 0, 0, .5))
	draw_rect(r, Color(.16, .155, .145, .8))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(v, 0, 1), r.size.y)), col)
	for i in range(1, seg):
		draw_rect(Rect2(r.position + Vector2(r.size.x * i / seg - 1, 0), Vector2(2, r.size.y)), Color(0, 0, 0, .5))


func _explosive(i: int) -> bool:
	return i >= 0 and world.trash.alive[i] and Data.trash[world.trash.type[i]].has("volatile")


func _draw_explosive(c: Vector2) -> void:
	# Keep the warning clear of the charge ring and the target's name, even at large text sizes.
	var label := "EXPLOSIVE"
	var font_size := int(24 * Game.settings.text_scale)
	var width := _fb.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var box := Vector2(width + 62, font_size + 18)
	var r := Rect2(c - Vector2(box.x * .5, 40 + box.y), box)
	draw_rect(r, UiKit.PANEL)
	var p := Vector2(r.position.x + 24, r.get_center().y)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -14), p + Vector2(15, 12), p + Vector2(-15, 12)]), UiKit.AMBER)
	draw_line(p + Vector2(0, -5), p + Vector2(0, 4), Color.BLACK, 3)
	draw_circle(p + Vector2(0, 8), 1.8, Color.BLACK)
	_text(p + Vector2(20, font_size * .35), label, 24, UiKit.TEXT, 0, _fb)


func _draw() -> void:
	if get_tree().paused:
		return
	# Half a screen is narrow: draw everything a little smaller, on a larger virtual area.
	var shrink := minf(1.0, size.x / HALF_W) if partner else 1.0
	area = size / shrink
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * shrink)
	if player == null:
		draw_rect(Rect2(Vector2.ZERO, area), Color(0, 0, 0, _fade))
		return
	if bare or player.flight:
		if _flash > 0 and not bare:
			draw_rect(Rect2(Vector2.ZERO, area), Color(.8, .95, .6, _flash * _flash * .22))
		var black := _fade
		if player.flight:
			black = maxf(black, player.flight.dark)
		if black > .004:
			draw_rect(Rect2(Vector2.ZERO, area), Color(0, 0, 0, black))
		if player.flight and not bare:
			if not _card.is_empty():
				_draw_card(area * .5)
			if player.flight.caption != "":
				_text(Vector2(area.x * .5, area.y * .87), player.flight.caption, 38, Color(UiKit.TEXT, player.flight.caption_a), 1, _fm)
			if player.flight.can_skip():
				_text(area - Vector2(48, 40), "Any button to skip", 22, UiKit.DIM, 2, _fm)
		return
	var W := area.x
	var H := area.y
	var M := 48.0
	var now := Time.get_ticks_msec() * .001
	player.low_power.draw(self)      # below everything else
	# Soft dark corners keep the overlay readable against bright skies.
	_scrim(Rect2(0, 0, 520, 260), 0)
	_scrim(Rect2(W - 560, 0, 560, 330), 1)
	_scrim(Rect2(0, H - 220, 640, 220), 2)
	# --- top left: currencies
	var wc := UiKit.AMBER.lerp(Color(1, .95, .8), _pulse)
	draw_texture_rect(UiKit.icon("coin", wc), Rect2(M, M - 6, 44, 44), false)
	_text(Vector2(M + 56, M + 32), Game.fmt(_watts), 46, wc, 0, _fb)
	var ww := _fb.get_string_size(Game.fmt(_watts), 0, -1, int(46 * Game.settings.text_scale)).x
	_text(Vector2(M + 64 + ww, M + 32), "W", 26, UiKit.DIM)
	var ly := M + 76
	var cx := M      # Cores and Chips share a line
	if Game.cores > 0 or Game.os > 1 or Game.total_restored() > 0:
		ly = M + 118
		var cc := UiKit.CORE.lerp(Color.WHITE, _core_pulse)
		draw_texture_rect(UiKit.icon("core", cc), Rect2(M + 4, M + 48, 34, 34).grow(5 * _core_pulse), false)
		var held := Game.cores_text(Game.cores)
		_text(Vector2(M + 56, M + 76), held, 28, cc)
		cx += 80 + _f.get_string_size(held, 0, -1, int(28 * Game.settings.text_scale)).x
	if Game.total_chips > 0:
		ly = M + 118
		var hc := UiKit.CHIP.lerp(Color.WHITE, _chip_pulse)
		var grow := 5 * _chip_pulse
		draw_texture_rect(UiKit.icon("chip", hc), Rect2(cx + 4, M + 48, 34, 34).grow(grow), false)
		_text(Vector2(cx + 56, M + 76), Game.chips_text(Game.chips), 28, hc)
	if world.compound.queued > .5:
		_text(Vector2(M, M + 118), "%s scrap on the line" % Game.fmt(ceilf(world.compound.queued)), 22, UiKit.DIM, 0, _fm)
		ly = M + 154
	_ready_line.draw(self, M, ly)
	# --- top right: city and district
	_text(Vector2(W - M, M + 18), Game.city_title(), 24, UiKit.TEXT, 2, _fs)
	_bar(Rect2(W - M - 280, M + 32, 280, 5), world.heal, UiKit.LIFE)
	_text(Vector2(W - M, M + 62), "%d%% alive" % int(world.heal * 100), 24, UiKit.DIM, 2, _fm)
	# Survey expands the district ledger. Keep the active row in view otherwise.
	var expanded := player.scan_cd > 0 or _zone < 0
	var row_h := maxf(33, 27 * Game.settings.text_scale)
	var rows := world.def.zones.size() if expanded else 1
	var news := world.milestones.news      # a district milestone, on a row of its own that folds away again
	var extra: float = row_h * smoothstep(0, .3, news.t) * smoothstep(Milestones.SHOW, Milestones.SHOW - .3, news.t) if not news.is_empty() else 0.0
	draw_rect(Rect2(W - M - 396, M + 74, 406, rows * row_h + 10 + extra), Color(.018, .027, .032, .69))
	draw_rect(Rect2(W - M - 396, M + 74, 4, rows * row_h + 10 + extra), UiKit.LIFE)
	for i in world.def.zones.size():
		if not expanded and i != _zone:
			continue
		var y := M + 78 + row_h * (.5 + (i if expanded else 0))
		var p := clampf(world.trash.zone_progress(i) / Data.ZONE_RESTORE, 0, 1)
		var done: bool = Game.city_state(world.key).restored[i]
		var here := i == _zone
		var col := UiKit.LIFE if done else (UiKit.TEXT if here else UiKit.DIM)
		if not here and not done:
			col.a = .85
		_text(Vector2(W - M - 96, y + 8), world.def.zones[i].name, 24 if here else 23, col, 2, _f if here else _fm)
		if done:
			draw_texture_rect(UiKit.icon("check", UiKit.LIFE), Rect2(W - M - 24, y - 11, 22, 22), false)
		else:
			_bar(Rect2(W - M - 84, y - 1, 84, 5), p, UiKit.AMBER if here else UiKit.DIM)
			for share in Milestones.MARKS:      # the milestones still ahead
				if here and p * Data.ZONE_RESTORE < share:
					draw_rect(Rect2(W - M - 85 + 84 * share / Data.ZONE_RESTORE, y - 4, 2, 11), Color(UiKit.TEXT, .45))
	if not news.is_empty():
		var a := smoothstep(.2, .5, news.t) * smoothstep(Milestones.SHOW - .2, Milestones.SHOW - .8, news.t)
		var ny: float = M + 86 + row_h * (rows + .5)
		_text(Vector2(W - M, ny), news.gift, 24, Color(UiKit.AMBER, a), 2, _fb)
		var gw := _fb.get_string_size(news.gift, 0, -1, int(24 * Game.settings.text_scale)).x
		var line: String = news.text if news.zone == _zone else "%s is %s" % [news.name, news.text]
		var lw := _fm.get_string_size(line, 0, -1, int(23 * Game.settings.text_scale)).x
		_text(Vector2(W - M - gw - 16, ny), line, int(23 * minf(1.0, (370 - gw) / lw)), Color(UiKit.LIFE, a), 2, _fm)
	# --- bottom left: battery and hopper
	var by := H - M
	var bc := UiKit.WARN.lerp(Color(1, .7, .4), .5 + .5 * sin(now * 8)) if _batt < .2 else Color(.80, .77, .70)
	draw_texture_rect(UiKit.icon("battery", bc), Rect2(M, by - 86, 42, 42), false)
	_bar(Rect2(M + 48, by - 74, 270, 18), _batt, bc, int(clampf(Game.stat.battery / 25.0, 4, 16)))
	if _batt < .2 and not player.near_base and not player.near_pad:
		_text(Vector2(M, by - 104), "LOW BATTERY", 26, bc, 0, _fb)
	var full := player.carried >= player.capacity()
	var lc := UiKit.AMBER if full else Color(.80, .77, .70)
	draw_texture_rect(UiKit.icon("hopper", lc), Rect2(M, by - 44, 42, 42), false)
	var hr := Rect2(M + 48, by - 32, 270, 18)
	_bar(hr, 0, lc)
	var x := hr.position.x
	var fill_scale := minf(1, _load * player.capacity() / maxf(.01, player.carried))
	for m in 5:   # stacked by material
		var w := hr.size.x * fill_scale * player.hopper[m] / maxf(player.capacity(), player.carried)
		draw_rect(Rect2(x, hr.position.y, w, hr.size.y), Data.MAT_COLOR[Data.MATERIALS[m]])
		x += w
	_text(Vector2(M + 334, by - 15), "%s / %s" % [Game.fmt(floorf(player.carried)), Game.fmt(player.capacity())], 24, lc)
	if player.near_base or player.near_pad:
		_text(Vector2(M + 334, by - 57), "Charging" if _batt < .985 else "Charged", 24, UiKit.CORE)
	elif _batt < .3:
		_text(Vector2(M + 334, by - 57), "%d s left" % ceili(player.battery / (Data.DRAIN_IDLE + Data.DRAIN_WALK) / Game.stat.drain), 24, bc)
	# --- bottom right: unlocked abilities
	var ax := W - M
	for a in [["scan", "scan", player.scan_cd / Player.SCAN_COOLDOWN], ["wave", "wave", player.wave_cd / 5.0], ["slam", "slam", 0.0], ["dash", "dash", player.dash_cd / 1.6], ["pull", "magnet", 0.0], ["recall", "recall", 0.0]]:
		if Game.stat[a[0]] > 0:
			ax -= 66
			var r := Rect2(ax, by - 66, 56, 56)
			draw_rect(r, Color(.05, .05, .05, .72))
			draw_rect(r, UiKit.LINE, false, 1.5)
			draw_texture_rect(UiKit.icon("home" if a[0] == "recall" else a[1], UiKit.TEXT if a[2] <= 0 else UiKit.DIM), r.grow(-10), false)
			if a[2] > 0:
				draw_rect(Rect2(r.position, Vector2(56, 56 * a[2])), Color(0, 0, 0, .6))
				if a[0] == "scan":
					_text(r.get_center() + Vector2(0, 9), "%ds" % ceili(player.scan_cd), 24, UiKit.TEXT, 1, _fb)
			_text(Vector2(ax + 28, by + 14), player.seat.glyph(a[1]), 18, UiKit.DIM, 1)
	# --- centre: reticle, target, charge ring
	var c := area * .5
	var i := player.aim_help.target()
	var hot := i >= 0
	draw_circle(c, 2.6, Color(1, .82, .5) if hot else Color(1, 1, 1, .55))
	if hot:
		if i == player.aim_item:
			draw_arc(c, 13, 0, TAU, 32, Color(1, .8, .45, .5), 1.6, true)
		else:      # a step away: the punch goes there
			for k in 4:
				draw_arc(c, 15, k * PI / 2 + .35, (k + 1) * PI / 2 - .35, 8, Color(1, .8, .45, .5), 1.6, true)
		if i == player.aim_item and player.aim_weak:
			for k in 4:
				draw_line(c + Vector2.from_angle(PI * (.25 + .5 * k)) * 12, c + Vector2.from_angle(PI * (.25 + .5 * k)) * 22, Color(1, .42, .26), 3.0, true)
		var d: Dictionary = Data.trash[world.trash.type[i]]
		var hp := world.trash.hp[i] / world.trash.hp0[i]
		if d.tier >= 2 or hp < 1:
			_text(c + Vector2(0, 58), d.name, 24, Color(UiKit.TEXT, .92), 1)
			_bar(Rect2(c.x - 60, c.y + 68, 120, 4), hp, UiKit.AMBER)
	if player.pulling:
		var marker := c - Vector2(0, 50)
		draw_circle(marker, 21, UiKit.BG, true, -1, true)
		draw_texture_rect(UiKit.icon("magnet", UiKit.CORE), Rect2(marker - Vector2.ONE * 15, Vector2.ONE * 30), false)
		for side in [-1, 1]:
			var tip := marker + Vector2(25 * side, 0)
			for dy in [-7, 7]:
				draw_line(tip, tip + Vector2(8 * side, dy), UiKit.CORE, 3, true)
	var stash := world.bundles.closest(player.position, 7.0)
	if stash:
		var at := stash.position + Vector3(0, .75 * stash.size_ + .35, 0)
		if not player.cam.cam.is_position_behind(at):
			var fade := smoothstep(7.0, 5.0, stash.position.distance_to(player.position))
			_text(player.cam.cam.unproject_position(at) * area / player.cam.cam.get_viewport().get_visible_rect().size, "%s scrap" % Game.fmt(ceilf(stash.total)), 24, Color(UiKit.AMBER, fade), 1)
	if player.unloader.busy():      # how much of the hopper is left to empty
		var left := clampf(player.carried / maxf(1, player.unloader._full), 0, 1)
		draw_arc(c, 26, 0, TAU, 48, Color(0, 0, 0, .35), 5, true)
		draw_arc(c, 26, -PI / 2, -PI / 2 + TAU * (1.0 - left), 48, UiKit.AMBER, 5, true)
	player.unloader.rhythm.draw(self, c)
	if player.slam_charge >= 0:
		draw_arc(c, 26, -PI / 2, -PI / 2 + TAU * player.slam_charge, 48, UiKit.AMBER, 5, true)
	player.streak.draw(self, c)
	if player.scan_item >= 0 and world.trash.alive[player.scan_item]:
		_richest(player.scan_item)
	player.rally_call.draw(self, c)
	# Keep danger legible over markers projected from the world.
	if _explosive(i) or _explosive(player.carry.item):
		_draw_explosive(c)
	if _hit_left > 0:
		_draw_hit(c)
	_compass(W, M)
	if player.recovery and not player.dead:
		_recovery()
	if partner:
		_name_partner()
		_draw_partner_warning(Vector2(W * .5 - 62, M + 104))
	# --- hints, toasts, cards
	if _hint != "" and _card.is_empty():
		var tw := minf(area.x - 104, _f.get_string_size(_hint, 0, -1, int(28 * Game.settings.text_scale)).x)
		draw_style_box(UiKit.box(Color(.03, .03, .03, .72), Color(.4, .33, .22, .7), 1, 0), Rect2(c.x - tw / 2 - 28, H - 178, tw + 56, 52))
		_text(Vector2(c.x, H - 143), _hint, 28, UiKit.TEXT, 1)
	var toast_y := H - 210 if _card.is_empty() else H * CARD_Y - 108      # above the card
	for k in _toasts.size():
		var t := _toasts[k]
		var a := minf(1, t.t * 5) * minf(1, (4.2 - t.t) * 1.6)
		var col: Color = {"life": UiKit.LIFE, "warn": UiKit.WARN.lightened(.2), "watts": UiKit.AMBER, "cores": UiKit.CORE, "chips": UiKit.CHIP}.get(t.kind, UiKit.TEXT)
		if t.kind in Data.MATERIALS:      # a survey, in the colour of its marks
			col = Survey.color(t.kind).lerp(UiKit.TEXT, .35)
		_text(Vector2(c.x, toast_y - (_toasts.size() - 1 - k) * 36 + (1 - minf(1, t.t * 5)) * 12), t.text, 26, Color(col, a), 1)
	if not _card.is_empty():
		_draw_card(c)
	if player.travel.open:
		player.travel.draw(self)
	if _flash > 0:
		draw_rect(Rect2(Vector2.ZERO, area), Color(.8, .95, .6, _flash * _flash * .22))
	if _fade > .004:
		draw_rect(Rect2(Vector2.ZERO, area), Color(0, 0, 0, _fade))
		if player.dead:
			_text(c, "POWER LOST", 54, Color(UiKit.WARN, _fade), 1, _title)
			_text(c + Vector2(0, 46), "A Reclaimer winch drags you home. Half your load stays behind." if Game.stat.blackbox <= 0 else "A Reclaimer winch drags you home. Your load is safe.", 26, Color(UiKit.DIM, _fade), 1)


## Fixed ticks leave the aim dot clear. Critical hits point inward, even without colour.
func _draw_hit(c: Vector2) -> void:
	var alpha := smoothstep(0, .14, _hit_left)
	var ink := Color(UiKit.AMBER if _critical else Color.WHITE, alpha)
	for k in 4:
		var dir := Vector2.from_angle(k * PI / 2)
		var tip := c + dir * 18
		var end := c + dir * 32
		var line := PackedVector2Array([tip, end])
		if _critical:
			var wing := dir.orthogonal() * 10
			line = PackedVector2Array([end - wing, tip, end + wing])
		draw_polyline(line, Color(0, 0, 0, .85 * alpha), 8, true)
		draw_polyline(line, ink, 4, true)


func _scrim(r: Rect2, corner: int) -> void:
	var k := Color(0, 0, 0, .16 + .30 * world.heal)
	var o := Color(0, 0, 0, 0)
	var p := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var dark: int = [0, 1, 3][corner]
	var cols := PackedColorArray([o, o, o, o])
	cols[dark] = k
	var a := (dark + 1) % 4
	var b := (dark + 3) % 4
	draw_polygon(PackedVector2Array([p[dark], p[a], p[b]]), PackedColorArray([k, o, o]))


func _draw_card(c: Vector2) -> void:
	var life := 8.0 if _card.body != "" else 4.5
	var a := smoothstep(0, .7, _card.t) * smoothstep(life, life - 1.0, _card.t)
	var y := area.y * CARD_Y
	var g := 520.0 * smoothstep(0, 1.1, _card.t)
	draw_rect(Rect2(0, y - 92, area.x, 210 if _card.body != "" else 150), Color(0, 0, 0, .42 * a))
	draw_rect(Rect2(c.x - g / 2, y + 18, g, 2), Color(_card.color, a))
	_text(Vector2(c.x, y), _card.title, 58, Color(UiKit.TEXT, a), 1, _title)
	_text(Vector2(c.x, y + 50), _card.sub, 24, Color(_card.color, a), 1, _fs)
	if _card.body != "":
		_text(Vector2(c.x, y + 94), _card.body, 27, Color(UiKit.TEXT, a * smoothstep(1.0, 2.2, _card.t) * .9), 1, _fm)


## Pin the lost load to the world, or point back to it from the edge of this player's view.
func _recovery() -> void:
	var at := player.recovery.location(world.scrap)
	if at == Vector3.INF:
		player.recovery = null
		return
	var cam := player.cam.cam
	var d := at - player.position
	var label := "Lost scrap  %d m" % roundi(d.length())
	var width := _fb.get_string_size(label, 0, -1, int(24 * Game.settings.text_scale)).x + 32
	var margin := width * .5 + 36
	at.y += 1.5
	var tip := Vector2.ZERO
	var side := 0
	if cam.is_position_behind(at):
		side = 1 if cam.to_local(at).x >= 0 else -1
	else:
		tip = cam.unproject_position(at) * area / cam.get_viewport().get_visible_rect().size
		if tip.x < margin or tip.x > area.x - margin:
			side = -1 if tip.x < area.x * .5 else 1
	var pos := Vector2(tip.x, clampf(tip.y - 56, 150, area.y * .58))
	if side:
		pos = Vector2(margin if side < 0 else area.x - margin, area.y * .45)
	var height: float = 32 * Game.settings.text_scale + 10
	var rect := Rect2(pos - Vector2(width, height) * .5, Vector2(width, height))
	draw_style_box(UiKit.box(Color(.03, .06, .07, .92), UiKit.CORE, 2, 8), rect)
	_text(pos + Vector2(0, 8 * Game.settings.text_scale), label, 24, UiKit.TEXT, 1, _fb)
	var dir := Vector2(side, 0) if side else Vector2.DOWN
	var end := pos + dir * ((width if side else height) * .5 + 20)
	var wing := dir.orthogonal() * 11
	var arrow := PackedVector2Array([end - dir * 10 - wing, end, end - dir * 10 + wing])
	draw_polyline(arrow, Color(0, 0, 0, .8), 9, true)
	draw_polyline(arrow, UiKit.CORE, 5, true)


## Point at the same piece the pulse named, even when it rolls away. Guide a turn if it's behind us.
func _richest(i: int) -> void:
	var cam := player.cam.cam
	var at := world.trash.center(i)
	var target: Vector2
	if cam.is_position_behind(at):
		target = Vector2(-area.x if cam.to_local(at).x < 0 else area.x * 2, area.y * .5)
	else:
		target = cam.unproject_position(at) * area / cam.get_viewport().get_visible_rect().size
	var dir := Vector2.UP if target.y < 164 else Vector2.DOWN
	if target.x < 100 or target.x > area.x - 100:
		dir = Vector2.LEFT if target.x < 100 else Vector2.RIGHT
	var offset := 64 if dir.x == 0 else 118
	var margin := Vector2(118, 100)
	var label := (target - dir * offset).clamp(margin, area - margin)
	var tip := label + dir * (offset - 18)
	var side := dir.orthogonal()
	var a := clampf(player.scan_left, 0, 1)
	var col := Color(UiKit.AMBER, a)
	_text(label + Vector2(0, 8), "Richest", 25, col, 1, _fb)
	draw_colored_polygon(PackedVector2Array([tip + dir * 3, tip - dir * 21 + side * 17, tip - dir * 21 - side * 17]), Color(0, 0, 0, .8 * a))
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 18 + side * 12, tip - dir * 18 - side * 12]), col)


## Thin bearing strip: the Drop-off machine, districts, relay pads.
func _compass(W: float, M: float) -> void:
	var cw := 340.0 if partner else 560.0
	var cx := W * .5
	var y := M + 8
	draw_rect(Rect2(cx - cw / 2, y + 14, cw, 1.5), Color(1, 1, 1, .16))
	var marks: Array = [[world.dropoff.position, "home", UiKit.AMBER, ""]]
	for i in world.def.zones.size():
		if not Game.city_state(world.key).restored[i]:
			var z: Vector2 = world.def.zones[i].pos
			marks.append([Vector3(z.x, 0, z.y), "", UiKit.TEXT if i == _zone else UiKit.DIM, ""])
	for p in world.pads:
		if Game.stat.relay > 0:
			marks.append([p, "pad", UiKit.CORE, ""])
	if partner:
		marks.append([partner.position, "bot", _partner_color(), ""])
	for b in world.bundles.all:      # scrap left behind
		var d := b.position - player.position
		var ang := angle_difference(atan2(-d.x, -d.z), player.cam.yaw) / 1.25
		if absf(ang) < 1 and d.length() < 70:
			var at := Vector2(cx + ang * cw * .5, y + 15)
			var r := clampf(3.0 + b.size_ * 1.6, 3.5, 6.5)
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]),
				Color(UiKit.AMBER, (1.0 - absf(ang) * .55) * smoothstep(70, 45, d.length())))
	for t in world.capsules.all:      # time capsules that came free
		if not t.buried and t.position.distance_to(player.position) < 45:
			marks.append([t.position, "", UiKit.CORE, ""])
	for m in marks:
		var d: Vector3 = m[0] - player.position
		d.y = 0
		var ang := angle_difference(atan2(-d.x, -d.z), player.cam.yaw)
		var f := ang / 1.25
		if absf(f) > 1:
			if m[1] != "home":
				continue
			f = signf(f)
		var x := cx + f * cw * .5
		var al := 1.0 - absf(f) * .55
		if m[1] != "":
			var r := 14.0
			if m[1] == "home" and player.hopper_full.on:      # a full load belongs there
				var beat := .5 + .5 * sin(Time.get_ticks_msec() * .001 * 7)
				r += 7.0 * beat
				al = lerpf(al, 1.0, .4 + .6 * beat)
			draw_texture_rect(UiKit.icon(m[1], m[2]), Rect2(x - r, y - 4 - r, r * 2, r * 2), false, Color(1, 1, 1, al))
			if m[1] == "home":
				_text(Vector2(x, y + 36), "%d m" % int(d.length()), 23, Color(UiKit.DIM, al), 1, _fm)
		else:
			draw_colored_polygon(PackedVector2Array([Vector2(x, y + 8), Vector2(x - 6, y - 2), Vector2(x + 6, y - 2)]), Color(m[2], al))


# Match the partner's trail home, including its recovery threshold.
func _partner_warning() -> String:
	if not partner or not partner.way_home.on:
		return ""
	return "P%d LOW BATTERY" % (partner.seat.index + 1)


func _draw_partner_warning(center: Vector2) -> void:
	var label := _partner_warning()
	if label.is_empty():
		return
	var px := int(26 * Game.settings.text_scale)
	var width := _fb.get_string_size(label, 0, -1, px).x + 72
	var box := Rect2(center - Vector2(width, px + 28) * .5, Vector2(width, px + 28))
	var ink := UiKit.WARN.lightened(.3)
	draw_style_box(UiKit.box(Color(.03, .03, .03, .85), UiKit.WARN, 2, 0), box)
	_text(center + Vector2(20, px * .35), label, 26, UiKit.TEXT, 1, _fb)
	# Camera-relative bearing stays visible even behind the compass range.
	var d := partner.position - player.position
	var forward := Vector2(d.x, d.z).rotated(player.cam.yaw).normalized()
	var at := Vector2(box.position.x + 28, center.y)
	if forward.is_zero_approx():
		draw_circle(at, 6, ink)
		return
	var side := forward.orthogonal() * 12
	draw_colored_polygon(PackedVector2Array([at + forward * 17, at - forward * 12 + side,
		at - forward * 6, at - forward * 12 - side]), ink)


func _partner_color() -> Color:
	return UiKit.AMBER if partner.seat.index == 0 else Color(.42, .70, 1.)


func _name_partner() -> void:
	var cam := player.cam.cam
	var at := partner.shown_pos() + Vector3(0, 2.35 * partner.rig.size, 0)
	if cam.is_position_behind(at):
		return
	var far := at.distance_to(cam.global_position)
	_text(cam.unproject_position(at) * area / cam.get_viewport().get_visible_rect().size, "Player %d" % (partner.seat.index + 1), 24,
		Color(_partner_color(), lerpf(.95, .55, smoothstep(10, 60, far))), 1)
