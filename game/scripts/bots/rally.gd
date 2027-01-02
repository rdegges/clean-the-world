class_name Rally
extends RefCounted
## A place the bots are called to. For TIME seconds the breakers take apart the item the player pointed at, then whatever lies
## around it, and the pickers gather only there. Both run to the place once. The city has one rally: a new call moves it.

signal called

const TIME := 20.0                   ## s
const AREA := 14.0                   ## how far from the place the bots look for more, m
const RUSH := 7.0                    ## m/s on the way there. Bots stroll at 1.5, too slow to get anywhere in time
const ARRIVE := 6.0                  ## and faster from across the city, to take about this long, s
const ROOM := 3.0                    ## this close to the outline of the item they have arrived, m
const APART := 1.15                  ## room that each bot keeps, m

var item := -1                       ## what the player pointed at, or -1 once it is gone
var at := Vector3.ZERO               ## its middle, also after it broke
var size := 0.0                      ## how wide the item is, from the middle
var left := 0.0


static func unlocked() -> bool:
	return Game.stat.breakers + Game.stat.pickers > 0


func on() -> bool:
	return left > 0


func start(tf: TrashField, i: int) -> void:
	item = i
	at = tf.center(i)
	size = tf.rad[i]
	left = TIME
	called.emit()


func tick(tf: TrashField, dt: float) -> void:
	left = maxf(0, left - dt) if unlocked() else 0.0      # a rewire may take the bots away
	if item >= 0 and tf.alive[item] and not tf.held.has(item):
		at = tf.center(item)      # it may fall or roll
	else:
		item = -1


## How fast a bot at p has to run.
func rush(p: Vector3) -> float:
	return maxf(RUSH, Vector2(p.x - at.x, p.z - at.z).length() / ARRIVE)


func reached(p: Vector3) -> bool:
	return Vector2(p.x - at.x, p.z - at.z).length() < size + ROOM


## What the player points at, up to r away, or -1. TrashField.pick() weighs what is within reach of a punch. Here the ray must meet the
## item itself, or the middle of the box around it (through the window of a bus is still the bus), or pass close by something small.
static func pick(world: CityWorld, from: Vector3, dir: Vector3, r: float) -> int:
	var tf := world.trash
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * r, 1)
	var wall := world.get_world_3d().direct_space_state.intersect_ray(query)
	var most: float = from.distance_to(wall.position) if wall else r
	var s := .5
	while s < most:      # into the ground or the side of a pile
		var p := from + dir * s
		if p.y < tf.floor_height(p.x, p.z) - .3:
			most = s
		s += .5
	var found := {}      # item -> [score, how far away it begins]
	var solid := most    # what lies behind the first thing the ray really hits is out of sight
	s = 0.0
	while s < most + 3.0:
		for i in tf.near(from + dir * s, 3.0):
			if found.has(i):
				continue
			var to := tf.center(i) - from
			var along := to.dot(dir)
			var size := maxf(tf.rad[i], tf.hgt[i] * .45)
			var off := (to - dir * along).length()
			var slack := .3 + along * .03
			if along < 0 or off > size + slack:
				continue
			var starts := along - size
			var aside := minf(off / size, 1.0)
			var score := .6 + maxf(0, off - size * .8) / slack + aside * .5
			var x := tf.pose(i)
			var back := x.affine_inverse()
			var t := tf.type[i]
			Contact.prepare(t)
			var on: Variant = (Contact._shape[t].box as AABB).intersects_ray(back * from, back.basis * dir)
			if on != null:
				starts = from.distance_to(x * (on as Vector3))
				score = .1 + aside * 1.2
				var hit := Contact.ray(t, back * from, back.basis * dir)
				if hit.is_finite():
					starts = from.distance_to(x * hit)
					score = aside * .25
					solid = minf(solid, starts)
			# Packed scrap is what the piles are made of, so anything else near the ray is what the player means.
			found[i] = [score + along * .01 + (1.0 if tf.slab[i] else 0.0), starts]
		s += 3.0
	var best := -1
	for i in found:
		if found[i][1] <= solid + .05 and (best < 0 or found[i][0] < found[best][0]):
			best = i
	return best


## Bots that work on one thing shuffle around it (or around `at`) until none stands inside another.
func spread(bot: BotManager.Bot, others: Array[BotManager.Bot], around: Vector3, dt: float) -> void:
	var out := Vector3(bot.position.x - around.x, 0, bot.position.z - around.z).normalized()
	var side := Vector3(-out.z, 0, out.x)
	var push := 0.0
	for o in others:
		if o == bot or o.kind == "hauler":
			continue
		var gap := Vector3(bot.position.x - o.position.x, 0, bot.position.z - o.position.z)
		var d := gap.length()
		if d < APART:
			var way := side.dot(gap)
			push += (APART - d) * (signf(way) if absf(way) > .02 else signf(bot.get_instance_id() - o.get_instance_id()))
	if push == 0:
		return
	var step := clampf(push * 3.0, -1.6, 1.6) * dt
	# Leave room for the next swing as the contact surface curves away.
	var inward := absf(step) * .25 if bot.kind == "breaker" else 0.0
	bot.shift(side * step - out * inward)
