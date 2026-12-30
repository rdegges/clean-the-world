class_name LowPower
extends Node
## The last seconds before a shutdown, for one player: an amber glow at the edge of the view, a heartbeat, and a headlamp that
## browns out on some of the beats. All of it quickens as the battery runs dry. A charging ring wipes the glow away.

const SLOW := 1.0              ## beats per second when the battery gets low
const FAST := 2.5              ## and when it is empty. Stay below 3: faster flashes can harm people with photosensitive epilepsy
const DIP := .6                ## share of the lamp that the deepest dip takes, times "Camera shake"
const SWEEP := .7              ## seconds in which the glow is wiped away
const EDGE := .20              ## depth of the glow, as a share of the height of the view
const GOLD := Color(1, .86, .55)

var player: Player
var on := false
var danger := 0.0              ## 0 when the battery gets low, 1 when it is empty
var glow := 0.0                ## fades the edge in and out
var sweep := 1.0               ## 0..1 while the glow is wiped away, 1 = over
var _phase := 0.0              ## 0..1 from one beat to the next
var _dip := 0.0                ## how deep the lamp dips on this beat


func _process(dt: float) -> void:
	var p := player
	var share := p.battery / maxf(1, Game.stat.battery)
	var ring := p.near_base or p.near_pad
	var was := on
	on = share < Player.LOW and not (ring or p.dead or p.flight or Game.settings.assist_battery)
	if on:
		sweep = 1
		danger = 1.0 - clampf(share / Player.LOW, 0, 1)
		glow = move_toward(glow, 1, dt * 2.5)
		_phase += dt * rate()
		if not was or _phase >= 1:
			_phase = fmod(_phase, 1) if was else 0.0
			_beat()
		return
	if was and ring and not p.dead:
		sweep = 0
	if Game.settings.assist_battery:
		glow = 0
		sweep = 1
	glow = move_toward(glow, 0, dt * 2.5)
	sweep = move_toward(sweep, 1, dt / SWEEP)


func rate() -> float:
	return lerpf(SLOW, FAST, danger)


func _beat() -> void:
	_dip = randf_range(.4, 1) if randf() < .75 else 0.0      # a beat without a dip now and then: a bad contact, not a metronome
	Sfx.play("low_pulse", lerpf(-9, -2, danger), lerpf(1, 1.5, danger))


## 1 right after a beat, then falls to 0 before the next.
func pulse() -> float:
	return smoothstep(0, .12, _phase) * (1.0 - smoothstep(.12, .9, _phase))


## Share of its light that the headlamp has now.
func lamp() -> float:
	return 1.0 - clampf(DIP * Game.settings.shake * _dip * lerpf(.5, 1, danger) * pulse(), 0, .95) if on else 1.0


func draw(h: Hud) -> void:
	var area := h.area
	if on or sweep >= 1:
		var a := glow * lerpf(.45, .85, danger) * lerpf(.3, 1, pulse())
		if a > .004:
			_edge(h, area.y * EDGE * lerpf(.8, 1.25, danger), Color(UiKit.AMBER, a))
		return
	# A band of light runs up the view and leaves it clear.
	var out := 1.0 - smoothstep(.55, 1, sweep)
	_edge(h, area.y * EDGE, Color(GOLD, .7 * glow))
	var tail := area.y * .35
	var y := lerpf(area.y, -tail, sweep)
	var clear := Color(GOLD, 0)
	var lit := Color(GOLD, .5 * out)
	h.draw_polygon([Vector2(0, y), Vector2(area.x, y), Vector2(area.x, y + tail), Vector2(0, y + tail)], [lit, lit, clear, clear])
	h.draw_polygon([Vector2(0, y - 24), Vector2(area.x, y - 24), Vector2(area.x, y), Vector2(0, y)], [clear, clear, lit, lit])


## Two frames of light on top of each other, so it falls off softly.
func _edge(h: Hud, deep: float, col: Color) -> void:
	var outer := [Vector2.ZERO, Vector2(h.area.x, 0), h.area, Vector2(0, h.area.y)]
	var mid := [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]
	var clear := Color(col, 0)
	col.a *= .5
	for d: float in [deep, deep * .45]:
		for i in 4:
			var j := (i + 1) % 4
			h.draw_polygon([outer[i], outer[j], outer[j] + mid[j] * d, outer[i] + mid[i] * d], [col, col, clear, clear])
