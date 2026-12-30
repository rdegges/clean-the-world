class_name Foundry
extends Plant
## The Foundry, behind the gates of the two metals: a round furnace with a tall chimney. A crucible above it rocks and glows while a
## batch melts.

const Z := -2.2
const RUST := Color("7c4526")
const HOT := Color("ff7a1e")

var _crucible: MeshInstance3D
var _melt: MeshInstance3D
var _t := 0.0


func _init() -> void:
	id = "foundry"
	out = Vector3(-5.9, .55, Z)
	top = Vector3(BACK, 3.2, Z)
	tone = .8


func _work(dt: float) -> void:
	_t += dt
	_crucible.rotation.x = sin(_t * 1.3) * .30
	_melt.scale = Vector3.ONE * (1.0 + sin(_t * 7.0) * .02)


func _on_state() -> void:
	_melt.visible = state == RUNS


func _build() -> void:
	var foot := _foot(Vector3(BACK, 0, Z))
	_rack_below(-3.9)
	_box(Vector3(BACK, (foot + .35) * .5, Z), Vector3(1.15, .35 - foot, 1.25), DARK, 5)
	_tube(Vector3(BACK, .95, Z), .52, 1.2, RUST, 0, true)
	for y in [.45, 1.0, 1.52]:
		_tube(Vector3(BACK, y, Z), .56, .09, FRAME, 2, true)
	_box(Vector3(BACK + .50, .80, Z), Vector3(.12, .42, .52), DARK)      # the frame of its door
	# The chimney, higher than everything around it.
	_tube(Vector3(BACK - .38, 2.3, Z + .42), .15, 3.4, FRAME, 2, true)
	for y in [2.2, 3.9]:
		_tube(Vector3(BACK - .38, y, Z + .42), .19, .10, RUST, 0, true)
	# The yoke of the crucible.
	for s in [-1, 1]:
		_post(Vector3(BACK + .15, 2.45, Z + s * .60), .09)
	_tube(Vector3(BACK + .15, 2.30, Z), .04, 1.2, DARK)
	_chute("steel", Vector3(-6.0, .95, Z - .45), Data.STREAMS.steel.color)
	_chute("nonferrous", Vector3(-6.0, .95, Z + .10), Data.STREAMS.nonferrous.color)
	_post(Vector3(-5.80, 2.5, Z + .72), .07)
	_show()
	_cone(Vector3(0, -.12, 0), .40, .27, .55, DARK, 2)
	_tube(Vector3(0, .14, 0), .43, .07, FRAME, 2, true)
	_tube(Vector3(0, .165, 0), .34, .04, Color("a8431a"), 0, true, .56)
	_crucible = _show(Vector3(BACK + .15, 2.30, Z))
	_box(Vector3.ZERO, Vector3(.04, .28, .38), HOT, 0, .72)
	_melt = _show(Vector3(BACK + .56, .80, Z), false)
	_lamp(Vector3(-5.80, 2.6, Z + .72))
	# An ingot: narrower at the top.
	_box(Vector3(0, -size.y * .25, 0), Vector3(size.x, size.y * .5, size.z), Color("9aa5b0"))
	_box(Vector3(0, size.y * .25, 0), Vector3(size.x * .86, size.y * .5, size.z * .74), Color("c3ccd4"))
	_box(Vector3(size.x * .5, -size.y * .25, 0), Vector3(.02, size.y * .28, size.z * .5), Data.STREAMS.nonferrous.color, 0)
	_pool()
