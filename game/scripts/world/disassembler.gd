class_name Disassembler
extends Plant
## The Disassembler, at the end of the line: a workbench under a yellow robot arm, which reaches from the scrap to the crates while a
## batch runs.

const Z := 1.7
const YELLOW := Color("d9a12c")
const BOARD := Color("2f7a4a")

var _arm: MeshInstance3D
var _t := 0.0


func _init() -> void:
	id = "disassembler"
	out = Vector3(-5.9, .55, Z - .6)
	top = Vector3(BACK, 3.0, Z)
	tone = 1.0


func _work(dt: float) -> void:
	_t += dt
	_arm.rotation.y = sin(_t * 1.1) * 1.0
	_arm.position.y = 1.02 - absf(sin(_t * 2.2)) * .07


func _build() -> void:
	var foot := _foot(Vector3(BACK, 0, Z))
	_rack_below(-.9)
	# The bench, with boards that wait on it.
	_box(Vector3(BACK, .92, Z), Vector3(1.10, .10, 1.60), FRAME)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_box(Vector3(BACK + x * .46, (foot + .9) * .5, Z + z * .70), Vector3(.10, .9 - foot, .10), DARK)
	for q in [[.25, -.55, .3], [-.1, -.35, 1.1], [.30, .45, .7], [.05, .62, .1]]:
		_bar(Transform3D(Basis(Vector3.UP, q[2]), Vector3(BACK + q[0], 1.0, Z + q[1])), Vector3(.30, .04, .20), BOARD, 3)
		_bar(Transform3D(Basis(Vector3.UP, q[2]), Vector3(BACK + q[0], 1.03, Z + q[1])), Vector3(.08, .05, .08), DARK, 3)
	# A screen on the wall behind it.
	_box(Vector3(BACK - .52, 1.55, Z), Vector3(.06, 1.2, .10), FRAME)
	_box(Vector3(BACK - .46, 1.90, Z), Vector3(.08, .56, .90), DARK)
	_box(Vector3(BACK - .41, 1.90, Z), Vector3(.02, .44, .78), Color("3f9c8c"), 0, .56)
	# E-waste rides from its gate to the bench.
	_chute("ewaste", Vector3(-5.92, .97, Z - .70), Data.STREAMS.ewaste.color)
	_post(Vector3(-5.80, 2.5, Z + .82), .07)
	_show()
	# The arm: it turns on its foot.
	_tube(Vector3(0, .12, 0), .20, .24, DARK, 2, true)
	_bar(Transform3D(Basis(Vector3.BACK, .22), Vector3(-.10, .74, 0)), Vector3(.17, 1.10, .17), YELLOW, 0)
	_tube(Vector3(-.22, 1.28, 0), .15, .30, DARK)
	_bar(Transform3D(Basis(Vector3.BACK, 1.02), Vector3(.18, 1.50, 0)), Vector3(.13, .95, .13), YELLOW, 0)
	_tube(Vector3(.56, 1.72, 0), .10, .22, DARK)
	_box(Vector3(.58, 1.38, 0), Vector3(.10, .62, .10), YELLOW, 0)
	for s in [-1, 1]:
		_bar(Transform3D(Basis(Vector3.RIGHT, s * .25), Vector3(.58, 1.0, s * .08)), Vector3(.06, .24, .04), FRAME)
	_arm = _show(Vector3(BACK - .22, 1.02, Z))
	_lamp(Vector3(-5.80, 2.6, Z + .82))
	# A crate with sorted parts on top.
	_box(Vector3(0, -.02, 0), Vector3(size.x, size.y - .04, size.z), Color("4a4f45"), 3)
	_box(Vector3(size.x * .5, -.02, 0), Vector3(.015, size.y * .4, size.z * .7), YELLOW, 0)
	for k in 4:
		_box(Vector3(-.14 + k * .095, size.y * .5 - .025, (.03 if k % 2 else -.03)), Vector3(.07, .05, .10), [BOARD, YELLOW, Color("b57d52"), FRAME][k], 2)
	_pool()
