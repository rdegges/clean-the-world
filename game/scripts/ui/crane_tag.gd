class_name CraneTag
## What the overlay shows at a scrap crane: how far it is dug out, its price, or the time to its next grab and how full its pile is.

const NEAR := 34.0                   ## m
const WIDE := 230.0


static func draw(h: Hud) -> void:
	var w := h.world
	if w.cranes == null or h.player.truck and absf(h.player.truck.speed) > 8:
		return
	for c: Crane in w.cranes.known():
		var p := h.player.position
		var far := minf(c.position.distance_to(p), c.drop.distance_to(p))
		if far < NEAR:
			_tag(h, c, smoothstep(NEAR, NEAR - 6, far))


## [line, share for the bar or -1, color]
static func text(c: Crane) -> Array:
	match c.state():
		Crane.BURIED: return ["Buried. Dig out its foot", c.dug, UiKit.WARN.lightened(.2)]
		Crane.READY: return ["No power. Start it for %s W" % Game.fmt(c.price()), -1.0, UiKit.AMBER]
		Crane.FULL: return ["Pile full. Haul it away", 1.0, UiKit.AMBER]
		Crane.DONE: return ["Nothing left in its reach" if c.pile() < 1 else "Work done. Haul the pile away", c.pile() / Crane.MOST if c.pile() >= 1 else -1.0, UiKit.LIFE]
	return ["Next grab in %d s" % ceili(c.wait()), c.pile() / Crane.MOST, UiKit.LIFE]


static func _tag(h: Hud, c: Crane, fade: float) -> void:
	var cam := h.player.cam.cam
	var at := c.position + Vector3(0, 7.5, 0)
	if cam.is_position_behind(at):
		return
	var q := cam.unproject_position(at) * h.area / cam.get_viewport().get_visible_rect().size
	if q.x < -WIDE or q.x > h.area.x + WIDE:
		return
	q.x = clampf(q.x, WIDE * .5 + 20, h.area.x - WIDE * .5 - 20)
	q.y = clampf(q.y, 150, h.area.y * .62)
	var says := text(c)
	h._text(q, c.title, 24, Color(UiKit.TEXT, fade), 1)
	h._text(q + Vector2(0, 28), says[0], 23, Color(says[2], fade), 1)
	if says[1] >= 0:
		h._bar(Rect2(q.x - WIDE * .5, q.y + 38, WIDE, 6), clampf(says[1], 0, 1), Color(says[2], fade))
		if c.own:
			h._text(q + Vector2(0, 66), "Pile %d of %d scrap" % [int(minf(c.pile(), Crane.MOST)), int(Crane.MOST)], 21, Color(UiKit.TEXT, .85 * fade), 1)
