class_name MetroMap
extends CityMap
## The map of the streamed city. It opens around the player, and zooms out to all of Portland. The stick or the mouse moves it.

const SPANS: Array[float] = [1500.0, 4200.0, 12800.0]      ## metres from top to bottom at each step

var step := 0
var _span := 1500.0
var _mid := Vector2.ZERO
var _shape := 1.2
var _mat: ShaderMaterial


func _init(w: CityWorld, height: float) -> void:
	super(w, height)
	_shape = CityStream.EXTENT.size.x / CityStream.EXTENT.size.y
	custom_minimum_size = Vector2(height * _shape, height)
	mouse_filter = MOUSE_FILTER_STOP
	_mid = Vector2(w.player.position.x, w.player.position.z)
	_span = SPANS[0]
	_place()


func _ready() -> void:
	_capsules = _uncovered(world)
	var ground := ColorRect.new()
	ground.show_behind_parent = true
	ground.mouse_filter = MOUSE_FILTER_IGNORE
	ground.set_anchors_preset(PRESET_FULL_RECT)
	_mat = _paint()
	ground.material = _mat
	add_child(ground)


func _paint() -> ShaderMaterial:
	var w := world as MetroWorld
	var s := w.stream
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/metro_map.gdshader")
	var pic := func(data: PackedByteArray, x: int, y: int, form := Image.FORMAT_R8) -> ImageTexture:
		return ImageTexture.create_from_image(Image.create_from_data(x, y, false, form, data))
	m.set_shader_parameter("kinds", pic.call(s.kinds, MetroWorld.WIDE, MetroWorld.DEEP))
	m.set_shader_parameter("heights", pic.call(s.heights.to_byte_array(), MetroWorld.WIDE, MetroWorld.DEEP, Image.FORMAT_RF))
	m.set_shader_parameter("open_ground", pic.call(w._open, MetroWorld.WIDE, MetroWorld.DEEP))
	m.set_shader_parameter("zones", pic.call(s.zones, 464, 400))
	m.set_shader_parameter("hearts", pic.call(s.hearts, 464, 400))
	m.set_shader_parameter("ways", pic.call(s.drawn_map, 1856, 1600))
	var e := CityStream.EXTENT
	m.set_shader_parameter("extent", Vector4(e.position.x, e.position.y, e.size.x, e.size.y))
	m.set_shader_parameter("level", w.water_level)
	var done := PackedFloat32Array()
	done.resize(40)
	for i in w.def.zones.size():
		done[i] = 1.0 if Game.city_state(w.key).restored[i] else 0.0
	m.set_shader_parameter("restored", done)
	m.set_shader_parameter("here", w.zone_at(w.player.position.x, w.player.position.z))
	return m


func zoom(by: int, around := Vector2.INF) -> void:
	var was := step
	step = clampi(step + by, 0, SPANS.size() - 1)
	if step == was:
		return
	if step == SPANS.size() - 1:
		_mid = CityStream.EXTENT.get_center()
	elif by < 0:
		_mid = around if around.is_finite() else (Vector2(world.player.position.x, world.player.position.z) if was == SPANS.size() - 1 else _mid)
	Sfx.play("ui_move", -12)


func _place() -> void:
	var half := Vector2(_span * _shape, _span) * .5
	var e := CityStream.EXTENT
	_mid = _mid.clamp((e.position + half).min(e.get_center()), (e.end - half).max(e.get_center()))
	view = Rect2(_mid - half, half * 2)
	if _mat:
		_mat.set_shader_parameter("view", Vector4(view.position.x, view.position.y, view.size.x, view.size.y))


func _process(dt: float) -> void:
	_span = lerpf(_span, SPANS[step], 1.0 - exp(-12.0 * dt))
	var stick := Vector2.ZERO
	for id in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X), Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y))
		if v.length() > .2:
			stick = v
	_mid += stick * _span * dt * .9
	_place()
	super(dt)


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_RIGHT_SHOULDER:
		zoom(-1)
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_LEFT_SHOULDER:
		zoom(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(-1, view.position + e.position / size * view.size)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1)
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_mid -= e.relative / size * view.size


func _draw() -> void:
	super()
	if step != 0:
		return
	var closest: LocalBloom
	var opening := (world as MetroWorld).opening_site()
	var distance := INF
	for site in (world as MetroWorld).sites:
		var pin := at(site.position.x, site.position.z)
		if not Rect2(Vector2.ZERO, size).has_point(pin):
			continue
		draw_circle(pin, 5, UiKit.LIFE if site.share() >= .5 else UiKit.AMBER)
		if site == opening:
			draw_arc(pin, 9, 0, TAU, 24, UiKit.LIFE, 3, true)
		var d := pin.distance_squared_to(size * .5)
		if d < distance:
			distance = d
			closest = site
	if closest:
		var pin := at(closest.position.x, closest.position.z)
		draw_arc(pin, 12, 0, TAU, 24, UiKit.TEXT, 2, true)
		var line := "%s • %s %d%% • %s" % [world.def.zones[closest.zone].name, closest.title, floori(closest.share() * 100), closest.goal()]
		draw_rect(Rect2(2, size.y - 38, size.x - 4, 36), UiKit.PANEL)
		_text(Vector2(size.x * .5, size.y - 13), line, 18, UiKit.TEXT)


func _name_zone(i: int) -> void:
	var z: Dictionary = world.def.zones[i]
	if _span > 6000 and float(z.radius) < 500 and i != world.zone_at(world.player.position.x, world.player.position.z):
		return
	var c := at(z.pos.x, z.pos.y)
	for stop in world.stops:
		if stop.kind == RoadsideStop.Stop.LANE and stop.job.on and c.distance_to(at(stop.position.x, stop.position.z)) < 90:
			c.y += 60 if c.y < size.y - 110 else -70
	if not Rect2(Vector2.ZERO, size).grow(-10).has_point(c):
		return
	var done: bool = Game.city_state(world.key).restored[i]
	var wide := _span > 6000
	_text(c, z.name, 17 if wide else 25, UiKit.LIFE.lightened(.25) if done else UiKit.TEXT)
	var p := world.trash.zone_progress(i)
	if done or wide and p <= 0:
		return
	_text(c + Vector2(0, 27), "%s cleared" % percent(p), 15 if wide else 23, UiKit.TEXT)
	if not wide:
		_progress(self, Rect2(c + Vector2(-60, 36), Vector2(120, 6)), p)
