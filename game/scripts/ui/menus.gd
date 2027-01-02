class_name Menus
extends Control
## Title, pause, settings, city map and world map. Plain Controls with focus, so pads and keyboards just work.

signal play_new
signal play_continue
signal play_coop(devices: Array[int])
signal travel(city: String, shift: int)
signal resume
signal to_title

const MAP_CREDIT := "Map data © OpenStreetMap contributors, Open Database License"

var stack: Array[String] = []
var world: CityWorld          ## the city that is loaded, for its map
var _root: Control
var _last_focus := {}   # screen: index of the button that led to a deeper screen
var _foot: Label
var _compound_screen: CompoundScreen
var _held := 0.0
var _in_game := false
var _shift_city := ""          ## asked about on the screen "confirm_shift"
const VACANT := -2
var _joined: Array[int] = [VACANT, VACANT]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiKit.theme()
	Controls.device_changed.connect(func(_pad): _prompts())
	Input.joy_connection_changed.connect(func(id: int, on: bool):
		if not on and id in _joined and is_open() and stack[-1] == "coop":
			_joined[_joined.find(id)] = VACANT
			_show())


func is_open() -> bool:
	return not stack.is_empty()


func open(screen: String, in_game := false) -> void:
	_in_game = in_game
	if _root and not stack.is_empty():
		_last_focus[stack[-1]] = _buttons().find(get_viewport().gui_get_focus_owner())
	_last_focus.erase(screen)
	stack.append(screen)
	_show()
	Sfx.play("ui_open", -10)


func back() -> void:
	if stack.size() <= 1 and stack[0] == "title":
		return
	stack.pop_back()
	Sfx.play("ui_close", -10)
	if stack.is_empty():
		_clear()
		resume.emit()
	else:
		_show()


func close_all() -> void:
	stack.clear()
	_clear()


func _clear() -> void:
	Sfx.clear = false
	if _root:
		_root.queue_free()
		_root = null


func _input(e: InputEvent) -> void:
	if is_open() and stack[-1] == "coop" and _join(e):
		get_viewport().set_input_as_handled()
		return
	if is_open() and (e.is_action_pressed("ui_cancel") or (e.is_action_pressed("pause") and stack[-1] != "title")):
		get_viewport().set_input_as_handled()
		if stack[-1] == "settings":
			Game.save_settings()
		back()
	elif is_open() and stack[-1] == "map" and e is InputEventKey and e.is_action_pressed("map"):   # on a pad this is D-pad down, which moves the focus
		get_viewport().set_input_as_handled()
		back()


## Godot repeats a held direction for sliders and lists, but not for moving between controls.
func _process(dt: float) -> void:
	var y := Input.get_axis("ui_up", "ui_down") if is_open() and Controls.pad else 0.0
	if absf(y) < .5 or not get_viewport().get_embedded_subwindows().is_empty():
		_held = 0
		return
	_held += dt
	if _held > .45:
		_held -= .11
		var e := InputEventAction.new()
		e.action = "ui_down" if y > 0 else "ui_up"
		e.pressed = true
		get_viewport().push_input(e)


func _buttons() -> Array:
	return _root.find_children("*", "Button", true, false).filter(func(b): return not b.disabled)


func _prompts() -> void:
	if _root and stack[-1] == "photo":
		_foot.text = ""      # it has its own
	elif _root and stack[-1] == "coop":
		_foot.text = "[%s] Leave / Back" % ("B" if Controls.pad else "Esc")
	elif _root:
		var back_ := "" if stack[-1] == "title" else "      [%s] Back" % ("B" if Controls.pad else "Esc")
		if stack[-1] == "compound" and _compound_screen.lane() != "":
			back_ = "      [%s] Change setting" % ("D-LEFT / D-RIGHT" if Controls.pad else "Left / Right") + back_
		_foot.text = ("[A] Select" if Controls.pad else "[Enter] Select") + back_


func _show() -> void:
	_clear()
	Sfx.clear = stack[-1] == "settings"      # you have to hear the volumes to judge them
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	match stack[-1]:
		"title": _title()
		"pause": _pause()
		"crew": _crew()
		"diary": _diary()
		"settings": _settings()
		"map": _map()
		"journal": _journal()
		"compound": _compound()
		"world": _world()
		"projects": _projects()
		"postcards": _postcards()
		"confirm_new": _confirm_new()
		"confirm_shift": _confirm_shift()
		"controls": _controls()
		"credits": _credits()
		"coop": _coop()
		"photo": _root.add_child(PhotoMode.new(world))
	_foot = UiKit.label("", {"compound": CompoundScreen.SMALL, "settings": SettingsTabs.SMALL}.get(stack[-1], 22), UiKit.DIM, "Medium")
	_foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 40)
	_foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_foot)
	_prompts()
	var all := _buttons()
	if not stack[-1] in ["settings", "coop", "photo"]:   # the first starts on its first setting, in the others A means something else
		all[clampi(_last_focus.get(stack[-1], 0), 0, all.size() - 1)].grab_focus.call_deferred()


func _shade(a: float, left := false) -> void:
	var r: Control = TextureRect.new() if left else ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	if left:
		var g := GradientTexture2D.new()
		g.gradient = Gradient.new()
		g.gradient.set_color(0, Color(0, 0, 0, a))
		g.gradient.set_color(1, Color(0, 0, 0, 0))
		g.fill_to = Vector2(.75, 0)
		r.texture = g
	else:
		r.color = Color(0, 0, 0, a)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(r)


func _btn(parent: Control, text: String, cb: Callable, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	if disabled:      # down goes on to the next one that works
		b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 0)
	b.pressed.connect(func():
		Sfx.play("ui_select", -8)
		cb.call())
	b.focus_entered.connect(func(): Sfx.play("ui_move", -16))
	b.mouse_entered.connect(func(): if not b.disabled and not Controls.pad: b.grab_focus())   # a resting pointer must not steal pad focus
	parent.add_child(b)
	return b


func _column(x: float, y_from_bottom: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	v.position = Vector2(x, -y_from_bottom)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(v)
	return v


func _title() -> void:
	_shade(.72, true)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	v.offset_left = 120
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.add_theme_constant_override("separation", 10)
	_root.add_child(v)
	for line in ["CLEAN", "THE WORLD"]:
		var l := UiKit.label(line, 128, UiKit.TEXT, "Bold")
		l.add_theme_font_override("font", UiKit.spaced("Bold", 10))
		l.add_theme_constant_override("line_spacing", -40)
		l.custom_minimum_size.y = 112
		v.add_child(l)
	var sub := UiKit.label("One robot. Six cities. Everything we left behind.", 28, UiKit.DIM, "Medium")
	v.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 50
	v.add_child(gap)
	if Game.outdated:
		v.add_child(UiKit.label("Portland is now a whole city, so your old game cannot go on.\nIt is still on your disk, but a new one begins here.", 26, UiKit.AMBER, "Medium"))
	if Game.has_save:
		_btn(v, "Continue", func(): play_continue.emit())
	_btn(v, "New game", func():
		if Game.has_save:
			open("confirm_new")
		else:
			play_new.emit())
	_btn(v, "Split screen co-op", func():
		_joined.fill(VACANT)
		open("coop"))
	_btn(v, "Settings", func(): open("settings"))
	_btn(v, "Controls", func(): open("controls"))
	_btn(v, "Credits", func(): open("credits"))
	_btn(v, "Quit", func(): Game.quit_game())
	var ver := UiKit.label("v%s   Open source, MIT licence\n%s" % [ProjectSettings.get_setting("application/config/version"), MAP_CREDIT], 20, UiKit.DIM, "Medium")
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)
	_root.add_child(ver)


func _panel(title: String, w := 760.0) -> VBoxContainer:
	_shade(.62)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(c)
	var p := PanelContainer.new()
	p.custom_minimum_size.x = w
	c.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var l := UiKit.label(title, 36)
	l.add_theme_font_override("font", UiKit.spaced("SemiBold", 6))
	v.add_child(l)
	return v


## The licence of the map data asks for its name on the title screen, and for the link.
func _credits() -> void:
	var v := _panel("CREDITS", 980)
	for c in [["Clean the World", "Open source under the MIT licence."],
			["Map", MAP_CREDIT + ".\nHeights of the ground: U.S. Geological Survey, 3D Elevation Program."],
			["Engine", "Godot Engine, MIT licence."],
			["Font", "Barlow Condensed, by The Barlow Project Authors, SIL Open Font License 1.1."]]:
		v.add_child(UiKit.label(c[0], 26))
		var l := UiKit.label(c[1], 24, UiKit.DIM, "Medium")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	_btn(v, "Open openstreetmap.org/copyright", func(): OS.shell_open("https://www.openstreetmap.org/copyright"))
	_btn(v, "Back", back)


func _confirm_new() -> void:
	var v := _panel("START AGAIN?")
	v.add_child(UiKit.label("This erases your current progress.", 26, UiKit.DIM, "Medium"))
	_btn(v, "Keep my progress", back)
	_btn(v, "Erase it and start again", func(): play_new.emit())


## Both players explicitly claim a seat. Pointer and prompt changes never assign a player.
func _coop() -> void:
	var v := _panel("SPLIT SCREEN CO-OP", 900)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	v.add_child(row)
	for i in 2:
		var here := _joined[i] != VACANT
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiKit.box(Color(.10, .10, .105, .85), (UiKit.AMBER if i == 0 else Color(.42, .70, 1.)) if here else UiKit.LINE, 2 if here else 1, 24))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = 170
		row.add_child(card)
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", 8)
		card.add_child(c)
		c.add_child(UiKit.label("Player %d" % (i + 1), 32))
		if here:
			c.add_child(UiKit.label("Keyboard and mouse" if _joined[i] == Controls.KEYBOARD else "Controller %d" % (_joined[i] + 1), 26, UiKit.AMBER if i == 0 else Color(.42, .70, 1.)))
			c.add_child(UiKit.label("Ready    [%s] Leave" % ("Esc" if _joined[i] == Controls.KEYBOARD else "B"), 24, UiKit.DIM, "Medium"))
		else:
			var join := "Press [A] on a controller"
			if not Controls.KEYBOARD in _joined:
				join += "\nor [%s] on the keyboard" % ("Shift + Enter" if Controls.game_mode else "Enter")
			c.add_child(UiKit.label(join, 24, UiKit.DIM, "Medium"))
	v.add_child(UiKit.label("%s Watts and upgrades are shared." % ("You continue your saved city together." if Game.has_save else "You start a new city together."), 24, UiKit.DIM, "Medium"))
	if Controls.game_mode and VACANT in _joined:
		v.add_child(UiKit.label("Steam Controller not joining? Hold Menu for one second, then press [A].", 22, UiKit.AMBER))
	var start := "Press [A] or [Enter] to start" if Controls.KEYBOARD in _joined else "Press [A] to start"
	var free := _joined.find(VACANT)
	v.add_child(UiKit.label(start if free < 0 else "Waiting for player %d" % (free + 1), 28, UiKit.TEXT if free < 0 else UiKit.DIM))


func _join(e: InputEvent) -> bool:
	if not (e is InputEventJoypadButton or e is InputEventKey) or not e.is_pressed() or e.is_echo():
		return false
	var who: int = e.device if e is InputEventJoypadButton else Controls.KEYBOARD
	var seat := _joined.find(who)
	if (e is InputEventJoypadButton and e.button_index == JOY_BUTTON_A) or (e is InputEventKey and e.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		# A Steam Controller in desktop mode sends Enter without a controller ID.
		if who == Controls.KEYBOARD and seat < 0 and Controls.game_mode and not e.shift_pressed:
			return true
		if who == Controls.KEYBOARD:
			Controls._use(false)
		else:
			Controls._use(true, who)
		var free := _joined.find(VACANT)
		if free < 0 and seat >= 0:
			play_coop.emit(_joined.duplicate())
		elif free >= 0 and seat < 0:
			_joined[free] = who
			Sfx.play("ui_select", -8)
			_show()
		return true
	if e.is_action_pressed("ui_cancel") and seat >= 0:
		_joined[seat] = VACANT
		Sfx.play("ui_close", -10)
		_show()
		return true
	return false


var _crew_index := 0


func _crew() -> void:
	var v := _panel("CREW", 680)
	var bots := world.bots.bots
	if bots.is_empty():
		_btn(v, "Back", back)
		return
	_crew_index = wrapi(_crew_index, 0, bots.size())
	var bot := bots[_crew_index]
	var data := bot.profile
	v.add_child(UiKit.label("%s    %d / %d     •     %d deliveries" % [bot.kind.capitalize(), _crew_index + 1, bots.size(), data.loads], 28))
	_btn(v, "Next robot", func():
		_crew_index += 1
		_show())
	_btn(v, "Name     " + BotManager.CALLSIGNS[int(data.callsign)], func():
		data.callsign = (int(data.callsign) + 1) % BotManager.CALLSIGNS.size()
		bot.refresh_badge()
		_show())
	_btn(v, "Paint     " + BotManager.PAINT[int(data.paint)], func():
		data.paint = (int(data.paint) + 1) % BotManager.PAINT.size()
		bot.refresh_badge()
		_show())
	_btn(v, "Topper     " + BotManager.TOPPERS[int(data.get("topper", 0))], func():
		data.topper = (int(data.get("topper", 0)) + 1) % BotManager.TOPPERS.size()
		bot.refresh_badge()
		_show())
	v.add_child(UiKit.label("Pickers and haulers find a Chip every 20 deliveries.", 23, UiKit.DIM))
	_btn(v, "Back", back)


func _pause() -> void:
	var v := _panel("PAUSED", 460)
	if Controls.seat_lost():
		v.add_child(UiKit.label("A controller is gone. Press [A] on another one.", 24, UiKit.WARN.lightened(.2), "Medium"))
	_btn(v, "Resume", back)
	_btn(v, "Map", func(): open("map", true))
	_btn(v, "Journal", func(): open("journal", true))
	if Controls.seats.is_empty():
		_btn(v, "Photo mode", func(): open("photo", true))
	_btn(v, "Compound", func(): open("compound", true))
	if world.bots and not world.bots.bots.is_empty():
		_btn(v, "Crew", func(): open("crew", true))
	_btn(v, "Settings", func(): open("settings", true))
	_btn(v, "Controls", func(): open("controls", true))
	if world is MetroWorld or Game.diary.file:
		_btn(v, "Playtest diary   •   Recording" if Game.diary.file else "Playtest diary", func(): open("diary", true))
	_btn(v, "Save and quit to title", func(): to_title.emit())
	var best := Game.uptime_clock(Game.best_uptime[0])
	if not Controls.seats.is_empty():
		best = "P1 %s     P2 %s" % [best, Game.uptime_clock(Game.best_uptime[1])]
		var record := Game.record(world.key)
		v.add_child(UiKit.label("Longest streak   P1 %d    P2 %d" % [record.get("streak_0", 0), record.get("streak_1", 0)], 21, UiKit.AMBER, "Medium"))
	v.add_child(UiKit.label("Active time   " + best, 21, UiKit.DIM, "Medium"))
	v.add_child(UiKit.label("Recycling +%.1f%%   •   +10%% per hour up to 50%%" % (floorf(Game.recycling_bonus() * 1000) / 10), 21, UiKit.AMBER, "Medium"))
	var t := int(Game.play_time)
	v.add_child(UiKit.label("%dh %02dm played     %s pieces broken" % [t / 3600, t / 60 % 60, Game.fmt(Game.broken_total)], 21, UiKit.DIM, "Medium"))


func _controls() -> void:
	var v := _panel("CONTROLS", 900)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 60)
	g.add_theme_constant_override("v_separation", 3)
	v.add_child(g)
	for h in ["Action", "Controller", "Keyboard and mouse"]:
		g.add_child(UiKit.label(h, 22, UiKit.DIM))
	var was := Controls.pad
	var rows := [["Move", "Left stick", "W A S D"], ["Look", "Right stick", "Mouse"]]
	for a in ["punch", "slam", "magnet", "scan", "wave", "interact", "jump", "dash", "sprint", "view", "zoom_in", "recall", "map", "upgrades", "pause"]:
		Controls.pad = true
		var p := Controls.glyph(a)
		Controls.pad = false
		rows.append([Controls.MAP[a][2] if a != "zoom_in" else "Camera distance", p if a != "zoom_in" else "D-LEFT / D-RIGHT", Controls.glyph(a)])
	Controls.pad = was
	for r in rows:
		g.add_child(UiKit.label(r[0], 24))
		g.add_child(UiKit.label(r[1], 24, UiKit.AMBER))
		g.add_child(UiKit.label(r[2], 24, UiKit.TEXT, "Medium"))
	_btn(v, "Back", back)


func _settings() -> void:
	var v := _panel("SETTINGS")
	var t := SettingsTabs.new(_root.get_child(0))
	t.video_changed.connect(apply_video)
	v.add_child(t)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	_btn(row, "Reset this tab", t.reset).focus_entered.connect(t.tell.bind("Puts everything on this tab back to how the game came."))
	_btn(row, "Done", func():
		Game.save_settings()
		back()).focus_entered.connect(t.tell.bind("Saves the settings and goes back."))
	for b: Button in row.get_children():
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func apply_video() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# SteamOS Game Mode shows one game at a time on the TV, so a small window would only be stretched and blurry.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if Game.settings.fullscreen or Controls.game_mode else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if Game.settings.vsync else DisplayServer.VSYNC_DISABLED)
	get_viewport().use_taa = Game.settings.taa
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if Game.settings.taa else Viewport.SCREEN_SPACE_AA_SMAA
	get_viewport().scaling_3d_scale = [.65, .78, .90, 1.0][Game.settings.quality]
	for w in get_tree().get_nodes_in_group("city"):
		w.apply_quality()
	for v in get_tree().get_nodes_in_group("split"):
		v.match_root()


## The city you are in. The list of all cities is one button further.
func _map() -> void:
	_shade(.78)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(mid)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	mid.add_child(row)
	var map := CityMap.of(world, 920)
	row.add_child(map)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(v)
	var l := UiKit.label(Game.city_title(), 44)
	l.add_theme_font_override("font", UiKit.spaced("Bold", 8))
	v.add_child(l)
	v.add_child(UiKit.label("%s alive     %d / %d districts" % [CityMap.percent(world.heal), Game.zones_restored(world.key), world.def.zones.size()], 26, UiKit.LIFE))
	v.add_child(CityMap.legend(world))
	if map is MetroMap:
		_btn(v, "Zoom out", func(): map.zoom(1))
		_btn(v, "Zoom in", func(): map.zoom(-1))
	_btn(v, "World map", func(): open("world", true))
	_btn(v, "Back", back)


func _journal() -> void:
	var v := _panel("JOURNAL     " + Data.CITIES[world.key].title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var j := Journal.new(world)
	var tabs: Array[Button] = []
	var mark := func():
		for i in tabs.size():
			tabs[i].add_theme_color_override("font_color", UiKit.AMBER if i == j.page else UiKit.TEXT)
	for i in Journal.PAGES.size():
		tabs.append(_btn(row, Journal.PAGES[i], func():
			j.turn_to(i)
			mark.call()))
	_btn(row, "Back", back)
	for b: Button in row.get_children():
		b.custom_minimum_size.x = 0
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mark.call()
	v.add_child(j)


func _compound() -> void:
	var v := _panel("RECYCLING COMPOUND")
	_compound_screen = CompoundScreen.new(world)
	_compound_screen.moved.connect(_prompts)
	v.add_child(_compound_screen)
	_btn(v, "Back", back)


func _world() -> void:
	var v := _panel("WORLD MAP", 860)
	if not Game.classic and Game.cities.has("portland") and Game.record("portland").restored.size() == 36:
		var projects := PortlandProjects.new(Game.record("portland"))
		_btn(v, "Portland projects   •   " + projects.summary(), func(): open("projects", true))
	for c in Data.CITY_ORDER:
		var d: Dictionary = Data.CITIES[c]
		var open_: bool = c in Game.unlocked
		var built := ResourceLoader.exists("res://scripts/world/cities/%s.gd" % c)
		var heal: float = Game.cities[c].heal if Game.cities.has(c) else 0.0
		var t := "%s     %s" % [d.title, d.place]
		var next := Game.shift_open(c)
		if next:
			t = "%s, RESTORED     %s     %d%% alive" % [d.title, d.place, int(heal * 100)]
		elif not built:
			t += "     (still being rebuilt)"
		elif not open_:
			t += "     Restore %d districts in %s first" % [Data.ZONES_TO_UNLOCK, Data.CITIES[Data.CITY_ORDER[Data.CITY_ORDER.find(c) - 1]].title.capitalize()]
		else:
			t += "     %d%% alive     %d districts restored" % [int(heal * 100), Game.zones_restored(c)]
		var here: bool = c == Game.city and Game.shift == 1
		if here:
			t += "     You are here"
		_btn(v, t, func(): travel.emit(c, 1), not open_ or not built or here)
		if next:
			_later_shift(v, c, next)
	_btn(v, "Back", back)


## A restored city can be cleaned again, next to the one that stays.
func _later_shift(v: Control, c: String, n: int) -> void:
	if Game.shifts.has(c):      # under way, or finished and not yet replaced
		var st: Dictionary = Game.shifts[c]
		var here: bool = c == Game.city and Game.shift == st.shift
		var t := "%s     %d%% alive     %d districts restored" % [Game.city_title(c, st.shift), int(st.heal * 100), st.restored.count(true)]
		_btn(v, t + ("     You are here" if here else ""), func(): travel.emit(c, st.shift), here)
	if not Game.shift_begun(c):
		_btn(v, Game.city_title(c, n) + "     Buried again, tougher and richer", func():
			_shift_city = c
			open("confirm_shift", true))


func _confirm_shift() -> void:
	var n := Game.shift_open(_shift_city)
	var place: String = Data.CITIES[_shift_city].title.capitalize()
	var v := _panel("START SHIFT %d?" % n, 900)
	var base: float = Data.TIER_HP[3] * Data.CITIES[_shift_city].hp
	var example := "Your normal punches on a tier 4 wreck (no combo or land bonus) • %d on shift 1 → %d on shift %d. Repair the truck again here." % [TripPlan.hits(Game.stat, base, 4, 0), TripPlan.hits(Game.stat, base * Game.shift_mult(Data.SHIFT_HP, n), 4, 0), n]
	for line in [example, "%s is buried again, in new piles. The trash is %s times as tough as at first and pays %s times as much." % [place, Game.fmt(Game.shift_mult(Data.SHIFT_HP, n)), Game.fmt(Game.shift_mult(Data.SHIFT_VALUE, n))],
			"The %s you restored stays as it is and keeps earning. You can go back to it at any time." % place if n == 2 else
			"The first %s you restored stays as it is and keeps earning. Shift %d is cleared away to make room, with any scrap you left there." % [place, n - 1],
			"You keep your Watts, Cores, Chips, upgrades and journal."]:
		var l := UiKit.label(line, 26, UiKit.DIM, "Medium")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	_btn(v, "Not now", back)
	_btn(v, "Start shift %d" % n, func(): travel.emit(_shift_city, n))


func _projects() -> void:
	var plan := PortlandProjects.new(Game.record("portland"))
	var v := _panel("PORTLAND  /  CITY PROJECTS", 1140)
	v.add_child(UiKit.label("First shift    •    %d of 36 districts restored    •    Travel anytime. Your city stays." % plan.count, 26, UiKit.CORE))
	for i in 4:
		var status := "Complete" if plan.done[i] else "%d / %d districts" % [mini(plan.count, PortlandProjects.TARGETS[i]), PortlandProjects.TARGETS[i]]
		var text: String = PortlandProjects.REWARDS[i]
		if not plan.done[i] and i < 3:
			text = ("Done   •   " if plan.tasks[i] else "Also   •   ") + PortlandProjects.TASKS[i] + "     →     " + text
		v.add_child(UiKit.label("%02d     %s      /      %s" % [i + 1, PortlandProjects.TITLES[i], status], 31, UiKit.LIFE if plan.done[i] else UiKit.AMBER))
		v.add_child(UiKit.label(text, 24))
	if plan.done[3]:
		_btn(v, "View postcards   •   Both banks, before and after", func(): open("postcards", true))
		var n := Game.shift_open("portland")
		if n > 1:
			if Game.city == "portland" and Game.shift > 1:
				n = Game.shift
			var st: Dictionary = Game.shifts.portland if Game.shifts.has("portland") and Game.shifts.portland.shift == n else {}
			v.add_child(UiKit.label("Optional shift %d    /    " % n + PortlandProjects.shift_goal(n, st), 26, UiKit.CORE))
	_btn(v, "Back", back)


func _postcards() -> void:
	var v := _panel("PORTLAND  /  BOTH BANKS", 1180)
	v.add_child(UiKit.label("From the river   •   The day we arrived and the night the last district lit up", 28, UiKit.CORE))
	var view := Control.new()
	view.custom_minimum_size = Vector2(1140, 480)
	v.add_child(view)
	view.draw.connect(_draw_postcards.bind(view))
	_btn(v, "Back", back)


func _draw_postcards(view: Control) -> void:
	for side in 2:
		var x := side * 580
		var gold := Color("ffcb65")
		var dark := Color("152633")
		view.draw_rect(Rect2(x, 0, 560, 460), Color("184258") if side else Color("847873"))
		view.draw_circle(Vector2(x + 406, 94), 46, gold if side else Color("bba897"))
		for i in 14:
			var h := 55 + i * 71 % 148
			view.draw_rect(Rect2(x + i * 40, 283 - h, 39, h), dark)
			if side:
				for j in range(0, h - 15, 16):
					view.draw_rect(Rect2(x + i * 40 + 8, 283 - h + j + 8, 18, 4), gold if j % 3 else UiKit.LIFE)
		view.draw_rect(Rect2(x, 280, 560, 180), Color("116473") if side else Color("504c48"))
		for i in 29:
			var point := Vector2(x + 10 + i * 19, 258 - 71 * absf(sin(i * PI / 14)))
			view.draw_line(point, Vector2(point.x, 260), Color("416274") if side else Color("5a5556"), 4)
			if i:
				var prev := Vector2(point.x - 19, 258 - 71 * absf(sin((i - 1) * PI / 14)))
				view.draw_line(prev, point, Color("83c7c5") if side else Color("af9281"), 5, true)
			if side:
				view.draw_circle(point, 4, UiKit.LIFE)
				view.draw_line(Vector2(point.x, 286), Vector2(point.x, 305 + i * 39 % 108), Color(1, .8, .3, .44), 4)
			else:
				view.draw_circle(Vector2(point.x, 323 + i * 29 % 100), 9 + i % 8, dark)
		view.draw_rect(Rect2(x, 255, 560, 14), dark)
		view.draw_string(UiKit.font("Bold"), Vector2(x + 24, 48), "AFTER  /  36" if side else "BEFORE  /  00", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)


func _diary() -> void:
	var v := _panel("PLAYTEST DIARY", 980)
	var logbook := Game.diary
	v.add_child(UiKit.label("Local only    /    This session    /    No upload", 28, UiKit.LIFE))
	v.add_child(UiKit.label("Records times, sites, finds, cleanup, cargo, upgrades and saves for everyone playing.", 24))
	v.add_child(UiKit.label("Ask everyone first. Recording ends when you stop or return to the title.", 24))
	if logbook.failed:
		v.add_child(UiKit.label("Recording stopped. Could not write the diary.", 26, UiKit.WARN))
	if logbook.file:
		v.add_child(UiKit.label("Recording    •    " + logbook.file.get_path().get_file(), 25, UiKit.CORE))
		_btn(v, "Stop and save diary", func():
			logbook.stop()
			back())
		v.add_child(UiKit.label("Optional    /    Why did you take that last trip?", 28, UiKit.AMBER))
		for choice in ["I wanted to explore", "I needed to get there", "A bit of both"]:
			_btn(v, choice, func():
				logbook.event("answer", choice)
				logbook.flush()
				back())
	else:
		v.add_child(UiKit.label("Files stay in the game data folder as playtest-*.jsonl.", 24, UiKit.DIM))
		_btn(v, "Start recording", func():
			logbook.start()
			_show())
	_btn(v, "Back", back)
