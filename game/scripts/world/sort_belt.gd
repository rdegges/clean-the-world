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
const DESK := Vector3(-3.5, 0, -5.2) ## stand here for the Compound screen: beside the intake, clear of the steel plate
const DESK_R := 1.1
const PRIORITY := 30                 ## above travel: the desk stands inside the charging ring, where travel is always on offer
enum {MISSED, CAUGHT, LEAVES}        ## what the station does with a piece
const FLAP := Vector3(.05, .26, .5)

var world: CityWorld
var running := false
var plants := {}                     ## id -> Plant, one per machine that can be built
var pieces: Array[MeshInstance3D] = []
var gates: Array[Dictionary] = []    ## one per lane, then the residue: {"stream", "state", "flap", "lamp", "z", "side": 1 to the Reclaimer, -1 away from it}
var _meshes := {}                    ## stream -> mesh of its pieces
var _waiting := {}                   ## stream -> units that came in and are not on the belt yet
var _taken := {}                     ## stream -> how many of them go to a machine
var _gate_of := {}                   ## stream -> its entry in gates
var _luck := {}                      ## stream -> grows by the capture rate with each piece. At 1 the station catches it
var _riding: Array[String] = []      ## the stream of each piece
var _fate := PackedInt32Array()
var _glow := {}                      ## stream -> what a caught piece shines with
var _next := 0
var _due := 0.0
var _look_t := 0.0
var _belt: StandardMaterial3D
var _lamps: Array[StandardMaterial3D] = []
var _st: SurfaceTool


func _ready() -> void:
	transform = world.reclaimer.transform
	for c in [Color("3a3a38"), Color("5fe08a"), Color("ff4a30"), Color("ffa63d")]:      # Compound.MISSING, OPEN, FULL, SHUT
		var lamp := StandardMaterial3D.new()
		lamp.albedo_color = c
		lamp.emission_enabled = c != Color("3a3a38")
		lamp.emission = c
		lamp.emission_energy_multiplier = 2.2
		_lamps.append(lamp)
	_build()
	_lay_belt()
	for s in Data.lanes:
		_meshes[s] = Mats.mesh("res://assets/models/robots/scrap_%s.glb" % Data.STREAMS[s].material)
		_waiting[s] = 0.0
		_taken[s] = 0.0
		_luck[s] = 0.0
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.albedo_color = Color(Data.STREAMS[s].color, .55)
		_glow[s] = glow
	_fate.resize(POOL)
	_riding.resize(POOL)
	for i in POOL:
		var n := MeshInstance3D.new()
		n.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.visible = false
		add_child(n)
		pieces.append(n)
	_show_gates(true, 0)
	world.compound.fed.connect(_feed)
	for plant: Plant in [Composter.new(), Foundry.new(), Shredder.new(), GlassFurnace.new(), Disassembler.new()]:
		plant.line = self
		plants[plant.id] = plant
		add_child(plant)
	# Two fixed walls, so that nobody walks through the line. The pieces have no bodies.
	world.block(to_global(Vector3(X, .75, (START + END) * .5)), Vector3(1.3, 1.5, END - START), rotation_degrees.y)
	world.block(to_global(Vector3(-3.4, .75, 1.6)), Vector3(2.0, 1.5, .6), rotation_degrees.y)


## Source for Interact, asked by each player.
func offer(p: Player) -> Dictionary:
	var at := to_global(DESK)
	if Vector2(p.position.x - at.x, p.position.z - at.z).length() > DESK_R or absf(p.position.y - at.y) > 2.0:
		return {}
	return {"text": "Compound", "priority": PRIORITY, "at": at, "run": func(): world.compound_asked.emit()}


## The material of a lamp that shows this state of Compound.
func lamp(gate: int) -> Material:
	return _lamps[gate]


func gate_z(stream: String) -> float:
	return _gate_of[stream].z


func _feed(stream: String, u: float, taken: float) -> void:
	if running:
		_waiting[stream] += u
		_taken[stream] += taken


func _process(dt: float) -> void:
	if world.player == null:
		return
	_look_t -= dt
	if _look_t <= 0:
		_look_t = .25
		var middle := to_global(Vector3(X, 0, (START + END) * .5))
		running = world.nearest(middle).position.distance_to(middle) < NEAR
		if not running:
			for s in _waiting:
				_waiting[s] = 0.0
				_taken[s] = 0.0
	if not running:
		return
	_belt.uv1_offset.y = fposmod(_belt.uv1_offset.y - dt * SPEED / CLEAT, 1.0)
	_show_gates(false, dt)
	for i in POOL:
		if pieces[i].visible:
			_ride(i, dt)
	_due -= dt
	if _due <= 0:
		_put()


## A piece shines in the colour of its stream once its station has caught it. It leaves through the gate, or rides on to the end.
func _ride(i: int, dt: float) -> void:
	var n := pieces[i]
	var g: Dictionary = _gate_of[_riding[i]]
	var off: float = (n.position.x - X) * g.side
	if off > .3 or _fate[i] == LEAVES and n.position.z >= g.z and g.state == Compound.OPEN:
		n.position.x += SPEED * dt * g.side
		if off > .5:
			n.position.y -= SPEED * dt
		n.visible = n.position.y > .3
		return
	n.position.z += SPEED * dt
	n.visible = n.position.z < END
	if _fate[i] != MISSED and n.position.z >= g.z - .34:
		n.material_overlay = _glow[_riding[i]]


## Lays the next piece on the belt. The more waits, the bigger it is, so a full hopper does not queue up for minutes.
func _put() -> void:
	var s := "organics"
	var sum := 0.0
	for k in _waiting:
		sum += _waiting[k]
		if _waiting[k] > _waiting[s]:
			s = k
	if sum <= .01:
		return
	_due = GAP
	var u := minf(_waiting[s], maxf(1.0, sum * .08))
	_waiting[s] -= u
	_riding[_next] = s
	_fate[_next] = MISSED
	_luck[s] += Data.lanes[s].capture
	if _luck[s] >= 1:
		_luck[s] -= 1
		_fate[_next] = LEAVES if _taken[s] > 0 else CAUGHT
		if _taken[s] > 0:
			_taken[s] = maxf(0, _taken[s] - u)
	if _waiting[s] <= 0:
		_taken[s] = 0.0
	var n := pieces[_next]
	n.material_overlay = null
	_next = (_next + 1) % POOL
	n.mesh = _meshes[s]
	n.position = Vector3(X + randf_range(-.2, .2), TOP + .1, START + .3)
	n.rotation = Vector3(randf(), randf(), randf()) * TAU
	n.scale = Vector3.ONE * clampf(.75 + pow(u, .33) * .28, .7, 1.9)
	n.visible = true


## A gate is open while its lane feeds a machine that has room. It is shut while the lane burns, or the machine is full or not there.
func _show_gates(snap: bool, dt: float) -> void:
	for g in gates:
		var now := Compound.OPEN if g.stream == "residue" else world.compound.gate(g.stream)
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


func _flap(color: Color) -> Mesh:
	var st := _st      # the frame is still being built
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(Vector3.ZERO, FLAP, color)
	var mesh := _take_mesh()
	_st = st
	return mesh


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
		var marks: Array = station.gates.map(func(g): return Data.STREAMS[g.stream].color if g.stream != "residue" else Data.MAT_COLOR[g.material])
		for k in marks.size():
			var wide := .40 / marks.size()
			_box(Vector3(X + .69, 2.1, z - .20 + wide * (k + .5)), Vector3(.04, .14, wide - .02), marks[k].darkened(.35), 0, .53)
		var streams := []
		for g in station.gates:
			if not g.stream in streams:
				streams.append(g.stream)
		for k in streams.size():      # its gates share the space up to the next station
			var wide := 1.0 if streams.size() == 1 else .56
			var at := z + .34 if streams.size() == 1 else z + .36 + .30 * k
			var side := 1 if streams[k] in ["organics", "residue"] else -1      # the other machines stand behind the line
			var hinge := Node3D.new()
			hinge.position = Vector3(X + side * .56, TOP + .05, at)
			hinge.rotation.y = 0.0 if side > 0 else PI
			add_child(hinge)
			var plate := _show(_flap(paint if streams[k] == "residue" else Data.STREAMS[streams[k]].color.darkened(.2)))
			plate.reparent(hinge, false)
			plate.position.y = FLAP.y * .5
			plate.scale.z = wide
			var light := _show(lamp, Vector3(X + .60, TOP + .40, at))
			light.scale.z = wide
			gates.append({"stream": streams[k], "state": Compound.MISSING, "flap": hinge, "lamp": light, "z": at, "side": side})
			_gate_of[streams[k]] = gates[-1]
	# The desk: a post with a lit screen, turned to whoever stands at DESK.
	_box(Vector3(X + .80, .5, DESK.z), Vector3(.14, 1.4, .22), frame, 2)
	_box(Vector3(X + .82, 1.32, DESK.z), Vector3(.16, .46, .66), paint)
	# The residue goes on to the Reclaimer.
	_box(Vector3(X, TOP + .22, END - .15), Vector3(1.1, .60, .5), frame, 2)
	_box(Vector3(-3.3, TOP + .05, END - .8), Vector3(2.4, .42, .42), frame, 2)
	for x in [-4.0, -3.2, -2.5]:
		_box(Vector3(x, TOP + .05, END - .8), Vector3(.10, .52, .52), paint)
	_show(_take_mesh())
	_box(Vector3(X + .91, 1.34, DESK.z), Vector3(.03, .32, .52), Color.WHITE)
	_show(_take_mesh()).material_override = _lamps[Compound.SHUT]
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
