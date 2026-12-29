class_name Compound
extends RefCounted
## The books of the Recycling Compound: where delivered scrap goes, what waits in the machines, and what the Reclaimer
## still has to press. Everything that is delivered comes in through route(). See docs/ARCHITECTURE.md.
##
## A machine works once it has an entry in Game.compound.machines. Nothing can be built yet, so all scrap is residue
## and goes to the Reclaimer, at the same worth as without a sorter.

signal fed(m: int, u: float)         ## scrap of material m came in

enum {MISSING, OPEN, FULL}           ## what the gate to a machine shows

const RECLAIMER := "reclaimer"       ## always there, never full

var queue := PackedFloat32Array([0, 0, 0, 0, 0])      ## waits for the Reclaimer
var queued := 0.0
var _batch := PackedFloat32Array([0, 0, 0, 0, 0])     ## in the next bale
var _paid := 0.0                     ## earned, but its bale is not out yet
var _paid_t := 0.0
var _gates: Array[Array] = [[], [], [], [], []]       ## per material, in the order of the belt


func _init() -> void:
	for s in Data.sorters:
		for g in s.gates:
			_gates[Data.MATERIALS.find(g.material)].append(g)


# ---- routing ------------------------------------------------------------------
## Each gate takes its share of what is left on the belt, as far as its machine has room. The rest rides on to the Reclaimer.
func route(m: int, u: float) -> void:
	if u <= 0:
		return
	var left := u
	for g in _gates[m]:
		var n := minf(left * g.share, room(g.machine))
		if n <= 0:
			continue
		left -= n
		if g.machine == RECLAIMER:
			queue[m] += n
			queued += n
			_batch[m] += n
		else:
			var buffer: Dictionary = Game.compound.machines[g.machine].buffer
			buffer[g.stream] = buffer.get(g.stream, 0.0) + n
	fed.emit(m, u)


## Units that wait in front of a machine.
func held(id: String) -> float:
	var n := 0.0
	if Game.compound.machines.has(id):
		for stream in Game.compound.machines[id].buffer:
			n += Game.compound.machines[id].buffer[stream]
	return n


func room(id: String) -> float:
	if id == RECLAIMER:
		return INF
	return maxf(0, Data.machines[id].capacity - held(id)) if Game.compound.machines.has(id) else 0.0


func gate(id: String) -> int:
	if id != RECLAIMER and not Game.compound.machines.has(id):
		return MISSING
	return OPEN if room(id) > 0 else FULL


# ---- the Reclaimer --------------------------------------------------------------
## Presses for dt seconds. Returns how many units went through.
func press(dt: float, heal: float) -> float:
	var n := 0.0
	if queued > .001:
		n = minf(queued, Game.stat.press * dt)
		var share := n / queued
		for m in 5:
			var u := queue[m] * share
			queue[m] -= u
			_paid += u * Game.unit_value(Data.MATERIALS[m], heal)
		queued = maxf(0, queued - n)
	_paid_t = _paid_t + dt if _paid > 0 else 0.0
	return n


## Pays what was pressed and returns its bale as {"m": most of it, "units", "watts"}, or {} while there is none.
func bale() -> Dictionary:
	if _paid <= 0 or _paid_t <= .8:
		return {}
	var out := {"m": 0, "units": 0.0, "watts": _paid}
	for m in 5:
		out.units += _batch[m]
		if _batch[m] > _batch[out.m]:
			out.m = m
	Game.add_watts(_paid)
	_clear_bale()
	return out


## Before the robots leave the city: all that waits for the Reclaimer is paid now.
func settle(heal: float) -> void:
	for m in 5:
		_paid += queue[m] * Game.unit_value(Data.MATERIALS[m], heal)
	queue.fill(0)
	queued = 0
	if _paid > 0:
		Game.add_watts(_paid)
	_clear_bale()


func _clear_bale() -> void:
	_batch.fill(0)
	_paid = 0
	_paid_t = 0


# ---- persistence ----------------------------------------------------------------
## `landing`: units in the air on their way to the drop-off. The machines live in Game.compound already.
func store(landing: PackedFloat32Array) -> void:
	var waits := []
	for m in 5:
		waits.append(queue[m] + landing[m])
	Game.compound.queue = waits
	Game.compound.owed = _paid


func restore() -> void:
	for m in 5:
		queue[m] = Game.compound.queue[m]
		queued += queue[m]
		_batch[m] = queue[m]
	_paid = Game.compound.owed
