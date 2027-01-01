class_name ScrapBundles
extends Node3D
## Scrap that nobody could carry. Loose pieces that lie still pull together into a glowing bundle,
## which waits until the robot or a picker bot takes it, also after saving. Taking only a part is fine.

const JOIN := 3.2                    ## pieces this close go to the same bundle, m
const WAIT := 2.6                    ## how long a piece lies loose before it joins, s
const WAIT_FULL := .7                ## the same when the player's hopper is full
const MOST := 140                    ## more than this many, and scrap joins the nearest bundle
const WAIT_HOME := .4                ## and in a district that was just restored, see Harvest
const LIGHTS := 6
const SPARES_PER_MODEL := 16         ## covers a nearby pile collapse without instantiating models

var world: CityWorld
var all: Array[Bundle] = []
var _lights: Array[OmniLight3D] = []
var _nearest: Array[Bundle] = []
var _spares := [[], [], []]
var visual_allocations := 0
var _t := 0.0
var _light_t := 0.0
var _glow_mesh: QuadMesh
var _glow_mat: ShaderMaterial


class Bundle extends Node3D:
	var units := PackedFloat32Array([0, 0, 0, 0, 0])
	var total := 0.0
	var pop := 1.0
	var drop := 0.0
	var size_ := .4
	var body: Node3D
	var glow: MeshInstance3D
	var kind := 0

	func collect_point() -> Vector3:
		return global_position + Vector3(0, .25 * size_, 0)

	func collect(m: int, u: float) -> bool:
		if is_queued_for_deletion():
			return false
		units[m] += u
		total += u
		pop = 0.0
		return true


func _ready() -> void:
	_glow_mesh = QuadMesh.new()
	_glow_mesh.size = Vector2(1, 1)
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = load("res://shaders/bundle_glow.gdshader")
	_nearest.resize(LIGHTS)
	# Keep spare models in the scene tree so the city owns their lifetime.
	for kind in _spares.size():
		for i in SPARES_PER_MODEL:
			var model := _model(kind)
			model.hide()
			add_child(model)
			_spares[kind].append(model)
	for i in LIGHTS:
		var l := OmniLight3D.new()
		l.light_color = Color(1, .60, .22)
		l.omni_range = 4.2
		l.light_energy = 0
		l.light_volumetric_fog_energy = .6
		add_child(l)
		_lights.append(l)


func closest(at: Vector3, most: float) -> Bundle:
	var best: Bundle = null
	for b in all:
		var d := b.position.distance_to(at)
		if d < most:
			most = d
			best = b
	return best


func _model(kind: int) -> Node3D:
	visual_allocations += 1
	var model := Node3D.new()
	model.add_child(Mats.model("res://assets/models/robots/bundle_%d.glb" % kind, Mats.surf("bundle", {"tex_scale": 2.0, "grime": .1})))
	var glow := MeshInstance3D.new()
	glow.name = "Glow"
	glow.mesh = _glow_mesh
	glow.material_override = _glow_mat
	glow.custom_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 7, 4))
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(glow)
	return model


func _make(at: Vector3) -> Bundle:
	# Bots and scrap in flight reference the pickup, so recycle only its graphics.
	var b := Bundle.new()
	b.position = Vector3(at.x, world.trash.support(at), at.z)
	b.rotation.y = randf() * TAU
	b.kind = randi() % 3
	var pool: Array = _spares[b.kind]
	if pool.is_empty():
		b.body = _model(b.kind)
		b.add_child(b.body)
	else:
		b.body = pool.pop_back()
		b.body.reparent(b, false)
		b.body.show()
	b.glow = b.body.get_node("Glow")
	b.glow.set_instance_shader_parameter("phase", randf())
	b.scale = Vector3.ONE * .01
	add_child(b)
	all.append(b)
	return b


## The bundle for scrap at this place, a new one if there is none near.
func _for(at: Vector3) -> Bundle:
	var b := closest(at, JOIN)
	if b == null and all.size() >= MOST:
		b = closest(at, INF)
	return b if b else _make(at)


## Adds scrap at once, without pieces flying.
func add(at: Vector3, m: int, u: float) -> Bundle:
	var b := _for(at)
	b.collect(m, u)
	return b


## The bundle at one certain place, even if there are too many already.
func pile_at(at: Vector3) -> Bundle:
	var b := closest(at, JOIN)
	return b if b else _make(at)


## Hand scrap to who, piece by piece. room: how much who can still take.
func give(b: Bundle, who: Object, room: float, cannon := false) -> void:
	var s := world.scrap
	if room <= .01 or b.total <= .01 or s.is_full():
		return
	var u := minf(room, maxf(1.0, b.total * .12))
	var roll := randf() * b.total
	var m := 0
	for k in 5:
		m = k if b.units[k] > 0 else m
		roll -= b.units[k]
		if roll <= 0 and b.units[k] > 0:
			break
	u = minf(u, b.units[m])
	var i := s.spawn(b.collect_point() + Vector3(randf_range(-.2, .2), .2, randf_range(-.2, .2)) * b.size_, Vector3(randf_range(-1, 1), 3.0, randf_range(-1, 1)), m, u)
	if i < 0:
		return
	s.pull_to(i, who, cannon)
	b.units[m] -= u
	b.total -= u
	if b.total <= .01:
		recycle(take(b), b.kind)


## Ends a bundle and returns its graphics, which stay where they are. Hand them back with recycle().
func take(b: Bundle) -> Node3D:
	all.erase(b)
	b.body.reparent(self)
	b.queue_free()
	return b.body


func recycle(body: Node3D, kind: int) -> void:
	body.hide()
	body.reparent(self, false)
	body.transform = Transform3D.IDENTITY
	_spares[kind].append(body)


func _gather() -> void:
	var s := world.scrap
	var made := 0
	for i in s.MAX:
		if s.state[i] != 2 or s.claimed[i]:
			continue
		if s.rest[i] < WAIT and not (s.rest[i] >= WAIT_HOME and world.harvest.due_at(s.p[i])):
			if s.rest[i] < WAIT_FULL:
				continue
			var by := world.nearest(s.p[i])
			if by.carried < by.capacity() or s.p[i].distance_to(by.position) >= 14:
				continue
		if closest(s.p[i], JOIN) == null:
			made += 1
			if made > 4:       # spread the work after a big collapse
				continue
		s.pull_to(i, _for(s.p[i]))
	if made:
		for p in world.players:
			var b := closest(p.position, INF)
			if p.position.distance_to(b.position) < 16:
				Sfx.play_at("bundle", b.position, -6)
				break


func _process(dt: float) -> void:
	var p: Player = world.player
	if p == null or world.trash == null or not world.trash.ready_:
		return
	_t -= dt
	if _t <= 0:
		_t = .25
		_gather()
	for b in all:
		var y := world.trash.support(b.position)
		if b.position.y > y + .02:      # the pile below it went away
			b.drop += 14.0 * dt
			b.position.y = maxf(y, b.position.y - b.drop * dt)
		else:
			b.position.y = lerpf(b.position.y, y, 1.0 - exp(-8.0 * dt))
			b.drop = 0
		var want := clampf(.42 + pow(b.total, .36) * .24, .5, 2.4)
		b.size_ = lerpf(b.size_, want, 1.0 - exp(-7.0 * dt))
		b.pop = minf(1.0, b.pop + dt * 3.0)
		b.scale = Vector3.ONE * b.size_ * (1.0 + sin(b.pop * PI) * .10)
	_light_t -= dt
	if _light_t <= 0:
		_light_t = .4
		# Only six bundles can own lights. Keep the closest prefix in place.
		_nearest.fill(null)
		for b in all:
			var distance := b.position.distance_squared_to(world.nearest(b.position).position)
			if distance >= 45.0 * 45.0:
				continue
			var slot := LIGHTS
			while slot > 0 and (_nearest[slot - 1] == null or _nearest[slot - 1].position.distance_squared_to(world.nearest(_nearest[slot - 1].position).position) > distance):
				if slot < LIGHTS:
					_nearest[slot] = _nearest[slot - 1]
				slot -= 1
			if slot < LIGHTS:
				_nearest[slot] = b
		for k in LIGHTS:
			var l := _lights[k]
			if _nearest[k]:
				l.position = _nearest[k].position + Vector3(0, .5 * _nearest[k].size_ + .25, 0)
				l.set_meta("e", .45 + .38 * _nearest[k].size_)
			else:
				l.set_meta("e", 0.0)
	var now := Time.get_ticks_msec() / 1000.0
	for k in LIGHTS:
		_lights[k].light_energy = lerpf(_lights[k].light_energy, _lights[k].get_meta("e", 0.0) * (1.0 + .18 * sin(now * 2.2 + k)), 1.0 - exp(-5.0 * dt))


# ---- persistence ------------------------------------------------------------------------------
## Loose pieces are saved as bundles too, and so is what somebody carries, as [where, units]. So no scrap is lost.
func store(carried := []) -> void:
	var out := []
	for b in all:
		out.append([snappedf(b.position.x, .01), snappedf(b.position.z, .01)] + Array(b.units) + [snappedf(b.position.y, .01)])
	var s := world.scrap
	for i in s.MAX:
		if s.state[i] == 0 or s.state[i] == 4:
			continue
		_saved_at(out, s.p[i])[2 + s.mat[i]] += s.units[i]
	for c in carried:
		for m in 5:
			if c[1][m] > 0:
				_saved_at(out, c[0])[2 + m] += c[1][m]
	# Keep material rows compatible with old saves and cargo totals.
	var city := Game.city_state(world.key)
	var heights := []
	for row in out:
		heights.append(row.pop_back())
	city.bundle_heights = heights
	city.bundles = out


## The saved bundle for scrap at this place, a new one if there is none near.
func _saved_at(out: Array, at: Vector3) -> Array:
	for o in out:
		if absf(o[7] - at.y) < JOIN and Vector2(o[0] - at.x, o[1] - at.z).length() < JOIN:
			return o
	out.append([snappedf(at.x, .01), snappedf(at.z, .01), 0.0, 0.0, 0.0, 0.0, 0.0, snappedf(at.y, .01)])
	return out[-1]


func restore() -> void:
	var city := Game.city_state(world.key)
	var rows: Array = city.get("bundles", [])
	var heights: Array = city.get("bundle_heights", [])
	for i in rows.size():
		var o: Array = rows[i]
		var y: float = heights[i] if heights.size() == rows.size() else world.trash.floor_height(o[0], o[1])
		var b := _make(world.beside_yard(Vector3(o[0], y, o[1])))
		for m in 5:
			b.collect(m, float(o[2 + m]))
