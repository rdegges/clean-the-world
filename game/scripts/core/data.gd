extends Node
## Static game data and tuning. All balance numbers live here.

const MATERIALS := ["organics", "polymers", "metals", "glass", "circuits"]
const MAT_NAME := {"organics": "Organics", "polymers": "Polymers", "metals": "Metals", "glass": "Glass", "circuits": "Circuits"}
const MAT_COLOR := {
	"organics": Color("8a7a4a"), "polymers": Color("5f8fa3"), "metals": Color("b57d52"),
	"glass": Color("8fc0ac"), "circuits": Color("e0b23c")}
const MAT_VALUE := {"organics": 1.0, "polymers": 1.3, "metals": 1.8, "glass": 1.5, "circuits": 4.0}

## What the sorting line makes of the five materials. "part" is the share of the material; the parts of one add up to 1.
## The robots, bots and saves only know the materials.
const STREAMS := {
	"organics": {"name": "Organics", "material": "organics", "part": 1.0, "color": Color("7fa04a")},
	"steel": {"name": "Steel", "material": "metals", "part": .8, "color": Color("aeb9c4")},
	"nonferrous": {"name": "Non-ferrous", "material": "metals", "part": .2, "color": Color("d9713c")},
	"polymers": {"name": "Polymers", "material": "polymers", "part": 1.0, "color": Color("4f8fd0")},
	"glass": {"name": "Glass", "material": "glass", "part": 1.0, "color": Color("7fd6b4")},
	"ewaste": {"name": "E-waste", "material": "circuits", "part": 1.0, "color": Color("e0b23c")}}
const LANE_SHARE := {"burn": 0.0, "half": .5, "machine": 1.0}      ## settings of a lane: how much of what its station catches goes to the machine

## The "product" of each machine: one block, and many.
const BLOCKS := {
	"compost": ["compost brick", "Compost bricks"], "ingot": ["metal ingot", "Metal ingots"], "flakes": ["polymer bale", "Polymer bales"],
	"glass_block": ["glass block", "Glass blocks"], "parts": ["crate of parts", "Crates of parts"]}

## Chips, the rare salvage that robots and machines are built from. The Disassembler makes more of them, see machines.json.
const CHIP_SALVAGE := 60.0      ## circuits that must be broken in the city for each Chip
const CHIP_FIRST := 20.0        ## the same for the first one of a new game
const FLEET_OS := {
	"f_coil": 2,
	"f_crusher": 2,
	"f_pulse": 3,
	"f_vortex": 3,
	"f_deploy": 2,
	"f_scavenge": 2,
	"f_break": 3,
	"f_fly": 3,
	"f_hive": 4,
	"f_gun": 2,
	"f_bomb": 2,
	"f_cluster": 3,
	"f_sonic": 3,
	"f_siege": 4,
	"f_trailer": 2,
	"f_sort": 2,
	"f_press": 3,
	"f_factory": 3,
	"f_auto": 2,
	"f_second": 2,
	"f_loader": 3,
	"f_route": 3,
	"f_fleet": 4,
	"f_implosion": 4,
	"f_mdrone": 4,
	"f_botbomb": 4,
	"f_vacuum": 4,
	"f_convoy": 4,
	"f_artillery": 4,
}
const CHIP_COST := {
	"f_dock": 1,
	"f_docks": 1,
	"f_deploy": 3,
	"f_scavenge": 3,
	"f_break": 3,
	"f_fly": 3,
	"f_hive": 3,
	"f_second": 3,
	"f_fleet": 3,
	"f_mdrone": 1,
	"f_botbomb": 3,
	"f_convoy": 3,
	"s_pick": 1, "s_break": 2, "s_haul": 2, "s_sow": 2, "s_hive": 10}      ## upgrades that build robots: Chips, times the rank

## Index 0 = tier 1.
const TIER_HP := [2.0, 6.0, 20.0, 70.0, 260.0, 900.0]
const TIER_UNITS := [1.0, 2.0, 4.0, 10.0, 26.0, 70.0]
const TIER_CHUNKS := [1, 2, 3, 5, 9, 14]
const TIER_SHARE := [.40, .29, .18, .085, .035, .010]

## The OS of HOD-7: the tiers that Cores unlock, the first one free. "capture" is added to what every station of the sorting line catches.
## "ranks" is the share of the ranks of each SWARM upgrade that can be bought.
const OS_TIERS := [
	{"cores": 0, "capture": 0.0, "ranks": .5},
	{"cores": 2, "capture": .1, "ranks": .7},
	{"cores": 4, "capture": .2, "ranks": .85},
	{"cores": 6, "capture": .3, "ranks": 1.0}]
const CORE_CHIPS := 12          ## the Disassembler assembles a Core from this many Chips

## Wreckage that belongs to the streets. It breaks and pays like trash, but does not count towards a district.
## name, tier, sound, size of the part that can be hit [x, y, z]
const WRECKS := {
	"debris_0": ["Rubble", 3, "stone", [3.6, 1.0, 3.4]], "debris_1": ["Rubble", 3, "stone", [3.6, 1.0, 3.4]], "debris_2": ["Rubble", 3, "stone", [4.4, 1.0, 4.2]],
	"kerb_broken_0": ["Broken kerb", 3, "stone", [3.0, .5, 1.4]], "kerb_broken_1": ["Broken kerb", 3, "stone", [3.6, .5, 1.2]],
	"road_slab_0": ["Heaved road", 4, "stone", [3.8, 1.2, 3.8]], "road_slab_1": ["Heaved road", 4, "stone", [3.8, 1.2, 3.8]], "road_slab_2": ["Heaved road", 4, "stone", [2.8, 1.3, 2.8]],
	"wall_segment_0": ["Broken wall", 4, "stone", [4.0, 3.0, 1.6]], "wall_segment_1": ["Broken wall", 4, "stone", [3.4, 2.4, 1.8]],
	"sandbags": ["Sandbags", 3, "soft", [4.4, 1.2, 2.2]], "barricade": ["Barricade", 4, "metal", [4.8, 2.0, 1.6]],
	"quarantine_barrier": ["Quarantine barrier", 4, "metal", [5.0, 2.0, 1.4]], "bus_shelter": ["Bus shelter", 4, "glass", [4.0, 2.6, 2.0]],
	"lamp_toppled": ["Fallen street lamp", 4, "metal", [2.0, .8, 7.0]], "traffic_light": ["Traffic light", 4, "metal", [1.6, 3.0, 1.6]],
	"utility_pole": ["Utility pole", 5, "wood", [2.0, 3.4, 2.0]], "sign_evacuate": ["Evacuation sign", 3, "metal", [2.0, 2.6, .8]],
	"sign_quarantine": ["Quarantine sign", 3, "metal", [2.4, 1.6, 1.4]], "overpass_fallen": ["Fallen viaduct", 6, "stone", [9.0, 4.0, 7.0]],
}

const SLABS := 9
const SLAB_STEP := 1.9          ## packed scrap: distance between columns and thickness of a layer, m
const SLAB_THICK := .95

const ZONE_RESTORE := 0.90      ## share of a district's trash mass that must go before it is restored
const ZONES_TO_UNLOCK := 3      ## restored districts needed before the next city opens
const CHARGE_R := 17.0          ## radius of the circular pad around the whole yard
const DRAIN_IDLE := .45         ## battery per second. The first cell lasts about half a minute outside the ring.
const DRAIN_WALK := .40
const DRAIN_SPRINT := 1.30
const DIVE_COST := 1.0          ## battery for a punch from the air. A punch costs .3, a full Ground Slam 3
const DIVE_FALL := 1.0          ## without a jump it takes a fall of this many metres
const DIVE_POWER := 1.2         ## times the damage of a punch, plus DIVE_PER_M for each metre of fall
const DIVE_PER_M := .4
const DIVE_MAX := 2.5           ## half of a full Ground Slam without its own upgrades
const DIVE_RADIUS := 1.5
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
## A finished city can be cleaned again: [toughness or worth of the second shift, growth with every shift after it]. Whoever finishes a
## city has most upgrades, so the second shift takes a big step: below about 10 packed scrap would still break at one punch.
const SHIFT_HP := [12.0, 3.0]
const SHIFT_VALUE := [6.0, 2.5]
const CITY_ORDER := ["portland", "los_angeles", "san_francisco", "miami", "washington_dc", "hong_kong"]

## Base stats before upgrades.
const BASE := {
	"power": 1.0, "rate": 1.7, "reach": 2.5, "splash": 0.75, "crit": 0.0, "crit_mult": 2.0, "combo": 0.0,
	"big_mult": 1.0, "small_mult": 1.0, "quake": 0.0,
	"slam": 0.0, "slam_power": 5.0, "slam_radius": 3.2, "wave": 0.0, "wave_power": 14.0, "wave_range": 12.0,
	"carry": 20.0, "battery": 30.0, "drain": 1.0, "speed": 4.3, "sprint": 1.55, "jump": 1.0, "dash": 0.0, "recall": 0.0,
	"solar": 0.0, "blackbox": 0.0,
	"magnet": 1.9, "value": 1.0, "press": 5.0, "unload": 1.0, "grab": .18, "tip": 0.0, "pull": 0.0, "pull_range": 9.0, "scan": 30.0, "lucky": 0.0, "relay": 0.0,
	"v_organics": 1.0, "v_polymers": 1.0, "v_metals": 1.0, "v_glass": 1.0, "v_circuits": 1.0, "charge_on_deposit": 0.0,
	"pickers": 0.0, "breakers": 0.0, "haulers": 0.0, "sowers": 0.0, "bot_power": 1.6, "bot_speed": 1.0, "bot_bin": 8.0,
	"bot_eff": 1.0, "bot_near": 1.0, "bot_away": 0.0,
	"truck_bed": 1.0, "truck_speed": 1.0, "truck_plow": 0.0, "truck_scoop": .3,
	"heal_speed": 1.0, "heal_spread": 1.0, "photo": 0.0, "species": 0.0, "heal_drain": 0.0, "pollen": 0.0, "canopy": 0.0,
	"zone_power": 0.0, "memory": 0.0, "life_income": 1.0,
}

const BRANCHES := {
	"demolition": {"name": "DEMOLITION", "color": Color("d1553a"), "angle": -90.0, "blurb": "Break bigger things, faster."},
	"chassis": {"name": "CHASSIS", "color": Color("5f93c4"), "angle": -30.0, "blurb": "Go further, carry more, stay powered."},
	"logistics": {"name": "LOGISTICS", "color": Color("d9a13b"), "angle": 30.0, "blurb": "Pull scrap in and sell it for more."},
	"fleet": {"name": "FLEET", "color": Color("b9774a"), "angle": 90.0, "blurb": "Haul more, from further away."},
	"swarm": {"name": "SWARM", "color": Color("48b3a5"), "angle": 150.0, "blurb": "Build helpers that never stop."},
	"biosphere": {"name": "BIOSPHERE", "color": Color("7fae4b"), "angle": 210.0, "blurb": "Let the healed city pay you back."},
}

## id: [branch, name, description ({v} = effect at the current rank), max rank, cost, cost growth, cores,
##      requires [[id, rank], ...], effects {stat: [op, value per rank]}, [depth, lane]]
## op "+" adds per rank. op "x" multiplies by (1 + value) per rank. A third entry replaces value after rank 3.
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
	"d_flurry": ["demolition", "Doctrine: Flurry", "Punch 60% faster with 15% less power. Full combos add 50% damage.", 1, 600, 1, 1, [["d_slam", 1]], {"rate": ["x", .6], "power": ["x", -.15], "combo": ["+", .25]}, [4, 1]],
	"d_slamp": ["demolition", "Slam: Dead Weight", "Slam damage x1.2 per rank.", 10, 260, 1.6, 0, [["d_slam", 1]], {"slam_power": ["x", .2]}, [4, 0]],
	"d_crit": ["demolition", "Fault Finding", "+4% chance that any punch hits like one on a weak point.", 6, 420, 1.7, 0, [["d_rate", 4]], {"crit": ["+", .04]}, [4, -3]],
	"d_combo": ["demolition", "Rhythm Drive", "Steady hits build up to +20% damage per rank.", 5, 500, 1.8, 0, [["d_reach", 1]], {"combo": ["+", .10]}, [5, -2]],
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
	"c_batt": ["chassis", "Cell Bank", "+12 battery per rank. Reach further before you must turn back.", 10, 12, 1.45, 0, [["c_carry", 1]], {"battery": ["+", 12]}, [2, 1]],
	"c_legs": ["chassis", "Servo Legs", "Walk 6% faster per rank.", 6, 22, 1.55, 0, [["c_carry", 1]], {"speed": ["x", .06]}, [2, -1]],
	"c_eff": ["chassis", "Regenerative Joints", "Use 8% less battery per rank.", 6, 80, 1.65, 0, [["c_batt", 2]], {"drain": ["x", -.08]}, [3, 2]],
	"c_carry2": ["chassis", "Compaction Rams", "Carry capacity x1.24 per rank.", 12, 140, 1.62, 0, [["c_carry", 4]], {"carry": ["x", .24]}, [3, 0]],
	"c_sprint": ["chassis", "Sprint Coupling", "Sprint 12% faster per rank.", 3, 90, 1.9, 0, [["c_legs", 2]], {"sprint": ["+", .16]}, [3, -2]],
	"c_dash": ["chassis", "Burst Thrusters", "Dash in any direction, straight through light trash.", 1, 400, 1, 1, [["c_sprint", 1]], {"dash": ["+", 1]}, [4, -2]],
	"c_jump": ["chassis", "Piston Jump", "Jump 25% higher per rank.", 3, 160, 1.9, 0, [["c_legs", 3]], {"jump": ["+", .25]}, [4, -3]],
	"c_recall": ["chassis", "Homing Beacon", "Return to the Drop-off machine from anywhere.", 1, 700, 1, 1, [["c_eff", 2]], {"recall": ["+", 1]}, [4, 2]],
	"c_jug": ["chassis", "Doctrine: Juggernaut", "Carry capacity x2, but walk 12% slower.", 1, 800, 1, 1, [["c_carry2", 2]], {"carry": ["x", 1.0], "speed": ["x", -.12]}, [4, -1]],
	"c_cour": ["chassis", "Doctrine: Courier", "Move 25% faster on 30% less battery, but carry 15% less.", 1, 800, 1, 1, [["c_carry2", 2]], {"speed": ["x", .25], "drain": ["x", -.3], "carry": ["x", -.15]}, [4, 1]],
	"c_batt2": ["chassis", "Fusion Cell", "Battery x1.3 per rank.", 6, 1200, 1.8, 0, [["c_batt", 5]], {"battery": ["x", .3]}, [5, 1]],
	"c_solar": ["chassis", "Solar Skin", "Regain +0.15 battery per second per rank under clear skies. Works better as the city heals.", 5, 2200, 1.8, 0, [["c_recall", 1]], {"solar": ["+", .15]}, [5, 2]],
	"c_black": ["chassis", "Black Box", "Keep your whole load when the battery dies.", 1, 1500, 1, 0, [["c_batt", 4]], {"blackbox": ["+", 1]}, [4, 3]],
	# --- LOGISTICS
	"l_mag": ["logistics", "Magnet Coil", "+0.6 m pickup range per rank.", 8, 12, 1.5, 0, [], {"magnet": ["+", .6]}, [1, 0]],
	"l_val": ["logistics", "Cleaner Bales", "All scrap is worth x1.12 per rank.", 16, 28, 1.52, 0, [["l_mag", 1]], {"value": ["x", .12]}, [2, 0]],
	"l_press": ["logistics", "Press Hydraulics", "The Reclaimer works x1.3 faster per rank.", 10, 20, 1.55, 0, [["l_mag", 1]], {"press": ["x", .3]}, [2, -1]],
	"l_hand": ["logistics", "Quick Hands", "Heave scrap into the Drop-off machine 16% faster per rank.", 8, 14, 1.5, 0, [["l_mag", 1]], {"unload": ["x", .16]}, [2, -2]],
	"l_grab": ["logistics", "Wide Claws", "Pull a bigger share of the hopper out with every armful.", 5, 70, 1.75, 0, [["l_hand", 2]], {"grab": ["+", .05]}, [3, -2]],
	"l_tip": ["logistics", "Tipping Frame", "Lift the whole hopper overhead and empty it in one go.", 1, 900, 1, 1, [["l_grab", 3]], {"tip": ["+", 1]}, [4, -3]],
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
	"l_relay": ["logistics", "Relay Pads", "Travel between home and repaired outposts in restored districts. In smaller cities, restored pads also recharge you.", 1, 2500, 1, 1, [["l_pullr", 1]], {"relay": ["+", 1]}, [5, 2]],
	# --- FLEET
	"f_chassis": ["fleet", "Reinforced Chassis", "Mount specialized equipment and carry 10% more.", 1, 100, 1.7, 0, [["f_bed", 1]], {"truck_bed": ["x", .10]}, [3, -1.45]],
	"f_mag": ["fleet", "Magnetic Bumper", "Pull loose scrap from 6 m away.", 1, 180.0, 1.7, 0, [["f_scoop", 1], ["f_chassis", 1]], {}, [4, -2.90]],
	"f_side": ["fleet", "Side Magnets", "Sweep both curbs, up to 9 m away.", 1, 330.0, 1.7, 0, [["f_mag", 1]], {}, [5, -2.90]],
	"f_coil": ["fleet", "Electromagnetic Coils", "Reach 13 m and pull twice as often.", 1, 620.0, 1.7, 0, [["f_side", 1]], {}, [6, -2.90]],
	"f_crusher": ["fleet", "Magnetic Crusher", "Draw small trash out of piles as scrap.", 1, 1140.0, 1.7, 0, [["f_coil", 1]], {}, [7, -2.90]],
	"f_pulse": ["fleet", "Magnetic Pulse", "Pull scrap from 22 m and shatter small trash.", 1, 2110.0, 1.7, 0, [["f_crusher", 1]], {}, [8, -2.90]],
	"f_vortex": ["fleet", "Industrial Vortex", "Spin a 26 m field for six seconds.", 1, 3900.0, 1.7, 1, [["f_pulse", 1]], {}, [9, -2.90]],
	"f_dock": ["fleet", "Robot Dock", "Park and honk to send out a picker.", 1, 180.0, 1.7, 0, [["f_chassis", 1]], {}, [4, -1.45]],
	"f_docks": ["fleet", "Additional Docks", "Add a picker per rank, up to six in all.", 5, 330.0, 1.7, 0, [["f_dock", 1]], {}, [5, -1.45]],
	"f_deploy": ["fleet", "Rapid Deployment", "Send the crew out whenever you park.", 1, 620.0, 1.7, 0, [["f_docks", 1]], {}, [6, -1.45]],
	"f_scavenge": ["fleet", "Scavenger Bots", "Gather scrap twice as far from the truck.", 1, 1140.0, 1.7, 0, [["f_deploy", 1]], {}, [7, -1.45]],
	"f_break": ["fleet", "Demolition Bots", "Break small objects near each picker.", 1, 2110.0, 1.7, 0, [["f_scavenge", 1]], {}, [8, -1.45]],
	"f_fly": ["fleet", "Flying Drones", "Fly above piles to reach elevated trash.", 1, 3900.0, 1.7, 0, [["f_break", 1]], {}, [9, -1.45]],
	"f_hive": ["fleet", "Walking Hive", "Spread across a wider area and break wrecks.", 1, 7220.0, 1.7, 1, [["f_fly", 1]], {}, [10, -1.45]],
	"f_ram": ["fleet", "Reinforced Ram", "Smash larger objects at speed.", 1, 180.0, 1.7, 0, [["f_plow", 1], ["f_chassis", 1]], {}, [4, 0.00]],
	"f_jaw": ["fleet", "Hydraulic Crusher", "Crush obstacles at walking speed.", 1, 330.0, 1.7, 0, [["f_ram", 1]], {}, [5, 0.00]],
	"f_gun": ["fleet", "Scrap Cannon", "Fire a compressed slug 15 m ahead.", 1, 620.0, 1.7, 0, [["f_jaw", 1]], {}, [6, 0.00]],
	"f_bomb": ["fleet", "Explosive Launcher", "Blast a 7 m circle ahead of the truck.", 1, 1140.0, 1.7, 0, [["f_gun", 1]], {}, [7, 0.00]],
	"f_cluster": ["fleet", "Cluster Charges", "Scatter four delayed blasts around the impact.", 1, 2110.0, 1.7, 0, [["f_bomb", 1]], {}, [8, 0.00]],
	"f_sonic": ["fleet", "Sonic Blaster", "Send a wave 32 m down the street.", 1, 3900.0, 1.7, 0, [["f_cluster", 1]], {}, [9, 0.00]],
	"f_siege": ["fleet", "Siege Truck", "Spend a full charge to clear an intersection.", 1, 7220.0, 1.7, 1, [["f_sonic", 1]], {}, [10, 0.00]],
	"f_spring": ["fleet", "Heavy Suspension", "Maintain more speed on deep piles.", 1, 180.0, 1.7, 0, [["f_chassis", 1]], {}, [4, 1.45]],
	"f_compact": ["fleet", "Trash Compactor", "Pack 50% more material into the bed.", 1, 330.0, 1.7, 0, [["f_spring", 1]], {}, [5, 1.45]],
	"f_trailer": ["fleet", "Hydraulic Trailer", "Double the space for cargo.", 1, 620.0, 1.7, 0, [["f_compact", 1]], {}, [6, 1.45]],
	"f_sort": ["fleet", "Onboard Sorter", "Sort cargo by material. Skip sorting losses at the bay.", 1, 1140.0, 1.7, 0, [["f_trailer", 1]], {}, [7, 1.45]],
	"f_press": ["fleet", "Mobile Press", "Pack sorted scrap into 20-unit blocks.", 1, 2110.0, 1.7, 0, [["f_sort", 1]], {}, [8, 1.45]],
	"f_factory": ["fleet", "Mobile Factory", "Press five times faster, even on the road.", 1, 3900.0, 1.7, 1, [["f_press", 1]], {}, [9, 1.45]],
	"f_gps": ["fleet", "Navigation", "Follow the road to the nearest work site.", 1, 180.0, 1.7, 0, [["f_motor", 1], ["f_chassis", 1]], {}, [4, 2.90]],
	"f_summon": ["fleet", "Remote Summon", "Hold Scan on foot to call the truck.", 1, 330.0, 1.7, 0, [["f_gps", 1]], {}, [5, 2.90]],
	"f_auto": ["fleet", "Autopilot", "Send a full truck back to unload.", 1, 620.0, 1.7, 0, [["f_summon", 1]], {}, [6, 2.90]],
	"f_second": ["fleet", "Second Truck", "Dispatch a second hauler to a powered crane.", 1, 1140.0, 1.7, 0, [["f_auto", 1]], {}, [7, 2.90]],
	"f_loader": ["fleet", "Crane Integration", "Load nearby crane piles automatically.", 1, 2110.0, 1.7, 0, [["f_second", 1]], {}, [8, 2.90]],
	"f_route": ["fleet", "Route Planner", "Choose a crane for repeated collection trips.", 1, 3900.0, 1.7, 0, [["f_loader", 1]], {}, [9, 2.90]],
	"f_fleet": ["fleet", "Autonomous Fleet", "Assign haulers to different powered cranes.", 1, 7220.0, 1.7, 1, [["f_route", 1]], {}, [10, 2.90]],
	"f_implosion": ["fleet", "Implosion Bomb", "Pull scrap inward before a heavy blast.", 1, 6200, 1.7, 1, [["f_pulse", 1], ["f_bomb", 1]], {}, [11, -1.45]],
	"f_mdrone": ["fleet", "Magnetic Drones", "Drones sweep a wider circle.", 1, 6200, 1.7, 1, [["f_coil", 1], ["f_fly", 1]], {}, [11, 0.00]],
	"f_botbomb": ["fleet", "Bombardier Bots", "Pickers launch small demolition charges.", 1, 6200, 1.7, 1, [["f_break", 1], ["f_bomb", 1]], {}, [11, 1.45]],
	"f_vacuum": ["fleet", "Vacuum Compactor", "Keep all magnetized scrap.", 1, 6200, 1.7, 1, [["f_compact", 1], ["f_crusher", 1]], {}, [12, -1.45]],
	"f_convoy": ["fleet", "Cleanup Convoy", "Deploy pickers on automated stops.", 1, 6200, 1.7, 1, [["f_deploy", 1], ["f_route", 1]], {}, [12, 0.00]],
	"f_artillery": ["fleet", "Scrap Artillery", "Spend 10 cargo for a massive long shot.", 1, 6200, 1.7, 1, [["f_gun", 1], ["f_press", 1]], {}, [12, 1.45]],
	"f_bed": ["fleet", "Longer Bed", "Grow from 280 to 4,200 units. Rank 2 extends side loading. Rank 4 adds a detachable bin.", 8, 60, 1.6, 0, [], {}, [1, 0]],
	"f_motor": ["fleet", "Rebuilt Motor", "The truck drives 7% faster per rank.", 6, 90, 1.7, 0, [["f_bed", 1]], {"truck_speed": ["+", .07]}, [2, -1]],
	"f_scoop": ["fleet", "Side Scoops", "Unlock the 5 m Sweeper for light scrap. Keep 10% more road scrap per rank.", 5, 120, 1.7, 0, [["f_bed", 2]], {"truck_scoop": ["+", .1]}, [2, 1]],
	"f_plow": ["fleet", "Plow", "Breaks larger trash in the way of the truck, and wrecks at rank 2.", 2, 700, 5.0, 1, [["f_motor", 2]], {"truck_plow": ["+", 1]}, [3, 0]],
	# --- SWARM
	"s_pick": ["swarm", "Picker Bots", "+1 picker per rank. Pickers gather loose scrap and bring it home. Hold Survey to call them.", 6, 25, 2.1, 0, [], {"pickers": ["+", 1]}, [1, 0]],
	"s_bin": ["swarm", "Bigger Bins", "Pickers and haulers carry 50% more per rank for three ranks, then 25%. Co-op adds 25%.", 12, 30, 1.6, 0, [["s_pick", 1]], {"bot_bin": ["x", .50, .25]}, [2, -1]],
	"s_solar": ["swarm", "Solar Pickers", "Pickers drive and unload 5% faster per rank on solar charge. Clear skies recharge faster. Ranks 3 and 4 add reserve batteries. Empty batteries keep normal speed.", 4, 400, 2.0, 0, [["s_bin", 1]], {}, [2, -2]],
	"s_speed": ["swarm", "Bot Motors", "Bots move and work 25% faster per rank for three ranks, then 15%.", 8, 35, 1.6, 0, [["s_pick", 1]], {"bot_speed": ["x", .25, .15]}, [2, 1]],
	"s_break": ["swarm", "Breaker Bots", "+1 breaker per rank. Breakers demolish trash on their own. Hold Survey to call them.", 6, 260, 2.2, 0, [["s_pick", 2]], {"breakers": ["+", 1]}, [3, 0]],
	"s_power": ["swarm", "Breaker Bits", "Breaker damage x1.3 per rank.", 16, 320, 1.56, 0, [["s_break", 1]], {"bot_power": ["x", .3]}, [4, 0]],
	"s_haul": ["swarm", "Hauler Drones", "One drone per player, then one shared drone per rank. Empties hoppers and unlocks repeat truck haul lanes.", 4, 150, 2.6, 0, [["s_bin", 1]], {"haulers": ["+", 1]}, [3, -2]],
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
var wrecks := {}                  ## model name of breakable wreckage -> type
var slabs: Array[int] = []        ## types of packed scrap: what the big piles are made of
var sorters: Array = []           ## stations of the sorting line, in the order of the belt
var lanes := {}                   ## stream -> {"station": name, "capture": share it catches, "machine"}, in the order of the belt
var machines := {}                ## id -> machine of the Recycling Compound
var yard := {}                    ## where things stand along the belt, see data/yard.json: "bays" for machines, and the "stations"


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
	for k in SLABS:
		slabs.append(trash.size())
		trash.append({"id": "junk_%d" % k, "name": "Packed scrap", "tier": 3, "sound": ["metal", "metal", "plastic", "metal", "wood", "metal", "metal", "metal", "metal"][k],
			"mix": {"organics": .25, "polymers": .27, "metals": .33, "glass": .10, "circuits": .05}, "cities": ["-"], "dims": [SLAB_STEP, SLAB_THICK, SLAB_STEP], "slab": true})

	for k in WRECKS:
		var w: Array = WRECKS[k]
		wrecks[k] = trash.size()
		var mix := {"metals": .75, "polymers": .15, "circuits": .10} if w[2] == "metal" else {"metals": .25, "glass": .15, "polymers": .25, "organics": .35}
		trash.append({"id": k, "name": w[0], "tier": w[1], "sound": w[2], "mix": mix, "cities": ["-"], "dims": w[3], "wreck": true})
	sorters = JSON.parse_string(FileAccess.get_file_as_string("res://data/sorters.json"))
	for m in JSON.parse_string(FileAccess.get_file_as_string("res://data/machines.json")):
		machines[m.id] = m
	for s in sorters:
		for g in s.gates:
			if g.stream != "residue":
				lanes[g.stream] = {"station": s.name, "capture": g.capture, "machine": g.machine}
	yard = JSON.parse_string(FileAccess.get_file_as_string("res://data/yard.json"))
	for problem in compound_problems(sorters, machines) + Yard.problems(yard, sorters, machines):
		push_error("Compound data: " + problem)


## What is wrong with the stations and machines. Every unit must find a way off the belt, so the last station takes all.
static func compound_problems(stations: Array, plant: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var ids := {}
	var fed := {}
	for s in stations:
		if ids.has(s.id):
			out.append("station %s is there twice" % s.id)
		ids[s.id] = true
		if s.gates.is_empty() and not s.get("optional", false):
			out.append("station %s takes nothing" % s.id)
		for g in s.gates:
			fed[g.machine] = true
			if not g.material in MATERIALS:
				out.append("station %s: unknown material %s" % [s.id, g.material])
			if g.stream != "residue" and STREAMS.get(g.stream, {}).get("material") != g.material:
				out.append("station %s: no %s in %s" % [s.id, g.stream, g.material])
			if g.capture <= 0 or g.capture > 1:
				out.append("station %s: capture %s is not in 0..1" % [s.id, g.capture])
			if not plant.has(g.machine) or not g.stream in plant[g.machine].accepts:
				out.append("station %s: %s does not accept %s" % [s.id, g.machine, g.stream])
	for m in MATERIALS:
		if stations.is_empty() or not stations[-1].gates.any(func(g): return g.material == m and g.capture == 1 and g.machine == "reclaimer"):
			out.append("the last station does not send all %s to the Reclaimer" % m)
	for stream in STREAMS:
		var takers := 0
		for s in stations:
			takers += s.gates.filter(func(g): return g.stream == stream).size()
		if takers != 1:
			out.append("%d stations take %s" % [takers, stream])
	for id in plant:
		if not fed.has(id):
			out.append("nothing feeds the %s" % id)
		if id != "reclaimer" and (plant[id].batch <= 0 or plant[id].seconds <= 0 or plant[id].capacity < plant[id].batch):
			out.append("%s cannot run a batch" % id)
		if plant[id].has("cost") and (plant[id].cost <= 0 or plant[id].storage < 1 or plant[id].biogas < 0 or plant[id].biogas > 1):
			out.append("%s cannot be built" % id)
		if plant[id].get("chip_cost", 0) < 0 or plant[id].get("chips", 0) < 0:
			out.append("%s has a wrong number of Chips" % id)
	return out


## The bay of a machine, or {} if it has none.
func bay_of(machine: String) -> Dictionary:
	for bay in yard.bays:
		if bay.machine == machine:
			return bay
	return {}


func model_path(t: int) -> String:
	return "res://assets/models/%s/%s.glb" % ["junk" if trash[t].has("slab") else "ruins" if trash[t].has("wreck") else "trash", trash[t].id]


func fork_partner(id: String) -> String:
	for f in FORKS:
		if id in f:
			return f[1] if f[0] == id else f[0]
	return ""


## How many ranks of an upgrade this tier of the OS allows. At least one, so that no upgrade hides behind it.
static func max_rank(id: String, os: int) -> int:
	if os < FLEET_OS.get(id, 1):
		return 0
	var ranks: int = SKILLS[id][3]
	return maxi(1, roundi(ranks * OS_TIERS[os - 1].ranks)) if SKILLS[id][0] == "swarm" else ranks


## The lowest tier of the OS that allows this rank.
static func os_for(id: String, ranks: int) -> int:
	for os in range(1, OS_TIERS.size()):
		if ranks <= max_rank(id, os):
			return os
	return OS_TIERS.size()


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
