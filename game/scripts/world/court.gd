class_name Court
extends Node3D
## What makes the base a place and not a row of machines: the painted court inside the bend of the belt, a cabin, floodlights on masts
## with strings of lamps between them, stacks of bales, and a fence behind the Reclaimer. Only for show, but the solid things have walls.
## It lies in the space of CityWorld.yard, see Yard. All of it but the bales is one mesh.

const MASTS: Array[Vector3] = [Vector3(-4.8, 0, -6.9), Vector3(-4.8, 0, 8.6), Vector3(13.7, 0, -3.4), Vector3(13.7, 0, 10.8)]
const HIGH := 6.4                    ## of a mast
const ROPES := [[0, 1], [1, 3], [3, 2]]      ## strings of lamps, from mast to mast
const FENCES := [[Vector2(-4.0, 10.9), Vector2(1.6, 10.9)], [Vector2(14.0, 3.6), Vector2(14.0, 10.2)]]
const PANEL := 1.9                   ## longest part of a fence between two posts
const BALES := Vector3(12.5, 0, 3.9) ## middle of the stack
const STEEL := Color("6a6f70")
const DARK := Color("33383a")
const PAINT := Color("c9a227")
const HULL := Color("2f5a5c")
const WARM := Color("ffc27a")

var world: CityWorld
var _st := SurfaceTool.new()


func _ready() -> void:
	transform = world.yard
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_paint()
	for i in MASTS.size():
		_mast(MASTS[i], i >= 1 and i <= 2)
	for r in ROPES:
		_rope(MASTS[r[0]], MASTS[r[1]])
	_cabin()
	for f in FENCES:
		_fence(f[0], f[1])
	_st.index()
	var n := MeshInstance3D.new()
	n.mesh = _st.commit()
	n.material_override = Mats.surf()
	add_child(n)
	_st = null
	_bales()


## Height of the ground at a place in the yard.
func _ground(x: float, z: float) -> float:
	var spot := to_global(Vector3(x, 0, z))
	return world.height_at(spot.x, spot.z) - position.y


## A post from below the ground to this height above it.
func _post(x: float, z: float, high: float, wide: float, color := STEEL) -> void:
	_box(Vector3(x, _ground(x, z) + (high - .3) * .5, z), Vector3(wide, high + .3, wide), color)


func _box(center: Vector3, size: Vector3, color: Color, layer := 2, code := .15, at := Transform3D()) -> void:
	Mats.box(_st, center, size, color, layer, code, at)


## Lines on the concrete: around the court, and hatching where nobody should park, in front of the cabin.
func _paint() -> void:
	var line := func(a: Vector2, b: Vector2, wide := .12):
		var from := to_global(Vector3(a.x, 0, a.y))
		var to := to_global(Vector3(b.x, 0, b.y))
		world.strip(Vector2(from.x, from.z), Vector2(to.x, to.z), wide, PAINT)
	var court := Rect2(5.1, -7.6, 8.4, 8.9)
	line.call(court.position, Vector2(court.end.x, court.position.y))
	line.call(Vector2(court.position.x, court.end.y), court.end)
	line.call(court.position, Vector2(court.position.x, court.end.y))
	line.call(Vector2(court.end.x, court.position.y), court.end)
	line.call(Vector2(-4.9, -5.8), Vector2(-4.9, 7.6))
	for k in 7:
		var z := Yard.CABIN.position.y + .5 + k * .72
		line.call(Vector2(Yard.CABIN.position.x - .75, z + .4), Vector2(Yard.CABIN.position.x - .1, z - .25))


## A mast with a floodlight that looks into the middle of the base. Two of the four really light it.
func _mast(at: Vector3, lit: bool) -> void:
	var y := _ground(at.x, at.z)
	_post(at.x, at.z, HIGH, .16)
	_box(Vector3(at.x, y + .25, at.z), Vector3(.62, .7, .62), Color("77736a"), 5)
	_box(Vector3(at.x, y + .66, at.z), Vector3(.40, .12, .40), PAINT, 0)
	var head := Vector3(at.x, y + HIGH, at.z)
	var look := Basis.looking_at(Vector3(4, 0, 1) - head)
	var turned := Transform3D(look, head)
	_box(Vector3(0, 0, -.12), Vector3(1.25, .50, .22), DARK, 2, .15, turned)
	for s in [-1, 1]:
		_box(Vector3(s * .31, 0, -.24), Vector3(.50, .36, .04), Color("fff0d8"), 0, .66, turned)
	if lit:
		var spot := SpotLight3D.new()
		spot.transform = turned.translated_local(Vector3(0, 0, -.4))
		spot.light_color = Color(1, .82, .60)
		spot.light_energy = 11
		spot.spot_range = 24
		spot.spot_angle = 48
		spot.light_volumetric_fog_energy = .8
		add_child(spot)
	world.block(to_global(Vector3(at.x, y + 1, at.z)), Vector3(.62, 2, .62), rotation_degrees.y)


## A cable that hangs from mast to mast, with lamps.
func _rope(from: Vector3, to: Vector3) -> void:
	var a := Vector3(from.x, _ground(from.x, from.z) + HIGH - .5, from.z)
	var b := Vector3(to.x, _ground(to.x, to.z) + HIGH - .5, to.z)
	var parts := int(a.distance_to(b) / 1.5)
	var was := a
	for k in range(1, parts + 1):
		var u := float(k) / parts
		var p := a.lerp(b, u) + Vector3.DOWN * 1.3 * 4.0 * u * (1.0 - u)
		_box(Vector3.ZERO, Vector3(.035, .035, was.distance_to(p) + .02), DARK, 4, .15, Transform3D(Basis.looking_at(p - was), (p + was) * .5))
		if k < parts:
			_box(p + Vector3.DOWN * .12, Vector3(.11, .16, .11), WARM, 0, .64)
		was = p


## The cabin: a container with lit windows and a door to the court.
func _cabin() -> void:
	var c := Yard.CABIN.get_center()
	var size := Vector3(Yard.CABIN.size.x, 2.7, Yard.CABIN.size.y)
	var foot := INF
	for x in [-.5, .5]:
		for z in [-.5, .5]:
			foot = minf(foot, _ground(c.x + x * size.x, c.y + z * size.z))
	var at := Transform3D(Basis(), Vector3(c.x, foot + .15, c.y))
	_box(Vector3(0, size.y * .5, 0), size - Vector3(.12, .1, .12), HULL, 0, .15, at)
	for y in [.06, size.y - .06]:
		for s in [-1, 1]:
			_box(Vector3(s * (size.x * .5 - .05), y, 0), Vector3(.14, .16, size.z), STEEL, 2, .15, at)
			_box(Vector3(0, y, s * (size.z * .5 - .05)), Vector3(size.x, .16, .14), STEEL, 2, .15, at)
	for x in [-.5, .5]:
		for z in [-.5, .5]:
			_box(Vector3(x * (size.x - .1), size.y * .5, z * (size.z - .1)), Vector3(.15, size.y, .15), STEEL, 2, .15, at)
	for k in 13:      # ribs on the long back, and on both ends
		_box(Vector3(size.x * .5 - .04, size.y * .5, lerpf(-2.4, 2.4, k / 12.0)), Vector3(.07, size.y - .3, .14), HULL.darkened(.15), 0, .15, at)
	for k in 6:
		for s in [-1, 1]:
			_box(Vector3(lerpf(-1.0, 1.0, k / 5.0), size.y * .5, s * (size.z * .5 - .04)), Vector3(.14, size.y - .3, .07), HULL.darkened(.15), 0, .15, at)
	var front := -size.x * .5 + .04
	for z in [-1.55, .15]:      # windows
		_box(Vector3(front, 1.65, z), Vector3(.08, .92, 1.42), DARK, 2, .15, at)
		_box(Vector3(front - .03, 1.65, z), Vector3(.05, .76, 1.26), WARM, 0, .60, at)
		_box(Vector3(front - .06, 1.65, z), Vector3(.04, .78, .05), DARK, 2, .15, at)
	_box(Vector3(front, 1.08, 1.75), Vector3(.09, 2.1, 1.0), PAINT.darkened(.25), 0, .15, at)
	_box(Vector3(front - .07, 1.05, 1.40), Vector3(.06, .06, .22), DARK, 2, .15, at)
	_box(Vector3(front - .35, .02, 1.75), Vector3(.7, .16, 1.1), STEEL, 2, .15, at)
	# On the roof: a cooler, and an aerial with a red light.
	_box(Vector3(.3, size.y + .25, -1.5), Vector3(1.0, .5, 1.2), STEEL, 2, .15, at)
	_box(Vector3(.3, size.y + .51, -1.5), Vector3(.8, .04, 1.0), DARK, 4, .15, at)
	_box(Vector3(.7, size.y + 1.3, 1.9), Vector3(.06, 2.6, .06), STEEL, 2, .15, at)
	for k in 3:
		_box(Vector3(.7, size.y + 1.5 + k * .35, 1.9), Vector3(.04, .04, 1.1 - k * .28), STEEL, 2, .15, at)
	_box(Vector3(.7, size.y + 2.65, 1.9), Vector3(.13, .16, .13), Color("ff3a26"), 0, .70, at)
	var lamp := OmniLight3D.new()
	lamp.position = at * Vector3(front - .9, 1.7, -.6)
	lamp.light_color = WARM
	lamp.light_energy = 1.6
	lamp.omni_range = 5.5
	add_child(lamp)
	world.block(to_global(at * Vector3(0, size.y * .5, 0)), size, rotation_degrees.y)


## Mesh panels between posts, on a kerb of concrete.
func _fence(from: Vector2, to: Vector2) -> void:
	var parts := ceili(from.distance_to(to) / PANEL)
	for k in parts + 1:
		var p := from.lerp(to, float(k) / parts)
		_post(p.x, p.y, 2.1, .09)
		if k == parts:
			break
		var q := from.lerp(to, float(k + 1) / parts)
		var a := Vector3(p.x, _ground(p.x, p.y), p.y)
		var way := Vector3(q.x, _ground(q.x, q.y), q.y) - a
		var at := Transform3D(Basis.looking_at(-way), a + way * .5)
		var long := way.length()
		_box(Vector3(0, .15, 0), Vector3(.34, .5, long), Color("77736a"), 5, .15, at)
		_box(Vector3(0, .43, 0), Vector3(.36, .07, long), PAINT, 0, .15, at)
		for y in [.62, 1.98]:
			_box(Vector3(0, y, 0), Vector3(.06, .06, long), STEEL, 2, .15, at)
		for i in 9:
			_box(Vector3(0, 1.3, long * ((i + .5) / 9 - .5)), Vector3(.025, 1.36, .025), STEEL, 2, .15, at)
		for i in 4:
			_box(Vector3(0, .85 + i * .27, 0), Vector3(.025, .025, long), STEEL, 2, .15, at)
	var mid := (from + to) * .5
	var size := (to - from).abs()
	world.block(to_global(Vector3(mid.x, _ground(mid.x, mid.y) + 1.05, mid.y)), Vector3(maxf(size.x, .34), 2.1, maxf(size.y, .34)), rotation_degrees.y)


## Bales that wait for a truck which never comes.
func _bales() -> void:
	var y := _ground(BALES.x, BALES.z)
	var k := 0
	for spot in [Vector3(-.65, 0, -.45), Vector3(.45, 0, -.5), Vector3(-.55, 0, .5), Vector3(.5, 0, .45), Vector3(-.1, 1, -.4), Vector3(.05, 1, .5)]:
		var n := MeshInstance3D.new()
		n.mesh = Mats.mesh("res://assets/models/robots/bale_%s.glb" % Data.MATERIALS[[2, 1, 2, 0, 1, 2][k]])
		n.material_override = Mats.surf("bale", {"tex_scale": 1.6, "grime": .35})
		var box := n.mesh.get_aabb()
		n.scale = Vector3.ONE * (.95 / maxf(box.size.x, box.size.z))
		n.rotation.y = sin(k * 7.3) * .12
		n.position = Vector3(BALES.x, y, BALES.z) + Vector3(spot.x, (spot.y * box.size.y - box.position.y) * n.scale.y, spot.z)
		add_child(n)
		k += 1
	world.block(to_global(Vector3(BALES.x, y + .6, BALES.z)), Vector3(2.1, 1.2, 1.9), rotation_degrees.y)
