class_name Shredder
extends Plant
## The Shredder, at the gate of the polymers: a wide funnel over two toothed shafts, which turn against each other while a batch
## runs. The flakes come out as strapped bales.

const BLUE := Color("2f5f96")

var _shafts: Array[MeshInstance3D] = []


func _init() -> void:
	id = "shredder"
	top = Vector3(0, 3.0, 0)
	tone = 1.5


func _work(dt: float) -> void:
	_shafts[0].rotation.z += dt * 5.0
	_shafts[1].rotation.z -= dt * 5.0


func _build() -> void:
	var foot := _foot(Vector3.ZERO)
	_add_rack()
	_box(Vector3(0, (foot + 1.15) * .5, 0), Vector3(1.10, 1.15 - foot, .84), BLUE, 0)
	_box(Vector3(0, 1.18, 0), Vector3(1.18, .08, .92), FRAME)
	for k in 4:      # warning stripes
		_box(Vector3(.56, .98, -.30 + k * .20), Vector3(.02, .14, .10), Color("d9a53c"), 0)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_box(Vector3(x * .52, 1.52, z * .40), Vector3(.08, .66, .08), FRAME)
	# The funnel: four walls that lean outwards.
	for s in [-1, 1]:
		_bar(Transform3D(Basis(Vector3.BACK, -s * .45), Vector3(s * .66, 2.12, 0)), Vector3(.05, .72, 1.0), BLUE, 0)
		_bar(Transform3D(Basis(Vector3.RIGHT, s * .22), Vector3(0, 2.12, s * .48)), Vector3(1.38, .70, .05), BLUE, 0)
	_chute("polymers", Vector3(-.50, .95, 0), Data.STREAMS.polymers.color)
	_post(Vector3(.70, 2.6, .52), .07)
	_show()
	for s in [-1, 1]:
		_tube(Vector3.ZERO, .10, .80, DARK)
		for k in 5:
			for j in 3:
				var turn := Basis(Vector3.BACK, TAU * j / 3 + k * .5)
				_bar(Transform3D(turn, turn * Vector3(0, .14, 0) + Vector3(0, 0, -.32 + k * .16)), Vector3(.09, .16, .08), FRAME)
		_shafts.append(_show(Vector3(s * .25, 1.50, 0), false))
	_lamp(Vector3(.70, 2.7, .52))
	_box(Vector3.ZERO, size, Color("4f8fd0"), 3)
	for x in [-.11, .11]:
		_box(Vector3(x, 0, 0), Vector3(.03, size.y + .012, size.z + .012), DARK, 4)
	_box(Vector3(size.x * .5, 0, 0), Vector3(.012, size.y * .5, size.z * .5), Color("bcd8ee"), 3)
	_pool()
