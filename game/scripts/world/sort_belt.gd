class_name SortBelt
extends Node3D
## The spine of the yard: a belt from the Drop-off machine to the Reclaimer. It runs under one gantry per station of Data.sorters
## and between the bays of Data.yard, where the machines stand. Only for show: Compound keeps the books. It lies in the space of
## the yard: x = 0 is its middle, and it runs towards +z.

const SPEED := 2.2                   ## of the belt, m/s
const START := Yard.START            ## z of its first end
const LEVEL := Yard.LEVEL            ## z where it begins to climb
const END := 5.35                    ## z of the other end, above the trough of the Reclaimer
const TOP := 1.15                    ## height of the belt
const LIP := 1.80                    ## and at the end
const LAY := .35                     ## pieces fall on it this far from its start
const RIDE := (END - START - LAY) / SPEED      ## seconds from the Drop-off machine to the Reclaimer
const POOL := 48                     ## most pieces on it
const GAP := .12                     ## seconds between two pieces. GAP * POOL is longer than the ride.
const NEAR := 40.0                   ## stands still while every player is further away, m
const CLEAT := .5                    ## metres of belt per repeat of its texture
const DESK := Vector3(3.2, 0, -6.1)  ## stand here for the Compound screen: beside the Drop-off machine, clear of the steel plate
const DESK_R := 1.1
const PRIORITY := 30                 ## above travel: the desk stands inside the charging ring, where travel is always on offer
enum {MISSED, CAUGHT, LEAVES}        ## what the station does with a piece
const FLAP := Vector3(.05, .26, .5)

var world: CityWorld
var running := false
var plants := {}                     ## id -> Plant, one per machine that has a bay
var bays := {}                       ## id of a bay -> its sign, which shows while no machine stands there
var pieces: Array[MeshInstance3D] = []
var gates: Array[Dictionary] = []    ## one per lane, then the residue: {"stream", "state", "flap", "lamp", "z", "side": -1 west of the belt, 1 east}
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
	transform = world.yard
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
	for bay in Data.yard.bays:
		_lay_bay(bay)
	# One wall, so that nobody walks through the belt. The pieces have no bodies.
	world.block(to_global(Vector3(0, .75, (START + END) * .5)), Vector3(1.3, 1.5, END - START), rotation_degrees.y)


## Source for Interact, asked by each player.
func offer(p: Player) -> Dictionary:
	var at := to_global(DESK)
	if Vector2(p.position.x - at.x, p.position.z - at.z).length() > DESK_R or absf(p.position.y - at.y) > 2.0:
		return {}
	return {"text": "Compound", "priority": PRIORITY, "at": at, "run": func(): world.compound_asked.emit()}


## The material of a lamp that shows this state of Compound.
func lamp(gate: int) -> Material:
	return _lamps[gate]


## Where scrap of a stream leaves the belt.
func gate_at(stream: String) -> Vector3:
	var g: Dictionary = _gate_of[stream]
	return Vector3(g.side * .58, TOP - .12, g.z)


## Height of the belt at z.
static func top_at(z: float) -> float:
	return lerpf(TOP, LIP, clampf((z - LEVEL) / (END - LEVEL), 0, 1))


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
		var middle := to_global(Vector3(0, 0, (START + END) * .5))
		running = world.nearest(middle).position.distance_to(middle) < NEAR or plants.values().any(func(n): return n.arrival != null)
		if not running:
			for s in _waiting:
				_waiting[s] = 0.0
				_taken[s] = 0.0
	if not running:
		return
	for id in bays:
		bays[id].visible = not Game.compound.machines.has(bays[id].get_meta("machine"))
	_belt.uv1_offset.y = fposmod(_belt.uv1_offset.y - dt * SPEED / CLEAT, 1.0)
	_show_gates(false, dt)
	for i in POOL:
		if pieces[i].visible:
			_ride(i, dt)
	_due -= dt
	if _due <= 0:
		_put()


## A piece shines in the colour of its stream once its station has caught it. It leaves through the gate, or rides on into
## the Reclaimer.
func _ride(i: int, dt: float) -> void:
	var n := pieces[i]
	var g: Dictionary = _gate_of[_riding[i]]
	var off: float = n.position.x * g.side
	if off > .3 or _fate[i] == LEAVES and n.position.z >= g.z and g.state == Compound.OPEN:
		n.position.x += SPEED * dt * g.side
		if off > .5:
			n.position.y -= SPEED * dt
		n.visible = n.position.y > .3
		return
	n.position.z += SPEED * dt
	if n.position.z >= END:      # over the end, between the drums
		n.position.y -= SPEED * dt
		n.visible = n.position.y > LIP - .35
		if not n.visible:
			world.reclaimer.chew(Data.MATERIALS.find(Data.STREAMS[_riding[i]].material))
		return
	n.position.y = top_at(n.position.z) + .1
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
	_luck[s] += Compound.capture(s)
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
	n.position = Vector3(randf_range(-.2, .2), TOP + .1, START + LAY)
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
func _box(center: Vector3, size: Vector3, color: Color, layer := 0, code := .15, at := Transform3D()) -> void:
	var box := BoxMesh.new()
	box.size = size
	var arr := box.get_mesh_arrays()
	for i in arr[Mesh.ARRAY_INDEX]:
		_st.set_normal(at.basis * arr[Mesh.ARRAY_NORMAL][i])
		_st.set_uv(Vector2((layer + .5) / 16.0, code))
		_st.set_color(color)
		_st.add_vertex(at * (center + arr[Mesh.ARRAY_VERTEX][i]))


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
	var length := LEVEL - START
	var middle := (START + LEVEL) * .5
	for s in [-1, 1]:
		_box(Vector3(s * .5, TOP - .08, middle), Vector3(.10, .24, length), frame, 2)
	_box(Vector3(0, TOP - .22, middle), Vector3(.8, .06, length - .1), dark, 4)
	# The climb to the Reclaimer.
	var climb := Vector3(0, LIP - TOP, END - LEVEL)
	var up := Transform3D(Basis(Vector3.RIGHT, -atan2(climb.y, climb.z)), Vector3(0, TOP, LEVEL) + climb * .5)
	for s in [-1, 1]:
		_box(Vector3(s * .5, -.08, 0), Vector3(.10, .24, climb.length() + .06), frame, 2, .15, up)
		_box(Vector3(s * .5, .08, 0), Vector3(.06, .10, climb.length()), paint, 0, .15, up)
		_box(Vector3(s * .5, .72, END - .55), Vector3(.10, 1.5, .10), frame, 2)
	_box(Vector3(0, -.22, 0), Vector3(.8, .06, climb.length() - .1), dark, 4, .15, up)
	var before := -INF      # where the last gantry stands
	for station: Dictionary in Data.sorters:
		var z: float = Data.yard.stations[station.id]
		var foot := world.height_at(to_global(Vector3(0, 0, z)).x, to_global(Vector3(0, 0, z)).z) - position.y - .3
		for s in [-1, 1]:
			_box(Vector3(s * .6, (foot + 2.1) * .5, z), Vector3(.09, 2.1 - foot, .12), frame, 2)
			if z - before > 1.2:      # legs for a long stretch without a station
				_box(Vector3(s * .5, (foot + TOP) * .5, z - .8), Vector3(.09, TOP - foot, .09), frame, 2)
		before = z
		_box(Vector3(0, 2.1, z), Vector3(1.35, .22, .42), dark if station.gates.is_empty() else paint)
		# The marker: one glowing field for each material that leaves here, on both sides.
		var marks: Array = station.gates.map(func(g): return Data.STREAMS[g.stream].color if g.stream != "residue" else Data.MAT_COLOR[g.material])
		for k in marks.size():
			var wide := .40 / marks.size()
			for s in [-1, 1]:
				_box(Vector3(s * .69, 2.1, z - .20 + wide * (k + .5)), Vector3(.04, .14, wide - .02), marks[k].darkened(.35), 0, .53)
		var used := {-1: 0, 1: 0}
		for g in station.gates:
			if _gate_of.has(g.stream):
				continue
			if g.stream == "residue":      # goes on to the Reclaimer: a lamp, and no gate in its way
				_add_gate("residue", z, 1, null, lamp)
				continue
			var side := int(Data.bay_of(g.machine).side)
			_add_gate(g.stream, z + Yard.GATE + .30 * used[side], side, _flap(Data.STREAMS[g.stream].color.darkened(.2)), lamp)
			used[side] += 1
	# The desk: a post with a lit screen, turned to whoever stands at DESK.
	_box(Vector3(DESK.x - 1.03, .5, DESK.z), Vector3(.14, 1.4, .22), frame, 2)
	_box(Vector3(DESK.x - 1.01, 1.32, DESK.z), Vector3(.16, .46, .66), paint)
	_show(_take_mesh())
	_box(Vector3(DESK.x - .92, 1.34, DESK.z), Vector3(.03, .32, .52), Color.WHITE)
	_show(_take_mesh()).material_override = _lamps[Compound.SHUT]
	_st = null


func _add_gate(stream: String, z: float, side: int, flap: Mesh, lamp: Mesh) -> void:
	var hinge := Node3D.new()
	hinge.position = Vector3(side * .56, TOP + .05, z)
	hinge.rotation.y = 0.0 if side > 0 else PI
	add_child(hinge)
	if flap:
		var plate := _show(flap)
		plate.reparent(hinge, false)
		plate.position.y = FLAP.y * .5
	var light := _show(lamp, Vector3(side * .60, TOP + .40, z))
	gates.append({"stream": stream, "state": Compound.MISSING, "flap": hinge, "lamp": light, "z": z, "side": side})
	_gate_of[stream] = gates[-1]


## A place for a machine: a slab with painted corners. A bay that names a machine gets its Plant, which is the script with the same
## name. The sign shows until that is built, and always on a bay that is still free.
func _lay_bay(bay: Dictionary) -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.0 if bay.side > 0 else PI), Vector3(bay.side * Yard.BAY_X, 0, bay.z))      # +x leads away from the belt
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ground := to_global(at.origin)
	var y := world.height_at(ground.x, ground.z) - position.y
	_box(Vector3(.10, y - .06, 0), Vector3(2.30, .24, Yard.BAY - .10), Color("77736a"), 5)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_box(Vector3(.10 + x * .85, y + .065, z * .90), Vector3(.50, .012, .08), Color("c9a227"))
			_box(Vector3(.10 + x * 1.06, y + .065, z * .72), Vector3(.08, .012, .44), Color("c9a227"))
	_show(_take_mesh()).transform = at
	var sign_ := Node3D.new()
	sign_.transform = at
	sign_.set_meta("machine", bay.machine)
	add_child(sign_)
	for s in [-1, 1]:
		_box(Vector3(1.0, y + .45, s * .62), Vector3(.06, .90, .06), Color("6a6f70"), 2)
	_box(Vector3(1.0, y + .82, 0), Vector3(.05, .42, 1.50), Color("33383a"), 2)
	_box(Vector3(1.03, y + 1.01, 0), Vector3(.02, .03, 1.44), Color("c9a227"))
	var board := _show(_take_mesh())
	board.reparent(sign_, false)
	var text := TextMesh.new()
	text.text = "FREE BAY" if bay.machine == "" else String(Data.machines[bay.machine].name).to_upper()
	text.font = UiKit.font("SemiBold")
	text.font_size = 18
	text.pixel_size = .0125
	text.depth = .02
	var letters := MeshInstance3D.new()
	letters.mesh = text
	letters.material_override = _lamps[Compound.OPEN] if bay.machine == "" else _lamps[Compound.SHUT]
	letters.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	letters.position = Vector3(1.035, y + .82, 0)
	letters.rotation.y = PI / 2
	sign_.add_child(letters)
	bays[bay.id] = sign_
	_st = null
	if bay.machine == "":
		return
	var plant: Plant = load("res://scripts/world/%s.gd" % bay.machine).new()
	plant.line = self
	plant.transform = at
	plants[plant.id] = plant
	add_child(plant)


func _lay_belt() -> void:
	var img := Image.create(4, 32, false, Image.FORMAT_RGB8)
	img.fill(Color("26282a"))
	img.fill_rect(Rect2i(0, 0, 4, 4), Color("55585a"))
	img.generate_mipmaps()
	_belt = StandardMaterial3D.new()
	_belt.albedo_texture = ImageTexture.create_from_image(img)
	_belt.roughness = .85
	# One strip: level, then up to the Reclaimer.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	var was := Vector3(0, TOP, START)
	for p: Vector3 in [was, Vector3(0, TOP, LEVEL), Vector3(0, LIP, END)]:
		along += was.distance_to(p)
		was = p
		for x in [-.45, .45]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(x / .9 + .5, along / CLEAT))
			st.add_vertex(p + Vector3(x, 0, 0))
	for i in [0, 1, 2, 1, 3, 2, 2, 3, 4, 3, 5, 4]:
		st.add_index(i)
	var n := MeshInstance3D.new()
	n.mesh = st.commit()
	n.material_override = _belt
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
