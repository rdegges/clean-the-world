class_name LoadPile
extends Node3D
## The scrap HOD-7 carries, as real pieces. They fill the hopper and heap up above the rim, and jostle on the move.
## Child of the Hopper part. The spots come from the Load model, so any hopper shape works.

const COUNT := 84
const TOP := 6                      ## pieces that teeter on a full load
const HOP_TIME := .7
const PER := 44                     ## most pieces of one material

var _at := PackedVector3Array()     ## lowest first
var _rot := PackedVector3Array()
var _kind := PackedInt32Array()     ## material in each spot, -1 = empty
var _pop := PackedFloat32Array()    ## 0 = just landed .. 1 = settled
var _counts := PackedInt32Array([0, 0, 0, 0, 0])
var _mm: Array[MultiMesh] = []
var _piece := 1.0
var top := Vector3.ZERO             ## middle of the open end
var _sway := Vector2.ZERO
var _bounce := 0.0
var _hop := 1.0                     ## 0..1 through the hop, 1 = at rest
var teeter := 0.0                   ## 0..1, how much the top pieces rock with each step
var _t := 0.0


## ld: the Load part. It stays as filling below the loose pieces.
func setup(ld: Node3D) -> void:
	var mesh: Mesh = ld.mesh if ld is MeshInstance3D else Mats._find(ld)
	var bb := mesh.get_aabb()
	var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_piece = clampf(pow(bb.size.x * bb.size.y * bb.size.z / .056, .333), .9, 1.7) * 1.35
	var c := bb.get_center()
	top = ld.position + Vector3(c.x, bb.end.y, c.z)
	var spots := []
	for i in COUNT:
		var p := v[rng.randi() % v.size()]
		var hx := maxf(.02, bb.size.x * .5 - .13 * _piece)      # clear of the walls
		var hz := maxf(.02, bb.size.z * .5 - .13 * _piece)
		p.x = clampf(p.x, c.x - hx, c.x + hx)
		p.z = clampf(p.z, c.z - hz, c.z + hz)
		var k := float(i) / COUNT
		var edge := maxf(absf(p.x - c.x) / (bb.size.x * .5), absf(p.z - c.z) / (bb.size.z * .5))
		if k < .5:      # the hopper narrows towards the floor
			p.x = lerpf(c.x, p.x, .5 + k)
			p.z = lerpf(c.z, p.z, .5 + k)
		p.y = bb.position.y + maxf(.13 * _piece, bb.size.y * minf(1.0, .25 + k))
		if k > .55:      # above the rim: a mound, highest in the middle
			p.y = bb.end.y + (k - .55) * 1.15 * bb.size.y * maxf(.15, 1.0 - edge * .85)
		spots.append(ld.position + p)
	_at = PackedVector3Array(spots)
	for i in COUNT:
		_rot.append(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
		_kind.append(-1)
		_pop.append(1.0)
	var lamp := OmniLight3D.new()      # cargo lamp, so the load reads in the dark
	lamp.light_color = Color(1, .80, .56)
	lamp.light_energy = .55
	lamp.omni_range = 1.9 * _piece / 1.35 + bb.size.x * .5
	lamp.position = ld.position + Vector3(c.x, bb.end.y + .85 * _piece, c.z + bb.size.z * .12)
	lamp.light_specular = .1
	add_child(lamp)
	for m in 5:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Mats.mesh("res://assets/models/robots/scrap_%s.glb" % Data.MATERIALS[m])
		mm.instance_count = PER
		mm.visible_instance_count = 0
		for i in PER:
			mm.set_instance_custom_data(i, Color(.08, 0, 0, 0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Mats.surf("scrap", {"tex_scale": 2.5, "grime": .15})
		mi.custom_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mm.append(mm)


func gulp() -> void:
	_bounce = minf(1.0, _bounce + .22)


## Up and down twice, the second time lower.
func hop() -> void:
	_hop = 0.0


## fill 0..1, amounts: what is in the hopper, sway: how the robot lurches, m/s2 or so.
func update(dt: float, fill: float, amounts: PackedFloat32Array, sway: Vector2, step: float) -> void:
	_t += dt
	_bounce = move_toward(_bounce, 0, dt * 3)
	_hop = minf(1.0, _hop + dt / HOP_TIME)
	var hop_y := absf(sin(_hop * TAU)) * (1.0 - _hop) * .22 * _piece
	_sway = _sway.lerp(sway, 1.0 - exp(-7.0 * dt))
	var want := int(ceilf(fill * COUNT)) if fill > .004 else 0
	_counts.fill(0)
	var sum := 0.0
	for a in amounts:
		sum += a
	for i in COUNT:
		var m := _kind[i]
		if i < want and m < 0:
			var r := randf() * maxf(sum, .001)
			m = 0
			while m < 4 and r > amounts[m]:
				r -= amounts[m]
				m += 1
			for q in 5:   # a full material hands over to the next
				if _counts[m] < PER:
					break
				m = (m + 1) % 5
			_kind[i] = m
			_pop[i] = 0.0
		elif i >= want and m >= 0:
			_kind[i] = -1
			continue
		if m < 0:
			continue
		_pop[i] = minf(1.0, _pop[i] + dt * 4.0)
		var k := _pop[i]
		var up := float(i) / COUNT
		var loose := up * up * .09 * _piece                            # the top moves most
		var p := _at[i]
		p += Vector3(_sway.x * loose, absf(sin(step + i * 1.7)) * loose * .35 * minf(1.0, _sway.length() + .2), _sway.y * loose)
		p.y += (1.0 - k) * (1.0 - k) * .5 + _bounce * sin(_t * 40.0 + i) * .012
		p.y += hop_y * (.25 + .75 * up)
		var b := Basis.from_euler(_rot[i] + Vector3(_sway.y, 0, _sway.x) * up * .18 + Vector3.ONE * (1.0 - k) * 2.0)
		if teeter > 0 and i >= COUNT - TOP:
			var rock := sin(step + i * 2.4) * teeter
			b = Basis.from_euler(Vector3(rock * .30, 0, cos(step + i * 1.3) * teeter * .38)) * b
			p += Vector3(rock * .035, absf(rock) * .045, 0) * _piece
		_mm[m].set_instance_transform(_counts[m], Transform3D(b.scaled(Vector3.ONE * _piece * (.4 + .6 * k)), p))
		_counts[m] += 1
	for m in _mm.size():
		if _mm[m].visible_instance_count != _counts[m]:
			_mm[m].visible_instance_count = _counts[m]
