class_name Harvest
extends Node3D
## The scrap that lies in a district when it is restored goes home by itself. All of it is delivered at once, like a load on the
## steel plate. After that, the bundles rise from the edge inward and stream to the Drop-off machine, which is only for show.

const WAVE := 4.0                    ## from the first bundle that rises to the last, s
const MOST := 40                     ## bundles in the air at a time. The rest sink into the grass
const LIFT := .7                     ## how long a bundle rises before it flies off, s
const HEIGHT := 2.2                  ## how high, m
const SINK := .5                     ## s
const REACH := 160.0                 ## the scrap flies home if a player is this near to the Drop-off machine, else it only sinks, m
const PATIENCE := 4.0                ## longest wait for scrap that still falls or rolls, s

var world: CityWorld
var _due := {}                       ## restored district whose scrap still lies there -> seconds since its last trash went
var _scan_t := 0.0
var _show: Array[Dictionary] = []    ## bundles that were delivered but are still to be seen
var _flying := 0


## A district was restored. What is left of its trash still turns into scrap, so this waits for it.
func begin(zone: int) -> void:
	_due[zone] = 0.0


## Is this in a district whose scrap goes home soon?
func due_at(at: Vector3) -> bool:
	return not _due.is_empty() and _due.has(world.zone_at(at.x, at.z))


## Before the robots leave: deliver what still waits, without the show.
func settle() -> void:
	for zone: int in _due:
		collect(zone, false)
	_due.clear()


## Delivers all scrap that lies in a district, and returns how many units that was.
func collect(zone: int, show := true) -> float:
	var s := world.scrap
	var load_ := PackedFloat32Array([0, 0, 0, 0, 0])
	for i in _strays(zone):
		load_[s.mat[i]] += s.units[i]
		s.remove(i)
	var gone: Array[Dictionary] = []
	var kept := _kept()
	for b: ScrapBundles.Bundle in world.bundles.all.duplicate():
		if b in kept or world.zone_at(b.position.x, b.position.z) != zone:
			continue
		var most := 0
		for m in 5:
			load_[m] += b.units[m]
			if b.units[m] > b.units[most]:
				most = m
		var it := {"kind": b.kind, "m": most, "at": b.position, "size": b.size_, "body": world.bundles.take(b), "t": 0.0, "flies": false}
		if show:
			gone.append(it)
		else:
			world.bundles.recycle(it.body, it.kind)
	world.press_add_all(load_)
	var units := 0.0
	for u in load_:
		units += u
	if show and units >= .5:
		_present(zone, units, gone)
	return units


func _present(zone: int, units: float, gone: Array[Dictionary]) -> void:
	var haul := {"units": units, "left": gone.size()}
	if gone.is_empty():
		_tell(haul)
		return
	# The largest ones fly.
	gone.sort_custom(func(a, b): return a.size > b.size)
	var home := world.dropoff.position
	var near := world.nearest(home).position.distance_to(home) < REACH
	for k in mini(gone.size(), MOST - _flying) if near else 0:
		gone[k].flies = true
		_flying += 1
	var mid: Vector2 = world.def.zones[zone].pos
	if not near:
		mid = Vector2(world.player.position.x, world.player.position.z)
	var far := func(it: Dictionary) -> float: return Vector2(it.at.x, it.at.z).distance_squared_to(mid)
	gone.sort_custom(func(a, b): return far.call(a) > far.call(b))
	for k in gone.size():
		var it := gone[k]
		it.haul = haul
		it.t = -WAVE * k / maxf(1, gone.size() - 1)
		it.body.reparent(self)
		_show.append(it)


func _tell(haul: Dictionary) -> void:
	for p in world.players:
		p.told.emit("Harvest home: %s scrap" % Game.fmt(roundf(haul.units)), "life")


## What players lost in their last shutdown. They are on the way back to it.
func _kept() -> Array[ScrapBundles.Bundle]:
	var out: Array[ScrapBundles.Bundle] = []
	for p in world.players:
		if p.recovery:
			for b in p.recovery.bundles:
				if is_instance_valid(b):
					out.append(b)
	var s := world.scrap
	for i in s.MAX:      # and where the pieces of it are flying to
		if s.state[i] == 3 and s.is_lost(i) and is_instance_valid(s.target[i]) and s.target[i] is ScrapBundles.Bundle:
			out.append(s.target[i])
	return out


## Pieces in a district that are in no bundle yet and on the way to nobody.
func _strays(zone: int) -> PackedInt32Array:
	var s := world.scrap
	var out := PackedInt32Array()
	var kept := _kept()
	for i in s.MAX:
		if not s.state[i] in [1, 2, 3] or s.is_lost(i):
			continue
		var at := s.p[i]
		if s.state[i] == 3:
			if not is_instance_valid(s.target[i]) or not s.target[i] is ScrapBundles.Bundle or s.target[i] in kept:
				continue
			at = s.target[i].position
		if world.zone_at(at.x, at.z) == zone:
			out.append(i)
	return out


func _process(dt: float) -> void:
	_wait(dt)
	for i in range(_show.size() - 1, -1, -1):
		var it := _show[i]
		var before: float = it.t
		it.t += dt
		if it.t < 0:
			continue
		if before < 0 and it.flies and i % 3 == 0:
			Sfx.play_at("bundle", it.at, -8, randf_range(1.0, 1.3))
		if _fly(it, dt) if it.flies else _sink(it):
			continue
		_show.remove_at(i)
		world.bundles.recycle(it.body, it.kind)
		it.haul.left -= 1
		if it.flies:
			_flying -= 1
			world.dropoff.swallow(it.m)
		if it.haul.left == 0:
			_tell(it.haul)


func _wait(dt: float) -> void:
	if _due.is_empty() or world.trash.sweeping():
		return
	for zone: int in _due:
		_due[zone] += dt
	_scan_t -= dt
	if _scan_t > 0:
		return
	_scan_t = .25
	for zone: int in _due.keys():
		if _due[zone] >= PATIENCE or _strays(zone).is_empty():
			_due.erase(zone)
			collect(zone)


## Both return whether there is still something to see.
func _fly(it: Dictionary, dt: float) -> bool:
	var body: Node3D = it.body
	var top: Vector3 = it.at + Vector3(0, HEIGHT, 0)
	var size: float = it.size
	body.rotate_y(dt * 5.0)
	if it.t < LIFT:
		body.position = it.at.lerp(top, smoothstep(0.0, LIFT, it.t))
		return true
	var to := world.dropoff.to_global(Dropoff.MOUTH)
	var way := top.distance_to(to)
	var k: float = (it.t - LIFT) / (.9 + way * .022)
	if k >= 1.0:
		return false
	k = pow(k, 1.5)
	var bend := top.lerp(to, .5) + Vector3(0, 4.0 + way * .2, 0)
	body.position = top.lerp(bend, k).lerp(bend.lerp(to, k), k)
	body.scale = Vector3.ONE * size * (1.0 - .6 * smoothstep(.7, 1.0, k))
	return true


func _sink(it: Dictionary) -> bool:
	it.body.scale = Vector3.ONE * maxf(.01, it.size * (1.0 - it.t / SINK))
	return it.t < SINK
