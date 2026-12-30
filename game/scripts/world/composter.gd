class_name Composter
extends Plant
## The Composter-Digester, between the sorting line and the Reclaimer: a screw brings the organics from their gate, a drum
## turns while a batch runs, its gas gathers in a dome, and the bricks wait on a rack.

const AT := Vector3(-3.3, 1.55, .05)       ## middle of the drum
const GREEN := Color("3f5e22")

var _drum: MeshInstance3D
var _screw: MeshInstance3D


func _init() -> void:
	id = "composter"
	rack = Vector3(-3.3, .22, -1.42)
	size = Vector3(.25, .19, .42)
	out = AT + Vector3(0, -.35, -.9)
	top = AT + Vector3(0, 1.3, 0)


func _work(dt: float) -> void:
	_drum.rotation.z += dt * 1.1
	_screw.rotation.z -= dt * 4.0


func _build() -> void:
	var foot := _foot(AT)
	# The drum, with ribs that show that it turns.
	_tube(Vector3.ZERO, .56, 1.5, GREEN, 0)
	_tube(Vector3(0, 0, -.76), .53, .02, DARK, 4)      # a dull lid, as the robot's lamp shines right at it
	for z in [-.55, .55]:
		_tube(Vector3(0, 0, z), .61, .12, FRAME)
	for k in 6:
		var turn := Basis(Vector3.BACK, TAU * k / 6)
		_bar(Transform3D(turn, turn * Vector3(0, .58, 0)), Vector3(.10, .07, .92), FRAME if k else Color("d9a53c"), 2 if k else 0)
		_bar(Transform3D(turn, turn * Vector3(0, .30, -.78)), Vector3(.08, .36, .05), GREEN if k else Color("d9a53c"), 0)
	_drum = _show(AT)
	# The screw that feeds it, from below the gate of the organics.
	var from: float = line.gate_z("organics") - .3
	var to := AT.z - .7
	_tube(Vector3.ZERO, .05, to - from, DARK)
	for k in 10:
		_bar(Transform3D(Basis(Vector3.BACK, k * 1.1), Vector3(0, 0, lerpf(from - to, to - from, (k + .5) / 10) * .5)), Vector3(.24, .05, .10), FRAME)
	_screw = _show(Vector3(-4.12, .20, (from + to) * .5), false)
	# All that stands still.
	for s in [-1, 1]:
		_box(Vector3(-4.12 + s * .16, .18, (from + to) * .5), Vector3(.04, .20, to - from), GREEN, 0)
		for z in [-.55, .55]:
			_box(Vector3(AT.x + s * .42, (foot + 1.15) * .5, AT.z + z), Vector3(.12, 1.15 - foot, .16), FRAME)
	_box(Vector3(-4.12, .06, (from + to) * .5), Vector3(.36, .04, to - from), DARK)
	_box(Vector3(-4.0, .75, to + .08), Vector3(.34, 1.1, .30), GREEN, 0)      # lifts them into the drum
	_box(Vector3(-3.75, 1.25, to + .08), Vector3(.5, .26, .30), GREEN, 0)
	for z in [-.55, .55]:
		_box(Vector3(AT.x, .98, AT.z + z), Vector3(1.0, .12, .20), DARK, 4)
	# The dome for the gas, on a neck above the drum.
	_box(Vector3(AT.x, 2.22, AT.z + .55), Vector3(.24, .24, .20), FRAME)
	_tube(Vector3(AT.x, 2.40, AT.z + .25), .54, .16, FRAME, 2, true)
	_dome(Vector3(AT.x, 2.46, AT.z + .25), .50, .50, Color("8fa066"))
	# The rack.
	var rows := ceili(float(Data.machines[id].storage) / ROW)
	var wide := ROW * (size.x + .03) + .06
	for r in rows:
		_box(Vector3(rack.x, rack.y + r * (size.y + ROWS) - size.y * .5 - .03, rack.z), Vector3(wide, .03, size.z + .04), DARK)
	for s in [-1, 1]:
		var high := rack.y + rows * (size.y + ROWS)
		_box(Vector3(rack.x + s * (wide * .5 + .02), (foot + high) * .5, rack.z), Vector3(.05, high - foot, size.z + .06), FRAME)
	# The post of the light.
	_box(Vector3(-2.62, (foot + 2.3) * .5, -.75), Vector3(.07, 2.3 - foot, .07), FRAME)
	_show()
	_lamp(Vector3(-2.62, 2.4, -.75))
	_box(Vector3.ZERO, size, Color("5b4a2a"), 11)
	_box(Vector3(0, 0, -size.z * .5), Vector3(size.x * .5, size.y * .5, .02), GREEN, 0)      # its stamp
	_pool()
