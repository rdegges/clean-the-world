class_name PlantArrival
extends Node3D
## The show when a machine is built: its parts drop into the bay and are welded together, then the light turns green and the machine
## turns over once. Only for show: Compound counts the machine from the moment it is paid for.
## Plant.arrive() starts it. The parts are copies, and the machine itself is hidden until the last one is in place.

const BUILD := 2.5                         ## seconds until the machine stands there
const TEST := 1.2                          ## and then its first turns, under a green light
const FIRST := .35                         ## the first part lands
const LAST := 2.35                         ## and the last one, the light
const FALL := .42                          ## seconds in the air
const DROP := 2.6                          ## metres
const WELD := .14                          ## seconds between two flashes
const ARC := Color(.62, .82, 1)

var plant: Plant
var done := false                          ## all parts are in place
var _t := 0.0
var _begun := false
var _parts: Array[Dictionary] = []         ## {"n", "home", "middle", "seam", "low": near the ground, "lands", "tilt", "down"}
var _landed := 0
var _weld := 0.0
var _arc := OmniLight3D.new()


func _init(of: Plant, wait := 0.0) -> void:
	plant = of
	transform = of.transform
	_t = -wait


func _ready() -> void:
	_arc.light_color = ARC
	_arc.omni_range = 5.0
	_arc.light_energy = 0.0
	add_child(_arc)
	var ground := plant.ground()
	for n in plant.parts():
		var box: AABB = n.transform * n.get_aabb()
		var middle := box.get_center()
		n.visible = false
		add_child(n)
		_parts.append({"n": n, "home": n.transform, "middle": middle, "seam": Vector3(middle.x, maxf(box.position.y, ground + .05), middle.z),
			"low": box.position.y < ground + .1, "tilt": Vector3(randf_range(-.5, .5), randf_range(-.6, .6), randf_range(-.5, .5)), "down": false})
	var light: Dictionary = _parts.pop_back()
	_parts.sort_custom(func(a, b): return a.middle.y < b.middle.y)      # from the ground up
	_parts.append(light)
	for i in _parts.size():
		_parts[i].lands = lerpf(FIRST, LAST, i / maxf(1, _parts.size() - 1))


func _process(dt: float) -> void:
	_t += dt
	if done:
		if _t >= BUILD + TEST:
			plant.arrival = null
			queue_free()
		return
	if _t < 0:
		return
	if not _begun:
		_begun = true
		Sfx.play_at("bot_build", to_global(Vector3.UP), -2)
	for part in _parts:
		if not part.down:
			_fall(part)
	_arc.light_energy = move_toward(_arc.light_energy, 0, dt * 40)
	_weld -= dt
	if _weld <= 0 and _landed > 2:
		_weld = WELD
		_flash(_parts[randi_range(maxi(0, _landed - 8), _landed - 1)].seam)
	if _t >= BUILD:
		finish()


func _fall(part: Dictionary) -> void:
	var k := clampf((_t - part.lands) / FALL + 1.0, 0, 1)
	part.n.visible = k > 0
	if k < 1:
		var turn := Basis.from_euler(part.tilt * (1.0 - k))
		part.n.transform = Transform3D(turn, part.middle + Vector3.UP * DROP * (1.0 - k * k)) * Transform3D(Basis(), -part.middle) * part.home
		return
	part.n.transform = part.home
	part.down = true
	_landed += 1
	var at := to_global(part.seam)
	Sfx.play_at("hit_metal", at, -15, lerpf(.8, 1.3, float(_landed) / _parts.size()))
	plant.line.world.fx._fire("grit" if part.low else "spark", at, .8 if part.low else .6)


func _flash(at: Vector3) -> void:
	at += Vector3(randf_range(-.4, .4), randf_range(0, .3), randf_range(-.4, .4))
	plant.line.world.fx._fire("fuse", to_global(at), .8)
	_arc.position = at + Vector3(.5, .2, 0)      # on the side of the walkway
	_arc.light_energy = randf_range(3, 6)


## The machine stands there, also when the show was skipped.
func finish() -> void:
	if done:
		return
	done = true
	_t = BUILD
	_arc.light_energy = 0.0
	for part in _parts:
		part.n.queue_free()
	_parts.clear()
	plant.refresh()
	var fx := plant.line.world.fx
	var foot := Vector3(0, plant.ground(), 0)
	for x in [-.8, .8]:
		for z in [-.8, .8]:
			fx._fire("grit", to_global(foot + Vector3(x, .2, z)), 1.0)
	fx.ring(to_global(foot), 2.0 * Yard.SIZE, .7, Color(.37, .88, .54, .8))
	Sfx.play_at("upgrade_major", to_global(Vector3.UP), -8)
