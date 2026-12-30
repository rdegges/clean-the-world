class_name Reclaimer
extends Node3D
## The recycling press at the end of the line: drums chew what the belt brings, the ram stamps, bales slide into the furnace and
## become power. Robots bring blocks to one of its two hearths. Only for show. CityWorld keeps the books.

signal burned(text: String)

const DOOR := Vector3(.78, .86, -.62)        ## bale inside the body
const CHUTE := Vector3(1.30, .72, -.9)
const FIRE := Vector3(2.35, .56, -.9)
const MOUTH := Vector3(-.6, 1.55, -1.25)
const AT := Vector3(.6, 0, 7.25)             ## in the yard, so that the mouth is at the end of the belt
const HEARTHS: Array[Vector3] = [Vector3(-3.2, 0, -2.5), Vector3(2.0, 0, -2.5)]      ## stand on one of these plates to burn a block, on either side of the belt
const HEARTH_R := 1.25

var world: CityWorld
var busy := false                            ## something is being pressed
var _p := {}
var _run := 0.0                              ## 0 still .. 1 full speed
var _turn := 0.0
var _ram := 0.0
var _ram_y := 0.0
var _bales: Array[Dictionary] = []
var _stamp := false
var _feed_light: OmniLight3D
var _fire: OmniLight3D
var _chew := 0.0
var _jolt := 0.0
var _meals: Array[Dictionary] = []
var _body: Node3D
var _guides: Array[MeshInstance3D] = []      ## light up while somebody carries a block
var _guide := 0.0


func _ready() -> void:
	var m := Mats.model("res://assets/models/robots/reclaimer.glb")
	add_child(m)
	_body = m
	for n in m.find_children("*", "Node3D", true, false):
		_p[String(n.name)] = n
	_ram_y = _p.Ram.position.y
	_fire = OmniLight3D.new()
	_fire.light_color = Color(1, .42, .12)
	_fire.omni_range = 5.5
	_fire.position = Vector3(1.75, 1.0, -.9)
	add_child(_fire)
	_feed_light = OmniLight3D.new()
	_feed_light.light_color = Color("89e7ff")
	_feed_light.omni_range = 3.2
	_feed_light.light_energy = 0
	add_child(_feed_light)
	for at in HEARTHS:
		var spot := to_global(at)
		at.y = world.height_at(spot.x, spot.z) - position.y
		var plate := Mats.model("res://assets/models/robots/hearth_plate.glb")
		plate.position = at + Vector3(0, .03, 0)
		add_child(plate)
		var plane := PlaneMesh.new()
		plane.size = Vector2(1.7, 1.5)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/plate.gdshader")
		plane.material = mat
		var guide := MeshInstance3D.new()
		guide.mesh = plane
		guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		guide.position = at + Vector3(0, .14, 0)
		guide.visible = false
		add_child(guide)
		_guides.append(guide)


## Does something of this size stand at a hearth?
func at_hearth(at: Vector3, size := 1.0) -> bool:
	return HEARTHS.any(func(h: Vector3):
		var spot := to_global(h)
		return Vector2(at.x - spot.x, at.z - spot.z).length() < HEARTH_R + (size - 1.0) * .4)


func mouth() -> Vector3:
	return to_global(MOUTH + Vector3(randf_range(-.75, .75), 0, randf_range(-.15, .15)))


## A piece fell between the drums.
func chew(m: int) -> void:
	_chew = minf(1.0, _chew + .35)
	var at := mouth() + Vector3(0, -.2, 0)
	if m == 2 and randf() < .5:
		world.fx._fire("spark", at, .8)
	elif randf() < .3:
		world.fx._fire("dust", at, .3)


## A block drops between the drums: they bite, stall for a moment and drag it down.
func feed(a: Node3D) -> void:
	_meals.append({"n": a, "t": 0.0, "y": a.global_position.y, "x": a.global_position.x, "z": a.global_position.z, "scale": a.scale})
	_chew = 1.0
	_jolt = 1.0
	_run = maxf(_run, .6)
	var at := to_global(MOUTH)
	world.fx._fire("spark", at, 1.3)
	world.fx._fire("dust", at, .8)
	world.fx._fire("debris", at, .7)


## Calls the ram down.
func stamp() -> void:
	if _ram < .12 or _ram > .5:      # else it is down already
		_ram = .12
	_stamp = true
	_jolt = 1.0


## Press a bale of material m. value is the text shown when it burns, amount 0..1 is its size.
func bale(m: int, amount: float, value: String) -> void:
	if _bales.size() > 5:
		burned.emit(value)
		return
	var n := MeshInstance3D.new()
	n.mesh = Mats.mesh("res://assets/models/robots/bale_%s.glb" % Data.MATERIALS[m])
	n.material_override = Mats.surf("bale", {"tex_scale": 1.6, "grime": .35})
	n.scale = Vector3.ONE * lerpf(.75, 1.22, amount)
	n.position = DOOR
	n.visible = false
	add_child(n)
	_ram = 0.0
	_stamp = true
	_bales.append({"n": n, "t": -.30, "value": value})


func _process(dt: float) -> void:
	var lit := 1.0 if world.players.any(func(p): return p.blocks.holding()) else 0.0
	if _guide != lit:
		_guide = move_toward(_guide, lit, dt * 4.0)
		for g in _guides:
			g.visible = _guide > 0
			g.set_instance_shader_parameter("glow", _guide)
	_run = move_toward(_run, 1.0 if busy else 0.0, dt * (2.2 if busy else .7))
	_chew = move_toward(_chew, 0.0, dt * 1.6)
	_turn += dt * _run * 3.4 * (1.0 - _chew * .55)          # the drums labour when they bite
	_p.DrumA.rotation.x = _turn
	_p.DrumB.rotation.x = -_turn
	_feed_light.position = MOUTH.lerp(DOOR, 1.0 - _jolt) + Vector3(0, .24, -.65)
	_feed_light.light_energy = 4.0 * _jolt
	_feed_light.visible = _jolt > 0
	_jolt = move_toward(_jolt, 0.0, dt * 3.0)
	_body.position = Vector3(sin(_turn * 31.0), sin(_turn * 23.0 + 1.0) * .6, 0) * (.012 * _jolt + .004 * _chew)
	for i in range(_meals.size() - 1, -1, -1):
		var q := _meals[i]
		q.t += dt * (.8 + _run)
		var n: Node3D = q.n
		var k: float = q.t / .75
		if k >= 1.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_meals.remove_at(i)
			continue
		n.global_position = Vector3(q.x + sin(q.t * 70.0) * .02, q.y - .75 * k * k, q.z)
		n.scale = q.scale * Vector3(1.0 - k * .25, 1.0 - k * .5, 1.0 - k * .45)
		if randf() < dt * 14.0:
			world.fx._fire("spark", to_global(MOUTH) + Vector3(randf_range(-.4, .4), -.1, 0), .7)
	_p.Wheel.rotation.x += dt * _run * 5.0
	if _stamp or _run > .5:
		var was := _ram
		_ram += dt * 1.25
		if was < .24 and _ram >= .24:
			Sfx.play_at("bale_done", to_global(Vector3(-.6, 3, 0)), -11, .8)
			world.fx._fire("dust", to_global(Vector3(-.6, 3.1, .5)), .8)
			for p in world.players:
				if p.position.distance_to(global_position) < 9:
					p.cam.kick(.025)
		if _ram >= 1.0:
			_ram = 0.0
			_stamp = false
	var k := _ram / .24 if _ram < .24 else 1.0 - smoothstep(.34, 1.0, _ram)
	_p.Ram.position.y = _ram_y - .26 * k * k
	var glow := .35 + _run * .5 + sin(Time.get_ticks_msec() * .013) * .08 + sin(Time.get_ticks_msec() * .031) * .06
	for i in range(_bales.size() - 1, -1, -1):
		var b := _bales[i]
		b.t += dt
		var t: float = b.t
		var n: MeshInstance3D = b.n
		n.visible = t >= 0
		if t < .45:                                   # out of the door
			n.position = DOOR.lerp(CHUTE, smoothstep(0.0, .45, t))
		elif t < 1.35:                                # down the chute
			var u := (t - .45) / .9
			n.position = CHUTE.lerp(FIRE, u * u)
			n.rotation.z = -.24 * smoothstep(0.0, .3, u)
			n.rotation.x = sin(t * 26.0) * .025
		else:                                         # burning
			var u := (t - 1.35) / .5
			if u < 1.0:
				n.scale = Vector3.ONE * maxf(.01, 1.0 - u)
				glow += 5.0 * (1.0 - u)
			if not b.has("lit"):
				b.lit = true
				world.fx._fire("spark", to_global(FIRE + Vector3(-.35, .4, 0)), 2.0)
				Sfx.play_at("slam", to_global(FIRE), -16, 1.7)
				burned.emit(b.value)
			if u >= 1.0:
				n.queue_free()
				_bales.remove_at(i)
	_fire.light_energy = glow
