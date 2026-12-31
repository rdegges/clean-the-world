class_name SortBelt
extends Node3D
## The spine of the yard: a belt from the Drop-off machine to the Reclaimer. It runs under one gantry per station of Data.sorters
## and between the bays of Data.yard, where the machines stand. Then it turns, and climbs to the Reclaimer. Only for show: Compound
## keeps the books. It lies in the space of the yard. on_line() turns metres along the belt into a place there.

const SPEED := 3.3                   ## of the belt, m/s
const SIZE := Yard.SIZE
const START := Yard.START            ## z of its first end
const LEG := Yard.TURN - START       ## metres along the belt to the turn ...
const ARC := Yard.BEND * PI * .5     ## ... through it ...
const LENGTH := LEG + ARC + Yard.END - Yard.BEND      ## ... and to the other end, above the trough of the Reclaimer
const CLIMB := LENGTH - 3.6          ## metres along the belt where it begins to climb
const TOP := 1.15 * SIZE             ## height of the belt
const LIP := 1.80 * SIZE             ## and at the end
const HALF := .45 * SIZE             ## half its width
const LAY := .5                      ## pieces fall on it this far from its start
const RIDE := (LENGTH - LAY) / SPEED      ## seconds from the Drop-off machine to the Reclaimer
const POOL := 80                     ## most pieces on it
const GAP := .10                     ## seconds between two pieces. GAP * POOL is longer than the ride.
const NEAR := 40.0                   ## stands still while every player is further away, m
const CLEATS := 4                    ## per repeat of its texture. One of them has an arrow
const REPEAT := .65 * CLEATS         ## metres of belt per repeat
const DESK := Vector3(4.5, 0, -8.6)  ## stand here for the Compound screen: beside the Drop-off machine, clear of the steel plate
const DESK_R := 1.4
const PRIORITY := 30                 ## above travel: the desk stands inside the charging ring, where travel is always on offer
enum {MISSED, CAUGHT, LEAVES}        ## what the station does with a piece
const FLAP := Vector3(.05, .26, .5)  ## of a gate, before SIZE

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
var _along := PackedFloat32Array()   ## how far each piece has come, m
var _off := PackedFloat32Array()     ## and how far beside the middle it lies
var _glow := {}                      ## stream -> what a caught piece shines with
var _next := 0
var _due := 0.0
var _look_t := 0.0
var _belt: StandardMaterial3D
var _chase: StandardMaterial3D       ## the lights along its sides, which run with it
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
	_along.resize(POOL)
	_off.resize(POOL)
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
	# Walls, so that nobody walks through the belt. The pieces have no bodies.
	var wide := 1.3 * SIZE
	var turn := Yard.AXIS + wide * .5
	for b in [[Vector2(0, START), Vector2(0, turn)], [Vector2(-wide * .5, Yard.AXIS), Vector2(Yard.END, Yard.AXIS)]]:
		var middle: Vector2 = (b[0] + b[1]) * .5
		var size: Vector2 = (b[1] - b[0]).max(Vector2(wide, wide))
		world.block(to_global(Vector3(middle.x, .8 * SIZE, middle.y)), Vector3(size.x, 1.6 * SIZE, size.y), rotation_degrees.y)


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
	return Vector3(g.side * .58 * SIZE, TOP - .12 * SIZE, g.z)


## Height of the belt this many metres along it.
static func top_at(along: float) -> float:
	return lerpf(TOP, LIP, clampf((along - CLIMB) / (LENGTH - CLIMB), 0, 1))


## The place on the belt this many metres along it: +z runs with the belt, and +x points to the side of the court.
static func on_line(along: float) -> Transform3D:
	var angle := clampf((along - LEG) / ARC, 0, 1) * PI * .5
	var at := Vector3(Yard.BEND * (1.0 - cos(angle)), top_at(along), Yard.TURN + Yard.BEND * sin(angle))
	at.z += minf(along - LEG, 0)
	at.x += maxf(along - LEG - ARC, 0)
	return Transform3D(Basis(Vector3.UP, angle), at)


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
		var middle := to_global(Vector3(0, 0, (START + Yard.AXIS) * .5))
		running = world.nearest(middle).position.distance_to(middle) < NEAR or plants.values().any(func(n): return n.arrival != null)
		if not running:
			for s in _waiting:
				_waiting[s] = 0.0
				_taken[s] = 0.0
	if not running:
		return
	for id in bays:
		bays[id].visible = not Game.compound.machines.has(bays[id].get_meta("machine"))
	_belt.uv1_offset.y = fposmod(_belt.uv1_offset.y - dt * SPEED / REPEAT, 1.0)
	_chase.uv1_offset.y = _belt.uv1_offset.y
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
	var gate: float = g.z - START      # all gates are before the turn
	var out: float = _off[i] * g.side
	if out > .3 * SIZE or _fate[i] == LEAVES and _along[i] >= gate and _along[i] < gate + 1.0 and g.state == Compound.OPEN:
		_off[i] += SPEED * dt * g.side
		n.position.x = _off[i]
		if out > .5 * SIZE:
			n.position.y -= SPEED * dt
		n.visible = n.position.y > .3
		return
	_along[i] += SPEED * dt
	if _along[i] >= LENGTH:      # over the end, between the drums
		n.position += Vector3(SPEED, -SPEED, 0) * dt
		n.visible = n.position.y > LIP - .35 * SIZE
		if not n.visible:
			world.reclaimer.chew(Data.MATERIALS.find(Data.STREAMS[_riding[i]].material))
		return
	n.position = on_line(_along[i]) * Vector3(_off[i], .1 * SIZE, 0)
	if _fate[i] != MISSED and _along[i] >= gate - .34 * SIZE:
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
	var u := minf(_waiting[s], maxf(.2, sum * .05))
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
	var i := _next
	var n := pieces[i]
	n.material_overlay = null
	_next = (_next + 1) % POOL
	n.mesh = _meshes[s]
	_along[i] = LAY
	_off[i] = randf_range(-.22, .22) * SIZE
	n.position = on_line(LAY) * Vector3(_off[i], .1 * SIZE, 0)
	n.rotation = Vector3(randf(), randf(), randf()) * TAU
	n.scale = Vector3.ONE * clampf(1.35 + pow(u, .33) * .35, 1.4, 2.2) * SIZE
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
func _box(center: Vector3, size: Vector3, color: Color, layer := 0, code := .15, at := Transform3D()) -> void:
	Mats.box(_st, center, size, color, layer, code, at)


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


## A bar along the belt, from one place on it to another: this far beside its middle, and this far above it.
func _bar(from: float, to: float, beside: float, above: float, wide: float, high: float, color: Color, layer := 2, code := .15) -> void:
	for k in _cuts.size() - 1:
		var a := maxf(from, _cuts[k])
		var b := minf(to, _cuts[k + 1])
		if b - a < .01:
			continue
		var p := on_line(a) * Vector3(beside, above, 0)
		var way := on_line(b) * Vector3(beside, above, 0) - p
		_box(Vector3.ZERO, Vector3(wide, high, way.length() + .02), color, layer, code, Transform3D(Basis.looking_at(-way.normalized()), p + way * .5))


## Where the line bends: between two of these places it is straight.
static var _cuts: Array = [0.0] + range(7).map(func(k): return LEG + ARC * k / 6.0) + [CLIMB, LENGTH]


func _build() -> void:
	var frame := Color("6a6f70")
	var dark := Color("33383a")
	var paint := Color("b06a16")
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(Vector3.ZERO, Vector3(.10, .07, .5), Color.WHITE)
	var lamp := _take_mesh()
	for s in [-1, 1]:
		_bar(0, LENGTH, s * .5 * SIZE, -.08 * SIZE, .10 * SIZE, .24 * SIZE, frame)
		_bar(0, LENGTH, s * .5 * SIZE, .07 * SIZE, .13 * SIZE, .06 * SIZE, paint, 0)
		_bar(LEG, LENGTH, s * .5 * SIZE, .27 * SIZE, .05 * SIZE, .05 * SIZE, dark)      # a rail, where no gate is in its way
		for k in 10:
			_box(Vector3(s * .5, .18, 0) * SIZE, Vector3(.04, .20, .04) * SIZE, dark, 2, .15, on_line(lerpf(LEG + .05, LENGTH - .05, k / 9.0)))
	_bar(0, LENGTH, 0, -.22 * SIZE, .8 * SIZE, .06 * SIZE, dark, 4)
	# Trestles under it, wider at the foot.
	var trestles := int(LENGTH / 2.6)
	for k in trestles:
		var along := lerpf(1.4, LENGTH - .8, float(k) / (trestles - 1))
		var at := on_line(along)
		var foot := _ground(at.origin) - .3
		var high := at.origin.y - .2 * SIZE - foot
		at.origin.y = foot
		for s in [-1, 1]:
			var way := Vector3(-s * .16, high, 0)
			_box(Vector3.ZERO, Vector3(.13, way.length(), .13), frame, 2, .15, at * Transform3D(Basis(Vector3.BACK, s * atan2(.16, high)), Vector3(s * .64, 0, 0) + way * .5))
		_box(Vector3(0, high * .55, 0), Vector3(1.2, .09, .09), dark, 2, .15, at)
	for station: Dictionary in Data.sorters:
		var z: float = Data.yard.stations[station.id]
		var at := Transform3D(Basis.from_scale(Vector3.ONE * SIZE), Vector3(0, 0, z))
		var foot := (_ground(at.origin) - .3) / SIZE
		for s in [-1, 1]:
			_box(Vector3(s * .64, (foot + 2.1) * .5, 0), Vector3(.12, 2.1 - foot, .16), frame, 2, .15, at)
		_box(Vector3(0, 2.1, 0), Vector3(1.45, .26, .42), dark if station.gates.is_empty() else paint, 0, .15, at)
		_box(Vector3(0, 1.95, 0), Vector3(.7, .03, .12), Color("ffd9a0"), 0, .60, at)      # shines on the scrap below
		# The marker: one glowing field for each material that leaves here, on both sides.
		var marks: Array = station.gates.map(func(g): return Data.STREAMS[g.stream].color if g.stream != "residue" else Data.MAT_COLOR[g.material])
		for k in marks.size():
			var wide := .40 / marks.size()
			for s in [-1, 1]:
				_box(Vector3(s * .74, 2.1, -.20 + wide * (k + .5)), Vector3(.04, .18, wide - .02), marks[k].darkened(.35), 0, .53, at)
		var used := {-1: 0, 1: 0}
		for g in station.gates:
			if _gate_of.has(g.stream):
				continue
			if g.stream == "residue":      # goes on to the Reclaimer: a lamp, and no gate in its way
				_add_gate("residue", z, 1, null, lamp)
				continue
			var side := int(Data.bay_of(g.machine).side)
			_add_gate(g.stream, z + Yard.GATE + .30 * SIZE * used[side], side, _flap(Data.STREAMS[g.stream].color.darkened(.2)), lamp)
			used[side] += 1
	# The desk: a post with a lit screen, turned to whoever stands at DESK.
	var desk := Transform3D(Basis.from_scale(Vector3.ONE * SIZE), DESK)
	_box(Vector3(-1.03, .5, 0), Vector3(.14, 1.4, .22), frame, 2, .15, desk)
	_box(Vector3(-1.01, 1.32, 0), Vector3(.16, .46, .66), paint, 0, .15, desk)
	_show(_take_mesh())
	_box(Vector3(-.92, 1.34, 0), Vector3(.03, .32, .52), Color.WHITE, 0, .15, desk)
	_show(_take_mesh()).material_override = _lamps[Compound.SHUT]
	_st = null


## Height of the ground at a place in the yard.
func _ground(at: Vector3) -> float:
	var spot := to_global(at)
	return world.height_at(spot.x, spot.z) - position.y


func _add_gate(stream: String, z: float, side: int, flap: Mesh, lamp: Mesh) -> void:
	var hinge := Node3D.new()
	hinge.position = Vector3(side * .56 * SIZE, TOP + .05 * SIZE, z)
	hinge.scale = Vector3.ONE * SIZE
	hinge.rotation.y = 0.0 if side > 0 else PI
	add_child(hinge)
	if flap:
		var plate := _show(flap)
		plate.reparent(hinge, false)
		plate.position.y = FLAP.y * .5
	var light := _show(lamp, Vector3(side * .64, .40, 0) * SIZE + Vector3(0, TOP, z))
	light.scale = hinge.scale
	gates.append({"stream": stream, "state": Compound.MISSING, "flap": hinge, "lamp": light, "z": z, "side": side})
	_gate_of[stream] = gates[-1]


## A place for a machine: a slab with painted corners. A bay that names a machine gets its Plant, which is the script with the same
## name. The sign shows until that is built, and always on a bay that is still free.
func _lay_bay(bay: Dictionary) -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.0 if bay.side > 0 else PI).scaled(Vector3.ONE * SIZE), Vector3(bay.side * Yard.BAY_X, 0, bay.z))      # +x leads away from the belt
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := _ground(at.origin) / SIZE
	_box(Vector3(.10, y - .06, 0), Vector3(2.30, .24, Yard.BAY / SIZE - .10), Color("77736a"), 5)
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
	const WIDE := 64
	const LONG := 32 * CLEATS
	var img := Image.create(WIDE, LONG, false, Image.FORMAT_RGB8)
	var glow := Image.create(WIDE, LONG, false, Image.FORMAT_RGB8)
	img.fill(Color("26282a"))
	for k in CLEATS:
		img.fill_rect(Rect2i(0, k * 32, WIDE, 4), Color("55585a"))
	for x in range(6, WIDE - 6):      # an arrow, which points where the belt goes
		var tip := 62 - absi(x - WIDE / 2)
		for y in range(tip, tip + 13):
			img.set_pixel(x, y, Color("d98a1f"))
			glow.set_pixel(x, y, Color("d98a1f"))
	for i in [img, glow]:
		i.generate_mipmaps()
	_belt = StandardMaterial3D.new()
	_belt.albedo_texture = ImageTexture.create_from_image(img)
	_belt.emission_enabled = true
	_belt.emission_texture = ImageTexture.create_from_image(glow)
	_belt.emission_energy_multiplier = .35
	_belt.roughness = .85
	_belt.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var lights := Image.create(4, 64, false, Image.FORMAT_RGB8)
	lights.fill(Color("3a2408"))
	lights.fill_rect(Rect2i(0, 0, 4, 18), Color("ffa63d"))
	lights.generate_mipmaps()
	_chase = StandardMaterial3D.new()
	_chase.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chase.albedo_texture = ImageTexture.create_from_image(lights)
	_chase.albedo_color = Color(1.6, 1.6, 1.6)
	_strip(_belt, Vector3(-HALF, 0, 0), Vector3(HALF, 0, 0), Vector3.UP)
	for s in [-1, 1]:      # on the outer face of the frame
		var foot := Vector3(s * .556 * SIZE, -.10 * SIZE, 0)
		var top := foot + Vector3(0, .07 * SIZE, 0)
		_strip(_chase, top if s > 0 else foot, foot if s > 0 else top, Vector3(s, 0, 0))


## A strip along the whole belt, between two places in its cross-section.
func _strip(mat: Material, left: Vector3, right: Vector3, normal: Vector3) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for along: float in _cuts:
		var at := on_line(along)
		for side in 2:
			st.set_normal(at.basis * normal)
			st.set_uv(Vector2(side, along / REPEAT))
			st.add_vertex(at * [left, right][side])
	for k in _cuts.size() - 1:
		for i in [0, 1, 2, 1, 3, 2]:
			st.add_index(k * 2 + i)
	var n := MeshInstance3D.new()
	n.mesh = st.commit()
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
