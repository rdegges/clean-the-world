class_name PressRhythm
## The beat of unloading. Every armful that lands with more to follow is a beat. A fresh press of punch on the beat makes
## the next armful faster and worth more. Letting a beat pass, or pressing off it, only loses that bonus.
## Unloader sets the beats and reads speed() and bonus(); the HUD calls draw(). The Reclaimer burns hotter with the chain.

signal missed                        ## a chain ended because of a bad press or none, not because the load is done

const EARLY := .12                   ## seconds around the landing in which a press counts, at every upgrade level
const LATE := .12
const TOO_LATE := .15                ## for so long after the window a press is late, not early for the next beat
const GAP := .34                     ## least seconds between two beats, so that their windows never touch
const STEP := .05                    ## worth more per hit in a row
const TOP := 3                       ## hits that count: at most +15%
const PEAK := 5                      ## hits that the chain counts. Those above TOP only heat the furnace
const TIP_HITS := 2                  ## the Tipping Frame has one beat per load, so it counts for two
const FASTER := .15                  ## speed per hit in a row

const LEAD := .6                     ## seconds before the landing at which the ring appears
const RING := 50.0                   ## radius on the beat
const PER_S := 110.0                 ## how fast the ring closes, in pixels per second

var chain := 0                       ## hits in a row
var beats: Array[float] = []         ## seconds until each landing, negative just after it
var _held := false                   ## the last beat is of an armful that is still in the hands
var _late := 9.0                     ## seconds since a beat passed without a press
var _hits := 0                       ## of this player, for the hint
var _loads := 0
var _told := false                   ## this load had a beat
var _word := ""
var _word_t := 9.0
var _good := false
var extra_watts := 0.0
var _recap := 0.0
var _recap_t := 0.0


## held: the throw is still to come, so aim() will correct the time.
func expect(seconds: float, held := false) -> void:
	beats.append(seconds)
	_held = held
	if not _told:
		_recap_t = 0.0
		_told = true
		_loads += 1


## The armful in the hands lands in so many seconds. Does nothing when its beat is used up.
func aim(seconds: float, thrown := false) -> void:
	if _held:
		beats[-1] = seconds
		_held = not thrown


## Nothing more to press for. What flies still gets its bonus.
func drop() -> void:
	beats.clear()
	_held = false


## The load is done, or was broken off.
func clear() -> void:
	if extra_watts > 0:
		_recap = extra_watts
		_recap_t = 2.0
		extra_watts = 0.0
	drop()
	chain = 0
	_told = false


func tick(dt: float) -> void:
	_recap_t = maxf(0, _recap_t - dt)
	_word_t += dt
	_late += dt
	for i in beats.size():
		beats[i] -= dt
	while beats.size() and beats[0] < -LATE:
		_late = -LATE - _next()
		_break()


func _break() -> void:
	if chain > 0:
		chain = 0
		missed.emit()


func _next() -> float:
	_held = _held and beats.size() > 1
	return beats.pop_front()


## Punch went down. True when it was on the beat. A press off the beat uses it up, or hammering the button would win.
func press(worth := 1) -> bool:
	if _late < TOO_LATE and (beats.is_empty() or beats[0] > EARLY):      # leaves the next beat alone
		_late = TOO_LATE
		_good = false
		_word = "Too late"
		_word_t = 0.0
		return false
	if beats.is_empty():
		return false
	var t := _next()
	_good = t <= EARLY
	_word_t = 0.0
	if _good:
		chain = mini(chain + worth, PEAK)
		_hits += 1
		_word = "+%d%%" % roundi(bonus() * 100)
	else:
		_break()
		_word = "Too soon"
	return _good


## Extra scrap the press gets out of what lands now, as a share.
func bonus() -> float:
	return minf(chain, TOP) * STEP


func speed() -> float:
	return 1.0 + mini(chain, TOP) * FASTER


## Seconds for an armful that takes `plain` seconds without a bonus.
func cycle(plain: float) -> float:
	return minf(plain, maxf(GAP, plain / speed()))


## Only until the player has got it, or has shown that they do not care. more: another armful follows, so the hint stays
## between two beats.
func hint(seat: Seat, more: bool) -> String:
	return "[%s]  Press as the ring closes" % seat.glyph("punch") if _told and (more or beats.size()) and _hits < 3 and _loads <= 4 else ""


## A ring closes in on a marked band around the reticle. It touches the middle of the band as the armful lands.
func draw(hud: Hud, c: Vector2) -> void:
	if beats.size():
		var on := beats[0] <= EARLY
		var near := smoothstep(LEAD, LEAD - .15, beats[0])
		hud.draw_arc(c, RING, 0, TAU, 64, Color(0, 0, 0, .30 * near), (EARLY + LATE) * PER_S + 4, true)
		hud.draw_arc(c, RING, 0, TAU, 64, Color(UiKit.LIFE if on else UiKit.AMBER, (.60 if on else .28) * near), (EARLY + LATE) * PER_S, true)
		for t in beats:
			if t < LEAD:
				hud.draw_arc(c, RING + t * PER_S, 0, TAU, 64, Color(1, .97, .88, smoothstep(LEAD, LEAD - .2, t)), 4, true)
	if _recap_t > 0:
		var value := "+" + Game.fmt(_recap) if _recap >= .05 else "<0.1"
		hud._text(c + Vector2(0, -78), "Press bonus  %s W" % value, 32, Color(UiKit.LIFE, smoothstep(0, .4, _recap_t)), 1, hud._fb)
	elif _word_t < .8:
		var a := 1.0 - smoothstep(.45, .8, _word_t)
		if _good:
			hud.draw_arc(c, RING + _word_t * 90, 0, TAU, 64, Color(UiKit.LIFE, a * .8), 5 * a + 1, true)
		hud._text(c + Vector2(0, -78 - _word_t * 20), _word, 34 if _good else 24, Color(UiKit.LIFE if _good else UiKit.DIM, a), 1, hud._fb if _good else hud._fm)
