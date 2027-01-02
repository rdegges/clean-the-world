class_name CamRig
extends Node3D
## One camera for both views. Zooming all the way in becomes first person, like the player expects from Valheim.

const MIN_TP := 2.2
const MAX_TP := 9.0

var _boom_ray := PhysicsRayQueryParameters3D.new()
var _wreck_ids := PackedInt32Array()
var player: Player
var cam: Camera3D
var hands: Hands
var yaw := 0.0
var pitch := -.12
var blend := 1.0          ## 0 = first person, 1 = third person
var dist := 4.6
var tight := false        ## in a shaft: first person for now, whatever the player chose
var _tight_t := 0.0
var _shown := 4.6
var _aside := 1.0         ## share of the extra shoulder offset that has room, eased
var _kick := 0.0
var _fov_kick := 0.0
var _yaw_was := 0.0
var _wide := 0.0          ## of the lens now, because of a dash
var _t := 0.0
var _look := Vector2.ZERO
var third := true:        ## the first player's choice is saved
	get: return Game.third_person if player.seat.index < 1 else third
	set(v):
		if player.seat.index < 1:
			Game.third_person = v
		third = v
var _calm := 0.0          ## s since the player turned the lens in a truck
var _in_cab := false
var _cab_turn := 0.0
var _rear_view := false
var override := false     ## the title screen drives the camera itself. A CamFlight does not need this: it keeps the rig running


## Render layers in split screen. Each camera leaves out its own body in first person and the arms of the other player.
## The layer of the arms also carries the owner's trail home (WayHome).
static func hands_layer(seat: int) -> int:
	return Hands.LAYER << 2 * maxi(seat, 0)


static func body_layer(seat: int) -> int:
	return hands_layer(seat) << 1


func _ready() -> void:
	top_level = true
	cam = Camera3D.new()
	cam.near = .06
	cam.far = 1800
	if player.view:
		player.view.add_child(cam)
		cam.cull_mask &= ~(hands_layer(1 - player.seat.index) | body_layer(player.seat.index))
	else:
		add_child(cam)
	cam.current = true
	hands = Hands.new()
	hands.player = player
	cam.add_child(hands)
	blend = 1.0 if third else 0.0
	dist = Game.cam_dist


func kick(a: float) -> void:
	_kick = minf(.5, _kick + a * Game.settings.shake)


func punch_fov(a: float) -> void:
	_fov_kick = maxf(_fov_kick, a)


func aim_dir() -> Vector3:
	return -cam.global_basis.z


## Start the aim ray level with the robot, so a third-person camera never targets what is behind it.
func aim_from() -> Vector3:
	var d := aim_dir()
	return cam.global_position + d * maxf(0, (player.chest() - cam.global_position).dot(d) - .5)


func toggle() -> void:
	third = not third
	if third:
		dist = maxf(dist, 4.0)
	Sfx.play("view_toggle", -10)


func _unhandled_input(e: InputEvent) -> void:
	if player.locked() or override:
		return
	if e is InputEventMouseMotion and player.seat.mouse() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.mouse_moved = true
		var s: float = .0022 * Game.settings.mouse_sens
		yaw -= e.relative.x * s
		pitch -= e.relative.y * s * (-1.0 if Game.settings.invert_y else 1.0)
	elif e.is_action_pressed(player.seat.act("view")):
		toggle()
	elif e.is_action_pressed(player.seat.act("zoom_in")):
		if third:
			dist -= .6
			if dist < MIN_TP:
				dist = MIN_TP
				third = false
	elif e.is_action_pressed(player.seat.act("zoom_out")):
		if not third:
			third = true
			dist = MIN_TP + .3
		else:
			dist = minf(MAX_TP, dist + .6)


## Big wrecks have no physics bodies, so shorten the boom when one stands between robot and lens.
func _clear_of_wrecks(from: Vector3, back: Vector3, d: float) -> float:
	var tf := player.world.trash
	for slot in tf.near_into(_wreck_ids, from + back * d * .6, d * .5):
		var i := _wreck_ids[slot]
		if tf.rad[i] < .75:
			continue
		var c := tf.pos[i] + Vector3(0, tf.hgt[i] * .5, 0)
		var r := maxf(tf.rad[i] * .85, tf.hgt[i] * .5) + .25
		var along := (c - from).dot(back)
		var off := (c - from - back * along).length()
		if along > 0 and off < r:
			d = minf(d, maxf(1.3 * player.rig.size, along - sqrt(r * r - off * off)))
	return d


## Down in a pit the rim is higher than the lens. Come in close, because lifting it over the rim loses the robot.
func _clear_of_rim(from: Vector3, back: Vector3, d: float) -> float:
	var tf := player.world.trash
	var t := .5
	while t < d:
		var p := from + back * t
		if tf.support(Vector3(p.x, player.position.y, p.z)) - p.y > .25:
			return t - .25
		t += .25
	return d


## How far solid things let the lens go from the robot, along the boom.
func _wall(from: Vector3, to: Vector3) -> float:
	_boom_ray.from = from
	_boom_ray.to = to
	_boom_ray.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(_boom_ray)
	return from.distance_to(hit.position) if hit else INF


## The same with wrecks and piles of trash in the way, too.
func _open(from: Vector3, piv: Vector3, back: Vector3, boom: float) -> float:
	return minf(_wall(from, piv + back * boom), _clear_of_wrecks(piv, back, _clear_of_rim(piv, back, boom)))


## Share of the extra shoulder offset `out` that fits: less beside a wall, none where it would cost a third of the view.
func _room_aside(from: Vector3, piv: Vector3, out: Vector3, back: Vector3, boom: float) -> float:
	var extra := out.length()
	if extra < .01:
		return 1.0
	var mid := Vector3(from.x, piv.y, from.z)
	var free := _wall(mid, piv + out * (1.0 + .3 / extra)) - .3 - mid.distance_to(piv)
	if free <= 0 or _open(from, piv + out, back, boom) < _open(from, piv, back, boom) * .67:
		return 0.0
	return minf(1.0, free / extra)


## In a truck: behind it, or out of its cab. The lens turns along with it until the player looks around.
func _ride(dt: float) -> void:
	var t := player.truck
	_calm += dt
	if _look.length() > .02 or absf(angle_difference(yaw, _yaw_was)) > .0005 and _calm > .05:
		_calm = 0.0
	# Cut between mounts so the camera never travels through the solid cab or load.
	var view := _chase_view(t, dt) if third else _cab_view(t, dt)
	blend = 1.0 if third else 0.0
	_yaw_was = yaw
	_kick = lerpf(_kick, 0, 1.0 - exp(-9.0 * dt))
	var j := Vector3(sin(_t * 71) + sin(_t * 113), sin(_t * 83) + sin(_t * 97), sin(_t * 61)) * _kick * .5
	cam.global_basis = view.basis * Basis.from_euler(j * Vector3(.10, .07, .09))
	cam.global_position = view.origin + view.basis * (j * .16)
	player.world.trash.veil(cam.global_position, cam.global_position, .05, player.seat.index)
	cam.fov = lerpf(cam.fov, Game.settings.fov + 9.0 * clampf(absf(t.speed) / Truck.TOP, 0, 1), 1.0 - exp(-4.0 * dt))
	_wide = 0


func _cab_view(t: Truck, dt: float) -> Transform3D:
	var reverse := t.speed < (-.5 if _rear_view else -2.0)
	if not _in_cab or reverse != _rear_view:
		_cab_turn = 0.0
		pitch = -.16
	else:
		_cab_turn = clampf(_cab_turn + angle_difference(_yaw_was, yaw), -1.25, 1.25)
		pitch = clampf(pitch, -.8, .5)
		if _calm > 1.1 and absf(t.speed) > 1:
			var k := 1.0 - exp(-3.0 * dt)
			_cab_turn = lerpf(_cab_turn, 0, k)
			pitch = lerpf(pitch, -.16, k)
	_in_cab = true
	_rear_view = reverse
	# The glass is opaque. Look over the hood from outside it, or past the tailgate in reverse.
	var eye := Vector3(-.45 if player == t.riders[0] else .45, 2.32, -2.92)
	if reverse:
		eye = Vector3(0, 2.32, 3.15)
		if Game.rank("f_trailer"):
			eye.z += TruckTools.TRAILER_OFFSET
	var turn := _cab_turn + (PI if reverse else 0.0)
	var view := t._shown.global_transform * Transform3D(Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, pitch), eye)
	yaw = view.basis.get_euler().y
	return view


func _chase_view(t: Truck, dt: float) -> Transform3D:
	pitch = clampf(pitch, -1.0, .5)
	if _calm > 1.1 and absf(t.speed) > 1:
		var k := 1.0 - exp(-2.2 * dt)
		yaw = lerp_angle(yaw, t.yaw + (PI if t.speed < -2 else 0.0), k)
		pitch = lerpf(pitch, -.16, k * .6)
	yaw = wrapf(yaw, -PI, PI)
	var rot := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var body := t._shown.global_transform
	var from := body.origin + Vector3(0, 3.0, 0)
	var back := rot * Vector3.BACK
	var goal := (10.5 if Game.rank("f_trailer") else 6.5) + dist * .75
	_boom_ray.exclude = [t.get_rid()]
	goal = minf(goal, _wall(from, from + back * goal) - .3)
	_boom_ray.exclude = []
	goal = maxf(1.5, minf(_clear_of_rim(from, back, goal), maxf(4.6, _clear_of_wrecks(from, back, goal))))
	_shown = goal if _in_cab or goal < _shown else lerpf(_shown, goal, 1.0 - exp(-3.0 * dt))
	_in_cab = false
	var tp := from + back * _shown
	tp.y = maxf(tp.y, maxf(player.world.trash.support(Vector3(tp.x, player.position.y, tp.z)), player.world.water_level) + .4)
	return Transform3D(rot, tp)


func _process(dt: float) -> void:
	_t += dt
	if override:
		return
	if not player.locked():
		var l := player.seat.look()
		# Response curve: fine aim near the centre, fast turns at the edge.
		var mag := l.length()
		var real := player.impact.real      # slow motion must not make the stick feel heavy: the mouse does not slow down either
		_look = _look.lerp(l * mag * mag if mag > 0 else Vector2.ZERO, 1.0 - exp(-18.0 * real))
		var turn: float = Game.settings.pad_sens * player.aim_help.slow(mag) * real
		yaw -= _look.x * 3.6 * turn
		pitch -= _look.y * 2.4 * turn * (-1.0 if Game.settings.invert_y else 1.0)
	if player.truck:
		_ride(dt)
		return
	_in_cab = false
	pitch = clampf(pitch, -1.35, 1.2)
	yaw = wrapf(yaw, -PI, PI)
	blend = move_toward(blend, 1.0 if third and not tight else 0.0, dt * 4.5)
	if player.seat.index < 1:
		Game.cam_dist = dist
	var b := smoothstep(0, 1, blend)
	player.rig.set_first_person(blend < .35 and not (player.flight and player.flight.away) and not player.winch.away)
	var rot := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var base := player.shown_pos()
	# The boom, the shoulder offset and the pivot grow with the robot, so it keeps the same place in the frame.
	var size := player.rig.size
	var heading := Basis(Vector3.UP, yaw)
	var eye_h := player.rig.eye_height()
	var eye := base + Vector3(0, eye_h, 0) + heading * Vector3(0, 0, -.30 * size)
	var piv := base + Vector3(0, 1.84 * size, 0) + heading * Vector3(.62 + (size - 1.0) * .9 + player.rig.tiers.arms * .05, 0, 0)
	var boom := dist * (1.0 + (size - 1.0) * .45)
	var goal := boom
	var from := base + Vector3(0, 1.7 * size, 0)
	var rim := _clear_of_rim(piv, rot * Vector3.BACK, boom)
	# Looking down, the hopper and the right arm would cover the reticle: step further aside, and up a little.
	var down := smoothstep(deg_to_rad(15), deg_to_rad(45), -pitch) * b
	piv.y += .12 * size * down
	var out := heading * Vector3((.54 + player.rig.tiers.arms * .04) * size * down, 0, 0)
	_aside = lerpf(_aside, _room_aside(from, piv, out, rot * Vector3.BACK, boom), 1.0 - exp(-8.0 * dt))
	piv += out * _aside
	var back := piv + rot * Vector3(0, 0, boom)
	var hit := _wall(from, back)
	if hit < INF:
		goal = maxf(.7, hit - .3)
	goal = minf(goal, _clear_of_wrecks(piv, rot * Vector3.BACK, goal))
	# No space behind the robot at all: look out of its eyes until there is.
	_tight_t = _tight_t + dt if (rim < (1.7 if tight else 1.0) * size) != tight else 0.0
	if _tight_t > (.6 if tight else .15):
		tight = not tight
		_tight_t = 0.0
	goal = minf(goal, maxf(rim, 1.0 * size))
	_shown = goal if goal < _shown else lerpf(_shown, goal, 1.0 - exp(-5.0 * dt))
	var tp := piv + rot * Vector3(0, 0, _shown)
	# Backed against a wall: rise over the robot instead of ending up inside its hopper.
	var room := 1.15 * size + .25
	if _shown < room:
		tp.y += (1.0 - _shown / room) * 1.3 * size
	var fl := maxf(player.world.trash.support(Vector3(tp.x, player.position.y, tp.z)), player.world.water_level) + .3
	tp.y = clampf(fl, tp.y, tp.y + .8 * size)
	cam.global_position = eye.lerp(tp, b)
	_kick = lerpf(_kick, 0, 1.0 - exp(-9.0 * dt))
	_fov_kick = lerpf(_fov_kick, 0, 1.0 - exp(-10.0 * dt))
	var j := Vector3(sin(_t * 71) + sin(_t * 113), sin(_t * 83) + sin(_t * 97), sin(_t * 61)) * _kick * .5
	cam.global_basis = rot * Basis.from_euler(j * Vector3(.10, .07, .09) + Vector3(0, 0, player.impact.roll_now()))
	cam.global_position += rot * (j * .16) + player.impact.throw_now(lerpf(.12, _shown * .2, b))
	if b > .5:
		cam.global_position.y = maxf(cam.global_position.y, minf(tp.y, fl - .1))      # a slam must not push the lens into the ground
	# Test the actual lens after impact and floor correction.
	var lens := cam.global_position
	var end := lens.lerp(from, .66) if b > .5 else lens
	player.world.trash.veil(lens, end, .15 if b > .5 else .05, player.seat.index)
	var f: float = Game.settings.fov
	cam.fov = lerpf(cam.fov - _wide, f + (6.0 if player.sprinting and player.speed_now > 3 else 0.0) - _fov_kick, 1.0 - exp(-8.0 * dt))
	_wide = player.thrusters.wide()
	cam.fov += _wide
