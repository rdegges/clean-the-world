class_name RallyCall
extends RefCounted
## Holding the survey button calls the bots to what the reticle is on. The pulse itself comes with the press, as ever.
## Draws the ring that fills while the button is down, and the mark over the place while the bots are busy there.

const HOLD := .5                     ## s
const QUIET := .15                   ## a normal press shows nothing of all this, s
const COLOR := Color("5fd6c6")       ## the Swarm branch, lightened to read as light

var player: Player
var item := -1                       ## what the bots will be sent to if the button stays down
var _held := -1.0                    ## -1 = not down, or this press has had its call
var _look := 0.0


## Once per frame. free = buttons act here.
func tick(dt: float, free: bool) -> void:
	if not free or not player.seat.pressed("scan"):
		_held = -1.0
		item = -1
		return
	if player.seat.just("scan"):
		_held = 0.0
		_look = 0.0
	if _held < 0:
		return
	_held += dt
	_look -= dt
	if _held > QUIET and (Rally.unlocked() or (player.world.lessons and player.world.lessons.can_mark(player))) and (_look <= 0 or _held >= HOLD):
		_look = .06      # often enough for the eye, and the search is not free
		item = Rally.pick(player.world, player.cam.aim_from(), player.cam.aim_dir(), Game.stat.scan)
	if _held >= HOLD:
		_call()
		_held = -1.0
		item = -1


func _call() -> void:
	var w := player.world
	if w.lessons:
		for c in w.cranes.all:
			if c.free and not c.own and c.picks == 0 and c.position.distance_to(player.position) < Crane.BESIDE:
				c.trial(player)
				return
		if item >= 0 and w.lessons.can_mark(player):
			w.lessons.mark(player, w.trash.center(item))
			return
	if item < 0 and Game.rank("f_summon") and player.world.truck:
		player.world.truck.routes.summon(player)
	elif not Rally.unlocked():
		player.denied.emit("Unlock Picker Bots in Upgrades to call them here")
	elif item < 0:
		player.denied.emit("Aim at trash to call the bots to it")
	else:
		player.world.rally.start(player.world.trash, item)
		player.seat.rumble(.2, .4, .12)


## Called by the Hud from its _draw(). c = the reticle.
func draw(h: Hud, c: Vector2) -> void:
	var w := player.world
	if _held > QUIET and (Rally.unlocked() or (w.lessons and w.lessons.can_mark(player))):
		h.draw_arc(c, 34, -PI / 2, -PI / 2 + TAU * (_held - QUIET) / (HOLD - QUIET), 48, COLOR, 4, true)
		if item >= 0:
			_mark(h, w.trash.center(item) + Vector3(0, w.trash.hgt[item] * .6 + .3, 0), 0.0, .75)
	if w.rally.on():
		var top := .8 if w.rally.item < 0 else w.trash.hgt[w.rally.item] * .6 + .3
		_mark(h, w.rally.at + Vector3(0, top, 0), w.rally.left / Rally.TIME, minf(1, w.rally.left * 2))


## Keep the countdown in the player's view. Only a confirmed call gets an edge arrow.
func _mark(h: Hud, at: Vector3, share: float, a: float) -> void:
	var cam := player.cam.cam
	var half := h.area * .5
	var dir := Vector2.DOWN
	var p: Vector2
	if cam.is_position_behind(at):
		if share <= 0:
			return
		# Projection would reverse left and right behind the camera.
		dir = Vector2.LEFT if cam.to_local(at).x < 0 else Vector2.RIGHT
		p = half + dir * (half.x - 18)
	else:
		p = cam.unproject_position(at) * h.area / cam.get_viewport().get_visible_rect().size
		if share > 0 and (p.x < 24 or p.x > h.area.x - 24 or p.y < 72 or p.y > h.area.y):
			# Intersect the line from the reticle with the inset screen edge.
			var delta := p - half
			var ratio := delta.abs() / (half - Vector2(18, 18))
			dir = delta.normalized()
			p = half + delta / maxf(ratio.x, ratio.y)
		else:
			p.y -= 4.0 + 4.0 * absf(sin(Time.get_ticks_msec() * .005))
	var col := Color(COLOR, a)
	var side := dir.orthogonal()
	var base := p - dir * 16
	h.draw_colored_polygon(PackedVector2Array([p + dir * 2, base - side * 13, base + side * 13]), Color(0, 0, 0, .5 * a))
	base = p - dir * 14
	h.draw_colored_polygon(PackedVector2Array([p, base - side * 10, base + side * 10]), col)
	if share <= 0:
		return
	var c := p - dir * 40
	h.draw_circle(c, 21, Color(.03, .05, .05, .7 * a))
	h.draw_texture_rect(UiKit.icon("bot", COLOR), Rect2(c - Vector2(13, 13), Vector2(26, 26)), false, Color(1, 1, 1, a))
	h.draw_arc(c, 21, -PI / 2, -PI / 2 + TAU * share, 40, col, 4, true)
