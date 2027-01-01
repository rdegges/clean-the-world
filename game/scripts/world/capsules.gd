class_name Capsules
extends Node3D
## Time capsules: little canisters that people left inside the big piles, three per district. Dig one free and walk up to it, and it
## opens: a line from someone who lived here, and some Watts. They are not trash items, so they change nothing in saved layouts.
## The lines are "capsules" in CityDef.zones. Saved is which ones were opened: Game.record().capsules, as zone * PER_ZONE + number.
## A later shift hides again only those that nobody has opened yet.

signal opened(line: String, watts: float)

const PER_ZONE := 3
const REACH := 2.8                   ## the robot opens a free capsule from this close, m
const TALL := 4.0                    ## also when it stands on a wreck this high, m
const RISE := .9                     ## a capsule shows itself this long before it opens, s
const READ := 1.1                    ## the line comes this long after the lid starts to move, so the card does not hide it, s
const STAY := 6.0                    ## and stands open this long, s
const GLOW := Color(.50, .86, 1.0)
const LIFT := .3                     ## it is free once the pile is no higher than this above its foot, m

var world: CityWorld
var all: Array[TimeCapsule] = []     ## not opened yet: buried ones, and free ones that wait for the robot
var _open: Array[TimeCapsule] = []
var _t := 0.0
var _hints := {}                     ## capsule -> the light that the survey pulse put above it


class TimeCapsule extends Node3D:
	var id := 0
	var buried := true
	var floor_y := 0.0
	var age := 0.0                   ## since it came free, then since it opened
	var drop := 0.0
	var lid: Node3D
	var light: OmniLight3D


## Every capsule opened in a city so far, in the order they were found: [{"id", "zone", "line"}]. Needs no loaded world.
static func found(city: String) -> Array[Dictionary]:
	var zones := CityWorld.load_def(city).zones
	var out: Array[Dictionary] = []
	for id: int in Game.record(city).get("capsules", []):
		var z := id / PER_ZONE
		out.append({"id": id, "zone": z, "line": zones[z].capsules[id % PER_ZONE]})
	return out


## Call after TrashField.generate(). Places come from the city's seed and from the layout before anything was cleared,
## so they are the same after every load.
func place() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world.def.seed_ * 6151 + 3
	var tf := world.trash
	var hosts: Array[PackedInt32Array] = []      # packed scrap of each district
	for z in world.def.zones.size():
		hosts.append(PackedInt32Array())
	for i in tf.count:
		if tf.slab[i]:
			hosts[tf.zone[i]].append(i)
	var st := Game.record(world.key)
	var taken: Array[Vector2] = []
	for z in world.def.zones.size():
		for k in world.def.zones[z].get("capsules", []).size():
			var id: int = z * PER_ZONE + k
			var at := _hide_place(hosts[z], taken, rng)
			if at == Vector3.INF:
				push_warning("No pile for time capsule %d" % id)
				continue
			taken.append(Vector2(at.x, at.z))
			if not id in st.capsules:
				_make(id, at)
	_look(true)


## A spot well inside a tall pile, away from the others. INF when there is none.
func _hide_place(slabs: PackedInt32Array, taken: Array[Vector2], rng: RandomNumberGenerator) -> Vector3:
	var def := world.def
	for attempt in 400 if slabs.size() else 0:
		var p := world.trash.home[slabs[rng.randi() % slabs.size()]]
		var up := rng.randf_range(.25, .6)
		var top := 0.0
		for h in world.trash._heaps:
			if p.distance_to(Vector2(h.x, h.z)) < h.r * 1.3:
				top = maxf(top, world.heap_profile(p.x - h.x, p.y - h.z, h.r, h.sd) * h.h)
		if top < 2.8 or p.distance_to(Vector2(def.base.x, def.base.z)) < 11 or p.distance_to(Vector2(def.spawn.x, def.spawn.z)) < 9:
			continue
		if taken.any(func(o): return o.distance_to(p) < 9):
			continue
		if world._renewed.any(func(r): return r.body and Vector2(r.n.position.x, r.n.position.z).distance_to(p) < 2.2):
			continue      # a food cart will stand here one day
		return Vector3(p.x, world.height_at(p.x, p.y) + top * up, p.y)
	return Vector3.INF


func _make(id: int, at: Vector3) -> void:
	var c := TimeCapsule.new()
	c.id = id
	c.position = at
	c.rotation.y = fmod(id * 2.4, TAU)
	c.visible = false
	add_child(c)
	all.append(c)


func _haze() -> MeshInstance3D:
	var haze := MeshInstance3D.new()
	haze.mesh = QuadMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/bundle_glow.gdshader")
	mat.set_shader_parameter("hot", GLOW)
	haze.material_override = mat
	haze.custom_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 7, 4))
	haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return haze


## Out of the pile: it gets its model and its light only now.
func _free(c: TimeCapsule, quiet: bool) -> void:
	if _hints.has(c):
		_hints[c].queue_free()
		_hints.erase(c)
	c.buried = false
	c.visible = true
	c.age = RISE if quiet else 0.0
	c.drop = 0.0 if quiet else -3.2      # a little hop
	var model := Mats.model("res://assets/models/robots/time_capsule.glb", Mats.surf("bundle", {"tex_scale": 2.0, "grime": .1}))
	c.add_child(model)
	c.lid = model.find_child("Lid", true, false)
	c.add_child(_haze())
	c.light = OmniLight3D.new()
	c.light.position.y = .95
	c.light.light_color = GLOW
	c.light.omni_range = 4.5
	c.light.light_energy = .9
	c.light.distance_fade_enabled = true
	c.light.distance_fade_begin = 45
	c.add_child(c.light)
	if not quiet:
		Sfx.play_at("bundle", c.position, -2, 1.3)
		world.fx.ring(c.position, 1.6, .7, Color(GLOW, .6))


## The survey pulse shows the capsules around p for a while, also buried ones: a shaft of light on the pile above.
## Returns how many there are.
func hint(p: Vector3, r: float) -> int:
	var n := 0
	for c in all:
		if c.position.distance_to(p) > r:
			continue
		n += 1
		if not c.buried:      # it has its own light
			continue
		if _hints.has(c):
			_hints[c].queue_free()
		var haze := _haze()
		haze.position = Vector3(c.position.x, world.trash.floor_height(c.position.x, c.position.z), c.position.z)
		haze.scale = Vector3.ONE * .01
		add_child(haze)
		_hints[c] = haze
		var fade := haze.create_tween()
		fade.tween_property(haze, "scale", Vector3.ONE, .5)
		fade.tween_interval(Survey.SHOW - 1.0)
		fade.tween_property(haze, "scale", Vector3.ONE * .01, .5)
		fade.tween_callback(func():
			_hints.erase(c)
			haze.queue_free())
	return n


## Which ones came free, and what the free ones stand on.
func _look(quiet := false) -> void:
	var done: Array = Game.city_state(world.key).restored
	for c in all:
		if not c.buried:
			continue
		var top := world.trash.floor_height(c.position.x, c.position.z)
		var z := c.id / PER_ZONE
		if z < done.size() and done[z]:      # nobody has to dig in a restored district
			c.position.y = top
			_free(c, quiet)
		elif top < c.position.y + LIFT:
			_free(c, quiet)
	for c in all + _open:
		if not c.buried:
			c.floor_y = _ground(c)


## Things that lie higher than the capsule do not lift it.
func _ground(c: TimeCapsule) -> float:
	return world.trash._support(-1, c.position.x, c.position.z, .25, c.position.y + .5)


func _process(dt: float) -> void:
	if world.player == null or not world.trash.ready_:
		return
	_t -= dt
	if _t <= 0:
		_t = .2
		_look()
	for c: TimeCapsule in all.duplicate():
		if c.buried:
			continue
		_settle(c, dt)
		c.age += dt
		if c.age < RISE:
			continue
		for p: Player in world.players:
			var d := c.position - p.position
			if not p.locked() and Vector2(d.x, d.z).length() < REACH and absf(d.y) < TALL:
				_unlock(c)
				break
	for c: TimeCapsule in _open.duplicate():
		_settle(c, dt)
		if c.age < READ and c.age + dt >= READ:
			_read(c)
		c.age += dt
		c.lid.rotation.x = 1.9 * ease(minf(c.age / .7, 1), -2.2)
		c.light.light_energy = lerpf(.9, 1.3, smoothstep(0, .7, c.age)) * smoothstep(STAY, STAY - 1.0, c.age)
		c.scale = Vector3.ONE * maxf(.01, smoothstep(STAY, STAY - .5, c.age))
		if c.age >= STAY:
			world.fx.life(c.position + Vector3(0, .4, 0))
			_open.erase(c)
			c.queue_free()


## Falls when the pile below it goes, and rises when something slides under it.
func _settle(c: TimeCapsule, dt: float) -> void:
	c.drop += 14.0 * dt
	c.position.y -= c.drop * dt
	if c.position.y <= c.floor_y:
		c.position.y = minf(c.floor_y, c.position.y + (4.0 + c.drop) * dt)
		c.drop = 0


func _unlock(c: TimeCapsule) -> void:
	all.erase(c)
	_open.append(c)
	c.age = 0
	Sfx.play("memory_found", -6)
	world.fx.life(c.position + Vector3(0, .8, 0))


## Counts as found only now, together with its line, so that leaving in between loses neither.
func _read(c: TimeCapsule) -> void:
	Game.record(world.key).capsules.append(c.id)
	Game.diary.event("discovery", "capsule/%d" % c.id)
	if world.lessons:
		world.lessons.landmark()
	var w := Game.power_cell(5)
	Game.add_watts(w)
	opened.emit(world.def.zones[c.id / PER_ZONE].capsules[c.id % PER_ZONE], w)
