class_name Journal
extends VBoxContainer
## What this game has found so far, on three pages. Menus makes it fresh each time it opens; the game is paused meanwhile.
## It never names what is not found yet: that would give away what the city still hides.

const PAGES := ["Memories", "Wildlife", "Trash"]
const TALL := 730.0                  ## of the part that scrolls
const WIDE := 1400.0
const SCROLL := 900.0                ## speed, units per second

var world: CityWorld
var page := 0
var _scroll := ScrollContainer.new()
var _at := 0.0                       ## the container only keeps whole units


func _init(w: CityWorld) -> void:
	world = w
	_scroll.custom_minimum_size = Vector2(WIDE, TALL)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	turn_to(0)


## Up and down scroll, because the buttons of the journal are all in one row.
func _process(dt: float) -> void:
	var y := Input.get_axis("ui_up", "ui_down")
	if y == 0:
		_at = _scroll.scroll_vertical      # the wheel moves it too
		return
	var bar := _scroll.get_v_scroll_bar()
	_at = clampf(_at + y * SCROLL * dt, 0, maxf(0, bar.max_value - bar.page))
	_scroll.scroll_vertical = roundi(_at)


func turn_to(n: int) -> void:
	page = n
	for c in _scroll.get_children():
		if not c is ScrollBar:
			_scroll.remove_child(c)
			c.queue_free()
	var v := VBoxContainer.new()
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 5)
	var m := MarginContainer.new()
	m.size_flags_horizontal = SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_right", 24)      # keeps clear of the scroll bar
	m.add_child(v)
	_scroll.add_child(m)
	_scroll.scroll_vertical = 0
	_at = 0
	match n:
		0: _memories(v)
		1: _wildlife(v)
		2: _trash(v)


func _line(to: Control, text: String, col := UiKit.TEXT, size_ := 24, weight := "Medium") -> void:
	var l := UiKit.label(text, size_, col, weight)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	to.add_child(l)


func _heading(to: Control, text: String, first := false) -> void:
	if not first:
		var gap := Control.new()
		gap.custom_minimum_size.y = 8
		to.add_child(gap)
	_line(to, text, UiKit.DIM, 26, "SemiBold")


# ---- the memory of each district and the lines of its time capsules ---------------------------
func _district(v: Control, z: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	_line(row, world.def.zones[z].name, UiKit.TEXT, 26, "SemiBold")
	if Game.city_state(world.key).restored[z]:
		row.add_child(UiKit.label("Restored", 24, UiKit.LIFE))
		return
	var p := world.trash.zone_progress(z)
	var bar := Control.new()
	bar.custom_minimum_size.x = 220
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func(): CityMap._progress(bar, Rect2(0, bar.size.y / 2 - 4, bar.size.x, 8), p))
	row.add_child(bar)
	var status := UiKit.label("%d%% cleared" % int(p * 100), 24)
	status.custom_minimum_size.x = 160
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(status)


func _memories(v: Control) -> void:
	var st := Game.record(world.key)
	var zones := world.def.zones
	var lines := Capsules.found(world.key)
	var all := 0
	for zn in zones:
		all += zn.get("capsules", []).size()
	_heading(v, "%d of %d memories     %d of %d time capsules" % [st.memories.size(), zones.size(), lines.size(), all], true)
	if lines.size() < all:
		_line(v, "Use the survey pulse near piles. Dig where they glow, then walk up to uncovered capsules.", UiKit.CORE)
	_line(v, "Clear %d%% of a district to restore it and uncover its memory." % int(Data.ZONE_RESTORE * 100))
	for site in world.repairs:
		if site is NeighborhoodJob and (site.job.on or site.job.get("discovered", false)):
			_line(v, site.title + " · " + (site.story if site.job.on else site.status()), UiKit.LIFE if site.job.on else UiKit.CORE)
	for z in zones.size():
		_district(v, z)
		if z in st.memories:
			_line(v, zones[z].memory, UiKit.LIFE)
		for c in lines:
			if c.zone == z:
				_line(v, c.line, UiKit.AMBER)
		var remaining := world.capsules.all.filter(func(c): return c.id / Capsules.PER_ZONE == z)
		if not remaining.is_empty():
			var buried := remaining.filter(func(c): return c.buried).size()
			var clues := PackedStringArray()
			if buried > 0:
				clues.append("%d buried" % buried)
			if buried < remaining.size():
				clues.append("%d uncovered" % (remaining.size() - buried))
			_line(v, "Time capsules     " + "     ".join(clues), UiKit.CORE)


# ---- animals that came back -------------------------------------------------------------------
func _wildlife(v: Control) -> void:
	var back: Array = Game.record(world.key).species
	var all: Array[String] = world.fauna.returning()
	for n: String in back:
		if not n in all:      # an older version had it
			all.append(n)
	var met: Dictionary = Game.record(world.key).met
	_heading(v, "%d of %d species returned     %d of %d met" % [back.size(), all.size(), all.filter(func(n): return met.has(n)).size(), all.filter(world.fauna.can_meet).size()], true)
	var g := _grid(v, 3)
	for n in all:
		if n in back:
			_cell(g, n, _where(int(met[n])) if met.has(n) else "")


func _where(z: int) -> String:
	return "met near " + world.def.zones[z].name if z >= 0 else "met"


# ---- trash broken in all cities ---------------------------------------------------------------
## Kinds that share a name count as one: [[name, broken], ...]. The trash of this city and all that was broken before, in the order
## of the data. Street wreckage is listed only once broken, since it sinks into healed ground and may be gone for good.
static func kinds(w: CityWorld, wreckage: bool) -> Array:
	var here := {}
	for t in w.trash.type:
		here[t] = true
	var sum := {}
	for t in Data.trash.size():
		var d: Dictionary = Data.trash[t]
		var n: int = Game.kinds.get(d.id, 0)
		if d.has("wreck") == wreckage and (n > 0 or here.has(t) and not wreckage):
			sum[d.name] = sum.get(d.name, 0) + n
	return sum.keys().map(func(k): return [k, sum[k]])


func _trash(v: Control) -> void:
	for wreckage in [false, true]:
		var list := kinds(world, wreckage)
		if wreckage and list.is_empty():
			continue
		var known := list.filter(func(k): return k[1] > 0)
		_heading(v, "Street wreckage broken" if wreckage else "%d of %d kinds of trash broken" % [known.size(), list.size()], not wreckage)
		var g := _grid(v, 4)
		for k in known:
			_cell(g, k[0], Game.fmt(k[1]))


func _grid(v: Control, columns: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 44)
	g.add_theme_constant_override("v_separation", 3)
	v.add_child(g)
	return g


func _cell(g: GridContainer, text: String, note := "") -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = SIZE_EXPAND_FILL
	g.add_child(row)
	var l := UiKit.label(text, 24, UiKit.TEXT, "Medium")
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(l)
	if note != "":
		row.add_child(UiKit.label(note, 24, UiKit.AMBER))
