class_name Shards
extends Node3D
## Breaks trash into pieces of itself. Each trash model is cut into shards once, when the city loads.
## The shader moves them: they burst, tumble, land, and then either fly into the hopper or crumble.
## One draw call per broken object, no work per shard on the CPU. Only for show: ScrapSim holds the real units.

const POOL := 36
const LIFE := 3.2                    ## seconds until shards that nobody picks up have crumbled
const SUCK_AT := .42                 ## when the hopper starts to pull
const SUCK := 1.15                   ## until the last shard is in

var world: CityWorld
var _meshes := {}
var _live: Array[Dictionary] = []
var _pool: Array[MeshInstance3D] = []


func _ready() -> void:
	for i in POOL:
		var m := MeshInstance3D.new()
		m.material_override = Mats.surf("shard", {"tex_scale": 1.7, "grime": .7})
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.extra_cull_margin = 9
		m.visible = false
		add_child(m)
		_pool.append(m)


## Cuts the model of trash type t. Call it while loading.
func prepare(t: int) -> void:
	if not _meshes.has(t):
		_meshes[t] = _cut(Mats.mesh(Data.model_path(t)), 5 + int(Data.trash[t].tier) * 4 + (7 if Data.trash[t].has("slab") else 0), t)


## x: transform of the object. push: direction and strength of the blow. part: share of the shards that come off.
## who: something with collect_point(), or null when nobody picks the shards up.
func burst(t: int, x: Transform3D, push: Vector3, tint: Vector2, who: Object = null, part := 1.0) -> void:
	prepare(t)
	var m: MeshInstance3D
	if _pool.is_empty():
		var old: Dictionary = _live.pop_front()
		m = old.m
	else:
		m = _pool.pop_back()
	m.mesh = _meshes[t]
	m.global_transform = x
	m.visible = true
	var size := x.basis.get_scale().x
	var c: Vector3 = x * (_meshes[t] as Mesh).get_aabb().get_center()
	m.set_instance_shader_parameter("age", 0.0)
	m.set_instance_shader_parameter("push", push)
	m.set_instance_shader_parameter("mid", c)
	var fl := world.trash.floor_height(c.x, c.z)
	if Data.trash[t].has("slab"):      # they roll off the face of the pile
		for o in [Vector2(1.8, 0), Vector2(-1.8, 0), Vector2(0, 1.8), Vector2(0, -1.8)]:
			fl = minf(fl, world.trash.floor_height(c.x + o.x, c.z + o.y))
	m.set_instance_shader_parameter("ground_y", fl)
	m.set_instance_shader_parameter("part", Vector3(part, randf(), size))
	m.set_instance_shader_parameter("tone", tint)
	m.set_instance_shader_parameter("suck", Vector4(0, 0, 0, SUCK_AT if who else -1.0))
	_live.append({"m": m, "age": 0.0, "who": who, "end": SUCK_AT + SUCK if who else LIFE})


func _process(dt: float) -> void:
	for i in range(_live.size() - 1, -1, -1):
		var s := _live[i]
		s.age += dt
		if s.age > s.end:
			s.m.visible = false
			_pool.append(s.m)
			_live.remove_at(i)
			continue
		s.m.set_instance_shader_parameter("age", s.age)
		if s.who and is_instance_valid(s.who):
			var p: Vector3 = s.who.collect_point()
			s.m.set_instance_shader_parameter("suck", Vector4(p.x, p.y, p.z, SUCK_AT))


## Splits large triangles, then gives every triangle to the nearest of n random points.
static func _cut(src: Mesh, n: int, sd: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 31 + 7
	var bb := src.get_aabb()
	var most := maxf(bb.size.x, maxf(bb.size.y, bb.size.z)) * .34
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var U := PackedVector2Array()
	for q in src.get_surface_count():
		var a := src.surface_get_arrays(q)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var nn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var cc: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var uu: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] else PackedInt32Array(range(v.size()))
		var todo := []
		for k in range(0, ix.size(), 3):
			todo.append([[v[ix[k]], nn[ix[k]], cc[ix[k]]], [v[ix[k + 1]], nn[ix[k + 1]], cc[ix[k + 1]]], [v[ix[k + 2]], nn[ix[k + 2]], cc[ix[k + 2]]], uu[ix[k]], 0])
		while not todo.is_empty():
			var t: Array = todo.pop_back()
			var far := 0
			var d := 0.0
			for e in 3:
				var l: float = t[e][0].distance_to(t[(e + 1) % 3][0])
				if l > d:
					d = l
					far = e
			if d > most and t[4] < 4:   # halve the longest edge
				var p: Array = t[far]
				var r: Array = t[(far + 1) % 3]
				var o: Array = t[(far + 2) % 3]
				var mid := [p[0].lerp(r[0], rng.randf_range(.38, .62)), (p[1] + r[1]).normalized(), p[2].lerp(r[2], .5)]
				todo.append([p, mid, o, t[3], t[4] + 1])
				todo.append([mid, r, o, t[3], t[4] + 1])
				continue
			for e in 3:
				V.append(t[e][0])
				N.append(t[e][1])
				C.append(t[e][2])
				U.append(t[3])
	var seeds := PackedVector3Array()
	for i in n:
		seeds.append(V[(rng.randi() % (V.size() / 3)) * 3])
	var own := PackedInt32Array()
	var sum := PackedVector3Array()
	var cnt := PackedInt32Array()
	sum.resize(n)
	cnt.resize(n)
	for k in range(0, V.size(), 3):
		var m := (V[k] + V[k + 1] + V[k + 2]) / 3.0
		var best := 0
		var bd := INF
		for i in n:
			var l := m.distance_squared_to(seeds[i])
			if l < bd:
				bd = l
				best = i
		own.append(best)
		sum[best] += m
		cnt[best] += 1
	var X := PackedFloat32Array()
	for k in own.size():
		var i := own[k]
		var c := sum[i] / cnt[i]
		var h := fmod((i + 1) * .61803, 1.0)
		for e in 3:
			X.append_array([c.x, c.y, c.z, h])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = V
	out[Mesh.ARRAY_NORMAL] = N
	out[Mesh.ARRAY_COLOR] = C
	out[Mesh.ARRAY_TEX_UV] = U
	out[Mesh.ARRAY_CUSTOM0] = X
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return am
