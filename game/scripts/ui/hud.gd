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
var _fade_speed := .9
var _zone := -1
var _zone_t := 0.0
var _hint := ""
var _idle := 0.0
var _flash := 0.0
var _hit_left := 0.0
var _critical := false
var _wave_no := 0.0            ## 1 when Kinetic Wave is refused, then falls
var _goal_line := GoalLine.new()
var _district := DistrictPanel.new()
var _lessons: Lessons
var _taught := false           ## the line on the screen is that of _lessons
var _flow := WattsFlow.new()
var _pop := 0.0                ## the total just reached 10, 100, 1000 ...
var _compass := Compass.new()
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
	Game.watts_changed.connect(func(v, d):
		if d > 0:
			_pulse = 1.0
			if WattsFlow.tenfold(v - d, v):
				_pop = 1.0)
	Game.cores_changed.connect(func(_v, d):
		if d > 0: _core_pulse = 1.0)
	Game.os_installed.connect(func(tier):
		card("OS %d" % tier, "STATIONS CATCH %d%%" % SkillTree.catches(tier), "More ranks for your helper robots are open in the upgrades.", UiKit.CORE))
	Game.chips_changed.connect(func(_v, d):
		if d > 0:
			_chip_pulse = 1.0
			if Game.total_chips == d and not world is MetroWorld:      # the Portland fountain explains Chips
				card("RARE SALVAGE", "+" + Game.chips_text(d).to_upper(), "Robots and machines are built with Chips. Break electronics to find more.", UiKit.CHIP))
	Game.toast.connect(toast)
	Game.zone_restored.connect(_on_zone)
	Game.city_unlocked.connect(func(c):
		card("%s IS WITHIN REACH" % Data.CITIES[c].title, "Open the world map to travel, or stay and finish here." if ResourceLoader.exists("res://scripts/world/cities/%s.gd" % c) else "The road there is not open in this preview. Keep healing this one.", "", UiKit.CORE))


func bind(w: CityWorld, p: Player) -> void:
	world = w
	player = p
	partner = null
	_goal_line = GoalLine.new()
	_goal_line.seen()
	_district = DistrictPanel.new()
	_lessons = Lessons.new(p)
	_taught = false
	_flow = WattsFlow.new()
	if not w.reclaimer.burned.is_connected(_on_burned):
		w.reclaimer.burned.connect(_on_burned)
	_compass = Compass.new()
	for o in w.players:
		if o != p:
			partner = o
	p.winch.cut.connect(func():
		_fade = 1
		_fade_goal = 1)
	p.covered.connect(func(yes: bool):
		_fade = 1
		_fade_goal = 1 if yes else 0
		_fade_speed = 2.5)
	p.rebooted.connect(func():
		_fade_goal = 0
		_fade_speed = 4.0      # in time to see it drop onto the plate
		toast("Rebooted " + ("at the Drop-off" if p.position.distance_to(w.dropoff.position) < 30 \
			else "beside the truck" if w.truck and p.position.distance_to(w.truck.position) < 12 else "beside the other robot"), "info")
		if p.position.distance_to(w.dropoff.position) < 30 and w.truck and w.truck.tow_available():
			toast("Truck %d m away • Recover it at the truck bay beside the Drop-off" % roundi(p.position.distance_to(w.truck.position)), "info"))
	p.denied.connect(func(r):
		toast(r, "warn")
		Sfx.play("denied", -10))
	p.wave_refused.connect(func():
		_wave_no = 1.0
		Sfx.play("ui_move", -3, .55))
	p.told.connect(toast)
	_hit_left = 0.0
	_wave_no = 0.0
	p.punch_landed.connect(func(critical: bool):
		_hit_left = .26
		_critical = critical)
	w.species_arrived.connect(func(n):
		toast("%s returned to the city" % n, "life")
		if p.seat.index < 1:
			Sfx.play("memory_found", -10))
	w.capsules.opened.connect(func(line, watts): card("TIME CAPSULE", "+%s W" % Game.fmt(watts), line, UiKit.AMBER))
	if w.cranes:
		w.cranes.told.connect(func(title, sub, body): card(title, sub, body, UiKit.AMBER))
	_card = {}      # of the game before
	_cards.clear()
	_toasts.clear()
	_fade = 1
	_fade_goal = 0
	_fade_speed = .9


func toast(text: String, kind := "info") -> void:
	for t in _toasts:
		if t.text == text:
			t.t = 0.0
			return
	# Keep the reticle clear when several milestones land together.
	var entry := {"text": text, "kind": kind, "t": 0.0}
	if kind in ["warn", "tow"]:
		_toasts.push_front(entry)
	else:
		_toasts.append(entry)
	if _toasts.size() > 6:
		_toasts.pop_back()


func card(title: String, sub := "", body := "", col := UiKit.AMBER) -> void:
	_cards.append({"title": title, "sub": sub, "body": body, "t": 0.0, "color": col})


## Play begins again, and the living city hands over what it gathered meanwhile.
func welcome(gain: float) -> void:
	card("WELCOME BACK", "+%s W" % Game.fmt(gain), "%s is %d%% alive" % [Data.CITIES[world.key].title.capitalize(), int(world.heal * 100)], UiKit.LIFE)


func _on_burned(watts: float, at: Vector3) -> void:
	if is_instance_valid(player) and player.position.distance_to(at) < WattsFlow.REACH:
		_flow.pay(watts, WattsFlow.seen(player.cam.cam, at))


func _on_zone(key: String, z: int) -> void:
	var zn: Dictionary = world.def.zones[z]
	var full: bool = Game.zones_restored(key) == world.def.zones.size()
	if player == null or player.seat.index < 1:
		Sfx.play("city_restored" if full else "district_restored", -2)
		Sfx.duck(Sfx.DUCK_MOST)
	card(String(zn.name).to_upper(), "DISTRICT RESTORED     +1 CORE     •     CHARGING ONLINE" if world is MetroWorld else "DISTRICT RESTORED     +1 CORE", zn.memory if Game.shift == 1 else "", UiKit.LIFE)      # a memory is found only once
	if Game.has_truck_bay() and Game.total_restored() == 1:
		card("FIRST CORE", "Slam, Plow or save 2 for OS 2?", "Free trials in Upgrades → Plan this trip → Core practice", UiKit.CORE)
	if Game.has_truck_bay() and Game.shift == 1 and Game.zones_restored(key) == 3:
		card("RIVER LIGHTS", "Portland projects are open", "See the world map. Your projects stay here when you travel.", UiKit.CORE)
	if full and Game.shift > 1:
		card(Game.city_title(), "SHIFT DONE     +2 CORES", "The same bench, the same river. You sit down for a minute before you look at the world map.", UiKit.LIFE)
	elif full:
		card(Data.CITIES[key].title + " LIVES", "CITY RESTORED     +2 CORES", "Something is singing in the trees. You stop to listen. It takes you a while to notice you have stopped.", UiKit.LIFE)
		if world is MetroWorld:
			card("ONE LAST STOP", "Celebrate at the fountain", "Return to the yard and interact beside the water.", UiKit.LIFE)
		card("SHIFT 2 IS OPEN", "The world map has it. This city stays as it is.", "", UiKit.CORE)
	_flash = 1


func _process(dt: float) -> void:
	_watts = lerpf(_watts, Game.watts, 1.0 - exp(-8.0 * dt))
	if absf(_watts - Game.watts) < 1:
		_watts = Game.watts
	_pulse = maxf(0, _pulse - dt * 2.5)
	_pop = maxf(0, _pop - dt * 1.6)
	if not get_tree().paused:
		_flow.tick(dt)
	_wave_no = maxf(0, _wave_no - dt * 3.5)
	_core_pulse = maxf(0, _core_pulse - dt * .8)
	_chip_pulse = maxf(0, _chip_pulse - dt * .8)
	_flash = maxf(0, _flash - dt * .7)
	_hit_left = maxf(0, _hit_left - dt)
	_fade = move_toward(_fade, _fade_goal, dt * _fade_speed)
	_zone_t += dt
	for t in _toasts.slice(0, 2):
		if player == null or player.flight == null:      # they wait until the camera is back
			t.t += dt
		if t.t > 4.2 or (t.kind == "tow" and (not player or not world or not world.truck or not world.truck.tow_confirmed(player))):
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
		_lessons.tick(player, dt, _taught and _card.is_empty() and player.flight == null)
		_hint = _lessons.text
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
		_taught = _hint != "" and _hint == _lessons.text
		_goal_line.tick(player, dt)
		if player.flight == null:      # it waits until the camera is back
			_district.tick(world, _zone, dt)
		_compass.tick(self, dt)
	queue_redraw()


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
	if bare or player.flight or player.winch.on:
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
		elif player.winch.on and not bare:
			_power_lost()
		return
	var W := area.x
	var H := area.y
	var M := 48.0
	var now := Time.get_ticks_msec() * .001
	player.low_power.draw(self)      # below everything else
	# Soft dark corners keep the overlay readable against bright skies.
	_scrim(Rect2(0, 0, 520, 305), 0)
	_scrim(Rect2(W - 560, 0, 560, 330), 1)
	_scrim(Rect2(0, H - 220, 640, 220), 2)
	# --- top left: currencies
	var wc := UiKit.AMBER.lerp(Color(1, .95, .8), _pulse)
	var coin := Rect2(M, M - 6, 44, 44)
	draw_texture_rect(UiKit.icon("coin", wc), coin.grow(4 * _flow.bump + 6 * _pop), false)
	var ws := int(46 * (1.0 + .4 * _pop * _pop))
	_text(Vector2(M + 56, M + 32), Game.fmt(_watts), ws, wc, 0, _fb)
	var ww := _fb.get_string_size(Game.fmt(_watts), 0, -1, int(ws * Game.settings.text_scale)).x
	_text(Vector2(M + 64 + ww, M + 32), "W", 26, UiKit.DIM)
	var sx := M + 80 + ww + _f.get_string_size("W", 0, -1, int(26 * Game.settings.text_scale)).x
	_flow.draw_sum(self, Vector2(sx, M + 32), _compass.left(self) - 20 - sx)
	_flow.draw_sparks(self, coin.get_center())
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
	var boost := player.streak.overdrive
	var fill := boost / BreakStreak.BOOST if boost > 0 else player.streak.charge
	var title := "OVERDRIVE   %ds   ×2" % ceili(boost) if boost > 0 else "OVERDRIVE   %d%%" % floori(fill * 100)
	_text(Vector2(M, ly), title, 22, UiKit.AMBER if boost > 0 else UiKit.TEXT, 0, _fm)
	_bar(Rect2(M, ly + 10, 280, 6), fill, UiKit.AMBER)
	if player.trial > 0:
		_text(Vector2(M + 295, ly), "TOOL TRIAL  %ds" % ceili(player.trial), 22, UiKit.CORE, 0, _fm)
	ly += 46 + 24 * maxf(0, Game.settings.text_scale - 1.0)
	if world.compound.queued > .5:
		var below: float = ly + 24 + 28 * Game.settings.text_scale if _goal_line.wanted() else ly      # so that the goal stays in place
		_text(Vector2(M, below), "%s scrap on the line" % Game.fmt(ceilf(world.compound.queued)), 22, UiKit.DIM, 0, _fm)
	_goal_line.draw(self, M, ly)
	# --- top right: city and district
	_text(Vector2(W - M, M + 18), Game.city_title(), 24, UiKit.TEXT, 2, _fs)
	_bar(Rect2(W - M - 280, M + 32, 280, 5), world.heal, UiKit.LIFE)
	_text(Vector2(W - M, M + 62), "%d%% alive" % int(world.heal * 100), 24, UiKit.DIM, 2, _fm)
	_district.draw(self, W - M, M + 74)
	# --- bottom left: battery and hopper
	var by := H - M
	var bc := UiKit.WARN.lerp(Color(1, .7, .4), .5 + .5 * sin(now * 8)) if _batt < .2 else Color(.80, .77, .70)
	draw_texture_rect(UiKit.icon("battery", bc), Rect2(M, by - 86, 42, 42), false)
	_bar(Rect2(M + 48, by - 74, 270, 18), _batt, bc, int(clampf(Game.stat.battery / 25.0, 4, 16)))
	if player.battery < Game.stat.battery * .2 and player.needs_charge():
		_text(Vector2(M, by - (146 if world.truck and world.truck.gap(player.position) < 14 else 104)), "LOW BATTERY", 26, bc, 0, _fb)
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
	elif player.needs_charge():
		_text(Vector2(M + 334, by - 57), "%d s walking" % ceili(player.battery / (Data.DRAIN_IDLE + Data.DRAIN_WALK) / Game.stat.drain), 24, bc)
	var truck := world.truck
	if truck and truck.own and (player.truck or truck.gap(player.position) < 14):
		var share := truck.volume() / Truck.capacity()
		var tc := UiKit.AMBER if truck.room() <= 0 else Color(.80, .77, .70)
		draw_texture_rect(UiKit.icon("truck", tc), Rect2(M, by - 128, 42, 42), false)
		_bar(Rect2(M + 48, by - 116, 270, 18), share, tc)
		_text(Vector2(M + 334, by - 99), "%s / %s" % [Game.fmt(floorf(truck.volume())), Game.fmt(Truck.capacity())], 24, tc)
		if not player.truck and world.lessons and world.lessons.can_mark(player):
			_text(Vector2(M, by - 149), "Aim at trash • Hold [%s] for a haul lane" % player.seat.glyph("scan"), 21, UiKit.CORE)
		if player.truck and truck.riders.size() > 1 and truck.riders[0] == player:
			_text(Vector2(M, by - 149), "Passenger controls the tools", 21, UiKit.CORE)
		elif player.truck:
			var kit := truck.tools
			var road := "[%s] Road pickup %s" % [player.seat.glyph("sprint"), "on" if truck.pickup else "off"]
			if truck.riders[0] != player:
				road = "Passenger • Aim with the camera"
			elif truck.bin.left > 0:
				road += "     Bin  %d s" % ceili(truck.bin.left)
			elif Game.rank("f_bed") >= Truck.BIN_RANK:
				road += "     [%s] Drop bin when stopped" % player.seat.glyph("recall")
			_text(Vector2(M, by - 272), road, 22, tc)
			if kit.bots.size() and not Game.rank("f_deploy"):
				_text(Vector2(M,by-242),"%s  Deploy or recall pickers" % Controls.glyph("wave",player.seat.pad()),21,tc)
			if kit.active == "claw":
				_text(Vector2(M, by - 149), "[%s] Switch   [%s] Claw   %d / 25" % [player.seat.glyph("scan"), player.seat.glyph("slam"), kit.power], 21, UiKit.CORE)
			elif kit.active == "monitor":
				_text(Vector2(M, by - 149), "[%s] Switch   [%s] Fire monitor   %d / 15" % [player.seat.glyph("scan"), player.seat.glyph("slam"), kit.power], 21, UiKit.CORE)
			elif kit.active == "sweeper":
				var left := CleanupShift.LIMIT - int(world.lessons.logbook.get("swept", 0))
				var name_ := "Sweeper" if Game.rank("f_scoop") else "Sweeper trial • %d left" % left
				_text(Vector2(M, by - 149), "[%s] Switch   Hold [%s] %s • Spare glass" % [player.seat.glyph("scan"), player.seat.glyph("slam"), name_], 21, UiKit.CORE)
			elif kit.active != "":
				_text(Vector2(M,by-149), "%s  %s    %s  Fire  %d / %d" % [Controls.glyph("scan",player.seat.pad()),Data.SKILLS[kit.active][1],Controls.glyph("slam",player.seat.pad()),kit.power,kit.COST[kit.active]],22,UiKit.AMBER)
			if Game.rank("f_sort"):
				_text(Vector2(M,by-180), "Organic %d   Plastic %d   Metal %d   Glass %d   Circuits %d   Blocks %d" % [truck.load_[0],truck.load_[1],truck.load_[2],truck.load_[3],truck.load_[4],Array(kit.blocks).reduce(func(a,b): return a+b,0)],20,tc)
			if Game.rank("f_gps"):
				_text(Vector2(M,by-211),truck.routes.hint,21,tc)
	# --- bottom right: unlocked abilities
	var ax := W - M
	for a in [["scan", "scan", player.scan_cd / Player.SCAN_COOLDOWN], ["wave", "wave", player.wave_cd / 5.0], ["slam", "slam", 0.0], ["dash", "dash", player.dash_cd / 1.6], ["pull", "magnet", 0.0], ["recall", "recall", 0.0]]:
		if a[0] != "recall" or Game.stat.recall > 0:
			ax -= 66
			var no := _wave_no if a[0] == "wave" else 0.0
			var r := Rect2(ax + sin(no * 40) * 7 * no, by - 66, 56, 56)
			draw_rect(r, Color(.05, .05, .05, .72))
			draw_rect(r, UiKit.LINE.lerp(UiKit.WARN, no), false, 1.5)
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
	if player.truck == null:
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
		if world is MetroWorld and not player.pulling:
			var yard_job := (world as MetroWorld).fountain
			var local := yard_job.counts(i)
			var restores := world.trash.zone[i] < world.def.zones.size()
			var label := "Clear for fountain" if local else ("Restores district" if restores else "Scrap for Watts")
			if player.aim_weak and i == player.aim_item and not world.lessons.logbook.get("precision", false):
				label = "Punch the glow • Reveal nearby capsules"
			var color := UiKit.LIFE if local or restores else UiKit.AMBER
			if not player.carry.holding() and player.slam_charge < 0 and not player.unloader.owns_punch():
				if player._haymaker:
					label = "Perfect haymaker!" if player._perfect else "Haymaker!"
					color = UiKit.LIFE if player._perfect else UiKit.AMBER
				elif player.haymaker_next():
					var ready := player._punch_cd <= 0 and player.perfect_window()
					color = UiKit.LIFE if ready else UiKit.AMBER
					label = "Punch now!" if ready else "Haymaker"
					var progress := 1.0 - clampf(player._punch_cd * Game.stat.rate / .62, 0, 1)
					draw_arc(c, 27, -PI / 2, -PI / 2 + TAU * progress, 32, color, 3, true)
			_text(c - Vector2(0, 38), label, 22, color, 1)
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
	CraneTag.draw(self)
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
		var bright := .5 + .5 * player.charge_fx.flash if player.charge_fx.full else 0.0
		draw_arc(c, 26, -PI / 2, -PI / 2 + TAU * player.slam_charge, 48, UiKit.AMBER.lerp(Color.WHITE, bright), 5 + 3 * player.charge_fx.flash, true)
	player.streak.draw(self, c)
	if player.scan_item >= 0 and world.trash.alive[player.scan_item]:
		_richest(player.scan_item)
	player.rally_call.draw(self, c)
	# Keep danger legible over markers projected from the world.
	if _explosive(i) or _explosive(player.carry.item):
		_draw_explosive(c)
	if _hit_left > 0:
		_draw_hit(c)
	_compass.draw(self, M)
	if player.recovery and not player.dead:
		_recovery()
	if partner:
		_name_partner()
		_draw_partner_warning(Vector2(W * .5 - 62, M + 104))
	# --- hints, toasts, cards
	if _hint != "" and _card.is_empty():
		var tick := _taught and _lessons.ticked
		var room := 38.0 if tick else 0.0      # for the tick, left of the text
		var tw := minf(area.x - 104, _f.get_string_size(_hint, 0, -1, int(28 * Game.settings.text_scale)).x + room)
		draw_style_box(UiKit.box(Color(.03, .03, .03, .72), Color(.4, .33, .22, .7), 1, 0), Rect2(c.x - tw / 2 - 28, H - 178, tw + 56, 52))
		if tick:
			draw_texture_rect(UiKit.icon("check", UiKit.LIFE), Rect2(c.x - tw / 2 - 4, H - 166, 28, 28), false)
		_text(Vector2(c.x + room / 2, H - 143), _hint, 28, UiKit.LIFE if tick else UiKit.TEXT, 1)
	var toast_y := H - 210 if _card.is_empty() else H * CARD_Y - 108      # above the card
	var shown := mini(2, _toasts.size())
	for k in shown:
		var t := _toasts[k]
		var a := minf(1, t.t * 5) * minf(1, (4.2 - t.t) * 1.6)
		var col: Color = {"life": UiKit.LIFE, "warn": UiKit.WARN.lightened(.2), "tow": UiKit.WARN.lightened(.2), "watts": UiKit.AMBER, "cores": UiKit.CORE, "chips": UiKit.CHIP}.get(t.kind, UiKit.TEXT)
		if t.kind in Data.MATERIALS:      # a survey, in the colour of its marks
			col = Survey.color(t.kind).lerp(UiKit.TEXT, .35)
		_text(Vector2(c.x, toast_y - (shown - 1 - k) * 36 + (1 - minf(1, t.t * 5)) * 12), t.text, 26, Color(col, a), 1)
	if not _card.is_empty():
		_draw_card(c)
	if player.travel.open:
		player.travel.draw(self)
	if _flash > 0:
		draw_rect(Rect2(Vector2.ZERO, area), Color(.8, .95, .6, _flash * _flash * .22))
	if _fade > .004:
		draw_rect(Rect2(Vector2.ZERO, area), Color(0, 0, 0, _fade))


## In the lower third, so that the rescue can be seen above it. It stays there on the black screen.
func _power_lost() -> void:
	var at := Vector2(area.x * .5, area.y * .77)
	var a := smoothstep(.1, .5, player.winch.t)
	_text(at, "POWER LOST", 54, Color(UiKit.WARN, a), 1, _title)
	_text(at + Vector2(0, 46), "A winch drags you back. %s" % ("Half your load stays behind." if not player.cargo_protected else "Your load is safe."), 26, Color(UiKit.TEXT, a), 1)

	_text(at + Vector2(0, 88), "Recycling bonus kept", 26, Color(UiKit.AMBER, a), 1)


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


func _partner_warning() -> String:
	if not partner or not partner.needs_charge():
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
