class_name HopperFull
extends Node
## The moment the hopper fills up, and what shows it until it is emptied: the load hops, the exhausts blow a horn,
## the tail lights blink amber. LoadPile rocks the pieces on top and the Hud pulses the way home while `on` is true.

signal filled

const REARM := .9              ## the load must fall below this share before the horn sounds again
const BLINK := .7              ## seconds from one flash of the tail lights to the next
const LIT := Color(2.4, .85, .04)       ## above 1, so that it glows
const DARK := Color(.12, .05, .01)
## Right tail light of each hopper tier, from the hopper's origin, and its size. They cover the red ones of tools/blender/robots.py.
const TAIL := [Vector3(.28, .46, .507), Vector3(.340, .528, .637), Vector3(.348, .616, .717), Vector3(.414, .704, .797), Vector3(.537, .786, .877)]
const TAIL_SIZE := [Vector3(.11, .06, .03), Vector3(.13, .065, .03), Vector3(.13, .065, .03), Vector3(.13, .065, .03), Vector3(.22, .085, .03)]
## Tip of the right outer exhaust of each body tier, from the torso's origin.
const EXHAUST := [Vector3(.37, 1.09, .37), Vector3(.41, 1.26, .38), Vector3(.48, 1.38, .43), Vector3(.55, 1.53, .49), Vector3(.63, 1.68, .55)]

var player: Player
var on := false
var _armed := true
var _again := 0.0              ## until the second rumble
var _t := 0.0
var _mat := StandardMaterial3D.new()
var _glow := OmniLight3D.new()
var _lamps: Array[MeshInstance3D] = []


func _init() -> void:
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.light_color = Color(1, .55, .12)
	_glow.omni_range = 1.6
	_glow.light_energy = .9
	_glow.visible = false


func _exit_tree() -> void:
	if not _glow.is_inside_tree():
		_glow.queue_free()


## The rig has built its model anew: put the lamps on the new hopper. The old ones went with the old one.
func mount(hopper: Node3D, tier: int) -> void:
	if _glow.get_parent():
		_glow.get_parent().remove_child(_glow)
	_lamps.clear()
	var at: Vector3 = TAIL[tier]
	var box := BoxMesh.new()
	box.size = TAIL_SIZE[tier]
	box.material = _mat
	for s in [-1, 1]:
		var m := MeshInstance3D.new()
		m.mesh = box
		m.position = at * Vector3(s, 1, 1)
		m.visible = on
		hopper.add_child(m)
		_lamps.append(m)
	hopper.add_child(_glow)
	_glow.position = Vector3(0, at.y, at.z + .3)


func _process(dt: float) -> void:
	var share := player.carried / maxf(1, player.capacity())
	var now := share >= 1.0 and not player.dead
	if now != on:
		on = now
		_t = 0.0
		for m in _lamps:
			m.visible = on
	if on and _armed:
		_armed = false
		_announce()
	elif share < REARM and not player.unloader.busy():      # an armful that goes back into the hopper is no new load
		_armed = true
	if _again > 0:
		_again -= dt
		if _again <= 0:
			player.seat.rumble(.6, .5, .22)
	_t += dt
	var lit := on and fmod(_t, BLINK) < BLINK * .55
	_mat.albedo_color = LIT if lit else DARK
	_glow.visible = lit


func _announce() -> void:
	filled.emit()
	player.rig.bounce_load()
	Sfx.play("hopper_full", -5)
	player.seat.rumble(.3, .9, .12)      # the clank, then the horn
	_again = .24
	var torso: Node3D = player.rig.parts.Torso
	var tip: Vector3 = EXHAUST[player.rig.tiers.body]
	for s in [-1, 1]:
		player.world.fx._fire("dust", torso.to_global(tip * Vector3(s, 1, 1)), .5 * player.rig.size)
