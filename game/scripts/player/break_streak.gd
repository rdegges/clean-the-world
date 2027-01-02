class_name BreakStreak
extends Node
## Breaks in quick succession, counted for one player. When the streak ends it pays Watts: a share of what the scrap of
## everything it broke is worth, and the share grows with each break. Bots, falling trash and district sweeps do not count.

const WINDOW := 2.5                  ## seconds to the next break before the streak ends
const LEAST := 3                     ## breaks to qualify for Watts
const STEP := .01                    ## added to the share by each break
const CAP := .25                     ## the largest share
const BIG := 4                       ## a hit on an item of this tier or more keeps the streak alive while you work on it
const SHOW := 1.8                    ## seconds the payment stays at the reticle
const NOTES := [1.0, 1.122, 1.335, 1.498]     ## D E G A: they fit every mood of the score, major or minor
const TOP := 8                         ## the highest note, two octaves up

const BOOST := 8.0
var charge := 0.0
var _bursts: Array[Dictionary] = []
var _pulse_in := 0.0
var _discharging := false
var overdrive := 0.0
var player: Player
var count := 0
var left := 0.0                      ## seconds until the streak ends
var paid := 0.0                      ## by the last streak, while it shows
var _scrap := PackedFloat32Array([0, 0, 0, 0, 0])      ## units of each material in what broke
var _paid_t := 0.0
var _pop := 0.0                      ## 1 at a break, then falls
var _ring := false                   ## a blow that breaks many things makes one sound
var _note := -1                      ## the last one that sounded


func _ready() -> void:
	player.world.trash.item_broken.connect(_on_break)


func _on_break(i: int, tier: int, by: Player) -> void:
	if by != player:
		return
	count += 1
	if Game.diary.file:
		Game.diary.first_break(player.seat.index)
	if player.world.players.size() > 1:
		var record := Game.record(player.world.key)
		var best := "streak_%d" % player.seat.index
		if count > int(record.get(best, 0)):
			record[best] = count
	if overdrive <= 0:
		charge += .04 + .01 * mini(tier - 1, 3) + .005 * mini(count - 1, 6)
		if charge >= 1:
			charge = 0
			overdrive = BOOST
			Game.diary.event("overdrive", "", str(player.seat.index))
			player.world.fx.ring(player.position, 6, .5, UiKit.AMBER)
			player.seat.rumble(.6, .9, .3)
			player.told.emit("Overdrive! Double damage • Automatic magnet", "good")
			Sfx.play("shockwave", -4)
	left = WINDOW
	_pop = 1
	_ring = true
	var field := player.world.trash
	var mix: Dictionary = Data.trash[field.type[i]].mix
	# Queue positions, never streamed slot IDs. A discharge cannot schedule itself.
	if not _discharging and _bursts.size() < 4 and tier >= 2:
		var electric: bool = mix.get("circuits", 0.0) >= .2
		if electric or Data.trash[field.type[i]].sound == "glass":
			_bursts.append({"at": field.center(i), "electric": electric})
	for m in 5:
		_scrap[m] += Data.TIER_UNITS[tier - 1] * mix.get(Data.MATERIALS[m], 0.0)


## The player hit something big that still stands.
func hold() -> void:
	if count > 0:
		left = WINDOW


func share() -> float:
	return minf(CAP, count * STEP) if count >= LEAST else 0.0


## What the streak would pay now.
func worth() -> float:
	var w := 0.0
	for m in 5:
		w += _scrap[m] * Game.unit_value(Data.MATERIALS[m], player.world.heal)
	return w * share()


## Ends the streak and pays for it.
func finish() -> void:
	var w := worth()
	count = 0
	left = 0
	_note = -1
	_scrap.fill(0)
	if w <= 0:
		return
	paid = w
	_paid_t = SHOW
	Game.add_watts(w)
	Sfx.play("watts", -9)


func _process(dt: float) -> void:
	if _ring:
		_ring = false
		var n := mini((count - LEAST) / 2, TOP)
		if count >= LEAST and _note < TOP:      # one note higher for every two breaks. The top one sounds once in a streak.
			_note = n
			Sfx.play("streak", -10, NOTES[n % 4] * (1 << n / 4))
	if player.flight or player.dead:      # the player can do nothing now, and does not see it
		return
	_pulse_in -= dt
	if _pulse_in <= 0 and not _bursts.is_empty():
		var burst: Dictionary = _bursts.pop_front()
		_discharge(burst.at, burst.electric)
		_pulse_in = .12
	if not player.truck:
		overdrive = maxf(0, overdrive - dt)
	_pop = maxf(0, _pop - dt * 5)
	_paid_t = maxf(0, _paid_t - dt)
	if count > 0:
		left -= dt
		if left <= 0:
			finish()


func _discharge(at: Vector3, electric: bool) -> void:
	var w := player.world
	var radius := 3.5 if electric else 2.5
	if electric:
		w.fx.ring(at, radius, .28, UiKit.CORE)
		w.fx._fire("spark", at, 1.5)
		Sfx.play_at("scan", at, -8, 1.4)
	else:
		w.fx.shatter(at, radius, "glass", 3, at - Vector3.UP)
		Sfx.play_at("break_glass", at, -6)
	_discharging = true
	# A dense pile may fill the budget before the scan reaches its centre.
	var targets := Array(w.trash.near(at, radius))
	targets.sort_custom(func(a: int, b: int) -> bool:
		return at.distance_squared_to(w.trash.center(a)) < at.distance_squared_to(w.trash.center(b)))
	for j in targets.slice(0, 12):
		var d: Dictionary = Data.trash[w.trash.type[j]]
		if electric and d.has("volatile"):
			w.trash.blasts.light(j, at, player, .25)
		else:
			w.trash.damage(j, (3 if electric else 1) * player._damage_now(), at, player, 4)
	_discharging = false


## Right of the reticle, on one line with the damage that Rhythm Drive adds. Called by the Hud from its _draw().
func draw(h: Hud, c: Vector2) -> void:
	if player.travel.open or player.unloader.owns_punch():      # the ring of the press needs this place
		return
	var at := c + Vector2(54, 8)
	var white := Color(1, .95, .8)
	if count >= LEAST - 1:
		var hot := UiKit.AMBER.lerp(white, _pop)
		var x := at.x
		at.x += maxf(_write(h, at, str(count), 40, hot, h._fb), 36 * Game.settings.text_scale) + 10
		var bonus := "1 more for Watts" if count < LEAST else "+%s W" % Game.fmt(worth())
		at.x += _write(h, at, bonus, 26, hot)
		h._bar(Rect2(x, at.y + 11, at.x - x, 4), left / WINDOW, UiKit.AMBER)
		at.x += 16
	elif _paid_t > 0:
		at.x += _write(h, at, "+%s W" % Game.fmt(paid), 34, Color(white, minf(1, _paid_t * 2.5)), h._fb) + 16
	if player.combo > .2 and Game.stat.combo > 0:
		_write(h, at, "x%.1f" % (1.0 + player.combo * Game.stat.combo * 2.0), 24, UiKit.AMBER)


## Returns the width.
func _write(h: Hud, at: Vector2, text: String, size: int, col: Color, font: Font = h._f) -> float:
	h._text(at, text, size, col, 0, font)
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size * Game.settings.text_scale)).x
