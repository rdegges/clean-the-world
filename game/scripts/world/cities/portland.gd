extends CityDef
## Tom McCall Waterfront Park, looking north to the Steel Bridge. The Willamette is on the east side, Old Town on the west.


func _init() -> void:
	bounds = Rect2(-82, -104, 132, 206)
	spawn = Vector3(18, 0, 13)
	spawn_yaw = -28
	base = Vector3(10, 0, 20)
	base_yaw = 0
	water_level = -1.9
	water_color = Color(.045, .19, .22)
	seed_ = 7
	# Preserve the original collision footprint across facade changes. One extra
	# awning in the placement query would change the indices of saved trash.
	collision_boxes = {
		"old_town_0": AABB(Vector3(-8.35, 0, -8.873539), Vector3(16.7, 21.8, 16.04854)),
		"old_town_1": AABB(Vector3(-6.85, 0, -7.515), Vector3(13.732191, 20.7, 14.69)),
		"old_town_2": AABB(Vector3(-9.85, 0, -9.363023), Vector3(19.7, 28.5, 17.038023)),
		"old_town_3": AABB(Vector3(-6.35, 0, -7.60), Vector3(12.7, 24.6, 14.275)),
	}
	bridges = [Rect2(33, -90.5, 176, 13)]
	peaks = [
		# the park, framing the first view towards the bridge
		[9, -12, 13, 13], [38, -10, 8.5, 9], [23, -46, 13, 14],
		# Naito Parkway
		[-5, -36, 12, 14], [-3, -72, 13, 13], [-8, 14, 9, 10], [-4, 47, 12, 15], [1, 82, 12, 13],
		# Old Town
		[-47, -38, 11, 14], [-48, 4, 10, 13], [-46, 46, 11, 15], [-67, 22, 9, 10], [-29, -20, 9, 10], [-68, -20, 9, 12],
		# Salmon Street
		[33, 78, 11, 11], [11, 68, 9, 9], [34, 48, 8, 8],
		# the landing below the bridge
		[17, -80, 14, 17], [35, -64, 9, 10], [6, -94, 10, 12],
	]
	opening = {
		"seconds": 15.0,
		"path": [
			[0.0, Vector3(4, 42, 104), Vector3(12, 20, -20)],
			[4.2, Vector3(62, 24, 70), Vector3(26, 9, -30)],
			[7.4, Vector3(60, 11, 28), Vector3(26, 4, -4)],
			[9.1, Vector3(33, 8.5, 12.2), Vector3(17, 1.0, 11)],
			[10.6, Vector3(20.9, 1.6, 8.8), Vector3(18, 1.3, 13)],
			[12.6, Vector3(21.3, 1.5, 9.9), Vector3(18, 1.3, 13)],
			[13.8, Vector3(22.8, 2.0, 13.6), Vector3(18, 1.4, 12.6)],
			[15.0, Vector3(20.6, 2.2, 17.4), Vector3(18.6, 1.5, 11)],
		],
		"lines": [
			[1.3, 4.4, "Everyone left. The trash stayed."],
			[4.9, 8.1, "The river kept moving, under all of it."],
			[8.9, 12.6, "And HOD-7 still has a job to do."],
		],
		"wake": 10.9,
	}
	zones = [
		{"name": "The Cherry Walk", "pos": Vector2(24, -14), "radius": 21.0, "mounds": 11, "bias": .08,
			"shot": [Vector3(23, 16, 16), Vector3(19, 9, 5), Vector3(25, 0, -8), Vector3(25, 0, -15)],
			"memory": "A pink ribbon, tied to a branch. The tag says: \"See you when they bloom.\"",
			"capsules": [
				"A pressed blossom in wax paper. On the back, a date, and: \"Best year yet.\"",
				"A list called \"Things that will still be here.\" The river is first. It is underlined.",
				"Two ticket stubs and a coat button. The note says: \"She will know.\"",
			]},
		{"name": "Salmon Street Springs", "pos": Vector2(20, 62), "radius": 24.0, "mounds": 13, "bias": .3,
			"shot": [Vector3(22, 15, 36), Vector3(38, 10, 46), Vector3(20, 0, 58), Vector3(19, 1, 61)],
			"memory": "Forty-one small coins in a dry fountain. You count them twice. You leave them where they are.",
			"capsules": [
				"A child's drawing of the fountain. Everyone in it is wet. Everyone in it is smiling.",
				"A swimming ribbon, third place. The envelope says: \"I did it with my shoes on.\"",
				"A photograph of strangers, laughing at something just outside the frame.",
			]},
		{"name": "Naito Parkway", "pos": Vector2(-3, -34), "radius": 25.0, "mounds": 14, "bias": .5,
			"shot": [Vector3(-4, 15, 4), Vector3(-3, 9, -16), Vector3(-4, 1, -34), Vector3(-3, 3, -46)],
			"memory": "A bicycle with a child seat. The bell still works.",
			"capsules": [
				"A parking ticket, paid in full. An apology is written on the receipt.",
				"A cassette, labelled \"Stuck on Naito.\" Below, in another hand: \"Not so bad, with you.\"",
				"A house key on a string. \"Back door. It sticks. Come in anyway.\"",
			]},
		{"name": "Old Town", "pos": Vector2(-44, 12), "radius": 36.0, "mounds": 18, "bias": .65,
			"shot": [Vector3(-47, 17, 50), Vector3(-47.5, 9, 26), Vector3(-47, 2, 14), Vector3(-47, 3, -4)],
			"memory": "A menu board, chalk under glass: \"Soup today. Tomorrow too, if you'll have us.\"",
			"capsules": [
				"A bread recipe in four different hands. The last line says: \"Make too much.\"",
				"A domino and an unpaid bar tab. Across the tab: \"Next time.\"",
				"A shop sign: \"Back in 5 minutes.\" On the other side: \"Take what you need.\"",
			]},
		{"name": "Steel Bridge Landing", "pos": Vector2(20, -76), "radius": 25.0, "mounds": 14, "bias": .9,
			"shot": [Vector3(6, 16, -46), Vector3(38, 12, -52), Vector3(22, 2, -78), Vector3(26, 5, -84)],
			"memory": "The lift operator's log. Last entry: \"Raised for no one. It just felt wrong to leave it down.\"",
			"capsules": [
				"A railway watch. You wind it. It starts at once.",
				"A jar of river water, labelled \"Before.\" Beside it, an empty jar, labelled \"After.\"",
				"A letter to whoever gets here first. It is one page long. Most of it is thank you.",
			]},
	]
	air.sky_top = [Color("203444"), Color("075799")]
	air.sky_horizon = [Color("71808a"), Color("84c9e8")]
	air.sun_color = [Color("ffd29c"), Color("ffdeb0")]
	air.sun_energy = [1.32, 3.45]
	air.sun_dir = Vector3(-31, 118, 0)
	air.fog_color = [Color("75838c"), Color("82aec6")]
	air.fog_density = [.007, .00125]
	air.volumetric = [.010, 0.0]
	air.saturation = [.86, 1.15]
	air.exposure = [1.52, 1.12]
	air.ambient = [1.25, 1.22]
	air.clouds = [.88, .42]
	air.rain = [.9, 0.0]
	air.ash = [.25, 0.0]
	air.wet = [.68, .08]
	ambience_ruin = ["wind_wasteland", "rain_soft"]
	ambience_heal = ["birds", "water_clean", "leaves"]


func height(x: float, z: float) -> float:
	var h := sin(x * .11 + 1.0) * cos(z * .09) * .28 * smoothstep(33.0, 24.0, x) * smoothstep(4.0, 9.0, x)
	h += smoothstep(-20.0, -90.0, x) * 1.6
	h += smoothstep(-88.0, -104.0, z) * smoothstep(46.0, 30.0, x) * 1.2
	return lerpf(h, -7.5, smoothstep(44.6, 49.0, x))


func ground(x: float, z: float) -> Color:
	var path := absf(x - (19.0 + sin(z * .055) * 5.0)) < 1.5
	if x > 35.5 or path or Vector2(x - 20, z - 62).length() < 10.5 or Vector2(x - base.x, z - base.z).length() < 6.0:
		return Color(0, 1, 0)
	if x > 5.0:
		return Color(0, 0, 0)
	if x > 2.2:
		return Color(0, 1, 0)          # kerb and pavement
	if x > -11.0:
		return Color(1, 0, 0)          # Naito Parkway
	if x > -15.0:
		return Color(0, 1, 0)
	for s in [-62.0, -20.0, 22.0, 64.0]:  # cross streets
		if absf(z - s) < 5.0:
			return Color(1, 0, 0)
	if absf(x + 47.0) < 5.0:
		return Color(1, 0, 0)          # 2nd Avenue
	return Color(0, .9, 0)


func natural(x: float, z: float) -> bool:
	var g := ground(x, z)
	return g.r + g.g + g.b < .1


func build(w: CityWorld) -> void:
	if ResourceLoader.exists("res://scripts/world/cities/portland_ruin.gd"):
		load("res://scripts/world/cities/portland_ruin.gd").ruin(w)
	# The bridge spans the river from the north end of the park.
	w.place("steel_bridge", Vector3(121, 0, -84), 0, 1.0, "none", true)
	w.block(Vector3(35, 4, -84), Vector3(5, 14, 13))
	w.block(Vector3(61, 4, -84), Vector3(5, 14, 13))
	w.spot("perch", Vector3(52, 19, -78))
	w.spot("perch", Vector3(97, 46, -84))
	# Old Town blocks, fronts to the parkway (model front is -Z, so turn it to face east).
	var kinds := ["old_town_0", "old_town_2", "old_town_1", "old_town_3"]
	var k := 0
	for z0 in [-83.0, -41.0, 1.0, 43.0, 83.0]:
		for row in [[-23.0, -90.0], [-36.0, 90.0], [-60.0, -90.0], [-74.0, 90.0]]:
			for dz in [-8.5, 9.5]:
				var z: float = z0 + dz
				if absf(z) < 98:
					w.place_ruined(kinds[k % 4], Vector3(row[0], 0, z), row[1])
					k += 1
	w.place("stag_sign", Vector3(-23, 20.4, -8), -90, 1.05, "none")
	w.spot("perch", Vector3(-16, 21, 10))
	w.spot("perch", Vector3(-16, 21, -30))
	w.place("tram", Vector3(-5, 0, -58), 14, 1.0, "mesh")
	w.place("mast", Vector3(30, 0, 34), 0, 1.0, "mesh")
	w.place("fountain", Vector3(20, 0, 62), 0, 1.0, "none")
	var water := Fountain.new()
	water.world = w
	water.position = Vector3(20, w.def.height(20, 62), 62)
	w.add_child(water)
	# Locked bikes return with the block, clear of the cart and cafe seating.
	w.renew("commuter", Vector3(37.1, 0, 10.4), 90, 1.0, .46)
	w.renew("commuter", Vector3(-11.85, 0, -8.1), -90, 1.0, .46)
	w.renew("commuter", Vector3(3.1, 0, -35.0), 90, 1.0, .46)
	# Promenade
	w.renew("flower_stall", Vector3(36.7, 0, 13.0), 90, 1.0, .84)
	w.renew("flower_stall", Vector3(-13.7, 0, -54.0), -90, 1.0, .84)
	for i in 50:
		var z := -98.0 + i * 4.0
		if absf(z + 84) > 8 and not i in [11, 12, 27, 33, 34, 41]:
			w.many("railing", Vector3(43.3, 0, z), 90)
	for i in 10:
		var z := -92.0 + i * 20.0
		if absf(z + 84) > 8:
			w.many("lamp", Vector3(36.8, 0, z), 90, 1.0, .25)
			w.lamp(Vector3(36.8, 4.0, z), Color(1, .78, .48), 3.0, 13)
		w.many("bench", Vector3(38.2, 0, z + 8), 90)
	for i in 6:
		w.many("lamp", Vector3(3.2, 0, -80 + i * 32.0), 0, 1.15, .25)
		w.lamp(Vector3(3.2, 4.4, -80 + i * 32.0), Color(1, .74, .42), 3.0, 14)
	# Street life returns to Old Town: food carts, tables, planters and lights across 2nd Avenue and the side streets
	for i in 15:
		w.renew("string_lights", Vector3(-48.0, 6.2, -78 + i * 11.0))
	for s in [-61.0, -19.0, 23.0, 65.0]:
		for x in [-19.0, -26.0, -33.0, -40.0]:
			w.renew("string_lights", Vector3(x, 6.0, s), 90)
	var carts := [[-43.9, 34.0, 90], [-51.9, 12.0, -90], [-43.9, -6.0, 90], [-51.9, -34.0, -90], [-13.6, 8.0, -90], [-13.6, -34.0, -90], [-13.6, 47.0, -90]]
	for i in carts.size():
		var c: Array = carts[i]
		var out := 1.0 if c[2] < 0 else -1.0
		w.renew("food_cart_%d" % (i % 3), Vector3(c[0], 0, c[1]), c[2], 1.0, 1.35)
		w.renew("cafe_set", Vector3(c[0] + out * .4, 0, c[1] + 3.4), i * 50.0, 1.0, .5)
		w.renew("cafe_set", Vector3(c[0] - out * .1, 0, c[1] - 3.5), i * 80.0, 1.0, .5)
		w.lamp(Vector3(c[0] + out * 1.6, 2.2, c[1]), Color(1, .72, .40), 1.6, 7)
	for i in 12:
		var z := -76.0 + i * 13.0
		for x: float in [-43.6, -52.4, -14.9]:
			var clear := true
			for c in carts:
				if absf(c[0] - x) < 2 and absf(c[1] - z) < 5.4:
					clear = false
			for s in [-62.0, -20.0, 22.0, 64.0]:
				if absf(s - z) < 5.5:
					clear = false
			if clear:
				w.renew("planter", Vector3(x, 0, z), 90, 1.0, .6)
				w.plant("hydrangea" if i % 2 else "shrub", x, z - .4, .75)
				w.plant("flowers_wild", x, z + .5, 1.1)
	# Road paint
	for i in 32:
		w.strip(Vector2(-4.4, -96 + i * 6.0), Vector2(-4.4, -93 + i * 6.0), .16, Color(.70, .58, .22), 0, .012)
	for x in [-10.4, 1.6]:
		w.strip(Vector2(x, -100), Vector2(x, 100), .12, Color(.6, .59, .54), 0, .012)
	for s in [-62.0, -20.0, 22.0, 64.0]:
		for j in 8:
			w.strip(Vector2(-10.6, s - 4 + j * 1.15), Vector2(-13.4, s - 4 + j * 1.15), .5, Color(.6, .59, .54), 0, .012)
	w.strip(Vector2(2.2, -100), Vector2(2.2, 100), .3, Color(.7, .68, .64), 5, .16)
	w.strip(Vector2(-11.1, -100), Vector2(-11.1, 100), .3, Color(.7, .68, .64), 5, .16)
	# Trees: cherries on the river walk, elms by the road, firs to the north
	for i in 17:
		var z := -66.0 + i * 9.2
		if absf(z - 62) > 9 and absf(z - 34) > 5:
			# Vary the crown independently of the saved placement footprint.
			var radius := .35 * (.95 + fmod(i * .37, .35))
			w.tree("cherry", 32.0, z, 1.04 + sin(i * 2.37) * .17, -1.0, radius)
			for j in 3:
				var a := i * 1.83 + j * 2.1
				w.plant("fern" if j == 0 else "flowers_wild", 32 + cos(a) * .92, z + sin(a) * .92, .74 + .21 * sin(a))
	for i in 11:
		var z := -72.0 + i * 15.0
		if absf(z - 18) > 9:
			w.tree("elm", 8.2 + fmod(i * 1.7, 1.6), z, .9 + fmod(i * .29, .3))
	for p in [[12, -96], [20, -99], [7, -90], [28, -97], [13, 92], [26, 95], [8, 98], [33, 90]]:
		w.tree("douglas_fir", p[0], p[1], 1.0 + fmod(absf(p[0] * .13), .5))
	for i in 34:
		var z := -95.0 + i * 5.8
		w.plant("shrub" if i % 3 else "hydrangea", 6.3 + fmod(i * 2.3, 1.4), z, .8 + fmod(i * .31, .5))
		if i % 2:
			w.plant("fern", 13.0 + fmod(i * 7.7, 14.0), z + 2, 1.0)
	# Drifts of wildflowers along the path and under the cherries
	for i in 210:
		var z := -96.0 + fmod(i * 47.37, 192.0)
		var side := 1.0 if i % 2 else -1.0
		var x := 19.0 + sin(z * .055) * 5.0 + side * (2.2 + fmod(i * 1.93, 5.5))
		if sin(z * .21 + side) > -.35 and natural(x, z):
			w.plant("flowers_poppy" if sin(z * .13 + 2.0) > .45 else "flowers_wild", x, z, .8 + fmod(i * .37, .6))
	for i in 5:
		w.spot("meadow", Vector3(14 + (i % 2) * 12, 0, -60 + i * 28.0))
	for i in 4:
		w.spot("water", Vector3(58 + (i % 2) * 14, water_level, -50 + i * 32.0))
	# Horizon
	_east_bank(w)
	w.backdrop("mount_hood", Vector3(780, -30, 24), 0, 1.0)
	for t in [["tower_0", -112, -30, 10], ["tower_1", -118, 30, -5], ["tower_2", -114, 78, 4], ["tower_3", -128, -72, 0], ["tower_1", -150, 0, 20], ["tower_0", -145, 110, 45],
			["tower_2", 181, 72, 12], ["tower_1", 193, 42, 40], ["tower_0", 200, 120, 0], ["tower_3", 231, -52, 30], ["tower_2", -100, 136, 0], ["tower_1", -60, 150, 10]]:
		var height_scale := .8 if t[1] < 0 else .69 + .17 * sin(t[2] * .13)
		w.backdrop(t[0], Vector3(t[1], 0, t[2]), t[3], height_scale)
	for g in [[165, -40, 40, 17], [150, 20, 28, 12], [160, 90, 46, 20], [135, 140, 34, 13], [60, -170, 60, 24], [-30, -165, 55, 20], [10, 160, 50, 19]]:
		w.garbage_hill(g[0], g[1], g[2], g[3])


## A single batch for the distant quay, freight sheds, windows and viaduct.
func _east_bank(w: CityWorld) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 571
	var blocks: Array = []
	var box := func(p: Vector3, size: Vector3, color: Color):
		blocks.append([Transform3D(Basis.from_scale(size), p), color.srgb_to_linear()])
	box.call(Vector3(323, -3, 0), Vector3(360, 6, 1100), Color("414846"))
	box.call(Vector3(253, 8, -84), Vector3(150, 1.6, 13), Color("474849"))
	for i in 7:
		box.call(Vector3(186 + i * 22, 3.6, -84), Vector3(3, 7.3, 11), Color("595959"))
	for i in range(-24, 25):
		var z := i * 18.0
		var x := rng.randf_range(133, 141)
		box.call(Vector3(x + 7, -2, z), Vector3(14, 4.6, 18.1), Color("555653"))
		box.call(Vector3(x, .4, z), Vector3(.7, .35, 18), Color("929389"))
		if absf(z + 84) > 17 and absf(z) < 220 and i % 3 != 0:
			for j in 2:
				w.flora.call("add_tree", "elm", Vector3(x + 4, .3, z - 5 + j * 8), i * .73, .72 + .22 * sin(i + j))
		if absf(z + 84) < 17 or rng.randf() < .16:
			continue
		var h := rng.randf_range(4, 13)
		var front := rng.randf_range(148, 156)
		box.call(Vector3(front + 6, h / 2, z), Vector3(12, h, 17), Color("74594b").lerp(Color("495864"), rng.randf()))
		box.call(Vector3(front + 6, h, z), Vector3(13, .45, 17.8), Color("374148"))
		if i % 3 == 0:
			box.call(Vector3(front + 3, h + 1, z + 3), Vector3(3, 2, 5), Color("535e63"))
			box.call(Vector3(front + 5, h + 3, z - 5), Vector3(.8, 6, .8), Color("7d5b4e"))
		for j in 6:
			box.call(Vector3(front, h - 1.6, z - 6 + j * 2.4), Vector3(.1, 1.2, 1.8), Color("253340"))
	# Stepped apartments and glazed offices behind the freight sheds. Keep
	# a gap on the summit sightline and share the quay's single draw call.
	for site in [[184, -113, 9], [208, -62, 12], [196, -31, 7], [211, -8, 5],
			[236, 22, 8], [218, 56, 11], [195, 94, 8], [208, 144, 15]]:
		var x := float(site[0])
		var z := float(site[1])
		var floors := int(site[2])
		var glass := floors > 10
		var trim := Color("b4aca0") if not glass else Color("657b87")
		var wall := Color("934e38") if not glass else Color("214656")
		for level in floors:
			var setback := 2.5 if level >= floors - 2 else 0.0
			var width := 24.0 - 2.0 * setback
			var y := 1.8 + level * 3.6
			var face := x - width * .5
			box.call(Vector3(x, y, z), Vector3(width, 3.6, width), wall)
			box.call(Vector3(x, y + 1.6, z), Vector3(width + .6, .38, width + .6), trim)
			for bay in 6:
				var pane := Color("233543").lerp(Color("528397"), rng.randf())
				if not glass and rng.randf() < .13:
					pane = Color("edbc80")
				var offset := (bay - 2.5) * width / 6.0
				var size := Vector3(.15, 2.9 if glass else 2.1, width / 6.0 - (.23 if glass else 1.1))
				box.call(Vector3(face, y, z + offset), size, pane)
				box.call(Vector3(x + offset, y, z - signf(z) * width * .5), Vector3(size.z, size.y, size.x), pane)
		box.call(Vector3(x, floors * 3.6 + 1.6, z + 2), Vector3(8, 3.2, 11), trim)
		if glass:
			for j in 3:
				box.call(Vector3(x - 5, floors * 3.6 + 2.4, z + j * 2), Vector3(1, 4.8, 1), wall)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mm.mesh.material = mat
	mm.instance_count = blocks.size()
	for i in blocks.size():
		mm.set_instance_transform(i, blocks[i][0])
		mm.set_instance_color(i, blocks[i][1])
	var bank := MultiMeshInstance3D.new()
	bank.multimesh = mm
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(bank)
