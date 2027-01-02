extends Node
## Owns the current city, the player and the UI layers, and moves between title, play and travel.

var world: CityWorld
var player: Player               ## the first player
var players: Array[Player] = []  ## two in split screen
var split: SplitView
var bots: BotManager
var hud: Hud
var hud_2: Hud                   ## split screen: of the second player
var tree: SkillTree
var menus: Menus
var loading: LoadScreen
var state := "title"
var _autosave := 0.0
var _busy := false
var _pad_gone := false           ## a controller went away during loading
var _effects_warmed := false
var _title_t := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	get_window().close_requested.connect(Game.quit_game)
	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	ui.add_child(hud)
	tree = SkillTree.new()
	ui.add_child(tree)
	menus = Menus.new()
	ui.add_child(menus)
	loading = LoadScreen.new()
	ui.add_child(loading)
	tree.closed.connect(func():
		for h in _huds():
			h._goal_line.seen()
		_resume()
		if Controls.seat_lost():      # a controller went away while the upgrades were open
			_open_screen("pause"))
	menus.resume.connect(_resume)
	menus.play_new.connect(func():
		_drop_world()   # its cleared trash belongs to the old game
		Game.new_game()
		start("portland", 1, true))
	menus.play_continue.connect(func(): start(Game.city, Game.shift))
	menus.play_coop.connect(func(devices: Array[int]):
		Controls.seat_players(devices)
		if not Game.has_save:
			_drop_world()
			Game.new_game()
		start(Game.city, Game.shift))
	menus.travel.connect(func(city: String, shift: int):
		if not _busy:
			world.pack_up()
			start(city, shift))
	menus.to_title.connect(to_title)
	Controls.pad_lost.connect(func(_id):
		_pad_gone = _busy
		_open_screen("pause"))
	menus.apply_video()
	Game.zone_restored.connect(_pad)
	Game.zone_restored.connect(_fly_over)
	if OS.get_cmdline_user_args().has("--smoke"):
		var t: Node = load("res://scripts/dev/smoke.gd").new()
		t.main = self
		add_child(t)
		return
	if OS.get_cmdline_user_args().has("--city-test"):
		var m: Node = load("res://scripts/dev/metro_test.gd").new()
		m.main = self
		add_child(m)
		return
	if OS.get_cmdline_user_args().has("--stream"):
		var g: Node = load("res://scripts/dev/stream_run.gd").new()
		g.main = self
		add_child(g)
		return
	if OS.get_cmdline_user_args().has("--dev"):
		var d: Node = load("res://scripts/dev/director.gd").new()
		d.main = self
		add_child(d)
		return
	Game.load_game()
	await to_title()


func _load_city(city: String, shift := 1) -> void:
	store()
	_busy = true
	loading.open(city, shift)
	_drop_world()
	await get_tree().process_frame
	Game.enter(city, shift)
	world = MetroWorld.new() if city == "portland" and not Game.classic else CityWorld.new()
	world.name = "City"
	world.process_mode = PROCESS_MODE_PAUSABLE
	world.add_to_group("city")
	world.progress.connect(loading.advance)
	world.compound_asked.connect(func(): _open_screen("compound"))
	world.machine_bought.connect(_watch_arrival)
	add_child(world)
	await world.setup(city)
	menus.world = world
	if not _effects_warmed and DisplayServer.get_name() != "headless":
		await _warm_effects()
		_effects_warmed = true
	for i in world.def.zones.size():
		if Game.city_state(city).restored[i]:
			world.add_pad(i)
	bots = BotManager.new()
	bots.world = world
	world.add_child(bots)
	_add_players()
	if OS.get_cmdline_user_args().has("--contacts"):
		world.add_child(ContactOverlay.new())
	_busy = false


## Puts new robots at the start of the loaded city: one, or two in split screen.
func _add_players() -> void:
	for p in players:
		p.queue_free()
	players.clear()
	world.players.clear()
	if not Controls.seats.is_empty():
		split = SplitView.new()
		hud.get_parent().add_child(split)
		hud.get_parent().move_child(split, 0)
	var yaw := deg_to_rad(world.def.spawn_yaw)
	for i in maxi(1, Controls.seats.size()):
		var p := Player.new()
		p.world = world
		if split:
			p.seat = Seat.new(i)
			p.view = split.views[i]
		players.append(p)
		world.players.append(p)
		if i == 0:
			player = p
			world.player = p
		world.add_child(p)
		p.spawn_at(world.def.spawn + Basis(Vector3.UP, yaw) * Vector3(i * 1.8, 0, 0), yaw)
	bots.player = player
	Game.recompute()  # Reapply shared fleet bonuses when seats change.


# Submit actual first-use draw variants once before handing over to the player.
# Temporary nodes keep the effect pools, damage events and salvage state untouched.
# The loading screen covers this.
func _warm_effects() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0, 200, 0)
	cam.far = 10.0
	world.add_child(cam)
	cam.make_current()
	world.fx.warm_effects(cam)
	world.shards.warm_effects(cam)
	world.trash.weak.warm(cam)
	BotManager.warm(cam)
	Thrusters.warm(cam)
	ChargeFx.warm(cam)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	cam.free()


func _pad(city: String, z: int) -> void:
	if world and world.key == city:
		world.add_pad(z)


## The camera flies over a district as it comes back to life. Split screen shows only the card: the other player is busy.
func _fly_over(city: String, z: int) -> void:
	if state != "play" or _busy or world == null or world.key != city or players.size() != 1 or player.dead or player.flight:
		return
	var shot: Array = world.def.zones[z].get("shot", [])
	if shot.is_empty():
		return
	var lift := world.trash.lift_over(shot[0], shot[1])
	CamFlight.start(player, 6.0, func(u: float) -> Transform3D:
		var at: Vector3 = shot[0].lerp(shot[1], u) + lift
		return Transform3D(Basis.looking_at(shot[2].lerp(shot[3], u) - at), at))


## Back to play, where the new machine is put together. The camera goes to look at it, and any button skips that. In split screen it stays
## with the players: the other one is busy.
func _watch_arrival(id: String) -> void:
	menus.close_all()
	_resume()
	var plant: Plant = world.sort_belt.plants[id]
	if players.size() != 1 or player.flight:
		plant.arrive()
		return
	plant.arrive(1.0)      # the camera is there by then
	# From the walkway and the side of the Reclaimer, so that the Drop-off machine and the desk are behind it.
	var side := signf(plant.position.x)
	var from := plant.to_global(Vector3(4.6, 2.9, side * 2.8))
	var to := plant.to_global(Vector3(4.0, 2.5, side * 1.6))
	var look := plant.to_global(Vector3(0, 1.5, 0))
	var lift := world.trash.lift_over(from, to)
	var flight := CamFlight.start(player, 1.0 + PlantArrival.BUILD + .9 + CamFlight.LEG, func(u: float) -> Transform3D:
		var at := from.lerp(to, u) + lift
		return Transform3D(Basis.looking_at(look - at), at))
	flight.returning.connect(plant.settle)


func to_title() -> void:
	if state == "play":
		leave()
	Game.diary.stop()
	menus.close_all()
	Controls.seat_players([])
	_share_screen()
	hud._fade = 1
	await _load_city(Game.city, Game.shift)
	state = "title"
	get_tree().paused = false
	player.input_locked = true
	player.cam.override = true
	hud.visible = false
	player.rig.set_first_person(false)
	Controls.show_cursor()
	Sfx.music_single("title")
	Sfx.ambience({world.def.ambience_ruin[0]: .5})
	loading.close()
	await loading.lifted      # no button works before it can be seen
	menus.open("title")


## fresh: a new game for one player, which begins with the city's opening.
func start(city: String, shift := 1, fresh := false) -> void:
	if _busy:
		return
	_pad_gone = false
	_busy = true      # no screen may open on the city that is about to go
	menus.close_all()
	_share_screen()
	for h in _huds():
		h.visible = true
		h.player = null
		h.partner = null
		h._fade = 1
		h._fade_goal = 1
	get_tree().paused = false
	if state == "title" and world and world.key == city and Game.shift == shift:
		# The title screen shows the saved city already. Only the robot starts afresh.
		await get_tree().create_timer(.1).timeout
		_add_players()
		_busy = false
	else:
		await _load_city(city, shift)
	state = "play"
	for i in players.size():
		_huds()[i].bind(world, players[i])
	if world is MetroWorld:
		await resume_shift()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Sfx.set_mood(world.heal)
	Sfx.music_city(city)
	var d: Dictionary = Data.CITIES[city]
	var idle := Game.shift_open(city) > 0 and not Game.shift_begun(city)      # all is restored and nothing else was begun
	var gain := Game.away_gain
	Game.away_gain = 0
	var card := func():
		for h in _huds():
			if gain > 0:
				h.welcome(gain)
				if not idle:      # one card is enough, unless the other says where to go
					continue
			h.card(Game.city_title(), d.place.to_upper(), "Nothing is left to clean here. The world map has another shift for you." if idle else "", UiKit.AMBER)
	store()
	if loading.visible:
		loading.close()
	if fresh and not world.def.opening.is_empty():
		Opening.start(player, card)
	else:
		card.call()
	if _pad_gone:
		_open_screen("pause")


## Restore riders only once the real seats exist, never on the title screen.
func resume_shift() -> void:
	var t := world.truck
	var seats := t.pending_seats
	if players.size() == 1 and not seats.is_empty():
		seats = [0]
	var at := Vector3.INF
	if t.own and not seats.is_empty():
		at = t.position
	else:
		for post: DistrictOutpost in world.outposts.values():
			if post.is_start() and post.complete():
				at = post.position
	if at == Vector3.INF:
		return
	_busy = true
	for i in players.size():
		players[i].input_locked = true
		players[i].spawn_at(at + Vector3.RIGHT * (i * 1.8 - .9), 0)
	await world.arrive(player, player.position)
	for i in players.size():
		players[i].input_locked = false
		if not seats.is_empty():
			players[i].spawn_at(t.beside(players[i]), t.yaw)
	t.pending_seats = []
	for slot in seats:
		if t.own and int(slot) in range(players.size()) and not players[int(slot)].truck:
			t.enter(players[int(slot)])
	_busy = false


func _resume() -> void:
	if state != "play":
		return
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(e: InputEvent) -> void:
	for a in ["pause", "upgrades", "map"]:
		if e.is_action_pressed(a) and _open_screen(a, Controls.seat_of(e, a)):
			get_viewport().set_input_as_handled()
			return


func _open_screen(screen: String, by := -1) -> bool:
	if state != "play" or _busy or tree.visible or menus.is_open() or player == null or players.all(func(p): return p.dead):
		return false
	get_tree().paused = true
	Controls.show_cursor()
	if screen == "upgrades":
		tree.open(players[by].seat if by >= 0 else player.seat, players[by] if by >= 0 else player)
	else:
		menus.open(screen, true)
	return true


func _process(dt: float) -> void:
	if world == null or player == null or _busy:
		return
	if state == "title":
		# Slow orbit around the robot where it stands.
		_title_t += dt * .05
		var c := player.position + Vector3(0, 1.5, 0)
		var a := deg_to_rad(world.def.spawn_yaw) + .55 + sin(_title_t) * .35
		var cam := player.cam.cam
		cam.global_position = c + Vector3(sin(a) * -5.2, .25 + sin(_title_t * .7) * .25, cos(a) * -5.2)
		cam.look_at(c + Vector3(0, .35, 0) + cam.global_basis.x * -2.1)
		cam.fov = 50
		return
	var h := world.heal
	var here := 0.0
	for p in players:
		here = maxf(here, world.heal_at(p.position.x, p.position.z))
	Sfx.set_mood(h)
	var beds := {}
	for n in world.def.ambience_ruin:
		beds[n] = .55 * (1.0 - smoothstep(.3, .9, h))
	for n in world.def.ambience_heal:
		beds[n] = .5 * smoothstep(.35, .85, maxf(h, here * .8))
	Sfx.ambience(beds)
	if not get_tree().paused:
		for p in players:
			p.tick_uptime(dt)
		_autosave += dt
		if _autosave > 45:
			_autosave = 0
			store(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and state == "play":
		leave()
		Game.diary.stop()


## The robots go for good. As when they travel, the press pays what it holds and their load stays behind in the city.
func leave() -> void:
	if world and is_instance_valid(world.trash) and world.trash.ready_:
		world.pack_up()
		store()


## Write progress to disk. Does nothing while a city is still loading. `leaving`: running streaks are paid out first.
func store(leaving := true) -> void:
	if world and is_instance_valid(world.trash) and world.trash.ready_:
		if leaving:
			for p in players:
				p.streak.finish()
		world.trash.store()
		world.store_scrap()
		Game.save()


func _drop_world() -> void:
	if world:
		world.queue_free()
	if split:
		split.queue_free()
	world = null
	split = null
	player = null
	players.clear()
	for h in _huds():
		h.player = null
		h.partner = null


func _huds() -> Array[Hud]:
	var out: Array[Hud] = [hud]
	if hud_2:
		out.append(hud_2)
	return out


## One overlay for each player, on their half of the screen.
func _share_screen() -> void:
	var two := Controls.seats.size() > 1
	if two and hud_2 == null:
		hud_2 = Hud.new()
		hud.add_sibling(hud_2)
		hud_2.anchor_left = .5
		hud_2.offset_left = 0
	elif not two and hud_2:
		hud_2.queue_free()
		hud_2 = null
	hud.anchor_right = .5 if two else 1.0
	hud.offset_right = 0
	for h in _huds():
		h.clip_contents = two      # a name label must not reach into the other half
