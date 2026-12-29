class_name SortBelt
extends Node3D
## The sorting line of the Recycling Compound, to the left of the Reclaimer: an intake, a belt under one gantry per station
## of Data.sorters, and a duct for the residue. Only for show: Compound keeps the books. It lies in the Reclaimer's space.

const SPEED := 1.5                   ## of the belt, m/s
const X := -5.0                      ## its middle line, in full view from the steel plate
const START := -5.6                  ## z of the intake
const END := 2.4                     ## z of the end, where the residue leaves
const TOP := 1.15                    ## height of the belt
const POOL := 48                     ## most pieces on it
const GAP := .12                     ## seconds between two pieces. GAP * POOL is longer than the ride.
const NEAR := 40.0                   ## stands still while every player is further away, m
const CLEAT := .5                    ## metres of belt per repeat of its texture
const FLAP := Vector3(.05, .26, .5)

var world: CityWorld
var running := false
var pieces: Array[MeshInstance3D] = []
var gates: Array[Dictionary] = []    ## one per station: {"machines": ids behind it, "state", "flap", "lamp"}
var _meshes: Array[Mesh] = []
var _waiting := PackedFloat32Array([0, 0, 0, 0, 0])      ## came in, not on the belt yet
var _next := 0
var _due := 0.0
var _look_t := 0.0
var _belt: StandardMaterial3D
var _lamps: Array[StandardMaterial3D] = []
var _st: SurfaceTool


func _ready() -> void:
	transform = world.reclaimer.transform
	for c in [Color("3a3a38"), Color("5fe08a"), Color("ff4a30")]:      # Compound.MISSING, OPEN, FULL
		var lamp := StandardMaterial3D.new()
		lamp.albedo_color = c
		lamp.emission_enabled = c != Color("3a3a38")
		lamp.emission = c
		lamp.emission_energy_multiplier = 2.2
		_lamps.append(lamp)
	_build()
	_lay_belt()
	for m in Data.MATERIALS:
		_meshes.append(Mats.mesh("res://assets/models/robots/scrap_%s.glb" % m))
	for i in POOL:
		var n := MeshInstance3D.new()
		n.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.visible = false
		add_child(n)
		pieces.append(n)
	_show_gates(true, 0)
	world.compound.fed.connect(_feed)
	# Two fixed walls, so that nobody walks through the line. The pieces have no bodies.
	world.block(to_global(Vector3(X, .75, (START + END) * .5)), Vector3(1.3, 1.5, END - START), rotation_degrees.y)
	world.block(to_global(Vector3(-3.4, .75, 1.6)), Vector3(2.0, 1.5, .6), rotation_degrees.y)


func _feed(m: int, u: float) -> void:
	if running:
		_waiting[m] += u


func _process(dt: float) -> void:
	if world.player == null:
		return
	_look_t -= dt
	if _look_t <= 0:
		_look_t = .25
		var middle := to_global(Vector3(X, 0, (START + END) * .5))
		running = world.nearest(middle).position.distance_to(middle) < NEAR
		if not running:
			_waiting.fill(0)
	if not running:
		return
	_belt.uv1_offset.y = fposmod(_belt.uv1_offset.y - dt * SPEED / CLEAT, 1.0)
	_show_gates(false, dt)
	for n in pieces:
		if n.visible:
			n.position.z += SPEED * dt
			n.visible = n.position.z < END
	_due -= dt
	if _due <= 0:
		_put()


## Lays the next piece on the belt. The more waits, the bigger it is, so a full hopper does not queue up for minutes.
func _put() -> void:
	var m := 0
	var sum := 0.0
	for k in 5:
		sum += _waiting[k]
		if _waiting[k] > _waiting[m]:
			m = k
	if sum <= .01:
		return
	_due = GAP
	var u := minf(_waiting[m], maxf(1.0, sum * .08))
	_waiting[m] -= u
	var n := pieces[_next]
	_next = (_next + 1) % POOL
	n.mesh = _meshes[m]
	n.position = Vector3(X + randf_range(-.2, .2), TOP + .1, START + .3)
	n.rotation = Vector3(randf(), randf(), randf()) * TAU
	n.scale = Vector3.ONE * clampf(.75 + pow(u, .33) * .28, .7, 1.9)
	n.visible = true


## A gate opens over a machine that has room. It is shut while the machine is full, or not there.
func _show_gates(snap: bool, dt: float) -> void:
	for g in gates:
		var now := Compound.MISSING
		for id in g.machines:
			var s := world.compound.gate(id)
			if s == Compound.OPEN or now == Compound.MISSING:
				now = s
		if snap or now != g.state:
			g.state = now
			g.lamp.material_override = _lamps[now]
		var angle := -1.9 if now == Compound.OPEN else 0.0
		g.flap.rotation.z = angle if snap else move_toward(g.flap.rotation.z, angle, dt * 5.0)


# ---- models ---------------------------------------------------------------------------
## A box in the look of the other models: layer as in tools/blender/kit.py, 0 paint, 2 steel, 4 rubber.
func _box(center: Vector3, size: Vector3, color: Color, layer := 0, code := .15) -> void:
	var box := BoxMesh.new()
	box.size = size
	var arr := box.get_mesh_arrays()
	for i in arr[Mesh.ARRAY_INDEX]:
		_st.set_normal(arr[Mesh.ARRAY_NORMAL][i])
		_st.set_uv(Vector2((layer + .5) / 16.0, code))
		_st.set_color(color)
		_st.add_vertex(center + arr[Mesh.ARRAY_VERTEX][i])


func _take_mesh() -> Mesh:
	_st.index()
	var mesh := _st.commit()
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return mesh


func _show(mesh: Mesh, at := Vector3.ZERO) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = Mats.surf()
	n.position = at
	add_child(n)
	return n


func _build() -> void:
	var frame := Color("6a6f70")
	var dark := Color("33383a")
	var paint := Color("8f5a1a")
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(Vector3.ZERO, FLAP, paint)
	var flap := _take_mesh()
	_box(Vector3.ZERO, Vector3(.10, .07, .5), Color.WHITE)
	var lamp := _take_mesh()
	var middle := (START + END) * .5
	var step := (END - .8 - (START + 1.2)) / (Data.sorters.size() - 1)
	for s in [-1, 1]:
		_box(Vector3(X + s * .5, TOP - .08, middle), Vector3(.10, .24, END - START), frame, 2)
	_box(Vector3(X, TOP - .22, middle), Vector3(.8, .06, END - START - .1), dark, 4)
	# The intake: a rim on three walls.
	_box(Vector3(X, TOP + .55, START + .3), Vector3(1.35, .16, .9), paint)
	for s in [-1, 1]:
		_box(Vector3(X + s * .58, TOP + .28, START + .3), Vector3(.10, .50, .8), frame, 2)
	_box(Vector3(X, TOP + .28, START - .06), Vector3(1.2, .50, .08), frame, 2)
	for i in Data.sorters.size():
		var station: Dictionary = Data.sorters[i]
		var z := START + 1.2 + step * i
		var foot := world.height_at(to_global(Vector3(X, 0, z)).x, to_global(Vector3(X, 0, z)).z) - position.y - .3
		for s in [-1, 1]:
			_box(Vector3(X + s * .6, (foot + 2.1) * .5, z), Vector3(.09, 2.1 - foot, .12), frame, 2)
		_box(Vector3(X, 2.1, z), Vector3(1.35, .22, .42), dark if station.gates.is_empty() else paint)
		# The marker: one glowing field for each material that leaves here.
		var marks: Array = station.gates.map(func(g): return Data.MAT_COLOR[g.material])
		for k in marks.size():
			var wide := .40 / marks.size()
			_box(Vector3(X + .69, 2.1, z - .20 + wide * (k + .5)), Vector3(.04, .14, wide - .02), marks[k].darkened(.35), 0, .53)
		if station.gates.is_empty():
			continue
		var ids := []
		for g in station.gates:
			if not g.machine in ids:
				ids.append(g.machine)
		var hinge := Node3D.new()
		hinge.position = Vector3(X + .56, TOP + .05, z + .34)
		add_child(hinge)
		var plate := _show(flap)
		plate.reparent(hinge, false)
		plate.position.y = FLAP.y * .5
		gates.append({"machines": ids, "state": Compound.MISSING, "flap": hinge, "lamp": _show(lamp, Vector3(X + .60, TOP + .40, z + .34))})
	# The residue goes on to the Reclaimer.
	_box(Vector3(X, TOP + .22, END - .15), Vector3(1.1, .60, .5), frame, 2)
	_box(Vector3(-3.3, TOP + .05, END - .8), Vector3(2.4, .42, .42), frame, 2)
	for x in [-4.0, -3.2, -2.5]:
		_box(Vector3(x, TOP + .05, END - .8), Vector3(.10, .52, .52), paint)
	_show(_take_mesh())
	_st = null


func _lay_belt() -> void:
	var img := Image.create(4, 32, false, Image.FORMAT_RGB8)
	img.fill(Color("26282a"))
	img.fill_rect(Rect2i(0, 0, 4, 4), Color("55585a"))
	img.generate_mipmaps()
	_belt = StandardMaterial3D.new()
	_belt.albedo_texture = ImageTexture.create_from_image(img)
	_belt.roughness = .85
	_belt.uv1_scale = Vector3(1, (END - START) / CLEAT, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(.9, END - START)
	var n := MeshInstance3D.new()
	n.mesh = plane
	n.material_override = _belt
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.position = Vector3(X, TOP, (START + END) * .5)
	add_child(n)
