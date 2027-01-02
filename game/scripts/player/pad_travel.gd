class_name PadTravel
extends Node
## Travel between the Relay Pads and the Drop-off machine: a short list on this player's screen. The city does not pause.

const PRIORITY := 20                 ## above throwing and animals: you stand on a pad on purpose
const ROW := 50.0
const MOST := 9                      ## rows on the screen at a time

var player: Player
var open := false
var rows: Array[Dictionary] = []     ## {name, at, icon}
var post: DistrictOutpost
var bench: LocalBloom
var cur := 0
var _opened := -1                    ## frame in which the list opened: that press must not also choose


## The pad under this player, or the Drop-off machine. INF anywhere else.
func here() -> Vector3:
	var w := player.world
	if w.charge.holds(player.position):
		return w.dropoff.position
	if w is MetroWorld and w.projects and w.projects.done[1] and player.position.distance_to(w.projects.station(w)) < Player.PAD_R:
		return w.projects.station(w)
	for p in w.pads:
		if player.position.distance_to(p) < Player.PAD_R:
			return p
	return Vector3.INF


## Every place to go from here: the Drop-off machine first, then the districts in their usual order.
func places() -> Array[Dictionary]:
	var w := player.world
	var out: Array[Dictionary] = []
	var from := here()
	if from != w.dropoff.position:
		out.append({"name": "Drop-off", "at": w.dropoff.position, "icon": "home"})
	for z in w.def.zones.size():
		var i := w.pad_of.find(z)
		if i >= 0 and w.pads[i] != from and (not w is MetroWorld or (z in w.outposts and w.outposts[z].complete())):
			out.append({"name": w.def.zones[z].name, "at": w.pads[i], "icon": "pad"})
	if w is MetroWorld and w.projects and w.projects.done[1]:
		var station: Vector3 = w.projects.station(w)
		if station != from:
			out.append({"name": "Pearl streetcar", "at": station, "icon": "rail"})
	return out


## Source for Interact.
func connected() -> bool:
	return Game.stat.relay > 0 or (player.world is MetroWorld and (player.world as MetroWorld).works.stage > 0)


func offer() -> Dictionary:
	if player.truck:
		return {}
	if player.world is MetroWorld:
		var local := (player.world as MetroWorld).local_site(player.position)
		if local and local.nearby(player.position) and local.ready_to_choose() and local.choice == "":
			return {"text": "Choose a local reward", "priority": PRIORITY, "at": local.position, "run": show_list.bind(null, local)}
	for site: DistrictOutpost in player.world.outposts.values():
		if site.contains(player.position):
			if not site.repaired() and site.blocked_by_scrap():
				return {"text": "Clear scrap under the roof", "priority": 9, "at": site.position, "run": site.blocked.bind(player)}
			return {"text": "Outpost" if site.repaired() else "Repair outpost", "priority": PRIORITY, "at": site.position, "run": show_list.bind(site)}
	if not connected() or here() == Vector3.INF or places().is_empty():
		return {}
	return {"text": "Travel", "priority": PRIORITY, "at": here(), "run": show_list}


func show_list(site: DistrictOutpost = null, local: LocalBloom = null) -> void:
	bench = local
	post = site
	rows = []
	if bench:
		rows.append({"name": "Habitat • Grow & charge", "icon": "sprout", "action": "habitat"})
		rows.append({"name": "Salvage • Empty hopper", "icon": "rail", "action": "salvage"})
	elif post:
		rows.append_array(post.choices())
	if not bench and connected() and (not post or post.complete()):
		rows.append_array(places())
	if rows.is_empty():
		return
	cur = 0
	open = true
	_opened = Engine.get_process_frames()
	Sfx.play("ui_open", -10)


func _go() -> void:
	open = false
	var to := rows[cur]
	Sfx.play("ui_select", -8)
	if bench:
		bench.choose(player, to.action)
		return
	if to.has("action"):
		post.choose(player, to.action)
		return
	if to.icon == "home":
		player.beam_to(player.base_spot())
	else:      # two players on one pad stand side by side
		player.beam_to(to.at + Vector3([0.0, -.8, .8][player.seat.index + 1], 0, 0))


# The buttons that move in the list also open the map or the pause menu.
func _input(e: InputEvent) -> void:
	if open and ["pause", "upgrades", "map"].any(func(a): return e.is_action(player.seat.act(a))):
		get_viewport().set_input_as_handled()


func _process(_dt: float) -> void:
	var now := Engine.get_process_frames()
	if not open or now == _opened or now == player._resumed:
		return
	var s := player.seat
	if player.dead or player.flight or (not bench and not post and not connected()) or s.just("ui_cancel") or s.just("pause"):
		open = false
		Sfx.play("ui_close", -10)
	elif s.just("ui_accept") or s.just("interact"):
		_go()
	else:      # the hands of a keyboard player are on WASD. On a pad both are the same stick.
		var keys := not s.pad()
		var step := int(s.just("ui_down") or (keys and s.just("move_back"))) - int(s.just("ui_up") or (keys and s.just("move_forward")))
		if step:
			cur = posmod(cur + step, rows.size())
			Sfx.play("ui_move", -14)


## Called by the Hud from its _draw().
func draw(h: Hud) -> void:
	var k: float = Game.settings.text_scale
	var row := ROW * k
	var w := minf(h.area.x - 64, 560 * k)
	var shown := mini(rows.size(), MOST)
	var first := clampi(cur - MOST / 2, 0, rows.size() - shown)
	var box := Rect2((h.area.x - w) * .5, h.area.y * .5 - (shown * row + 130 * k) * .5, w, shown * row + 130 * k)
	h.draw_style_box(UiKit.box(UiKit.PANEL, Color(.24, .225, .20), 1, 0), box)
	h._text(box.position + Vector2(28, 44 * k), bench.title.to_upper() if bench else "OUTPOST" if post else "TRAVEL TO", 26, UiKit.TEXT, 0, h._fs)
	if rows.size() > shown:
		h._text(Vector2(box.end.x - 28, box.position.y + 44 * k), "%d / %d" % [cur + 1, rows.size()], 22, UiKit.DIM, 2, h._fm)
	for i in range(first, first + shown):
		var r := Rect2(box.position + Vector2(16, 66 * k + (i - first) * row), Vector2(w - 32, row - 6))
		var on := i == cur
		if on:
			h.draw_style_box(UiKit.box(Color(.20, .15, .08, .95), UiKit.AMBER, 2, 0), r)
		var y := r.get_center().y
		h.draw_texture_rect(UiKit.icon(rows[i].icon, UiKit.AMBER if rows[i].icon == "home" else UiKit.CORE), Rect2(r.position.x + 12, y - 14, 28, 28), false)
		h._text(Vector2(r.position.x + 54, y + 9 * k), rows[i].name, 27, UiKit.TEXT if on else UiKit.DIM)
		if not rows[i].has("action"):
			h._text(Vector2(r.end.x - 16, y + 9 * k), "%d m" % int(player.position.distance_to(rows[i].at)), 24, UiKit.DIM, 2, h._fm)
	var pad := player.seat.pad()
	h._text(Vector2(box.get_center().x, box.end.y - 22 * k), "[%s] Select      [%s] Back" % ["A" if pad else player.seat.glyph("interact"), "B" if pad else "Esc"], 22, UiKit.DIM, 1, h._fm)
