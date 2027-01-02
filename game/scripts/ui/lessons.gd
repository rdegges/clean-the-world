class_name Lessons
## The first lessons, one line at a time at the bottom of the overlay. Each ends with what it teaches, gets a short tick, and is
## left out when that has already happened. Game.tutorial holds the lesson that is due, and split screen shares it.
## After them come hints that show once: Game.hinted holds those.

enum {MOVE, BREAK, COLLECT, CARRY, SPEND, VIEW, RESTORE, DONE, SURVEY, DIVE, TRUCK}      ## up to DONE these are values in the save

const HINTS := {SURVEY: "survey", DIVE: "dive", TRUCK: "truck"}      ## names in the save
const TICK := 1.4                ## seconds a finished lesson stays, ticked
const HINT := 9.0                ## seconds a hint shows
const FIRST_PRICE := 8.0         ## Watts of the cheapest upgrade
const SURVEY_AFTER := 25         ## pieces broken
const PILE := .8                 ## m of trash underfoot that count as a pile

var text := ""
var ticked := false              ## the line is of a lesson that was just finished
var _now := DONE                 ## what the line is about
var _seen := false
var _left := 0.0                 ## of the tick or the hint
var _did := {}                   ## done by this player: VIEW, SURVEY, DIVE
var _third := true


func _init(player: Player) -> void:
	_third = player.cam.third


## shown: the player could read the line in the last frame. Ticks and hints wait for that.
func tick(player: Player, dt: float, shown: bool) -> void:
	_watch(player)
	_advance(player)
	if shown and text != "":
		_seen = true
		_left -= dt
	if ticked:
		if _left > 0:
			return
		ticked = false
		_now = DONE
	elif _now != DONE and _over(_now):
		# VIEW and the hints can also end by themselves, or through the other player. That earns no tick.
		if _seen and text != "" and (_did.has(_now) or not _now in [VIEW, SURVEY, DIVE, TRUCK]):
			ticked = true
			_left = TICK
			return
		_now = DONE
	elif HINTS.has(_now):
		if _left > 0:
			return
		_tell(_now)
		_now = DONE
	var next := _next(player)
	if next != _now:
		_now = next
		_seen = false
		_left = HINT
	text = _line(player.seat)


## Is the first upgrade affordable and not bought yet?
static func can_spend() -> bool:
	return Game.tutorial < VIEW and Game.skills.is_empty() and Game.watts >= FIRST_PRICE and not Game.uses_repair_money(FIRST_PRICE)


func _watch(p: Player) -> void:
	if p.world.truck and p.world.truck.own:
		_did[TRUCK] = true
		_tell(TRUCK)
	if p.cam.third != _third:
		_third = p.cam.third
		_did[VIEW] = true
	if p.scan_cd > 0:
		_did[SURVEY] = true
		_tell(SURVEY)
	if p.dive.flying():
		_did[DIVE] = true
		_tell(DIVE)


func _advance(p: Player) -> void:
	while Game.tutorial < DONE and _met(Game.tutorial, p):
		Game.tutorial += 1


func _met(lesson: int, p: Player) -> bool:
	match lesson:
		MOVE: return p.speed_now > 1.5 or Game.broken_total > 0
		BREAK: return Game.broken_total >= 3
		COLLECT: return p.carried >= p.capacity() * .8 or Game.first_haul_paid
		CARRY: return Game.first_haul_paid
		SPEND: return Game.skills.size() > 0
		VIEW: return _did.has(VIEW) or Game.broken_total > 60      # by then it is no longer news
		RESTORE: return Game.total_restored() > 0
	return false


func _over(line: int) -> bool:
	if HINTS.has(line):
		return HINTS[line] in Game.hinted
	return Game.tutorial > line or (line == SPEND and Game.skills.size() > 0)


func _tell(hint: int) -> void:
	if not HINTS[hint] in Game.hinted:
		Game.hinted.append(HINTS[hint])


func _next(p: Player) -> int:
	if can_spend():      # whatever else is still to learn
		return SPEND
	if Game.tutorial >= COLLECT and Game.tutorial <= DONE:      # above: a save from before the lessons
		if Game.broken_total >= SURVEY_AFTER and not _over(SURVEY):
			return SURVEY
		if p.world.truck and Game.skills.size() > 0 and Game.watts >= Truck.PRICE and not _over(TRUCK):
			return TRUCK
		if not _over(DIVE) and not p._air and p.world.trash.heap_height(p.position.x, p.position.z) > PILE:
			return DIVE
	return mini(Game.tutorial, DONE)


func _line(seat: Seat) -> String:
	var g := seat.glyph
	match _now:
		TRUCK:
			return "The wreck of a truck beside the Drop-off machine still runs. Repair it for %d W" % Truck.PRICE
		MOVE:
			if seat.pad():
				return "Move with the left stick"
			if seat.index < 0 and Controls.game_mode and Input.get_connected_joypads().is_empty():
				return "No gamepad detected. Turn your controller off and back on."
			return "Move with W A S D"
		BREAK: return "Break trash apart with [%s]. Every third hit deals triple damage." % g.call("punch")
		COLLECT: return "Walk over scrap or hold [%s] to pull it into your hopper." % g.call("magnet")
		CARRY: return "Carry it to the Drop-off machine.  Stand on the plate to unload.  The ring charges you."
		SPEND:
			if can_spend():
				return "[%s]  Spend Watts on upgrades · %d W ready" % [g.call("upgrades"), FIRST_PRICE]
			if Game.needs_truck(Game.pin):
				return ""
			return "The belt takes scrap to the Reclaimer, which turns it into Watts."
		VIEW: return "[%s]  Switch between first and third person" % g.call("view")
		RESTORE:
			if Game.broken_total < 40:
				return "Hold [%s] and release to slam. Try [%s] to send a wave through a pile." % [g.call("slam"), g.call("wave")]
			return ("Clear 90% of a district" if Game.classic else "Clear 90% of the orange places on the map of a district,") + " and life will do the rest." if Game.broken_total < 110 else ""
		SURVEY: return "[%s]  Survey the trash around you.  The brightest is worth the most." % g.call("scan")
		DIVE: return "[%s], then [%s] in the air:  dive fist first" % [g.call("jump"), g.call("punch")]
	return ""
