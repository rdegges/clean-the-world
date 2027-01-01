class_name PickerRig
extends RefCounted
## All points below are in the Picker's local space. See picker_dims in robots.py.
## Inventory belongs to Bot. One visible lift represents a batch of simultaneous arrivals.

var charge := 0.0
var solar := 0
var _sample := 0.0
var _sky := false
var _scale := 1.0
var _floor := 0.0
var _rim := 0.0
var _parts: Dictionary
var _piece: MeshInstance3D
var _gauge: MeshInstance3D
var _pile: MeshInstance3D
var _phase := 1.0
var _pending := -1
var _fill := 0.0
static var _scrap := {}


func mount(model: Node3D, parts: Dictionary, tier: int) -> void:
	_parts = parts
	_scale = [1.0, 1.18, 1.40, 1.70][tier]
	_floor = .32 + .005 * tier
	_rim = _floor + .34 + .045 * tier + .013 * Game.rank("s_bin")
	solar = Game.rank("s_solar")
	charge = minf(charge, reserve())
	_sample = 0
	_phase = 1
	_pending = -1
	_piece = MeshInstance3D.new()
	model.add_child(_piece)
	_piece.scale = Vector3.ONE * 1.65 * _scale
	_piece.visible = false
	var cargo := Mats.model(RobotParts.DIR + "picker_cargo.glb")
	model.add_child(cargo)
	_pile = cargo.find_child("Body", true, false)
	_gauge = cargo.find_child("Gauge", true, false)
	_pile.visible = false
	_gauge.visible = false
	_gauge.position = Vector3(-.078, _floor - .061, -.41) * _scale


func reserve() -> float:
	return 0.0 if solar == 0 else 6.0 + 12.0 * maxi(0, solar - 2)


func power(dt: float, sky: bool, heal: float) -> void:
	var rate := (1.0 if solar == 1 else 2.0) * (.3 + .7 * heal)
	charge = clampf(charge + dt * (rate if sky else -1.0), 0, reserve())


func boost() -> float:
	return 1.0 + (.05 * solar if charge > 0 else 0.0)


func mouth() -> Vector3:
	return Vector3(0, _rim + .04, .10) * _scale


func grip() -> Vector3:
	return Vector3(0, .09, -.58) * _scale


func pickup(material: int) -> void:
	_pending = material


func tick(bot: Node3D, dt: float, fill: float) -> void:
	if solar:
		_sample -= dt
		if _sample <= 0:
			_sample = 1.0
			var start := bot.global_position + Vector3.UP * (_rim + .06) * _scale
			var ray := PhysicsRayQueryParameters3D.create(start, start + Vector3.UP * 60, 1)
			_sky = bot.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		power(dt, _sky, bot.world.heal)
		_gauge.visible = charge > 0
		_gauge.scale = Vector3(maxf(.01, charge / reserve()), 1, 1) * _scale
	if _phase >= 1 and _pending >= 0 and fill > 0:
		if not _scrap.has(_pending):
			_scrap[_pending] = Mats.mesh(RobotParts.DIR + "scrap_%s.glb" % Data.MATERIALS[_pending])
		_piece.mesh = _scrap[_pending]
		_pending = -1
		_phase = 0
	if fill <= 0 and _phase < 1:
		_pose(1.0)
	if fill <= 0:
		_pending = -1
		_phase = 1
	if _phase < 1:
		_phase = minf(1, _phase + dt * 1.45 * minf(2, Game.stat.bot_speed))
		_pose(_phase)
	if _phase >= .72 or fill < _fill:
		_fill = fill
	_pile.visible = _fill > 0
	if _pile.visible:
		_pile.scale = Vector3(.83, (_rim - _floor) * _fill / .36, .83) * _scale
		_pile.position = Vector3(0, _floor, -.08) * _scale


## Rotate a link onto the desired line and extend only along its piston axis.
static func _link(neutral: Vector3, target: Vector3) -> Basis:
	var axis := neutral.normalized()
	var stretch := target.length() / neutral.length() - 1.0
	var extension := Basis(Vector3.RIGHT + axis * axis.x * stretch, Vector3.UP + axis * axis.y * stretch, Vector3.BACK + axis * axis.z * stretch)
	return Basis(Quaternion(axis, target.normalized())) * extension


func _pose(u: float) -> void:
	var up := smoothstep(.12, .45, u)
	var back := smoothstep(.43, .65, u) * (1.0 - smoothstep(.74, .89, u))
	var release := smoothstep(.64, .74, u)
	var rest := maxf(1.0 - smoothstep(0, .12, u), smoothstep(.88, 1, u))
	var pos := Vector3(0, lerpf(.09, _rim + .12, up), lerpf(-.58, .10, back))
	_piece.visible = u < .74
	_piece.position = (pos - Vector3.UP * .20 * release * release) * _scale
	for side: int in [-1, 1]:
		var suffix := "L" if side < 0 else "R"
		var lift: Node3D = _parts["Lift" + suffix]
		var reach: Node3D = _parts["Reach" + suffix]
		var claw: Node3D = _parts["Claw" + suffix]
		# Raise the elbow outside the side wall before the wrist crosses the rim.
		var start := lift.position
		var elbow := Vector3(side * .37, lerpf(.40, _rim + .06, up), -.38 + .19 * back) * _scale
		var wrist := (pos + Vector3(side * (.10 + .085 * release), .115, 0)) * _scale
		elbow = elbow.lerp(start + reach.position, rest)
		wrist = wrist.lerp(start + reach.position + claw.position, rest)
		var upper := _link(reach.position, elbow - start)
		var lower := _link(claw.position, wrist - elbow)
		lift.basis = upper
		reach.basis = upper.inverse() * lower
		claw.basis = lower.inverse()
