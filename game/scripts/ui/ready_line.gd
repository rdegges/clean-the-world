class_name ReadyLine
## "[TAB]  3 upgrades ready", under the Watts on the overlay. It shows for a while when one more upgrade comes within
## reach, and at a place that turns scrap into Watts. Otherwise it stays away.

const SHOW := 8.0
const CHECK := .25          ## seconds between two looks at the prices

var count := 0
var alpha := 0.0
var _known: Array[String] = []
var _left := 0.0
var _new := 0.0             ## 1 when an upgrade was just added, then falls
var _wait := 0.0
var _seen := false          ## the game was paused, so the player may have looked at the web
var _y := 0.0


func tick(player: Player, dt: float) -> void:
	if player.get_tree().paused:
		_seen = true
		return
	_wait -= dt
	if _wait <= 0 or _seen:
		_wait = CHECK
		var now := Game.ready_upgrades()
		if _seen:
			_left = 0
		elif now.any(func(id): return not id in _known):
			_left = SHOW
			_new = 1
		_seen = false
		_known = now
		count = now.size()
	_left -= dt
	_new = maxf(0, _new - dt * .8)
	var lesson := Game.tutorial < 5 and Game.skills.is_empty()      # the first purchase has its own hint
	var on := count > 0 and not lesson and (_left > 0 or player.near_base or player.near_pad)
	alpha = move_toward(alpha, 1.0 if on else 0.0, dt * 3)


func text(seat: Seat) -> String:
	return "[%s]  %d upgrade%s ready" % [seat.glyph("upgrades"), count, "" if count == 1 else "s"]


## Called by the Hud from its _draw(). `y` is the first free line under the Watts.
func draw(h: Hud, x: float, y: float) -> void:
	if alpha <= 0 or count == 0:
		_y = y
		return
	_y = lerpf(_y, y, .2)      # slides when the line above it comes or goes
	h._text(Vector2(x, _y), text(h.player.seat), 26, Color(UiKit.AMBER.lerp(Color(1, .95, .8), _new), alpha))
