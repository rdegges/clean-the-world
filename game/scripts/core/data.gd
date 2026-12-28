extends Node
## Static game data and tuning. All balance numbers live here. tools/balance checks them.

const MATERIALS := ["organics", "polymers", "metals", "glass", "circuits"]
const MAT_NAME := {"organics": "Organics", "polymers": "Polymers", "metals": "Metals", "glass": "Glass", "circuits": "Circuits"}
const MAT_COLOR := {
	"organics": Color("8a7a4a"), "polymers": Color("5f8fa3"), "metals": Color("b57d52"),
	"glass": Color("8fc0ac"), "circuits": Color("e0b23c")}
const MAT_VALUE := {"organics": 1.0, "polymers": 1.3, "metals": 1.8, "glass": 1.5, "circuits": 4.0}

## Index 0 = tier 1.
const TIER_HP := [2.0, 6.0, 20.0, 70.0, 260.0, 900.0]
const TIER_UNITS := [1.0, 2.0, 4.0, 10.0, 26.0, 70.0]
const TIER_CHUNKS := [1, 2, 3, 5, 9, 14]
const TIER_SHARE := [.40, .29, .18, .085, .035, .010]

const ZONE_RESTORE := 0.90      ## share of a district's trash mass that must go before it is restored
const ZONES_TO_UNLOCK := 3      ## restored districts needed before the next city opens
const SHUTDOWN_KEEP := 0.5
const RESPEC_REFUND := 0.85

const CITIES := {
	"portland": {"title": "PORTLAND", "place": "Tom McCall Waterfront", "country": "Oregon, USA", "geo": Vector2(-122.7, 45.5), "hp": 1.0, "value": 1.0},
	"los_angeles": {"title": "LOS ANGELES", "place": "Santa Monica Pier", "country": "California, USA", "geo": Vector2(-118.5, 34.0), "hp": 3.6, "value": 2.6},
	"san_francisco": {"title": "SAN FRANCISCO", "place": "Crissy Field & the Golden Gate", "country": "California, USA", "geo": Vector2(-122.4, 37.8), "hp": 12.0, "value": 6.5},
	"miami": {"title": "MIAMI", "place": "Ocean Drive", "country": "Florida, USA", "geo": Vector2(-80.1, 25.8), "hp": 38.0, "value": 16.0},
	"washington_dc": {"title": "WASHINGTON D.C.", "place": "The National Mall", "country": "District of Columbia, USA", "geo": Vector2(-77.0, 38.9), "hp": 120.0, "value": 40.0},
	"hong_kong": {"title": "HONG KONG", "place": "Tsim Sha Tsui & Victoria Harbour", "country": "China", "geo": Vector2(114.2, 22.3), "hp": 380.0, "value": 100.0},
}
const CITY_ORDER := ["portland", "los_angeles", "san_francisco", "miami", "washington_dc", "hong_kong"]

## Base stats before upgrades.
const BASE := {
	"power": 1.0, "rate": 1.7, "reach": 2.5, "splash": 0.75, "crit": 0.0, "crit_mult": 2.0, "combo": 0.0,
	"big_mult": 1.0, "small_mult": 1.0, "quake": 0.0,
	"slam": 0.0, "slam_power": 5.0, "slam_radius": 3.2, "wave": 0.0, "wave_power": 14.0, "wave_range": 12.0,
	"carry": 14.0, "battery": 100.0, "drain": 1.0, "speed": 4.3, "sprint": 1.55, "jump": 1.0, "dash": 0.0, "recall": 0.0,
	"solar": 0.0, "blackbox": 0.0,
	"magnet": 1.9, "value": 1.0, "press": 5.0, "pull": 0.0, "pull_range": 9.0, "scan": 30.0, "lucky": 0.0, "relay": 0.0,
	"v_organics": 1.0, "v_polymers": 1.0, "v_metals": 1.0, "v_glass": 1.0, "v_circuits": 1.0, "charge_on_deposit": 0.0,
	"pickers": 0.0, "breakers": 0.0, "haulers": 0.0, "sowers": 0.0, "bot_power": 1.6, "bot_speed": 1.0, "bot_bin": 10.0,
	"bot_eff": 1.0, "bot_near": 1.0, "bot_away": 0.0,
	"heal_speed": 1.0, "heal_spread": 1.0, "photo": 0.0, "species": 0.0, "heal_drain": 0.0, "pollen": 0.0, "canopy": 0.0,
	"zone_power": 0.0, "memory": 0.0, "life_income": 1.0,
}

const BRANCHES := {
	"demolition": {"name": "DEMOLITION", "color": Color("d1553a"), "angle": -90.0, "blurb": "Break bigger things, faster."},
	"chassis": {"name": "CHASSIS", "color": Color("5f93c4"), "angle": -18.0, "blurb": "Go further, carry more, stay powered."},
	"logistics": {"name": "LOGISTICS", "color": Color("d9a13b"), "angle": 54.0, "blurb": "Pull scrap in and sell it for more."},
	"swarm": {"name": "SWARM", "color": Color("48b3a5"), "angle": 126.0, "blurb": "Build helpers that never stop."},
	"biosphere": {"name": "BIOSPHERE", "color": Color("7fae4b"), "angle": 198.0, "blurb": "Let the healed city pay you back."},
}

## id: [branch, name, description ({v} = effect at the current rank), max rank, cost, cost growth, cores,
##      requires [[id, rank], ...], effects {stat: [op, value per rank]}, [depth, lane]]
## op "+" adds per rank. op "x" multiplies by (1 + value) per rank.
## Nodes that share a "fork" are exclusive (FORKS).
const SKILLS := {
	# --- DEMOLITION
	"d_pow": ["demolition", "Heavier Fists", "+0.5 punch power per rank.", 10, 8, 1.34, 0, [], {"power": ["+", .5]}, [1, 0]],
	"d_rate": ["demolition", "Faster Pistons", "Punch 6% faster per rank.", 8, 14, 1.42, 0, [["d_pow", 1]], {"rate": ["x", .06]}, [2, -1]],
	"d_splash": ["demolition", "Wide Knuckles", "Each punch hits 0.22 m wider per rank.", 6, 30, 1.6, 0, [["d_pow", 3]], {"splash": ["+", .22]}, [2, 1]],
	"d_reach": ["demolition", "Long Arms", "+0.25 m reach per rank.", 4, 40, 1.8, 0, [["d_rate", 2]], {"reach": ["+", .25]}, [3, -2]],
	"d_slam": ["demolition", "Ground Slam", "Hold and release to slam both fists down. Hits everything around you.", 1, 120, 1, 1, [["d_pow", 5]], {"slam": ["+", 1]}, [3, 0]],
	"d_pow2": ["demolition", "Tungsten Knuckles", "Punch power x1.18 per rank.", 14, 150, 1.58, 0, [["d_pow", 5]], {"power": ["x", .18]}, [3, 2]],
	"d_sledge": ["demolition", "Doctrine: Sledge", "Punch power x2, but 25% slower. Crack the big wrecks early.", 1, 600, 1, 1, [["d_slam", 1]], {"power": ["x", 1.0], "rate": ["x", -.25]}, [4, -1]],
	"d_flurry": ["demolition", "Doctrine: Flurry", "Punch 60% faster and build combos twice as strong, but -15% power.", 1, 600, 1, 1, [["d_slam", 1]], {"rate": ["x", .6], "power": ["x", -.15], "combo": ["+", .25]}, [4, 1]],
	"d_slamp": ["demolition", "Slam: Dead Weight", "Slam damage x1.2 per rank.", 10, 260, 1.6, 0, [["d_slam", 1]], {"slam_power": ["x", .2]}, [4, 0]],
	"d_crit": ["demolition", "Fault Finding", "+4% chance to find a weak point.", 6, 420, 1.7, 0, [["d_rate", 4]], {"crit": ["+", .04]}, [4, -3]],
	"d_combo": ["demolition", "Rhythm Drive", "Steady hits build up to +10% damage per rank.", 5, 500, 1.8, 0, [["d_reach", 1]], {"combo": ["+", .10]}, [5, -2]],
	"d_critm": ["demolition", "Shatterpoint", "Weak point hits do +40% more per rank.", 6, 1500, 1.8, 0, [["d_crit", 3]], {"crit_mult": ["+", .4]}, [5, -3]],
	"d_slamr": ["demolition", "Slam: Shockplate", "+0.6 m slam radius per rank.", 5, 900, 1.9, 0, [["d_slamp", 2]], {"slam_radius": ["+", .6]}, [5, 0]],
	"d_big": ["demolition", "Wrecker's Eye", "+15% damage to large wrecks per rank.", 8, 800, 1.7, 0, [["d_pow2", 3]], {"big_mult": ["x", .15]}, [4, 3]],
	"d_small": ["demolition", "Litter Sweep", "+25% damage to small trash per rank.", 4, 350, 1.7, 0, [["d_splash", 2]], {"small_mult": ["x", .25]}, [5, 2]],
	"d_quake": ["demolition", "Chain Collapse", "Breaking anything large hits its neighbours for 12% of its toughness per rank.", 4, 6000, 2.2, 1, [["d_big", 3]], {"quake": ["+", .12]}, [5, 3]],
	"d_wave": ["demolition", "Kinetic Wave", "Release a wave of force that tears through whole heaps.", 1, 9000, 1, 2, [["d_slamr", 2]], {"wave": ["+", 1]}, [6, 0]],
	"d_wavep": ["demolition", "Wave: Resonance", "Wave damage x1.25 per rank.", 10, 14000, 1.6, 0, [["d_wave", 1]], {"wave_power": ["x", .25]}, [7, -1]],
	"d_waver": ["demolition", "Wave: Long Throw", "+3 m wave range per rank.", 5, 16000, 1.9, 0, [["d_wave", 1]], {"wave_range": ["+", 3.0]}, [7, 1]],
	# --- CHASSIS
	"c_carry": ["chassis", "Wider Hopper", "+7 carry capacity per rank.", 8, 10, 1.42, 0, [], {"carry": ["+", 7]}, [1, 0]],
	"c_batt": ["chassis", "Cell Bank", "+30 battery per rank.", 8, 16, 1.5, 0, [["c_carry", 1]], {"battery": ["+", 30]}, [2, 1]],
	"c_legs": ["chassis", "Servo Legs", "Walk 6% faster per rank.", 6, 22, 1.55, 0, [["c_carry", 1]], {"speed": ["x", .06]}, [2, -1]],
	"c_eff": ["chassis", "Regenerative Joints", "Use 8% less battery per rank.", 6, 80, 1.65, 0, [["c_batt", 2]], {"drain": ["x", -.08]}, [3, 2]],
	"c_carry2": ["chassis", "Compaction Rams", "Carry capacity x1.24 per rank.", 12, 140, 1.62, 0, [["c_carry", 4]], {"carry": ["x", .24]}, [3, 0]],
	"c_sprint": ["chassis", "Sprint Coupling", "Sprint 12% faster per rank.", 3, 90, 1.9, 0, [["c_legs", 2]], {"sprint": ["+", .16]}, [3, -2]],
	"c_dash": ["chassis", "Burst Thrusters", "Dash in any direction, straight through light trash.", 1, 400, 1, 1, [["c_sprint", 1]], {"dash": ["+", 1]}, [4, -2]],
	"c_jump": ["chassis", "Piston Jump", "Jump 25% higher per rank.", 3, 160, 1.9, 0, [["c_legs", 3]], {"jump": ["+", .25]}, [4, -3]],
	"c_recall": ["chassis", "Homing Beacon", "Return to the Reclaimer from anywhere.", 1, 700, 1, 1, [["c_eff", 2]], {"recall": ["+", 1]}, [4, 2]],
	"c_jug": ["chassis", "Doctrine: Juggernaut", "Carry capacity x2, but walk 12% slower.", 1, 800, 1, 1, [["c_carry2", 2]], {"carry": ["x", 1.0], "speed": ["x", -.12]}, [4, -1]],
	"c_cour": ["chassis", "Doctrine: Courier", "Move 25% faster on 30% less battery, but carry 15% less.", 1, 800, 1, 1, [["c_carry2", 2]], {"speed": ["x", .25], "drain": ["x", -.3], "carry": ["x", -.15]}, [4, 1]],
	"c_batt2": ["chassis", "Fusion Cell", "Battery x1.3 per rank.", 6, 1200, 1.8, 0, [["c_batt", 5]], {"battery": ["x", .3]}, [5, 1]],
	"c_solar": ["chassis", "Solar Skin", "Regain +0.5 battery per second per rank under clear skies. Works better as the city heals.", 5, 2200, 1.8, 0, [["c_recall", 1]], {"solar": ["+", .5]}, [5, 2]],
	"c_black": ["chassis", "Black Box", "Keep your whole load when the battery dies.", 1, 1500, 1, 0, [["c_batt", 4]], {"blackbox": ["+", 1]}, [4, 3]],
	# --- LOGISTICS
	"l_mag": ["logistics", "Magnet Coil", "+0.6 m pickup range per rank.", 8, 12, 1.5, 0, [], {"magnet": ["+", .6]}, [1, 0]],
	"l_val": ["logistics", "Cleaner Bales", "All scrap is worth x1.12 per rank.", 16, 28, 1.52, 0, [["l_mag", 1]], {"value": ["x", .12]}, [2, 0]],
	"l_press": ["logistics", "Press Hydraulics", "The Reclaimer works x1.3 faster per rank.", 10, 20, 1.55, 0, [["l_mag", 1]], {"press": ["x", .3]}, [2, -1]],
	"l_scan": ["logistics", "Survey Pulse", "+10 m scan range per rank.", 4, 36, 1.7, 0, [["l_mag", 2]], {"scan": ["+", 10]}, [2, 1]],
	"l_metal": ["logistics", "Sorting: Metals", "Metals are worth x1.25 per rank.", 6, 90, 1.75, 0, [["l_val", 2]], {"v_metals": ["x", .25]}, [3, -1]],
	"l_poly": ["logistics", "Sorting: Polymers", "Polymers are worth x1.3 per rank.", 6, 70, 1.75, 0, [["l_val", 2]], {"v_polymers": ["x", .3]}, [3, 0]],
	"l_org": ["logistics", "Sorting: Compost", "Organics are worth x1.35 per rank.", 6, 60, 1.75, 0, [["l_val", 2]], {"v_organics": ["x", .35]}, [3, 1]],
	"l_glass": ["logistics", "Sorting: Cullet", "Glass is worth x1.35 per rank.", 6, 260, 1.75, 0, [["l_poly", 2]], {"v_glass": ["x", .35]}, [4, 1]],
	"l_circ": ["logistics", "Circuit Harvest", "Circuits are worth x1.3 per rank.", 8, 420, 1.75, 0, [["l_metal", 2]], {"v_circuits": ["x", .3]}, [4, -2]],
	"l_pull": ["logistics", "Magnet Cannon", "Hold to drag loose scrap in from far away.", 1, 500, 1, 1, [["l_mag", 4]], {"pull": ["+", 1]}, [3, 2]],
	"l_pullr": ["logistics", "Cannon: Field Coils", "+3.5 m cannon range per rank.", 6, 700, 1.8, 0, [["l_pull", 1]], {"pull_range": ["+", 3.5]}, [4, 2]],
	"l_lucky": ["logistics", "Prospector", "+1.5% chance per rank that trash hides a power cell.", 5, 900, 1.9, 0, [["l_scan", 2]], {"lucky": ["+", .015]}, [4, 3]],
	"l_smelt": ["logistics", "Doctrine: Smelter", "All scrap is worth x1.6, but the press runs 40% slower.", 1, 1000, 1, 1, [["l_circ", 1]], {"value": ["x", .6], "press": ["x", -.4]}, [5, -1]],
	"l_over": ["logistics", "Doctrine: Overdrive", "The press runs x3 faster and every unit pressed recharges you.", 1, 1000, 1, 1, [["l_circ", 1]], {"press": ["x", 2.0], "charge_on_deposit": ["+", .5]}, [5, 0]],
	"l_relay": ["logistics", "Relay Pads", "Restored districts get a pad where you can drop off scrap and recharge.", 1, 2500, 1, 1, [["l_pullr", 1]], {"relay": ["+", 1]}, [5, 2]],
	# --- SWARM
	"s_pick": ["swarm", "Picker Bots", "+1 picker per rank. Pickers gather loose scrap and bring it home.", 6, 60, 2.1, 0, [], {"pickers": ["+", 1]}, [1, 0]],
	"s_bin": ["swarm", "Bigger Bins", "Bots carry x1.35 more per rank.", 10, 110, 1.6, 0, [["s_pick", 1]], {"bot_bin": ["x", .35]}, [2, -1]],
	"s_speed": ["swarm", "Bot Motors", "Bots move 10% faster per rank.", 6, 130, 1.65, 0, [["s_pick", 1]], {"bot_speed": ["x", .1]}, [2, 1]],
	"s_break": ["swarm", "Breaker Bots", "+1 breaker per rank. Breakers demolish trash on their own.", 6, 260, 2.2, 0, [["s_pick", 2]], {"breakers": ["+", 1]}, [3, 0]],
	"s_power": ["swarm", "Breaker Bits", "Breaker damage x1.3 per rank.", 16, 320, 1.56, 0, [["s_break", 1]], {"bot_power": ["x", .3]}, [4, 0]],
	"s_haul": ["swarm", "Hauler Drones", "+1 hauler per rank. Haulers empty your hopper while you work.", 4, 900, 2.6, 1, [["s_bin", 2]], {"haulers": ["+", 1]}, [3, -2]],
	"s_sow": ["swarm", "Sower Bots", "+1 sower per rank. Sowers walk healed ground and spread life.", 4, 700, 2.4, 0, [["s_speed", 2]], {"sowers": ["+", 1]}, [3, 2]],
	"s_brain": ["swarm", "Shared Mind", "All bot work +10% per rank.", 8, 2400, 1.75, 0, [["s_power", 3]], {"bot_eff": ["x", .1]}, [5, 0]],
	"s_hive": ["swarm", "Doctrine: Hive", "+2 pickers and +2 breakers, but each bot works 20% slower.", 1, 3000, 1, 1, [["s_power", 2]], {"pickers": ["+", 2], "breakers": ["+", 2], "bot_eff": ["x", -.2]}, [5, -1]],
	"s_over": ["swarm", "Doctrine: Overseer", "Bots near you work x2.2 harder.", 1, 3000, 1, 1, [["s_power", 2]], {"bot_near": ["x", 1.2]}, [5, 1]],
	"s_away": ["swarm", "Night Shift", "Bots you leave behind earn +25% per rank in finished districts.", 5, 5000, 1.9, 0, [["s_brain", 1]], {"bot_away": ["+", .25]}, [6, 0]],
	# --- BIOSPHERE
	"b_soil": ["biosphere", "Living Soil", "The land heals x1.3 faster per rank.", 5, 24, 1.7, 0, [], {"heal_speed": ["x", .3]}, [1, 0]],
	"b_photo": ["biosphere", "Photosynthesis", "Healed land gives power every second. +1 per rank, scaled by city.", 14, 60, 1.55, 0, [["b_soil", 1]], {"photo": ["+", 1]}, [2, 0]],
	"b_root": ["biosphere", "Deep Roots", "Healing spreads 20% wider per rank.", 4, 80, 1.8, 0, [["b_soil", 2]], {"heal_spread": ["+", .2]}, [2, -1]],
	"b_rain": ["biosphere", "Clean Rain", "Healed ground cuts battery use by 12% per rank.", 5, 120, 1.7, 0, [["b_soil", 2]], {"heal_drain": ["+", .12]}, [2, 1]],
	"b_pollen": ["biosphere", "Pollinators", "Scrap is worth up to +15% per rank as the city heals.", 8, 380, 1.7, 0, [["b_photo", 2]], {"pollen": ["+", .15]}, [3, -1]],
	"b_canopy": ["biosphere", "Canopy", "You hit up to +15% harder per rank as the city heals.", 8, 420, 1.7, 0, [["b_photo", 2]], {"canopy": ["+", .15]}, [3, 1]],
	"b_species": ["biosphere", "Menagerie", "+1% power income and scrap value per rank for each species that has returned.", 5, 900, 1.85, 0, [["b_pollen", 2]], {"species": ["+", .01]}, [4, -2]],
	"b_rewild": ["biosphere", "Doctrine: Rewilding", "Living land gives x3 power.", 1, 2000, 1, 1, [["b_photo", 5]], {"life_income": ["x", 2.0]}, [4, -1]],
	"b_storm": ["biosphere", "Doctrine: Bloomstorm", "Each district you restore makes you hit 6% harder, for good.", 1, 2000, 1, 1, [["b_photo", 5]], {"zone_power": ["+", .06]}, [4, 1]],
	"b_mem": ["biosphere", "Remembrance", "+2% scrap value per rank for every memory you have found.", 5, 1600, 1.9, 0, [["b_canopy", 2]], {"memory": ["+", .02]}, [4, 2]],
}
## How HOD-7 and the bots rebuild themselves. Points = ranks bought in the branch (plus the listed upgrades);
## every number in "at" that the points reach raises the tier by one. See scripts/player/evolution.gd.
const EVOLVE := {
	"arms": {"title": "Arms", "branch": "demolition", "plus": [], "at": [6, 20, 44, 80]},
	"body": {"title": "Chassis", "branch": "chassis", "plus": [], "at": [6, 16, 30, 48]},
	"hopper": {"title": "Hopper", "branch": "logistics", "plus": ["c_carry", "c_carry2", "c_jug"], "at": [7, 22, 44, 78]},
	"antenna": {"branch": "swarm", "plus": [], "at": [4, 20]},
	"garden": {"branch": "biosphere", "plus": [], "at": [3, 12, 30]},
}
const BOT_EVOLVE := {
	"picker": {"title": "Pickers", "from": ["s_bin", "s_speed"], "at": [3, 8, 14]},
	"breaker": {"title": "Breakers", "from": ["s_power"], "at": [3, 8, 14]},
	"hauler": {"title": "Haulers", "from": ["s_bin", "s_brain"], "at": [5, 10, 16]},
	"sower": {"title": "Sowers", "from": ["s_speed", "s_brain"], "at": [4, 8, 13]},
}
const BODY_SIZE := [1.0, 1.07, 1.18, 1.29, 1.42]   ## height of each body tier relative to the first (2.07 m)
const SIZE_GAIN := .12                             ## extra scale once every module is at its top tier

const FORKS := [["d_sledge", "d_flurry"], ["c_jug", "c_cour"], ["l_smelt", "l_over"], ["s_hive", "s_over"], ["b_rewild", "b_storm"]]

var trash: Array[Dictionary] = []
var trash_index := {}


func _enter_tree() -> void:
	for f in ["trash_small", "trash_large"]:
		var path := "res://data/%s.json" % f
		if not FileAccess.file_exists(path):
			continue
		for t in JSON.parse_string(FileAccess.get_file_as_string(path)):
			if ResourceLoader.exists("res://assets/models/trash/%s.glb" % t.id):
				t.tier = int(t.tier)
				trash_index[t.id] = trash.size()
				trash.append(t)


func fork_partner(id: String) -> String:
	for f in FORKS:
		if id in f:
			return f[1] if f[0] == id else f[0]
	return ""


## Trash types that can appear in a city, grouped by tier (index 0 = tier 1). City items are weighted up.
func trash_for(city: String) -> Array:
	var out := [[], [], [], [], [], []]
	for i in trash.size():
		var c: Array = trash[i].cities
		if c.is_empty():
			out[trash[i].tier - 1].append(i)
		elif city in c:
			for k in 4:
				out[trash[i].tier - 1].append(i)
	return out
