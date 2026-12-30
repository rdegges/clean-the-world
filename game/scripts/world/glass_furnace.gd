class_name GlassFurnace
extends Plant
## The Glass Furnace, at the gate of the glass: a brick kiln shaped like a beehive. Its window glows while a batch melts, and a blob
## of glass turns on a pipe in front of it.

const CLAY := Color("a0573c")
const HOT := Color("ffb14a")

var _pipe: MeshInstance3D
var _window: MeshInstance3D


func _init() -> void:
	id = "glass_furnace"
	top = Vector3(0, 2.9, 0)
	tone = 1.8


func _work(dt: float) -> void:
	_pipe.rotation.z += dt * 2.4


func _on_state() -> void:
	_window.visible = state == RUNS


func _build() -> void:
	var foot := _foot(Vector3.ZERO)
	_add_rack()
	_tube(Vector3(0, (foot + 1.3) * .5, 0), .60, 1.3 - foot, CLAY, 7, true)
	_tube(Vector3(0, 1.30, 0), .64, .10, FRAME, 2, true)
	_dome(Vector3(0, 1.34, 0), .59, 1.05, CLAY, 7)
	_tube(Vector3(0, 2.50, 0), .17, .50, CLAY, 7, true)
	_tube(Vector3(0, 2.76, 0), .21, .08, FRAME, 2, true)
	_box(Vector3(.60, .95, 0), Vector3(.10, .50, .50), DARK)
	# The rest of the pipe, high enough to see over the rack.
	for z in [-.50, .62]:
		_post(Vector3(.64, 1.62, z), .06)
	_chute("glass", Vector3(-.50, .85, 0), Data.STREAMS.glass.color)
	_post(Vector3(.64, 2.6, .62), .07)
	_show()
	_tube(Vector3(0, 0, .05), .025, 1.30, FRAME)
	var blob := SphereMesh.new()
	blob.radius = .17
	blob.height = .40
	blob.radial_segments = 12
	blob.rings = 6
	_add(blob, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(.02, 0, -.30)), Color("7fd6b4"), 0, .60)
	_pipe = _show(Vector3(.64, 1.68, 0), false)
	_box(Vector3.ZERO, Vector3(.04, .36, .36), HOT, 0, .72)
	_window = _show(Vector3(.65, .95, 0), false)
	_lamp(Vector3(.64, 2.7, .62))
	_box(Vector3.ZERO, size, Color("7fd6b4"), 0, .45)
	_box(Vector3(size.x * .5, 0, 0), Vector3(.012, size.y * .6, size.z * .6), Color("bff5e0"), 0, .53)      # the light inside
	_pool()
