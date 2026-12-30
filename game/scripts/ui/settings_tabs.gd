class_name SettingsTabs
extends VBoxContainer
## The settings on four tabs, with one line of help for the one in focus. Menus makes it fresh each time it opens.
## A new setting needs an entry in TABS and a default in Game.DEFAULT_SETTINGS.

## Per tab: [key, name, help, kind]. The kind is [lowest, highest] for a slider, a list of names for a choice, and missing for a switch.
const TABS := {
	"Sound": [
		["master", "Master volume", "How loud everything is.", [0.0, 1.0]],
		["music", "Music", "How loud the score is.", [0.0, 1.0]],
		["sfx", "Sound effects", "How loud punches, machines and menus are. Each step plays a punch.", [0.0, 1.0]],
		["ambience", "Ambience", "How loud the wind, rain and wildlife around you are.", [0.0, 1.0]]],
	"Picture": [
		["quality", "Graphics", "Lower settings run faster, but look softer.", ["Low", "Medium", "High", "Ultra"]],
		["brightness", "Brightness", "Raise it if the picture is too dark on your TV.", [.6, 2.2]],
		["fullscreen", "Full screen", "Fills the whole screen. In SteamOS Game Mode the game always does."],
		["vsync", "Vertical sync", "Keeps the picture from tearing when the view turns."],
		["taa", "Temporal anti-aliasing", "Smoother edges with less flicker, but a slightly softer picture."]],
	"Controls": [
		["pad_sens", "Stick sensitivity", "How fast the right stick turns the view.", [.3, 2.5]],
		["mouse_sens", "Mouse sensitivity", "How fast the mouse turns the view.", [.2, 3.0]],
		["invert_y", "Invert look", "Push up to look down, and down to look up."],
		["aim_help", "Aim help (controller)", "Slows the stick over small things, and steps up to a piece just out of reach."],
		["rumble", "Rumble", "The controller shakes along with what HOD-7 does."]],
	"Comfort": [
		["text_scale", "HUD text size", "The size of the text you see while you play.", [.8, 1.5]],
		["fov", "Field of view", "How much you see at once. A wider view can help against motion sickness.", [55.0, 100.0]],
		["shake", "Camera shake", "How much hits shake the view. At 0 it stays still.", [0.0, 1.5]],
		["damage_numbers", "Damage numbers", "Shows the numbers that fly off the things you hit."],
		["assist_battery", "Assist: battery never runs out", "HOD-7 never has to go back to charge."]],
}
const TEXT := 28                     ## all text here is at least 26, to be read from the sofa
const SMALL := 26
const ROW := 56.0
const GAP := 10
const WIDE := 900.0

signal video_changed

var tab := 0
var _tabs: Array[Button] = []
var _keys: Array[Label] = []         ## left and right of the tabs: the buttons that switch them
var _page := GridContainer.new()
var _help := UiKit.label("", SMALL, UiKit.DIM, "Medium")
var _shade: ColorRect                ## darkens the world behind the menu
var _dark: Color


func _init(shade: ColorRect) -> void:
	_shade = shade
	_dark = shade.color
	add_theme_constant_override("separation", 18)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", GAP)
	add_child(bar)
	_keys.append(UiKit.label("", SMALL, UiKit.AMBER))
	bar.add_child(_keys[0])
	for i in TABS.size():
		var b := Button.new()
		b.text = TABS.keys()[i]
		b.focus_mode = Control.FOCUS_NONE      # up and down stay among the settings
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): turn_to(i))
		bar.add_child(b)
		_tabs.append(b)
	_keys.append(UiKit.label("", SMALL, UiKit.AMBER))
	bar.add_child(_keys[1])
	_page.columns = 2
	_page.add_theme_constant_override("h_separation", 40)
	_page.add_theme_constant_override("v_separation", GAP)
	var most: int = TABS.values().map(func(t): return t.size()).max()
	_page.custom_minimum_size = Vector2(WIDE, most * (ROW + GAP) - GAP)      # the panel keeps its size on every tab
	add_child(_page)
	add_child(_help)


func _ready() -> void:
	Controls.device_changed.connect(func(_pad): _prompts())
	_prompts()
	_fill()
	_first.call_deferred()


func _input(e: InputEvent) -> void:
	for step in [-1, 1]:
		if e.is_action_pressed("ui_tab_left" if step < 0 else "ui_tab_right"):
			get_viewport().set_input_as_handled()
			turn_to(posmod(tab + step, TABS.size()))


func turn_to(n: int) -> void:
	tab = n
	Sfx.play("ui_select", -8)
	_fill()
	_first()


## Puts the settings of this tab back to how the game came.
func reset() -> void:
	for s in _rows():
		Game.settings[s[0]] = Game.DEFAULT_SETTINGS[s[0]]
	_apply()
	_fill()


## Shows the line of help for what is in focus. see_world: lift the shade, because you have to see the world to judge it.
func tell(text: String, see_world := false) -> void:
	_help.text = text
	_shade.color = Color(0, 0, 0, .05) if see_world else _dark


func _rows() -> Array:
	return TABS.values()[tab]


func _prompts() -> void:
	_keys[0].text = "[LB]" if Controls.pad else "[Q]"
	_keys[1].text = "[RB]" if Controls.pad else "[E]"


func _first() -> void:
	_page.get_child(1).grab_focus()


func _fill() -> void:
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	for i in _tabs.size():
		for c in ["font_color", "font_hover_color"]:
			_tabs[i].add_theme_color_override(c, UiKit.AMBER if i == tab else UiKit.DIM)
	for s in _rows():
		var l := UiKit.label(s[1], TEXT, UiKit.TEXT, "Medium")
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_page.add_child(l)
		var kind: Array = s[3] if s.size() > 3 else []
		var c: Control = _switch(s[0]) if kind.is_empty() else _choice(s[0], kind) if kind[0] is String else _slider(s[0], kind)
		c.name = s[0]
		c.custom_minimum_size = Vector2(400, ROW)
		c.focus_neighbor_left = ^"."       # not on to the buttons below
		c.focus_neighbor_right = ^"."
		c.focus_entered.connect(tell.bind(s[2], s[0] == "brightness"))
		_page.add_child(c)


func _slider(k: String, span: Array) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = span[0]
	sl.max_value = span[1]
	sl.step = (span[1] - span[0]) / 20.0
	sl.value = Game.settings[k]
	sl.value_changed.connect(func(x):
		Game.settings[k] = x
		_apply_live()
		if k == "sfx":
			Sfx.play("hit_metal", -6))
	# Godot does not draw a focus frame on sliders.
	sl.draw.connect(func():
		if sl.has_focus():
			sl.draw_style_box(sl.get_theme_stylebox("focus"), Rect2(Vector2.ZERO, sl.size)))
	sl.focus_entered.connect(sl.queue_redraw)
	sl.focus_exited.connect(sl.queue_redraw)
	return sl


func _choice(k: String, names: Array) -> OptionButton:
	var o := OptionButton.new()
	for n in names:
		o.add_item(n)
	o.selected = Game.settings[k]
	o.get_popup().add_theme_font_size_override("font_size", SMALL)
	o.item_selected.connect(func(i):
		Game.settings[k] = i
		_apply())
	return o


func _switch(k: String) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = Game.settings[k]
	c.toggled.connect(func(on):
		Game.settings[k] = on
		_apply()
		if on and k == "rumble":
			Controls.rumble(.5, .8, .3))
	return c


## What a slider changes has to follow while it moves. The world is paused behind the menu.
func _apply_live() -> void:
	Sfx.apply_volumes()
	get_tree().call_group("city", "apply_brightness")


func _apply() -> void:
	_apply_live()
	video_changed.emit()
