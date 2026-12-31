class_name SkillTree
extends Control
## The upgrade web. One custom-drawn canvas; the stick, D-pad, mouse and keyboard all drive the same cursor.

signal closed

const STEP := 132.0
const R := 34.0
const GLOW := Color(1, .74, .34)
const HUB := "os"                ## the node in the middle: the OS, which is no upgrade of Data.SKILLS
const HUB_R := 46.0
const TAP := .3                  ## on a controller, pin and Rewire share a button: shorter than this pins

var pos := {}
var cur := "d_pow"
var view := Vector2.ZERO
var zoom := .82
var seat := Seat.new()           ## who opened it. In split screen the other player may still hold buttons.
var _goal := Vector2.ZERO
var _t := 0.0
var _burst := {}
var _nav := 0.0
var _hold := 0.0
var _held := false               ## the buy button went down in here. It is also the jump button.
var _still := false              ## the stick that walked here has not been let go yet
var _under := "?"                ## node the pointer lay on when the web opened: it did not choose that one
var _drag := false
var _moved := 0.0
var _confirm := 0.0
var _spend_on := ""      ## second deliberate press to use money set aside for repair
var _pin_t := -1.0               ## seconds since the pin button went down in here, -1 when it is up
var show_: UpgradeShow
var _halo := GradientTexture2D.new()      ## light behind an upgrade that can be bought
var _f := UiKit.font()
var _fb := UiKit.font("Bold")
var _fm := UiKit.font("Medium")
var _fs := UiKit.spaced("SemiBold", 5)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	process_mode = PROCESS_MODE_ALWAYS
	for id in Data.SKILLS:
		var s: Array = Data.SKILLS[id]
		var a: float = deg_to_rad(Data.BRANCHES[s[1 - 1]].angle)
		var out := Vector2(cos(a), sin(a))
		var side := Vector2(-out.y, out.x)
		var d: Array = s[9]
		pos[id] = out * (70 + d[0] * STEP) + side * d[1] * STEP * .72
	pos[HUB] = Vector2.ZERO
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(.5, .5)
	_halo.fill_to = Vector2(1, .5)
	_halo.gradient = Gradient.new()
	_halo.gradient.set_color(0, Color.WHITE)
	_halo.gradient.set_color(1, Color(1, 1, 1, 0))
	show_ = UpgradeShow.new()
	add_child(show_)
	visible = false


## All that can be bought here right now: the upgrades, the cheapest first, and then the OS.
static func ready_nodes() -> Array[String]:
	var out := Game.ready_upgrades()
	if Game.os_reason() == "":
		out.append(HUB)
	return out


## What the stations of the sorting line catch with this OS, in percent. All have the same rate.
static func catches(tier: int) -> int:
	return roundi(Compound.capture(Data.lanes.keys()[0], tier) * 100)


func open(who := Seat.new()) -> void:
	seat = who
	visible = true
	_t = 0
	var can := ready_nodes()
	_spend_on = ""
	if Game.needs_truck(Game.pin):
		cur = Game.pin
	elif can.size():
		cur = Game.pin if Game.pin in can else can[0]
	_goal = pos[cur]
	view = _goal
	_hold = 0
	_held = false
	_pin_t = -1
	_still = true
	_under = "?"
	grab_focus.call_deferred()
	Sfx.play("ui_open", -8)


func close() -> void:
	visible = false
	show_.hide_now()
	Sfx.play("ui_close", -8)
	Game.save()
	closed.emit()


func _canvas_center() -> Vector2:
	return Vector2((size.x - 520) * .5, size.y * .5)


func _to_screen(p: Vector2) -> Vector2:
	return (p - view) * zoom + _canvas_center()


## Where an upgrade is on the screen once the view has stopped moving.
func node_goal(id: String) -> Vector2:
	return (pos[id] - _goal) * zoom + _canvas_center()


func _at(m: Vector2) -> String:
	for id in pos:
		if _to_screen(pos[id]).distance_to(m) < (HUB_R if id == HUB else R * 1.25) * zoom:
			return id
	return ""


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if _drag:
			_moved += e.relative.length()
			view -= e.relative / zoom
			_goal = view
		else:
			var h := _at(e.position)
			if _under == "?":
				_under = h
			if h != _under:
				_under = ""
			if h != "" and h != _under and h != cur:
				cur = h
				Sfx.play("ui_move", -16)
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_drag = true
				_moved = 0
			else:
				_drag = false
				if _moved < 8 and _at(e.position) != "":
					cur = _at(e.position)
					buy()
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = minf(1.4, zoom * 1.1)
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = maxf(.42, zoom / 1.1)


func _input(e: InputEvent) -> void:
	if not visible:
		return
	if e.is_action_pressed(seat.act("ui_cancel")) and show_.visible:
		get_viewport().set_input_as_handled()
		show_.dismiss()
		return
	if e.is_action_pressed(seat.act("ui_cancel")) or e.is_action_pressed("upgrades") or e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func buy() -> void:
	if cur == HUB:
		_install()
		return
	if Game.needs_truck(cur) and Game.can_pin(cur):
		pin()
		return
	var spend := Game.locked_reason(cur) == Game.RESERVED
	if spend and _spend_on != cur:
		_spend_on = cur
		Sfx.play("denied", -10)
		return
	_spend_on = ""
	var before := Game.skills.duplicate()
	if Game.buy(cur, spend):
		show_.present(cur, before, Game.skills)
		var major: bool = Data.SKILLS[cur][6] > 0
		Sfx.play("upgrade_major" if major else "upgrade", -3)
		seat.rumble(.3, .5 if major else .25, .12)
		_burst[cur] = 1.0
	else:
		Sfx.play("denied", -10)


## Make this upgrade the goal on the overlay, or let it go again.
func pin() -> void:
	_spend_on = ""
	if Game.toggle_pin(cur):
		Sfx.play("ui_move", -8, 1.3 if Game.pin == cur else .8)
	else:
		Sfx.play("denied", -10)


func _install() -> void:
	if not Game.install_os():
		Sfx.play("denied", -10)
		return
	_held = false      # the next tier is a new decision
	Sfx.play("upgrade_major", -3)
	seat.rumble(.3, .5, .2)
	_burst[HUB] = 1.0
	for id in _opened(Game.os):
		_burst[id] = 1.0


## The upgrades that get more ranks with this tier of the OS.
func _opened(tier: int) -> Array:
	return Data.SKILLS.keys().filter(func(id): return Data.max_rank(id, tier) > Data.max_rank(id, tier - 1))


func _process(dt: float) -> void:
	if not visible:
		return
	if _spend_on != cur:
		_spend_on = ""
	_t += dt
	for k in _burst.keys():
		_burst[k] -= dt * 1.8
		if _burst[k] <= 0:
			_burst.erase(k)
	var n := Input.get_vector(seat.act("ui_left"), seat.act("ui_right"), seat.act("ui_up"), seat.act("ui_down"))
	_nav -= dt
	_still = _still and n.length() > .5
	if seat.just("ui_tab_left") or seat.just("ui_tab_right"):
		_cycle_ready(1 if seat.just("ui_tab_right") else -1)
	elif n.length() > .5 and not _still:
		if _nav <= 0:
			_nav = .24
			_move(n.normalized())
	else:
		_nav = 0
	if seat.just("ui_accept"):
		buy()
		_hold = 0
		_held = true
	elif not seat.pressed("ui_accept"):
		_held = false
	elif _held:   # hold to keep buying
		_hold += dt
		if _hold > .45:
			_hold = .33
			if cur != HUB and Game.locked_reason(cur) == "":
				buy()
	if seat.just("pin"):
		_pin_t = 0
	elif _pin_t >= 0:
		_pin_t += dt
	if _pin_t >= 0 and not seat.pressed("pin"):
		if _pin_t < TAP:
			pin()
		_pin_t = -1
	var z := Input.get_axis(seat.act("look_up"), seat.act("look_down"))
	if absf(z) > .3:
		zoom = clampf(zoom * (1 - z * dt * 1.2), .42, 1.4)
	if seat.pressed("wave") and Game.skills.size() > 0:
		_confirm += dt
		if _confirm > 1.2:
			_confirm = -99
			Game.respec()
			show_.dismiss()
			Sfx.play("reboot", -4)
	elif not seat.pressed("wave"):
		_confirm = 0
	view = view.lerp(_goal, 1.0 - exp(-7.0 * dt))
	queue_redraw()


func _cycle_ready(step: int) -> void:
	var ready := ready_nodes()
	if ready.is_empty():
		Sfx.play("denied", -10)
		return
	var i := ready.find(cur)
	if i < 0:
		i = -1 if step > 0 else 0
	_held = false    # Don't carry a held purchase over to another upgrade.
	_focus_node(ready[wrapi(i + step, 0, ready.size())])


func _focus_node(id: String) -> void:
	cur = id
	_goal = pos[cur]
	show_.dismiss()
	Sfx.play("ui_move", -14)


func _move(d: Vector2) -> void:
	var best := ""
	var bs := INF
	for id in pos:
		if id == cur:
			continue
		var v: Vector2 = pos[id] - pos[cur]
		var along := v.dot(d)
		if along < 12:
			continue
		var s := v.length() + absf(v.dot(Vector2(-d.y, d.x))) * 1.6
		if s < bs:
			bs = s
			best = id
	if best != "":
		_focus_node(best)


func _txt(p: Vector2, s: String, sz: int, col: Color, al := 0, f: Font = null, w := -1.0) -> float:
	f = f if f else _f
	if w > 0:
		draw_multiline_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, -1, col)
		return f.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, w, sz).y
	var tw := f.get_string_size(s, 0, -1, sz).x
	draw_string(f, p - Vector2(tw * [0.0, .5, 1.0][al], 0), s, 0, -1, sz, col)
	return tw


func _hex(c: Vector2, r: float, rot := 0.0) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in 6:
		p.append(c + Vector2.from_angle(rot + TAU * i / 6) * r)
	return p


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(.018, .019, .021, .95))
	var cc := _to_screen(Vector2.ZERO)
	for i in range(1, 9):
		draw_arc(cc, (70 + i * STEP) * zoom, 0, TAU, 96, Color(1, 1, 1, .025), 1)
	for b in Data.BRANCHES:
		var B: Dictionary = Data.BRANCHES[b]
		var a := deg_to_rad(B.angle)
		var d := Vector2.from_angle(a)
		draw_line(cc + d * 50 * zoom, cc + d * 150 * zoom, Color(B.color, .5), 3, true)
		var lp := _to_screen(d * (70 + STEP * 8.0)) if b == "demolition" else _to_screen(d * (70 + STEP * 7.0))
		if b == "fleet":
			lp = _to_screen(d * (70 + STEP * 13))
			for lane in 5:
				var label := ["MAGNETS", "ROBOTICS", "DEMOLITION", "HAULING", "LOGISTICS"][lane] as String
				var at := _to_screen(pos[["f_mag","f_dock","f_ram","f_spring","f_gps"][lane]])
				_txt(at - Vector2(0, 54 * zoom), label, maxi(12, int(20*zoom)), UiKit.AMBER, 1, _fb)
		_txt(lp, B.name, int(30 * clampf(zoom, .6, 1)), Color(B.color, .8), 1, _fs)
	# links
	for id in Data.SKILLS:
		var s: Array = Data.SKILLS[id]
		var col: Color = Data.BRANCHES[s[0]].color
		for q in s[7]:
			var ok: bool = Game.rank(q[0]) >= q[1]
			var focus: bool = id == cur or q[0] == cur
			if s[0] == "fleet" and ((s[9][0] >= 11 and id != cur) or (s[7].size() > 1 and q != s[7][0] and not focus)):
				continue
			var line := Color(col, .75) if ok else Color(.3, .29, .27, .7)
			draw_line(_to_screen(pos[q[0]]), _to_screen(pos[id]), col.lightened(.2) if focus else line, (5.0 if focus else (3.0 if ok else 2.0)) * zoom, true)
	for f in Data.FORKS:
		var a := _to_screen(pos[f[0]])
		var b2 := _to_screen(pos[f[1]])
		draw_dashed_line(a, b2, Color(1, .6, .3, .35), 2, 7)
		_txt((a + b2) * .5 + Vector2(0, 7), "OR", int(20 * zoom) + 2, Color(1, .7, .4, .8), 1)
	var ready := ready_nodes()
	for id in ready:      # under all nodes, so that no neighbour is tinted
		var g := R * zoom * (2.35 + .2 * sin(_t * 3.0))
		draw_texture_rect(_halo, Rect2(_to_screen(pos[id]) - Vector2(g, g), Vector2(g, g) * 2), false, Color(GLOW, .85))
	_hub(cc)
	for id in Data.SKILLS:
		_node(id)
	_panel()
	# header and footer
	draw_rect(Rect2(0, 0, size.x - 520, 92), Color(0, 0, 0, .5))
	_txt(Vector2(48, 58), "UPGRADES", 34, UiKit.TEXT, 0, _fs)
	draw_texture_rect(UiKit.icon("coin", UiKit.AMBER), Rect2(300, 28, 40, 40), false)
	var w := _txt(Vector2(350, 62), Game.fmt(Game.watts) + " W", 38, UiKit.AMBER, 0, _fb)
	draw_texture_rect(UiKit.icon("core", UiKit.CORE), Rect2(390 + w, 32, 34, 34), false)
	w += _txt(Vector2(434 + w, 60), str(Game.cores), 34, UiKit.CORE, 0, _fb)
	draw_texture_rect(UiKit.icon("chip", UiKit.CHIP), Rect2(474 + w, 32, 34, 34), false)
	_txt(Vector2(518 + w, 60), Game.chips_text(Game.chips), 34, UiKit.CHIP, 0, _fb)
	var keys := "[LB] [RB]" if seat.pad() else "[Q] [E]"
	var hint := "%s  Cycle ready upgrades (%d)" % [keys, ready.size()] if ready else "No upgrades ready"
	_txt(Vector2(size.x - 568, 58), hint, 26, UiKit.AMBER if ready else UiKit.DIM, 2, _fm)
	var foot := "[A] Buy   Hold to repeat%s      [Right stick] Zoom      Hold [Y] Rewire      [B] Back" if seat.pad() else "[Click] Buy%s      [Drag / wheel] Pan and zoom      Hold [R] Rewire      [Esc] Back"
	if Game.needs_truck(cur) and Game.can_pin(cur):
		foot = foot.replace("Buy   Hold to repeat", "Buy").replace("Buy", "Unpin repair" if Game.pin == cur else "Pin repair")
	foot = foot % ("      [%s] %s" % [seat.glyph("pin"), "Unpin" if Game.pin == cur else "Pin as goal"] if Game.can_pin(cur) else "")
	_txt(Vector2(48, size.y - 34), foot, 22, UiKit.DIM, 0, _fm)
	if _confirm > TAP:
		_txt(Vector2(48, size.y - 70), "Rewiring: refunds the Cores and Chips of all upgrades, and %d%% of their Watts. The OS stays." % int(Data.RESPEC_REFUND * 100), 24, UiKit.WARN)
		draw_rect(Rect2(48, size.y - 62, 420 * clampf((_confirm - TAP) / (1.2 - TAP), 0, 1), 5), UiKit.WARN)


func _hub(c: Vector2) -> void:
	var rr := HUB_R * zoom
	var edge := GLOW if Game.os_reason() == "" else UiKit.CORE
	if cur == HUB:
		draw_arc(c, rr * 1.26, 0, TAU, 48, UiKit.CORE.lightened(.3), 3, true)
		draw_circle(c, rr * 1.5, Color(UiKit.CORE, .13 + .05 * sin(_t * 4)))
	if _burst.has(HUB):
		draw_arc(c, rr * (1 + (1 - _burst[HUB]) * 5), 0, TAU, 64, Color(UiKit.CORE, _burst[HUB]), 5, true)
	var pts := _hex(c, rr, PI / 6)
	draw_colored_polygon(pts, Color(.12, .11, .09))
	draw_polyline(pts + PackedVector2Array([pts[0]]), edge, 2.5, true)
	_txt(c + Vector2(0, -2 * zoom), "HOD-7", int(22 * zoom), UiKit.TEXT, 1, _fb)
	_txt(c + Vector2(0, 22 * zoom), "OS %d" % Game.os, int(22 * zoom), UiKit.CORE, 1, _fb)


func _node(id: String) -> void:
	var s: Array = Data.SKILLS[id]
	var c := _to_screen(pos[id])
	if c.x < -60 or c.y < -60 or c.x > size.x - 460 or c.y > size.y + 60:
		return
	var col: Color = Data.BRANCHES[s[0]].color
	var r := Game.rank(id)
	var why := Game.locked_reason(id)
	var open_ := Game.gate(id) == ""
	var rr := R * zoom * (1.12 if s[6] > 0 else 1.0)
	if id == cur:
		rr *= 1.15
		draw_arc(c, rr * 1.26, 0, TAU, 48, col.lightened(.3), 3, true)
		draw_circle(c, rr * 1.55, Color(col, .13 + .05 * sin(_t * 4)))
	if _burst.has(id):
		draw_arc(c, rr * (1 + (1 - _burst[id]) * 2.2), 0, TAU, 48, Color(col, _burst[id]), 4, true)
	var bg := Color(.09, .09, .092)
	if r > 0:
		bg = col.darkened(.62)
	if s[3] > 0 and r >= s[3]:
		bg = col.darkened(.3)
	var edge := GLOW if why == "" else (col if r > 0 else (Color(.45, .43, .39) if open_ else Color(.24, .235, .22)))
	var pts := _hex(c, rr, PI / 6) if s[6] > 0 else PackedVector2Array()
	if s[6] > 0:
		draw_colored_polygon(pts, bg)
		draw_polyline(pts + PackedVector2Array([pts[0]]), edge, 2.5, true)
	else:
		draw_circle(c, rr, bg)
		draw_arc(c, rr, 0, TAU, 40, edge, 2, true)
	if r > 0 and r < s[3]:
		draw_arc(c, rr + 5 * zoom, -PI / 2, -PI / 2 + TAU * r / s[3], 40, col, 4 * zoom, true)
	var ic := rr * 1.15
	draw_texture_rect(UiKit.skill_icon(id, Color.WHITE, 64), Rect2(c - Vector2(ic, ic) * .5, Vector2(ic, ic)), false, Color(1, .97, .9, 1.0 if r > 0 else (.85 if open_ else .28)))
	if why.begins_with("Needs OS"):
		var lock := 26 * zoom
		draw_circle(c + Vector2(rr * .8, -rr * .8), lock * .72, Color(.05, .05, .05))
		draw_texture_rect(UiKit.icon("lock", UiKit.CORE), Rect2(c + Vector2(rr * .8, -rr * .8) - Vector2(lock, lock) * .5, Vector2(lock, lock)), false)
	if id == Game.pin:
		var at := c + Vector2(-rr * .8, -rr * .8)
		var mark := 28 * zoom
		draw_circle(at, mark * .72, UiKit.AMBER)
		draw_texture_rect(UiKit.icon("pin", Color.BLACK), Rect2(at - Vector2(mark, mark) * .5, Vector2(mark, mark)), false)
	if why == "" and id != cur:
		draw_circle(c + Vector2(rr * .75, -rr * .75), 5 * zoom + 1, UiKit.AMBER)


const STAT_TXT := {
	"power": ["Punch power", ""], "rate": ["Punches per second", ""], "reach": ["Reach", " m"], "splash": ["Punch width", " m"], "crit": ["Lucky hit chance", "%"], "crit_mult": ["Weak point damage", "x"],
	"combo": ["Combo bonus", "%2"], "big_mult": ["Damage to wrecks", "x"], "small_mult": ["Damage to litter", "x"], "quake": ["Collapse damage", "%"], "slam": ["Ground Slam", "!"], "slam_power": ["Slam power", "x"],
	"slam_radius": ["Slam radius", " m"], "wave": ["Kinetic Wave", "!"], "wave_power": ["Wave power", "x"], "wave_range": ["Wave range", " m"], "carry": ["Hopper", " units"], "battery": ["Battery", ""], "drain": ["Battery use", "%"],
	"speed": ["Walk speed", " m/s"], "sprint": ["Sprint", "x"], "jump": ["Jump", "x"], "dash": ["Dash", "!"], "recall": ["Recall", "!"], "solar": ["Solar charge", " /s"], "blackbox": ["Load kept", "!"],
	"magnet": ["Pickup range", " m"], "value": ["Scrap value", "x"], "press": ["Press speed", " units/s"], "unload": ["Unloading speed", "x"], "grab": ["Hopper per armful", "%"], "tip": ["Tipping Frame", "!"], "pull": ["Magnet Cannon", "!"], "pull_range": ["Cannon range", " m"], "scan": ["Scan range", " m"], "lucky": ["Power cell chance", "%"],
	"relay": ["Relay pads", "!"], "v_organics": ["Organics value", "x"], "v_polymers": ["Polymers value", "x"], "v_metals": ["Metals value", "x"], "v_glass": ["Glass value", "x"], "v_circuits": ["Circuits value", "x"],
	"charge_on_deposit": ["Charge per unit pressed", ""], "pickers": ["Pickers", ""], "breakers": ["Breakers", ""], "haulers": ["Haulers", ""], "sowers": ["Sowers", ""], "bot_power": ["Breaker damage", ""], "bot_speed": ["Bot speed", "x"],
	"truck_bed": ["Truck load", "x"], "truck_speed": ["Truck speed", "x"], "truck_scoop": ["Kept while driving", "%"], "truck_plow": ["Plow", ""],
	"bot_bin": ["Bot bin", " units"], "bot_eff": ["Bot output", "x"], "bot_near": ["Output near you", "x"], "bot_away": ["Away earnings", "%"], "heal_speed": ["Healing speed", "x"], "heal_spread": ["Healing spread", "x"],
	"photo": ["Photosynthesis", ""], "species": ["Bonus per species", "%"], "heal_drain": ["Saved on healed ground", "%"], "pollen": ["Value when healed", "%"], "canopy": ["Damage when healed", "%"], "zone_power": ["Damage per district", "%"],
	"memory": ["Value per memory", "%"], "life_income": ["Living power", "x"]}


func _fmt_stat(k: String, v: float) -> String:
	var u: String = STAT_TXT[k][1]
	match u:
		"!": return "Yes" if v > 0 else "No"
		"%": return "%d%%" % roundi(v * 100)
		"%2": return "+%d%%" % roundi(v * 200)
		"x": return "x%.2f" % v
	return ("%.2f" if v < 10 else "%.0f") % v + u


func _panel() -> void:
	var x := size.x - 520
	draw_rect(Rect2(x, 0, 520, size.y), Color(.055, .056, .058, .98))
	if cur == HUB:
		_os_panel(x)
		return
	var s: Array = Data.SKILLS[cur]
	var B: Dictionary = Data.BRANCHES[s[0]]
	draw_rect(Rect2(x, 0, 4, size.y), B.color)
	var X := x + 44
	var W := 520 - 88.0
	var r := Game.rank(cur)
	var cap := Data.max_rank(cur, Game.os)
	_txt(Vector2(X, 74), B.name, 22, B.color, 0, _fs)
	if cur == Game.pin:
		_txt(Vector2(X + W, 74), "Your goal", 24, UiKit.AMBER, 2, _fb)
	draw_texture_rect(UiKit.skill_icon(cur, Color.WHITE, 96), Rect2(X, 100, 76, 76), false, Color(1, .97, .9))
	var repair := Game.needs_truck(cur) and Game.can_pin(cur)
	var name_: String = "Repair truck" if repair and cur == "f_bed" else s[1]
	var y := 226.0 + _txt(Vector2(X, 226), name_, 40, UiKit.TEXT, 0, _fb, W) - 30
	if s[3] > 1 and not repair:   # rank pips
		for i in s[3]:
			draw_rect(Rect2(X + i * (W / s[3]), y, W / s[3] - 4, 7), B.color if i < r else Color(.2, .195, .185) if i < cap else Color(UiKit.CORE, .28))
		y += 18
		_txt(Vector2(X, y + 20), "Rank %d of %d" % [r, s[3]] + ("      OS %d allows %d" % [Game.os, cap] if cap < s[3] else ""), 22, UiKit.DIM, 0, _fm)
	y += 62
	if repair:
		y += _txt(Vector2(X, y), "First, repair the wreck beside the Drop-off. Pin this goal to save %d W for it." % Truck.PRICE, 26, UiKit.TEXT, 0, _fm, W) + 26
		var price := Game.fmt(Game.cost(cur)) + " W"
		if Game.chip_cost(cur):
			price += " + %d Chips" % Game.chip_cost(cur)
		if Game.core_cost(cur):
			price += " + " + Game.cores_text(Game.core_cost(cur))
		var next := "%s   ·   %s" % [s[1], price if r < s[3] else "Installed"]
		y += _txt(Vector2(X, y), next, 26, B.color.lightened(.4), 0, _fb, W) + 12
		for need in s[7]:
			if Game.rank(need[0]) < need[1]:
				y += _txt(Vector2(X, y), "Requires %s rank %d" % [Data.SKILLS[need[0]][1], need[1]], 23, UiKit.DIM, 0, _fm, W) + 10
	y += _txt(Vector2(X, y), s[2], 27, UiKit.TEXT, 0, _fm, W) + 18
	if s[0] == "fleet" and not repair and s[7].size() > 1:
		for need in s[7]:
			var color := UiKit.LIFE if Game.rank(need[0]) >= need[1] else UiKit.DIM
			y += _txt(Vector2(X, y), "Requires " + Data.SKILLS[need[0]][1], 23, color, 0, _fm, W) + 10
	# before -> after
	var after := Game.skills.duplicate()
	after[cur] = mini(r + 1, s[3])
	var nxt := Game.derive(after)
	for k in s[8]:
		draw_rect(Rect2(X - 8, y - 29, W + 16, 39), Color(B.color, .14))
		_txt(Vector2(X, y), STAT_TXT[k][0], 24, UiKit.DIM, 0, _fm)
		if r < s[3]:
			var better: bool = (nxt[k] > Game.stat[k]) != (k == "drain")
			var w := _txt(Vector2(X + W, y), _fmt_stat(k, nxt[k]), 32, UiKit.LIFE if better else UiKit.WARN, 2)
			_txt(Vector2(X + W - w - 12, y), _fmt_stat(k, Game.stat[k]) + "  >", 24, UiKit.DIM, 2, _fm)
		else:
			_txt(Vector2(X + W, y), _fmt_stat(k, Game.stat[k]), 26, UiKit.TEXT, 2)
		y += 38
	var other := Data.fork_partner(cur)
	if other != "":
		y += 14
		_txt(Vector2(X, y), "A choice. Taking this locks out %s until you rewire." % Data.SKILLS[other][1].trim_prefix("Doctrine: "), 23, Color(1, .7, .4), 0, _fm, W)
	# cost block
	var by := size.y - 190
	draw_line(Vector2(X, by - 26), Vector2(X + W, by - 26), Color(1, 1, 1, .1), 1)
	var why := Game.locked_reason(cur)
	if repair:
		_txt(Vector2(X, by + 20), "Truck repair   %d W" % Truck.PRICE, 34, UiKit.AMBER, 0, _fb)
		if Game.can_pin(cur):
			var b := Rect2(X, by + 48, W, 62)
			draw_rect(b, B.color.darkened(.25))
			var action := "Unpin repair" if Game.pin == cur else "Pin repair"
			_txt(b.get_center() + Vector2(0, 11), "[%s]  %s" % ["A" if seat.pad() else "Click", action], 30, Color.WHITE, 1, _fb)
		return
	if r >= s[3]:
		_txt(Vector2(X, by + 20), "Fully upgraded", 32, B.color, 0, _fb)
		return
	var can := Game.watts >= Game.cost(cur)
	draw_texture_rect(UiKit.icon("coin", UiKit.AMBER if can else UiKit.WARN), Rect2(X, by - 10, 38, 38), false)
	var cw := _txt(Vector2(X + 48, by + 22), Game.fmt(Game.cost(cur)) + " W", 36, UiKit.AMBER if can else UiKit.WARN, 0, _fb)
	if Game.core_cost(cur) > 0:
		var okc := Game.cores >= Game.core_cost(cur)
		draw_texture_rect(UiKit.icon("core", UiKit.CORE if okc else UiKit.WARN), Rect2(X + 76 + cw, by - 8, 34, 34), false)
		cw += 70 + _txt(Vector2(X + 118 + cw, by + 22), str(Game.core_cost(cur)), 36, UiKit.CORE if okc else UiKit.WARN, 0, _fb)
	if Game.chip_cost(cur) > 0:
		var ink := UiKit.CHIP if Game.chips >= Game.chip_cost(cur) else UiKit.WARN
		draw_texture_rect(UiKit.icon("chip", ink), Rect2(X + 76 + cw, by - 8, 34, 34), false)
		_txt(Vector2(X + 118 + cw, by + 22), Game.chips_text(Game.chip_cost(cur)), 36, ink, 0, _fb)
	if why == Game.RESERVED:
		var action := "Spend anyway?" if _spend_on == cur else "Use repair money?"
		_txt(Vector2(X, by + 76), "%s   [%s] %s" % [why, "A" if seat.pad() else "Click", action], 24, UiKit.AMBER, 0, _fm, W)
	elif why == "":
		var b := Rect2(X, by + 48, W, 62)
		draw_rect(b, B.color.darkened(.25))
		_txt(b.get_center() + Vector2(0, 11), "[%s]  Install" % ("A" if seat.pad() else "Click"), 30, Color.WHITE, 1, _fb)
	else:
		if why.begins_with("Needs OS"):
			why += ". Install it in the middle of the web."
		_txt(Vector2(X, by + 76), why, 25, UiKit.WARN.lightened(.25), 0, _fm, W)


## The OS: what the next tier costs and opens.
func _os_panel(x: float) -> void:
	draw_rect(Rect2(x, 0, 4, size.y), UiKit.CORE)
	var X := x + 44
	var W := 520 - 88.0
	var newest := Game.os >= Data.OS_TIERS.size()
	var tier := Game.os if newest else Game.os + 1
	_txt(Vector2(X, 74), "OPERATING SYSTEM", 22, UiKit.CORE, 0, _fs)
	draw_texture_rect(UiKit.icon("core", UiKit.CORE, 96), Rect2(X, 100, 76, 76), false)
	_txt(Vector2(X, 226), "OS %d" % tier, 40, UiKit.TEXT, 0, _fb)
	var y := 268.0
	y += _txt(Vector2(X, y), "It runs the sorting line, helper robots and advanced truck equipment. Rewiring keeps it.", 27, UiKit.TEXT, 0, _fm, W) + 18
	var rows := [["Stations catch", "%d%%" % catches(Game.os), "%d%%" % catches(tier)]]
	for id in Data.SKILLS if newest else _opened(tier):
		if Data.SKILLS[id][0] == "swarm" and Data.SKILLS[id][3] > 1:
			rows.append([Data.SKILLS[id][1] + ", ranks", str(Data.max_rank(id, Game.os)), str(Data.max_rank(id, tier))])
	for row in rows:
		draw_rect(Rect2(X - 8, y - 27, W + 16, 36), Color(UiKit.CORE, .12))
		_txt(Vector2(X, y), row[0], 24, UiKit.DIM, 0, _fm)
		var w := _txt(Vector2(X + W, y), row[2], 28, UiKit.TEXT if newest else UiKit.LIFE, 2)
		if not newest:
			_txt(Vector2(X + W - w - 12, y), row[1] + "  >", 24, UiKit.DIM, 2, _fm)
		y += 38
	var by := size.y - 190
	draw_line(Vector2(X, by - 26), Vector2(X + W, by - 26), Color(1, 1, 1, .1), 1)
	if newest:
		_txt(Vector2(X, by + 20), "The newest OS", 32, UiKit.CORE, 0, _fb)
		return
	var why := Game.os_reason()
	var ink := UiKit.CORE if why == "" else UiKit.WARN
	draw_texture_rect(UiKit.icon("core", ink), Rect2(X, by - 8, 34, 34), false)
	_txt(Vector2(X + 48, by + 22), Game.cores_text(Data.OS_TIERS[Game.os].cores), 36, ink, 0, _fb)
	if why == "":
		var b := Rect2(X, by + 48, W, 62)
		draw_rect(b, UiKit.CORE.darkened(.5))
		_txt(b.get_center() + Vector2(0, 11), "[%s]  Install OS %d" % ["A" if seat.pad() else "Click", tier], 30, Color.WHITE, 1, _fb)
	else:
		_txt(Vector2(X, by + 76), "%s. Restore districts, or assemble Cores on the Compound screen." % why, 25, UiKit.WARN.lightened(.25), 0, _fm, W)
