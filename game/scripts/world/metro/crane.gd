class_name Crane
extends Node3D
## One scrap crane. It stands buried in a pile, far from the base. A player digs out its foot and pays Watts to power it. Then it takes
## trash out of its circle by itself and puts it down as scrap in one pile beside it, until the pile is full or the circle is empty.
##
## It takes real pieces out of the city, so it makes nothing that was not there. It works in all chunks that are loaded, 384 m around
## the players. Further away it only counts the time, and catches up when its chunks come back.
## A district is never restored without its players: the crane leaves the hearts alone once they are 85 % clean.

signal found
signal powered

enum {HIDDEN, BURIED, READY, WORKS, FULL, DONE}

const REACH := 22.0                  ## from the mast to what it can take, m
const INNER := 4.5
const FOOT := 5.5                    ## this circle has to be dug out
const FREE := .85                    ## and this share of its trash has to go
const FIND := 48.0                   ## a player this close has found it, m
const BESIDE := 5.0                  ## and this close can use it
const CYCLE := 36.0                  ## seconds from one grab to the next
const GRAB := 8.0                    ## units after which the claw is full. The last piece can be larger
const CLAW := 2.2                    ## it takes pieces this far from its middle, m
const MOST := 240.0                  ## units in the pile, then it waits: a little less than the first truck holds
const LEAVE := .85                   ## of a heart that is cleaned. The rest is for the players
const CELL := 4.0
const TURN := 2.4                    ## radians between two grabs, so that they spread over the circle
## Seconds of a cycle at which each part of it ends: swing out, let down, shut, pull up, swing back, let down, open, pull up.
const PARTS := [5.5, 9.0, 10.0, 13.5, 19.5, 21.5, 22.2, 24.0]

var world: MetroWorld
var id := ""
var title := ""
var drop := Vector3.ZERO             ## the middle of its pile
var all: Cranes

# What the save keeps.
var seen := false
var own := false
var linked := false
var free := false                    ## dug out
var had := 0.0                       ## units at its foot before anybody dug
var due := 0.0                       ## seconds of work that nobody watched
var picks := 0
var lifted := 0.0                    ## units, all in all

var load_ := PackedFloat32Array([0, 0, 0, 0, 0])      ## in the claw
var rig := CraneRig.new()
var dug := 0.0                       ## share of what has to go from its foot, 0 to 1
var t := 0.0                         ## seconds into the cycle
var empty := false                   ## nothing is left for it
var _keys: Array[Vector3i] = []      ## the patches around it
var _next := 0                       ## the first of them that is not in the index
var _id := PackedInt32Array()        ## of each piece: place in _keys * 1024 + slot
var _cells := {}                     ## Vector2i -> the pieces there
var _at_foot := PackedInt32Array()
var _look := 0.0
var _clearance := Travel.new()
var _goal := PackedInt32Array()
var _from := Vector2.ZERO            ## yaw and distance of the arm when a part began
var _to := Vector2.ZERO
var _down := 0.0                     ## how far the claw goes down there


func setup(site: Dictionary) -> void:
	id = site.id
	title = site.name
	var s := world.stream
	position = Vector3(site.at[0], 0, site.at[1])
	position.y = s.ground(position.x, position.z)
	var turn := deg_to_rad(site.drop)
	drop = position + Vector3(cos(turn), 0, sin(turn)) * 8.0
	add_child(rig)
	rig.rotation.y = 0
	rig.yaw = CraneRig.toward(drop - position)
	rig.pose()
	var body := StaticBody3D.new()
	for b in [[Vector3(0, CraneRig.HIGH * .5, 0), Vector3(2.0, CraneRig.HIGH, 2.0)], [Vector3(0, 1.3, -1.35), Vector3(1.3, 2.4, .7)]]:
		var c := CollisionShape3D.new()
		c.shape = BoxShape3D.new()
		c.shape.size = b[1]
		c.position = b[0]
		body.add_child(c)
	add_child(body)
	for x in range(floori((position.x - REACH) / CityStream.PATCH), floori((position.x + REACH) / CityStream.PATCH) + 1):
		for z in range(floori((position.z - REACH) / CityStream.PATCH), floori((position.z + REACH) / CityStream.PATCH) + 1):
			_keys.append(CityStream.patch_key((x + .5) * CityStream.PATCH, (z + .5) * CityStream.PATCH))


# ---- save ------------------------------------------------------------------------------------------
func store() -> Dictionary:
	return {"link": [drop.x, drop.y, drop.z] if linked else [], "seen": seen, "own": own, "free": free, "had": had, "due": due + t, "picks": picks, "lifted": lifted}


func restore(d: Dictionary) -> void:
	if d.get("link", []).size() == 3:
		drop = Vector3(d.link[0], d.link[1], d.link[2])
		linked = true
	seen = d.get("seen", false)
	own = d.get("own", false)
	free = d.get("free", false) or own
	had = maxf(0, d.get("had", 0.0))
	due = maxf(0, d.get("due", 0.0))
	picks = int(d.get("picks", 0))
	lifted = maxf(0, d.get("lifted", 0.0))
	rig.lamp("on" if own else "ready" if free else "off")


# ---- what is around it --------------------------------------------------------------------------------
## Its chunks are loaded.
func here() -> bool:
	for k in _keys:
		var c: CityStream.Chunk = world.stream._chunks.get(Vector2i(k.x, k.y))
		if not c or c.near != 2:
			return false
	return true


## Notes where the pieces of one patch lie. That never changes, except for those that are moved.
func _index(k: int) -> void:
	var s := world.stream
	var key := _keys[k]
	var c := s.chunk_at((key.x + .5) * CityStream.CHUNK, (key.y + .5) * CityStream.CHUNK)
	var form := s.form(c, key.z)
	var buffer: PackedFloat32Array = form.buffer
	var place := CityStream._place(c, key.z)
	var mid := Vector2(position.x, position.z)
	for i: int in form.n:
		var at := place * Vector3(buffer[i * 16 + 3], 0, buffer[i * 16 + 11]) + CityStream._corner(c.at)
		var p := Vector2(at.x, at.z)
		var d := p.distance_squared_to(mid)
		if d > REACH * REACH:
			continue
		var n := k << 10 | i
		if d < FOOT * FOOT:
			_at_foot.append(n)
		if d > INNER * INNER:
			var cell := Vector2i((p / CELL).floor())
			if _cells.has(cell):
				_cells[cell].append(n)
			else:
				_cells[cell] = PackedInt32Array([n])


## Where a piece lies now, or INF when it is gone.
func place_of(n: int) -> Vector3:
	var key := _keys[n >> 10]
	var i := n & 1023
	var s := world.stream
	var c: CityStream.Chunk = s._chunks[Vector2i(key.x, key.y)]
	if c.gone[key.z][i >> 3] >> (i & 7) & 1:
		return Vector3.INF
	if c.state and c.state.moved.has(key.z << 10 | i):
		var m: PackedFloat32Array = c.state.moved[key.z << 10 | i]
		return Vector3(m[3], m[7], m[11]) + CityStream._corner(c.at)
	var b: PackedFloat32Array = s.form(c, key.z).buffer
	return CityStream._place(c, key.z) * Vector3(b[i * 16 + 3], 0, b[i * 16 + 11]) + CityStream._corner(c.at)


func _tier(n: int) -> int:
	var key := _keys[n >> 10]
	var s := world.stream
	return s.types[s.form(s._chunks[Vector2i(key.x, key.y)], key.z).types[n & 1023]][1]


## Units of trash at its foot.
func _buried() -> float:
	var sum := 0.0
	for n in _at_foot:
		var at := place_of(n)
		if at.is_finite() and Vector2(at.x - position.x, at.z - position.z).length() < FOOT:
			sum += Data.TIER_UNITS[_tier(n) - 1]
	return sum


## May it take trash from this patch? Not from a heart that the players are about to finish.
func _allowed(k: int) -> bool:
	var key := _keys[k]
	var c: CityStream.Chunk = world.stream._chunks[Vector2i(key.x, key.y)]
	var z := c.zone[key.z]
	if z != CityStream.NONE and world.def.zones[z].id in world.lessons.logbook.get("manual", []):
		return false
	return c.heart[key.z] == 0 or z == CityStream.NONE or world.trash.zone_progress(z) < LEAVE


## The pieces for one grab: the nearest one to the next place on its round, and what lies beside it.
func choose() -> PackedInt32Array:
	var out := PackedInt32Array()
	var mid := Vector2(position.x, position.z)
	var turn := picks * TURN + CraneRig.toward(drop - position)
	var want := mid + Vector2.from_angle(turn) * lerpf(INNER + 2.0, REACH - 2.0, sqrt(fposmod(picks * .618, 1.0)))
	var open := []
	for k in _keys.size():
		open.append(_allowed(k))
	var from := Vector2i((want / CELL).floor())
	var best := Vector3.INF
	var least := INF
	for ring in ceili(REACH * 2 / CELL) + 1:
		if least < (ring - 1) * CELL:
			break
		for x in range(-ring, ring + 1):
			for z in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring:
					continue
				for e in _there(from + Vector2i(x, z), open):
					var d := Vector2(e[1].x, e[1].z).distance_to(want)
					if d < least:
						var low: Vector3 = e[1] + Vector3.UP * 1.6
						var high := Vector3(low.x, position.y + CraneRig.HIGH - CraneRig.REST, low.z)
						if low.y >= high.y or not _clearance.clear_path(world, high, low, .7):
							continue
						least = d
						best = e[1]
	if not best.is_finite():
		return out
	var near := []
	var cell := Vector2i((Vector2(best.x, best.z) / CELL).floor())
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			for e in _there(cell + Vector2i(x, z), open):
				var d := Vector2(e[1].x - best.x, e[1].z - best.z).length()
				if d < CLAW:
					near.append([d, e[0]])
	near.sort()
	var units := 0.0
	for e in near:
		out.append(e[1])
		units += Data.TIER_UNITS[_tier(e[1]) - 1]
		if units >= GRAB:
			break
	return out


## [[piece, place], ...] of a cell. Forgets those that are gone.
func _there(cell: Vector2i, open: Array) -> Array:
	var out := []
	if not _cells.has(cell):
		return out
	var kept := PackedInt32Array()
	for n: int in _cells[cell]:
		var at := place_of(n)
		if not at.is_finite():
			continue
		kept.append(n)
		var d := Vector2(at.x - position.x, at.z - position.z).length()
		if open[n >> 10] and d > INNER and d < REACH and not world.metro.busy_piece(_keys[n >> 10], n & 1023):
			out.append([n, at])
	if kept.is_empty():
		_cells.erase(cell)
	else:
		_cells[cell] = kept
	return out


# ---- its pile --------------------------------------------------------------------------------------------
func pile() -> float:
	var b := world.bundles.closest(drop, ScrapBundles.JOIN)
	return b.total if b else 0.0


## The same, with what it will have brought by the time somebody comes back.
func expected() -> float:
	return minf(MOST, pile() + (0.0 if empty else floorf(due / CYCLE) * lifted / maxf(1, picks)))


func state() -> int:
	if not seen:
		return HIDDEN
	if not free:
		return BURIED
	if not own:
		return READY
	return DONE if empty else FULL if expected() >= MOST else WORKS


## Seconds until the claw takes the next load.
func wait() -> float:
	return PARTS[2] - t if t < PARTS[2] else CYCLE - t + PARTS[2]


func _put_down() -> void:
	for m in 5:
		if load_[m] > 0:
			world.bundles.pile_at(drop).collect(m, load_[m])
			lifted += load_[m]
	load_.fill(0)


## Takes the pieces out of the city into the claw.
func _take(ids: PackedInt32Array) -> Array:
	var shown := []
	for n in ids:
		if not place_of(n).is_finite() or world.lessons.manual(place_of(n)):      # somebody was faster
			continue
		var key := _keys[n >> 10]
		var s := world.stream
		var c: CityStream.Chunk = s._chunks[Vector2i(key.x, key.y)]
		var f := s.form(c, key.z)
		var i := (n & 1023) * 16
		if shown.size() < 5:
			shown.append([s.types[f.types[n & 1023]][3], Vector3(f.buffer[i], f.buffer[i + 4], f.buffer[i + 8]).length()])
		var units := world.metro.lift(c, key.z, n & 1023)
		for m in 5:
			load_[m] += units[m]
	picks += 1
	return shown


# ---- working -----------------------------------------------------------------------------------------------
## Price of the power for a player who has this many cranes.
func price() -> float:
	return all.price()


func trial(p: Player) -> void:
	if own or not free or picks or not here() or _next < _keys.size() or position.distance_to(p.position) >= BESIDE:
		return
	var ids := choose()
	if ids.is_empty():
		p.denied.emit("No reachable scrap")
		return
	_take(ids)
	_put_down()
	world.fx.ring(drop, 2.5)
	p.told.emit("Trial grab • Collect the pile or power the crane", "crane")


func link(p: Player) -> void:
	var truck := world.truck
	var offset := truck.position - position
	offset.y = 0
	if not own or not truck.own or not truck.riders.is_empty() or offset.length() > 12 or offset.length() < 5 or position.distance_to(p.position) >= BESIDE:
		return
	var point := position + offset.normalized() * 8
	point.y = world.stream.ground(point.x, point.z)
	if point.distance_to(truck.position) >= 6 or world.is_water(point.x, point.z) or pile() > .01 or (t >= PARTS[3] and t < PARTS[6]):
		p.denied.emit("Empty the pile and set the drop while the claw swings out")
		return
	drop = point
	linked = true
	world.fx.ring(drop, 3)
	world.lessons.linked(self)


func power(p: Player) -> void:
	if own:
		return
	if Game.uses_repair_money(price()):
		p.denied.emit(Game.RESERVED + ". Unpin Fleet first.")
		return
	if Game.watts < price():
		p.denied.emit("The crane needs %s W" % Game.fmt(price()))
		return
	Game.add_watts(-price())
	own = true
	t = 0.0
	due = 0.0
	rig.lamp("on")
	Sfx.play("truck_start", -2, .8)
	world.fx._fire("spark", to_global(Vector3(0, 1.6, -1.9)), 2.0)
	world.fx.ring(position, 5.0, .8, Color(1, .75, .3, .8))
	p.cam.kick(.08)
	powered.emit()


func _process(dt: float) -> void:
	if world.player == null or not world.trash.ready_:
		return
	var p := world.nearest(position)
	var far := Vector2(p.position.x - position.x, p.position.z - position.z).length()
	if own and world.lessons.manual(position):
		return
	if not here():
		if own and expected() < MOST:
			due += dt
		if t > 0 and own:      # what the claw holds counts as delivered
			_put_down()
			rig.carry([])
			due += t
			t = 0.0
		return
	if _next < _keys.size():
		_index(_next)
		_next += 1
		if _next == _keys.size():
			position.y = world.stream.ground(position.x, position.z)
			if had <= 0:
				had = maxf(.01, _buried())
		return
	if not seen and far < FIND:
		seen = true
		found.emit()
	if not free:
		_look -= dt
		if far < 60 and _look <= 0:
			_look = .4
			_dig()
	elif own:
		var truck := world.truck
		if linked and truck.own and truck._tip < 0 and truck.position.distance_to(drop) < 6 and truck.room() > 0 and pile() > 0:
			truck.add(truck.routes.take(self, truck.room()))
		_work(dt)
	if own and far < 400:
		rig.tick(dt)


func _dig() -> void:
	dug = clampf((1.0 - _buried() / had) / FREE, 0, 1) if had >= GRAB else 1.0
	if dug < 1 or not seen:
		return
	free = true
	rig.lamp("ready")
	Sfx.play_at("rack_full", position + Vector3(0, 2, 0), 2)
	world.fx.ring(position, 5.0, .8, Color(1, .75, .3, .8))
	world.nearest(position).told.emit("The crane is free. Power it at its switch box", "watts")


func _work(dt: float) -> void:
	if due >= CYCLE:      # what it did while nobody was here, one grab for each frame
		due -= CYCLE
		var ids := choose() if pile() < MOST else PackedInt32Array()
		if ids.is_empty():
			due = 0.0
		else:
			_take(ids)
			_put_down()
		return
	if t == 0.0:
		_look -= dt
		if _look > 0:
			return
		if pile() >= MOST:
			_look = 1.0
			return
		_goal = choose()
		empty = _goal.is_empty()
		if empty:
			_look = 10.0
			return
		t = minf(due, PARTS[0] - .5)
		due = 0.0
		var at := place_of(_goal[0])
		_from = Vector2(rig.yaw, rig.out)
		_to = _aim(at)
		_down = position.y + CraneRig.HIGH - world.trash.floor_below(at.x, at.z, at.y + 1.0) - 1.6
		_creak()
	var was := t
	t += dt
	var k := func(part: int) -> float: return smoothstep(PARTS[part - 1] if part else 0.0, PARTS[part], t)
	if t < PARTS[3]:
		_swing(k.call(0))
		rig.low = lerpf(CraneRig.REST, _down, k.call(1) - k.call(3))
		rig.open = 1.0 - k.call(2)
		if was < PARTS[2] and t >= PARTS[2]:
			_grip()
	elif t < CYCLE:
		if was < PARTS[3]:
			_from = Vector2(rig.yaw, rig.out)
			_to = _aim(drop)
			_down = position.y + CraneRig.HIGH - world.trash.floor_below(drop.x, drop.z, drop.y + 3.0) - 5.5
			_creak()
		_swing(k.call(4))
		rig.low = lerpf(CraneRig.REST, _down, k.call(5) - k.call(7))
		rig.open = k.call(6)
		if was < PARTS[6] - .4 and t >= PARTS[6] - .4:
			_let_go()
	else:
		t = 0.0


func _aim(at: Vector3) -> Vector2:
	var d := at - position
	return Vector2(CraneRig.toward(d), clampf(Vector2(d.x, d.z).length(), INNER, REACH))


func _swing(k: float) -> void:
	rig.yaw = _from.x + angle_difference(_from.x, _to.x) * k
	rig.out = lerpf(_from.y, _to.y, k)


func _creak() -> void:
	Sfx.play_at("truck_tip", position + Vector3(0, 8, 0), -8, .75)


func _grip() -> void:
	var shown := _take(_goal)
	rig.carry(shown)
	var at := to_global(rig.claw_at()) - Vector3(0, 1.4, 0)
	world.fx.shatter(at, 1.3, "metal", 3, at + Vector3.UP)
	Sfx.play_at("haul_grab", at, 2, .8)


func _let_go() -> void:
	var at := to_global(rig.claw_at()) - Vector3(0, 1.6, 0)
	var most := 0
	for m in 5:
		if load_[m] > load_[most]:
			most = m
	for k in 7:
		var side := Vector3(randf_range(-1.1, 1.1), 0, randf_range(-1.1, 1.1))
		world.scrap.toss(at + side * .4, Vector3(drop.x, world.trash.floor_below(drop.x, drop.z, drop.y + 3.0) + .5, drop.z) + side, most if k < 4 else k % 5, false, 1.6)
	_put_down()
	rig.carry([])
	world.fx.shatter(Vector3(drop.x, at.y - 2.6, drop.z), 1.1, "metal", 3, at)
	Sfx.play_at("haul_drop", drop, 3, .85)
