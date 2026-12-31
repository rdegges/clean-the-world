class_name Survey
extends RefCounted
## What the survey pulse tells about the trash around you. The colour of a mark is the material that makes up most of what the
## item is worth, and its brightness is how much it is worth: a cup glimmers, a bus shines. What blows up blinks red.
## The colour number goes to the shader in INSTANCE_CUSTOM.w (0 = none), the glow in INSTANCE_CUSTOM.y.

const SHOW := 7.0                    ## a mark stays this long, s
## Data.MAT_COLOR, made strong enough to tell apart as light. Same order as Data.MATERIALS, then volatile.
const COLORS: Array[Color] = [Color(.42, .78, .12), Color(.12, .50, 1.0), Color(1.0, .45, .12), Color(.30, 1.0, .72), Color(1.0, .85, .10), Color(1.0, .04, .04)]
const VOLATILE := 6
const DIM := .05                     ## glow of the cheapest item
const BRIGHT := .9                   ## and of the most valuable one. 1 is the limit, see HitSpots.code()
const SCRAP := .03                   ## packed scrap is everywhere, so it only hints at its colour

var kind := PackedByteArray()        ## trash type -> number of its colour
var glow := PackedFloat32Array()     ## trash type -> how bright its mark is
var total := PackedFloat32Array()    ## trash type -> what one item is worth, before what the city and the Reclaimer add
var _breath := 1.0
var _blink := 1.0


func _init() -> void:
	appraise()


## Once per frame, before the marks are drawn: they breathe, and what blows up blinks.
func tick() -> void:
	var now := Time.get_ticks_msec()
	_breath = .8 + .2 * sin(now * .006)
	_blink = .55 + .45 * sin(now * .015)


## Glow of an item of type t right now. left = s until its mark ends.
func shine(t: int, left: float) -> float:
	return glow[t] * (_blink if kind[t] == VOLATILE else _breath) * clampf(left, 0, 1)


## Scrap worth of each material in one item of type t, with the Sorting upgrades.
static func worth(t: int) -> PackedFloat32Array:
	var d: Dictionary = Data.trash[t]
	var out := PackedFloat32Array()
	for m: String in Data.MATERIALS:
		out.append(d.mix.get(m, 0.0) * Data.TIER_UNITS[d.tier - 1] * Data.MAT_VALUE[m] * Game.stat["v_" + m])
	return out


static func _sum(v: PackedFloat32Array) -> float:
	var s := 0.0
	for x in v:
		s += x
	return s


static func _top(v: PackedFloat32Array) -> int:
	var best := 0
	for m in v.size():
		if v[m] > v[best]:
			best = m
	return best


## Upgrades change what is worth most, so every pulse looks again.
func appraise() -> void:
	var n := Data.trash.size()
	kind.resize(n)
	glow.resize(n)
	total.resize(n)
	var low := INF
	var high := 0.0
	for t in n:
		var w := worth(t)
		kind[t] = VOLATILE if Data.trash[t].has("volatile") else _top(w) + 1
		total[t] = _sum(w)
		low = minf(low, total[t])
		high = maxf(high, total[t])
	for t in n:
		if Data.trash[t].has("slab"):
			glow[t] = SCRAP
		else:      # an item is worth 1 to 140, so by factors and not by amounts
			glow[t] = lerpf(DIM, BRIGHT, pow(log(total[t] / low) / log(high / low), 2.2))
			if kind[t] == VOLATILE:
				glow[t] = maxf(glow[t], .6)


## Mark everything around p. Return the richest item, its main material and the line to show.
func pulse(world: CityWorld, p: Vector3, r: float) -> Dictionary:
	appraise()
	if world.school and world.school.job.get("tracking", false) and not world.school.job.on:
		var needed := {}
		for id in SchoolSolar.NEED:
			if world.school.remaining(id) > 0:
				needed[{"foundry": "metals", "glass_furnace": "glass", "disassembler": "circuits"}[id]] = true
		for t in kind.size():
			if kind[t] != VOLATILE and Data.MATERIALS[kind[t] - 1] in needed and not Data.trash[t].has("slab"):
				glow[t] = maxf(glow[t], .65)
	var tf := world.trash
	var items := 0
	var fuses := 0
	var richest := -1
	var marked := tf.mark(p, r)
	for i in marked:
		if tf.slab[i]:
			continue
		var t := tf.type[i]
		items += 1
		fuses += int(kind[t] == VOLATILE)
		if richest < 0 or total[t] > total[tf.type[richest]]:
			richest = i
	var parts: Array[String] = []
	var top := "info"
	if items:
		var best := tf.type[richest]
		top = Data.MATERIALS[_top(worth(best))]
		parts = ["%d item%s" % [items, "" if items == 1 else "s"], "Richest: %s, %s" % [Data.trash[best].name, Data.MAT_NAME[top]]]
	elif marked.size():
		parts = ["Only packed scrap in range"]
	if fuses:
		parts.append("%d explosive" % fuses)
	var caps := world.capsules.hint(p, r)
	if caps:
		parts.append("%d time capsule%s" % [caps, "" if caps == 1 else "s"])
	return {"text": "No trash in range" if parts.is_empty() else "   ·   ".join(parts), "kind": top, "item": richest}


static func color(material: String) -> Color:
	return COLORS[Data.MATERIALS.find(material)]
