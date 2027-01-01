class_name CleanupShift
extends Node
## Field lessons share the shift, including both players. No trial changes a skill rank.

const LIMIT := 12
const ARC := 5.0
var world: MetroWorld
var logbook: Dictionary
var _next := 0.0
var _pieces := PackedInt32Array()
var _lane := Vector3.INF
var _end := Vector3.INF
var _left := 0.0
var _pickup := 0.0
var _drone: Node3D


func _ready() -> void:
	logbook = Game.city_state(world.key).get_or_add("lessons", {})
	_pieces.resize(32)


func manual(at: Vector3) -> bool:
	if not logbook.has("manual"):
		return false
	var z := world.zone_at(at.x, at.z)
	return z >= 0 and world.def.zones[z].id in logbook.manual


func toggle(zone: int) -> void:
	var zones: Array = logbook.get_or_add("manual", [])
	var id: String = world.def.zones[zone].id
	if id in zones:
		zones.erase(id)
	else:
		zones.append(id)
	Game.toast.emit(world.def.zones[zone].name + (" • Automatic breaking paused" if id in zones else " • Automatic breaking on"), "pad")


func precision(p: Player, at: Vector3) -> void:
	if logbook.get("precision", false):
		return
	logbook.precision = true
	var n := world.capsules.hint(at, 65)
	p.told.emit("Weak spot hit • %d nearby capsules" % n if n else "Weak spot hit • Look for the next glow", "scan")


func available() -> bool:
	return Game.rank("f_scoop") > 0 or logbook.get("swept", 0) < LIMIT


static func safe_piece(d: Dictionary) -> bool:
	return d.tier <= 2 and not d.has("volatile") and d.mix.get("glass", 0.0) <= 0


static func inside(offset: Vector3, forward: Vector3) -> bool:
	return offset.length_squared() <= ARC * ARC and offset.dot(forward) > .5 * offset.length()


func sweep(t: Truck, dt: float) -> void:
	_next -= dt
	if _next > 0 or not available() or t.room() < .01:
		return
	_next = .24
	var front := -t.basis.z
	var at := t.position + front * 2.5
	for angle in [-.85, -.42, 0, .42, .85]:
		var mark := at + front.rotated(Vector3.UP, angle) * 4.6
		world.fx.ring(mark, .55, .3, Color(.25, .95, 1, .8))
	var count := 0
	for i in world.metro.near(at, ARC):
		if not inside(world.metro.center(i) - at, front) or not safe_piece(Data.trash[world.metro.type[i]]):
			continue
		if world.metro.damage(i, world.metro.hp0[i] + 1, at, null, 0, Vector3.INF, "machine"):
			count += 1
			logbook.swept = int(logbook.get("swept", 0)) + 1
			if not available():
				Game.toast.emit("Trial complete • Side Scoops unlocks the Sweeper", "truck")
				break
			if count >= 3:
				break
	for slot in world.scrap.near_into(_pieces, at, ARC, 32):
		var i := _pieces[slot]
		if inside(world.scrap.p[i] - at, front):
			world.scrap.pull_to(i, t)


func can_mark(p: Player) -> bool:
	var t := world.truck
	return t.own and t.riders.is_empty() and t.gap(p.position) < 6 and (Game.stat.haulers > 0 or not logbook.get("lane", false))


func mark(p: Player, target: Vector3) -> void:
	if not can_mark(p):
		return
	_lane = world.truck.position
	_end = target
	_left = Rally.TIME
	_pickup = 0
	if not _drone:
		_drone = Mats.model("res://assets/models/robots/picker_0.glb")
		_drone.scale *= .55
		add_child(_drone)
	_drone.show()
	p.told.emit("20 s haul lane • Break scrap along the lights", "truck")


func _process(dt: float) -> void:
	if _left <= 0:
		return
	var t := world.truck
	_left -= dt
	if _left <= 0 or t.position.distance_to(_lane) > 3 or t.room() < .01:
		_left = 0
		_drone.hide()
		return
	var at := _lane.lerp(_end, pingpong((Rally.TIME - _left) * .25, 1.0))
	_drone.position = at + Vector3.UP * 2.5
	_pickup -= dt
	if _pickup > 0:
		return
	_pickup = .4
	for i in range(1, 7):
		world.fx.ring(_lane.lerp(_end, i / 6.0), .6, .55, Color(.35, 1, .65, .8))
	for slot in world.scrap.near_into(_pieces, at, 3.5, 12):
		world.scrap.pull_to(_pieces[slot], t)
		if not logbook.get("lane", false):
			logbook.lane = true
			Game.toast.emit("Haul lane working • Hauler Drones unlock repeat calls", "truck")


func linked(c: Crane) -> void:
	var sites: Array = logbook.get_or_add("links", [])
	if c.id in sites:
		return
	sites.append(c.id)
	if sites.size() == 2:
		if Game.record(world.key).capsules.size() >= world.def.zones.size() * Capsules.PER_ZONE:
			landmark()
		else:
			Game.toast.emit("Two cranes linked • Unearth a time capsule for 1 Core", "crane")
	else:
		Game.toast.emit("Truck linked • %d cranes" % sites.size(), "crane")


func landmark() -> void:
	if logbook.get("links", []).size() >= 2 and not logbook.get("landmark", false):
		logbook.landmark = true
		Game.add_cores(1)
		Game.toast.emit("City works • Time capsule recovered • +1 Core", "pad")
