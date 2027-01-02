extends Node3D
## Shared construction orders. The action includes the quoted stage so
## two robots confirming the same menu cannot buy the next stage too.
const NEED := [3, 9, 18]
const PRICE := [200, 600, 1500]
const NAMES := ["Rail and freight", "Recycling works", "Heavy construction"]
const BENEFITS := ["All completed stops connected • parked trucks unload here", "Double processing speed • hopper shredder", "Full slams call Atlas • truck claw fitted"]
var world: MetroWorld
var stage := 0
var train: Node3D
var yard: Node3D
var atlas: Node3D
var cooldown := 0.0
var clock := 0.0
var next_freight := 0.0
var released := false


func _ready() -> void:
	stage = clampi(int(Game.record(world.key).get("works", 0)), 0, 3)
	for i in stage:
		_install(i)


func quote() -> String:
	if stage == 3 or Game.record(world.key).restored.count(true) < NEED[stage]:
		return ""
	return "Build %s • %d W" % [NAMES[stage], PRICE[stage]]


func build(p: Player, index: int) -> void:
	if index != stage or quote().is_empty():
		return
	if Game.watts < PRICE[index] or Game.uses_repair_money(PRICE[index]):
		p.denied.emit("Need %d spare Watts" % PRICE[index])
		return
	stage += 1
	Game.record(world.key).works = stage
	Game.add_watts(-PRICE[index])
	_install(index)
	Game.toast.emit(BENEFITS[index], "rail")
	Game.diary.event("complete", NAMES[index])
	world.fx.life(p.position)


func _install(index: int) -> void:
	var kit := world.siding
	match index:
		0:
			train = Mats.model("res://assets/models/cities/portland/tram.glb")
			add_child(train)
			train.rotation.y = PI / 2
			train.position = kit.position + Vector3(0, 4.5, -10)
			for side in [-1, 1]:
				kit.beam(kit.position + Vector3(0, 4.3, -10 + side), Vector3(70, .35, .35), kit.IRON, self)
			for i in 7:
				kit.beam(kit.position + Vector3(i * 10 - 30, .2, -10), Vector3(.6, 8, .6), kit.IRON, self)
		1:
			yard = Node3D.new()
			add_child(yard)
			yard.transform = world.yard
			for side in [-1, 1]:
				for i in 3:
					var at := Vector3(side * 19, 0, 5 + i * 6)
					kit.drum(at + Vector3.UP * 5, 2.3, 2.3, 12, kit.IRON, yard)
					kit.drum(at + Vector3.UP * 12, 2.4, .65, 2, kit.BLUE, yard)
					for h in [3, 7, 10]:
						kit.drum(at + Vector3.UP * h, 2.38, 2.38, .32, kit.BRASS, yard)
					if side == 1:
						kit.beam(Vector3(0, 10, at.z), Vector3(38, .6, .7), kit.IRON, yard)
			world.compound.throughput = 2
		2:
			atlas = Mats.model("res://assets/models/robots/breaker_3.glb")
			add_child(atlas)
			atlas.scale *= 4
			atlas.hide()


func _process(dt: float) -> void:
	if not train or not world.player:
		return
	clock += dt
	cooldown = maxf(0, cooldown - dt)
	train.position.x = world.siding.position.x + 27 * sin(clock * .42)
	train.visible = world.nearest(train.position).position.distance_to(train.position) < 120
	next_freight -= dt
	if next_freight <= 0:
		next_freight = 3
		freight()


func freight() -> void:
	var truck := world.truck
	if stage == 0 or not truck or not truck.can_relay(truck.position):
		return
	for post: DistrictOutpost in world.outposts.values():
		if post.complete() and truck.can_relay(post.position):
			truck.start_tip(post.position + Vector3.UP)
			return


func call_atlas(p: Player, at: Vector3) -> void:
	if not atlas or cooldown > 0:
		return
	cooldown = 12
	atlas.position = at
	atlas.rotation.y = p.facing
	atlas.show()
	var target := at + Vector3.FORWARD.rotated(Vector3.UP, p.facing) * 6
	target.y = world.trash.support(target)
	atlas.position.y += 14
	world.fx.ring(target, 7, .65, UiKit.AMBER)
	var descent := atlas.create_tween()
	descent.tween_property(atlas, "position", target, .65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await descent.finished
	if not is_instance_valid(p):
		atlas.hide()
		return
	world.fx.ring(target, 7, .45, UiKit.LIFE)
	world.fx._fire("dust", target, 5)
	Sfx.play_at("slam", target)
	for i in world.trash.near(target, 7).slice(0, 60):
		world.trash.damage(i, p._damage_now() * 24, target, p, 12)
	var ascent := atlas.create_tween()
	ascent.tween_interval(.85)
	ascent.tween_property(atlas, "position:y", target.y + 20, .8).set_trans(Tween.TRANS_QUAD)
	ascent.tween_callback(atlas.hide)


func release_bird(at: Vector3) -> void:
	if released or not world.unlocked("washington_park"):
		return
	released = true
	for offset in [-1.5, 1.5]:
		_flight(at + Vector3.RIGHT * offset)
	Game.toast.emit("The last condor pair has a home in Forest Zoo", "bird")


func _flight(at: Vector3) -> void:
	var bird := Mats.model("res://assets/models/fauna/eagle.glb")
	add_child(bird)
	bird.scale *= 2.5
	var flight := bird.create_tween()
	flight.tween_method(func(t: float):
		var angle := t * TAU
		bird.position = at + Vector3(8 * sin(angle), 1 + t * 22, 8 * cos(angle))
		bird.rotation = Vector3(0, angle - PI / 2, -.35), 0.0, 1.0, 11)
	flight.tween_callback(bird.queue_free)
