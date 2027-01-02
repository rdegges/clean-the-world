class_name Landmark
extends NeighborhoodJob
## Each project uses real mass from its own cleanup site. Its switch and
## equipment survive new shifts, like the school and community garden.
const PLANS := {
	"old_town": ["Engine House 7", "Start the fire pump", "Fire monitors unlocked on the truck", "The last firefighters cooled the sorting line until the river pumps failed."],
	"lloyd": ["Lloyd Arcade", "Restart the freight belt", "Send a hopper home", "A receipt shows the factory paid shops to return empty packaging by the tonne."],
	"pearl": ["Lost and Found", "Reboot the abandoned picker", "A scout collects scrap beside you", "Scout kept a message from the night shift. Every empty truck came back full."],
	"goose_hollow": ["Rose Bowl", "Start a 30 second demolition round", "Beat your best in 30 seconds", "The scoreboard counted truckloads after the last game. The counter rolled over twice."],
	"washington_park": ["Forest Zoo", "Reopen the wildlife corridor", "Wildlife returns to the park", "The keepers carried the last breeding pair of condors up the hill."],
	"south_waterfront": ["River salvage", "Raise the sunken launch", "Release the salmon run", "The pilot blocked the last barge from dumping its load into the river."],
	"central_eastside": ["Magnet yard", "Fit the experimental coil", "Hold Magnet to draw a vortex", "A technician found the fault. The factory counted recycled material as new orders."],
	"downtown": ["Sky garden", "Ride the garage lift", "Ride the garage lift", "The rooftop crew cut the order loop. They left the first seeds for the next machine."]}
var district: String
var site: LocalBloom
var structure := Node3D.new()
var display := Node3D.new()
var clock := 0.0
var round_left := 0.0
var score := 0
var deck_y := 0.0


func _ready() -> void:
	var plan: Array = PLANS[district]
	position = site.position + Vector3.LEFT * 15
	position.y = world.stream.ground(position.x, position.z)
	setup("landmark_" + district, {}, "pad", plan[0], plan[1])
	story = plan[3]
	signpost.visibility_range_end = 90
	signpost.position.y = 5
	add_child(structure)
	structure.add_child(display)
	if district == "goose_hollow":
		world.trash.item_broken.connect(_scored)
	_build()
	_refresh()


func progress() -> float:
	return 1.0 if job.on else site.share()


func status() -> String:
	if job.on:
		return PLANS[district][2]
	return action if progress() >= .25 else "Clear %d / 25%% of %s" % [floori(progress() * 100), site.title]


func _build() -> void:
	var accent := [BLUE, BRASS, GREEN, Color("dc5845")][PLANS.keys().find(district) % 4] as Color
	# Keep both ends open for trucks. Deep footings follow the sinking pile.
	for side in [-1, 1]:
		for i in 5:
			beam(Vector3(12 * side, 1, 6 * i - 12), Vector3(.6, 22, .6), IRON, structure)
			beam(Vector3(12 * side, 10, 6 * i - 12), Vector3(.85, 2, .85), accent, structure)
		beam(Vector3(12 * side, 12, 0), Vector3(1, 1, 26), accent, structure)
	beam(Vector3(0, 11.5, 12), Vector3(25, 1.4, .65), IRON, structure)
	var nameplate := Label3D.new()
	nameplate.text = title.to_upper()
	nameplate.font_size = 72
	nameplate.pixel_size = .014
	nameplate.position = Vector3(0, 11.5, 12.4)
	structure.add_child(nameplate)
	if district in ["lloyd", "downtown", "old_town"]:
		for i in 7:
			beam(Vector3(0, 12, i * 4 - 12), Vector3(25, .45, 3.6), accent if i % 2 else IRON, structure)
	match district:
		"lloyd":
			for side in [-1, 1]:
				for i in 4:
					var at := Vector3(side * 10, 0, 6 * i - 9)
					beam(at + Vector3.UP * 3, Vector3(3, 6, 5.5), IRON, structure)
					beam(at + Vector3.UP * 5, Vector3(5, .4, 5.8), BLUE if i % 2 else BRASS, structure)
					var stall := Mats.model("res://assets/models/cities/portland/flower_stall.glb")
					stall.position = at * .72
					stall.rotation.y = -side * PI / 2
					display.add_child(stall)
		"old_town":
			var engine := Mats.model("res://assets/models/robots/truck.glb")
			engine.position.x = 6
			display.add_child(engine)
			for side in [-1, 1]:
				drum(Vector3(6 + side, 2.7, 0), .32, .32, 5, Color("dc4532"), display).rotation.x = PI / 2
		"pearl", "central_eastside":
			var bot := Mats.model("res://assets/models/robots/picker_2.glb")
			bot.position.x = 3
			structure.add_child(bot)
			for side in [-1, 1]:
				drum(Vector3(4 * side, 2, -4), 1, 1, 4, BLUE, structure)
				for i in 7:
					drum(Vector3(4 * side, .5 + i * .5, -4), 1.1, 1.1, .2, BRASS, structure)
		"goose_hollow":
			for side in [-1, 1]:
				for i in 6:
					beam(Vector3(side * (8 + i), i * .65, 0), Vector3(1, 1, 22), GREEN if i % 2 else IRON, structure)
			beam(Vector3(0, 8, -12), Vector3(16, 5, .5), IRON, structure)
			signpost.position = Vector3(0, 8, -11.6)
			signpost.pixel_size = .018
		"washington_park":
			for i in 4:
				var animal := Mats.model("res://assets/models/fauna/%s.glb" % ["deer", "fox", "rabbit", "eagle"][i])
				animal.position = Vector3(i * 3 - 5, 0, -4)
				animal.scale *= 1.8
				structure.add_child(animal)
				animal.set_meta("threshold", .08 * (i + 1))
		"south_waterfront":
			var boat := Mats.model("res://assets/models/trash/boat_wreck.glb")
			boat.position.x = 5
			display.add_child(boat)
		"downtown":
			for i in 12:
				var planter := Mats.model("res://assets/models/cities/portland/planter.glb")
				planter.position = Vector3(8, 12.23, 0).rotated(Vector3.UP, TAU * i / 12)
				display.add_child(planter)
			beam(Vector3(0, 0, 0), Vector3(3, .2, 3), BRASS, structure)
			beam(Vector3(0, 12.25, 0), Vector3(3, .2, 3), BRASS, structure)


func _process(dt: float) -> void:
	if not world.player:
		return
	var close := world.nearest(position).position.distance_squared_to(position) < 145 * 145
	visible = close
	if round_left > 0:
		round_left = maxf(0, round_left - dt)
		if round_left == 0:
			job.best = maxi(int(job.get("best", 0)), score)
			Game.toast.emit("Final score %d  •  Best %d" % [score, job.best], "pad")
	if not close:
		return
	clock -= dt
	if clock > 0:
		return
	clock = .2
	job.discovered = true
	position.y = world.stream.ground(position.x, position.z) + world.stream.pile(position.x, position.z)
	deck_y = position.y + 12.34
	display.visible = job.on or district == "south_waterfront"
	if district == "south_waterfront":
		display.position.y = lerpf(-4, 0, minf(1, progress() * 4))
	elif district == "washington_park":
		for animal in structure.get_children():
			if animal.has_meta("threshold"):
				animal.visible = progress() >= animal.get_meta("threshold")
	_refresh()
	if district == "goose_hollow" and job.on:
		signpost.text = "%02d s     %04d     BEST %04d" % [ceili(round_left), score, job.get("best", 0)]


func offer(p: Player) -> Dictionary:
	if p.truck or p.carry.holding() or round_left > 0:
		return {}
	var at := position
	if district == "downtown" and p.position.y > position.y + 9:
		at.y = deck_y
	if p.position.distance_to(at) > 4:
		return {}
	if job.on and district not in ["lloyd", "goose_hollow", "downtown"]:
		return {}
	var text := "Descend" if at.y > position.y else status()
	return {"text": text, "priority": 16, "at": at, "run": work.bind(p)}


func work(p: Player) -> void:
	if offer(p).is_empty():
		return
	if progress() < .25:
		p.denied.emit(status())
		return
	if not job.on:
		job.on = true
		world.fx.life(position)
		Game.diary.event("complete", title)
		Game.toast.emit(status(), icon)
		world.boost_heal(position.x, position.z, 80, .65, .9)
		match district:
			"washington_park":
				(world.fauna as MetroFauna).visit_fountain(position + Vector3.RIGHT * 3)
			"south_waterfront":
				world.ferry.restore_river(world)
	match district:
		"goose_hollow":
			round_left = 30
			score = 0
		"lloyd":
			if not p.unloader.busy():
				world.press_add_all(p.take_from_hopper(p.carried))
		"downtown":
			p.position = position + Vector3.UP * (12.34 if p.position.y < position.y + 9 else .1)
			p.prev_pos = p.position
			p._vy = 0
	clock = 0
	_process(0)


func _scored(i: int, tier: int, by: Player) -> void:
	if round_left > 0 and by and world.trash.center(i).distance_to(position) < 45:
		score += tier * 10
