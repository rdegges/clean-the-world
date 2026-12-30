class_name Dropoff
extends Node3D
## The Drop-off machine at the head of the line. Robots throw scrap over its lip, its rollers pull it down, and it falls onto the
## belt of the SortBelt. Only for show: CityWorld and Compound keep the books. Its origin is on the ground below the throat.
## It stands Yard.SIZE times as large as it was modelled, and all places below but AT are in its own space.

const AT := Vector3(0, 0, -7.6)              ## in the yard
const MOUTH := Vector3(0, 1.62, .05)         ## what is thrown in aims for this
const PLATE := Vector3(0, 0, -2.05)          ## the middle of the steel plate: stand here to unload
const PLATE_HALF := Vector2(1.75, 1.35)
const RING := Vector3(0, 0, -1.45)           ## the middle of the charging ring
const TRAY := Vector3(-2.15, 0, -.45)        ## helper robots stand at their tray, beside the plate and not on it
const SHOVE := .32
const COLD := Color("89e7ff")               ## light in the throat, and how it looks while the furnace is hot
const HOT := Color(1, .42, .12)

var world: CityWorld
var _p := {}
var _body: Node3D
var _run := 0.0                              ## 0 still .. 1 full speed
var _due := 0.0                              ## seconds until the rollers stop
var _turn := 0.0
var _shove := 1.0                            ## of the pusher: 0 begins, 1 is done
var _push_z := 0.0
var _jolt := 0.0
var _meals: Array[Dictionary] = []
var _light: OmniLight3D


func _ready() -> void:
	_body = Mats.model("res://assets/models/robots/dropoff.glb")
	add_child(_body)
	for n in _body.find_children("*", "Node3D", true, false):
		_p[String(n.name)] = n
	_push_z = _p.Pusher.position.z
	_light = OmniLight3D.new()
	_light.light_color = COLD
	_light.omni_range = 4.5
	_light.position = MOUTH + Vector3(0, .5, -.3)
	_light.visible = false
	add_child(_light)


func mouth() -> Vector3:
	return to_global(MOUTH + Vector3(randf_range(-.6, .6), 0, randf_range(-.15, .15)))


## Where helper robot number i stands to hand over its scrap.
func tray(i: int) -> Vector3:
	return to_global(TRAY + Vector3(0, 0, (i % 3) * .8))


## Does something of this size stand on the steel plate?
func on_plate(at: Vector3, size := 1.0) -> bool:
	var plate := to_global(PLATE)
	return Vector2(at.x - plate.x, at.z - plate.z).length() < Unloader.PLATE_R * Yard.SIZE + (size - 1.0) * .6


## Height of the plate under this place, or -INF beside it.
func plate_top(at: Vector3) -> float:
	var on := to_local(at) - PLATE
	return position.y + .12 * Yard.SIZE if absf(on.x) < PLATE_HALF.x and absf(on.z) < PLATE_HALF.y else -INF


## A piece of material m fell in.
func swallow(m: int) -> void:
	_due = maxf(_due, .9)
	_jolt = maxf(_jolt, .25)
	if m == 2 and randf() < .5:
		world.fx._fire("spark", mouth() + Vector3(0, -.2, 0), .8)
	elif randf() < .3:
		world.fx._fire("dust", mouth() + Vector3(0, -.2, 0), .3)


## An armful lands in the hopper: the rollers bite and pull it down to the belt.
func feed(a: Node3D) -> void:
	_meals.append({"n": a, "t": 0.0, "from": a.global_position, "scale": a.scale})
	_due = 1.6
	_jolt = 1.0
	var at := to_global(MOUTH)
	world.fx._fire("spark", at, 1.0)
	world.fx._fire("dust", at, .8)
	world.fx._fire("debris", at, .7)


## The robot calls the pusher at the right moment.
func stamp() -> void:
	_shove = 0.0
	_due = 1.6
	_jolt = 1.0


func _process(dt: float) -> void:
	_due = maxf(0, _due - dt)
	_run = move_toward(_run, 1.0 if _due > 0 else 0.0, dt * (4.0 if _due > 0 else 1.0))
	var heat := world.reclaimer.heat      # this machine hides the furnace from the plate, so it glows along
	_turn += dt * _run * 5.0 * (1.0 + heat)
	_p.RollerA.rotation.x = -_turn
	_p.RollerB.rotation.x = _turn
	_shove = minf(1, _shove + dt * 2.2)
	_p.Pusher.position.z = _push_z - SHOVE * sin(sqrt(_shove) * PI)
	_jolt = move_toward(_jolt, 0.0, dt * 3.0)
	_light.visible = _jolt > 0 or heat > 0
	_light.light_color = COLD.lerp(HOT, minf(1, heat * 2.0))
	_light.light_energy = 3.5 * _jolt + 5.0 * heat
	_body.position = Vector3(sin(_turn * 31.0), sin(_turn * 23.0 + 1.0) * .6, 0) * (.010 * _jolt + .006 * heat * _run)
	for i in range(_meals.size() - 1, -1, -1):
		var q := _meals[i]
		q.t += dt / .55
		if q.t >= 1.0 or not is_instance_valid(q.n):
			if is_instance_valid(q.n):
				q.n.queue_free()
			_meals.remove_at(i)
			continue
		var n: Node3D = q.n
		n.global_position = q.from + Vector3(sin(q.t * 40.0) * .02, -.55 * q.t * q.t, 0)
		n.scale = q.scale * Vector3(1.0 - q.t * .5, 1.0 - q.t * .4, 1.0 - q.t * .5)
