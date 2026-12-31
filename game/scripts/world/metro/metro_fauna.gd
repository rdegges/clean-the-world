class_name MetroFauna
extends Fauna
## The animals of the streamed city live around the players. When these have gone far, the animals that stay behind are forgotten, and
## others come to the new place. How many kinds there are follows the healing here and the number of restored districts.

const MOVE_ON := 70.0                  ## metres from the middle of the places in use to a player
const LOST := 120.0

var _middle := Vector3.INF
var _look_t := 0.0


func _alive() -> float:
	var w := world as MetroWorld
	var here := 0.0
	for p in w.players:
		here = maxf(here, w.life_around(p.position))
	return minf(here, .45 + .1 * Game.zones_restored(w.key))


func _process(dt: float) -> void:
	_look_t -= dt
	if _look_t <= 0 and world and world.player:
		_look_t = 1.0
		_follow()
	super(dt)


func _follow() -> void:
	var at: Vector3 = world.player.position
	if _middle.is_finite() and Vector2(at.x - _middle.x, at.z - _middle.z).length() < MOVE_ON:
		return
	_middle = at
	var had := _spots
	_find_spots((world as MetroWorld)._spots_near(Vector2(at.x, at.z)))
	for k in had:
		if _spots[k].is_empty():
			_spots[k] = had[k]
	_taken.clear()
	for s in _species:
		for i in range(s.list.size() - 1, -1, -1):
			var a := s.list[i]
			a.on_perch = -1
			var far: bool = world.players.all(func(p): return p.position.distance_to(a.pos) > LOST)
			if s.how == "insect" or far and a.host == null and a.perch == null:
				s.list.remove_at(i)


## Random places would lie around the fixed point of the map.
func _find_spots(spots: Dictionary) -> void:
	_spots = {"perch": Array(spots.perch), "meadow": Array(spots.meadow), "water": Array(spots.water), "shore": []}
	for w: Vector3 in _spots.water:
		for i in 16:
			var dir := Vector2.from_angle(TAU * i / 16)
			for k in range(1, 60):
				var x := w.x + dir.x * k * .7
				var z := w.z + dir.y * k * .7
				var h: float = world.stream.ground(x, z)
				if h > world.water_level - .22:
					if h < world.water_level + 1.5:
						_spots.shore.append(Vector3(x, h, z))
					break
	for k in ["water", "shore"]:      # a place far from here, so that the species are known
		if _spots[k].is_empty() and _species.is_empty():
			_spots[k].append(Vector3(world.def.base.x + 90, world.water_level, world.def.base.z))


## A robin flies in to drink. After landing it belongs to the normal flock.
func visit_fountain(rim: Vector3) -> void:
	for s in _species:
		if s.id == "songbird" and s.list.is_empty():
			var bird := Animal.new()
			bird.pos = rim + Vector3(14, 8, -15)
			bird.fade = 1.0
			bird.size = s.d.size
			bird.tint = s.tints[0]
			_launch(s, bird, rim)
			s.list.append(bird)
			_announce(s)
			return
