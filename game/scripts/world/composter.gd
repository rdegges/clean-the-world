class_name Composter
extends Node3D
## The Composter-Digester, between the sorting line and the Reclaimer: a screw brings the organics from their gate, a drum
## turns while a batch runs, its gas gathers in a dome, and the bricks wait on a rack. Only for show and without bodies:
## Compound keeps the books. It lies in the space of the SortBelt, and is hidden until it is built.

const ID := "composter"
const AT := Vector3(-3.3, 1.55, .05)       ## middle of the drum
const RACK := Vector3(-3.3, .22, -1.42)    ## middle of the lowest row of bricks
const BRICK := Vector3(.25, .19, .42)
const ROW := 4
const SLIDE := .9                          ## seconds from the drum to the rack
const GREEN := Color("3f5e22")
enum {IDLE, RUNS, FULL}                    ## what the light shows

var line: SortBelt
var bricks: Array[MeshInstance3D] = []     ## a pool, one for each place on the rack
var state := -1
var _shown := -1                           ## how many blocks the rack was last set to
var _drum: MeshInstance3D
var _screw: MeshInstance3D
var _light: MeshInstance3D
var _slide := 0.0                          ## seconds until the newest brick lies still
var _st: SurfaceTool


func _ready() -> void:
	_build()
	line.world.compound.finished.connect(_on_finished)
	refresh()


func _on_finished(id: String, gas: float) -> void:
	if id != ID or not line.running:
		return
	_slide = SLIDE
	Sfx.play_at("bale_done", to_global(AT), -14, 1.2)
	if gas > 0:
		line.world.fx.number(to_global(AT + Vector3(0, 1.3, 0)), "+%s W" % Game.fmt(gas), Color(.70, .92, .45))


## Shows what the books say.
func refresh() -> void:
	visible = Game.compound.machines.has(ID)
	if not visible:
		return
	var it: Dictionary = Game.compound.machines[ID]
	var now := RUNS if it.load > 0 else FULL if line.world.compound.stocked(ID) else IDLE
	if now != state:
		state = now
		_light.material_override = line.lamp([Compound.SHUT, Compound.OPEN, Compound.FULL][now])
	if it.blocks.size() != _shown:
		_shown = it.blocks.size()
		for i in bricks.size():
			bricks[i].visible = i < _shown
			bricks[i].position = _place(i)


func _process(dt: float) -> void:
	refresh()
	if not visible or not line.running:
		return
	if state == RUNS:
		_drum.rotation.z += dt * 1.1
		_screw.rotation.z -= dt * 4.0
	var newest := mini(_shown, bricks.size()) - 1
	if _slide > 0 and newest >= 0:
		_slide = maxf(0, _slide - dt)
		bricks[newest].position = _place(newest).lerp(AT + Vector3(0, -.35, -.9), smoothstep(0, 1, _slide / SLIDE))


func _place(i: int) -> Vector3:
	return RACK + Vector3((i % ROW - (ROW - 1) * .5) * (BRICK.x + .03), (i / ROW) * (BRICK.y + .06), 0)


# ---- models ---------------------------------------------------------------------------
## Adds a shape in the look of the other models: layer as in tools/blender/kit.py, 0 paint, 2 steel, 4 rubber, 11 organic.
func _add(shape: PrimitiveMesh, at: Transform3D, color: Color, layer := 2) -> void:
	var arr := shape.get_mesh_arrays()
	for i in arr[Mesh.ARRAY_INDEX]:
		_st.set_normal(at.basis * arr[Mesh.ARRAY_NORMAL][i])
		_st.set_uv(Vector2((layer + .5) / 16.0, .15))
		_st.set_color(color)
		_st.add_vertex(at * arr[Mesh.ARRAY_VERTEX][i])


func _box(center: Vector3, size: Vector3, color: Color, layer := 2) -> void:
	var box := BoxMesh.new()
	box.size = size
	_add(box, Transform3D(Basis(), center), color, layer)


## A tube along z, or upright.
func _tube(center: Vector3, radius: float, length: float, color: Color, layer := 2, upright := false) -> void:
	var tube := CylinderMesh.new()
	tube.top_radius = radius
	tube.bottom_radius = radius
	tube.height = length
	tube.radial_segments = 20
	tube.rings = 1
	_add(tube, Transform3D(Basis() if upright else Basis(Vector3.RIGHT, PI / 2), center), color, layer)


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
	_start()
	return n


func _start() -> void:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


func _build() -> void:
	var frame := Color("6a6f70")
	var dark := Color("33383a")
	var spot := to_global(AT)
	var foot := line.world.height_at(spot.x, spot.z) - to_global(Vector3.ZERO).y - .3
	_start()
	# The drum, with ribs that show that it turns.
	_tube(Vector3.ZERO, .56, 1.5, GREEN, 0)
	_tube(Vector3(0, 0, -.76), .53, .02, dark, 4)      # a dull lid, as the robot's lamp shines right at it
	for z in [-.55, .55]:
		_tube(Vector3(0, 0, z), .61, .12, frame)
	for k in 6:
		var turn := Basis(Vector3.BACK, TAU * k / 6)
		var rib := BoxMesh.new()
		rib.size = Vector3(.10, .07, .92)
		_add(rib, Transform3D(turn, turn * Vector3(0, .58, 0)), frame if k else Color("d9a53c"), 2 if k else 0)
		rib = BoxMesh.new()
		rib.size = Vector3(.08, .36, .05)
		_add(rib, Transform3D(turn, turn * Vector3(0, .30, -.78)), GREEN if k else Color("d9a53c"), 0)
	_drum = _show(AT)
	# The screw that feeds it, from below the gate of the organics.
	var from: float = line.gate_z("organics") - .3
	var to := AT.z - .7
	_tube(Vector3.ZERO, .05, to - from, dark)
	for k in 10:
		var blade := BoxMesh.new()
		blade.size = Vector3(.24, .05, .10)
		_add(blade, Transform3D(Basis(Vector3.BACK, k * 1.1), Vector3(0, 0, lerpf(from - to, to - from, (k + .5) / 10) * .5)), frame)
	_screw = _show(Vector3(-4.12, .32, (from + to) * .5), false)
	# All that stands still.
	for s in [-1, 1]:
		_box(Vector3(-4.12 + s * .16, .28, (from + to) * .5), Vector3(.04, .26, to - from), GREEN, 0)
		for z in [-.55, .55]:
			_box(Vector3(AT.x + s * .42, (foot + 1.15) * .5, AT.z + z), Vector3(.12, 1.15 - foot, .16), frame)
	_box(Vector3(-4.12, .14, (from + to) * .5), Vector3(.36, .04, to - from), dark)
	_box(Vector3(-4.0, .75, to + .08), Vector3(.34, 1.1, .30), GREEN, 0)      # lifts them into the drum
	_box(Vector3(-3.75, 1.25, to + .08), Vector3(.5, .26, .30), GREEN, 0)
	for z in [-.55, .55]:
		_box(Vector3(AT.x, .98, AT.z + z), Vector3(1.0, .12, .20), dark, 4)
	# The dome for the gas, on a neck above the drum.
	_box(Vector3(AT.x, 2.22, AT.z + .55), Vector3(.24, .24, .20), frame)
	_tube(Vector3(AT.x, 2.40, AT.z + .25), .54, .16, frame, 2, true)
	var dome := SphereMesh.new()
	dome.radius = .50
	dome.height = .50
	dome.is_hemisphere = true
	dome.radial_segments = 20
	dome.rings = 6
	_add(dome, Transform3D(Basis(), Vector3(AT.x, 2.46, AT.z + .25)), Color("8fa066"), 0)
	# The rack.
	var rows := ceili(float(Data.machines[ID].storage) / ROW)
	var wide := ROW * (BRICK.x + .03) + .06
	for r in rows:
		_box(Vector3(RACK.x, RACK.y + r * (BRICK.y + .06) - BRICK.y * .5 - .03, RACK.z), Vector3(wide, .03, BRICK.z + .04), dark)
	for s in [-1, 1]:
		var top := RACK.y + rows * (BRICK.y + .06)
		_box(Vector3(RACK.x + s * (wide * .5 + .02), (foot + top) * .5, RACK.z), Vector3(.05, top - foot, BRICK.z + .06), frame)
	# The post of the light.
	_box(Vector3(-2.62, (foot + 2.3) * .5, -.75), Vector3(.07, 2.3 - foot, .07), frame)
	_show()
	_tube(Vector3.ZERO, .09, .22, Color.WHITE, 0, true)
	_light = _show(Vector3(-2.62, 2.4, -.75), false)
	_box(Vector3.ZERO, BRICK, Color("5b4a2a"), 11)
	_box(Vector3(0, 0, -BRICK.z * .5), Vector3(BRICK.x * .5, BRICK.y * .5, .02), GREEN, 0)      # its stamp
	bricks.append(_show(Vector3.ZERO, false))
	for i in range(1, int(Data.machines[ID].storage)):
		bricks.append(bricks[0].duplicate())
		add_child(bricks[i])
	_st = null
