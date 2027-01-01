class_name TripPlan
extends RefCounted
## A dry run of a purchase, including each missing prerequisite just once.

## The planner groups repeated ranks for display. Navigation uses individual actions.
class Action:
	var id: String
	var rank: int
	var watts: float
	var chips: int
	var cores: int

	func _init(key: String, level: int, w: float, c: int, k: int) -> void:
		id = key
		rank = level
		watts = w
		chips = c
		cores = k

const REPAIR := "repair"
const OS_HUB := "os"

var target: String
var ranks: Dictionary
var watts := 0.0
var cores := 0
var chips := 0
var os := 1
var actions: Array[Action] = []
var steps: Array[String] = []
var stats: Dictionary
var repair := false
var alternate := false
var partner := ""


func _init(id: String, preview := true) -> void:
	target = id
	ranks = Game.skills.duplicate()
	os = Game.os
	var other := Data.fork_partner(id)
	if Game.rank(other):
		ranks.erase(other)
		alternate = true
		partner = other
	_include(id, mini(Game.rank(id) + 1, Data.SKILLS[id][3]))
	if repair:
		actions.push_front(Action.new(REPAIR, 1, Truck.PRICE, 0, 0))
		steps.push_front("Repair truck at Drop-off")
	for action in actions:
		watts += action.watts
		chips += action.chips
		cores += action.cores
	if preview:
		stats = Game.derive(ranks)


func _include(id: String, count: int) -> void:
	var owned: int = ranks.get(id, 0)
	if owned >= count:
		return
	var node: Array = Data.SKILLS[id]
	for need in node[7]:
		_include(need[0], need[1])
	for r in range(owned, count):
		while os < Data.os_for(id, r + 1):
			actions.append(Action.new(OS_HUB, os + 1, 0, 0, Data.OS_TIERS[os].cores))
			os += 1
		actions.append(Action.new(id, r + 1, Game.cost(id, r), Game.chip_cost(id, r), node[6] if r == 0 else 0))
	repair = repair or Game.needs_truck(id)
	ranks[id] = count
	steps.append(node[1] + (" ×%d" % (count - owned) if count - owned > 1 else ""))


static func pinned() -> TripPlan:
	return TripPlan.new(Game.pin, false) if Game.active_pin() else null


func focus() -> String:
	return target if repair or actions.is_empty() else actions[0].id


func shortfall() -> String:
	var missing := PackedStringArray()
	if watts > Game.watts:
		missing.append(Game.fmt(ceilf(watts - Game.watts)) + " W")
	if cores > Game.cores:
		missing.append(Game.cores_text(cores - Game.cores))
	if chips > Game.chips:
		missing.append(Game.chips_text(chips - Game.chips))
	return "Short by " + " + ".join(missing) if missing else "Fully funded"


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
	if actions and actions[0].id == OS_HUB:
		lines.append("First • Install OS %d at the hub" % actions[0].rank)
	elif steps.size() > 1:
		lines.append("First • " + steps.front())
	if os > Game.os and actions[0].id != OS_HUB:
		lines.append("Includes OS %d" % os)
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


static func wave_casts(s: Dictionary, hp: float, tier: int, heal: float) -> int:
	var damage: float = Player.punch_for(s, heal, 0) * s.wave_power * TrashField.tier_mult(s, tier)
	return ceili(hp / damage)


static func walking(s: Dictionary, heal: float, ground: float, charge := -1.0) -> String:
	if Game.settings.assist_battery:
		return "Assist"
	var use: float = Player.drain_for(s, 1, false, ground) - s.solar * (.3 + .7 * heal)
	var available: float = s.battery if charge < 0 else minf(charge, s.battery)
	return "%d s" % floori(available / use) if use > 0 else "Sustained"


## A single next-rank example in the web. The planner compares whole routes.
static func outcome(id: String, after: Dictionary, p: Player) -> String:
	var old := Game.stat
	match id:
		"d_pow":
			var heal := p.world.heal if is_instance_valid(p) else 0.0
			if is_instance_valid(p):
				var i := p.aim_item
				var field := p.world.trash
				if i >= 0 and i < field.alive.size() and field.alive[i]:
					var tier: int = Data.trash[field.type[i]].tier
					return "Target · %d → %d normal hits" % [hits(old, field.hp[i], tier, heal), hits(after, field.hp[i], tier, heal)]
			var lines := PackedStringArray()
			for tier in [1, 2]:
				var hp: float = Data.TIER_HP[tier - 1]
				lines.append("%d HP · %d → %d hits" % [hp, hits(old, hp, tier, heal), hits(after, hp, tier, heal)])
			var example := "Practice · normal punches\n" + "    ".join(lines)
			if Game.rank(id) == 0 and hits(after, 2, 1, heal) > 1:
				var both := Game.cost(id, 0) + Game.cost(id, 1)
				example += "\nRank 2 breaks 2 HP in one hit · %d W total" % both
			return example
		"d_wavep":
			var hp := float(Data.TIER_HP[5])
			var tier := 6
			var label := "Practice 900 HP"
			var heal := 0.0
			if is_instance_valid(p):
				heal = p.world.heal
				var i := p.aim_item
				var field := p.world.trash
				if i >= 0 and i < field.alive.size() and field.alive[i]:
					tier = Data.trash[field.type[i]].tier
					hp = field.hp[i]
					label = "Target"
			var a := wave_casts(old, hp, tier, heal)
			var b := wave_casts(after, hp, tier, heal)
			if a == 1:
				return label + " • Already one wave here without combo. Try Long Throw for reach."
			return "%s • %d → %d waves without combo" % [label, a, b]
		"f_scoop", "f_ram", "f_plow":
			var tier := 2 + int(after.truck_plow) + Game.rank("f_ram") + int(id == "f_ram")
			var kept := 100 if Game.rank("f_vacuum") else roundi(after.truck_scoop * 100)
			return "At 10 m/s forward • Tier %d (%d HP base) • Keep %d%%" % [tier, Data.TIER_HP[tier - 1], kept]
		"c_carry":
			return "+%s units per full trip" % Game.fmt(after.carry - old.carry)
		"l_mag":
			return "Collect scrap %.1f m farther away" % (after.magnet - old.magnet)
		"c_batt":
			if Game.settings.assist_battery:
				return "Battery assist is on"
			var ground := p.world.heal_at(p.position.x, p.position.z) if is_instance_valid(p) else 0.0
			var heal := p.world.heal if is_instance_valid(p) else 0.0
			return "Walking after recharge · %s → %s" % [walking(old, heal, ground), walking(after, heal, ground)]
	return ""


## Gross scrap from breaking one intact object, before pickup or travel.
func yield_hint(p: Player) -> String:
	var i := p.aim_item
	var field := p.world.trash
	var aimed := i >= 0 and i < field.alive.size() and field.alive[i]
	var tier: int = Data.trash[field.type[i]].tier if aimed else 4
	var hp: float = field.hp0[i] if aimed else Data.TIER_HP[tier - 1]
	var amount: float = Data.TIER_UNITS[tier - 1]
	var a := hits(Game.stat, hp, tier, p.world.heal)
	var b := hits(stats, hp, tier, p.world.heal)
	if a <= 0 or b <= 0:
		return ""
	return "Intact %s HP · %.2f → %.2f scrap per punch before pickup" % [Game.fmt(hp), amount / a, amount / b]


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
	if target == "s_pick":
		return "Loose scrap → parked truck or home" if p.truck else "Loose scrap → home • Hold Survey to call"
	if row == 2:
		var line := "Carry  %.1f → %.1f" % [old.carry, stats.carry]
		if Game.has_truck_bay():
			var kept := 1.0 if Game.rank("f_vacuum") else float(old.truck_scoop)
			var after := 1.0 if ranks.get("f_vacuum", 0) else float(stats.truck_scoop)
			line += "   /   Bed %.1f → %.1f" % [Truck.capacity(), Truck.capacity_for(stats, ranks)]
			if not is_equal_approx(kept, after):
				line = "Keep %d%% → %d%%" % [roundi(100 * kept), roundi(100 * after)] + "   /   Bed %.1f → %.1f" % [Truck.capacity(), Truck.capacity_for(stats, ranks)]
		return line
	match target:
		"c_jug", "c_cour":
			return "60 units • %d trips • %.0f s per 120 m walk" % [ceili(60.0 / stats.carry), 120.0 / stats.speed]
		"l_smelt", "l_over":
			return "30 units • %.1f s pressing • ×%.2f value • +%.0f charge" % [30.0 / stats.press, stats.value, 30 * stats.charge_on_deposit]
		"s_hive", "s_over":
			return "%d pickers • %d breakers • ×%.2f away / ×%.2f near" % [stats.pickers, stats.breakers, stats.bot_eff, stats.bot_eff * stats.bot_near]
		"b_storm", "b_rewild":
			var n := Game.total_restored()
			return "Land ×%.1f • District power +%d%% → +%d%% after one more" % [stats.life_income, roundi(100 * stats.zone_power * n), roundi(100 * stats.zone_power * (n + 1))]
	return "70 HP • %d plain hits • %.1f/s • +%d%% at full combo" % [hits(stats, 70, 4, heal), stats.rate, roundi(200 * stats.combo)]
