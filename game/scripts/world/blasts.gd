class_name Blasts
extends Node3D
## Gas, fuel, oil and toxic waste. A volatile item that takes its last blow does not break: it hisses and shakes for a
## moment and then blows up. The blast damages what lies around it and lights other volatile items, one after the other.
## Only TrashField.damage() lights a fuse, so loading and the sweep of a restored district stay quiet (see _hush there).

const FUSE := .75             ## s from the last blow to the blast
const POWER := 3.0            ## damage in the middle, as a multiple of the toughness of the item itself
const EDGE := .3              ## share of it that is left at the rim
const PUSH := 7.0             ## m/s for a player right beside it. It pushes, it never hurts
const FLASH := .4
const LIGHTS := 4

var tf: TrashField
var burning := {}             ## item -> {"left", "by", "from", "spit"}
var _lights: Array[OmniLight3D] = []
var _next := 0


func _ready() -> void:
	for i in LIGHTS:
		var l := OmniLight3D.new()
		l.light_color = Color(1, .55, .2)
		l.light_volumetric_fog_energy = 2.0
		l.visible = false
		add_child(l)
		_lights.append(l)


## m. The toughness of a city's trash grows a lot from city to city and from shift to shift, but a drum stays a drum.
func radius(i: int) -> float:
	return 1.6 * pow(tf.hp0[i] / Game.city_hp(), .3)


## by = the player who gets the credit for everything this fuse leads to (null: nobody).
func light(i: int, from: Vector3, by: Player = null, fuse := FUSE) -> void:
	tf.hp[i] = tf.hp0[i] * .01      # also for a blow while it hisses
	if burning.has(i):
		burning[i].left = minf(burning[i].left, fuse)
		if by and not is_instance_valid(burning[i].by):
			burning[i].by = by
		return
	burning[i] = {"left": fuse, "by": by, "from": from, "spit": 0.0}
	if fuse >= FUSE:
		Sfx.play_at("fuse", tf.center(i), 0)


## Does a fuse burn in this block of items? See MetroTrash.
func busy(block: int) -> bool:
	return burning.keys().any(func(i): return i >> 10 == block)


func _process(dt: float) -> void:
	for l in _lights:
		if l.visible:
			l.light_energy -= float(l.get_meta("peak")) * dt / FLASH
			l.visible = l.light_energy > 0
	for i in burning.keys():      # a copy: a blast lights new ones
		if not tf.alive[i]:       # swept away or drowned
			burning.erase(i)
			continue
		var b: Dictionary = burning[i]
		b.left -= dt
		b.spit -= dt
		if not tf._spots._slot.has(i):      # it glows until it goes
			tf._spots.add(i, tf.surface(i, b.from), tf.pose(i))
		tf._shaking[i] = HitSpots.LIFE
		if b.spit <= 0:
			b.spit = .07
			tf.world.fx._fire("fuse", tf.center(i) + Vector3(0, tf.hgt[i] * .4, 0), .8 + tf.rad[i])
		if b.left <= 0:
			burning.erase(i)
			_explode(i, b.from, b.by if is_instance_valid(b.by) else null)


func _explode(i: int, from: Vector3, by: Player) -> void:
	var at := tf.center(i)
	var r := radius(i)
	var hurt := tf.hp0[i] * POWER
	tf._break(i, from, by, false, tf.surface(i, from))
	_show(at, r)
	for j in tf.near(at, r):
		if not tf.alive[j]:
			continue
		var gap := maxf(0, tf.center(j).distance_to(at) - tf.rad[j])
		if Data.trash[tf.type[j]].has("volatile"):
			light(j, at, by, .12 + gap * .07 + randf() * .12)
			continue
		var near := lerpf(1.0, EDGE, minf(gap / r, 1.0))
		tf.damage(j, hurt * near, at, by, 9.0 * near)
	for p in tf.world.players:
		var away := p.chest() - at
		var close := 1.0 - away.length() / (r * 4.0)
		if close <= 0:
			continue
		p.cam.kick(.3 * close)
		p.seat.rumble(close, close, .3)
		if away.length() < r * 1.6:
			away.y = 0
			p.push(away.normalized() * PUSH * close)


func _show(at: Vector3, r: float) -> void:
	var fx := tf.world.fx
	fx._fire("fire", at, r * .5)
	fx._fire("smoke", at + Vector3(0, r * .25, 0), r * .5)
	fx._fire("spark", at, r)
	fx.ring(at, r, .35, Color(1, .7, .35, .9))
	Sfx.play_at("explosion", at, 5, 1.25 - r * .1)
	tf.world.duck_music(at, Sfx.DUCK_MOST)
	_next = (_next + 1) % LIGHTS
	var l := _lights[_next]
	l.global_position = at + Vector3(0, .8, 0)
	l.omni_range = r * 4.0
	l.set_meta("peak", 4.0 * r)
	l.light_energy = 4.0 * r
	l.visible = true
