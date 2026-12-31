class_name IdleActs
extends Node
## What HOD-7 does when nobody touches the controls: it wipes its lens, looks at its fists, taps a foot, shakes out the hopper or
## watches a bird fly past. In rain it may hold out a palm, and on living ground look at the sky. It only poses the rig, so power,
## charging and the animals nearby do not notice.

const QUIET := 7.0                   ## seconds without input before the first act
const GAP := Vector2(6.0, 12.0)      ## least and most seconds from the end of one act to the next
const FADE := .08                    ## seconds until an act that was cut off has left the pose
const EASE := .45                    ## seconds to move into an act, and out of one that runs to its end
const LIVING := .6                   ## how alive the ground must be to look at the sky
const BIRD_FAR := 45.0
const BIRD_SIDE := 1.7               ## how far HOD-7 can look round without moving its feet
const TAP := .42                     ## seconds from one tap of the foot to the next
const RATTLES := 3
const ACTS := {                      ## seconds, and pitch of the chirp
	"wipe": [2.8, .80], "fists": [3.4, .66], "tap": [2.9, .74], "shake": [2.1, .90], "bird": [4.2, .98], "rain": [3.6, .86], "sky": [4.2, .70]}

var player: Player
var act := ""                        ## the one that plays, "" = none
var last := ""
var _at := 0.0                       ## seconds since it began
var _quiet := 0.0                    ## seconds since the last input or act
var _next := QUIET                   ## the value of _quiet at which the next act begins
var _level := 0.0                    ## share of the act in the pose
var _pose := {}                      ## part of the rig -> its rotation in the act
var _bird: Fauna.Animal
var _gaze := Vector2.ZERO            ## yaw and pitch towards the bird, from the body
var _view := Vector2.ZERO            ## the camera last frame: the mouse has no action to ask for


func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:      # the menu was closed with a button
		_stop()


func _process(dt: float) -> void:
	var view := Vector2(player.cam.yaw, player.cam.pitch)
	var touched := player.seat.active() or not view.is_equal_approx(_view)
	_view = view
	if touched or _busy():
		_stop()
	if act == "":
		_level = move_toward(_level, 0.0, dt / FADE)
		_quiet += dt
		if _quiet >= _next:
			_begin(_choose())
		return
	var was := _at
	_at += dt
	var time: float = ACTS[act][0]
	if _at >= time:
		act = ""
		_level = 0.0
		_quiet = 0.0
		_next = randf_range(GAP.x, GAP.y)
		return
	_level = smoothstep(0, EASE, _at) * (1.0 - smoothstep(time - EASE, time, _at))
	_play(dt, was)


## The rotation of a part: `c` is what the rig would show without an act.
func over(part: String, c: Vector3) -> Vector3:
	return c.lerp(_pose[part], _level) if _level > 0 and _pose.has(part) else c


## Input ends an act at once, and the wait starts again.
func _stop() -> void:
	act = ""
	_quiet = 0.0
	_next = QUIET


## Is HOD-7 doing anything else, or out of its owner's sight?
func _busy() -> bool:
	var p := player
	return p.locked() or p.truck != null or p.rig.fp or p._air or p.speed_now > .3 or p.carry.holding() \
		or p.unloader.busy() or p.greeting.at >= 0 or p.dive.state != Dive.NONE or p.pulling or p.slam_charge >= 0


func _begin(what: String) -> void:
	act = what
	last = what
	_at = 0.0
	_level = 0.0
	_gaze = Vector2.ZERO
	Sfx.play("bot_chirp", -10, ACTS[what][1])


## Any act but the last one. What suits the place comes about every other time.
func _choose() -> String:
	var p := player
	var here := "rain" if p.world.fx.raining else "sky" if p.world.heal_at(p.position.x, p.position.z) >= LIVING else ""
	if here != "" and here != last and randf() < .5:
		return here
	_bird = _passing()
	var can := ["wipe", "fists", "tap"]
	if p.perch.bird == null:      # not with a songbird on the rim
		can.append("shake")
	if _bird:
		can.append("bird")
	can.erase(last)
	return can.pick_random()


## The nearest bird in the air that HOD-7 can see without turning round.
func _passing() -> Fauna.Animal:
	var best: Fauna.Animal = null
	for a: Fauna.Animal in player.world.fauna.flying(player.position, BIRD_FAR):
		if absf(_towards(a.pos).x) < BIRD_SIDE and (best == null or a.pos.distance_squared_to(player.position) < best.pos.distance_squared_to(player.position)):
			best = a
	return best


## Yaw and pitch from the head to a place, relative to the body.
func _towards(at: Vector3) -> Vector2:
	var to: Vector3 = at - player.rig.parts.Head.global_position
	return Vector2(angle_difference(player.rig.body_yaw, atan2(-to.x, -to.z)), atan2(to.y, Vector2(to.x, to.z).length()))


## Sets the pose of this moment. x lifts a limb to the front and the face to the sky, y turns left, z leans.
## The arms go outwards with -z on the left and +z on the right.
func _play(dt: float, was: float) -> void:
	var t := _at
	match act:
		"wipe":      # turned a little aside, so that the arm shows from behind
			var rub := sin(t * 11.0) * smoothstep(.4, .7, t)
			_pose = {"Torso": Vector3(-.10, -.70, 0), "Head": Vector3(-.22, -.18, rub * .08),
				"UpperArmR": Vector3(1.51, 0, -.81 + rub * .14), "ForearmR": Vector3(.82, 0, 0), "HandR": Vector3(0, rub * .5, 0)}
		"fists":      # first the left one, then the right one
			var side := lerpf(1.0, -1.0, smoothstep(1.4, 1.9, t))
			var roll := sin(t * 4.5) * .9
			_pose = {"Torso": Vector3(-.06, side * .45, 0), "Head": Vector3(-.38, side * .40, 0),
				"UpperArmL": Vector3(.70 + side * .35, 0, -.22), "ForearmL": Vector3(1.25, 0, 0), "HandL": Vector3(0, roll, 0),
				"UpperArmR": Vector3(.70 - side * .35, 0, .22), "ForearmR": Vector3(1.25, 0, 0), "HandR": Vector3(0, -roll, 0)}
		"tap":      # fists on the hips
			var up := absf(sin(t / TAP * PI))
			_pose = {"Torso": Vector3(.05, -.18, .05), "Head": Vector3(.05, .45, -.12 * up),
				"UpperArmL": Vector3(-.35, 0, -.75), "ForearmL": Vector3(1.0, 0, .9), "UpperArmR": Vector3(-.35, 0, .75), "ForearmR": Vector3(1.0, 0, -.9),
				"ThighR": Vector3(.42, 0, .10), "ShinR": Vector3(-.40, 0, 0), "FootR": Vector3(.05 + up * .55, 0, 0)}
			if t < ACTS.tap[0] - EASE and t > EASE and int(t / TAP) != int(was / TAP):
				Sfx.play_at("step_robot", player.position, -20, 1.3)
		"shake":
			var on := smoothstep(.3, .5, t) * (1.0 - smoothstep(1.5, 1.8, t))
			var wag := sin(t * 27.0) * on
			_pose = {"Torso": Vector3(-.20, wag * .16, wag * .10), "Head": Vector3(-.10, -wag * .16, 0), "Hopper": Vector3(.10, 0, -wag * .16),
				"UpperArmL": Vector3(.25, 0, -.45 + wag * .10), "ForearmL": Vector3(.55, 0, 0), "UpperArmR": Vector3(.25, 0, .45 + wag * .10), "ForearmR": Vector3(.55, 0, 0)}
			for i in RATTLES:
				var beat := .5 + i * .35
				if was < beat and t >= beat:
					var rig := player.rig
					Sfx.play_at("hit_metal", rig.hopper_pos(), -18, .8)
					player.world.fx._fire("dust", rig.hopper_mouth(), .35 * rig.size)
					rig.gulp()
		"bird":
			var to := _towards(_bird.pos)
			_gaze = _gaze.lerp(Vector2(clampf(to.x, -BIRD_SIDE, BIRD_SIDE), clampf(to.y, -.2, .9)), 1.0 - exp(-7.0 * dt))
			_pose = {"Torso": Vector3(_gaze.y * .2, _gaze.x * .4, 0), "Head": Vector3(_gaze.y * .8, _gaze.x * .6, 0)}
		"rain":      # the head looks at the hand, then up to where the drops come from
			var sky := smoothstep(1.7, 2.2, t)
			_pose = {"Torso": Vector3(.04, -.30, 0), "Head": Vector3(lerpf(-.30, .50, sky), lerpf(-.55, -.10, sky), 0),
				"UpperArmR": Vector3(.75, 0, .50), "ForearmR": Vector3(.95, 0, 0), "HandR": Vector3(0, PI * .95, 0)}
		"sky":
			_pose = {"Torso": Vector3(.16, .12 * sin(t * .9), 0), "Head": Vector3(.62, .45 * sin(t * 1.5), 0),
				"UpperArmL": Vector3(-.12, 0, -.28), "ForearmL": Vector3(.35, 0, 0), "UpperArmR": Vector3(-.12, 0, .28), "ForearmR": Vector3(.35, 0, 0)}
