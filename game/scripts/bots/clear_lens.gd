class_name ClearLens
extends RefCounted
## Keeps the bots out of the players' view. Around the line from each lens to its robot lies a zone that they go around.
## A bot counts as a ball: `at` is its middle and `r` its radius. Zones have the order of CityWorld.players.

const ROOM := .5            ## free space around the line of sight, m
const NEAR := 2.5           ## robots on the ground also keep this far from the lens, m
const ALONG := .7           ## the zone ends short of the robot, so that a bot can still work right beside it
const STEER := .9           ## below 1, so a bot that steers aside always gets closer to its goal too
const PATIENCE := .3        ## s in the zone before a bot fades
const FADED := .75          ## share of it that is left out then
const FADE_TIME := .2       ## s
const CLIMB := 3.0          ## most that a hauler goes up to stay above the lens, m

var players: Array[Player]


func _init(who: Array[Player]) -> void:
	players = who


## Not while something else has the camera, like a flight over a district.
static func watches(p: Player) -> bool:
	return p.cam.cam.is_inside_tree() and not p.cam.override and not p.flight


## How deep a bot is in the zone of one player, in m. 0 = outside.
func depth(p: Player, at: Vector3, r: float, ground: bool) -> float:
	if not watches(p):
		return 0.0
	var d := r + ROOM - _off(p, at).length()
	if ground:
		d = maxf(d, NEAR - at.distance_to(p.cam.cam.global_position))
	return maxf(0, d)


## From the line of sight to the bot.
static func _off(p: Player, at: Vector3) -> Vector3:
	var lens := p.cam.cam.global_position
	return at - Geometry3D.get_closest_point_to_segment(at, lens, lens.lerp(p.chest(), ALONG))


## The shortest way out: sideways as the player sees it. Haulers go up as well.
static func _aside(p: Player, at: Vector3, ground: bool) -> Vector3:
	var right := Basis(Vector3.UP, p.cam.yaw).x
	var side := right * (1.0 if right.dot(at - p.cam.cam.global_position) >= 0 else -1.0)
	return side if ground else (side + Vector3.UP).normalized()


## Turn a direction of travel aside while the bot is in a zone.
func steer(dir: Vector3, at: Vector3, r: float, ground: bool) -> Vector3:
	var push := Vector3.ZERO
	for p in players:
		var d := depth(p, at, r, ground)
		if d > 0:
			push += _aside(p, at, ground) * minf(1, d * 2)
	return (dir + push.limit_length(STEER)).normalized() if push else dir


## The turn, -1 to 1, that takes a bot out of the zones on a circle around the thing it works on.
func swing(at: Vector3, around: Vector3, r: float) -> float:
	var out := at - around
	var side := Vector3(out.z, 0, -out.x).normalized()      # where a positive turn leads
	var push := 0.0
	for p in players:
		if depth(p, at, r, true) > 0:
			push += side.dot(_aside(p, at, true))
	return clampf(push * 3, -1, 1)


## Where a hauler waits: beside the player's view and above the lens, half of them on each side.
## In first person nothing is between lens and robot, so they circle all around the player.
func station(p: Player, n: int, t: float, orbit: float, height: float, r: float) -> Vector3:
	var a := t * .5 + n * TAU / 4
	var to := p.position + Vector3(cos(a) * orbit, height, sin(a) * orbit)
	if watches(p):
		var b := t * .5 + (n >> 1) * PI
		var turn := deg_to_rad(72 + 30 * sin(b)) * (1 if n % 2 else -1)
		var clear := p.position + Basis(Vector3.UP, p.cam.yaw - turn) * Vector3(0, height, -orbit * (1.2 + .2 * cos(b)))
		clear.y += clampf(p.cam.cam.global_position.y + r - clear.y, 0, CLIMB)
		to = to.lerp(clear, smoothstep(0, 1, p.cam.blend))
	for q in players:      # in split screen the other player's view may cross this place
		var d := depth(q, to, r, false)
		if d > 0:
			to += _aside(q, to, false) * d * 1.5
	return to
