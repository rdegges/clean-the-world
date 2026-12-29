class_name Evolution
## Which tier each part of HOD-7 and each bot has, worked out from the upgrades bought. Numbers: Data.EVOLVE.
## `ranks` is {upgrade: rank}; the default is what the player owns.

const DOCTRINES := {"d_sledge": "x_sledge", "d_flurry": "x_flurry", "c_jug": "x_jug", "c_cour": "x_cour", "l_smelt": "x_smelt", "l_over": "x_over"}

static var force := {}   ## dev only: {"arms": 4, "picker": 2, "extras": [..]} replaces the real value


static func _tier(points: int, at: Array) -> int:
	var t := 0
	while t < at.size() and points >= at[t]:
		t += 1
	return t


static func points(module: String, ranks: Dictionary = Game.skills) -> int:
	var e: Dictionary = Data.EVOLVE[module]
	var n := 0
	for id in ranks:
		if Data.SKILLS[id][0] == e.branch or id in e.plus:
			n += ranks[id]
	return n


static func tier(module: String, ranks: Dictionary = Game.skills) -> int:
	return force[module] if force.has(module) else _tier(points(module, ranks), Data.EVOLVE[module].at)


static func tiers(ranks: Dictionary = Game.skills) -> Dictionary:
	return {"arms": tier("arms", ranks), "body": tier("body", ranks), "hopper": tier("hopper", ranks)}


## How much bigger than its body model the robot stands.
static func gain(t: Dictionary) -> float:
	return 1.0 + Data.SIZE_GAIN * (t.arms + t.body + t.hopper) / 12.0


static func bot_tier(kind: String, ranks: Dictionary = Game.skills) -> int:
	if force.has(kind):
		return force[kind]
	var n := 0
	for id in Data.BOT_EVOLVE[kind].from:
		n += ranks.get(id, 0)
	return _tier(n, Data.BOT_EVOLVE[kind].at)


## Small models that show Swarm, Biosphere and Doctrine choices. See RobotParts.EXTRA_SOCKET.
static func extras(ranks: Dictionary = Game.skills) -> Array:
	if force.has("extras"):
		return force.extras
	var out := []
	for k in ["antenna", "garden"]:
		if tier(k, ranks) > 0:
			out.append("x_%s_%d" % [k, tier(k, ranks)])
	for id in DOCTRINES:
		if ranks.get(id, 0) > 0:
			out.append(DOCTRINES[id])
	return out


## The upgrades that show on HOD-7 (own) or on the bots, to tell when one of them must be rebuilt.
static func bought(own: bool) -> Dictionary:
	var out := {}
	for id in Game.skills:
		if (Data.SKILLS[id][0] != "swarm") == own:
			out[id] = Game.skills[id]
	return out


static func mark(t: int) -> String:
	return "Mark " + ["I", "II", "III", "IV", "V"][t]
