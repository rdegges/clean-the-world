class_name CompoundScreen
extends VBoxContainer
## The machines of the compound, one row each. A machine that is not there yet is a button that builds it, with its price. One that is
## there shows its input, batch and rack, and the setting of each lane that feeds it: up and down choose, left and right change it.
## The line at the bottom says more about what has the focus. Menus makes the screen fresh each time it opens, and the game is paused
## meanwhile. Both players share the settings, as they share the Watts.

signal moved                         ## the focus went to something else on this screen

const WIDE := 1360.0
const TALL := 96.0                   ## of a row, with room for two lanes
const SMALL := 24                    ## the smallest text, to be read from a sofa
const ICONS := {"composter": "leaf", "foundry": "metal", "shredder": "plastic", "glass_furnace": "glass", "disassembler": "chip"}
const INK := {"burn": Color(.93, .52, .42), "half": UiKit.AMBER, "machine": Color(.68, .83, .47)}      ## of the settings

var world: CityWorld
var rows := {}                       ## id of a machine -> what is in its row, see _fill_build() and _fill_machine()
var lanes := {}                      ## stream -> {"button", "text": Label with the setting}, for machines that are there
var install := {}                    ## the button for the next OS: {"button", "text", "tags"}
var core := {}                       ## the button that assembles a Core, the same
var detail := UiKit.label("", 26, UiKit.TEXT, "Medium")
var _on: Callable                    ## makes the text for `detail`
var _sum := UiKit.label("", 26, UiKit.DIM, "Medium")
var _watts := UiKit.label("", 32, UiKit.AMBER)
var _chips := UiKit.label("", 32, UiKit.CHIP)
var _cores := UiKit.label("", 32, UiKit.CORE)


## A bar with parts in different colours, or a rack with a place for each block.
class Meter extends Control:
	var parts := []                  ## [share of the width, Color] each
	var slots := 0                   ## places of a rack. 0: a bar
	var filled := 0
	var ink := Color.WHITE           ## of the blocks

	func _init(places := 0, color := Color.WHITE) -> void:
		slots = places
		ink = color
		custom_minimum_size.y = 22
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var back := Color(.20, .20, .20)
		if slots == 0:
			draw_rect(Rect2(Vector2.ZERO, size), back)
			var x := 0.0
			for part in parts:
				draw_rect(Rect2(x, 0, size.x * part[0], size.y), part[1])
				x += size.x * part[0]
			return
		var step := (size.x + 4) / slots
		for i in slots:
			draw_rect(Rect2(i * step, 0, step - 4, size.y), ink if i < filled else back)


func _init(w: CityWorld) -> void:
	world = w
	custom_minimum_size.x = WIDE
	add_theme_constant_override("separation", 8)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 32)
	_sum.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l in [_sum, _watts, _cores, _chips]:
		top.add_child(l)
	add_child(top)
	for id in Data.machines:
		if Data.machines[id].has("cost"):
			var box := MarginContainer.new()
			box.custom_minimum_size.y = TALL
			add_child(box)
			rows[id] = {"box": box}
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	add_child(pair)
	install = _spend(pair, "brain", UiKit.CORE, _install, _about_os)
	core = _spend(pair, "core", UiKit.CORE, _assemble, _about_core)
	for it in [install, core]:
		it.button.custom_minimum_size.y = 64
		it.button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size.y = 40
	detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(detail)
	refresh()
	_on = _first().get_meta("about")
	detail.text = _on.call()


# ---- parts --------------------------------------------------------------------
func _box(separation: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", separation)
	return h


func _icon(n: String, color: Color, px: int) -> TextureRect:
	var t := TextureRect.new()
	t.texture = UiKit.icon(n, color, px)
	t.custom_minimum_size.x = px
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## What all buttons here share. `about` makes the text at the bottom while the button has the focus.
func _button(b: Button, run: Callable, about: Callable) -> void:
	b.set_meta("about", about)
	b.pressed.connect(run)
	b.focus_entered.connect(func():
		Sfx.play("ui_move", -16)
		_on = about
		detail.text = about.call()
		moved.emit())
	b.mouse_entered.connect(func(): if not Controls.pad: b.grab_focus())


## A button that spends something: an icon, what it does, and its price. It keeps the focus when the player is short of something,
## because the line at the bottom says what is missing.
func _spend(parent: Control, icon: String, color: Color, run: Callable, about: Callable) -> Dictionary:
	var b := Button.new()
	_button(b, run, about)
	var line := _box(20)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 20
	line.offset_right = -20
	line.add_child(_icon(icon, color, 44))
	var text := UiKit.label("", 30)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tags := _box(10)
	line.add_child(text)
	line.add_child(tags)
	b.add_child(line)
	parent.add_child(b)
	return {"button": b, "text": text, "tags": tags, "line": line}


## Price tags: [text, color, whether there is enough] each.
func _price(tags: Control, prices: Array) -> void:
	for t in tags.get_children():
		tags.remove_child(t)
		t.queue_free()
	for p in prices:
		var ink: Color = p[1] if p[2] else UiKit.WARN.lightened(.2)
		var tag := PanelContainer.new()
		var look := UiKit.box(Color(ink, .12), ink, 2, 4)
		look.content_margin_left = 14
		look.content_margin_right = 14
		tag.add_theme_stylebox_override("panel", look)
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_child(UiKit.label(p[0], 28, ink))
		tags.add_child(tag)


# ---- rows ---------------------------------------------------------------------
func _streams(id: String) -> Array:
	return Data.lanes.keys().filter(func(s): return Data.lanes[s].machine == id)


## The colour of a machine is that of the first scrap it takes.
func _color(id: String) -> Color:
	return Data.STREAMS[_streams(id)[0]].color.lightened(.15)


func _fill(id: String) -> void:
	var box: Control = rows[id].box
	for old in box.get_children():
		box.remove_child(old)
		old.queue_free()
	for s in _streams(id):
		lanes.erase(s)
	rows[id] = {"box": box, "built": Game.compound.machines.has(id)}
	if rows[id].built:
		_fill_machine(id)
	else:
		_fill_build(id)


## Not there yet: only what it is, what it takes, and its price.
func _fill_build(id: String) -> void:
	var it := _spend(rows[id].box, ICONS.get(id, "press"), _color(id), _build.bind(id), _about_build.bind(id))
	it.text.text = "Build the " + Data.machines[id].name
	it.text.size_flags_horizontal = Control.SIZE_FILL
	it.text.custom_minimum_size.x = 330
	var takes := _box(24)
	takes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in _streams(id):
		takes.add_child(UiKit.label(Data.STREAMS[s].name, 26, Data.STREAMS[s].color.lightened(.15)))
	it.line.add_child(takes)
	it.line.move_child(takes, it.tags.get_index())
	rows[id].merge(it)


func _fill_machine(id: String) -> void:
	var panel := PanelContainer.new()
	var look := UiKit.box(Color(.10, .10, .105, .85), Color(.25, .24, .22), 1, 3)
	look.content_margin_left = 20
	look.content_margin_right = 6
	panel.add_theme_stylebox_override("panel", look)
	rows[id].box.add_child(panel)
	var line := _box(20)
	panel.add_child(line)
	line.add_child(_icon(ICONS.get(id, "press"), _color(id), 44))
	rows[id].state = UiKit.label("", SMALL)
	_cell(line, 186, UiKit.label(Data.machines[id].name, 30), rows[id].state)
	for k in [["input", 170, Meter.new()], ["batch", 200, Meter.new()], ["rack", 250, Meter.new(int(Data.machines[id].storage), _color(id))]]:
		rows[id][k[0]] = UiKit.label("", SMALL, UiKit.TEXT, "Medium")
		rows[id][k[0] + "_bar"] = k[2]
		_cell(line, k[1], rows[id][k[0]], k[2])
	var set_ := VBoxContainer.new()
	set_.alignment = BoxContainer.ALIGNMENT_CENTER
	set_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_.add_theme_constant_override("separation", 2)
	line.add_child(set_)
	for s in _streams(id):
		_lane(set_, s, look)


func _cell(line: Control, wide: float, above: Control, below: Control) -> void:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = wide
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 4)
	v.add_child(above)
	v.add_child(below)
	line.add_child(v)


## The setting of a lane, in the row of its machine. `row` is the look of that row, which lights up with it.
func _lane(parent: Control, s: String, row: StyleBoxFlat) -> void:
	var b := Button.new()
	b.custom_minimum_size.y = 43
	_button(b, _turn.bind(s, 1), _about_lane.bind(s))
	b.gui_input.connect(_on_input.bind(s, b))
	b.focus_entered.connect(func(): row.border_color = UiKit.AMBER)
	b.focus_exited.connect(func(): row.border_color = Color(.25, .24, .22))
	var line := _box(10)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 16
	line.offset_right = -16
	var what := UiKit.label(Data.STREAMS[s].name, 26, Data.STREAMS[s].color.lightened(.15))
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var text := UiKit.label("", 26)
	text.custom_minimum_size.x = 170
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(what)
	line.add_child(text)
	b.add_child(line)
	parent.add_child(b)
	lanes[s] = {"button": b, "text": text}


# ---- focus --------------------------------------------------------------------
## The buttons of the machines, from top to bottom.
func _stops() -> Array:
	var out := []
	for id in rows:
		if rows[id].built:
			out.append_array(_streams(id).map(func(s): return lanes[s].button))
		else:
			out.append(rows[id].button)
	return out


func _first() -> Button:
	return _stops()[0]


## Up and down go through all rows in order, although the buttons differ in width.
func _chain() -> void:
	var all := _stops()
	for i in all.size():
		var b: Button = all[i]
		b.focus_neighbor_left = ^"."
		b.focus_neighbor_right = ^"."
		b.focus_neighbor_top = b.get_path_to(all[i - 1]) if i > 0 else ^"."
		b.focus_neighbor_bottom = b.get_path_to(all[i + 1] if i + 1 < all.size() else install.button)
	for it in [install, core]:
		it.button.focus_neighbor_top = it.button.get_path_to(all[-1])


## The lane whose setting has the focus, or "".
func lane() -> String:
	for s in lanes:
		if lanes[s].button.has_focus():
			return s
	return ""


# ---- what the buttons do --------------------------------------------------------
func _build(id: String) -> void:
	if not Game.build(id):
		Sfx.play("denied", -10)
		_flash(rows[id].tags)
		return
	Sfx.play("ui_select", -8)
	world.machine_bought.emit(id)      # closes this screen, to watch it arrive


func _install() -> void:
	if not Game.install_os():
		Sfx.play("denied", -10)
		_flash(install.tags)
		return
	Sfx.play("upgrade_major", -3)
	refresh()
	_flash(detail)


func _assemble() -> void:
	if not Game.assemble_core():
		Sfx.play("denied", -10)
		_flash(core.tags)
		return
	Sfx.play("charge_full", -4)
	refresh()
	_flash(_cores)


func _flash(what: Control) -> void:
	what.modulate = Color(3, 3, 3)
	what.create_tween().tween_property(what, "modulate", Color.WHITE, .7)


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


# ---- what the line at the bottom says -------------------------------------------
func _about_build(id: String) -> String:
	var spec: Dictionary = Data.machines[id]
	var makes := " and " + Game.chips_text(int(spec.chips)) if spec.has("chips") else ""
	return _with("%d units become a %s%s in %d s." % [spec.batch, Data.BLOCKS[spec.product][0], makes, spec.seconds], Game.build_reason(id))


func _about_lane(s: String) -> String:
	var c := world.compound
	var id: String = Data.lanes[s].machine
	var to: String = Data.machines[id].name
	var goes := roundi(c.share(s) * 100)
	var out := "%s catches %d%%: " % [Data.lanes[s].station, roundi(Compound.capture(s) * 100)]
	out += "the %s is full, so all of it burns." % to if c.gate(s) == Compound.FULL else "%d%% to the %s, %d%% burned." % [goes, to, 100 - goes]
	if Data.machines[id].has("chips"):
		out += " Each batch makes %s." % Game.chips_text(int(Data.machines[id].chips))
	if not Game.compound.machines[id].blocks.is_empty():
		out += " Burn its blocks at the Reclaimer for Watts."
	return out


func _about_os() -> String:
	if Game.os >= Data.OS_TIERS.size():
		return "Stations catch %d%%." % SkillTree.catches(Game.os)
	return _with("Stations catch %d%% instead of %d%%, and more robot ranks." % [SkillTree.catches(Game.os + 1), SkillTree.catches(Game.os)], Game.os_reason())


func _about_core() -> String:
	return _with("Cores pay for the OS and for special upgrades.", Game.assemble_reason())


func _with(text: String, lacks: String) -> String:
	return text + ("      %s." % lacks if lacks else "")


# ---- numbers --------------------------------------------------------------------
func refresh() -> void:
	for id in rows:
		if rows[id].get("built") != Game.compound.machines.has(id):
			_fill(id)
		if rows[id].built:
			_refresh_machine(id)
		else:
			var spec: Dictionary = Data.machines[id]
			var chip_price := int(spec.get("chip_cost", 0))
			var prices := [["%s W" % Game.fmt(spec.cost), UiKit.AMBER, Game.watts >= spec.cost]]
			if chip_price:
				prices.append([Game.chips_text(chip_price), UiKit.CHIP, Game.chips >= chip_price])
			_price(rows[id].tags, prices)
	_chain()
	for s in lanes:
		var setting: String = Game.compound.lanes[s]
		lanes[s].text.text = "<  %s  >" % setting.to_upper()
		lanes[s].text.add_theme_color_override("font_color", INK[setting])
	var now := roundi(world.compound.routed(world.heal) * 100)
	var could := roundi(world.compound.routed(world.heal, true) * 100)
	_sum.text = "Machines get %d%% of your Watts, %d%% burn%s" % [now, 100 - now, "" if now == could else "      (%d%% with all machines ready)" % could]
	_watts.text = Game.fmt(Game.watts) + " W"
	_chips.text = Game.chips_text(Game.chips)
	_cores.text = Game.cores_text(Game.cores)
	if Game.os < Data.OS_TIERS.size():
		var cost := int(Data.OS_TIERS[Game.os].cores)
		install.text.text = "Install OS %d" % (Game.os + 1)
		_price(install.tags, [[Game.cores_text(cost), UiKit.CORE, Game.cores >= cost]])
	else:
		install.text.text = "OS %d, the newest" % Game.os
		_price(install.tags, [])
	core.text.text = "Assemble a Core"
	var needs := [[Game.chips_text(Data.CORE_CHIPS), UiKit.CHIP, Game.chips >= Data.CORE_CHIPS]]
	if not Game.compound.machines.has("disassembler"):
		needs.push_front(["Disassembler", UiKit.TEXT, false])
	_price(core.tags, needs)
	for it in [[install, Game.os_reason()], [core, Game.assemble_reason()]]:
		it[0].text.add_theme_color_override("font_color", UiKit.DIM if it[1] else UiKit.TEXT)
	if _on.is_valid():
		detail.text = _on.call()


func _refresh_machine(id: String) -> void:
	var spec: Dictionary = Data.machines[id]
	var it: Dictionary = Game.compound.machines[id]
	var row: Dictionary = rows[id]
	var c := world.compound
	var runs: bool = it.load > 0
	var full := not runs and c.stocked(id)
	row.state.text = "Running" if runs else "Rack full" if full else "Needs scrap"
	row.state.add_theme_color_override("font_color", INK.machine if runs else INK.burn if full else INK.half)      # as the light on the machine
	row.input.text = "Input %d / %d" % [int(c.held(id) + .001), spec.capacity]
	row.input_bar.parts = it.buffer.keys().map(func(s): return [it.buffer[s] / spec.capacity, Data.STREAMS[s].color])
	row.batch.text = "Batch %d of %d s" % [int(it.batch), spec.seconds] if runs else "Batch stopped" if full else "Batch of %d units" % spec.batch
	row.batch_bar.parts = [[it.batch / spec.seconds, INK.machine]] if runs else []
	row.rack.text = "Rack %d / %d      %s W" % [it.blocks.size(), spec.storage, Game.fmt(Game.recycling_value(c.stock(id)))]
	row.rack_bar.filled = it.blocks.size()
	for bar in [row.input_bar, row.batch_bar, row.rack_bar]:
		bar.queue_redraw()
