class_name Milestones
extends Node
## A quarter, half and three quarters of the way through a district, life breaks out on the ground that is cleared
## already, and a small gift of Watts comes with it. Each of these is paid once.
## Kept in the save as "milestones": for each district the places that bloomed, [x, z], or [] for one passed unseen.

signal reached

const MARKS := [.25, .50, .75]       ## share of the district's trash that is gone
const GIFT := .02                    ## of what all scrap of the district is worth now
const RADIUS := 10.0                 ## of a bloom, m
const GROW := 2.6                    ## seconds until it reaches its edge
const LEAST := .05                   ## of _best_ground(): below this there is no room for a bloom yet
const SHOW := 6.0                    ## seconds the line stays on the HUD

var world: CityWorld
var news := {}                       ## the one on the HUD now: {zone, name, text, gift, t}
var _waiting: Array[Dictionary] = []          ## the ones after it, because only one line shows at a time
var _scrap: Array[PackedFloat32Array] = []   ## units of each material in each district at the start
var _blooms: Array[Dictionary] = []
var _retry := 0.0


## Call it before the healing map is filled for the first time, so that old blooms are there at once.
func setup() -> void:
	var trash := world.trash
	for z in world.def.zones.size():
		_scrap.append(PackedFloat32Array([0, 0, 0, 0, 0]))
	for i in trash.count:
		if not trash.wreck.has(i):
			var d: Dictionary = Data.trash[trash.type[i]]
			for m in 5:
				_scrap[trash.zone[i]][m] += Data.TIER_UNITS[d.tier - 1] * d.mix.get(Data.MATERIALS[m], 0.0)
	var past := _past()
	if past.size() < world.def.zones.size():      # a new city, or a save from before there were milestones
		skip()
	for z in past:
		for at in z:
			if at.size() == 2:
				_feed(Vector2(at[0], at[1]))


func _past() -> Array:
	return Game.city_state(world.key).get_or_add("milestones", [])


## Marks everything passed so far as seen, without a word and without a gift.
func skip() -> void:
	var past := _past()
	for z in world.def.zones.size():
		if z >= past.size():
			past.append([])
		while past[z].size() < MARKS.size() and world.trash.zone_progress(z) >= MARKS[past[z].size()]:
			past[z].append([])


func gift(z: int) -> float:
	var w := 0.0
	for m in 5:
		w += _scrap[z][m] * Game.unit_value(Data.MATERIALS[m], world.heal)
	return w * GIFT


func _process(dt: float) -> void:
	if world.player and world.player.flight:      # the camera is away and the HUD is hidden
		return
	var restored: Array = Game.city_state(world.key).restored
	if not news.is_empty():
		news.t += dt
		if news.t > SHOW or restored[news.zone]:      # a restored district has bigger news
			news = {}
	if news.is_empty() and not _waiting.is_empty():
		news = _waiting.pop_front()
	for b in _blooms.duplicate():
		_grow(b, dt)
	_retry -= dt
	# Bots also work behind the title screen. What they reach there waits until somebody plays.
	if _retry > 0 or not world.trash.ready_ or world.trash.hold_zones or world.player == null or world.player.input_locked:
		return
	var past := _past()
	for z in past.size():
		var n: int = past[z].size()
		if n < MARKS.size() and not restored[z] and world.trash.zone_progress(z) >= MARKS[n]:
			_reach(z, n)


func _reach(z: int, n: int) -> void:
	var at := _best_ground(z)
	if at == Vector2.INF:      # thinned out evenly, so nothing can grow anywhere yet
		_retry = 1.0
		return
	_past()[z].append([at.x, at.y])
	var w := gift(z)
	Game.add_watts(w)
	_waiting.append({"zone": z, "name": world.def.zones[z].name, "text": "%d%% cleared" % roundi(MARKS[n] * 100), "gift": "+%s W" % Game.fmt(w), "t": 0.0})
	_feed(at)
	_blooms.append({"at": at, "t": 0.0, "pop": 0.0})
	Sfx.play("memory_found", -5, [1.0, 1.122, 1.26][n])
	reached.emit()


## Full bloom in the middle, less at the edge.
func _feed(at: Vector2) -> void:
	world.boost_heal(at.x, at.y, RADIUS, .3, .55)
	world.boost_heal(at.x, at.y, RADIUS * .7, .25, .55)


## The bloom runs outwards from its middle, much faster than a place heals by itself.
func _grow(b: Dictionary, dt: float) -> void:
	b.t += dt
	var front: float = RADIUS * minf(1.0, b.t / GROW)
	world.quicken(b.at.x, b.at.y, front, dt * .7)
	b.pop -= dt
	if b.pop <= 0 and b.t < GROW:
		b.pop = .18
		var p: Vector2 = b.at + Vector2.from_angle(randf() * TAU) * front * randf_range(.5, 1.0)
		if not world.is_water(p.x, p.y):
			world.fx.dissolve(Vector3(p.x, world.trash.floor_height(p.x, p.y) + .3, p.y), 1.2)
	if b.t > GROW + 1.5:
		_blooms.erase(b)


## The middle of the most-cleared ground of a district. Where most trash still lies, nothing can grow. Soil is better than
## asphalt, ground that is not yet green better than an old bloom, and of two equal places the one closer to a player wins.
## Vector2.INF if there is no such ground.
func _best_ground(z: int) -> Vector2:
	var c: Vector2 = world.def.zones[z].pos
	var reach := int(world.def.zones[z].radius * 1.2 / CityWorld.CELL)
	var mid := Vector2i(((c + Vector2.ONE * CityWorld.HALF) / CityWorld.CELL).floor())
	var side := reach * 2 + 1
	var worth := PackedFloat32Array()
	worth.resize(side * side)
	for j in side:
		for i in side:
			var o := world.openness(mid.x + i - reach, mid.y + j - reach, z)
			if o > 0:
				var p := _centre(mid + Vector2i(i - reach, j - reach))
				worth[j * side + i] = o * (.6 + .4 * world.natural_at(p.x, p.y))
	var r := int(RADIUS * .7 / CityWorld.CELL)
	var best := Vector2.INF
	var most := -INF
	for j in range(r, side - r, 2):
		for i in range(r, side - r, 2):
			if worth[j * side + i] <= 0:
				continue
			var sum := 0.0
			for y in range(-r, r + 1):
				for x in range(-r, r + 1):
					sum += worth[(j + y) * side + i + x]
			sum /= (2 * r + 1) * (2 * r + 1)
			if sum < LEAST:
				continue
			var p := _centre(mid + Vector2i(i - reach, j - reach))
			var near := world.nearest(Vector3(p.x, 0, p.y)).position
			var score := sum - .15 * minf(1.0, Vector2(near.x, near.z).distance_to(p) / 40.0)
			if score > most:
				most = score
				best = p
	return best


func _centre(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2.ONE * .5) * CityWorld.CELL - Vector2.ONE * CityWorld.HALF
