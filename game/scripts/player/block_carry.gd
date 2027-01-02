class_name BlockCarry
extends Node
## Interact takes a block from the rack of a machine. HOD-7 holds it overhead like a piece of trash, and at a hearth of the Reclaimer
## Interact or punch throws it in, and it pays the Watts the block kept. Anywhere else the same buttons send it back to its rack.
## Only for show: until it burns, Compound still counts the block to its machine.

const PRIORITY := 25            ## above travel, as some racks are inside the charging ring. Below the desk
const REACH := 1.9              ## from the robot to the middle of a rack, m
const LIFT := .3                ## seconds from the rack to overhead
const FLIGHT := .38             ## seconds from the hands to the drums
const BIG := 1.8               ## a block is this much larger in the hands than it is modelled, so that it can be seen from the sofa
const FAR := 14.0               ## a block that goes back flies no further than this, m

var player: Player
var id := ""                    ## the machine it comes from
var block := {}                 ## as in Game.compound, {} with free hands
var _n: MeshInstance3D
var _half := Vector3.ZERO
var _t := 0.0
var _from := Transform3D()
var _now := false               ## let go was pressed while the block was still on its way up
var _flights: Array[Dictionary] = []      ## {"n", "block", "from", "to", "t", "burns"}


func holding() -> bool:
	return not block.is_empty()


## How far the block is on its way up, 0 to 1.
func lifted() -> float:
	return smoothstep(0, LIFT, _t) if holding() else 0.0


## Does HOD-7 stand where it can throw a block into the Reclaimer?
func at_fire() -> bool:
	return player.world.reclaimer.at_hearth(player.position, player.rig.size)


## Source for Interact.
func offer() -> Dictionary:
	if holding():
		var what: String = Data.BLOCKS[Data.machines[id].product][0]
		return {"text": "Burn the %s for %s W" % [what, Game.fmt(Game.recycling_value(block.watts))] if at_fire() else "Put the %s back" % what,
			"priority": PRIORITY, "at": player.position, "run": let_go}
	if player.carry.holding() or player.unloader.busy() or player.slam_charge >= 0 or player.dive.state != Dive.NONE:
		return {}
	var plant := _ahead()
	if plant == null:
		return {}
	var there: Array = player.world.compound.on_rack(plant.id)
	return {"text": "Take a %s  (%s W)" % [Data.BLOCKS[Data.machines[plant.id].product][0], Game.fmt(Game.recycling_value(there[-1].watts))],
		"priority": PRIORITY, "at": plant.to_global(plant.rack), "run": take.bind(plant.id)}


## The machine whose rack is in reach and closest to where the player looks, if there is a block on it.
func _ahead() -> Plant:
	var look := player.cam.aim_dir()
	var ahead := Vector2(look.x, look.z).normalized()
	var best: Plant = null
	var most := .4
	for plant: Plant in player.world.sort_belt.plants.values():
		var to := plant.to_global(plant.rack) - player.position
		var flat := Vector2(to.x, to.z)
		var dot := flat.normalized().dot(ahead)
		if dot > most and flat.length() < REACH + (player.rig.size - 1.0) * .6 and absf(to.y) < 2.0 and not player.world.compound.on_rack(plant.id).is_empty():
			best = plant
			most = dot
	return best


func take(from: String) -> void:
	if player.carry.holding():
		return
	var plant: Plant = player.world.sort_belt.plants[from]
	var at := plant.to_global(plant.place(player.world.compound.on_rack(from).size() - 1))
	block = player.world.compound.lift(from)
	if block.is_empty():
		return
	id = from
	_t = 0.0
	_now = false
	_half = plant.size * .5 * BIG
	_n = plant.blocks[0].duplicate()
	_n.visible = true
	player.world.add_child(_n)
	_from = Transform3D(plant.global_basis, at)
	_n.global_transform = _from
	player._punch_hit = -1      # a swing on its way does not land any more
	player.aim_help._goal = -1
	player.carry.grip = 1.0
	Sfx.play("haul_grab", -4, 1.2)
	player.seat.rumble(.2, .4, .1)


func let_go() -> void:
	_now = holding()


## Out of the hands: into the fire, or back to the rack.
func _release(burns: bool) -> void:
	var world := player.world
	var plant: Plant = world.sort_belt.plants[id]
	var to := world.reclaimer.to_global(Reclaimer.MOUTH) if burns else plant.to_global(plant.rack)
	_flights.append({"n": _n, "block": block, "from": _n.global_position, "to": to, "t": 0.0, "burns": burns})
	block = {}
	_n = null
	player._punch_cd = .4
	Sfx.play("swing", -6, .8)


func _land(f: Dictionary) -> void:
	var world := player.world
	if not f.burns:
		world.compound.put_back(f.block)
		f.n.queue_free()
		Sfx.play_at("land", f.to, -14, 1.3)
		return
	var watts := world.compound.burn(f.block)
	if watts < 0:
		f.n.queue_free()
		return
	world.reclaimer.feed(f.n)
	world.reclaimer.stamp()
	Sfx.play_at("haul_drop", f.to, 1.0)
	Sfx.play("watts", -9)
	world.reclaimer.burned.emit(watts, f.to)
	if player.position.distance_to(f.to) < 12:
		player.cam.kick(.05)
		player.seat.rumble(.5, .8, .16)


## The robot goes: what it holds or has thrown is on its rack again, unburned.
func _exit_tree() -> void:
	if holding():
		_flights.append({"n": _n, "block": block})
		block = {}
	for f in _flights:
		player.world.compound.put_back(f.block)
		if is_instance_valid(f.n):
			f.n.queue_free()
	_flights.clear()


# Runs after Rig and CamRig, so that the block stays in the hands.
func _process(dt: float) -> void:
	for i in range(_flights.size() - 1, -1, -1):
		var f := _flights[i]
		f.t += dt / FLIGHT
		var k := minf(f.t, 1.0)
		f.n.global_position = f.from.lerp(f.to, k) + Vector3(0, sin(k * PI) * .5, 0)
		f.n.rotate_x(-dt * 5.0)
		if not f.burns:
			f.n.scale = Vector3.ONE * lerpf(BIG, Yard.SIZE, k)
		if k >= 1.0:
			_flights.remove_at(i)
			_land(f)
	if not holding():
		return
	if player.dead:
		_drop()
		return
	player._punch_cd = .4      # no fist is free
	if player.awake():
		if player.seat.just("punch"):
			let_go()
		elif ["slam", "wave", "magnet"].any(func(a): return player.seat.just(a)):
			player.denied.emit("Hands full. Burn the block or put it back first")
	_t += dt
	var goal := player.carry.overhead(_half)
	var k := lifted()
	var turn := Basis(_from.basis.get_rotation_quaternion().slerp(goal.basis.get_rotation_quaternion(), k))
	_n.global_transform = Transform3D(turn.scaled(Vector3.ONE * lerpf(Yard.SIZE, BIG, k)), _from.origin.lerp(goal.origin, k))
	if _now and _t >= LIFT:
		_drop(at_fire())


func _drop(burns := false) -> void:
	var plant: Plant = player.world.sort_belt.plants[id]
	if burns or player.position.distance_to(plant.to_global(plant.rack)) < FAR:
		_release(burns)
		return
	player.world.fx._fire("dust", _n.global_position, .5)
	player.world.compound.put_back(block)
	block = {}
	_n.queue_free()
	_n = null
