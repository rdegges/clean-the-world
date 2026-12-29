class_name HitSpots
extends RefCounted
## The bright spot where something was struck. The shader lights only what is around the contact point, so a punch
## on a bus stays a punch. An item carries the number of its spot in its custom data, next to the survey mark.

const MAX := 64                      ## same as hit_at[] in surf_body.gdshaderinc
const LIFE := .22

var _at := PackedVector4Array()      ## contact point in the world, and how bright it still is
var _local := PackedVector3Array()   ## the same point on the model, because a blow often knocks the item over
var _slot := {}                      ## item -> its spot
var _next := 0


func _init() -> void:
	_at.resize(MAX)
	_local.resize(MAX)


## A new hit moves the spot of an item. With more than MAX at once the oldest one goes dark early.
func add(i: int, at: Vector3, x: Transform3D) -> void:
	if not _slot.has(i):
		_slot[i] = _next
		_next = (_next + 1) % MAX
	_local[_slot[i]] = x.affine_inverse() * at
	follow(i, x, 1.0)


## x: where the item is now. k: brightness, 1 to 0.
func follow(i: int, x: Transform3D, k: float) -> void:
	var at := x * _local[_slot[i]]
	_at[_slot[i]] = Vector4(at.x, at.y, at.z, k)


func drop(i: int) -> void:
	_slot.erase(i)


## INSTANCE_CUSTOM.y: the survey glow alone (0 to < 1), or minus the spot number (from 1) plus that glow.
func code(i: int, glow: float) -> float:
	return glow - (_slot[i] + 1) if _slot.has(i) else glow


func upload() -> void:
	for key in ["trash", "crust"]:
		Mats.surf(key).set_shader_parameter("hit_at", _at)
