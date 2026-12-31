class_name SchoolSolar
extends RestorationSite
## School w31732607. The north wall runs from (-136.6, 2616) to (-80.8, 2637.2).
## The baked roof sits 13.4 m above the highest corner. Local +Z points into the school.

const NEED := {"glass_furnace": 10, "foundry": 5, "disassembler": 3}
const RATE := 2.0
const ROOF := 54.14
const FRAME := Color("bcc9cc")
const CELL := Color("174476")

var rows: Array[MeshInstance3D] = []
var lamps: MeshInstance3D


func _ready() -> void:
	position = Vector3(-107.3, 37.5, 2623)
	rotation.y = -atan2(21.2, 55.8)
	setup("school_solar", NEED, "solar", "School solar", "Switch on school solar")
	_model()
	if job.on:
		_light(false)


func status() -> String:
	if job.on:
		return "School solar  +%d W/s" % RATE
	if ready_to_build():
		return "School solar  ·  Switch on"
	return "Needed  ·  %d glass  ·  %d ingots  ·  %d parts" % [remaining("glass_furnace"), remaining("foundry"), remaining("disassembler")]


func activate(p: Player) -> void:
	var watch := world.players.size() == 1 and not p.flight
	if watch:
		CamFlight.start(p, 5.0, func(u: float) -> Transform3D:
			var at := to_global(Vector3(lerpf(-5, 5, u), 43.5, -9))
			var target := to_global(Vector3(0, ROOF - position.y, 14))
			return Transform3D(Basis.looking_at(target - at), at))
	_light(true, 1.25 if watch else 0.0)


func _light(animate: bool, delay := 0.0) -> void:
	for i in rows.size():
		var row := rows[i]
		row.visible = true
		if animate:
			row.rotation.x = 0
			row.scale.z = .02
			create_tween().tween_property(row, "scale:z", 1.0, .65).set_delay(delay + i * .23)
			create_tween().tween_property(row, "rotation:x", .42, .65).set_delay(delay + i * .23).set_trans(Tween.TRANS_SINE)
		else:
			row.rotation.x = .42
	if animate:
		create_tween().tween_callback(lamps.show).set_delay(delay + 1.5)
	else:
		lamps.show()


func _finish(st: SurfaceTool, glow := false) -> MeshInstance3D:
	st.index()
	var n := MeshInstance3D.new()
	n.mesh = st.commit()
	if glow:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("ffdb89")
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 2.5
		n.material_override = m
	else:
		n.material_override = Mats.surf()
	n.visibility_range_end = 460
	add_child(n)
	return n


func _model() -> void:
	var top := ROOF - position.y
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Mats.box(st, Vector3(0, .4, 0), Vector3(.32, 4, .32), FRAME)
	Mats.box(st, Vector3(0, 1.6, 0), Vector3(1.2, 1.5, .65), Color("da962e"))
	Mats.box(st, Vector3(0, 1.6, -.34), Vector3(.86, 1.1, .08), Color("193848"))
	for i in 4:
		var z := 7.0 + i * 5
		for x in range(-20, 21, 5):
			Mats.box(st, Vector3(x, top + .72, z), Vector3(.18, 1.44, .18), FRAME)
		Mats.box(st, Vector3(0, top + 1.44, z), Vector3(42, .14, .18), FRAME)
	_finish(st)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 14:
		var x := (i - 6.5) * 3
		Mats.box(st, Vector3(x, 0, 0), Vector3(2.96, .13, 3.8), FRAME)
		for col in 4:
			for line in 5:
				Mats.box(st, Vector3(x + (col - 1.5) * .72, .073, (line - 2) * .74), Vector3(.69, .02, .71), CELL)
	var first := _finish(st)
	for i in 4:
		var row := first if i == 0 else first.duplicate() as MeshInstance3D
		if i:
			add_child(row)
		row.position = Vector3(0, top + 1.55, 7 + i * 5)
		row.visible = false
		rows.append(row)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 2:
		for j in 19:
			var x := (j - 9) * Vector2(55.8, 21.2).length() / 19 - .03
			Mats.box(st, Vector3(x, top - 4.25 - i * 3.2, 3.83), Vector3(1.08, 1.48, .025), Color.WHITE)
	Mats.box(st, Vector3(0, 1.8, -.4), Vector3(.5, .18, .08), Color.WHITE)
	lamps = _finish(st, true)
	lamps.hide()
