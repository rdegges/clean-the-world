class_name ReadyLine
## "[TAB]  3 upgrades ready", under the Watts on the overlay. It shows for a while when one more upgrade comes within
## reach, and at a place that turns scrap into Watts. Otherwise it stays away,
## and it waits while the interact prompt, the travel list or a district milestone has something to say.

const SHOW := 8.0
const CHECK := .25          ## seconds between two looks at the prices

var count := 0
var alpha := 0.0
var _known: Array[String] = []
var _left := 0.0
var _new := 0.0             ## 1 when an upgrade was just added, then falls
var _wait := 0.0
var _y := 0.0


func tick(player: Player, dt: float) -> void:
	if player.get_tree().paused:
		return
	_wait -= dt
	if _wait <= 0:
		_wait = CHECK
		var now := SkillTree.ready_nodes()
		if now.any(func(id): return not id in _known):
			_left = SHOW
			_new = 1
		_known = now
		count = now.size()
	var waits: bool = player.travel.open or player.interact.best.get("text", "") != "" or not player.world.milestones.news.is_empty()
	if not waits:
		_left -= dt
	_new = maxf(0, _new - dt * .8)
	var lesson := Game.tutorial < 5 and Game.skills.is_empty()      # the first purchase has its own hint
	var on := count > 0 and not lesson and not waits and (_left > 0 or player.near_base or player.near_pad)
	alpha = move_toward(alpha, 1.0 if on else 0.0, dt * 3)


## The player just looked at the upgrades, so none of them is news.
func seen() -> void:
	_known = SkillTree.ready_nodes()
	count = _known.size()
	_left = 0


func text(seat: Seat) -> String:
	return "[%s]  %d upgrade%s ready" % [seat.glyph("upgrades"), count, "" if count == 1 else "s"]


## Called by the Hud from its _draw(). `y` is the first free line under the Watts.
func draw(h: Hud, x: float, y: float) -> void:
	if alpha <= 0 or count == 0:
		_y = y
		return
	_y = lerpf(_y, y, .2)      # slides when the line above it comes or goes
	h._text(Vector2(x, _y), text(h.player.seat), 26, Color(UiKit.AMBER.lerp(Color(1, .95, .8), _new), alpha))
