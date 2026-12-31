class_name TruckPilot
extends RefCounted
## Drives a truck along the main streets and bridges of the bake. The city has one graph of them, shared by all trucks.

const CALM := 3.0             ## m/s2 sideways that it plans with, less than a truck can hold
const FAR := 45.0             ## metres that it looks ahead for turns

static var _net: AStar2D
static var _of: CityStream

var way := PackedVector2Array()
var arrived := false
var gone := 0.0               ## m of the way behind it
var _sum := PackedFloat32Array()      ## m from the start to each point
var _at := 0                  ## the point of the way before it
var _stuck := 0.0
var _back := 0.0
var _was := Vector2.INF
var _tries := 0               ## times in a row that it was stuck at one place
var _hard := Vector2.INF      ## that place
var _side := 0.0              ## m beside the middle of the street, after it was stuck


static func net(stream: CityStream) -> AStar2D:
	if _net == null or _of != stream:
		_of = stream
		_net = AStar2D.new()
		_net.reserve_space(stream.roads.size())
		for i in stream.roads.size():
			_net.add_point(i, stream.roads[i])
		for i in range(0, stream.links.size(), 2):
			_net.connect_points(stream.links[i], stream.links[i + 1])
	return _net


static func to(stream: CityStream, from: Vector2, goal: Vector2) -> TruckPilot:
	net(stream)
	var p := TruckPilot.new()
	p._plan(from, goal)
	return p


func _plan(from: Vector2, goal: Vector2) -> void:
	way = _net.get_point_path(_net.get_closest_point(from), _net.get_closest_point(goal))
	_sum.resize(way.size())
	for i in way.size():
		_sum[i] = 0.0 if i == 0 else _sum[i - 1] + way[i].distance_to(way[i - 1])
	_at = 0
	gone = 0.0
	arrived = way.size() < 2


func metres() -> float:
	return _sum[-1] - gone if not way.is_empty() else 0.0


## The place this many metres after the start.
func _place(m: float) -> Vector2:
	var i := _at
	while i < way.size() - 2 and _sum[i + 1] < m:
		i += 1
	while i > 0 and _sum[i] > m:
		i -= 1
	return way[i].lerp(way[i + 1], clampf((m - _sum[i]) / maxf(.01, _sum[i + 1] - _sum[i]), 0, 1))


## Where it is on the way. It cannot jump far, so that a way that crosses itself is no problem.
func _follow(here: Vector2) -> float:
	var least := INF
	var best := _at
	for i in range(maxi(0, _at - 1), mini(way.size() - 1, _at + 5)):
		var q := Geometry2D.get_closest_point_to_segment(here, way[i], way[i + 1])
		var d := q.distance_to(here)
		if d < least - .01:
			least = d
			best = i
			gone = _sum[i] + q.distance_to(way[i])
	_at = best
	return least


## Gas and turn, each -1 to 1, as from the stick of a player.
func steer(t: Truck, dt: float) -> Vector2:
	if arrived:
		return Vector2.ZERO
	var here := Vector2(t.position.x, t.position.z)
	var off_way := _follow(here)
	if metres() < 3.0:
		arrived = true
		return Vector2.ZERO
	var aim := gone + 5.0 + absf(t.speed) * .35
	var goal := _place(minf(aim, _sum[-1]))
	var along := (_place(minf(aim + 1.0, _sum[-1])) - _place(aim - 1.0)).normalized()
	goal += Vector2(-along.y, along.x) * _side
	var q := goal - here
	var off := angle_difference(t.yaw, atan2(-q.x, -q.y))
	if _back > 0:
		_back -= dt
		return Vector2(-1, signf(off) if absf(off) > .15 else 0.0)
	if here.distance_to(_was) < 1.0:
		_stuck += dt
		if _stuck > 1.5:
			_blocked(here)
	else:
		_was = here
		_stuck = 0.0
		if _side and here.distance_to(_hard) > 25:
			_side = 0.0
	if absf(off) > 1.9 and _back <= 0 and off_way < 12:      # the way goes on behind it
		_back = 1.4
	var most := minf(.62, atan(Truck.GRIP * Truck.BASE_LENGTH / maxf(1, t.speed * t.speed)))
	var want := atan(2.0 * Truck.BASE_LENGTH * sin(clampf(off, -1.5, 1.5)) / maxf(3, q.length()))
	var top := minf(_pace(), lerpf(Truck.TOP, 3.5, smoothstep(.15, .6, absf(off))))
	var gas := clampf((top - t.speed) * .5, -1, 1) if t.speed > 1 else 1.0
	return Vector2(gas, clampf(-want / most, -1, 1))


func _blocked(here: Vector2) -> void:
	_stuck = 0.0
	_back = 1.3
	_side = [1.8, -1.8, 0.0, 3.2, -3.2][_tries % 5]
	_tries = _tries + 1 if here.distance_to(_hard) < 16 else 1
	_hard = here
	if _tries > 6:      # this street is closed for it: another one
		_tries = 0
		_side = 0.0
		var shut := _net.get_closest_point(_place(gone + 8))
		_net.set_point_weight_scale(shut, _net.get_point_weight_scale(shut) + 60.0)
		_plan(here, way[-1])


## The turns ahead limit how fast it goes now.
func _pace() -> float:
	var most := Truck.TOP
	for i in range(_at + 1, way.size() - 1):
		var far := _sum[i] - gone
		if far > FAR:
			break
		var a := way[i] - way[i - 1]
		var b := way[i + 1] - way[i]
		var bend := absf(a.angle_to(b))
		if bend > .06:      # as if the turn was spread over 8 m
			most = minf(most, sqrt(CALM * 8.0 / bend + 9.0 * maxf(0, far - 4.0)))
	return maxf(3.0, minf(most, sqrt(9.0 * metres())))
