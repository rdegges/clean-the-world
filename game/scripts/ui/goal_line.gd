class_name GoalLine
## The upgrade you work toward, under the Watts on the overlay: icon, name, what is still missing, and a bar for each currency
## it costs. It is the one pinned in the upgrade web, or else the one Game.goal() picks. The line pulses once when it can be bought.
## It waits while the interact prompt, the travel list or a district milestone has something to say.

const CHECK := .25          ## seconds between two looks for the goal
const WIDTH := 280.0        ## of the bars together
const PULSE := 1.2          ## seconds

var id := ""                ## key of Data.SKILLS, or "" when nothing is left to buy
var _step: TripPlan.Action
var ready := false
var alpha := 0.0
var pulse := 0.0            ## seconds left
var _fill: Array[float] = []      ## shown share of each currency
var _wait := 0.0


func tick(player: Player, dt: float) -> void:
	if player.get_tree().paused:
		return
	_wait -= dt
	if _wait <= 0:
		_wait = CHECK
		_pick()
	var can := _can_buy()
	if can != ready:
		pulse = PULSE if can else 0.0
	ready = can
	var goal := parts()
	for i in mini(goal.size(), _fill.size()):
		_fill[i] = lerpf(_fill[i], share(goal[i]), 1.0 - exp(-8.0 * dt))
	var waits: bool = player.travel.open or player.interact.best.get("text", "") != "" or not player.world.milestones.news.is_empty()
	var on := wanted() and not waits
	if on:      # else the pulse waits until somebody can see it
		pulse = maxf(0, pulse - dt)
	alpha = move_toward(alpha, 1.0 if on else 0.0, dt * 3)


## Has this line a place on the overlay? The first purchase has a hint of its own.
func wanted() -> bool:
	return id != "" and (id == Game.pin or Game.tutorial >= Lessons.VIEW or not Game.skills.is_empty())


## The player just looked at the upgrades, so nothing here is news.
func seen() -> void:
	_pick()
	ready = _can_buy()
	pulse = 0


func _pick() -> void:
	var plan := TripPlan.pinned()
	var now := Game.pin if plan else Game.goal()
	var next: TripPlan.Action = plan.actions[0] if plan else null
	var changed := now != id or (_step == null) != (next == null)
	if _step and next:
		changed = changed or _step.id != next.id or _step.rank != next.rank
	id = now
	_step = next
	if changed or _fill.size() != parts().size():
		_fill.assign(parts().map(share))


func _can_buy() -> bool:
	if _step:
		if _step.id == TripPlan.REPAIR:
			return false # The repair is done in the world.
		if _step.id == TripPlan.OS_HUB:
			return Game.os_reason() == ""
		return Game.locked_reason(_step.id) == ""
	return id != "" and Game.locked_reason(id) == ""


func label() -> String:
	if not _step:
		return Data.SKILLS[id][1]
	if _step.id == TripPlan.REPAIR:
		return "Repair truck"
	if _step.id == TripPlan.OS_HUB:
		return "Install OS %d" % _step.rank
	var skill: Array = Data.SKILLS[_step.id]
	return skill[1] + (" %d" % _step.rank if skill[3] > 1 else "")


## What the next rank costs: [what you have, the price, color, unit] for each currency.
func parts() -> Array:
	if id == "":
		return []
	var w := _step.watts if _step else Game.cost(id)
	var k := _step.cores if _step else Game.core_cost(id)
	var c := _step.chips if _step else Game.chip_cost(id)
	var out := []
	if w > 0:
		out.append([Game.watts, w, UiKit.AMBER, "W"])
	if k > 0:
		out.append([Game.cores, k, UiKit.CORE, "Core" if k == 1 else "Cores"])
	if c > 0:
		out.append([Game.chips, c, UiKit.CHIP, "Chip" if c == 1 else "Chips"])
	return out


static func share(part: Array) -> float:
	return clampf(float(part[0]) / part[1], 0, 1)


## "Ready", or what is still missing.
func text(seat: Seat) -> String:
	if _step and _step.id == TripPlan.REPAIR:
		return "At Drop-off" if Game.watts >= Truck.PRICE else "%d / %d W" % [Game.watts, Truck.PRICE]
	if ready:
		var price := ""
		if _step:
			price = " + ".join(parts().map(func(c): return "%s %s" % [Game.fmt(c[1]), c[3]])) + "   "
		return price + "[%s]  Ready" % seat.glyph("upgrades")
	var gate := "" if _step else Game.gate(id)
	if gate != "":      # no amount of Watts is enough yet
		return gate
	return "   ".join(parts().map(func(c): return "%s / %s %s" % [Game.fmt(floorf(c[0])), Game.fmt(c[1]), c[3]]))


## Called by the Hud from its _draw(). `y` is the first free line under the Watts.
func draw(h: Hud, x: float, y: float) -> void:
	if alpha <= 0 or id == "":
		return
	var beat := sin(PI * pulse / PULSE)
	var big: float = Game.settings.text_scale
	var ink := (UiKit.AMBER if ready else UiKit.TEXT).lerp(Color.WHITE, beat)
	var side := 30 * big
	var icon := UiKit.skill_icon(id)
	if _step and _step.id != TripPlan.REPAIR:
		icon = UiKit.icon("core", UiKit.CORE) if _step.id == TripPlan.OS_HUB else UiKit.skill_icon(_step.id)
	h.draw_texture_rect(icon, Rect2(x, y - 9 * big - side * .5, side, side).grow(5 * beat), false, Color(ink, alpha))
	var name_ := label()
	var status := text(h.player.seat)
	var at := x + side + 10
	if _step and _step.id != id and _step.id != TripPlan.REPAIR:
		var path := "%s → %s" % [Data.SKILLS[id][1], name_]
		var width := h._f.get_string_size(path, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * big)).x
		width += h._fm.get_string_size(status, HORIZONTAL_ALIGNMENT_LEFT, -1, int(24 * big)).x
		if at + width + 32 < h.area.x - 450:
			name_ = path
	h._text(Vector2(at, y), name_, 26, Color(ink, alpha))
	at += h._f.get_string_size(name_, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * big)).x + 16
	h._text(Vector2(at, y), status, 24, Color(ink if ready else UiKit.DIM, alpha), 0, h._fm)
	var goal := parts()
	var gap := 6.0
	var w := (WIDTH - gap * (goal.size() - 1)) / goal.size()
	for i in mini(goal.size(), _fill.size()):
		var r := Rect2(x + i * (w + gap), y + 14, w, 7).grow(3 * beat)
		h.draw_rect(r.grow(2), Color(0, 0, 0, .5 * alpha))
		h.draw_rect(r, Color(.16, .155, .145, .8 * alpha))
		h.draw_rect(Rect2(r.position, Vector2(r.size.x * _fill[i], r.size.y)), Color(goal[i][2].lerp(Color.WHITE, beat * .7), alpha))
