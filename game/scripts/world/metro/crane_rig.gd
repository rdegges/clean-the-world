class_name CraneRig
extends Node3D
## The model of a tower crane and how it moves. Crane decides what it does. The origin is on the ground in the middle of the mast.
## The arm points to -Z of its head. Everything is built here from beams, in the look of the other models.

const HIGH := 25.0                   ## the arm above the ground, m
const ARM := 24.5
const BACK := 8.0
const HALF := .85                    ## from the middle of the mast to its corner posts
const PAINT := Color("c9902f")
const FADED := Color("9c7434")
const STEEL := Color("5d6162")
const DARK := Color("2f3436")
const REST := 6.0                    ## the claw hangs this far below the arm while it swings, m
const PRONGS := 5
const LAMPS := {"off": Color(.9, .12, .06), "ready": Color(1, .62, .12), "on": Color(.35, 1, .3)}

var yaw := 0.0
var out := 8.0                       ## from the mast to the trolley, m
var low := REST                      ## from the arm down to the claw, m
var open := 1.0                      ## the claw: 0 = shut

var _head := Node3D.new()
var _trolley := Node3D.new()
var _claw := Node3D.new()
var _cable: MeshInstance3D
var _prongs: Array[Node3D] = []
var _cargo := Node3D.new()
var _lamp := StandardMaterial3D.new()
var _beacon := StandardMaterial3D.new()
var _swing := Vector2.ZERO           ## how far the claw hangs from below the trolley, m
var _speed := Vector2.ZERO
var _was := Vector2.INF
var _t := 0.0
var _on := false
var _st: SurfaceTool


func _ready() -> void:
	_mast()
	_head.position.y = HIGH
	add_child(_head)
	_build_head()
	_head.add_child(_trolley)
	_build_trolley()
	add_child(_claw)
	_build_claw()
	_claw.add_child(_cargo)
	for m: StandardMaterial3D in [_lamp, _beacon]:
		m.albedo_color = Color.BLACK
		m.emission_enabled = true
	_beacon.emission = Color(1, .1, .05)
	lamp("off")
	pose()


## Shows whether it has power: a lamp on the switch box, and a light on the top that blinks.
func lamp(state: String) -> void:
	_lamp.emission = LAMPS[state]
	_lamp.emission_energy_multiplier = 1.2 if state == "off" else 3.5
	_on = state == "on"
	_beacon.emission_energy_multiplier = 0.0


## Where the claw is, in the space of the crane.
func claw_at() -> Vector3:
	return _claw.position


## The yaw at which the arm is above a place.
static func toward(d: Vector3) -> float:
	return atan2(-d.x, -d.z)


func pose() -> void:
	_head.rotation.y = yaw
	_trolley.position.z = -out
	var at := Vector2(-sin(yaw), -cos(yaw)) * out
	_claw.position = Vector3(at.x + _swing.x, HIGH - low, at.y + _swing.y)
	_claw.rotation.y = yaw
	var top := Vector3(at.x, HIGH - .5, at.y)
	var end := _claw.position + Vector3(0, .9, 0)
	_cable.transform = _along(top, end)
	for p in _prongs:
		p.rotation.x = lerpf(.12, .95, open)


## The claw hangs on a rope, so it stays behind when the arm starts and swings on when it stops.
func tick(dt: float) -> void:
	dt = minf(dt, .05)
	var at := Vector2(-sin(yaw), -cos(yaw)) * out
	if _was.is_finite():
		_swing -= (at - _was) * .35
	_was = at
	_speed += (-_swing * 9.8 / maxf(4.0, low) * 1.6 - _speed * .9) * dt
	_swing = (_swing + _speed * dt).limit_length(2.5)
	_t += dt
	if _on:
		_beacon.emission_energy_multiplier = 6.0 if fmod(_t, 1.6) < .18 else 0.0
	pose()


## What the claw carries: [[mesh, scale], ...]. Empty = nothing.
func carry(pieces: Array) -> void:
	for c in _cargo.get_children():
		c.queue_free()
	for k in pieces.size():
		var m := MeshInstance3D.new()
		m.mesh = pieces[k][0]
		m.material_override = Mats.surf("trash")
		m.scale = Vector3.ONE * pieces[k][1]
		var box: AABB = m.mesh.get_aabb()
		m.rotation = Vector3(k * .7, k * 2.4, k * .5)
		m.position = Vector3(sin(k * 2.4), 0, cos(k * 2.4)) * .45 * minf(k, 1) + Vector3(0, -1.5 - k * .12, 0) - m.basis * box.get_center()
		_cargo.add_child(m)


# ---- model -------------------------------------------------------------------------------------
func _begin() -> void:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


func _end(on: Node3D, mat: Material = null, shadows := true) -> MeshInstance3D:
	_st.index()
	var n := MeshInstance3D.new()
	n.mesh = _st.commit()
	n.material_override = mat if mat else Mats.surf()
	if not shadows:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	on.add_child(n)
	return n


## A box of length 1 along y becomes a beam from a to b.
static func _along(a: Vector3, b: Vector3) -> Transform3D:
	var y := b - a
	var x := y.cross(Vector3.RIGHT if absf(y.normalized().x) < .8 else Vector3.UP).normalized()
	return Transform3D(Basis(x, y, x.cross(y).normalized()), (a + b) * .5)


func _beam(a: Vector3, b: Vector3, wide: float, color := PAINT, layer := 0) -> void:
	var at := _along(a, b)
	var long := a.distance_to(b)
	at.basis = Basis(at.basis.x, at.basis.y / long, at.basis.z)
	Mats.box(_st, Vector3.ZERO, Vector3(wide, long, wide), color, layer, .15, at)


func _mast() -> void:
	_begin()
	Mats.box(_st, Vector3(0, .1, 0), Vector3(3.4, .9, 3.4), Color("8b867c"), 5)
	var posts := [Vector3(-HALF, 0, -HALF), Vector3(HALF, 0, -HALF), Vector3(HALF, 0, HALF), Vector3(-HALF, 0, HALF)]
	for p: Vector3 in posts:
		_beam(p + Vector3(0, .3, 0), p + Vector3(0, HIGH - .8, 0), .2)
	var step := (HIGH - 1.4) / 12
	for k in 13:
		var y := .6 + k * step
		for s in 4:
			var a: Vector3 = posts[s]
			var b: Vector3 = posts[(s + 1) % 4]
			_beam(a + Vector3(0, y, 0), b + Vector3(0, y, 0), .11)
			if k < 12:
				var turn := (k + s) % 2 == 0
				_beam((a if turn else b) + Vector3(0, y, 0), (b if turn else a) + Vector3(0, y + step, 0), .09, FADED)
	for y in range(1, int(HIGH) - 1):      # the ladder
		_beam(Vector3(-.25, y, HALF - .2), Vector3(.25, y, HALF - .2), .05, STEEL, 2)
	# The switch box, where a robot pays for the power.
	Mats.box(_st, Vector3(0, 1.45, -1.35), Vector3(1.3, 1.9, .7), Color("4f6b63"))
	Mats.box(_st, Vector3(0, 1.55, -1.72), Vector3(1.0, 1.4, .05), Color("6d8a80"))
	Mats.box(_st, Vector3(.28, 1.4, -1.78), Vector3(.1, .34, .1), DARK, 2)
	_end(self)
	_begin()
	Mats.box(_st, Vector3(0, 2.52, -1.35), Vector3(.34, .24, .34), Color.WHITE)
	_end(self, _lamp, false)


func _build_head() -> void:
	_begin()
	Mats.box(_st, Vector3(0, -.55, 0), Vector3(2.3, .5, 2.3), STEEL, 2)
	Mats.box(_st, Vector3(0, 0, 0), Vector3(1.9, .7, 2.0), PAINT)
	# The cab hangs beside the arm.
	Mats.box(_st, Vector3(1.65, -.35, -1.0), Vector3(1.4, 1.9, 1.9), FADED)
	Mats.box(_st, Vector3(1.65, -.15, -1.97), Vector3(1.2, 1.2, .06), Color("20313a"), 1)
	Mats.box(_st, Vector3(2.37, -.15, -1.1), Vector3(.06, 1.1, 1.4), Color("20313a"), 1)
	# The arm has two rails below and one tube above, with struts between.
	var peak := Vector3(0, 5.2, .3)
	for x: float in [-.6, .6]:
		_beam(Vector3(x, .1, .6), Vector3(x, .1, -ARM), .17)
		_beam(Vector3(x, .1, .6), Vector3(x, .1, BACK), .2)
		_beam(Vector3(x, .3, .6), peak, .17)
		_beam(Vector3(x, .3, -.6), peak, .17)
	_beam(Vector3(0, 1.35, -.8), Vector3(0, 1.2, -ARM + .6), .15)
	var n := 14
	for k in n:
		var z := -1.0 - k * (ARM - 1.6) / n
		var far := z - (ARM - 1.6) / n
		_beam(Vector3(-.6, .1, z), Vector3(.6, .1, z), .09, FADED)
		for x: float in [-.6, .6]:
			_beam(Vector3(x, .1, z), Vector3(0, 1.3, (z + far) * .5), .08, FADED)
			_beam(Vector3(0, 1.3, (z + far) * .5), Vector3(x, .1, far), .08, FADED)
	for k in 5:
		_beam(Vector3(-.6, .1, 1.5 + k * 1.5), Vector3(.6, .1, 1.5 + k * 1.5), .1, FADED)
	_beam(peak, Vector3(0, 1.3, -ARM * .45), .07, DARK, 2)
	_beam(peak, Vector3(0, 1.3, -ARM * .86), .07, DARK, 2)
	for x: float in [-.5, .5]:
		_beam(peak, Vector3(x, .2, BACK - .4), .07, DARK, 2)
	for k in 3:
		Mats.box(_st, Vector3(0, -.55, BACK - .7 - k * .95), Vector3(1.7, 2.0, .8), Color("7d786f"), 5)
	Mats.box(_st, Vector3(0, .65, 3.2), Vector3(1.0, 1.0, 1.7), STEEL, 2)
	_end(_head)
	_begin()
	Mats.box(_st, peak + Vector3(0, .3, 0), Vector3(.3, .4, .3), Color.WHITE)
	Mats.box(_st, Vector3(0, 1.45, -ARM + .5), Vector3(.24, .3, .24), Color.WHITE)
	_end(_head, _beacon, false)


func _build_trolley() -> void:
	_begin()
	Mats.box(_st, Vector3(0, -.12, 0), Vector3(1.6, .28, 1.4), STEEL, 2)
	Mats.box(_st, Vector3(0, -.4, 0), Vector3(.7, .4, .5), DARK, 2)
	_end(_trolley)
	_begin()      # a length of 1 along y, which pose() stretches
	for x: float in [-.16, .16]:
		Mats.box(_st, Vector3(x, 0, 0), Vector3(.06, 1, .06), DARK, 2)
	_cable = _end(self, null, false)


func _build_claw() -> void:
	_begin()
	Mats.box(_st, Vector3(0, .65, 0), Vector3(.75, .7, .45), PAINT)
	Mats.box(_st, Vector3(0, .1, 0), Vector3(.95, .5, .95), STEEL, 2)
	_end(_claw)
	for k in PRONGS:
		var hinge := Node3D.new()
		hinge.rotation.y = TAU * k / PRONGS
		_claw.add_child(hinge)
		var p := Node3D.new()
		p.position = Vector3(0, -.05, .42)
		hinge.add_child(p)
		_begin()
		_beam(Vector3(0, .05, 0), Vector3(0, -.75, .75), .3, FADED)
		_beam(Vector3(0, -.7, .73), Vector3(0, -1.7, .5), .26, FADED)
		_beam(Vector3(0, -1.65, .52), Vector3(0, -2.2, .02), .17, STEEL, 2)
		_end(p, null, k == 0)
		_prongs.append(p)
