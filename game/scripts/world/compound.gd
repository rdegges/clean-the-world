class_name Compound
extends RefCounted
## The books of the Recycling Compound: where delivered scrap goes, what waits in the machines, and what the Reclaimer
## still has to press. Everything that is delivered comes in through route(). See docs/ARCHITECTURE.md.
##
## The belt sorts the five materials into the streams of Data.STREAMS. The station of a stream catches a part of it, and the
## lane setting says how much of that goes to the machine. All the rest rides past the machines and burns at the end of the belt.
## A machine works once it has an entry in Game.compound.machines. It presses its scrap into blocks. What scrap is worth is
## locked when it enters the machine, so waiting never pays.

signal fed(stream: String, u: float, taken: float)      ## scrap came in, and `taken` of it goes to a machine
signal finished(id: String, gas: float)                ## a machine made a block, and its biogas paid this many Watts. Its Chips are in Data.machines

enum {MISSING, OPEN, FULL, SHUT}     ## what the gate of a lane shows. SHUT: the lane is set to burn

var queue := PackedFloat32Array([0, 0, 0, 0, 0])      ## bound for the Reclaimer: on the belt, or waiting at its mouth
var queued := 0.0
var _riding := PackedFloat32Array([0, 0, 0, 0, 0])    ## the part of the queue that is still on the belt
var _loads: Array[Dictionary] = []   ## what rides together, the first to arrive in front: {"units", "t": seconds on the belt}
var _batch := PackedFloat32Array([0, 0, 0, 0, 0])     ## in the next bale
var _paid := 0.0                     ## earned, but its bale is not out yet
var _paid_t := 0.0
var _seen := PackedFloat32Array([0, 0, 0, 0, 0])      ## delivered since the city was loaded
var _lifted: Array[Dictionary] = []  ## blocks in the hands of the robots or in the air. Each keeps its place on its rack


# ---- routing ------------------------------------------------------------------
## Units of each stream in u units of material m. The last stream gets the remainder, so nothing is lost to rounding.
static func sort(m: int, u: float) -> Dictionary:
	var out := {}
	var left := u
	var last := ""
	for s in Data.STREAMS:
		if Data.STREAMS[s].material == Data.MATERIALS[m]:
			if last != "":
				out[last] = u * Data.STREAMS[last].part
				left -= out[last]
			last = s
	out[last] = left
	return out


## Each lane takes its share, as far as its machine has room. All the rest rides on to the Reclaimer, which can press
## it once it has arrived.
func route(m: int, u: float, heal: float, sorted_load := false) -> void:
	if u <= 0:
		return
	var burns := u
	var parts := sort(m, u)
	for s in parts:
		var id: String = Data.lanes[s].machine
		var fraction: float = Data.LANE_SHARE[Game.compound.lanes[s]] if sorted_load else share(s)
		var n := minf(parts[s] * fraction, room(id))
		if n > 0:
			var buffer: Dictionary = Game.compound.machines[id].buffer
			buffer[s] = buffer.get(s, 0.0) + n
			Game.compound.machines[id].value += n * Game.unit_value(Data.MATERIALS[m], heal)
			burns -= n
		fed.emit(s, parts[s], n)
	burns = maxf(0, burns)
	queue[m] += burns
	queued += burns
	_seen[m] += u
	if burns > 0:
		if _loads.is_empty() or _loads[-1].t > .1:
			_loads.append({"units": PackedFloat32Array([0, 0, 0, 0, 0]), "t": 0.0})
		_loads[-1].units[m] += burns
		_riding[m] += burns


## The share of a stream that its station catches. A newer OS sorts better.
static func capture(stream: String, tier := Game.os) -> float:
	return minf(1.0, Data.lanes[stream].capture + Data.OS_TIERS[tier - 1].capture)


## The share of a stream that its lane sends to the machine, if there is one with room.
func share(stream: String) -> float:
	return capture(stream) * Data.LANE_SHARE[Game.compound.lanes[stream]]


## The next (1) or previous (-1) setting of a lane.
func turn(stream: String, step: int) -> void:
	var all := Data.LANE_SHARE.keys()
	Game.compound.lanes[stream] = all[posmod(all.find(Game.compound.lanes[stream]) + step, all.size())]


## Units that wait in front of a machine.
func held(id: String) -> float:
	var n := 0.0
	if Game.compound.machines.has(id):
		for stream in Game.compound.machines[id].buffer:
			n += Game.compound.machines[id].buffer[stream]
	return n


func room(id: String) -> float:
	if not Game.compound.machines.has(id) or stocked(id):
		return 0.0
	var free: float = Data.machines[id].capacity - held(id)
	return free if free > .001 else 0.0      # a rounding error must not hold the gate open


## Is there no place left for another block?
func stocked(id: String) -> bool:
	return Data.machines[id].has("storage") and Game.compound.machines[id].blocks.size() >= Data.machines[id].storage


## Is the machine of a lane there, and has it room? Whatever the lane is set to.
func machine(stream: String) -> int:
	var id: String = Data.lanes[stream].machine
	if not Game.compound.machines.has(id):
		return MISSING
	return OPEN if room(id) > 0 else FULL


func gate(stream: String) -> int:
	return SHUT if Game.compound.lanes[stream] == "burn" else machine(stream)


## The share of the Watts in a load that goes to machines instead of the fire, 0..1. The load is what was delivered here so far, or
## packed scrap before that. `all`: as if every machine was there and had room.
func routed(heal: float, all := false) -> float:
	var sum := 0.0
	var part := 0.0
	var fresh := _seen == PackedFloat32Array([0, 0, 0, 0, 0])
	for m in 5:
		var mat: String = Data.MATERIALS[m]
		var watts: float = (Data.trash[Data.slabs[0]].mix[mat] if fresh else _seen[m]) * Game.unit_value(mat, heal)
		sum += watts
		for s in Data.STREAMS:
			if Data.STREAMS[s].material == mat and (all or gate(s) == OPEN):
				part += watts * Data.STREAMS[s].part * share(s)
	return part / sum


# ---- the machines ---------------------------------------------------------------
## Runs the machines for dt seconds. A batch starts once enough scrap waits and there is a place for its block.
func work(dt: float) -> void:
	for id in Game.compound.machines:
		var spec: Dictionary = Data.machines[id]
		var it: Dictionary = Game.compound.machines[id]
		if not spec.has("storage"):      # the Reclaimer
			continue
		if it.load <= 0:
			var waits := held(id)
			if waits < spec.batch - .001 or stocked(id):
				continue
			var part := minf(1.0, spec.batch / waits)
			it.batch = 0.0
			it.load = waits * part
			it.load_value = it.value * part
			it.value -= it.load_value
			for stream in it.buffer:
				it.buffer[stream] *= 1.0 - part
		it.batch += dt
		if it.batch < spec.seconds:
			continue
		# Biogas pays a part of the locked Watts now, and the block keeps the rest: never more than burning.
		var gas: float = it.load_value * spec.biogas
		it.blocks.append({"units": it.load, "watts": it.load_value - gas})
		it.load = 0.0
		it.load_value = 0.0
		it.batch = 0.0
		if gas > 0:
			Game.add_watts(gas)
		if spec.get("chips", 0) > 0:      # on top: they are no Watts, and the block keeps all of those
			Game.add_chips(int(spec.chips))
		finished.emit(id, gas)


## Watts that the stored blocks of a machine keep.
func stock(id: String) -> float:
	return Game.compound.machines[id].blocks.reduce(func(a, b): return a + b.watts, 0.0)


## The blocks of a machine that lie on its rack now, the oldest first.
func on_rack(id: String) -> Array:
	if not Game.compound.machines.has(id):
		return []
	return Game.compound.machines[id].blocks.filter(func(b): return not _is_lifted(b))


## Send only blocks still on the rack. Blocks in a player’s hands stay in the books.
func deliver(id: String, wanted: int) -> int:
	var sent := 0
	if not Game.compound.machines.has(id):
		return 0
	var blocks: Array = Game.compound.machines[id].blocks
	for i in range(blocks.size() - 1, -1, -1):
		if sent >= wanted:
			break
		if not _is_lifted(blocks[i]):
			blocks.remove_at(i)
			sent += 1
	return sent


## A robot takes the newest block off the rack. {} if there is none. The block stays in the books until it burns, so a save, a
## trip or a shutdown on the way to the fire cannot lose it.
func lift(id: String) -> Dictionary:
	var there := on_rack(id)
	if there.is_empty():
		return {}
	_lifted.append(there[-1])
	return there[-1]


## Back on its rack, where its place is still free.
func put_back(block: Dictionary) -> void:
	for i in _lifted.size():
		if is_same(_lifted[i], block):
			_lifted.remove_at(i)
			return


## Burns a lifted block for the Watts that were locked when its scrap came in, whatever scrap is worth now. Returns them, or -1 if
## the block is not in the books.
func burn(block: Dictionary) -> float:
	if not _is_lifted(block):
		return -1.0
	put_back(block)
	for id in Game.compound.machines:
		var blocks: Array = Game.compound.machines[id].blocks
		for i in blocks.size():
			if is_same(blocks[i], block):
				blocks.remove_at(i)
				Game.add_watts(block.watts)
				return block.watts
	return -1.0


## Two blocks can hold the same numbers, so == cannot tell them apart.
func _is_lifted(block: Dictionary) -> bool:
	return _lifted.any(func(b): return is_same(b, block))


# ---- the Reclaimer --------------------------------------------------------------
## Units that lie at the mouth of the Reclaimer, off the belt.
func waiting() -> float:
	return maxf(0, queued - _riding[0] - _riding[1] - _riding[2] - _riding[3] - _riding[4])


## Moves the belt on by dt seconds.
func _ride(dt: float) -> void:
	for it in _loads:
		it.t += dt
	while not _loads.is_empty() and _loads[0].t >= SortBelt.RIDE:
		var units: PackedFloat32Array = _loads.pop_front().units
		for m in 5:
			_riding[m] -= units[m]
			_batch[m] += units[m]
		if _loads.is_empty():
			_riding.fill(0)      # no rounding errors


## Moves the belt and presses for dt seconds. Returns how many units went through.
func press(dt: float, heal: float) -> float:
	_ride(dt)
	var n := 0.0
	var there := waiting()
	if there > .001:
		n = minf(there, Game.stat.press * dt)
		var share := n / there
		queued = 0.0      # added up again, or rounding lets it drift away from the queue while a large load is pressed
		for m in 5:
			var u := maxf(0, queue[m] - _riding[m]) * share
			queue[m] -= u
			queued += queue[m]
			_paid += u * Game.unit_value(Data.MATERIALS[m], heal)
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


## Before the robots leave the city: all that waits for the Reclaimer or rides on the belt is paid now.
func settle(heal: float) -> void:
	for m in 5:
		_paid += queue[m] * Game.unit_value(Data.MATERIALS[m], heal)
	queue.fill(0)
	queued = 0
	_riding.fill(0)
	_loads.clear()
	if _paid > 0:
		Game.add_watts(_paid)
	_clear_bale()


func _clear_bale() -> void:
	_batch.fill(0)
	_paid = 0
	_paid_t = 0


# ---- persistence ----------------------------------------------------------------
## `landing`: units in the air on their way to the Drop-off machine. What is on the belt is saved as waiting at the
## Reclaimer. The machines live in Game.compound already.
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
