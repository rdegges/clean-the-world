class_name Reclaimer
extends Node3D
## The recycling press at the end of the line: drums chew what the belt brings, the ram stamps, bales slide into the furnace and
## become power. Robots bring blocks to one of its two hearths. A chain of presses on the beat at the Drop-off machine heats it up.
## Only for show. CityWorld keeps the books. It stands Yard.SIZE times as large as it was modelled, turned towards the belt, and all
## places below but AT are in its own space.

signal burned(watts: float, at: Vector3)      ## scrap or a block became power here

const DOOR := Vector3(.78, .86, -.62)        ## bale inside the body
const CHUTE := Vector3(1.30, .72, -.9)
const FIRE := Vector3(2.35, .56, -.9)
const MOUTH := Vector3(-.6, 1.55, -1.25)
const AT := Vector3(Yard.END + .65 * Yard.SIZE + 1.25 * Yard.SIZE, 0, Yard.AXIS - .6 * Yard.SIZE)      ## in the yard, so that the mouth is at the end of the belt
const YAW := 90.0                            ## degrees, in the yard
const HEARTHS: Array[Vector3] = [Vector3(-2.7, 0, -2.5), Vector3(2.0, 0, -2.5)]      ## stand on one of these plates to burn a block, on either side of the belt
const HEARTH_R := 1.25
const COIL := Vector3(-.6, 7.23, .55)
const VENT := Vector3(2.5, 3.45, -.72)
const HEATS := 4.0                           ## full heats per second on the way up
const COOLS := .2                            ## after a load, which rides here for about as long
const VENTS := 1.0                           ## after a missed beat

var world: CityWorld
var heat := 0.0                              ## 0 as always .. 1 a whole load on the beat, see Unloader.heat()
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
var _vented := false                         ## a beat was missed, so it cools fast
var _flare := 0.0                            ## full heat from a perfect load at the Drop-off
var _pulse := 0.0                            ## seconds of discharge left from burning scrap or blocks
var _idle := 0.0
var _arcs: MeshInstance3D
var _charge: MeshInstance3D
var _steam: GPUParticles3D
var _glow: OmniLight3D


func _ready() -> void:
	var m := Mats.model("res://assets/models/robots/reclaimer.glb")
	add_child(m)
	_body = m
	for n in m.find_children("*", "Node3D", true, false):
		_p[String(n.name)] = n
	_ram_y = _p.Ram.position.y
	_fire = OmniLight3D.new()
	_fire.light_color = Color(1, .42, .12)
	_fire.omni_range = 7.5
	_fire.position = Vector3(1.75, 1.0, -.9)
	add_child(_fire)
	_feed_light = OmniLight3D.new()
	_feed_light.light_color = Color("89e7ff")
	_feed_light.omni_range = 4.5
	_feed_light.light_energy = 0
	add_child(_feed_light)
	_charge = _p.Charge
	_arcs = _p.Arcs
	var coil := ShaderMaterial.new()
	coil.shader = preload("res://shaders/coil.gdshader")
	Mats.apply(_charge, coil, false)
	Mats.apply(_arcs, coil, false)
	_arcs.set_instance_shader_parameter("arc", true)
	_arcs.visible = false
	burned.connect(_discharge)
	_glow = OmniLight3D.new()
	_glow.light_color = Color("56caff")
	_glow.omni_range = 8.0
	_glow.position = COIL + Vector3(0, -.65, -.85)
	_glow.visible = false
	add_child(_glow)
	_steam = Fx._particles(44, 1.6, Fx.smoke_texture(), Color(.82, .85, .88, .55), 1.3, 4.5, Vector3(.4, 5, 0), .8, false, true)
	_steam.position = VENT
	add_child(_steam)
	for at in HEARTHS:
		var spot := to_global(at)
		at.y = world.height_at(spot.x, spot.z) - position.y
		at.y /= Yard.SIZE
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


func _discharge(_watts: float, _at: Vector3) -> void:
	# Closely spaced payouts keep the arc alive.
	_pulse = minf(.95, _pulse + .46)
	_idle = 0.0


func _coil(dt: float, fill: float) -> void:
	_idle = 0.0 if fill > 0 or _pulse > 0 or heat > 0 else fmod(_idle + dt, 6.0)
	var power := maxf(_flare, minf(1.0, _pulse / .46))
	var charge := maxf(power, maxf(fill, heat))
	_charge.set_instance_shader_parameter("charge", charge)
	_arcs.visible = power > 0 or _idle > 5.92
	if _arcs.visible:
		_arcs.set_instance_shader_parameter("charge", power)
	_glow.visible = charge > 0
	_glow.light_energy = 2.0 * charge + 10.0 * power
	_pulse = move_toward(_pulse, 0.0, dt)


## Does something of this size stand at a hearth?
func at_hearth(at: Vector3, size := 1.0) -> bool:
	return HEARTHS.any(func(h: Vector3):
		var spot := to_global(h)
		return Vector2(at.x - spot.x, at.z - spot.z).length() < HEARTH_R * Yard.SIZE + (size - 1.0) * .4)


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


## A press on the beat at the Drop-off machine. to: the heat it leads to. At 1 the coil fires.
func stoke(to: float) -> void:
	stamp()
	if to < 1.0:
		return
	_flare = 1.0
	Sfx.play_at("slam", to_global(COIL), 2, .8)
	for p in world.players:
		if p.near_base:
			p.cam.kick(.10)


## A beat was missed: steam, and the heat is gone within a second.
func vent() -> void:
	_vented = true
	_steam.restart()
	Sfx.play_at("fuse", to_global(VENT), -4, .7)


## Press a bale of material m, which pays `watts` when it burns. amount 0..1 is its size.
func bale(m: int, amount: float, watts: float) -> void:
	if _bales.size() > 5:
		burned.emit(watts, to_global(FIRE))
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
	_bales.append({"n": n, "t": -.30, "watts": watts})


func _process(dt: float) -> void:
	var lit := 1.0 if world.players.any(func(p): return p.blocks.holding()) else 0.0
	if _guide != lit:
		_guide = move_toward(_guide, lit, dt * 4.0)
		for g in _guides:
			g.visible = _guide > 0
			g.set_instance_shader_parameter("glow", _guide)
	var goal := 0.0
	for p in world.players:
		goal = maxf(goal, p.unloader.heat())
	_vented = _vented and heat > goal
	heat = move_toward(heat, goal, dt * (HEATS if goal > heat else VENTS if _vented else COOLS))
	_flare = move_toward(_flare, 0.0, dt * 1.3)
	var drive := 1.0 if busy else heat
	_run = move_toward(_run, drive, dt * (2.2 if drive > _run else .7))
	_chew = move_toward(_chew, 0.0, dt * 1.6)
	_turn += dt * _run * 3.4 * (1.0 + heat * .8) * (1.0 - _chew * .55)          # the drums labour when they bite
	_p.DrumA.rotation.x = _turn
	_p.DrumB.rotation.x = -_turn
	_feed_light.position = MOUTH.lerp(DOOR, 1.0 - _jolt) + Vector3(0, .24, -.65)
	_feed_light.light_energy = 4.0 * _jolt
	_feed_light.visible = _jolt > 0
	_jolt = move_toward(_jolt, 0.0, dt * 3.0)
	_body.position = Vector3(sin(_turn * 31.0), sin(_turn * 23.0 + 1.0) * .6, 0) * (.012 * _jolt + .004 * _chew + .02 * heat)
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
		_ram += dt * 1.25 * (1.0 + heat)
		if was < .24 and _ram >= .24:
			Sfx.play_at("bale_done", to_global(Vector3(-.6, 3, 0)), -11, .8)
			world.fx._fire("dust", to_global(Vector3(-.6, 3.1, .5)), .8)
			for p in world.players:
				if p.position.distance_to(global_position) < 12:
					p.cam.kick(.025)
		if _ram >= 1.0:
			_ram = 0.0
			_stamp = false
	var k := _ram / .24 if _ram < .24 else 1.0 - smoothstep(.34, 1.0, _ram)
	_p.Ram.position.y = _ram_y - .26 * k * k
	var glow := .35 + _run * .5 + heat * 5.0 + sin(Time.get_ticks_msec() * .013) * .08 + sin(Time.get_ticks_msec() * .031) * .06
	var fill := .3 * _chew
	for i in range(_bales.size() - 1, -1, -1):
		var b := _bales[i]
		b.t += dt
		var t: float = b.t
		var n: MeshInstance3D = b.n
		if t < 1.35:
			fill = maxf(fill, (t + .30) / 1.65)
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
				burned.emit(b.watts, to_global(FIRE))
			if u >= 1.0:
				n.queue_free()
				_bales.remove_at(i)
	_fire.light_energy = glow
	_coil(dt, fill)
