class_name UpgradeShow
extends Control
## The popup beside the upgrade web: the robot as it was turns once on a stand, then the rebuilt one takes its place,
## with the new parts lit up. It never takes input away from the web, so the next rank can be bought at any time.

const TURN := TAU / 4.5       ## rad/s, a slow circle
const BEFORE := 4.5           ## seconds: one full turn
const AFTER := 9.0            ## two more, then the popup leaves
const CHAIN := 1.2            ## ranks bought this quickly one after the other count as one rebuild
const BOTS := {"picker": "pickers", "breaker": "breakers", "hauler": "haulers", "sower": "sowers"}
const SHOWN_ON := {"s_pick": ["picker"], "s_break": ["breaker"], "s_haul": ["hauler"], "s_sow": ["sower"], "s_hive": ["picker", "breaker"],
	"s_solar": ["picker"], "s_bin": ["picker", "hauler"], "s_power": ["breaker"]}
const SQUADS := ["s_pick", "s_break", "s_haul", "s_sow", "s_hive"]   ## upgrades that add bots

var preview := false
var id := ""
var swapped := false          ## the upgraded form is on the stand
var new_parts := 0            ## how many meshes the last upgrade added or changed
var _from := {}
var _t := 0.0
var _since := 99.0
var _fade := 0.0
var _leaving := false
var _before: Node3D
var _after: Node3D
var _center := Vector3.ZERO
var _reach := 1.0
var _focus := 1.0             ## height of the new parts
var _title := ""
var _fresh: Array[MeshInstance3D] = []
var _view: SubViewport
var _table: Node3D
var _disc: MeshInstance3D
var _cam: Camera3D
var _rim: MeshInstance3D
var _flare: OmniLight3D
var _mat: ShaderMaterial
var _mat_new: ShaderMaterial
var _f := UiKit.font("Medium")
var _fb := UiKit.font("Bold")
var _fs := UiKit.spaced("SemiBold", 5)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.show_behind_parent = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(box)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	box.add_child(_view)
	_stage()


## The second player of a split screen sees their own blue HOD-7.
func _paint(second: bool) -> void:
	var look := {"grime": .20, "tex_scale": 1.6, "edge_light": .24, "heal_override": .45}
	if second:
		look.repaint = true
	_mat = Mats.surf("show_2" if second else "show", look)
	_mat_new = Mats.surf("show_new_2" if second else "show_new", look)


func _stage() -> void:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(.062, .068, .078)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(.42, .47, .54)
	sm.sky_horizon_color = Color(.66, .62, .56)
	sm.ground_horizon_color = Color(.24, .22, .20)
	sm.ground_bottom_color = Color(.07, .07, .07)
	sky.sky_material = sm
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ambient_light_energy = 1.5
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = e
	_view.add_child(we)
	for q in [[Vector3(-38, 32, 0), 3.4, Color(1, .92, .80)], [Vector3(-18, -140, 0), 1.6, Color(.55, .75, 1)], [Vector3(-8, -35, 0), .9, Color(.80, .88, 1)]]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = q[0]
		l.light_energy = q[1]
		l.light_color = q[2]
		l.shadow_enabled = q[1] > 2
		l.directional_shadow_max_distance = 30
		_view.add_child(l)
	_flare = OmniLight3D.new()
	_flare.light_energy = 0
	_view.add_child(_flare)
	_table = Node3D.new()
	_view.add_child(_table)
	_disc = MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1
	c.bottom_radius = 1.04
	c.height = .08
	c.radial_segments = 72
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(.10, .105, .115)
	m.metallic = .6
	m.roughness = .48
	c.material = m
	_disc.mesh = c
	_disc.position.y = -.04
	_rim = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = .985
	t.outer_radius = 1.015
	t.rings = 72
	var g := StandardMaterial3D.new()
	g.emission_enabled = true
	g.emission_energy_multiplier = 1.6
	t.material = g
	_rim.mesh = t
	_disc.add_child(_rim)
	_view.add_child(_disc)
	_cam = Camera3D.new()
	_cam.fov = 28
	_view.add_child(_cam)
	_cam.current = true


## Show the next rank without charging the player or playing the purchase sound.
func preview_rank(up: String) -> void:
	hide_now()
	if up.is_empty() or Game.rank(up) >= Data.SKILLS[up][3]:
		return
	var next := Game.skills.duplicate()
	next[up] = Game.rank(up) + 1
	present(up, Game.skills, next, true)
	swapped = true
	_t = BEFORE + .6
	_table.rotation.y = _facing(_fresh)
	_show_form()


func present(up: String, from: Dictionary, to: Dictionary, sample := false) -> void:
	var chain := not preview and visible and not _leaving and up == id and _since < CHAIN
	preview = sample
	if not chain:
		_from = from.duplicate()
	_since = 0
	id = up
	_leaving = false
	visible = true
	_place()
	_paint(get_parent().seat.index == 1 and not Data.SKILLS[id][0] in ["swarm", "fleet"])
	var col: Color = Data.BRANCHES[Data.SKILLS[id][0]].color
	_rim.mesh.material.albedo_color = col
	_rim.mesh.material.emission = col
	_mat_new.set_shader_parameter("flash_color", col.lightened(.25))
	var kinds := _kinds(to)
	var fresh := {id: int(_from.get(id, 0))}
	if not chain:
		_drop(_before)
		_before = _model(kinds, _from, to, {})[0]
	_drop(_after)
	var made := _model(kinds, to, to, fresh)
	_after = made[0]
	_fresh = made[1]
	new_parts = _fresh.size()
	_title = _headline(kinds, to)
	_frame(made[1])
	if chain and swapped:
		_swap()
		return
	swapped = false
	if not chain:
		_t = 0
		# Start so that the new parts come round to the front as the upgraded robot appears.
		_table.rotation.y = _facing(made[1]) - TURN * (BEFORE + .6)
		if _before.get_child_count() == 0:   # nobody stood here
			_t = BEFORE - 1.5
			_table.rotation.y += TURN * _t
	_show_form()


func dismiss() -> void:
	_leaving = true


func _drop(n: Node3D) -> void:
	if n:
		n.queue_free()


## On the side of the screen away from the upgrade that was bought.
func _place() -> void:
	var tree: SkillTree = get_parent()
	if tree._starter:
		size = tree.size * Vector2(.345, .615)
		position = tree.size * Vector2(.605, .21)
		return
	var wide := tree.size.x - 520
	size = Vector2(minf(610, wide * .5 - 70), minf(820, tree.size.y - 220))
	var left := tree.node_goal(id).x > wide * .5 - 4
	position = Vector2(36 if left else wide - size.x - 36, 110)


## HOD-7 is []. Bot upgrades show the kind that changes tier, else each kind that is affected in turn.
func _kinds(to: Dictionary) -> Array:
	if Data.SKILLS[id][0] == "fleet":
		return ["truck"]
	if Data.SKILLS[id][0] != "swarm":
		return []
	if id in SQUADS:
		return SHOWN_ON[id]
	var stat := Game.derive(to)
	var have: Array = SHOWN_ON.get(id, BOTS.keys()).filter(func(k): return stat[BOTS[k]] > 0)
	if have.is_empty():
		return SHOWN_ON.get(id, ["picker"]).slice(0, 1)
	for k in have:
		if Evolution.bot_tier(k, to) > Evolution.bot_tier(k, _from):
			return [k]
	return [have[int(to.get(id, 1)) % have.size()]]


func _headline(kinds: Array, to: Dictionary) -> String:
	if kinds.is_empty():
		var a := Evolution.tiers(_from)
		var b := Evolution.tiers(to)
		for k in b:
			if b[k] > a[k]:
				return "%s rebuilt: %s" % [Data.EVOLVE[k].title, Evolution.mark(b[k])]
	elif kinds[0] != "truck" and not id in SQUADS:
		var b := Evolution.bot_tier(kinds[0], to)
		if b > Evolution.bot_tier(kinds[0], _from):
			return "%s rebuilt: %s" % [Data.BOT_EVOLVE[kinds[0]].title, Evolution.mark(b)]
		return Data.BOT_EVOLVE[kinds[0]].title
	return ""


## Returns [model, its new meshes]. `full` decides how a squad lines up, so that both forms stand on the same spots.
func _model(kinds: Array, ranks: Dictionary, full: Dictionary, fresh: Dictionary) -> Array:
	var root := Node3D.new()
	_table.add_child(root)
	var new_: Array[MeshInstance3D] = []
	if kinds.is_empty():
		var t := Evolution.tiers(ranks)
		root.scale = Vector3.ONE * Evolution.gain(t)
		root.set_meta("size", root.scale.x)
		var parts := RobotParts.build(root, _mat, t.body, t.arms, t.hopper, Evolution.extras(ranks), ranks, fresh, _mat_new, new_)
		parts.Load.scale.y = .45
		for S in [["L", -1.0], ["R", 1.0]]:
			parts["UpperArm" + S[0]].rotation = Vector3(.10, 0, S[1] * (.10 + .02 * t.arms))
			parts["Forearm" + S[0]].rotation.x = .34
			RobotParts.pose_ram(parts["Barrel" + S[0]], parts["Rod" + S[0]], -parts["Hand" + S[0]].position.y)
		return [root, new_]
	if kinds[0] == "truck":
		var m := Mats.model("res://assets/models/robots/truck.glb", _mat)
		root.add_child(m)
		var parts := {}
		for n in m.find_children("*", "Node3D", true, false):
			parts[String(n.name)] = n
		parts.Load.hide()
		return [root, Truck.dress(parts, ranks, _mat, fresh, _mat_new)]
	if not id in SQUADS:
		_bot(root, kinds[0], ranks, Vector3.ZERO, fresh, new_)
		return [root, new_]
	var have := Game.derive(ranks)
	var goal := Game.derive(full)
	var old := Game.derive(_from)
	var line := []            # [kind, on the stand, new]
	for k in kinds:
		for i in int(goal[BOTS[k]]):
			line.append([k, i < int(have[BOTS[k]]), not fresh.is_empty() and i >= int(old[BOTS[k]])])
	var step := 0.0
	for k in kinds:
		step = maxf(step, [1.15, 1.35, 1.60, 1.95][Evolution.bot_tier(k, full)] * {"picker": 1.0, "breaker": 1.45, "hauler": 1.6, "sower": 1.35}[k])
	var cols := ceili(sqrt(line.size()))
	var rows := ceili(float(line.size()) / cols)
	for i in line.size():
		if line[i][1]:
			var in_row := mini(cols, line.size() - (i / cols) * cols)
			var at := Vector3((i % cols) - (in_row - 1) * .5, 0, (i / cols) - (rows - 1) * .5) * step
			_bot(root, line[i][0], ranks, at, {"all": 0} if line[i][2] else {}, new_)
	return [root, new_]


func _bot(root: Node3D, kind: String, ranks: Dictionary, at: Vector3, fresh: Dictionary, new_: Array[MeshInstance3D]) -> void:
	var t := Evolution.bot_tier(kind, ranks)
	var all := fresh.has("all")
	var mat := _mat_new if all else _mat
	var m := Mats.model("res://assets/models/robots/%s_%d.glb" % [kind, t], mat)
	m.position = at + Vector3(0, .95 + .22 * t if kind == "hauler" else 0.0, 0)
	root.add_child(m)
	var parts := {}
	for n in m.find_children("*", "MeshInstance3D", true, false):
		parts[String(n.name)] = n
		if all:
			new_.append(n)
	new_.append_array(Fittings.mount("fit_%s_%d" % [kind, t], parts, ranks, mat, fresh, _mat_new))


## Camera distance that holds both forms, so that growth is visible.
func _frame(new_: Array[MeshInstance3D]) -> void:
	var b := _bounds(_after)
	if _before.get_child_count():
		b = b.merge(_bounds(_before))
	var r := maxf(Vector2(b.position.x, b.position.z).length(), Vector2(b.end.x, b.end.z).length())
	_disc.scale = Vector3.ONE * maxf(.6, r * 1.04)
	_center = Vector3(0, b.end.y * .5, 0)
	var half := tan(deg_to_rad(_cam.fov * .5))
	var tall := (size.y - 190) / size.y      # between the title and the caption
	_reach = maxf(b.end.y * .5 / (half * tall) + r * .4, r / (half * size.x / size.y)) * 1.08
	_focus = _center.y
	if new_.size():
		_focus = 0.0
		for m in new_:
			_focus += (_xf(m) * m.get_aabb().get_center()).y / new_.size()


func _facing(new_: Array[MeshInstance3D]) -> float:
	var c := Vector3.ZERO
	for m in new_:
		c += _xf(m) * m.get_aabb().get_center()
	c /= maxi(1, new_.size())
	# Parts that sit all round, or on both arms, are best seen from the front, which is -Z.
	return (PI if Vector2(c.x, c.z).length() < .12 else -atan2(c.x, c.z)) + .35


## Transform on the stand, whatever way it is turned now.
func _xf(n: Node3D) -> Transform3D:
	return _table.global_transform.affine_inverse() * n.global_transform


func _bounds(root: Node3D) -> AABB:
	var b := AABB()
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var q: AABB = _xf(m) * m.get_aabb()
		if q.size.length() > .001:
			b = q if b.size == Vector3.ZERO else b.merge(q)
	return b


func _show_form() -> void:
	_before.visible = not swapped
	_after.visible = swapped


func _swap() -> void:
	swapped = true
	_t = BEFORE
	_show_form()
	Sfx.play("bot_build", -9)


func _process(dt: float) -> void:
	if not visible:
		return
	_since += dt
	_fade = move_toward(_fade, 0.0 if _leaving else 1.0, dt * 5)
	if _fade <= 0:
		hide_now()
		return
	modulate.a = _fade
	_t += dt
	if not swapped and _t >= BEFORE:
		_swap()
	if not preview and _t > BEFORE + AFTER:
		_leaving = true
	var u := _t - BEFORE
	var close := 0.0
	if swapped:
		# Springs to its new size, and the new parts glow until they have been seen.
		var x := minf(1, u / .8)
		_after.scale = Vector3.ONE * _after.get_meta("size", 1.0) * (1.0 - exp(-5.0 * x) * cos(x * 13.0) * .16 * (1.0 - x))
		_mat.set_shader_parameter("flash", .55 * exp(-u * 5.0))
		_mat_new.set_shader_parameter("flash", (.25 if id in SQUADS else 1.0) * (1.5 * exp(-u * 3.0) + (.70 + .45 * sin(u * 6.0)) * (1.0 - smoothstep(3.0, 4.5, u))))
		_flare.light_energy = 7.0 * exp(-u * 4.0)
		close = smoothstep(.3, 1.2, u) * (1.0 - smoothstep(3.6, 4.8, u))
	else:
		_mat.set_shader_parameter("flash", 0.0)
		_flare.light_energy = 0
	if preview:
		close *= .15   # keep the whole model in the smaller preview
	_table.rotation.y += TURN * dt * (.35 if preview else 1.0 - .65 * close)      # lingers on the new parts
	var c := _center.lerp(Vector3(0, _focus, 0), close * .75)
	var d := _reach * (1.0 - .32 * close)
	_flare.position = _center + Vector3(0, 0, _reach * .35)
	_flare.omni_range = _reach
	_cam.position = c + Vector3(0, .24, 1).normalized() * d
	_cam.look_at(c - Vector3(0, .02 * _reach, 0))
	queue_redraw()


func hide_now() -> void:
	preview = false
	visible = false
	_fade = 0
	_since = 99
	_leaving = false
	_drop(_before)
	_drop(_after)
	_before = null
	_after = null
	_fresh = []


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		dismiss()


func _draw() -> void:
	var s: Array = Data.SKILLS[id]
	var col: Color = Data.BRANCHES[s[0]].color
	var w := size.x
	var hot := col.lightened(.25)
	if preview:
		draw_rect(Rect2(Vector2.ZERO, size), Color(col, .75), false, 2)
		draw_string(_fs, Vector2(26, 50), "PREVIEW", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, hot)
		draw_string(_fb, Vector2(26, size.y - 30), "%s   •   Rank %d" % [s[1], Game.rank(id) + 1], HORIZONTAL_ALIGNMENT_LEFT, w - 52, 30, UiKit.TEXT)
		return
	draw_rect(Rect2(0, 0, w, 78), Color(.055, .056, .058, .92))
	draw_rect(Rect2(0, size.y - 112, w, 112), Color(.055, .056, .058, .92))
	draw_rect(Rect2(Vector2.ZERO, size), Color(col, .75), false, 2)
	if swapped:
		var k := exp(-(_t - BEFORE) * 3.5)
		draw_rect(Rect2(Vector2.ZERO, size), Color(hot, .35 * k))
		draw_rect(Rect2(0, 0, w, 78), Color(col, .25 + .4 * k))
	draw_string(_fs, Vector2(26, 52), "UPGRADED" if swapped else "BEFORE", HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color.WHITE if swapped else UiKit.DIM)
	draw_string(_f, Vector2(0, 49), "[%s] Close" % ("B" if get_parent().seat.pad() else "Esc"), HORIZONTAL_ALIGNMENT_RIGHT, w - 24, 22, UiKit.DIM)
	if swapped and not id in SQUADS:
		_point_out(hot)
	# the turn that is left
	var part := clampf(_t / BEFORE, 0, 1) if not swapped else 1.0 - clampf((_t - BEFORE) / AFTER, 0, 1)
	draw_rect(Rect2(0, 76, w * part, 3), hot)
	var r0 := int(_from.get(id, 0))
	var r := r0 if not swapped else Game.rank(id)
	draw_string(_fb, Vector2(26, size.y - 62), s[1], HORIZONTAL_ALIGNMENT_LEFT, w - 180, 34, UiKit.TEXT)
	var rank_ := "Rank %d" % r if s[3] > 1 else ("Installed" if r > 0 else "Not installed")
	draw_string(_f, Vector2(0, size.y - 62), rank_, HORIZONTAL_ALIGNMENT_RIGHT, w - 26, 28, hot if swapped else UiKit.DIM)
	draw_string(_f, Vector2(26, size.y - 26), _title if swapped and _title != "" else s[2], HORIZONTAL_ALIGNMENT_LEFT, w - 52, 23, hot if swapped and _title != "" else UiKit.DIM)


## Rings that close in on the new parts, for the ones that are small.
func _point_out(col: Color) -> void:
	var u := _t - BEFORE
	var a := smoothstep(.5, .8, u) * (1.0 - smoothstep(3.4, 4.2, u))
	if a <= 0:
		return
	for m in _fresh:
		var box := m.get_aabb()
		var at := _cam.unproject_position(m.global_transform * box.get_center())
		var r := _cam.unproject_position(m.global_transform * box.get_center() + _cam.global_basis.x * box.size.length() * .5 * _after.scale.x).distance_to(at)
		r = clampf(r * 1.15, 22, 110) * (1.0 + 1.4 * (1.0 - smoothstep(.5, 1.0, u)))
		if at.y - r > 82 and at.y + r < size.y - 116 and at.x - r > 4 and at.x + r < size.x - 4:
			for i in 4:
				draw_arc(at, r, u * .8 + i * TAU / 4, u * .8 + i * TAU / 4 + 1.0, 14, Color(col.lightened(.3), a * .9), 3, true)
