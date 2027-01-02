extends Node
## Player progress: currencies, upgrades, derived stats, per-city state, settings and saves.

signal watts_changed(value: float, delta: float)
signal cores_changed(value: int, delta: int)      ## delta: how many were earned, 0 when they are spent or refunded
signal chips_changed(value: int, delta: int)      ## delta: how many were earned, 0 when they are spent or refunded
signal stats_changed
signal upgraded(id: String)
signal os_installed(tier: int)
signal zone_restored(city: String, zone: int)
signal city_unlocked(city: String)
signal toast(text: String, kind: String)

const SETTINGS := "user://settings.json"
const DEFAULT_SETTINGS := {
	"master": .9, "music": .8, "sfx": .9, "ambience": .8,
	"mouse_sens": 1.0, "pad_sens": 1.0, "invert_y": false, "fov": 72.0, "shake": 1.0, "rumble": true, "aim_help": true,
	"quality": 1, "taa": false, "fullscreen": false, "vsync": true, "scale": 1.0, "damage_numbers": true,
	"assist_battery": false, "text_scale": 1.0, "brightness": 1.0,
}

const FIRST_HAUL := 4

const SAVE_VERSION := 2      ## 2: the whole of Portland. A later change of the format has to read version 2

var _quitting := false
var watts := 0.0
var first_haul_paid := false
var total_watts := 0.0
var cores := 0
var os := 1               ## tier of the OS, 1 to Data.OS_TIERS.size()
var chips := 0
var total_chips := 0      ## ever earned
var salvage := 0.0        ## circuits broken since the last Chip that lay in the trash
var skills := {}
var bed_rewire := false
var first_doctrine := ""  ## first choice only, "-" once refunded or rewired
var pin := ""             ## the upgrade pinned as the next goal, see goal()
var stat := {}
var city := "portland"
var unlocked := ["portland"]
var cities := {}          ## key -> {"zones": [0..1], "restored": [bool], "dead": PackedInt32Array, "heal": float, "species": [], "memories": [int], "capsules": [int], "met": {species: district}, "counted": its dead trash is in `kinds`}
var shift := 1            ## of the loaded city. 1 is the first, which stays restored for good; see "shifts" below
var shifts := {}          ## key -> the state of the latest later shift, as in `cities`, with its number as "shift"
var compound := {}        ## the Recycling Compound, see clean_compound()
var play_time := 0.0
# Solo uses the first seat. Keep the second streak even while playing alone.
const UPTIME_CAP := 5.0 * 3600
const UPTIME_MAX := .5
var uptime := PackedFloat64Array([0, 0])
var best_uptime := PackedFloat64Array([0, 0])
var broken_total := 0
var kinds := {}           ## trash id -> how many were broken, in all cities
var tutorial := 0         ## the lesson that is due, see Lessons
var hinted := []          ## one-time hints that were shown or not needed, Lessons.HINTS
var throws := 0           ## items thrown, up to Carry.LESSONS
var settings := DEFAULT_SETTINGS.duplicate()
var third_person := true
var cam_dist := 4.6
var save_path := "user://save.json"
var save_enabled := true
var has_save := false
var outdated := false      ## the save was from before SAVE_VERSION, so a new game began. The title screen says so
var classic: bool = OS.get_cmdline_user_args().has("--classic") or OS.get_cmdline_user_args().has("--smoke")      ## tests: the first, small Portland
var away_gain := 0.0      ## Watts the living cities gathered while the game was closed, until play begins and the player is told


var diary := PlayDiary.new()


func _ready() -> void:
	upgraded.connect(func(id): diary.event("purchase", id, "player", rank(id)))
	os_installed.connect(func(tier): diary.event("purchase", "os", "player", tier))
	zone_restored.connect(func(_key, zone): diary.event("restore", str(zone)))
	process_mode = PROCESS_MODE_ALWAYS
	compound = clean_compound({})      # not earlier: Data has to know the lanes
	load_settings()
	has_save = FileAccess.file_exists(save_path)
	recompute()


func _process(dt: float) -> void:
	if not get_tree().paused:
		play_time += dt
		if diary.file:
			diary.tick(dt)


func new_game() -> void:
	diary.stop()
	bed_rewire = false
	first_doctrine = ""
	first_haul_paid = false
	watts = 0; total_watts = 0; cores = 0; os = 1; chips = 0; total_chips = 0; salvage = Data.CHIP_SALVAGE - Data.CHIP_FIRST; skills = {}; pin = ""; city = "portland"; unlocked = ["portland"]; cities = {}; shift = 1; shifts = {}; compound = clean_compound({})
	uptime.fill(0)
	best_uptime.fill(0)
	play_time = 0; broken_total = 0; kinds = {}; tutorial = 0; hinted = []; throws = 0; away_gain = 0
	recompute()


# ---- currencies -------------------------------------------------------------
func advance_uptime(slot: int, dt: float) -> void:
	uptime[slot] += dt
	best_uptime[slot] = maxf(best_uptime[slot], uptime[slot])


static func uptime_bonus(seconds: float) -> float:
	return UPTIME_MAX * minf(seconds / UPTIME_CAP, 1.0)


func recycling_bonus() -> float:
	var first := uptime_bonus(uptime[0])
	return first if Controls.seats.is_empty() else (first + uptime_bonus(uptime[1])) * .5


static func uptime_clock(seconds: float) -> String:
	var t := int(seconds)
	return "%02d:%02d:%02d" % [t / 3600, t / 60 % 60, t % 60]


## Apply the current bonus once, when scrap, biogas or a stored block pays out.
func recycling_value(base: float) -> float:
	return base * (1.0 + recycling_bonus())


func recycle(base: float) -> float:
	var paid := recycling_value(base)
	add_watts(paid)
	return paid


func add_watts(v: float) -> void:
	watts += v
	if v > 0:
		total_watts += v
	watts_changed.emit(watts, v)


func reward_first_haul(units: PackedFloat32Array) -> void:
	if first_haul_paid:
		return
	for amount in units:
		if amount > 0:
			first_haul_paid = true
			add_watts(FIRST_HAUL)
			toast.emit("First haul!  +%d W bonus" % FIRST_HAUL, "watts")
			Sfx.play("watts", -9)
			return


func add_cores(n: int) -> void:
	var had := os_reason() == ""
	cores += n
	cores_changed.emit(cores, n)
	if not had and os_reason() == "":
		toast.emit("OS %d can be installed" % (os + 1), "cores")


func add_chips(n: int) -> void:
	chips += n
	total_chips += n
	Sfx.play("streak", -8, 1.5)
	chips_changed.emit(chips, n)


## Something with this many units of circuits was broken in the city. Returns how many Chips lay in it.
func break_circuits(units: float) -> int:
	salvage += units
	var found := int(salvage / Data.CHIP_SALVAGE)
	if found > 0:
		salvage -= found * Data.CHIP_SALVAGE
		add_chips(found)
		toast.emit("Rare salvage  +" + chips_text(found), "chips")
	return found


static func cores_text(n: int) -> String:
	return "%d Core%s" % [n, "" if n == 1 else "s"]


static func chips_text(n: int) -> String:
	return "%d Chip%s" % [n, "" if n == 1 else "s"]


# ---- skills -----------------------------------------------------------------
func rank(id: String) -> int:
	return skills.get(id, 0)


func cost(id: String, r := -1) -> float:
	var s: Array = Data.SKILLS[id]
	var c: float = s[4] * pow(s[5], rank(id) if r < 0 else r)
	return snappedf(c, 1.0) if c < 100 else snappedf(c, pow(10, floorf(log(c) / log(10)) - 1))


func core_cost(id: String) -> int:
	return Data.SKILLS[id][6] if rank(id) == 0 else 0


func chip_cost(id: String, r := -1) -> int:
	var level := rank(id) if r < 0 else r
	# Only the first drone is discounted.
	if id == "s_haul" and level > 0:
		return 4 * (level + 1)
	return Data.CHIP_COST.get(id, 0) * (level + 1)


## Everything that is missing for a price, or "".
func _short(price: float, chip_price: int, core_price := 0) -> String:
	var out: Array[String] = []
	if cores < core_price:
		out.append(cores_text(core_price))
	if chips < chip_price:
		out.append(chips_text(chip_price))
	if watts < price:
		out.append("%s W" % fmt(price))
	return "Needs " + " and ".join(out) if out else ""


func has_truck_bay() -> bool:
	return city == "portland" and not classic


## The truck is local to the current shift. Its fittings stay in the upgrade web.
func needs_truck(id: String) -> bool:
	if not has_truck_bay() or not Data.SKILLS.has(id) or Data.SKILLS[id][0] != "fleet":
		return false
	var state: Dictionary = shifts.get(city, {}) if shift > 1 else cities.get(city, {})
	return not state.get("truck", {}).get("own", false)


func uses_repair_money(price: float) -> bool:
	return watts >= price and watts - price < Truck.PRICE and needs_truck(pin)


## What stands in the way of the next rank, whatever you can pay, or "".
func gate(id: String) -> String:
	var s: Array = Data.SKILLS[id]
	if rank(id) >= s[3]:
		return "MAXED"
	if s[0] == "fleet" and not has_truck_bay():
		return "Needs a truck bay in Portland"
	if needs_truck(id):
		return "Needs truck repair at the Drop-off (%d W)" % Truck.PRICE
	for q in s[7]:
		if rank(q[0]) < q[1]:
			return "Needs %s rank %d" % [Data.SKILLS[q[0]][1], q[1]]
	var other := Data.fork_partner(id)
	if other != "" and rank(other) > 0:
		return "%s is chosen. Rewire to switch." % Data.SKILLS[other][1]
	if rank(id) >= Data.max_rank(id, os):
		return "Needs OS %d" % Data.os_for(id, rank(id) + 1)
	return ""


const RESERVED := "Saving for truck repair"


## The first unmet requirement, including a voluntary truck repair reserve.
func locked_reason(id: String, spend_reserve := false) -> String:
	var why := gate(id)
	if why != "":
		return why
	var price := cost(id)
	why = _short(price, chip_cost(id), core_cost(id))
	if why == "" and not spend_reserve and uses_repair_money(price):
		return RESERVED
	return why


## Every upgrade that can be bought right now, the cheapest first.
func ready_upgrades() -> Array[String]:
	var out: Array[String] = []
	for id: String in Data.SKILLS:
		if locked_reason(id) == "":
			out.append(id)
	out.sort_custom(func(a, b): return cost(a) < cost(b))
	return out


## Can this upgrade be a goal? It may still wait for another one or for the OS, but not for a Rewire.
func can_pin(id: String) -> bool:
	return Data.SKILLS.has(id) and rank(id) < Data.SKILLS[id][3] and rank(Data.fork_partner(id)) == 0


## Pin an upgrade as the next goal, or take the pin off again. There is only one pin.
func toggle_pin(id: String) -> bool:
	if pin != id and not can_pin(id):
		return false
	pin = "" if pin == id else id
	return true


## A Fleet pin sleeps outside Portland without losing the player's choice.
func active_pin() -> bool:
	return can_pin(pin) and (has_truck_bay() or Data.SKILLS[pin][0] != "fleet")


## The upgrade to work toward: the pinned one, else the cheapest that can be bought, else the cheapest that lacks only its price.
## "" when there is none.
func goal() -> String:
	if active_pin():
		return pin
	var can := ready_upgrades()
	if can.size():
		return can[0]
	var best := ""
	for id: String in Data.SKILLS:
		if gate(id) == "" and (best == "" or cost(id) < cost(best)):
			best = id
	return best


func buy(id: String, spend_reserve := false) -> bool:
	if locked_reason(id, spend_reserve) != "":
		return false
	var cc := core_cost(id)
	var chip_price := chip_cost(id)
	if diary.file:
		diary.event("skill_watts", id, "player", cost(id))
	watts -= cost(id)
	chips -= chip_price
	skills[id] = rank(id) + 1
	if first_doctrine == "" and Data.fork_partner(id) != "":
		first_doctrine = id
	if pin == id or not can_pin(pin):      # reached, or shut out by this choice
		pin = ""
	if cc:
		cores -= cc
		cores_changed.emit(cores, 0)
	if chip_price:
		chips_changed.emit(chips, 0)
	recompute()
	watts_changed.emit(watts, 0)
	upgraded.emit(id)
	return true


## "" when this machine of the compound can be built, else the reason.
func build_reason(id: String) -> String:
	if compound.machines.has(id):
		return "BUILT"
	if not Data.machines[id].has("cost"):
		return "Always there"
	if uses_repair_money(Data.machines[id].cost):
		return RESERVED + ". Unpin Fleet first."
	return _short(Data.machines[id].cost, int(Data.machines[id].get("chip_cost", 0)))


func build(id: String) -> bool:
	if build_reason(id) != "":
		return false
	watts -= Data.machines[id].cost
	chips -= int(Data.machines[id].get("chip_cost", 0))
	compound.machines[id] = new_machine()
	watts_changed.emit(watts, 0)
	chips_changed.emit(chips, 0)
	return true


# ---- the OS -----------------------------------------------------------------
## "" when the next tier can be installed, else the reason.
func os_reason() -> String:
	return "NEWEST" if os >= Data.OS_TIERS.size() else _short(0, 0, Data.OS_TIERS[os].cores)


## The tier stays for good: Rewire does not touch it.
func install_os() -> bool:
	if os_reason() != "":
		return false
	cores -= Data.OS_TIERS[os].cores
	os += 1
	cores_changed.emit(cores, 0)
	os_installed.emit(os)
	return true


## "" when a Core can be assembled, else the reason. It takes the Disassembler, so nobody can spend the Chips for it on Cores.
func assemble_reason() -> String:
	return _short(0, Data.CORE_CHIPS) if compound.machines.has("disassembler") else "Needs the Disassembler"


func assemble_core() -> bool:
	if assemble_reason() != "":
		return false
	chips -= Data.CORE_CHIPS
	chips_changed.emit(chips, 0)
	add_cores(1)
	return true


func refundable(id: String) -> bool:
	return (id == first_doctrine or first_doctrine == "legacy") and rank(id) == 1 and Data.fork_partner(id) != ""


func undo_doctrine(id: String) -> bool:
	if not refundable(id):
		return false
	first_doctrine = "-"
	skills.erase(id)
	watts += cost(id, 0)
	cores += Data.SKILLS[id][6]
	chips += chip_cost(id, 0)
	recompute()
	watts_changed.emit(watts, 0)
	cores_changed.emit(cores, 0)
	chips_changed.emit(chips, 0)
	return true


func rewire_receipt() -> Dictionary:
	var parts := 0
	var refund := 0
	var back := 0.0
	for id in skills:
		for r in skills[id]:
			back += cost(id, r)
			parts += chip_cost(id, r)
		refund += Data.SKILLS[id][6]
	var paid := back * (1.0 if bed_rewire else Data.RESPEC_REFUND)
	return {"watts": paid, "lost": back - paid, "chips": parts, "cores": refund}


func respec() -> void:
	var receipt := rewire_receipt()
	if first_doctrine != "":
		first_doctrine = "-"
	chips += receipt.chips
	cores += receipt.cores
	skills = {}
	watts += receipt.watts
	bed_rewire = false
	recompute()
	watts_changed.emit(watts, 0)
	cores_changed.emit(cores, 0)
	chips_changed.emit(chips, 0)


static func derive(ranks: Dictionary) -> Dictionary:
	var out := Data.BASE.duplicate()
	for pass_ in ["+", "x"]:   # all additions first, then all multipliers
		for id in ranks:
			var eff: Dictionary = Data.SKILLS[id][8]
			for k in eff:
				if eff[k][0] == pass_:
					if pass_ == "+":
						out[k] += eff[k][1] * ranks[id]
					elif eff[k].size() == 3:
						out[k] *= pow(1.0 + eff[k][1], mini(3, ranks[id])) * pow(1.0 + eff[k][2], maxi(0, ranks[id] - 3))
					else:
						out[k] *= pow(1.0 + eff[k][1], ranks[id])
	if Controls.seats.size() > 1:
		out.bot_bin *= 1.25
		if out.haulers > 0:
			out.haulers += 1
	return out


func recompute() -> void:
	stat = derive(skills)
	stats_changed.emit()


# ---- world-dependent multipliers ---------------------------------------------
## The state of a city as it is now: of the later shift while you work on one.
func city_state(key := city) -> Dictionary:
	return shifts[key] if shift > 1 and key == city else record(key)


## What the first shift left, which no later one can take away. Memories, time capsules, species and first meetings are kept only here.
func record(key := city) -> Dictionary:
	if not cities.has(key):
		cities[key] = {"zones": [], "restored": [], "dead": [], "heal": 0.0, "species": [], "memories": [], "capsules": [], "met": {}, "counted": true}
	return cities[key]


func zones_restored(key: String) -> int:
	return city_state(key).restored.count(true) if cities.has(key) else 0


## Every district restored so far, in all shifts.
func total_restored() -> int:
	var n := 0
	for k in cities:
		n += cities[k].restored.count(true)
	for k in shifts:
		n += (shifts[k].shift - 2) * cities[k].restored.size() + shifts[k].restored.count(true)
	return n


# ---- shifts --------------------------------------------------------------------
static func _finished(st: Dictionary) -> bool:
	return not st.restored.is_empty() and not false in st.restored


## The later shift that this city offers: the one that was begun, else the next. 0 until the city is restored.
func shift_open(key: String) -> int:
	if not cities.has(key) or not _finished(cities[key]):
		return 0
	if not shifts.has(key):
		return 2
	return shifts[key].shift + int(_finished(shifts[key]))


func shift_begun(key: String) -> bool:
	return shifts.has(key) and shifts[key].shift == shift_open(key)      # else that one is finished


## Which city, and which shift of it, is loaded next. A new later shift starts here, and replaces the finished one before it.
func enter(key: String, n := 1) -> void:
	diary.depart()
	city = key
	shift = n
	if n > 1 and (not shifts.has(key) or shifts[key].shift != n):
		shifts[key] = {"shift": n, "zones": [], "restored": [], "dead": [], "heal": 0.0, "species": [], "counted": true}
		cities[key].heal = 1.0      # its last blooms open while you are away


func city_title(key := city, n := shift) -> String:
	return Data.CITIES[key].title + (", SHIFT %d" % n if n > 1 else "")


## step = Data.SHIFT_HP or Data.SHIFT_VALUE.
static func shift_mult(step: Array, n: int) -> float:
	return step[0] * pow(step[1], n - 2) if n > 1 else 1.0


## How tough the trash of the loaded city is.
func city_hp() -> float:
	return Data.CITIES[city].hp * shift_mult(Data.SHIFT_HP, shift)


## What its scrap is worth.
func city_value() -> float:
	return Data.CITIES[city].value * shift_mult(Data.SHIFT_VALUE, shift)


func total_memories() -> int:
	var n := 0
	for k in cities:
		n += cities[k].memories.size()
	return n


func total_species() -> int:
	var n := 0
	for k in cities:
		n += cities[k].species.size()
	return n


func damage_mult(heal: float) -> float:
	return damage_for(stat, heal)


func damage_for(stats: Dictionary, heal: float) -> float:
	return (1.0 + stats.canopy * heal) * (1.0 + stats.zone_power * total_restored())


func value_mult(heal: float) -> float:
	return stat.value * (1.0 + stat.pollen * heal) * (1.0 + stat.species * total_species()) * (1.0 + stat.memory * total_memories())


## Watts one unit of a material brings in the current city.
func unit_value(mat: String, heal: float) -> float:
	return Data.MAT_VALUE[mat] * stat["v_" + mat] * value_mult(heal) * city_value()


## Watts in a power cell that lies in trash of this tier.
func power_cell(tier: int) -> float:
	return Data.TIER_UNITS[tier - 1] * 12 * city_value() * stat.value


## Watts per second from living land in every city, plus bots left behind. During a later shift the restored city goes on earning.
func passive_income() -> float:
	var solar := 0.0
	var w := 0.0
	for k in cities:
		var c: Dictionary = cities[k]
		if c.get("school_solar", {}).get("on", false):
			solar += SchoolSolar.RATE
		var v: float = Data.CITIES[k].value
		w += c.heal * v * (.4 + stat.photo * 1.2) * stat.life_income
		if k != city or shift > 1:
			w += c.restored.count(true) * v * stat.bot_away * (stat.pickers + stat.breakers) * .8
	return solar + w * (1.0 + stat.species * total_species())


func restore_zone(key: String, zone: int) -> void:
	var st := city_state(key)
	if st.restored[zone]:
		return
	st.restored[zone] = true
	add_cores(1)
	if not zone in record(key).memories:
		record(key).memories.append(zone)
	if st.restored.count(false) == 0:
		add_cores(2)
	zone_restored.emit(key, zone)
	var i := Data.CITY_ORDER.find(key)
	if zones_restored(key) >= Data.ZONES_TO_UNLOCK and i + 1 < Data.CITY_ORDER.size():
		var nxt: String = Data.CITY_ORDER[i + 1]
		if not nxt in unlocked:
			unlocked.append(nxt)
			city_unlocked.emit(nxt)
	save()


# ---- persistence -------------------------------------------------------------
func save() -> void:
	if not save_enabled:
		return
	var d := {"v": SAVE_VERSION, "watts": watts, "total": total_watts, "cores": cores, "os": os, "chips": chips, "total_chips": total_chips, "salvage": salvage, "skills": skills, "bed_rewire": bed_rewire, "first_doctrine": first_doctrine, "pin": pin, "city": city, "unlocked": unlocked,
		"cities": cities, "shift": shift, "shifts": shifts, "compound": compound, "time": play_time,
		"uptime": Array(uptime), "best_uptime": Array(best_uptime), "broken": broken_total, "kinds": kinds, "tutorial": tutorial, "hinted": hinted, "throws": throws, "third": third_person, "cam": cam_dist,
		"first_haul_paid": first_haul_paid, "at": Time.get_unix_time_from_system()}
	# Write to a temp file first, so a crash cannot leave a half-written save.
	var f := FileAccess.open(save_path + ".tmp", FileAccess.WRITE)
	if f == null:
		push_warning("Could not save: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(d))
	f.close()
	if DirAccess.rename_absolute(save_path + ".tmp", save_path) != OK:
		push_warning("Could not replace the save")
		return
	diary.event("save")
	has_save = true


## A machine that was just built. All Watts in it are what the scrap was worth when it came in:
## {"buffer": {stream: units that wait}, "value": their Watts, "load": units in the running batch, "load_value": their Watts,
## "batch": seconds into it, "blocks": [{"units", "watts"}], the oldest first}
static func new_machine() -> Dictionary:
	return {"buffer": {}, "value": 0.0, "load": 0.0, "load_value": 0.0, "batch": 0.0, "blocks": []}


static func _seat_time(values: Variant, slot: int) -> float:
	return _amount(values[slot]) if values is Array and values.size() > slot else 0.0


## A number from a save: 0 if it is broken or negative.
static func _amount(v: Variant) -> float:
	return maxf(0, v) if (v is float or v is int) and is_finite(v) else 0.0


## The state of the compound from a save, with defaults for all that is missing or broken:
## {"queue": units per material that wait for the Reclaimer, "owed": Watts pressed but not paid out yet,
## "lanes": {stream: a key of Data.LANE_SHARE},
## "machines": {id: machine, see new_machine()}, only those that are built}
static func clean_compound(saved: Variant) -> Dictionary:
	var out := {"queue": [0.0, 0.0, 0.0, 0.0, 0.0], "owed": 0.0, "lanes": {}, "machines": {}}
	for stream in Data.lanes:
		out.lanes[stream] = "half"
	if not saved is Dictionary:
		return out
	var waits = saved.get("queue")
	if waits is Array and waits.size() == 5:
		out.queue = waits.map(func(u): return maxf(0, float(u)))
	out.owed = maxf(0, float(saved.get("owed", 0)))
	var set_ = saved.get("lanes")
	if set_ is Dictionary:
		for stream in out.lanes:
			if set_.get(stream) in Data.LANE_SHARE:
				out.lanes[stream] = set_[stream]
	var had = saved.get("machines")
	if had is Dictionary:
		for id in had:
			if Data.machines.has(id) and had[id] is Dictionary:
				var made := new_machine()
				out.machines[id] = made
				for k in ["value", "load", "load_value", "batch"]:
					made[k] = _amount(had[id].get(k))
				var blocks = had[id].get("blocks")
				for b in blocks if blocks is Array else []:
					if b is Dictionary:
						made.blocks.append({"units": _amount(b.get("units")), "watts": _amount(b.get("watts"))})
				var buffer = had[id].get("buffer")
				if buffer is Dictionary:
					for stream in buffer:
						made.buffer[stream] = _amount(buffer[stream])
	return out


func load_game() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not d is Dictionary or not d.has("skills"):
		return false
	if int(d.get("v", 1)) < SAVE_VERSION:      # Portland was another map. The old file stays beside the new one
		DirAccess.rename_absolute(save_path, save_path.get_basename() + "-v%d.json" % int(d.get("v", 1)))
		has_save = false
		outdated = true
		return false
	new_game()
	watts = d.watts; total_watts = d.total; cores = int(_amount(d.get("cores"))); city = d.city
	first_haul_paid = d.get("first_haul_paid", true)      # older saves have no delivery history
	unlocked = d.unlocked; play_time = d.time; broken_total = int(d.broken); tutorial = int(d.get("tutorial", 99)); throws = int(d.get("throws", 0))
	for slot in uptime.size():
		uptime[slot] = _seat_time(d.get("uptime"), slot)
		best_uptime[slot] = maxf(uptime[slot], _seat_time(d.get("best_uptime"), slot))
	var told = d.get("hinted")
	hinted = told if told is Array else Lessons.HINTS.values()      # older saves belong to players who have found their way
	chips = int(_amount(d.get("chips"))); total_chips = maxi(chips, int(_amount(d.get("total_chips"))))      # older saves have none
	if d.has("salvage"):
		salvage = _amount(d.salvage)
	third_person = d.get("third", true); cam_dist = d.get("cam", 4.6)
	var had: Dictionary = d.get("kinds", {})
	for id in had:
		kinds[id] = int(had[id])
	for id in d.skills:
		if Data.SKILLS.has(id):
			skills[id] = mini(int(d.skills[id]), Data.SKILLS[id][3])
	# Saves from the coupled bed could have invested in Chassis for cargo space.
	bed_rewire = d.get("bed_rewire", rank("c_carry") > 0 or rank("f_bed") > 0) == true
	first_doctrine = str(d.get("first_doctrine", ""))
	if first_doctrine == "":
		for id in skills:
			if Data.fork_partner(id) != "":
				# Old saves have no purchase order. Allow a single choice of refund.
				first_doctrine = "legacy"
				break
	var goal_ = d.get("pin")      # older saves have none
	if goal_ is String and can_pin(goal_):
		pin = goal_
	os = clampi(int(_amount(d.get("os"))), 1, Data.OS_TIERS.size())
	for id in skills:      # older saves have no OS: they get the one their robots need, so Rewire takes nothing away
		os = maxi(os, Data.os_for(id, skills[id]))
	for k in d.cities:
		if Data.CITIES.has(k):
			var c: Dictionary = d.cities[k]
			if k == "portland" and not c.has("fountain"):
				c.fountain = mini(broken_total, YardFountain.GOAL)  # credit earlier play on the old save
			c.memories = c.memories.map(func(x): return int(x))
			c.capsules = c.get("capsules", []).map(func(x): return int(x))
			c.met = c.get("met", {})
			if not d.has("kinds"):      # from before the journal, or saved again by such a version
				c.erase("counted")
			cities[k] = c
	var later: Dictionary = d.get("shifts", {})
	for k in later:
		if cities.has(k):
			later[k].shift = int(later[k].shift)
			shifts[k] = later[k]
	if shifts.has(city) and int(d.get("shift", 1)) == shifts[city].shift:
		shift = shifts[city].shift
	compound = clean_compound(d.get("compound"))      # older saves have none
	recompute()
	gather_away(Time.get_unix_time_from_system() - float(d.get("at", 0)))
	return true


## Pays what the living cities gathered while the game was closed for this many seconds: half of their income, for 8 hours at most.
func gather_away(seconds: float) -> void:
	var away := clampf(seconds, 0, 8 * 3600)
	var earned := passive_income() * away * .5
	if away > 120 and earned > 1:
		add_watts(earned)
		away_gain = earned


## Settings that the game no longer has stay behind in the file, until it is written again.
func load_settings() -> void:
	if FileAccess.file_exists(SETTINGS):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
		if d is Dictionary:
			for k in d:
				if settings.has(k):
					settings[k] = d[k]


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))


static func fmt(v: float) -> String:
	if v < 1000:
		return str(int(v)) if v >= 10 or v == floorf(v) else "%.1f" % v
	var u := ["", "K", "M", "B", "T", "Qa", "Qi", "Sx"]
	var i := mini(int(log(v) / log(1000)), u.size() - 1)
	var x := v / pow(1000, i)
	return ("%.2f" if x < 10 else "%.1f" if x < 100 else "%.0f") % x + u[i]


## Stop the city (including its fountains) before the last sound, then let the
## audio thread retire its playbacks while the main loop is still running.
func quit_game(code := 0) -> void:
	if _quitting:
		return
	_quitting = true
	var tree := get_tree()
	var recording := not Engine.get_write_movie_path().is_empty()
	if recording:
		# Keep the last shot on screen while Movie Maker mixes the last buffers.
		tree.current_scene.process_mode = PROCESS_MODE_DISABLED
		for player in tree.current_scene.find_children("*", "AudioStreamPlayer3D", true, false):
			player.stop()
	else:
		tree.current_scene.queue_free()
		await tree.current_scene.tree_exited
		await tree.process_frame
	Sfx.set_process(false)
	for source in Sfx.get_children():
		if source is AudioStreamPlayer or source is AudioStreamPlayer3D:
			source.stop()
	if recording:
		for frame in 3:
			await tree.process_frame
	else:
		# Fixed-FPS tests can run faster than the mixer. Use real time.
		var deadline := Time.get_ticks_msec() + 250
		while Time.get_ticks_msec() < deadline:
			await tree.process_frame
	tree.quit(code)
