class_name PhotoMode
extends Control
## A screen of the pause menu: a free camera around the robot while the city stands still, and a button that saves what it sees.
## It has a camera of its own, so the player's view is untouched behind it. For one player only.

const RANGE := 30.0           ## metres that the camera can go from the robot
const SPEED := 7.0
const GAP := .3               ## metres that the lens keeps from walls and ground
const FOV := Vector2(12, 100)
const ROLL := PI / 2
const TOLD := 7.0             ## seconds that the place of a saved photo stays on the screen
const SETTLE := 8             ## frames for the sharper picture to become steady

static var folder := ""       ## where to save. Empty = the Pictures folder of this computer

var world: CityWorld
var player: Player
var cam := Camera3D.new()
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var fov := 60.0
var saved := ""               ## the last photo
var _start := []
var _previous := []
var _vel := Vector3.ZERO
var _look := Vector2.ZERO
var _ray := PhysicsRayQueryParameters3D.new()
var _was_fp := false
var _numbers: Array[Label3D] = []
var _scale := 0.0             ## the player's own render scale while a photo is taken, else 0
var _job := -1                ## the task that writes the file: it takes seconds in 4K
var _told := 0.0
var _help: Label
var _strip: PanelContainer
var _note: Label
var _flash: ColorRect


func _init(w: CityWorld) -> void:
	world = w
	player = w.player


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay()
	Controls.device_changed.connect(_prompts)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().set_group("hud", "visible", false)
	for l in world.fx._numbers + world.fx.wrecks.labels():      # they would hang in the air
		if l.visible:
			l.hide()
			_numbers.append(l)
	_was_fp = player.rig.fp
	if _was_fp:
		player.rig.show_body(true)
	_ray.collision_mask = 1
	var eye := player.cam.cam
	cam.near = eye.near
	cam.far = eye.far
	cam.cull_mask &= ~player.cam.hands.layer
	world.add_child(cam)
	yaw = player.cam.yaw
	pitch = player.cam.pitch
	fov = Game.settings.fov
	cam.position = eye.global_position
	if _was_fp or player.flight:      # start behind the robot, not in its head or where a camera flight was
		cam.position = player.chest() + Vector3(0, .5, 0) * player.rig.size
		var back := Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, .1, .46) * player.rig.size
		for i in 10:
			_go(back)
	for stop in world.stops:
		if stop.kind == RoadsideStop.Stop.CAMERA and stop.job.on and player.position.distance_to(stop.position) < 8:
			cam.position = _near(stop.position + Vector3(22, 6.22, 4))
			yaw = deg_to_rad(-122)
			pitch = deg_to_rad(-13)
			fov = 68
	cam.make_current()
	_start = _view()
	_aim()


func _exit_tree() -> void:
	if _job >= 0:      # never lose a photo
		WorkerThreadPool.wait_for_task_completion(_job)
	if _scale > 0:
		get_viewport().scaling_3d_scale = _scale
	Controls.show_cursor()
	get_tree().set_group("hud", "visible", true)
	if not is_instance_valid(cam) or not cam.is_inside_tree():      # the game is closing
		return
	for l in _numbers:
		l.show()
	if _was_fp:
		player.rig.show_body(false)
	player.cam.cam.make_current()
	_uncover(player.cam.cam)
	cam.queue_free()


## Taking or writing a photo.
func busy() -> bool:
	return _scale > 0 or _job >= 0


func _input(e: InputEvent) -> void:
	if _scale > 0 or (_job >= 0 and (e.is_action("ui_cancel") or e.is_action("pause"))):      # stay to say where the photo is
		get_viewport().set_input_as_handled()
		return
	if e is InputEventMouseMotion:
		_turn(e.relative * .0022 * Game.settings.mouse_sens)
	elif e is InputEventMouseButton and (e.is_action_pressed("zoom_in") or e.is_action_pressed("zoom_out")):      # one notch of the wheel
		_zoom(-.09 if e.is_action("zoom_in") else .09)
	elif e.is_action_pressed("photo_take") and not e.is_echo():
		take()
	elif e.is_action_pressed("photo_reset"):
		_previous.clear()
		_restore(_start)
		_prompts(Controls.pad)
	elif e.is_action_pressed("view") and not e.is_echo():
		if _previous.is_empty():
			_previous = _view()
			_city_view()
		else:
			_restore(_previous)
			_previous.clear()
		_prompts(Controls.pad)
	elif e.is_action_pressed("photo_help") and not e.is_echo():
		_strip.visible = not _strip.visible
	else:
		return
	get_viewport().set_input_as_handled()


func _view() -> Array:
	return [cam.position, yaw, pitch, fov, roll]


func _restore(view: Array) -> void:
	cam.position = view[0]
	yaw = view[1]
	pitch = view[2]
	fov = view[3]
	roll = view[4]
	_vel = Vector3.ZERO
	_look = Vector2.ZERO
	_aim()


## Look over one shoulder into the city. Try other angles if a wall blocks the view.
func _city_view() -> void:
	var mid := player.chest()
	var best := mid
	for angle in [0, 45, -45, 90, -90, 180]:
		var back := Vector3(-2.6, 3.1, 7.5).rotated(Vector3.UP, yaw + deg_to_rad(angle))
		var eye := _near(mid + back * player.rig.size)
		_ray.from = mid
		_ray.to = eye + mid.direction_to(eye) * GAP
		var hit := world.get_world_3d().direct_space_state.intersect_ray(_ray)
		if hit.is_empty():
			best = eye
			break
		var clear := mid.move_toward(eye, maxf(0, mid.distance_to(hit.position) - GAP))
		if clear.distance_to(mid) > best.distance_to(mid) and _near(clear).is_equal_approx(clear):
			best = clear
	if best.distance_to(mid) < player.rig.size:
		_previous.clear()
		return
	# Leave space above and beside the robot for the skyline.
	var offset := best - mid
	var heading := atan2(offset.x, offset.z) - .24
	var tilt := -atan2(offset.y, Vector2(offset.x, offset.z).length()) + .14
	_restore([best, heading, tilt, 57.0, 0.0])


func _process(dt: float) -> void:
	_told -= dt
	_note.modulate.a = clampf(_told, 0, 1)
	_flash.color.a = move_toward(_flash.color.a, 0, dt * 2.5)
	if _scale > 0:      # hold still for the photo
		return
	var l := player.seat.look()
	_look = _look.lerp(l * l.length(), 1.0 - exp(-14.0 * dt))      # the curve of CamRig
	_turn(Vector2(_look.x * 3.0, _look.y * 2.0) * Game.settings.pad_sens * dt)
	_zoom(Input.get_axis("zoom_in", "zoom_out") * dt * .9)
	var tilt := Input.get_axis("photo_roll_right", "photo_roll_left")
	roll = clampf(roll + tilt * .8 * dt, -ROLL, ROLL)
	if tilt == 0 and absf(roll) < .035:      # a nearly level horizon wants to be level
		roll = move_toward(roll, 0, dt * .1)
	var m := player.seat.move()
	var want := Basis(Vector3.UP, yaw) * Vector3(m.x, 0, m.y) + Vector3.UP * Input.get_axis("photo_down", "photo_up")
	_vel = _vel.lerp(want.limit_length() * SPEED, 1.0 - exp(-7.0 * dt))
	_go(_vel * dt)
	_aim()


func _turn(by: Vector2) -> void:
	by *= tan(deg_to_rad(cam.fov) * .5) / tan(deg_to_rad(36))      # finer when zoomed in
	yaw = wrapf(yaw - by.x, -PI, PI)
	pitch = clampf(pitch - by.y * (-1.0 if Game.settings.invert_y else 1.0), -1.5, 1.5)


func _zoom(by: float) -> void:
	fov = clampf(fov * exp(by), FOV.x, FOV.y)


## Moves the camera, but slides along walls and stays near the robot and above the ground, the piles and the water.
func _go(step: Vector3) -> void:
	for k in 4:
		step = _near(cam.position + step) - cam.position      # first, so that no wall is crossed on the way back into range
		if step.length() < .0001:
			return
		_ray.from = cam.position
		_ray.to = _ray.from + step + step.normalized() * GAP
		var hit := world.get_world_3d().direct_space_state.intersect_ray(_ray)
		if hit.is_empty():
			cam.position += step
			return
		step = step.slide(hit.normal)


func _near(at: Vector3) -> Vector3:
	var mid := player.chest()
	at = mid + (at - mid).limit_length(RANGE)
	at.y = maxf(at.y, maxf(world.trash.floor_height(at.x, at.z), world.water_level) + GAP)
	return at


func _aim() -> void:
	cam.basis = Basis.from_euler(Vector3(pitch, yaw, roll))
	cam.fov = fov
	_uncover(cam)


## The city is paused, so nobody else brings back the trash that the player's own camera could not see.
func _uncover(c: Camera3D) -> void:
	world.trash.veil(c.global_position, c.global_position, .15)
	world.trash._cull_groups()


# ---- photo --------------------------------------------------------------------
func take() -> void:
	if busy():
		return
	var vp := get_viewport()
	_scale = vp.scaling_3d_scale
	hide()
	Sfx.play("view_toggle", -4, 1.5)
	vp.scaling_3d_scale = maxf(1.0, _scale)      # at full sharpness, also with Graphics on Low
	for i in SETTLE:
		await get_tree().process_frame      # not frame_post_draw: a minimized window draws nothing, and this would never end
	var im: Image = vp.get_texture().get_image() if DisplayServer.get_name() != "headless" else null
	vp.scaling_3d_scale = _scale
	_scale = 0.0
	show()
	_flash.color.a = .5
	_note.text = "Saving"
	_told = INF
	var out: Array[String] = [""]
	var city := world.key
	_job = WorkerThreadPool.add_task(func(): out[0] = keep(im, city))
	while not WorkerThreadPool.is_task_completed(_job):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	saved = out[0]
	_told = TOLD
	if saved == "":
		_note.text = "The photo could not be saved"
		Sfx.play("denied", -10)
	else:
		_note.text = "Saved to " + saved


## Writes a PNG to the first folder that works. Returns its full path, or "".
static func keep(im: Image, city: String) -> String:
	if im == null or im.is_empty():
		return ""
	for dir in _folders():
		if DirAccess.make_dir_recursive_absolute(dir) != OK:
			continue
		var t := Time.get_datetime_dict_from_system()
		var n := "%s %04d-%02d-%02d %02d.%02d.%02d" % [Data.CITIES[city].title.capitalize(), t.year, t.month, t.day, t.hour, t.minute, t.second]
		var path := "%s/%s.png" % [dir, n]
		var k := 2
		while FileAccess.file_exists(path):
			path = "%s/%s (%d).png" % [dir, n, k]
			k += 1
		if im.save_png(path) == OK:
			return ProjectSettings.globalize_path(path)
		DirAccess.remove_absolute(path)      # the disk is full: leave no half photo
	return ""


static func _folders() -> Array[String]:
	if folder != "":
		return [folder]
	var out: Array[String] = []
	var home := OS.get_environment("HOME")
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pics.is_absolute_path() and pics.simplify_path() != home.simplify_path():
		out.append(pics)
	elif home != "":      # a Linux system without xdg-user-dir, or without a Pictures entry
		out.append(home.path_join("Pictures"))
	for i in out.size():
		out[i] = out[i].path_join("Clean the World")
	out.append("user://photos")
	return out


# ---- overlay ------------------------------------------------------------------
func _overlay() -> void:
	var big: float = Game.settings.text_scale
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 36)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.add_theme_constant_override("separation", 14)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	_note = UiKit.label("", int(28 * big))
	_note.add_theme_stylebox_override("normal", UiKit.box(Color(.03, .03, .03, .72), Color.TRANSPARENT, 0, 14))
	_note.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_strip = PanelContainer.new()
	_strip.add_theme_stylebox_override("panel", UiKit.box(Color(.03, .03, .03, .72), Color.TRANSPARENT, 0, 14))
	_strip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_help = UiKit.label("", int(24 * big), UiKit.TEXT, "Medium")
	_strip.add_child(_help)
	for l in [_note, _help]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_note)
	v.add_child(_strip)
	_prompts(Controls.pad)


func _prompts(pad: bool) -> void:
	var g := func(a: String) -> String: return "[%s]" % Controls.glyph(a, pad)
	_help.text = "%s  Take photo     %s  %s     %s  Reset view     %s  Hide help     %s  Back\n" % [g.call("photo_take"), g.call("view"), "City view" if _previous.is_empty() else "Previous view", g.call("photo_reset"), g.call("photo_help"), "[B]" if pad else "[Esc]"] + \
		"%s      %s %s  Down, up      %s  Zoom      %s %s  Roll" % ["[Sticks]  Move, look" if pad else "[W A S D]  Move      [Mouse]  Look",
		g.call("photo_down"), g.call("photo_up"), "[D-LEFT] [D-RIGHT]" if pad else "[Wheel]", g.call("photo_roll_left"), g.call("photo_roll_right")]
