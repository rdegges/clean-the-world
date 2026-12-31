class_name MetroCapsules
extends Capsules
## The time capsules of the streamed city. Each one belongs to a heart of its district, and gets its place in a pile there when the
## piles are loaded.

var _due := {}                       ## id -> middle of its heart


func place() -> void:
	var st := Game.record(world.key)
	for z in world.def.zones.size():
		var hearts: Array = world.def.zones[z].hearts
		for k in PER_ZONE:
			var id := z * PER_ZONE + k
			if not id in st.capsules and not hearts.is_empty():
				_due[id] = hearts[k % hearts.size()].pos


func _process(dt: float) -> void:
	super(dt)
	if _t < .19 or world.player == null:
		return
	var s := (world as MetroWorld).stream
	for id: int in _due.keys():
		var at: Vector2 = _due[id]
		if world.nearest(Vector3(at.x, 0, at.y)).position.distance_squared_to(Vector3(at.x, world.player.position.y, at.y)) > 90 * 90:
			continue
		var c := s.chunk_at(at.x, at.y)
		if c == null or c.live != 2:
			continue
		_due.erase(id)
		_make(id, _deep(s, at, id))
		return


## The highest pile near a place, always the same for one capsule.
func _deep(s: CityStream, at: Vector2, id: int) -> Vector3:
	var best := Vector3.INF
	var most := -1.0
	for k in 40:
		var p := at + Vector2.from_angle(k * 2.4 + id) * (3.0 + k * .8)
		var c := s.chunk_at(p.x, p.y)
		var top := s.pile_before(p.x, p.y)
		if c and c.live == 2 and top > most and all.all(func(o): return Vector2(o.position.x, o.position.z).distance_to(p) > 8):
			most = top
			best = Vector3(p.x, s.ground(p.x, p.y) + top * .25, p.y)
	return best if best.is_finite() else Vector3(at.x, s.ground(at.x, at.y), at.y)
