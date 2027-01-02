extends Node3D
## A shared ride between the two outposts. The banks are transfer points,
## so only the channel needs to be streamed while the boat is moving.
const WEST := Vector3(850, 2, 1672)
const EAST := Vector3(1030, 2, 1672)
const SECONDS := 14.0
var sailing := false
var elapsed := 0.0
var wheel: Node3D


func build(post: DistrictOutpost) -> void:
	post.beam(Vector3.ZERO, Vector3(6, 1.4, 12), post.IRON, self)
	post.beam(Vector3.UP * .72, Vector3(6.25, .22, 12.4), post.BRASS, self)
	post.beam(Vector3(0, 1.8, 3.9), Vector3(4, 2, 3), Color("ede0bf"), self)
	post.beam(Vector3(0, 2.25, 2.36), Vector3(3.6, .72, .12), post.IRON, self)
	post.beam(Vector3(0, 2.92, 3.9), Vector3(4.5, .25, 3.6), post.BLUE, self)
	for side in [-1, 1]:
		for i in 8:
			post.beam(Vector3(side * 2.93, 1.3, i * 1.6 - 5.6), Vector3(.09, 1, .09), post.IRON, self)
		post.beam(Vector3(side * 2.93, 1.8, 0), Vector3(.13, .1, 11.4), Color.WHITE, self)
		post.drum(Vector3(side, 3.6, 4.6), .32, .28, 1.4, post.IRON, self)
	wheel = Node3D.new()
	add_child(wheel)
	wheel.position = Vector3(0, .56, 6.8)
	for i in 10:
		var turn := TAU * i / 10
		post.beam(Vector3.UP.rotated(Vector3.RIGHT, turn) * 1.1, Vector3(4, .5, .12), Color("dc5135"), wheel).rotation.x = turn


func cross(post: DistrictOutpost, captain: Player, landing: Vector3) -> void:
	var w := post.world
	if sailing:
		return
	for p in w.players:
		if p.truck or p.dead or p.flight or p.input_locked or p.carry.holding() or p.unloader.busy() or p.position.distance_to(post.position) > 12:
			captain.denied.emit("Bring both robots to the dock with hands free")
			return
	if not wheel:
		build(post)
	sailing = true
	var east := post.id() == "waterfront"
	var start := WEST if east else EAST
	var end := EAST if east else WEST
	position = start
	rotation.y = -PI / 2 if east else PI / 2
	show()
	elapsed = 0
	for p in w.players:
		p.on_ferry = true
		p.spawn_at(start, rotation.y)
	seat(w)
	await w.arrive(captain, start)
	if not is_inside_tree():
		return
	seat(w)
	captain.told.emit("Willamette ferry  •  Interact to dock early", "rail")
	while elapsed < SECONDS:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(captain):
			return
		if get_tree().paused:
			continue
		elapsed += get_physics_process_delta_time()
		var u := smoothstep(0, SECONDS, elapsed)
		position = start.lerp(end, u) + Vector3.UP * .08 * sin(elapsed * 2)
		wheel.rotation.x = -u * 36
		seat(w)
		if elapsed > 1 and captain.seat.just("interact"):
			break
		if Engine.get_physics_frames() % 10 == 0:
			w.fx.ripple(to_global(Vector3(0, 0, 7)), 3)
	hide()
	for p in w.players:
		p.spawn_at(landing + Vector3.RIGHT * maxi(0, p.seat.index) * 1.4, rotation.y)
	await w.arrive(captain, landing)
	if not is_inside_tree():
		return
	for p in w.players:
		p.on_ferry = false
		p.spawn_at(p.position, rotation.y)
	sailing = false
	Game.diary.event("ferry", post.id())


func seat(w: MetroWorld) -> void:
	for p in w.players:
		p.prev_pos = p.position
		p.position = to_global(Vector3(p.seat.index * 1.5 - .75 if w.players.size() == 2 else 0.0, .83, -2))
		p.ground_y = p.position.y


func restore_river(w: MetroWorld) -> void:
	if w.has_node("Salmon"):
		return
	var shoal := Node3D.new()
	shoal.name = "Salmon"
	w.add_child(shoal)
	for i in 16:
		var fish := Mats.model("res://assets/models/fauna/fish.glb")
		shoal.add_child(fish)
		fish.scale *= 2
		var start := WEST.lerp(EAST, (i + 1.0) / 17) + Vector3(0, -.22, i % 4 * 3 - 20)
		fish.position = start
		var swim := fish.create_tween().set_loops()
		swim.tween_property(fish, "position:z", start.z + 30, 6 + i % 5)
		swim.tween_property(fish, "position", start, 0)
