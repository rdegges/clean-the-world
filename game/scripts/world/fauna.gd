class_name Fauna
extends Node3D
## The animals of a city. They come back species by species as it heals.
##
## Every species is one MultiMesh. This script only steers (where, how fast, which pose); limbs move in
## shaders/fauna.gdshader. Insects are steered by the shader as well and cost nothing here.

## Emitted the first time a species returns to this city, with a name to show the player. Never for the
## animals of the ruin (flies, crows, rats): they are in get_seen(), but they never left.
signal species_arrived(name: String)
## Something broke the surface of the water. size is roughly the animal's length in metres.
signal splashed(pos: Vector3, size: float)

## Least time (s) between two species returning.
const PAUSE := 6.5
## Scales the size of every herd and flock that returns.
const CROWD := 1.7
## Animal.t of a bird that takes off in the next tick.
const UP := 99.0
const DIR := "res://assets/models/fauna/"
const PARTS := {"Body": 0, "Head": 1, "LegL": 2, "LegR": 3, "LegFL": 2, "LegFR": 3, "LegBL": 4, "LegBR": 5, "Tail": 6, "WingL": 7, "WingR": 8,
	"Fold": 9, "ShinFL": 12, "ShinFR": 13, "ShinBL": 14, "ShinBR": 15}

## Shader settings per model.
const LOOK := {
	"crow": {"flap": .95, "upright": .38, "body_len": .5, "hip": Vector3(0, .10, 0)},
	"gull": {"flap": .75, "upright": .16, "body_len": .55, "hip": Vector3(0, .11, 0), "dihedral": .05},
	"pigeon": {"flap": 1.15, "upright": .30, "body_len": .33, "hip": Vector3(0, .055, 0)},
	"songbird": {"flap": 1.2, "upright": .55, "body_len": .17, "hip": Vector3(0, .035, 0)},
	"duck": {"flap": 1.0, "upright": .04, "body_len": .5, "hip": Vector3(0, .06, 0)},
	"pelican": {"flap": .6, "upright": .30, "body_len": 1.0, "hip": Vector3(0, .15, 0), "dihedral": .03},
	"parrot": {"flap": 1.1, "upright": .75, "body_len": .3, "hip": Vector3(0, .04, 0)},
	"flamingo": {"flap": .7, "upright": .10, "body_len": .6, "hip": Vector3(0, .66, 0), "head_down": 2.3, "neck_out": .95},
	"heron": {"flap": .7, "upright": .22, "body_len": .6, "hip": Vector3(0, .5, 0), "head_down": 1.5},
	"eagle": {"flap": .6, "upright": .7, "body_len": .8, "hip": Vector3(0, .13, 0), "dihedral": .04},
	"kite": {"flap": .6, "upright": .6, "body_len": .6, "hip": Vector3(0, .08, 0), "dihedral": .06},
	"deer": {"kind": 1, "stride": .50, "body_len": 1.4, "head_down": 1.62, "fuzz": .5},
	"fox": {"kind": 1, "stride": .60, "body_len": .8, "head_down": 1.0},
	"rabbit": {"kind": 1, "stride": .95, "bound": 1.0, "body_len": .36, "hip": Vector3(0, .08, 0), "head_down": .8, "fuzz": 1.6},
	"squirrel": {"kind": 1, "stride": .95, "bound": 1.0, "body_len": .25, "hip": Vector3(0, .05, 0), "head_down": .7, "fuzz": 2.0},
	"rat": {"kind": 1, "stride": .70, "body_len": .24, "head_down": .5, "fuzz": 2.0},
	"sea_lion": {"kind": 5, "body_len": 1.8, "fuzz": .4},
	"dolphin": {"kind": 2, "body_len": 2.2, "fuzz": .1},
	"manatee": {"kind": 2, "body_len": 2.6, "fuzz": .6},
	"fish": {"kind": 3, "body_len": .7, "fuzz": .5},
	"butterfly": {"kind": 4, "body_len": .04, "fuzz": 0.0, "insect_heal": Vector2(.28, .42)},
	"fly": {"kind": 4, "body_len": .012, "fuzz": 0.0, "insect_heal": Vector2(.45, .22)},
}

## at = city average at which the first ones come; they are all there a little later.
## how: flock (perches, forages, flies up), soar, walk, swim, leap, haul (basks on the shore), insect.
const SPECIES := {
	"flies": {"model": "fly", "name": "Blowflies", "at": 0.0, "count": 90, "how": "insect", "size": 1.4},
	"crow": {"model": "crow", "name": "American crow", "at": 0.0, "count": 7, "how": "flock", "speed": 9.0, "flee": 7.0, "spot": "perch", "first": 3, "flaps": 3.6},
	"rat": {"model": "rat", "name": "Brown rat", "at": 0.02, "count": 8, "how": "walk", "speed": 1.0, "run": 3.4, "flee": 4.5, "stride": .16, "roam": 7.0, "size": 1.15, "gone": .75, "still": Vector2(.4, 2.5)},
	"butterfly": {"model": "butterfly", "name": "Butterflies", "at": .35, "count": 120, "how": "insect", "size": 1.0,
		"tints": [Color(1.0, .50, .12), Color(.97, .95, .85), Color(.42, .60, .95), Color(.98, .85, .30)]},
	"songbird": {"model": "songbird", "name": "American robin", "at": .40, "count": 14, "how": "flock", "speed": 8.0, "flee": 5.0, "spot": "perch", "hops": true, "flaps": 9.0, "size": 1.15},
	"finch": {"model": "songbird", "name": "Goldfinch", "at": .50, "count": 9, "how": "flock", "speed": 8.5, "flee": 5.0, "spot": "meadow", "hops": true, "flaps": 11.0, "size": .92, "tints": [Color(2.0, 1.45, .30)]},
	"pigeon": {"model": "pigeon", "name": "Rock pigeon", "at": .42, "count": 14, "how": "flock", "speed": 11.0, "flee": 4.0, "spot": "meadow", "flaps": 6.5,
		"tints": [Color(1, 1, 1), Color(.8, .8, .84), Color(1.15, 1.05, .98), Color(.65, .64, .68)]},
	"duck": {"model": "duck", "name": "Mallard", "at": .45, "count": 7, "how": "swim", "speed": .45, "flee": 6.0, "sink": .09, "air": 9.0, "flaps": 7.0},
	"gull": {"model": "gull", "name": "Western gull", "at": .47, "count": 6, "how": "soar", "speed": 8.0, "alt": Vector2(9, 17), "radius": Vector2(10, 24), "flaps": 2.4},
	"rabbit": {"model": "rabbit", "name": "Cottontail rabbit", "at": .55, "count": 7, "how": "walk", "speed": 1.1, "run": 6.0, "flee": 7.0, "stride": .62, "roam": 7.0, "hop": .11, "graze": .6, "still": Vector2(2, 7), "size": 1.05},
	"squirrel": {"model": "squirrel", "name": "Gray squirrel", "at": .58, "count": 6, "how": "walk", "speed": 1.4, "run": 5.0, "flee": 5.0, "stride": .42, "roam": 9.0, "hop": .07, "graze": .5, "still": Vector2(1, 4), "size": 1.1},
	"fish": {"model": "fish", "name": "Striped bass", "at": .60, "count": 4, "how": "leap", "height": .75, "wait": Vector2(3, 10), "size": .8},
	"heron": {"model": "heron", "name": "Great blue heron", "at": .75, "count": 2, "how": "flock", "speed": 7.5, "flee": 9.0, "spot": "shore", "flaps": 1.9, "calm": 9.0},
	"fox": {"model": "fox", "name": "Red fox", "at": .75, "count": 2, "how": "walk", "speed": 1.2, "run": 7.0, "flee": 11.0, "stride": .85, "roam": 16.0, "graze": .35, "still": Vector2(2, 7)},
	"deer": {"model": "deer", "name": "Black-tailed deer", "at": .75, "count": 4, "how": "walk", "speed": .9, "run": 7.5, "flee": 12.0, "stride": 1.35, "roam": 8.0, "graze": .75, "still": Vector2(5, 14), "sizes": Vector2(.82, 1.06)},
	"salmon": {"model": "fish", "name": "Chinook salmon", "at": .85, "count": 7, "how": "leap", "height": 1.25, "wait": Vector2(1.5, 6), "size": 1.3, "tints": [Color(1.25, .80, .70), Color(1.05, .95, .9)]},
	"dolphin": {"model": "dolphin", "name": "Bottlenose dolphin", "at": .85, "count": 4, "how": "porpoise", "speed": 4.2},
	"pink_dolphin": {"model": "dolphin", "name": "Chinese white dolphin", "at": .85, "count": 4, "how": "porpoise", "speed": 3.8, "tints": [Color(1.95, 1.32, 1.28), Color(1.8, 1.4, 1.32)]},
	"pelican": {"model": "pelican", "name": "Brown pelican", "at": .85, "count": 7, "how": "soar", "speed": 8.5, "alt": Vector2(7, 11), "radius": Vector2(26, 34), "line": true, "flaps": 1.7},
	"sea_lion": {"model": "sea_lion", "name": "California sea lion", "at": .85, "count": 7, "how": "haul", "sizes": Vector2(.8, 1.15), "tints": [Color(1, 1, 1), Color(1.35, 1.25, 1.1), Color(.75, .75, .75)]},
	"parrot": {"model": "parrot", "name": "Red-masked parakeet", "at": .85, "count": 16, "how": "flock", "speed": 12.0, "flee": 6.0, "spot": "perch", "flaps": 7.5, "size": 1.15},
	"flamingo": {"model": "flamingo", "name": "American flamingo", "at": .85, "count": 12, "how": "flock", "speed": 9.0, "flee": 6.0, "spot": "shore", "flaps": 2.6, "calm": 7.0, "tints": [Color(1, 1, 1), Color(1.08, 1.12, 1.1), Color(1.0, .88, .86)]},
	"manatee": {"model": "manatee", "name": "West Indian manatee", "at": .85, "count": 2, "how": "swim", "speed": .35, "flee": 0.0, "sink": .22},
	"eagle": {"model": "eagle", "name": "Bald eagle", "at": .85, "count": 2, "how": "soar", "speed": 9.0, "alt": Vector2(18, 28), "radius": Vector2(16, 28), "flaps": 1.6},
	"kite": {"model": "kite", "name": "Black kite", "at": .85, "count": 7, "how": "soar", "speed": 7.5, "alt": Vector2(15, 32), "radius": Vector2(11, 26), "flaps": 2.0},
}

const COMMON: PackedStringArray = ["flies", "crow", "rat", "butterfly", "songbird", "pigeon", "duck", "gull", "rabbit", "squirrel", "fish", "heron"]
const CITIES := {
	"portland": {"add": ["finch", "fox", "deer", "salmon"], "at": {"deer": .85}, "names": {"fish": "Cutthroat trout"}},
	"los_angeles": {"add": ["finch", "fox", "dolphin", "pelican"], "names": {"fox": "Gray fox", "squirrel": "Ground squirrel"}, "tints": {"fox": [Color(.62, .85, 1.35)]}},
	"san_francisco": {"add": ["finch", "deer", "sea_lion", "parrot"]},
	"miami": {"add": ["flamingo", "manatee", "dolphin"], "names": {"gull": "Laughing gull", "fish": "Leaping mullet", "rabbit": "Marsh rabbit"}},
	"washington_dc": {"add": ["finch", "deer", "fox", "eagle"], "at": {"fox": .85}, "names": {"deer": "White-tailed deer", "gull": "Ring-billed gull"}},
	"hong_kong": {"add": ["kite", "pink_dolphin"], "names": {"crow": "Large-billed crow", "songbird": "Rufous thrush", "gull": "Black-headed gull", "heron": "Grey heron",
		"rabbit": "Rabbit", "squirrel": "Pallas's squirrel", "fish": "Grey mullet", "duck": "Mallard"}},
}

enum {IDLE, MOVE, FLEE, FLY}


class Animal:
	var pos := Vector3.ZERO
	var home := Vector3.ZERO
	var from := Vector3.ZERO
	var goal := Vector3.ZERO
	var side := Vector3.ZERO     # sideways bow of a flight, or centre of a circle
	var yaw := 0.0
	var pitch := 0.0
	var roll := 0.0
	var state := IDLE
	var t := 0.0                 # time left in this state, or progress of a flight
	var dur := 1.0
	var arc := 0.0
	var phase := 0.0
	var amp := 0.0
	var pose := 0.0
	var look := 0.0
	var want_look := 0.0
	var size := 1.0
	var fade := 0.0
	var leaving := false
	var on_perch := -1
	var a := 0.0                 # angle, spare
	var r := 0.0
	var tint := Color.WHITE
	var host: Greeting           # the player it comes to and waits for
	var perch: Perch             # the robot it sits on, or flies to
	var trust := 0.0             # seconds in which it runs from nobody


class Species:
	var id := ""
	var d := {}
	var title := ""
	var at := 0.0
	var how := ""
	var list: Array[Animal] = []
	var mm: MultiMesh
	var node: MultiMeshInstance3D
	var buf := PackedFloat32Array()
	var wait := 0.0
	var tints: Array = [Color.WHITE]


## Follow this instead of the camera, if set.
var player: Node3D
var world

var _species: Array[Species] = []
var _seen: Array = []
var _spots := {}
var _taken := {}
var _rng := RandomNumberGenerator.new()
var _eye := Vector3(1e4, 0, 1e4)
var _eyes := PackedVector3Array()     ## every player. _look_near() picks the nearest, _wary() the one that scares most.
var _calm := PackedFloat32Array()     ## of each, see Greeting
var _time := 0.0
var _hush := 3.0         # time until the next new species may return
var _splashes: Array[GPUParticles3D] = []
var _next_splash := 0

static var _meshes := {}
static var _mats := {}


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 1      # after the robots, or a bird on one trails behind


## spots: optional arrays of Vector3 "perch" (roof edges, wires, posts), "meadow" (open ground), "water".
func setup(world_, city_key: String, spots: Dictionary = {}) -> void:
	world = world_
	_rng.seed = hash(city_key)
	for s in _species:
		s.node.queue_free()
	_species.clear()
	_taken.clear()
	_find_spots(spots)
	var city: Dictionary = CITIES.get(city_key, {})
	for id: String in Array(COMMON) + city.get("add", []):
		var s := Species.new()
		s.id = id
		s.d = SPECIES[id].duplicate()
		s.how = s.d.how
		if not s.how in ["soar", "insect"] and not s.d.has("gone"):
			s.d.count = ceili(s.d.count * CROWD)
		s.at = city.get("at", {}).get(id, s.d.at)
		s.title = city.get("names", {}).get(id, s.d.name)
		s.tints = city.get("tints", {}).get(id, s.d.get("tints", [Color.WHITE]))
		if s.how in ["swim", "leap", "porpoise"] and _spots.water.is_empty():
			continue
		if (s.how == "haul" or s.d.get("spot", "") == "shore") and _spots.shore.is_empty():
			continue
		_make_node(s)
		_species.append(s)
	_species.sort_custom(func(a: Species, b: Species) -> bool: return a.at < b.at)


## Display names of everything that has appeared so far.
func get_seen() -> Array:
	return _seen.duplicate()


## Restore a save, before or after setup(): these species do not trigger species_arrived again.
func set_seen(a: Array) -> void:
	_seen = a.duplicate()


## Every name this city can show, in order of arrival.
func get_all_species() -> Array:
	return _species.map(func(s: Species) -> String: return s.title)


## Only those that left and can come back, not the animals of the ruin.
func returning() -> Array[String]:
	var out: Array[String] = []
	for s in _species:
		if s.at > .05:
			out.append(s.title)
	return out


func count() -> int:
	var n := 0
	for s in _species:
		n += s.list.size()
	return n


func _process(dt: float) -> void:
	if world:
		tick(minf(dt, .1))


## The healing that decides which species are here.
func _alive() -> float:
	return world.heal


func _look_near(p: Vector3) -> void:
	for e in _eyes:
		if e.distance_squared_to(p) < _eye.distance_squared_to(p):
			_eye = e


## How near _eye may come before this animal flees. A robot that stands still is let nearer.
func _wary(a: Animal, flee: float, dt: float) -> float:
	a.trust = maxf(0.0, a.trust - dt)
	var out := flee
	var least := INF
	for i in _eyes.size():
		var f := flee * (1.0 - _calm[i])
		var gap := _eyes[i].distance_to(a.pos) - f
		if gap < least:
			least = gap
			out = f
			_eye = _eyes[i]
	return 0.0 if a.trust > 0.0 else out


## The animals near a place that can be met, as [Species, Animal]. Not those of the ruin, nor any that never land.
func around(p: Vector3, r: float) -> Array:
	var out := []
	for s in _species:
		if _meets(s):
			for a in s.list:
				if a.host == null and a.perch == null and a.state != FLY and a.pos.distance_squared_to(p) < r * r:
					out.append([s, a])
	return out


## The birds in the air near a place.
func flying(p: Vector3, r: float) -> Array[Animal]:
	var out: Array[Animal] = []
	for s in _species:
		if s.how in ["flock", "soar"]:
			for a in s.list:
				if (a.state == FLY or s.how == "soar") and a.fade > .5 and a.pos.distance_squared_to(p) < r * r:
					out.append(a)
	return out


## Those that come ashore: not what only swims, soars or leaps. A duck ("air") flies over from the water.
func _meets(s: Species) -> bool:
	return s.at > .05 and (s.how in ["flock", "walk"] or s.d.has("air"))


## Can the player ever meet it? By name.
func can_meet(title: String) -> bool:
	return _species.any(func(s: Species) -> bool: return s.title == title and _meets(s))


## Metres from the middle of an animal of size 1 to its nose.
static func nose(s: Species) -> float:
	return float(LOOK[s.d.model].body_len) * (.75 if s.how == "walk" else .5)


## Sends an animal to a robot that stands still.
func come(s: Species, a: Animal, to: Vector3, host: Greeting) -> void:
	a.host = host
	a.goal = to
	a.want_look = 0.0
	match s.how:
		"flock", "swim":
			if a.on_perch >= 0:
				_taken.erase(a.on_perch)
				a.on_perch = -1
			_launch(s, a, to)
		"walk":
			a.state = MOVE
			a.t = Greeting.STAY


## Sends a bird to sit on a robot.
func visit(s: Species, a: Animal, to: Vector3, perch: Perch) -> void:
	if a.on_perch >= 0:
		_taken.erase(a.on_perch)
		a.on_perch = -1
	a.perch = perch
	_launch(s, a, to)


## A guest turns to its host. When the robot holds out its hand, small ones hop and big ones put their head down to it.
func _attend(s: Species, a: Animal, dt: float) -> void:
	var to := a.host.player.position - a.pos
	a.yaw = rotate_toward(a.yaw, atan2(-to.x, -to.z), dt * 3.5)
	a.t = 1.0
	var small := float(LOOK[s.d.model].body_len) < .6
	var glad := a.host.touching()
	a.want_look = (-.5 if small else .20 + .08 * sin(_time * 3.0)) if glad else -.15
	if glad and small:
		a.amp = .75
		a.phase += dt * 11.0
	else:
		a.amp = move_toward(a.amp, 0.0, dt * 4.0)


func tick(dt: float) -> void:
	_time += dt
	_hush -= dt
	_eyes.clear()
	_calm.clear()
	if "players" in world and not world.players.is_empty():
		for p in world.players:
			_eyes.append(p.global_position)
			_calm.append(p.greeting.calm)
		_eye = _eyes[0]
	elif player:
		_eye = player.global_position
	elif is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam:
			_eye = cam.global_position
	var heal := _alive()
	for s in _species:
		_populate(s, heal, dt)
		if s.list.is_empty() or s.how == "insect":
			continue
		match s.how:
			"flock":
				_flock(s, dt)
			"soar":
				_soar(s, dt)
			"walk":
				_walk(s, dt)
			"swim":
				_swim(s, dt)
			"leap":
				_leap(s, dt)
			"porpoise":
				_porpoise(s, dt)
			"haul":
				_haul(s, dt)
		_upload(s)


# ---- arrival ------------------------------------------------------------------------------------

func _populate(s: Species, heal: float, dt: float) -> void:
	s.wait -= dt
	if s.wait > 0.0:
		return
	s.wait = _rng.randf_range(.5, 1.6)
	var want := 0
	var new_here := s.at > .05 and not s.title in _seen
	if new_here and _hush > 0.0:
		s.wait = .3         # one arrival at a time, so that each can be noticed
		return
	if heal >= s.at:
		var full: int = s.d.count
		want = clampi(int(s.d.get("first", 1)) + int(full * (heal - s.at) / .18), 0, full)
		if s.d.has("gone"):
			want = int(want * (1.0 - .8 * smoothstep(.35, s.d.gone, heal)))
	if s.how == "insect":
		if want > 0 and s.list.is_empty():
			_seed_insects(s)
			_announce(s)
		return
	if want > s.list.size():
		var a := Animal.new()
		if _spawn(s, a):
			var z: Vector2 = s.d.get("sizes", Vector2(.94, 1.06))
			a.size = float(s.d.get("size", 1.0)) * _rng.randf_range(z.x, z.y)
			var k := _rng.randf_range(.92, 1.08)
			a.tint = s.tints[_rng.randi() % s.tints.size()] * Color(k, k, k)
			a.phase = _rng.randf() * TAU
			s.list.append(a)
			_announce(s)
	elif want < s.list.size() and s.d.has("gone"):
		s.list[s.list.size() - 1].leaving = true


func _announce(s: Species) -> void:
	if not s.title in _seen:
		_seen.append(s.title)
		if s.at > .05:
			_hush = PAUSE
			species_arrived.emit(s.title)


func _spawn(s: Species, a: Animal) -> bool:
	match s.how:
		"flock":
			_choose_landing(s, a)
			var out := _rng.randf() * TAU
			a.pos = a.goal + Vector3(cos(out) * 65, _rng.randf_range(18, 30), sin(out) * 65)
			a.fade = 1.0
			_launch(s, a, a.goal)
		"soar":
			var c: Vector3 = _pick("water" if s.id in ["gull", "pelican"] and not _spots.water.is_empty() else "meadow")
			if s.d.has("line") and not s.list.is_empty():
				var lead := s.list[0]
				a.side = lead.side
				a.r = lead.r
				a.a = lead.a - 1.9 * s.list.size() / a.r
				a.arc = lead.arc + .25 * s.list.size()
			else:
				a.side = c + Vector3(_rng.randf_range(-12, 12), 0, _rng.randf_range(-12, 12))
				a.r = _rng.randf_range(s.d.radius.x, s.d.radius.y)
				a.a = _rng.randf() * TAU
				a.arc = _rng.randf_range(s.d.alt.x, s.d.alt.y)
			a.dur = 1.0 if s.d.has("line") or _rng.randf() < .7 else -1.0
			a.t = 1.0        # how far out it still is while arriving
			a.fade = 1.0
		"walk":
			a.home = _pick("meadow", s.id == "rat")
			for i in 8:
				_look_near(a.home)
				if Vector2(a.home.x - _eye.x, a.home.z - _eye.z).length() > 18.0:
					break
				a.home = _pick("meadow", s.id == "rat")
			if s.id == "deer" and not s.list.is_empty():
				a.home = s.list[0].home
			a.pos = _ground_near(a.home, float(s.d.roam) * .6)
			_look_near(a.pos)
			if Vector2(a.pos.x - _eye.x, a.pos.z - _eye.z).length() < 9.0:
				return false        # never pop up in front of the player
			a.yaw = _rng.randf() * TAU
			a.t = _rng.randf() * 3.0
		"swim":
			a.home = _spots.water[0] if not s.list.is_empty() else _pick("water")
			if not s.list.is_empty():
				a.home = s.list[0].home
			a.pos = _water_near(a.home, 4.0 if s.id == "duck" else 7.0)
			a.goal = a.pos
			a.yaw = _rng.randf() * TAU
		"leap":
			a.home = _pick("water")
			a.t = _rng.randf_range(0, s.d.wait.y)
			a.state = IDLE
			a.fade = 1.0
		"porpoise":
			if s.list.is_empty():
				a.side = _widest_water()
				a.r = _water_radius(a.side)
				if a.r < 3.0:
					return false
				a.a = _rng.randf() * TAU
			else:
				var lead := s.list[0]
				a.side = lead.side
				a.r = maxf(lead.r - (s.list.size() % 3) * 1.1, 2.5)
				a.a = lead.a - 2.2 * s.list.size() / a.r
			a.a -= .3
			a.arc = .5
			a.fade = 1.0
		"haul":
			var c: Vector3 = _spots.shore[0] if s.list.is_empty() else s.list[0].home
			for i in 20:
				a.home = c if s.list.is_empty() else s.list[0].home
				a.pos = _ground_near(c, 1.5 + s.list.size() * .75)
				var free := true
				for b in s.list:
					if b.pos.distance_squared_to(a.pos) < 2.2:
						free = false
				if free:
					break
			_look_near(a.pos)
			if a.pos.distance_to(_eye) < 7.0:
				return false
			a.yaw = _rng.randf() * TAU
	return true


func _seed_insects(s: Species) -> void:
	var n: int = s.d.count
	s.buf.resize(n * 20)
	s.mm.instance_count = n
	var clump := Vector3.ZERO
	for i in n:
		var fly := s.id == "flies"
		if i % (15 if fly else 5) == 0:
			clump = _pick("meadow") + Vector3(_rng.randf_range(-14, 14), 0, _rng.randf_range(-14, 14))
		var spread := .6 if fly else 4.0
		var p := clump + Vector3(_rng.randfn(0, spread), 0, _rng.randfn(0, spread))
		p.y = maxf(world.height_at(p.x, p.z), world.water_level) + (.25 if fly else .35)
		var a := Animal.new()
		a.size = float(s.d.size) * _rng.randf_range(.85, 1.2)
		s.list.append(a)
		s.mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * a.size), p))
		s.mm.set_instance_color(i, s.tints[_rng.randi() % s.tints.size()])
		s.mm.set_instance_custom_data(i, Color(_rng.randf(), _rng.randf_range(1.6, 2.8) if fly else _rng.randf_range(.55, .95), .35 if fly else _rng.randf_range(1.0, 2.2), 1))
	s.mm.visible_instance_count = n


# ---- birds that perch, forage and fly up ----------------------------------------------------------

func _flock(s: Species, dt: float) -> void:
	var flee: float = s.d.flee
	var flaps: float = s.d.flaps * TAU
	var calm: float = s.d.get("calm", 1.0)
	var startled := -1
	for i in s.list.size():
		var a := s.list[i]
		if a.state == FLY:
			_fly(s, a, dt, flaps)
			continue
		if a.perch:
			a.perch.pose(a, dt)
			_settle(a, dt, calm)
			continue
		var near := _wary(a, flee, dt)
		var dx := a.pos.x - _eye.x
		var dz := a.pos.z - _eye.z
		var d2 := dx * dx + dz * dz
		a.t -= dt
		if d2 < near * near and absf(a.pos.y - _eye.y) < near * 1.2 and a.t < 90.0:
			a.t = 100.0 + _rng.randf() * .25       # startled: up in a moment
			startled = i
		if a.t > 90.0 and a.t < 100.0:
			_choose_landing(s, a)
			_launch(s, a, a.goal)
			continue
		if a.host and a.t < 90.0:
			_attend(s, a, dt)
			a.pos.y = world.height_at(a.pos.x, a.pos.z) + absf(sin(a.phase * .5)) * .06 * a.amp
		elif a.state == MOVE:
			var to := a.goal - a.pos
			to.y = 0
			var dist := to.length()
			var v := (.35 if calm < 2.0 else .28)
			if dist < .05 or a.t < 0.0:
				a.state = IDLE
				a.t = _rng.randf_range(.6, 2.5) * calm
				a.want_look = 0.0
			else:
				a.yaw = rotate_toward(a.yaw, atan2(-to.x, -to.z), dt * 5.0)
				a.pos.x -= sin(a.yaw) * v * dt
				a.pos.z -= cos(a.yaw) * v * dt
				a.phase += dt * (14.0 if calm < 2.0 else 3.4)
				a.amp = .7
				var g: float = world.height_at(a.pos.x, a.pos.z)
				a.pos.y = g + (absf(sin(a.phase * .5)) * .035 if s.d.has("hops") else 0.0)
		else:
			a.amp = move_toward(a.amp, 0.0, dt * 5.0)
			if a.t < 0.0:
				var k := _rng.randf()
				a.t = _rng.randf_range(.5, 2.2) * calm
				if k < .02 / calm + .005 and i % 3 == 0:
					startled = i         # sometimes they just go
				elif a.on_perch >= 0:
					a.want_look = _rng.randf_range(-.15, .3)
					a.yaw += _rng.randf_range(-.6, .6)
					if k > .94:
						a.t = 100.0
				elif k < .55:
					a.want_look = 1.0
					a.t = _rng.randf_range(.3, 1.0) * calm
				elif k < .7:
					a.want_look = -.1
				else:
					var g := _ground_near(a.pos, 1.2) if s.d.spot != "shore" else _shore_near(a.pos, 1.5)
					a.goal = g
					a.state = MOVE
					a.want_look = 0.0
					a.t = 4.0
		_settle(a, dt, calm)
	if startled >= 0:       # alarm spreads to the neighbours
		var c := s.list[startled].pos
		for a in s.list:
			if a.state != FLY and a.host == null and a.perch == null and a.trust <= 0.0 and a.t < 90.0 and a.pos.distance_squared_to(c) < 36.0:
				a.t = 100.0 + _rng.randf() * .7


## On its feet again after a flight.
func _settle(a: Animal, dt: float, calm: float) -> void:
	a.look = move_toward(a.look, a.want_look, dt * (5.0 if calm < 2.0 else 1.3))
	a.pose = move_toward(a.pose, 1.0, dt * 4.0)
	a.pitch = move_toward(a.pitch, 0.0, dt * 4.0)
	a.roll = move_toward(a.roll, 0.0, dt * 4.0)


func _choose_landing(s: Species, a: Animal) -> void:
	if a.on_perch >= 0:
		_taken.erase(a.on_perch)
		a.on_perch = -1
	var kind: String = s.d.spot
	if kind == "perch" and not _spots.perch.is_empty() and _rng.randf() < .65:
		for i in 5:
			var k := _rng.randi() % int(_spots.perch.size())
			var p: Vector3 = _spots.perch[k]
			_look_near(p)
			if not _taken.has(k) and Vector2(p.x - _eye.x, p.z - _eye.z).length() > float(s.d.flee) * 1.3:
				_taken[k] = true
				a.on_perch = k
				a.goal = p
				return
	# stay with the flock most of the time
	var c := Vector3.INF
	if not s.list.is_empty() and _rng.randf() < .85:
		var b := s.list[_rng.randi() % s.list.size()]
		if b != a and b.on_perch < 0:
			c = b.goal if b.state == FLY else b.pos
			_look_near(c)
			if Vector2(c.x - _eye.x, c.z - _eye.z).length() < float(s.d.flee) * 2.0:
				c = Vector3.INF
	if c == Vector3.INF:
		for i in 6:
			c = _pick("shore" if kind == "shore" else "meadow", s.id == "crow")
			_look_near(c)
			if Vector2(c.x - _eye.x, c.z - _eye.z).length() > float(s.d.flee) * 2.0:
				break
	a.goal = _shore_near(c, 3.5) if kind == "shore" else _ground_near(c, 3.0)


func _launch(s: Species, a: Animal, to: Vector3) -> void:
	a.state = FLY
	a.from = a.pos
	a.goal = to
	var d := to - a.pos
	var flat := Vector2(d.x, d.z).length()
	a.dur = maxf(1.2, flat * 1.15 / float(s.d.get("air", s.d.speed)) + .5)
	a.arc = clampf(flat * .16, 1.5, 9.0) * _rng.randf_range(.8, 1.3)
	if _blocked(a.pos + Vector3(0, a.arc, 0), to + Vector3(0, a.arc, 0)):
		a.arc += 14.0
	a.side = Vector3(-d.z, 0, d.x).normalized() * flat * _rng.randf_range(-.22, .22)
	a.t = 0.0
	a.want_look = 0.0


func _fly(s: Species, a: Animal, dt: float, flaps: float) -> void:
	a.t += dt / a.dur
	var u := minf(a.t, 1.0)
	var e := lerpf(u, u * u * (3.0 - 2.0 * u), .75)
	var hump := 4.0 * e * (1.0 - e)
	var p := a.from.lerp(a.goal, e) + a.side * hump
	p.y += a.arc * hump + sin(u * a.dur * 1.7 + a.phase * .01) * .12 * hump
	var v := (p - a.pos) / maxf(dt, .001)
	a.pos = p
	var flat := Vector2(v.x, v.z).length()
	if flat > .05:
		var y := atan2(-v.x, -v.z)
		var turn := angle_difference(a.yaw, y)
		a.yaw = lerp_angle(a.yaw, y, minf(1.0, dt * 9.0))
		a.roll = lerpf(a.roll, clampf(turn * 3.0, -.9, .9), minf(1.0, dt * 5.0))
	var climb := atan2(v.y, maxf(flat, 1.0))
	a.pitch = lerpf(a.pitch, clampf(climb * .7, -.6, .7) + smoothstep(.9, 1.0, u) * .5, minf(1.0, dt * 6.0))
	# flap hard while climbing and braking, rest in between
	var rest := .25 + .75 * smoothstep(-.2, .3, sin(u * a.dur * 2.1 + a.size * 90.0))
	var effort := maxf(rest * .8, maxf(clampf(climb * 2.5, 0.0, 1.0), maxf(1.0 - u * 5.0, smoothstep(.86, .97, u))))
	a.amp = lerpf(a.amp, effort, minf(1.0, dt * 7.0))
	a.phase += dt * flaps * (.75 + .35 * effort)
	a.pose = move_toward(a.pose, 0.0 if u < .985 else 1.0, dt * 7.0)
	a.look = move_toward(a.look, 0.0, dt * 4.0)
	if u >= 1.0:
		a.state = IDLE
		a.t = _rng.randf_range(.5, 3.0) * float(s.d.get("calm", 1.0))


# ---- soaring --------------------------------------------------------------------------------------

func _soar(s: Species, dt: float) -> void:
	var v: float = s.d.speed
	var flaps: float = s.d.flaps * TAU
	for i in s.list.size():
		var a := s.list[i]
		a.t = move_toward(a.t, 0.0, dt * .06)
		a.a += a.dur * v / a.r * dt
		var lead := s.list[0] if s.d.has("line") else a
		var wob := lead.size * 50.0
		# circles drift, breathe and rise in the thermal
		var cx := a.side.x + sin(_time * .031 + wob) * 16.0
		var cz := a.side.z + cos(_time * .027 + wob) * 16.0
		var r := a.r * (1.0 + .18 * sin(_time * .11 + wob)) + a.t * 90.0
		var x := cx + cos(a.a) * r
		var z := cz + sin(a.a) * r
		var y := a.arc * (1.0 + .16 * sin(_time * .09 + wob + a.a * .5)) + a.t * 12.0
		y += maxf(world.height_at(cx, cz), world.water_level) if i == 0 or not s.d.has("line") else s.list[0].from.y
		if i == 0:
			a.from.y = maxf(world.height_at(cx, cz), world.water_level)
		var vx := x - a.pos.x
		var vz := z - a.pos.z
		if vx * vx + vz * vz > 1e-7:
			a.yaw = lerp_angle(a.yaw, atan2(-vx, -vz), minf(1.0, dt * 6.0))
		a.pos = Vector3(x, y, z)
		a.roll = lerpf(a.roll, -a.dur * clampf(v * v / (9.8 * r) * 1.3, .05, .6) + sin(_time * .7 + wob + i) * .06, minf(1.0, dt * 2.0))
		a.pitch = .03 + .03 * sin(_time * .5 + i)
		# a few lazy beats, then a long glide; a line of pelicans passes the beat down the line
		var beat := sin(_time * (.55 if s.d.has("line") else .42 + a.size * .1) - i * .35 + wob)
		a.amp = move_toward(a.amp, .75 if beat > .62 else .03, dt * 1.6)
		a.phase += dt * flaps
		a.look = .12 + .1 * sin(_time * .4 + i * 2.0)
		a.pose = 0.0


# ---- on foot --------------------------------------------------------------------------------------

func _walk(s: Species, dt: float) -> void:
	var flee: float = s.d.flee
	var stride: float = s.d.stride
	var hop: float = s.d.get("hop", 0.0)
	var graze: float = s.d.get("graze", 0.0)
	var gone := -1
	for i in s.list.size():
		var a := s.list[i]
		var near := _wary(a, flee, dt)
		a.fade = move_toward(a.fade, 0.0 if a.leaving and a.pos.distance_squared_to(_eye) > 200.0 else 1.0, dt * 1.5)
		if a.leaving and a.fade <= 0.0:
			gone = i
		var dx := a.pos.x - _eye.x
		var dz := a.pos.z - _eye.z
		var d := sqrt(dx * dx + dz * dz)
		a.t -= dt
		if a.state != FLEE and d < near:
			a.state = FLEE
			a.t = _rng.randf_range(2.5, 4.5)
			a.goal = _escape(a, dx / maxf(d, .1), dz / maxf(d, .1), flee)
			for b in s.list:        # the herd goes together
				if b != a and b.state != FLEE and b.trust <= 0.0 and b.pos.distance_squared_to(a.pos) < 80.0 and s.id == "deer":
					b.state = FLEE
					b.t = _rng.randf_range(2.5, 4.0)
					b.goal = a.goal + (b.pos - a.pos) * .8
		if a.state == IDLE:
			if a.host:
				_attend(s, a, dt)
			else:
				a.amp = move_toward(a.amp, 0.0, dt * 4.0)
				if d < near * 1.7:
					a.want_look = -.22       # head up, watching
					a.t = maxf(a.t, .5)
			if a.t <= 0.0:
				if _rng.randf() < .5:
					a.state = MOVE
					a.goal = _ground_near(a.home, s.d.roam)
					a.t = 12.0
					a.want_look = 0.0
				else:
					a.want_look = 1.0 if _rng.randf() < graze else _rng.randf_range(-.2, .1)
					a.t = _rng.randf_range(s.d.still.x, s.d.still.y)
		else:
			var tx := a.goal.x - a.pos.x
			var tz := a.goal.z - a.pos.z
			var left := sqrt(tx * tx + tz * tz)
			var top: float = s.d.run if a.state == FLEE else maxf(s.d.speed * 2.0, 2.4) if a.host else s.d.speed
			if left < maxf(.25, top * .12) or a.t <= 0.0:
				if a.state == FLEE and d < near * 1.6:
					a.goal = _escape(a, dx / maxf(d, .1), dz / maxf(d, .1), flee)
					a.t = 3.0
				else:
					a.state = IDLE
					a.t = _rng.randf_range(s.d.still.x, s.d.still.y) * .6
					a.want_look = -.2 if d < near * 2.0 else (1.0 if _rng.randf() < graze else 0.0)
					a.home = a.home.lerp(a.pos, .3)
			else:
				var ty := atan2(-tx, -tz)
				var off := angle_difference(a.yaw, ty)
				a.yaw = rotate_toward(a.yaw, ty, dt * (7.0 if a.state == FLEE else 3.0))
				a.r = move_toward(a.r, top * maxf(.25, 1.0 - absf(off) * .5), dt * top * 2.5)
				var nx := a.pos.x - sin(a.yaw) * a.r * dt
				var nz := a.pos.z - cos(a.yaw) * a.r * dt
				if _wet(nx, nz) and not _wet(a.pos.x, a.pos.z):
					a.goal = a.home
					a.yaw += dt * 6.0
				else:
					a.pos.x = nx
					a.pos.z = nz
				a.amp = move_toward(a.amp, clampf(.45 + .55 * a.r / float(s.d.run), .45, 1.0), dt * 5.0)
				a.phase += a.r * dt / stride * TAU * (.5 if hop == 0.0 else .75)
				a.want_look = 0.0
		if a.state == IDLE:
			a.r = move_toward(a.r, 0.0, dt * 8.0)
		var g: float = world.height_at(a.pos.x, a.pos.z)
		var ahead: float = world.height_at(a.pos.x - sin(a.yaw) * .4, a.pos.z - cos(a.yaw) * .4)
		a.pitch = lerpf(a.pitch, atan2(ahead - g, .4), minf(1.0, dt * 8.0))
		a.pos.y = g
		if hop > 0.0:
			var h := maxf(0.0, sin(a.phase)) * a.amp
			a.pos.y += h * hop * (1.0 + a.r * .25)
		a.look = move_toward(a.look, a.want_look, dt * (1.1 if s.id == "deer" else 2.5))
	if gone >= 0:
		s.list.remove_at(gone)


func _escape(a: Animal, dx: float, dz: float, flee: float) -> Vector3:
	var best := a.pos
	for i in 5:
		var ang := _rng.randf_range(-.35, .35) * (1 + i)
		var o := Vector2(dx, dz).rotated(ang) * flee * _rng.randf_range(1.2, 1.9)
		best = Vector3(a.pos.x + o.x, 0, a.pos.z + o.y)
		if not _wet(best.x, best.z) and not _blocked(a.pos + Vector3.UP * .5, Vector3(best.x, a.pos.y + .5, best.z)):
			break
	return best


# ---- in and on the water --------------------------------------------------------------------------

func _swim(s: Species, dt: float) -> void:
	var flee: float = s.d.flee
	for a in s.list:
		a.fade = move_toward(a.fade, 1.0, dt)
		if a.state == FLY:
			_fly(s, a, dt, float(s.d.flaps) * TAU)
			continue
		a.t -= dt
		if a.host or not world.is_water(a.pos.x, a.pos.z):      # ashore, until nobody needs it there
			var least := _wary(a, flee, dt)
			if a.t < 0.0 or a.pos.distance_squared_to(_eye) < least * least:
				_launch(s, a, _water_near(a.home, 4.0))
				continue
			if a.host:
				_attend(s, a, dt)
			a.pose = 1.0
			a.pitch = move_toward(a.pitch, 0.0, dt * 4.0)
			a.roll = move_toward(a.roll, 0.0, dt * 4.0)
			a.look = move_toward(a.look, a.want_look, dt * 3.0)
			a.pos.y = world.height_at(a.pos.x, a.pos.z) + absf(sin(a.phase * .5)) * .05 * a.amp
			continue
		var to := Vector2(a.goal.x - a.pos.x, a.goal.z - a.pos.z)
		var wary := _wary(a, flee, dt)
		var near := a.pos.distance_squared_to(_eye) < wary * wary
		if to.length_squared() < .1 or a.t < 0.0:
			a.goal = _water_near(a.home, 6.0)
			a.t = _rng.randf_range(6, 14)
			a.dur = _rng.randf_range(.15, 1.0)
		if near and a.dur < 2.0:
			var o := Vector2(a.pos.x - _eye.x, a.pos.z - _eye.z).normalized() * 5.0
			if world.is_water(a.pos.x + o.x, a.pos.z + o.y):
				a.goal = Vector3(a.pos.x + o.x, 0, a.pos.z + o.y)
				a.dur = 2.4
				a.t = 3.0
		var v: float = s.d.speed * a.dur
		a.r = move_toward(a.r, v, dt * .8)
		a.yaw = rotate_toward(a.yaw, atan2(-to.x, -to.y), dt * (.35 + a.r))
		var nx := a.pos.x - sin(a.yaw) * a.r * dt
		var nz := a.pos.z - cos(a.yaw) * a.r * dt
		if world.is_water(nx - sin(a.yaw) * .4, nz - cos(a.yaw) * .4):
			a.pos.x = nx
			a.pos.z = nz
		else:
			a.goal = a.home
			a.yaw += dt * 1.5
		a.pos.y = world.water_level - float(s.d.sink) + sin(_time * 1.3 + a.phase * .02 + a.size * 60.0) * .012
		a.phase += dt * (2.0 + a.r * 5.0)
		a.amp = .35 if s.id == "manatee" else .4
		if s.id == "duck":       # dabble
			a.pose = 1.0
			a.look = move_toward(a.look, .9 if sin(_time * .5 + a.size * 200.0) > .82 else 0.0, dt * 3.0)
		else:
			a.pitch = sin(_time * .35 + a.size * 60.0) * .07


func _leap(s: Species, dt: float) -> void:
	for a in s.list:
		a.t -= dt
		if a.state == IDLE:
			a.pos.y = world.water_level - 3.0
			if a.t < 0.0:
				var p := _water_near(a.home, 7.0)
				a.yaw = _rng.randf() * TAU
				var h: float = s.d.height * _rng.randf_range(.6, 1.15)
				a.arc = h
				a.dur = 2.0 * sqrt(2.0 * h / 9.8)
				a.from = p
				a.goal = p + Vector3(-sin(a.yaw), 0, -cos(a.yaw)) * h * _rng.randf_range(1.0, 1.8)
				if not world.is_water(a.goal.x, a.goal.z):
					a.t = .3
					continue
				a.state = FLY
				a.t = a.dur
				_splash(p, a.size * .5)
		else:
			var u := 1.0 - a.t / a.dur
			a.pos = a.from.lerp(a.goal, u)
			a.pos.y = world.water_level - .12 + a.arc * 4.0 * u * (1.0 - u)
			var run := Vector2(a.goal.x - a.from.x, a.goal.z - a.from.z).length()
			a.pitch = atan2(a.arc * 4.0 * (1.0 - 2.0 * u), run)
			a.roll = sin(u * 3.0) * .5
			a.phase += dt * 30.0
			a.amp = .9
			if a.t < 0.0:
				_splash(a.goal, a.size * .8)
				a.state = IDLE
				a.t = _rng.randf_range(s.d.wait.x, s.d.wait.y)


func _porpoise(s: Species, dt: float) -> void:
	var v: float = s.d.speed
	for i in s.list.size():
		var a := s.list[i]
		a.a += v / a.r * dt
		var before := sin(a.phase)
		a.phase += dt * (2.3 if a.arc < 1.0 else 1.55)
		var now := sin(a.phase)
		if before >= -.98 and now < -.98 or (before < 0.0 and now >= 0.0 and a.arc < .5):
			a.arc = _rng.randf_range(1.7, 2.5) if _rng.randf() < .28 else _rng.randf_range(.55, .75)
		var h := a.arc if now > 0.0 else .75
		var y: float = world.water_level - .42 + now * h
		a.pos = Vector3(a.side.x + cos(a.a) * a.r, y, a.side.z + sin(a.a) * a.r)
		a.yaw = -a.a - PI
		var rate := 2.3 if a.arc < 1.0 else 1.55
		a.pitch = atan2(cos(a.phase) * h * rate, v)
		a.roll = -.12
		a.amp = .55
		a.look = a.pitch * -.25
		if (before < .25) != (now < .25):
			_splash(Vector3(a.pos.x, world.water_level, a.pos.z), a.size * (1.4 if a.arc > 1.0 else .7))


func _haul(s: Species, dt: float) -> void:
	for a in s.list:
		a.fade = move_toward(a.fade, 1.0, dt)
		_look_near(a.pos)
		var near := a.pos.distance_squared_to(_eye) < 36.0
		a.look = move_toward(a.look, 1.0 if near else 0.0, dt * 1.5)
		a.amp = move_toward(a.amp, .8 if near else .12, dt)
		a.phase += dt * (5.0 if near else .7)
		a.pos.y = maxf(world.height_at(a.pos.x, a.pos.z), world.water_level - .4)


func _splash(p: Vector3, size: float) -> void:
	p.y = world.water_level
	splashed.emit(p, size)
	_look_near(p)
	if p.distance_squared_to(_eye) > 4900.0:
		return
	if _splashes.is_empty():
		_make_splashes()
	var g := _splashes[_next_splash]
	_next_splash = (_next_splash + 1) % _splashes.size()
	g.global_position = p
	g.scale = Vector3.ONE * clampf(size, .4, 2.0)
	g.restart()


# ---- places ---------------------------------------------------------------------------------------

func _find_spots(spots: Dictionary) -> void:
	_spots = {"perch": [], "meadow": [], "water": [], "shore": []}
	for k: String in ["perch", "meadow", "water"]:
		_spots[k] = Array(spots.get(k, []))
	var tries := 0
	while _spots.meadow.size() < 6 and tries < 200:
		tries += 1
		var p := Vector3(_rng.randf_range(-70, 70), 0, _rng.randf_range(-70, 70))
		if not world.is_water(p.x, p.z) and _spots.meadow.size() < 6 and (spots.get("meadow", []) as Array).is_empty():
			_spots.meadow.append(p)
	if _spots.meadow.is_empty():
		_spots.meadow.append(Vector3.ZERO)
	tries = 0
	while (spots.get("water", []) as Array).is_empty() and _spots.water.size() < 5 and tries < 600:
		tries += 1
		var p := Vector3(_rng.randf_range(-115, 115), 0, _rng.randf_range(-115, 115))
		if world.is_water(p.x, p.z) and world.is_water(p.x + 4, p.z) and world.is_water(p.x - 4, p.z) and world.is_water(p.x, p.z + 4) and world.is_water(p.x, p.z - 4):
			_spots.water.append(p)
	# walk out from the water to find gentle banks
	for w: Vector3 in _spots.water:
		for i in 16:
			var dir := Vector2.from_angle(TAU * i / 16)
			for k in range(1, 60):
				var x := w.x + dir.x * k * .7
				var z := w.z + dir.y * k * .7
				var h: float = world.height_at(x, z)
				if h > world.water_level - .22:
					if h < world.water_level + .7:
						_spots.shore.append(Vector3(x, h, z))
					break


func _pick(kind: String, sad := false) -> Vector3:
	var l: Array = _spots[kind]
	var best: Vector3 = l[_rng.randi() % l.size()]
	var score: float = world.heal_at(best.x, best.z)
	for i in 2:
		var p: Vector3 = l[_rng.randi() % l.size()]
		var h: float = world.heal_at(p.x, p.z)
		if (h < score) == sad and h != score:
			best = p
			score = h
	return best


func _ground_near(c: Vector3, r: float) -> Vector3:
	for i in 6:
		var o := Vector2.from_angle(_rng.randf() * TAU) * r * sqrt(_rng.randf())
		var x := c.x + o.x
		var z := c.z + o.y
		if not world.is_water(x, z) and not _blocked(Vector3(c.x, c.y + .6, c.z), Vector3(x, c.y + .6, z)):
			return Vector3(x, world.height_at(x, z), z)
	return Vector3(c.x, world.height_at(c.x, c.z), c.z)


func _shore_near(c: Vector3, r: float) -> Vector3:
	for i in 8:
		var o := Vector2.from_angle(_rng.randf() * TAU) * r * sqrt(_rng.randf())
		var h: float = world.height_at(c.x + o.x, c.z + o.y)
		if h > world.water_level - .28 and h < world.water_level + .5:
			return Vector3(c.x + o.x, h, c.z + o.y)
	return Vector3(c.x, world.height_at(c.x, c.z), c.z)


func _water_near(c: Vector3, r: float) -> Vector3:
	for i in 8:
		var o := Vector2.from_angle(_rng.randf() * TAU) * r * sqrt(_rng.randf())
		if world.is_water(c.x + o.x, c.z + o.y):
			return Vector3(c.x + o.x, world.water_level, c.z + o.y)
	return Vector3(c.x, world.water_level, c.z)


func _widest_water() -> Vector3:
	var best: Vector3 = _spots.water[0]
	for p: Vector3 in _spots.water:
		if _water_radius(p) > _water_radius(best):
			best = p
	return best


func _water_radius(c: Vector3) -> float:
	var r := 0.0
	while r < 13.0:
		r += 1.0
		for i in 12:
			var o := Vector2.from_angle(TAU * i / 12) * (r + 1.2)
			if not world.is_water(c.x + o.x, c.z + o.y) or world.height_at(c.x + o.x, c.z + o.y) > world.water_level - .5:
				return r - 1.0
	return r


var _goal_ray := PhysicsRayQueryParameters3D.new()


## Walls and big trash in the way? Only asked when an animal picks a new goal.
func _blocked(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree() or a.distance_squared_to(b) < .01:
		return false
	var space := get_world_3d().direct_space_state
	_goal_ray.from = a
	_goal_ray.to = b
	_goal_ray.collision_mask = 1 | TrashBodies.BIG
	return space != null and not space.intersect_ray(_goal_ray).is_empty()


# ---- drawing --------------------------------------------------------------------------------------

func _upload(s: Species) -> void:
	var n := s.list.size()
	var b := s.buf
	var k := 0
	for a in s.list:
		var z := a.size * a.fade
		var sy := sin(a.yaw)
		var cy := cos(a.yaw)
		var sx := sin(a.pitch)
		var cx := cos(a.pitch)
		var sr := sin(a.roll)
		var cr := cos(a.roll)
		# Basis.from_euler(pitch, yaw, roll) written out, row by row
		b[k] = (cy * cr + sy * sx * sr) * z
		b[k + 1] = (sy * sx * cr - cy * sr) * z
		b[k + 2] = sy * cx * z
		b[k + 3] = a.pos.x
		b[k + 4] = cx * sr * z
		b[k + 5] = cx * cr * z
		b[k + 6] = -sx * z
		b[k + 7] = a.pos.y
		b[k + 8] = (cy * sx * sr - sy * cr) * z
		b[k + 9] = (sy * sr + cy * sx * cr) * z
		b[k + 10] = cy * cx * z
		b[k + 11] = a.pos.z
		b[k + 12] = a.tint.r
		b[k + 13] = a.tint.g
		b[k + 14] = a.tint.b
		b[k + 15] = 1.0
		b[k + 16] = fposmod(a.phase, TAU * 2.0)
		b[k + 17] = a.amp
		b[k + 18] = a.pose
		b[k + 19] = a.look
		k += 20
	s.buf = b
	RenderingServer.multimesh_set_buffer(s.mm.get_rid(), b)
	if s.mm.visible_instance_count != n:
		s.mm.visible_instance_count = n


func _make_node(s: Species) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh(s.d.model)
	mm.custom_aabb = AABB(Vector3(-160, -20, -160), Vector3(320, 120, 320))
	mm.instance_count = s.d.count
	mm.visible_instance_count = 0
	s.mm = mm
	s.buf.resize(int(s.d.count) * 20)
	s.node = MultiMeshInstance3D.new()
	s.node.name = s.id
	s.node.multimesh = mm
	s.node.material_override = material(s.d.model)
	s.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if s.how == "insect" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(s.node)


func _make_splashes() -> void:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = .22
	m.direction = Vector3.UP
	m.spread = 32.0
	m.initial_velocity_min = .8
	m.initial_velocity_max = 3.2
	m.scale_min = .3
	m.scale_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(.055, .055)
	var sm := StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.albedo_color = Color(.85, .9, .92, .55)
	sm.roughness = .2
	q.material = sm
	for i in 6:
		var g := GPUParticles3D.new()
		g.amount = 42
		g.lifetime = .75
		g.one_shot = true
		g.explosiveness = .95
		g.emitting = false
		g.process_material = m
		g.draw_pass_1 = q
		add_child(g)
		_splashes.append(g)


static func material(model: String) -> ShaderMaterial:
	if not _mats.has(model):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/fauna.gdshader")
		var d: Dictionary = LOOK[model]
		for k: String in d:
			m.set_shader_parameter(k, d[k])
		_mats[model] = m
	return _mats[model]


## One mesh out of all parts of a model, with part number and pivots in the custom channels.
static func mesh(model: String) -> ArrayMesh:
	if _meshes.has(model):
		return _meshes[model]
	var scene: Node = load(DIR + model + ".glb").instantiate()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var idx := PackedInt32Array()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not PARTS.has(String(mi.name)):
			continue
		var piv := mi.position
		var up := mi.get_parent()
		var parent := 0
		var ppiv := Vector3.ZERO
		if up is MeshInstance3D and PARTS.has(String(up.name)):
			parent = PARTS[String(up.name)]
			ppiv = up.position
			piv += ppiv
		var part: int = PARTS[String(mi.name)]
		var arr := mi.mesh.surface_get_arrays(0)
		var base := v.size()
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if arr[Mesh.ARRAY_INDEX] == null or arr[Mesh.ARRAY_COLOR] == null:
			continue
		for p in pv:
			v.append(p + piv)
			c0.append_array([part, piv.x, piv.y, piv.z])
			c1.append_array([parent, ppiv.x, ppiv.y, ppiv.z])
		n.append_array(arr[Mesh.ARRAY_NORMAL])
		c.append_array(arr[Mesh.ARRAY_COLOR])
		uv.append_array(arr[Mesh.ARRAY_TEX_UV])
		for i: int in arr[Mesh.ARRAY_INDEX]:
			idx.append(base + i)
	scene.free()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_COLOR] = c
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_CUSTOM0] = c0
	out[Mesh.ARRAY_CUSTOM1] = c1
	out[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
	_meshes[model] = am
	return am


## Water, or so close to it that a walking animal would step off the bank.
func _wet(x: float, z: float) -> bool:
	return world.is_water(x, z) or world.is_water(x + 1.8, z) or world.is_water(x - 1.8, z) or world.is_water(x, z + 1.8) or world.is_water(x, z - 1.8)
