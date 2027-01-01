class_name TripPlan
extends RefCounted
## A dry run of a purchase, including each missing prerequisite just once.

var ranks: Dictionary
var watts := 0.0
var cores := 0
var chips := 0
var os := 1
var steps: Array[String] = []
var stats: Dictionary
var repair := false
var alternate := false
var partner := ""


func _init(id: String) -> void:
	ranks = Game.skills.duplicate()
	os = Game.os
	var other := Data.fork_partner(id)
	if Game.rank(other):
		ranks.erase(other)
		alternate = true
		partner = other
	_include(id, mini(Game.rank(id) + 1, Data.SKILLS[id][3]))
	for tier in range(Game.os, os):
		cores += Data.OS_TIERS[tier].cores
	if repair:
		watts += Truck.PRICE
		steps.push_front("Repair truck at Drop-off")
	stats = Game.derive(ranks)


func _include(id: String, count: int) -> void:
	var owned: int = ranks.get(id, 0)
	if owned >= count:
		return
	var node: Array = Data.SKILLS[id]
	for need in node[7]:
		_include(need[0], need[1])
	for r in range(owned, count):
		watts += Game.cost(id, r)
		chips += Game.chip_cost(id, r)
	if owned == 0:
		cores += node[6]
	os = maxi(os, Data.os_for(id, count))
	repair = repair or Game.needs_truck(id)
	ranks[id] = count
	steps.append(node[1] + (" ×%d" % (count - owned) if count - owned > 1 else ""))


func price() -> String:
	var parts := [Game.fmt(watts) + " W"]
	if cores:
		parts.append(Game.cores_text(cores))
	if chips:
		parts.append(Game.chips_text(chips))
	return "  +  ".join(parts)


func guidance() -> String:
	var lines := PackedStringArray()
	if alternate:
		if Game.refundable(partner):
			lines.append("Undo %s for free to switch" % Data.SKILLS[partner][1].trim_prefix("Doctrine: "))
		else:
			lines.append("Preview only • Rewire resets other ranks too")
	if not repair and Game.uses_repair_money(watts):
		lines.append("Reserving 40 W for truck repair")
	if os > Game.os:
		lines.append("Install OS %d at the hub" % os)
	if steps.size() > 1:
		lines.append("First • " + steps.front())
	if watts > Game.watts:
		lines.append("Unload scrap for %s W" % Game.fmt(watts - Game.watts))
	if chips > Game.chips:
		lines.append("Break electronics for " + Game.chips_text(chips - Game.chips))
	if cores > Game.cores:
		lines.append("Restore districts for " + Game.cores_text(cores - Game.cores))
	if lines.is_empty():
		return "Ready • %s W left" % Game.fmt(Game.watts - watts)
	return "   /   ".join(lines)


static func hits(s: Dictionary, hp: float, tier: int, heal: float) -> int:
	var damage := Player.punch_for(s, heal, 0) * TrashField.tier_mult(s, tier)
	return ceili(hp / damage)


static func walking(s: Dictionary, heal: float, ground: float, charge := -1.0) -> String:
	if Game.settings.assist_battery:
		return "Assist"
	var use: float = Player.drain_for(s, 1, false, ground) - s.solar * (.3 + .7 * heal)
	var available: float = s.battery if charge < 0 else minf(charge, s.battery)
	return "%d s" % floori(available / use) if use > 0 else "Sustained"


func result(row: int, p: Player) -> String:
	var old := Game.stat
	var heal := p.world.heal
	if row == 0:
		var i := p.aim_item
		var field := p.world.trash
		var aimed := i >= 0 and i < field.alive.size() and field.alive[i]
		var tier: int = Data.trash[field.type[i]].tier if aimed else 4
		var hp: float = field.hp[i] if aimed else Data.TIER_HP[tier - 1]
		var a := hits(old, hp, tier, heal)
		var b := hits(stats, hp, tier, heal)
		var change := "%d → %d hits" % [a, b] if a != b else "No change • %d hits" % a
		return "%s   /   %s   /   %.1f → %.1f per sec" % ["Target" if aimed else "70 HP", change, old.rate, stats.rate]
	if row == 1:
		var ground := p.world.heal_at(p.position.x, p.position.z)
		return "Full cell  %s → %s   /   Carry  %.1f → %.1f" % [walking(old, heal, ground), walking(stats, heal, ground), old.carry, stats.carry]
	if row == 2:
		var line := "Carry  %.1f → %.1f" % [old.carry, stats.carry]
		if Game.has_truck_bay():
			var kept := 1.0 if Game.rank("f_vacuum") else float(old.truck_scoop)
			var after := 1.0 if ranks.get("f_vacuum", 0) else float(stats.truck_scoop)
			line += "   /   Bed %.1f → %.1f" % [Truck.capacity(), Truck.capacity_for(stats, ranks)]
			if not is_equal_approx(kept, after):
				line = "Keep %d%% → %d%%" % [roundi(100 * kept), roundi(100 * after)] + "   /   Bed %.1f → %.1f" % [Truck.capacity(), Truck.capacity_for(stats, ranks)]
		return line
	return "Practice pile • 70 HP   /   %d hits   /   %.1f per sec" % [hits(stats, 70, 4, heal), stats.rate]
