class_name Yard
extends RefCounted
## The plan of the base. data/yard.json holds the bays beside the belt and the places of the sorting stations, and Data.yard has it
## at runtime. For a new machine: an entry in machines.json, a gate in sorters.json, its id in a free bay, and a script
## scripts/world/<id>.gd that extends Plant. Nothing else in the yard has to move.
##
## All places are in metres in the space CityWorld.yard. The belt starts at x = 0 and runs towards +z, past the bays. Then it turns to
## +x and climbs to the Reclaimer, so that the line stands around a court.

const PAD := Vector3(4.5, 0, 0)       ## halfway across the yard, between the plate and the back fence
const SIZE := 1.4                    ## how much larger the machines and the belt stand here than they are modelled
const START := -7.95                 ## z of the belt's first end, below the throat of the Drop-off machine
const TURN := 5.9                    ## z where the bays end and the belt begins to turn
const BEND := 1.3                    ## radius of the turn
const AXIS := TURN + BEND            ## z of the belt after the turn
const END := 8.1                     ## x of its other end, above the trough of the Reclaimer
const BAY := 2.0 * SIZE              ## metres of belt that a machine takes up on its side
const BAY_X := 1.85 * SIZE           ## from the middle of the belt to the middle of a bay
const GATE := .42 * SIZE             ## from the gantry of a station to its gates
const LINE := Rect2(-5, -9, 10, 18)  ## the ground (x and z) under the belt and its bays ...
const PRESS := Rect2(5, 1.6, 9.2, 9) ## ... under the way to the Reclaimer ...
const CABIN := Rect2(11.1, -2.6, 2.6, 5.4)      ## ... and under the cabin in the court


## The nearest place where nothing of the base stands, in the space of the yard.
static func beside(p: Vector3) -> Vector3:
	var at := Vector2(p.x, p.z)
	if CABIN.has_point(at):
		return Vector3(CABIN.position.x - .8, p.y, minf(p.z, PRESS.position.y - .3))
	if PRESS.has_point(at):
		return Vector3(p.x, p.y, PRESS.end.y + .3) if p.z > AXIS else Vector3(minf(p.x, CABIN.position.x - .8), p.y, PRESS.position.y - .3)
	if LINE.has_point(at) and p.z > AXIS:
		return Vector3(p.x, p.y, LINE.end.y + .3)
	if LINE.has_point(at):
		return Vector3(LINE.position.x - .3, p.y, p.z) if p.x <= 0 else Vector3(LINE.end.x + .3, p.y, minf(p.z, PRESS.position.y - .3))
	return p


## What is wrong with the places in the yard. Every machine that can be built needs a bay of its own beside the gates that feed it.
static func problems(plan: Dictionary, stations: Array, plant: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var ids := {}
	var homes := {}
	for i in plan.bays.size():
		var bay: Dictionary = plan.bays[i]
		if ids.has(bay.id):
			out.append("bay %s is there twice" % bay.id)
		ids[bay.id] = true
		if not bay.side in [-1.0, 1.0]:
			out.append("bay %s is on no side of the belt" % bay.id)
		if bay.z - BAY * .5 < START or bay.z + BAY * .5 > TURN:
			out.append("bay %s is not beside the belt" % bay.id)
		for other in plan.bays.slice(0, i):
			if other.side == bay.side and absf(other.z - bay.z) < BAY - .001:
				out.append("bays %s and %s overlap" % [other.id, bay.id])
		if bay.machine == "":      # free for a machine of the future
			continue
		if not plant.has(bay.machine) or not plant[bay.machine].has("cost"):
			out.append("bay %s: %s cannot be built" % [bay.id, bay.machine])
		if homes.has(bay.machine):
			out.append("%s has two bays" % bay.machine)
		homes[bay.machine] = bay
	for id in plant:
		if plant[id].has("cost") and not homes.has(id):
			out.append("%s has no bay" % id)
	var last := -INF
	for s in stations:
		if not plan.stations.has(s.id):
			out.append("station %s has no place" % s.id)
			continue
		var z: float = plan.stations[s.id]
		if z <= last:
			out.append("station %s is not in the order of the belt" % s.id)
		last = z
		for g in s.gates:
			if homes.has(g.machine) and absf(z + GATE - homes[g.machine].z) > BAY * .6:
				out.append("station %s is too far from the %s" % [s.id, g.machine])
	return out
