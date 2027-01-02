class_name WayHome
extends Node3D
## A trail of light on the ground that leads a robot to charge or unload along a way it can walk.
## The way is worked out again when the goal changes or the player leaves it. In split screen only its owner sees it.

const GAP := 1.5            ## between two arrows, m
const COUNT := 24           ## arrows: the next 36 m of the way
const STRAY := 4.5          ## this far from the way, the player has left it
const TINT := Color(.25, .95, 1)      # of the ring while it charges

static var _arrow: ImageTexture

var player: Player
var way := PackedVector2Array()
var on := false
var _unloading := false
var _finder: WayFinder
var _lights: Array[Decal] = []
var _glow := PackedFloat32Array()     ## of each arrow, 0 to 1
var _slot := PackedInt32Array()       ## the arrow's place on the way, -1 for none
var _truck_goal := Vector2.INF
var _asked := false
var _wait := 0.0           ## until the next search
var _t := 0.0


func _ready() -> void:
	top_level = true
	_finder = WayFinder.of(player.world)      # now, because it takes a few frames' time
	_glow.resize(COUNT)
	_slot.resize(COUNT)
	_slot.fill(-1)
	for i in COUNT:
		var d := Decal.new()
		d.size = Vector3(1.6, 2.4, 1.6)
		d.texture_emission = _picture()
		d.upper_fade = .4
		d.lower_fade = .4
		d.layers = CamRig.hands_layer(player.seat.index)      # the layer that only the owner's camera draws
		d.visible = false
		add_child(d)
		_lights.append(d)


func _exit_tree() -> void:
	_finder.finish()


func _process(dt: float) -> void:
	_t += dt
	var share: float = player.battery / Game.stat.battery
	# Only a charging trail stays on past LOW. A full hopper can still need directions inside the ring.
	var charging := not (player.near_base or player.near_pad) and (player.needs_charge() or (on and not _unloading and share < .4))
	var unload := not charging and player.carried >= player.capacity() and player.unloader.spot() == Vector3.INF
	on = not player.dead and player.truck == null and (charging or unload)
	var truck_goal := _nearer_truck() if on and unload else Vector2.INF
	if not on or unload != _unloading or truck_goal != _truck_goal:
		_truck_goal = truck_goal
		way.clear()
		_asked = false
		_wait = 0
	_unloading = unload
	if on:
		_find(dt)
	_show(dt)


## Track the parked truck on the ground so suspension movement doesn't restart the search.
func _nearer_truck() -> Vector2:
	var t := player.world.truck
	if not t or player != player.world.player or not t.can_receive():
		return Vector2.INF
	var plate := player.world.dropoff.to_global(Dropoff.PLATE)
	var here := Vector2(player.position.x, player.position.z)
	var truck := Vector2(t.position.x, t.position.z)
	return truck if here.distance_squared_to(truck) < here.distance_squared_to(Vector2(plate.x, plate.z)) else Vector2.INF


func _find(dt: float) -> void:
	if _asked:
		if not _finder.busy():
			_asked = false
			way = _finder.way.duplicate()
			_slot.fill(-1)
			_glow.fill(0)
		return
	if way.is_empty():      # just now, or there was no way at all: then look again now and then
		_wait -= dt
	else:
		var here := nearest()
		var off := way[here].distance_to(Vector2(player.position.x, player.position.z))
		var ends := _finder.partial and (way.size() - here) * WayFinder.STEP < COUNT * GAP + 6
		_wait = _wait - dt if off > STRAY or ends else .4
	if _wait > 0 or _finder.busy():      # a discarded search may still be running
		return
	_finder.find(player.world.trash, player.position, places())
	_asked = true
	_wait = 1.5


## Sample charger destinations independently of the current unloading trail.
func reserve() -> float:
	var w := player.world
	var distance := maxf(0, player.position.distance_to(w.charge.middle) - w.charge.radius)
	for goal in places(false):
		distance = minf(distance, player.position.distance_to(goal))
	# Allow for obstacles, turning and one last attack on the way out.
	return distance * 1.35 * Player.drain_for(Game.stat, 1, false, 0) / Game.stat.speed + 4


## Active Relay Pads charge, and in a small city they take scrap too. At home only the plate does. A truck serves both needs.
func places(unload := _unloading) -> Array[Vector3]:
	var w := player.world
	var out: Array[Vector3] = [w.dropoff.to_global(Dropoff.PLATE) if unload else w.charge.middle]
	var t := w.truck
	if unload and t and player == w.player:
		if _truck_goal.is_finite():
			var beside := t.beside(player)
			if t.takes(beside):
				out[0] = beside
		return out
	if t and (t.can_receive() if unload else t.own and t.riders.is_empty()):
		out.append(t.beside(player))
	for stop in w.stops:
		if not unload and stop.charges(stop.position):
			out.append(stop.position)
	if w.pipe and w.pipe.job.on and not unload:
		out.append(w.pipe.position)
	if w.siding and w.siding.job.on and unload:
		out.append(w.siding.position)
	if w is MetroWorld:
		for local in (w as MetroWorld).sites:
			if local.choice == ("salvage" if unload else "habitat"):
				out.append(local.position)
	for post: DistrictOutpost in w.outposts.values():
		if (post.accepts() if unload else post.charges()):
			out.append(post.position)
	if Game.stat.relay > 0 and w.outposts.is_empty() and (w.pads_unload or not unload):
		out.append_array(w.pads)
	return out


## The point of the way that is closest to the player.
func nearest() -> int:
	var here := Vector2(player.position.x, player.position.z)
	var best := 0
	for i in way.size():
		if way[i].distance_squared_to(here) < way[best].distance_squared_to(here):
			best = i
	return best


func _show(dt: float) -> void:
	var each := int(GAP / WayFinder.STEP)
	var here := nearest() if not way.is_empty() else 0
	var last := way.size() / each
	var sun := 1.0 + 1.5 * player.world.heal_at(player.position.x, player.position.z)      # healed ground is bright
	for k in COUNT:
		var d := _lights[k]
		# Arrow k serves every COUNT-th place, so the arrows behind the player move to the far end.
		var first := ceili((here + 4.0) / each)
		var want := first + posmod(k - first, COUNT)
		if want >= last or way.is_empty():
			want = -1
		var goal := 0.0
		if _slot[k] >= 0 and _slot[k] == want and not player.flight:      # not in the picture of a restored district
			var ahead := (want * each - here) * WayFinder.STEP
			goal = smoothstep(.8, 1.8, ahead) * smoothstep(COUNT * GAP, (COUNT - 5) * GAP, ahead)
		_glow[k] = move_toward(_glow[k], goal, dt * 2.5)
		if _glow[k] <= 0 and _slot[k] != want:
			_slot[k] = want
			if want >= 0:
				_lay(d, want * each)
		d.visible = _glow[k] > 0
		if d.visible:
			var beat := fposmod(maxi(_slot[k], 0) * .14 - _t * .9, 1.0)      # runs towards the ring
			d.modulate = TINT
			d.emission_energy = _glow[k] * sun * (2.4 + 3.6 * smoothstep(.45, 1.0, beat) * smoothstep(0, .12, 1.0 - beat))


## Put an arrow on the ground, along the slope.
func _lay(d: Decal, i: int) -> void:
	var f := player.world.trash
	var a := way[maxi(0, i - 2)]
	var b := way[mini(way.size() - 1, i + 2)]
	var p := way[i]
	var from := Vector3(a.x, f.floor_height(a.x, a.y), a.y)
	var to := Vector3(b.x, f.floor_height(b.x, b.y), b.y)
	d.position = Vector3(p.x, f.floor_height(p.x, p.y), p.y)
	d.basis = Basis.looking_at(to - from) if from.distance_to(to) > .1 else Basis.IDENTITY


## An arrow head with a soft glow, pointing up. Drawn once.
static func _picture() -> ImageTexture:
	if _arrow:
		return _arrow
	const N := 128
	var m := Image.create(N, N, true, Image.FORMAT_RGB8)
	for y in N:
		for x in N:
			var p := Vector2(absf(x + .5 - N * .5), y + .5) / N
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(0, .28), Vector2(.27, .62)))
			var a := smoothstep(.085, .05, d) + .42 * pow(maxf(0, 1.0 - d / .22), 2.0)
			a = minf(1, a) * smoothstep(.5, .4, maxf(p.x, absf(p.y - .5)))      # dark to the very edge: light has no alpha
			m.set_pixel(x, y, Color(a, a, a))
	m.generate_mipmaps()
	_arrow = ImageTexture.create_from_image(m)
	return _arrow
