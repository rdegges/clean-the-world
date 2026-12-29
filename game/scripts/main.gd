extends Node
## Owns the current city, the player and the UI layers, and moves between title, play and travel.

var world: CityWorld
var player: Player
var bots: BotManager
var hud: Hud
var tree: SkillTree
var menus: Menus
var state := "title"
var _autosave := 0.0
var _busy := false
var _effects_warmed := false
var _title_t := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(true)
	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	ui.add_child(hud)
	tree = SkillTree.new()
	ui.add_child(tree)
	menus = Menus.new()
	ui.add_child(menus)
	tree.closed.connect(_resume)
	menus.resume.connect(_resume)
	menus.play_new.connect(func():
		_drop_world()   # its cleared trash belongs to the old game
		Game.new_game()
		start("portland"))
	menus.play_continue.connect(func(): start(Game.city))
	menus.travel.connect(start)
	menus.to_title.connect(to_title)
	Controls.pad_lost.connect(_open_screen.bind("pause"))
	menus.apply_video()
	Game.zone_restored.connect(_pad)
	if OS.get_cmdline_user_args().has("--smoke"):
		var t: Node = load("res://scripts/dev/smoke.gd").new()
		t.main = self
		add_child(t)
		return
	if OS.get_cmdline_user_args().has("--dev"):
		var d: Node = load("res://scripts/dev/director.gd").new()
		d.main = self
		add_child(d)
		return
	Game.load_game()
	await to_title()


func _load_city(city: String) -> void:
	_busy = true
	if world:
		store()
		_drop_world()
	await get_tree().process_frame
	Game.city = city
	world = CityWorld.new()
	world.name = "City"
	world.process_mode = PROCESS_MODE_PAUSABLE
	world.add_to_group("city")
	add_child(world)
	await world.setup(city)
	if not _effects_warmed and DisplayServer.get_name() != "headless":
		await _warm_effects()
		_effects_warmed = true
	player = Player.new()
	player.world = world
	world.player = player
	world.add_child(player)
	player.spawn_at(world.def.spawn, deg_to_rad(world.def.spawn_yaw))
	bots = BotManager.new()
	bots.world = world
	bots.player = player
	world.add_child(bots)
	for i in world.def.zones.size():
		if Game.city_state(city).restored[i]:
			world.add_pad(i)
	_busy = false


# Submit actual first-use draw variants once before handing over to the player.
# Temporary nodes keep the effect pools, damage events and salvage state untouched.
func _warm_effects() -> void:
	var cover := ColorRect.new()
	cover.color = Color.BLACK
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.get_parent().add_child(cover)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 200, 0)
	cam.far = 10.0
	world.add_child(cam)
	cam.make_current()
	world.fx.warm_effects(cam)
	world.shards.warm_effects(cam)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	cam.free()
	cover.free()


func _pad(city: String, z: int) -> void:
	if world and world.key == city:
		world.add_pad(z)


func to_title() -> void:
	if state == "play":
		store()
	menus.close_all()
	hud._fade = 1
	await _load_city(Game.city)
	state = "title"
	get_tree().paused = false
	player.input_locked = true
	player.cam.override = true
	hud.visible = false
	player.rig.set_first_person(false)
	menus.open("title")
	Controls.show_cursor()
	Sfx.music_single("title")
	Sfx.ambience({world.def.ambience_ruin[0]: .5})


func start(city: String) -> void:
	if _busy:
		return
	menus.close_all()
	hud.visible = true
	hud.player = null
	hud._fade = 1
	hud._fade_goal = 1
	get_tree().paused = false
	await get_tree().create_timer(.1).timeout
	await _load_city(city)
	state = "play"
	hud.bind(world, player)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Sfx.set_mood(world.heal)
	Sfx.music_city(city)
	var d: Dictionary = Data.CITIES[city]
	hud.card(d.title, d.place.to_upper(), "", UiKit.AMBER)
	Game.save()


func _resume() -> void:
	if state != "play":
		return
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(e: InputEvent) -> void:
	for a in ["pause", "upgrades", "map"]:
		if e.is_action_pressed(a) and _open_screen(a):
			get_viewport().set_input_as_handled()
			return


func _open_screen(screen: String) -> bool:
	if state != "play" or _busy or tree.visible or menus.is_open() or player == null or player.dead:
		return false
	get_tree().paused = true
	Controls.show_cursor()
	if screen == "upgrades":
		tree.open()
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
	var here := world.heal_at(player.position.x, player.position.z)
	Sfx.set_mood(h)
	var beds := {}
	for n in world.def.ambience_ruin:
		beds[n] = .55 * (1.0 - smoothstep(.3, .9, h))
	for n in world.def.ambience_heal:
		beds[n] = .5 * smoothstep(.35, .85, maxf(h, here * .8))
	Sfx.ambience(beds)
	if not get_tree().paused:
		_autosave += dt
		if _autosave > 45:
			_autosave = 0
			store()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and state == "play":
		store()


## Write progress to disk. Does nothing while a city is still loading.
func store() -> void:
	if world and is_instance_valid(world.trash) and world.trash.ready_:
		world.trash.store()
		world.bundles.store()
		Game.save()


func _drop_world() -> void:
	if world:
		world.queue_free()
	world = null
	player = null
	hud.player = null
