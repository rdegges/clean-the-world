class_name Menus
extends Control
## Title, pause, settings, city map and world map. Plain Controls with focus, so pads and keyboards just work.

signal play_new
signal play_continue
signal play_coop(devices: Array[int])
signal travel(city: String, shift: int)
signal resume
signal to_title

var stack: Array[String] = []
var world: CityWorld          ## the city that is loaded, for its map
var _root: Control
var _last_focus := {}   # screen: index of the button that led to a deeper screen
var _foot: Label
var _compound_screen: CompoundScreen
var _held := 0.0
var _in_game := false
var _shift_city := ""          ## asked about on the screen "confirm_shift"
var _joined: Array[int] = []   # split screen: the device of each player so far


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiKit.theme()
	Controls.device_changed.connect(func(_pad): _prompts())
	Input.joy_connection_changed.connect(func(id: int, on: bool):
		if not on and id in _joined and is_open() and stack[-1] == "coop":
			_joined.erase(id)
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
		_foot.text = "[%s] Back" % ("B" if Controls.pad else "Esc")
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
		"settings": _settings()
		"map": _map()
		"journal": _journal()
		"compound": _compound()
		"world": _world()
		"confirm_new": _confirm_new()
		"confirm_shift": _confirm_shift()
		"controls": _controls()
		"coop": _coop()
		"photo": _root.add_child(PhotoMode.new(world))
	_foot = UiKit.label("", CompoundScreen.SMALL if stack[-1] == "compound" else 22, UiKit.DIM, "Medium")
	_foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 40)
	_foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_foot)
	_prompts()
	var all := _buttons()
	if not stack[-1] in ["settings", "coop", "photo"]:   # the first starts on its first slider, in the others A means something else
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
	if Game.has_save:
		_btn(v, "Continue", func(): play_continue.emit())
	_btn(v, "New game", func():
		if Game.has_save:
			open("confirm_new")
		else:
			play_new.emit())
	_btn(v, "Split screen co-op", func():
		_joined.assign([Controls.pad_id if Controls.pad else Controls.KEYBOARD])
		open("coop"))
	_btn(v, "Settings", func(): open("settings"))
	_btn(v, "Controls", func(): open("controls"))
	_btn(v, "Quit", func(): get_tree().quit())
	var ver := UiKit.label("v%s   Open source, MIT licence" % ProjectSettings.get_setting("application/config/version"), 20, UiKit.DIM, "Medium")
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


func _confirm_new() -> void:
	var v := _panel("START AGAIN?")
	v.add_child(UiKit.label("This erases your current progress.", 26, UiKit.DIM, "Medium"))
	_btn(v, "Keep my progress", back)
	_btn(v, "Erase it and start again", func(): play_new.emit())


## Split screen: whoever opened this is player 1. The next device to press its button is player 2.
func _coop() -> void:
	var v := _panel("SPLIT SCREEN CO-OP", 900)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	v.add_child(row)
	for i in 2:
		var here := i < _joined.size()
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
			c.add_child(UiKit.label("Keyboard and mouse" if _joined[i] == Controls.KEYBOARD else "Controller", 26, UiKit.AMBER if i == 0 else Color(.42, .70, 1.)))
			c.add_child(UiKit.label("Ready", 24, UiKit.DIM, "Medium"))
		else:
			c.add_child(UiKit.label("Press [A] on %s controller%s" % ["a" if _joined.is_empty() else "another", "" if Controls.KEYBOARD in _joined else "\nor [Enter] on the keyboard"], 24, UiKit.DIM, "Medium"))
	v.add_child(UiKit.label("%s Watts and upgrades are shared." % ("You continue your saved city together." if Game.has_save else "You start a new city together."), 24, UiKit.DIM, "Medium"))
	v.add_child(UiKit.label("Press [A] or [Enter] to start" if _joined.size() == 2 else "Waiting for player %d" % (_joined.size() + 1), 28, UiKit.TEXT if _joined.size() == 2 else UiKit.DIM))


## True when the event was used up.
func _join(e: InputEvent) -> bool:
	if not (e is InputEventJoypadButton or e is InputEventKey) or e.is_echo():
		return false
	var who: int = e.device if e is InputEventJoypadButton else Controls.KEYBOARD
	if e.is_action_pressed("ui_accept"):
		if _joined.size() == 2:
			if who in _joined:
				play_coop.emit(_joined.duplicate())
		elif not who in _joined:
			_joined.append(who)
			Sfx.play("ui_select", -8)
			_show()
		return true
	if e.is_action_pressed("ui_cancel") and _joined.size() == 2 and _joined[1] == who:
		_joined.pop_back()      # player 2 steps out; anyone else goes back to the title
		Sfx.play("ui_close", -10)
		_show()
		return true
	return false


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
	_btn(v, "Settings", func(): open("settings", true))
	_btn(v, "Controls", func(): open("controls", true))
	_btn(v, "Save and quit to title", func(): to_title.emit())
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
	var v := _panel("SETTINGS", 820)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 40)
	g.add_theme_constant_override("v_separation", 7)
	v.add_child(g)
	var first: Control = null
	for s in [["master", "Master volume", 0, 1], ["music", "Music", 0, 1], ["sfx", "Sound effects", 0, 1], ["ambience", "Ambience", 0, 1],
			["mouse_sens", "Mouse sensitivity", .2, 3], ["pad_sens", "Stick sensitivity", .3, 2.5], ["fov", "Field of view", 55, 100], ["shake", "Camera shake", 0, 1.5], ["text_scale", "HUD text size", .8, 1.5], ["brightness", "Brightness", .6, 2.2]]:
		g.add_child(UiKit.label(s[1], 24, UiKit.TEXT, "Medium"))
		var sl := HSlider.new()
		sl.name = s[0]
		sl.min_value = s[2]
		sl.max_value = s[3]
		sl.step = (s[3] - s[2]) / 20.0
		sl.value = Game.settings[s[0]]
		sl.custom_minimum_size = Vector2(380, 34)
		var k: String = s[0]
		sl.value_changed.connect(func(x):
			Game.settings[k] = x
			Sfx.apply_volumes()
			get_tree().call_group("city", "apply_brightness"))      # the world is paused behind the menu
		# Godot does not draw a focus frame on sliders.
		sl.draw.connect(func():
			if sl.has_focus():
				sl.draw_style_box(sl.get_theme_stylebox("focus"), Rect2(Vector2.ZERO, sl.size)))
		sl.focus_entered.connect(sl.queue_redraw)
		sl.focus_exited.connect(sl.queue_redraw)
		if k == "brightness":      # you have to see the world to judge it
			var shade: ColorRect = _root.get_child(0)
			sl.focus_entered.connect(shade.set.bind("color", Color(0, 0, 0, .05)))
			sl.focus_exited.connect(shade.set.bind("color", shade.color))
		g.add_child(sl)
		if first == null:
			first = sl
	g.add_child(UiKit.label("Graphics", 24, UiKit.TEXT, "Medium"))
	var o := OptionButton.new()
	for q in ["Low", "Medium", "High", "Ultra"]:
		o.add_item(q)
	o.selected = Game.settings.quality
	o.item_selected.connect(func(i):
		Game.settings.quality = i
		apply_video())
	g.add_child(o)
	for s in [["fullscreen", "Full screen"], ["vsync", "Vertical sync"], ["taa", "Temporal anti-aliasing"], ["invert_y", "Invert look"], ["aim_help", "Aim help (controller)"], ["rumble", "Rumble"], ["damage_numbers", "Damage numbers"], ["assist_battery", "Assist: battery never runs out"]]:
		g.add_child(UiKit.label(s[1], 24, UiKit.TEXT, "Medium"))
		var c := CheckButton.new()
		c.button_pressed = Game.settings[s[0]]
		c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var k: String = s[0]
		c.toggled.connect(func(x):
			Game.settings[k] = x
			apply_video())
		g.add_child(c)
	_btn(v, "Done", func():
		Game.save_settings()
		back())
	first.grab_focus.call_deferred()


func apply_video() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# SteamOS Game Mode shows one game at a time on the TV, so a small window would only be stretched and blurry.
	var on_tv := OS.get_environment("SteamGamepadUI") == "1" or "gamescope" in OS.get_environment("XDG_CURRENT_DESKTOP")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if Game.settings.fullscreen or on_tv else DisplayServer.WINDOW_MODE_WINDOWED)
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
	row.add_child(CityMap.new(world, 920))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(v)
	var l := UiKit.label(Game.city_title(), 44)
	l.add_theme_font_override("font", UiKit.spaced("Bold", 8))
	v.add_child(l)
	v.add_child(UiKit.label("%s alive     %d / %d districts" % [CityMap.percent(world.heal), Game.zones_restored(world.key), world.def.zones.size()], 26, UiKit.LIFE))
	v.add_child(CityMap.legend(world))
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
			t += "     %d%% alive     %d / 5 districts" % [int(heal * 100), Game.zones_restored(c)]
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
		var t := "%s     %d%% alive     %d / 5 districts" % [Game.city_title(c, st.shift), int(st.heal * 100), st.restored.count(true)]
		_btn(v, t + ("     You are here" if here else ""), func(): travel.emit(c, st.shift), here)
	if not Game.shift_begun(c):
		_btn(v, Game.city_title(c, n) + "     Buried again, tougher and richer", func():
			_shift_city = c
			open("confirm_shift", true))


func _confirm_shift() -> void:
	var n := Game.shift_open(_shift_city)
	var place: String = Data.CITIES[_shift_city].title.capitalize()
	var v := _panel("START SHIFT %d?" % n, 900)
	for line in ["%s is buried again, in new piles. The trash is %s times as tough as at first and pays %s times as much." % [place, Game.fmt(Game.shift_mult(Data.SHIFT_HP, n)), Game.fmt(Game.shift_mult(Data.SHIFT_VALUE, n))],
			"The %s you restored stays as it is and keeps earning. You can go back to it at any time." % place if n == 2 else
			"The first %s you restored stays as it is and keeps earning. Shift %d is cleared away to make room, with any scrap you left there." % [place, n - 1],
			"You keep your Watts, Cores, Chips, upgrades and journal."]:
		var l := UiKit.label(line, 26, UiKit.DIM, "Medium")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	_btn(v, "Not now", back)
	_btn(v, "Start shift %d" % n, func(): travel.emit(_shift_city, n))
