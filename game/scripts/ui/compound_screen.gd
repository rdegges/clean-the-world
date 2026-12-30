class_name CompoundScreen
extends VBoxContainer
## The lanes of the sorting line, one row each: up and down choose a lane, left and right its setting. Menus makes it fresh each time it
## opens, and the game is paused meanwhile. Both players share the settings, as they share the Watts.

const WIDE := [370.0, 210.0, 130.0, 210.0, 350.0, 270.0]      ## of the columns
const HEADS := ["Station", "Takes", "Catches", "Setting", "Machine", "Watts"]
const STATUS := ["not built yet", "ready", "full"]             ## Compound.MISSING, OPEN, FULL

var world: CityWorld
var rows := {}                       ## stream -> its Button
var _cells := {}                     ## stream -> [setting, machine, watts]
var plants := {}                     ## id of a machine that can be built -> {"build": its Button, "text": Label on it, "info": Label}
var _sum := UiKit.label("", 26)
var _plan := UiKit.label("", 23, UiKit.DIM, "Medium")
var _watts := UiKit.label("", 28, UiKit.AMBER)
var _chips := UiKit.label("", 28, UiKit.CHIP)
var _cores := UiKit.label("", 28, UiKit.CORE)
var _caught := {}                    ## stream -> Label with what its station catches
var os_ := Button.new()              ## installs the next OS
var os_text := UiKit.label("", 25)
var core := Button.new()             ## assembles a Core
var core_text := UiKit.label("", 25)


func _init(w: CityWorld) -> void:
	world = w
	add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 28)
	var intro := UiKit.label("Choose what each station does with the scrap it catches. All the rest burns in the Reclaimer for full Watts.", 24, UiKit.DIM, "Medium")
	intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l in [intro, _watts, _cores, _chips]:
		top.add_child(l)
	add_child(top)
	var head := _line(HEADS, 21, UiKit.DIM)
	add_child(head)
	for s in Data.lanes:
		_row(s)
	add_child(_line(["Residue", "Everything else", "100%", "", "Reclaimer: ready", "100% burned"], 23, UiKit.DIM))
	var sums := HBoxContainer.new()
	sums.add_theme_constant_override("separation", 40)
	sums.add_child(_sum)
	sums.add_child(_plan)
	add_child(sums)
	for id in Data.machines:
		if Data.machines[id].has("cost"):
			_plant(id)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	_use(pair, os_, os_text, 1.7, _install)
	_use(pair, core, core_text, 1.0, _assemble)
	add_child(pair)
	add_child(UiKit.label("Take blocks off a rack and burn them at the Reclaimer, at the end of the belt. Each pays what its scrap was worth when it entered the machine.", 23, UiKit.DIM, "Medium"))
	refresh()


func _line(texts: Array, size_: int, color: Color) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 0)
	var edge := Control.new()      # in line with the text inside the buttons
	edge.custom_minimum_size.x = 22
	h.add_child(edge)
	for i in texts.size():
		var l := UiKit.label(texts[i], size_, color, "Medium")
		l.custom_minimum_size.x = WIDE[i]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if i == 3 else HORIZONTAL_ALIGNMENT_LEFT
		h.add_child(l)
	return h


func _row(s: String) -> void:
	var lane: Dictionary = Data.lanes[s]
	var b := Button.new()
	b.custom_minimum_size = Vector2(WIDE.reduce(func(a, c): return a + c) + 44, 46)
	var line := _line([lane.station, Data.STREAMS[s].name, "", "", "", ""], 25, UiKit.TEXT)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(line)
	var cells := line.get_children().slice(1)
	cells[1].add_theme_color_override("font_color", Data.STREAMS[s].color.lightened(.15))
	_caught[s] = cells[2]
	_cells[s] = cells.slice(3)
	b.pressed.connect(_turn.bind(s, 1))
	b.gui_input.connect(_on_input.bind(s, b))
	b.focus_entered.connect(func(): Sfx.play("ui_move", -16))
	b.mouse_entered.connect(func(): if not Controls.pad: b.grab_focus())
	add_child(b)
	rows[s] = b


## A machine: the button that builds it, or what is in it.
func _plant(id: String) -> void:
	var b := Button.new()
	var text := UiKit.label("", 25)
	_button(b, text, _build.bind(id))
	plants[id] = {"build": b, "text": text, "info": UiKit.label("", 26, UiKit.LIFE.lightened(.15))}
	add_child(b)
	add_child(plants[id].info)


func _build(id: String) -> void:
	if not Game.build(id):
		return
	Sfx.play("ui_select", -8)
	refresh()
	for s in rows:      # its button is gone, so go on to the lane that feeds it
		if Data.lanes[s].machine == id:
			rows[s].grab_focus()
			break


## A button that spends Cores or Chips.
func _use(parent: Control, b: Button, text: Label, share: float, run: Callable) -> void:
	_button(b, text, run)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_stretch_ratio = share
	parent.add_child(b)


## The look of all buttons here that spend something.
func _button(b: Button, text: Label, run: Callable) -> void:
	b.custom_minimum_size.y = 46
	b.pressed.connect(run)
	b.focus_entered.connect(func(): Sfx.play("ui_move", -16))
	b.mouse_entered.connect(func(): if not b.disabled and not Controls.pad: b.grab_focus())
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text.offset_left = 22
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(text)


func _enable(b: Button, text: Label, on: bool) -> void:
	b.disabled = not on
	b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
	text.add_theme_color_override("font_color", UiKit.TEXT if on else UiKit.DIM.darkened(.3))


func _install() -> void:
	if Game.install_os():
		Sfx.play("upgrade_major", -3)
		_after_use(os_, core, _caught.values())


func _assemble() -> void:
	if Game.assemble_core():
		Sfx.play("charge_full", -4)
		_after_use(core, os_, [_cores])


## Lights up what changed, and moves the focus on if the button is out of use now.
func _after_use(used: Button, other: Button, changed: Array) -> void:
	refresh()
	for l: Label in changed:
		l.modulate = Color(3, 3, 3)
		l.create_tween().tween_property(l, "modulate", Color.WHITE, .7)
	if used.disabled:
		(rows.values()[0] if other.disabled else other).grab_focus()


## Left and right belong to the setting here, so they must not move the focus.
func _on_input(e: InputEvent, s: String, b: Button) -> void:
	for a in [["ui_left", -1], ["ui_right", 1]]:
		if e.is_action(a[0]):
			b.accept_event()
			if Input.is_action_just_pressed_by_event(a[0], e):      # a stick sends many events on its way
				_turn(s, a[1])


func _turn(s: String, step: int) -> void:
	world.compound.turn(s, step)
	Sfx.play("ui_select", -8)
	refresh()


func refresh() -> void:
	var c := world.compound
	for s in rows:
		var there := c.machine(s)
		var goes := c.share(s) if c.gate(s) == Compound.OPEN else 0.0
		var setting: String = Game.compound.lanes[s]
		_caught[s].text = "%d%%" % roundi(Compound.capture(s) * 100)
		_cells[s][0].text = "<  %s  >" % setting.to_upper()
		_cells[s][0].add_theme_color_override("font_color", {"burn": UiKit.WARN.lightened(.25), "half": UiKit.AMBER, "machine": UiKit.LIFE.lightened(.15)}[setting])
		_cells[s][1].text = "%s: %s" % [Data.machines[Data.lanes[s].machine].name, STATUS[there]]
		_cells[s][1].add_theme_color_override("font_color", [UiKit.DIM, UiKit.LIFE.lightened(.15), UiKit.WARN.lightened(.25)][there])
		_cells[s][2].text = "%d%% routed, %d%% burned" % [roundi(goes * 100), 100 - roundi(goes * 100)]
	var now := roundi(c.routed(world.heal) * 100)
	_sum.text = "Your scrap now:  %d%% of its Watts routed to machines, %d%% burned" % [now, 100 - now]
	_plan.text = "With every machine built and ready, these settings would route %d%%." % roundi(c.routed(world.heal, true) * 100)
	_watts.text = Game.fmt(Game.watts) + " W"
	_chips.text = Game.chips_text(Game.chips)
	_cores.text = Game.cores_text(Game.cores)
	for id in plants:
		_refresh_plant(id)
	var why := Game.os_reason()
	if Game.os < Data.OS_TIERS.size():
		os_text.text = "OS %d > OS %d for %s      Stations catch %d%%, more robot ranks%s" % [Game.os, Game.os + 1, Game.cores_text(Data.OS_TIERS[Game.os].cores),
			SkillTree.catches(Game.os + 1), "      " + why if why else ""]
	else:
		os_text.text = "OS %d, the newest      Stations catch %d%%" % [Game.os, SkillTree.catches(Game.os)]
	var lacks := Game.assemble_reason()
	core_text.text = "Assemble a Core from %s%s" % [Game.chips_text(Data.CORE_CHIPS), "      " + lacks if lacks else ""]
	_enable(os_, os_text, why == "")
	_enable(core, core_text, lacks == "")


func _refresh_plant(id: String) -> void:
	var spec: Dictionary = Data.machines[id]
	var names: Array = Data.BLOCKS[spec.product]
	var b: Button = plants[id].build
	var reason := Game.build_reason(id)
	var chip_price := int(spec.get("chip_cost", 0))
	var makes := Game.chips_text(int(spec.chips)) if spec.has("chips") else ""
	_enable(b, plants[id].text, reason == "")
	b.visible = not Game.compound.machines.has(id)
	plants[id].info.visible = not b.visible
	if b.visible:
		plants[id].text.text = "Build the %s for %s W%s      %d units become a %s%s in %d s%s" % [spec.name, Game.fmt(spec.cost), " and " + Game.chips_text(chip_price) if chip_price else "",
			spec.batch, names[0], " and " + makes if makes else "", spec.seconds,
			"" if reason == "" else "      " + reason]
		return
	var it: Dictionary = Game.compound.machines[id]
	var c := world.compound
	var batch := "%d of %d s" % [int(it.batch), spec.seconds] if it.load > 0 else "rack full" if c.stocked(id) else "waits for %d units" % spec.batch
	plants[id].info.text = "%s:   Input %d / %d      Batch: %s      %s %d / %d, worth %s W%s" % [spec.name, int(c.held(id) + .001), spec.capacity, batch,
		names[1], it.blocks.size(), spec.storage, Game.fmt(c.stock(id)), "      %s per batch" % makes if makes else ""]
