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


func _init(w: CityWorld) -> void:
	world = w
	add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 28)
	var intro := UiKit.label("Choose what each station does with the scrap it catches. All the rest burns in the Reclaimer for full Watts.", 24, UiKit.DIM, "Medium")
	intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l in [intro, _watts, _chips]:
		top.add_child(l)
	add_child(top)
	var head := _line(HEADS, 21, UiKit.DIM)
	add_child(head)
	for s in Data.lanes:
		_row(s)
	add_child(_line(["Pick station", "What was missed", "", "", "Not in use yet", ""], 23, UiKit.DIM))
	add_child(_line(["Residue", "Everything else", "100%", "", "Reclaimer: ready", "100% burned"], 23, UiKit.DIM))
	var sums := HBoxContainer.new()
	sums.add_theme_constant_override("separation", 40)
	sums.add_child(_sum)
	sums.add_child(_plan)
	add_child(sums)
	for id in Data.machines:
		if Data.machines[id].has("cost"):
			_plant(id)
	add_child(UiKit.label("Take blocks off a rack and burn them at the Reclaimer. Each pays what its scrap was worth when it entered the machine.", 23, UiKit.DIM, "Medium"))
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
	var line := _line([lane.station, Data.STREAMS[s].name, "%d%%" % roundi(lane.capture * 100), "", "", ""], 25, UiKit.TEXT)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(line)
	var cells := line.get_children().slice(1)
	cells[1].add_theme_color_override("font_color", Data.STREAMS[s].color.lightened(.15))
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
	b.custom_minimum_size.y = 46
	b.pressed.connect(_build.bind(id))
	b.focus_entered.connect(func(): Sfx.play("ui_move", -16))
	b.mouse_entered.connect(func(): if not b.disabled and not Controls.pad: b.grab_focus())
	var text := UiKit.label("", 25)
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text.offset_left = 22
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(text)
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
	for id in plants:
		_refresh_plant(id)


func _refresh_plant(id: String) -> void:
	var spec: Dictionary = Data.machines[id]
	var names: Array = Data.BLOCKS[spec.product]
	var b: Button = plants[id].build
	var reason := Game.build_reason(id)
	var chip_price := int(spec.get("chip_cost", 0))
	var makes := Game.chips_text(int(spec.chips)) if spec.has("chips") else ""
	b.disabled = reason != ""
	b.focus_mode = Control.FOCUS_NONE if b.disabled else Control.FOCUS_ALL
	b.visible = not Game.compound.machines.has(id)
	plants[id].info.visible = not b.visible
	if b.visible:
		plants[id].text.add_theme_color_override("font_color", UiKit.DIM.darkened(.3) if b.disabled else UiKit.TEXT)
		plants[id].text.text = "Build the %s for %s W%s      %d units become a %s%s in %d s%s" % [spec.name, Game.fmt(spec.cost), " and " + Game.chips_text(chip_price) if chip_price else "",
			spec.batch, names[0], " and " + makes if makes else "", spec.seconds,
			"" if reason == "" else "      " + reason]
		return
	var it: Dictionary = Game.compound.machines[id]
	var c := world.compound
	var batch := "%d of %d s" % [int(it.batch), spec.seconds] if it.load > 0 else "rack full" if c.stocked(id) else "waits for %d units" % spec.batch
	plants[id].info.text = "%s:   Input %d / %d      Batch: %s      %s %d / %d, worth %s W%s" % [spec.name, int(c.held(id) + .001), spec.capacity, batch,
		names[1], it.blocks.size(), spec.storage, Game.fmt(c.stock(id)), "      %s per batch" % makes if makes else ""]
