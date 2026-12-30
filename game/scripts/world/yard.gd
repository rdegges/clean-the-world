class_name Yard
extends RefCounted
## The plan of the base. data/yard.json holds the bays beside the belt and the places of the sorting stations, and Data.yard has it
## at runtime. For a new machine: an entry in machines.json, a gate in sorters.json, its id in a free bay, and a script
## scripts/world/<id>.gd that extends Plant. Nothing else in the yard has to move.
##
## All places are in metres in the space CityWorld.yard: x = 0 is the middle of the belt, which runs towards +z.

const START := -5.8                  ## z of the belt's first end, below the throat of the Drop-off machine
const LEVEL := 4.0                   ## z where it begins to climb to the Reclaimer
const BAY := 2.0                     ## metres of belt that a machine takes up on its side
const BAY_X := 1.85                  ## from the middle of the belt to the middle of a bay
const GATE := .42                    ## from the gantry of a station to its gates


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
		if bay.z - BAY * .5 < START or bay.z + BAY * .5 > LEVEL:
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
