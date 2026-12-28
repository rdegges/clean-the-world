class_name Evolution
## Which tier each part of HOD-7 and each bot has, worked out from the upgrades bought. Numbers: Data.EVOLVE.

static var force := {}   ## dev only: {"arms": 4, "picker": 2, "extras": [..]} replaces the real value


static func _tier(points: int, at: Array) -> int:
	var t := 0
	while t < at.size() and points >= at[t]:
		t += 1
	return t


static func points(module: String) -> int:
	var e: Dictionary = Data.EVOLVE[module]
	var n := 0
	for id in Game.skills:
		if Data.SKILLS[id][0] == e.branch or id in e.plus:
			n += Game.skills[id]
	return n


static func tier(module: String) -> int:
	return force[module] if force.has(module) else _tier(points(module), Data.EVOLVE[module].at)


static func bot_tier(kind: String) -> int:
	if force.has(kind):
		return force[kind]
	var n := 0
	for id in Data.BOT_EVOLVE[kind].from:
		n += Game.rank(id)
	return _tier(n, Data.BOT_EVOLVE[kind].at)


## Small models that show Swarm, Biosphere and Doctrine choices. See RobotParts.EXTRA_SOCKET.
static func extras() -> Array:
	if force.has("extras"):
		return force.extras
	var out := []
	for k in ["antenna", "garden"]:
		if tier(k) > 0:
			out.append("x_%s_%d" % [k, tier(k)])
	for q in [["d_sledge", "x_sledge"], ["d_flurry", "x_flurry"], ["c_jug", "x_jug"], ["c_cour", "x_cour"], ["l_smelt", "x_smelt"], ["l_over", "x_over"]]:
		if Game.rank(q[0]) > 0:
			out.append(q[1])
	return out


static func mark(t: int) -> String:
	return "Mark " + ["I", "II", "III", "IV", "V"][t]
