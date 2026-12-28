extends RefCounted
## Wreckage of Portland: everything that lies about until its surroundings heal. Models: tools/blender/ruins.py.
## Set pieces are placed by hand, the rest is scattered with a fixed seed. Solid props keep LANE metres between them,
## and nothing is put where a trash mountain (CityDef.peaks) would bury it.

const LANE := 3.6

# [model, x, z, yaw, scale, collision radius]. Yaw 0 looks north, -90 east.
const SET := [
	# Fallen viaduct across Naito Parkway. The road still runs through, under the standing half.
	["overpass_standing", -9.6, -20.5, 0, 1.0, -1],
	["overpass_fallen", 3.4, -20.5, 0, 1.0, -1],
	["road_crater", -5.6, -7.5, 0, 1.0, 0],
	["lamp_toppled", -9.0, -1.0, 62, 1.0, 0],
	["bus_shelter", 4.0, 1.5, 90, 1.0, 1.0],
	["traffic_light", -12.2, -27.0, 0, 1.0, .3],
	["utility_pole", -13.2, -3.5, 0, 1.0, .35],
	["sign_evacuate", 4.4, -29.5, 176, 1.1, .5],
	# First view from the spawn, along the river walk
	["sign_evacuate", 26.0, 4.0, 158, 1.15, .6],
	["wall_segment_0", 30.5, 9.0, 118, 1.0, 1.2],
	["road_slab_0", 21.5, -1.0, 24, 1.0, 1.0],
	["lamp_toppled", 36.4, 6.5, 172, 1.0, 0],
	["utility_pole", 14.6, 1.5, 200, 1.0, .35],
	# Checkpoint south of the base
	["barricade", -8.4, 27.0, 4, 1.0, 1.7],
	["sandbags", .8, 27.6, -6, 1.0, 1.5],
	["sign_quarantine", 4.6, 30.2, 12, 1.1, .9],
	["quarantine_barrier", -13.2, 28.5, -88, 1.0, 1.4],
	["traffic_light", 3.4, 34.0, 180, 1.0, .3],
	["bus_shelter", 4.0, 61.0, 90, 1.0, 1.0],
	["road_crater", -5.4, 64.5, 70, 1.0, 0],
	["lamp_toppled", -8.2, 32.0, 100, 1.0, 0],
	["utility_pole", -13.0, 58.0, 150, 1.0, .35],
	["wall_segment_1", -12.4, 74.0, 80, 1.0, 1.0],
	# North end, round the dead tram
	["barricade", -9.0, -47.5, 12, 1.0, 1.7],
	["traffic_light", -12.2, -66.0, 0, 1.0, .3],
	["bus_shelter", -13.0, -53.5, -90, 1.0, 1.0],
	["utility_pole", 4.4, -52.0, 30, 1.0, .35],
	["sign_quarantine", -1.6, -87.0, 172, 1.1, .9],
	["quarantine_barrier", -6.5, -92.0, 186, 1.0, 1.5],
	["road_crater", -4.5, -97.0, 140, .9, 0],
	# Old Town
	["quarantine_barrier", -13.8, 19.4, -90, .95, 1.4],
	["road_crater", -47.0, 22.5, 30, 1.0, 0],
	["traffic_light", -42.4, 16.6, 180, 1.0, .3],
	["traffic_light", -52.6, -14.8, 0, 1.0, .3],
	["utility_pole", -52.4, 32.5, 20, 1.0, .35],
	["utility_pole", -42.6, -26.5, 190, 1.0, .35],
	["utility_pole", -42.6, 58.0, 170, 1.0, .35],
	["utility_pole", -52.4, -56.0, 10, 1.0, .35],
	["lamp_toppled", -46.0, -10.5, 35, 1.0, 0],
	["lamp_toppled", -48.5, 66.0, 110, 1.0, 0],
	["barricade", -36.0, 20.6, 84, .95, 1.6],
	["sandbags", -50.2, -23.0, 24, 1.0, 1.4],
	["sandbags", -50.4, 59.5, -14, 1.0, 1.4],
	["barricade", -44.8, -60.5, -8, 1.0, 1.7],
	["sign_quarantine", -51.6, 28.0, -92, 1.0, .8],
	["sign_evacuate", -44.4, -17.0, 100, 1.0, .5],
	["sign_evacuate", -14.2, 68.8, -84, 1.0, .5],
	["wall_segment_0", -71.0, -58.4, 20, 1.0, 1.2],
	["wall_segment_1", -36.0, 60.2, 70, 1.0, 1.0],
	["wall_segment_0", -36.0, -57.8, 12, 1.0, 1.2],
	["road_crater", -34.0, 65.0, 0, .85, 0],
	# Salmon Street, the river walk and the landing
	["wall_segment_1", 30.5, 28.5, 64, 1.0, 1.0],
	["road_slab_1", 20.5, 40.0, 70, 1.0, 1.0],
	["sandbags", 29.0, 57.5, 96, 1.0, 1.4],
	["quarantine_barrier", 38.6, 67.0, 94, 1.0, 1.4],
	["lamp_toppled", 38.0, 92.0, 160, 1.0, 0],
	["lamp_toppled", 38.5, -28.0, 14, 1.0, 0],
	["barricade", 37.5, -44.0, 82, 1.0, 1.6],
	["wall_segment_0", 9.5, -58.0, 34, 1.0, 1.2],
	["sign_quarantine", 30.5, -74.0, 192, 1.1, .9],
	["road_slab_0", 24.0, -29.0, 110, 1.0, 1.0],
]


static func ruin(w) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var solids: Array[Vector3] = []   # x, z, radius
	var flats: Array[Vector3] = []
	for s in SET:
		w.ruin_prop(s[0], Vector3(s[1], 0, s[2]), s[3], s[4], s[5])
		(solids if s[5] > 0 else flats).append(Vector3(s[1], s[2], s[5] if s[5] > 0 else 3.4 * s[4]))
	# Heaved road: thickest on the parkway, thinner on the side streets
	for i in 30:
		var p := _spot(w, rng, solids, flats, 1.0, LANE, "road")
		if p.x < INF:
			solids.append(Vector3(p.x, p.y, 1.0))
			w.ruin_prop("road_slab_%d" % (i % 3), Vector3(p.x, 0, p.y), rng.randf() * 360, rng.randf_range(.85, 1.15), 1.0,
					Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4)))
	# Rubble you can walk over
	for i in 84:
		var p := _spot(w, rng, solids, flats, .4, .9, "road" if i % 4 else "park")
		if p.x < INF:
			flats.append(Vector3(p.x, p.y, 1.5))
			w.ruin_prop("debris_%d" % (i % 3), Vector3(p.x, 0, p.y), rng.randf() * 360, rng.randf_range(.65, 1.15))
	# Kerbs torn up along both sides of the parkway
	for i in 26:
		var z := -97.0 + i * 7.7 + rng.randf_range(-1.6, 1.6)
		var x := -11.1 if i % 2 else 2.2
		if _open(w, Vector2(x, z), 1.0):
			w.ruin_prop("kerb_broken_%d" % (i / 2 % 2), Vector3(x, .02, z), 90 + rng.randf_range(-9, 9), rng.randf_range(.9, 1.1))


## Not water, not the base or the spawn, not under a trash mountain, not in a house.
static func _open(w, p: Vector2, r: float) -> bool:
	var d = w.def
	if not d.bounds.grow(-2.5 - r).has_point(p) or d.height(p.x, p.y) < d.water_level + 1.5:
		return false
	if p.distance_to(Vector2(d.base.x, d.base.z)) < 11.0 + r or p.distance_to(Vector2(d.spawn.x, d.spawn.z)) < 5.0 + r:
		return false
	if "peaks" in d:
		for k in d.peaks:
			if p.distance_to(Vector2(k[0], k[1])) < k[2] * .8:
				return false
	return true


static func _spot(w, rng: RandomNumberGenerator, solids: Array[Vector3], flats: Array[Vector3], r: float, gap: float, where: String) -> Vector2:
	for attempt in 60:
		var p: Vector2
		if where == "park":
			p = Vector2(rng.randf_range(4, 41), rng.randf_range(-98, 98))
		elif rng.randf() < .55:
			p = Vector2(rng.randf_range(-13.5, 1.5), rng.randf_range(-98, 98))
		else:
			p = Vector2(rng.randf_range(-78, -15), rng.randf_range(-98, 98))
			if w.def.ground(p.x, p.y).r < .5:   # only the streets between the blocks
				continue
			if gap >= LANE and ((p.x > -31.5 and p.x < -15) or (p.x > -68.5 and p.x < -52.5)):   # alleys, 4 to 6 m wide
				continue
		if not _open(w, p, r):
			continue
		var ok := true
		for s in solids:
			ok = ok and p.distance_to(Vector2(s.x, s.y)) > s.z + r + gap
		for f in flats:
			ok = ok and p.distance_to(Vector2(f.x, f.y)) > f.z + r
		if ok:
			return p
	return Vector2(INF, INF)
