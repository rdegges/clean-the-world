class_name Plant
extends Node3D
## What the machines of the compound share: a status light, a rack with a pool of blocks, and tools to build their models.
## Only for show and without bodies: Compound keeps the books. A machine stands still when the line does, and is hidden until it is built.
## It stands Yard.SIZE times as large as it is built here: all lengths are in its own space.
## Its origin is the middle of its bay (Data.yard), and +x leads away from the belt, to where the robots walk: there it has its rack.
## Each machine extends this with _build() and _work(), and its script has the name of its id.

enum {IDLE, RUNS, FULL}                    ## what the light shows
const ROW := 4                             ## blocks side by side on the rack
const ROWS := .06                          ## metres between two rows of it, and .03 between two blocks
const SLIDE := .9                          ## seconds from the machine to the rack
const FRAME := Color("6a6f70")
const DARK := Color("33383a")
const CALLS := 9                           ## from this many blocks on, the rack glows and has a label
const NEAR := 12.0                         ## the label shows to players this close to the rack
const ACROSS := 1.9                        ## and up to here on the other side of the belt. Beyond, it would hang over the racks there
const LABEL_Y := .55                       ## the label hangs this far above the rack ...
const LABEL_STEP := .65                    ## ... and higher for each bay down the line, so that neighbours do not cover each other

var id := ""
var line: SortBelt
var rack := Vector3.ZERO                   ## middle of the lowest row of blocks
var across := Vector3.RIGHT                ## along a row
var size := Vector3.ONE                    ## of a block
var out := Vector3.ZERO                    ## where a new block comes from
var top := Vector3.ZERO                    ## where the number for the biogas or the Chips rises
var tone := 1.2                            ## pitch of the sound of a new block
var blocks: Array[MeshInstance3D] = []     ## a pool, one for each place on the rack
var state := -1
var arrival: PlantArrival                  ## while its parts drop in and are put together
var _rack_value := 0.0
var _shown := -1                           ## how many blocks the rack was last set to
var _stood := false                        ## it was built when the books were last looked at
var _green := false                        ## the light is green for the first turns, whatever the state
var _light: MeshInstance3D
var _frame: MeshInstance3D                 ## the mesh with the most shapes, all that stands still
var _frame_shapes: Array[Array] = []       ## what it was made of: arguments of _add()
var _shapes: Array[Array] = []             ## since the last _show()
var _glow: MeshInstance3D                  ## the edges of the rack
var _label: Label3D
var _slide := 0.0                          ## seconds until the newest block lies still
var _st: SurfaceTool


func _ready() -> void:
	_start()
	_build()
	_add_beacon()
	_st = null
	_on_state()      # nothing glows yet
	line.world.compound.finished.connect(_on_finished)
	_stood = Game.compound.machines.has(id)      # a machine from the save is just there
	refresh()


func _build() -> void:
	pass


## Moves the parts while a batch runs.
func _work(_dt: float) -> void:
	pass


## Called when a batch begins or ends.
func _on_state() -> void:
	pass


func _on_finished(which: String, gas: float) -> void:
	if which != id or not line.running:
		return
	_slide = SLIDE
	Sfx.play_at("bale_done", to_global(out), -14, tone)
	if line.world.compound.stocked(id):
		Sfx.play_at("rack_full", to_global(rack), -8)
	if gas > 0:
		line.world.fx.number(to_global(top), "+%s W" % Game.fmt(gas), Color(.70, .92, .45))
	if Data.machines[id].get("chips", 0) > 0:
		line.world.fx.chips(to_global(top), int(Data.machines[id].chips))


## Puts the machine together in front of the player, after `wait` seconds. refresh() calls this for every machine that is new in the books.
func arrive(wait := 0.0) -> void:
	_stood = true
	if arrival:
		return
	arrival = PlantArrival.new(self, wait)
	line.add_child(arrival)
	line.running = true
	refresh()


## Ends the show, if it still runs.
func settle() -> void:
	if arrival:
		arrival.finish()


## Shows what the books say.
func refresh() -> void:
	var stands: bool = Game.compound.machines.has(id)
	if stands and not _stood:
		arrive()
	elif not stands and arrival:
		arrival.queue_free()
		arrival = null
	_stood = stands
	visible = stands and (arrival == null or arrival.done)
	if not stands:
		return
	var compound := line.world.compound
	var now := RUNS if Game.compound.machines[id].load > 0 else FULL if compound.stocked(id) else IDLE
	if now != state or _green != (arrival != null):
		_green = arrival != null
		_light.material_override = line.lamp(Compound.OPEN if _green else [Compound.SHUT, Compound.OPEN, Compound.FULL][now])
	if now != state:
		state = now
		_on_state()
	var there := compound.on_rack(id).size()
	if there != _shown:
		if there < _shown:      # a robot took the newest one
			_slide = 0.0
		_shown = there
		for i in blocks.size():
			blocks[i].visible = i < _shown
			blocks[i].position = place(i)
		_call(compound.on_rack(id))


## The fuller the rack, the brighter it glows, from CALLS blocks on.
func _call(there: Array) -> void:
	var places := blocks.size()
	_glow.visible = there.size() >= CALLS
	var full := clampf(float(there.size() - CALLS + 1) / (places - CALLS + 1), 0, 1)
	_glow.material_override.emission_energy_multiplier = 1.8 * full
	_rack_value = there.reduce(func(a, b): return a + b.watts, 0.0)


## Only the cameras of the players it is meant for draw the label.
func _show_label() -> void:
	var layers := 0
	for p in line.world.players:
		if _glow.visible and _is_for(p):
			layers |= CamRig.hands_layer(p.seat.index)
	if layers != 0:
		_label.text = "%d %s, %s W" % [_shown, String(Data.BLOCKS[Data.machines[id].product][1]).to_lower(), Game.fmt(Game.recycling_value(_rack_value))]
	_label.visible = layers != 0
	_label.layers = layers


func _is_for(p: Player) -> bool:
	var at := to_local(p.position)
	return not p.dead and not p.blocks.holding() and at.x > -Yard.BAY_X / Yard.SIZE - ACROSS and Vector2(at.x - rack.x, at.z - rack.z).length() < NEAR


func _process(dt: float) -> void:
	refresh()
	_show_label()
	if not visible or not line.running:
		return
	if state == RUNS or arrival:
		_work(dt)
	var newest := mini(_shown, blocks.size()) - 1
	if _slide > 0 and newest >= 0:
		_slide = maxf(0, _slide - dt)
		blocks[newest].position = place(newest).lerp(out, smoothstep(0, 1, _slide / SLIDE))


## Where block i lies.
func place(i: int) -> Vector3:
	return rack + across * (i % ROW - (ROW - 1) * .5) * (absf(size.dot(across)) + .03) + Vector3.UP * (i / ROW) * (size.y + ROWS)


# ---- models ---------------------------------------------------------------------------
## Adds a shape in the look of the other models: layer as in tools/blender/kit.py, 0 paint, 2 steel, 3 plastic, 4 rubber, 7 brick,
## 11 organic. A code from .5 to .74 glows.
func _add(shape: PrimitiveMesh, at: Transform3D, color: Color, layer := 2, code := .15) -> void:
	_shapes.append([shape, at, color, layer, code])
	var arr := shape.get_mesh_arrays()
	for i in arr[Mesh.ARRAY_INDEX]:
		_st.set_normal((at.basis * arr[Mesh.ARRAY_NORMAL][i]).normalized())
		_st.set_uv(Vector2((layer + .5) / 16.0, code))
		_st.set_color(color)
		_st.add_vertex(at * arr[Mesh.ARRAY_VERTEX][i])


func _box(center: Vector3, extent: Vector3, color: Color, layer := 2, code := .15) -> void:
	_bar(Transform3D(Basis(), center), extent, color, layer, code)


## A box that is turned.
func _bar(at: Transform3D, extent: Vector3, color: Color, layer := 2, code := .15) -> void:
	var box := BoxMesh.new()
	box.size = extent
	_add(box, at, color, layer, code)


## A tube along z, or upright.
func _tube(center: Vector3, radius: float, length: float, color: Color, layer := 2, upright := false, code := .15) -> void:
	_cone(center, radius, radius, length, color, layer, upright, 20, code)


func _cone(center: Vector3, wide: float, narrow: float, length: float, color: Color, layer := 2, upright := true, sides := 20, code := .15) -> void:
	var tube := CylinderMesh.new()
	tube.top_radius = wide
	tube.bottom_radius = narrow
	tube.height = length
	tube.radial_segments = sides
	tube.rings = 1
	_add(tube, Transform3D(Basis() if upright else Basis(Vector3.RIGHT, PI / 2), center), color, layer, code)


func _dome(center: Vector3, radius: float, height: float, color: Color, layer := 0) -> void:
	var dome := SphereMesh.new()
	dome.radius = radius
	dome.height = height
	dome.is_hemisphere = true
	dome.radial_segments = 20
	dome.rings = 6
	_add(dome, Transform3D(Basis(), center), color, layer)


## Puts everything added since the last call on one mesh.
func _show(at := Vector3.ZERO, shadows := true) -> MeshInstance3D:
	_st.index()
	var n := MeshInstance3D.new()
	n.mesh = _st.commit()
	n.material_override = Mats.surf()
	n.position = at
	if not shadows:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	if _shapes.size() > _frame_shapes.size():
		_frame = n
		_frame_shapes = _shapes
	_start()
	return n


## Copies of all the machine is made of, for its arrival: each shape of the frame by itself, what moves in one piece, and last the light,
## which is out.
func parts() -> Array[MeshInstance3D]:
	var out_: Array[MeshInstance3D] = []
	for shape in _frame_shapes:
		_start()
		_add.callv(shape)
		var n := MeshInstance3D.new()
		n.mesh = _st.commit()
		n.material_override = _frame.material_override
		n.transform = _frame.transform
		out_.append(n)
	_st = null
	for n in get_children():
		if n is MeshInstance3D and n.visible and n != _frame and n != _light and not n in blocks:
			out_.append(n.duplicate())
	out_.append(_light.duplicate())
	out_[-1].material_override = line.lamp(Compound.MISSING)
	return out_


func _start() -> void:
	_shapes = []
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


## Height of the ground at a place, a little below it.
func _foot(at: Vector3) -> float:
	var spot := to_global(at)
	return (line.world.height_at(spot.x, spot.z) - to_global(Vector3.ZERO).y) / Yard.SIZE - .3


## Height of the slab of its bay.
func ground() -> float:
	return _foot(Vector3.ZERO) + .36


## A post from the ground up to this point.
func _post(at: Vector3, wide := .1, color := FRAME) -> void:
	var foot := _foot(at)
	_box(Vector3(at.x, (foot + at.y) * .5, at.z), Vector3(wide, at.y - foot, wide), color)


func _lamp(at: Vector3) -> void:
	_tube(Vector3.ZERO, .09, .22, Color.WHITE, 0, true)
	_light = _show(at, false)


## The shape added last becomes the blocks of the rack.
func _pool() -> void:
	blocks.append(_show(Vector3.ZERO, false))
	for i in range(1, int(Data.machines[id].storage)):
		blocks.append(blocks[0].duplicate())
		add_child(blocks[i])


# ---- what the machines have in common -------------------------------------------------------
const RACK_X := 1.05                       ## the racks stand on the outer side, open to the walkway


## The rack in front of the machine, for blocks of this size.
func _add_rack(block := Vector3(.40, .16, .18)) -> void:
	size = block
	across = Vector3.BACK
	rack = Vector3(RACK_X, .24, 0)
	out = Vector3(.55, .60, 0)
	var rows := ceili(float(Data.machines[id].storage) / ROW)
	var wide := ROW * (size.z + .03) + .02
	for r in rows:
		_box(Vector3(RACK_X, rack.y + r * (size.y + ROWS) - size.y * .5 - .03, 0), Vector3(size.x + .04, .03, wide), DARK)
	for s in [-1, 1]:
		for x in [-.5, .5]:
			_post(Vector3(RACK_X + x * size.x, rack.y + rows * (size.y + ROWS) - .08, s * wide * .5), .04)


## What calls the players over once the rack is nearly full: light along its edges, and a label. See _call().
func _add_beacon() -> void:
	var rows := ceili(float(blocks.size()) / ROW)
	var high := rows * (size.y + ROWS)
	var low := rack.y - size.y * .5 - .03
	var wide := ROW * (size.z + .03) + .02
	for s in [-1, 1]:
		for x in [-.5, .5]:
			_box(Vector3(rack.x + x * size.x, low + high * .5, s * wide * .5), Vector3(.07, high, .07), Color.WHITE)
	for r in rows:      # the front of each shelf
		_box(Vector3(rack.x + size.x * .5 + .035, low + r * (size.y + ROWS), 0), Vector3(.03, .05, wide), Color.WHITE)
	_glow = _show(Vector3.ZERO, false)
	var color: Color = Data.STREAMS[Data.machines[id].accepts[-1]].color
	var light := StandardMaterial3D.new()
	light.albedo_color = Color.BLACK
	light.emission_enabled = true
	light.emission = Color.from_hsv(color.h, minf(1, color.s * 1.7), 1)      # bright light looks paler than paint
	_glow.material_override = light
	_glow.visible = false
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = .0011
	_label.font = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
	_label.font_size = 46
	_label.outline_size = 10
	_label.outline_modulate = Color(0, 0, 0, .7)
	_label.modulate = color.lightened(.45)
	var row: Array = Data.yard.bays.filter(func(b): return b.side == Data.bay_of(id).side).map(func(b): return b.z)
	_label.position = Vector3(rack.x, low + high + LABEL_Y + LABEL_STEP * row.find(Data.bay_of(id).z), 0)
	_label.scale = Vector3.ONE / Yard.SIZE      # the text is as large as ever
	add_child(_label)


## A chute from the gate of a stream down to the machine.
func _chute(stream: String, to: Vector3, color: Color) -> void:
	var from := _gate(stream)
	var way := to - from
	var turn := Basis.looking_at(way.normalized())
	var middle := from + way * .5
	_bar(Transform3D(turn, middle), Vector3(.30, .03, way.length()), DARK)
	for s in [-1, 1]:
		_bar(Transform3D(turn, middle + turn * Vector3(s * .16, .06, 0)), Vector3(.03, .15, way.length()), color, 0)


## Where a stream leaves the belt, as the machine sees it.
func _gate(stream: String) -> Vector3:
	return transform.affine_inverse() * line.gate_at(stream)
