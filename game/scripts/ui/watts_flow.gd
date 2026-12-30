class_name WattsFlow
## What the Reclaimer burns flies to the counter of one player: amber sparks from the fire, and "+N W" beside the total.
## Each spark brings its share of the payment, so the sum adds up as they arrive. Game.watts has it all from the start.

const FLIGHT := .5          ## seconds from the fire to the counter
const GAP := .04            ## between two sparks of one payment
const MOST := 24            ## in the air at once. Beyond that, what a payment brings is added at once
const REACH := 30.0         ## metres from the Reclaimer. Further away the total rises quietly
const HOLD := 2.5           ## seconds the sum stays after the last spark. Payments follow each other faster than this
const FADE := .5
const HEAD := Color(1, .95, .8)

var sum := 0.0
var bump := 0.0             ## 1 when a spark arrives, then falls
var sparks: Array[Dictionary] = []      ## {"from": in shares of the view, "t": below 0 it waits, "watts", "bend": its way, -1..1}
var _left := 0.0


## 3 to 8, more for a larger payment.
static func count(watts: float) -> int:
	return clampi(roundi(3 + log(1.0 + watts)), 3, 8)


## Did the counter reach 10, 100, 1000 ...?
static func tenfold(was: float, now: float) -> bool:
	var mark := 10.0
	while mark <= was:
		mark *= 10
	return now >= mark


## Where a place is in the view of this camera, in shares of it. What is out of sight is at the edge on its side.
static func seen(cam: Camera3D, at: Vector3) -> Vector2:
	if cam.is_position_behind(at):
		return Vector2(0.0 if cam.to_local(at).x < 0 else 1.0, .5)
	return (cam.unproject_position(at) / cam.get_viewport().get_visible_rect().size).clamp(Vector2.ZERO, Vector2.ONE)


func pay(watts: float, from: Vector2) -> void:
	var n := mini(count(watts), MOST - sparks.size())
	if n <= 0:
		_arrive(watts)
	for i in n:
		sparks.append({"from": from, "t": -GAP * i, "watts": watts / n, "bend": fposmod(i * .618, 1.0) * 2.0 - 1.0})


func tick(dt: float) -> void:
	bump = maxf(0, bump - dt * 5)
	if sparks.is_empty():
		_left = maxf(0, _left - dt)
		if _left <= 0:
			sum = 0
	for i in range(sparks.size() - 1, -1, -1):
		sparks[i].t += dt
		if sparks[i].t >= FLIGHT:
			_arrive(sparks[i].watts)
			sparks.remove_at(i)


func _arrive(watts: float) -> void:
	sum += watts
	bump = 1
	_left = HOLD + FADE


## Called by the Hud from its _draw(). `room` is the width that is free to the right of `at`.
func draw_sum(h: Hud, at: Vector2, room: float) -> void:
	if sum <= 0:
		return
	var text := "+%s W" % Game.fmt(sum)
	var width := h._fb.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(30 * Game.settings.text_scale)).x
	h._text(at, text, int(30 * clampf(room / width, .5, 1.0)), Color(UiKit.AMBER.lerp(HEAD, bump), minf(1, _left / FADE)), 0, h._fb)


func draw_sparks(h: Hud, to: Vector2) -> void:
	for s in sparks:
		if s.t < 0:
			continue
		var from: Vector2 = s.from * h.area
		var over := (from + to) * .5 + Vector2(s.bend * 90, -110 + s.bend * 90)
		var u: float = s.t / FLIGHT
		var tail := PackedVector2Array()
		var ink := PackedColorArray()
		for k in 5:      # the last one is the spark itself
			var v := maxf(0, u - .035 * (4 - k))
			v *= lerpf(.5, 1.0, v)      # gets faster
			tail.append(from.lerp(over, v).lerp(over.lerp(to, v), v))
			ink.append(Color(UiKit.AMBER, k * .22))
		h.draw_polyline_colors(tail, ink, 6, true)
		h.draw_circle(tail[-1], 14, Color(UiKit.AMBER, .28), true, -1, true)
		h.draw_circle(tail[-1], 6, HEAD, true, -1, true)
