class_name BotManager
extends Node3D
## Keeps the number of bots in line with the Swarm upgrades and runs their simple behaviours.

var world: CityWorld
var player: Player
var bots: Array[Bot] = []
const CALLSIGNS := ["Pip", "Bolt", "Bean", "Juniper", "Gizmo", "Patch", "Rusty", "Bumble", "Scout", "Pixel", "Sprout", "Mochi"]
const TOPPERS := ["None", "Sprout", "Duck"]
const PAINT := ["Amber", "Mint", "Sky", "Rose"]
const INK := [Color("ffb03d"), Color("72ffd2"), Color("6fcbff"), Color("ff88ab")]
var lens: ClearLens
var _tiers := {}
var _ranks := {}       ## swarm upgrades the bots show
var _finder: WayFinder
var _options := {}
var _returning := false
var _detour: Bot
var _detour_goal := Vector3.ZERO
var _asked := false                 ## the bots need a way to the rally
var _runners: Array[Bot] = []       ## whose ways the finder works out now
var _party := 0.0                   ## s of the party that waits until the players can see it, see Cheer


func _ready() -> void:
	world.bots = self
	lens = ClearLens.new(world.players)
	for k in Data.BOT_EVOLVE:
		_tiers[k] = Evolution.bot_tier(k)
	_ranks = Evolution.bought(false)
	Game.stats_changed.connect(sync)
	sync.call_deferred()
	world.rally.called.connect(_answer)
	Game.zone_restored.connect(_celebrate)
	world.milestones.reached.connect(func(): _party = maxf(_party, Cheer.SHORT))
	_finder = WayFinder.of(world)
	_finder.wheels = true      # now, because it takes a few frames' time


## Draw a faded bot once behind the loading screen, or the first one in play would cost a long frame.
static func warm(camera: Camera3D) -> void:
	var m := Mats.model("res://assets/models/robots/picker_0.glb", Bot.faded_material())
	m.position = Vector3(0, 0, -3)
	camera.add_child(m)


func _exit_tree() -> void:
	_finder.finish()


## Upgrades are bought while the game is paused, so the rebuild plays when the player is back to see it.
func _process(dt: float) -> void:
	world.rally.tick(world.trash, dt)
	_lead()
	_cheer()
	var ranks := Evolution.bought(false)
	var refit := ranks != _ranks
	_ranks = ranks
	for k in _tiers:
		var t := Evolution.bot_tier(k)
		if t == _tiers[k]:
			if refit:
				for b in bots:
					if b.kind == k:
						b.rebuild(t, false)
			continue
		var better: bool = t > _tiers[k]
		_tiers[k] = t
		var mine := bots.filter(func(b): return b.kind == k)
		for b in mine:
			b.rebuild(t, better)
		if better and mine.size():
			_clank(player.position)
			Game.toast.emit("%s rebuilt: %s" % [Data.BOT_EVOLVE[k].title, Evolution.mark(t)], "watts")


func _celebrate(city: String, _zone: int) -> void:
	if city == world.key:
		_party = Cheer.FULL


## The party begins once the camera is back from its flight, and never behind the title screen.
func _cheer() -> void:
	if _party > 0 and not world.players.any(func(p: Player): return p.flight != null or p.input_locked):
		Cheer.party(world, bots, _party)
		_party = 0


## Forgets a party that has not begun yet.
func skip_cheer() -> void:
	_party = 0


## Every bot that comes hops and chirps, one shortly after the other. A picker with a full bin takes it home first.
func _answer() -> void:
	var n := 0
	for b in bots:
		if b.kind in ["breaker", "picker"]:
			b.answer(n * .09)
			n += int(b._reply >= 0)
	if n:
		Sfx.play("bot_chirp", -7)      # they may be far away, and the player must hear that they come
	_asked = true


## Give the bots that wait for it a way to the rally, around houses, water and piles.
func _lead() -> void:
	if _finder.busy():
		return
	if is_instance_valid(_detour):
		if not _options.is_empty():
			if not _asked and _detour._target == _detour_goal and _returning == (_detour.state == "home"):
				_detour._take_route(_options, _finder.destination, _finder.way)
		elif not _asked and _detour._rush > 0 and world.rally.at.distance_to(_detour_goal) < 2:
			_detour.follow(_finder.way)
		elif not _asked and _detour._target.distance_to(_detour_goal) < 2:
			_detour._route = _finder.way
			_detour._node = 0
		_detour = null
	_options.clear()
	if not _runners.is_empty():
		for i in _runners.size():
			if is_instance_valid(_runners[i]) and not _asked:      # asked again: it may be another place now
				_runners[i].follow(_finder.ways[i])
		_runners.clear()
	if not _asked:
		return
	_asked = false
	var starts: Array[Vector3] = []
	for b in bots:
		if b.waits:
			_runners.append(b)
			starts.append(b.position)
	if not starts.is_empty():
		_finder.find_all(world.trash, starts, world.rally.at)


func sync() -> void:
	for k in [["picker", "pickers"], ["breaker", "breakers"], ["hauler", "haulers"], ["sower", "sowers"]]:
		var have := bots.filter(func(b): return b.kind == k[0]).size()
		for i in int(Game.stat[k[1]]) - have:
			_add(k[0], have + i)
		if have > int(Game.stat[k[1]]):   # after a rewire
			for b in bots.duplicate():
				if b.kind == k[0] and have > int(Game.stat[k[1]]):
					bots.erase(b)
					b.queue_free()
					have -= 1


func _add(kind: String, n: int) -> void:
	var b := Bot.new()
	b.kind = kind
	b.tier = _tiers[kind]
	b.world = world
	b.index = n
	var a := n * 1.3 + kind.length()
	var o := world.dropoff.to_global(Vector3(-3.6, 0, -1.5))
	b.position = o + Vector3(cos(a), 0, sin(a)) * 1.6
	add_child(b)
	bots.append(b)
	_clank(b.position)


var _clanked := 0

## One sound, however many bots are built at once.
func _clank(at: Vector3) -> void:
	if Time.get_ticks_msec() - _clanked > 900:
		_clanked = Time.get_ticks_msec()
		Sfx.play_at("bot_build", at, -9)


class Bot extends Node3D:
	signal struck(target: int)

	var _pickup: Player
	var kind := ""
	var tier := 0
	var index := 0
	var world: CityWorld
	var player: Player:                 ## whoever is closest
		get: return world.nearest(position)
	var yaw := 0.0
	var state := "seek"
	var item := -1
	var stash: ScrapBundles.Bundle      ## for pickers: the bundle it is after
	var load_ := PackedFloat32Array([0, 0, 0, 0, 0])
	var amount := 0.0
	var _think := 0.0
	var _look_near := 0.0
	var _hit_t := 0.0
	var _stuck := 0.0
	var _travel := Travel.new()
	var _route := PackedVector2Array()
	var _node := 0
	var _target := Vector3.INF
	var _planned := false
	var _stops := {}
	var _dock := Vector3.INF
	var _best := INF
	var _retry := 0.0
	var _fall := 0.0
	var _unstable := 0.0
	var _boost := 0.0
	var _takeoff := 0.0
	var _bypass := Vector3.INF
	var _bypass_target := Vector3.INF
	var _bypass_left := 0.0
	var _bypass_retry := 0.0
	var _pad := Vector3.INF
	var _approach := Vector3.ZERO
	var _check_pad := 0.0
	var _dodge := 0.0
	var _t := randf() * 10
	var _goal := Vector3.ZERO
	var _model: Node3D
	var _parts := {}
	var _swing := 1.0
	var picker: PickerRig
	var _vel := 0.0
	var _pop := 1.0
	var _ram_z := 0.0
	var _scrap_ids := PackedInt32Array()
	var _rush := 0.0                    ## m/s while it was called by the player and is not there yet, else 0
	var _way := PackedVector2Array()    ## to the rally
	var _along := 0                     ## the point of it that comes next
	var _sent := false                  ## a breaker that a rally gave its item
	var waits := false                  ## stands still until it knows the way, a fraction of a second
	var cheer: Cheer                    ## while it celebrates or waits for its turn, else null
	var _reply := -1.0                  ## s until it answers the call
	var _middle := 0.0                  ## height of its middle, m
	var _radius := .5                   ## m, seen from above
	var _meshes: Array[MeshInstance3D] = []
	var _in_view := PackedFloat32Array([0, 0])      ## s in the zone of each player's lens, see ClearLens
	var _ghost := Vector2.ZERO          ## share of it that each player's camera leaves out

	var badge: Label3D
	var topper: Node3D
	var profile: Dictionary
	var platform: MeshInstance3D

	func refresh_badge() -> void:
		badge.text = BotManager.CALLSIGNS[int(profile.callsign)] + "  •  " + kind.capitalize()
		badge.modulate = BotManager.INK[int(profile.paint)]
		if topper:
			topper.queue_free()
			topper = null
		match int(profile.get("topper", 0)):
			1:
				topper = Mats.model("res://assets/models/flora/fern_1_leaves.glb")
				topper.scale = Vector3.ONE * .55
			2:
				topper = Mats.model("res://assets/models/fauna/duck.glb")
				topper.scale = Vector3.ONE * .65
		if topper:
			topper.position.y = _middle * 2
			add_child(topper)
		badge.position.y = _middle * 2 + (.65 if topper else .35)
		_show_ghost()

	func _ready() -> void:
		var crew: Dictionary = Game.record(world.key).get_or_add("crew", {})
		var number := index + 3 * ["picker", "breaker", "hauler", "sower"].find(kind)
		profile = crew.get_or_add("%s/%d" % [kind, index], {"callsign": posmod(number, BotManager.CALLSIGNS.size()), "paint": index % 4, "loads": 0})
		badge = Label3D.new()
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.pixel_size = .003
		badge.visibility_range_end = 9
		badge.outline_size = 10
		add_child(badge)
		_scrap_ids.resize(8)
		rebuild(tier, false)
		_goal = position

	func rebuild(t: int, show: bool) -> void:
		tier = t
		if _model:
			_model.queue_free()
		platform = null
		_parts = {}
		var mat := Mats.surf("bot", LOOK)
		_model = Mats.model("res://assets/models/robots/%s_%d.glb" % [kind, tier], mat)
		add_child(_model)
		for n in _model.find_children("*", "MeshInstance3D", true, false):
			_parts[String(n.name)] = n
		Fittings.mount("fit_%s_%d" % [kind, tier], _parts, Game.skills, mat)
		if kind == "picker":
			if not picker:
				picker = PickerRig.new()
			picker.mount(_model, _parts, tier)
		_measure()
		_meshes.assign(_model.find_children("*", "MeshInstance3D", true, false))
		refresh_badge()
		if _parts.has("ArmC"):
			_ram_z = _parts.ArmC.position.z
		if show:
			_pop = 0
			world.fx._fire("spark", global_position + Vector3(0, .6, 0), 1.2)
			world.fx._fire("dust", global_position, .8)

	const FOLLOW := 95.0                ## m from the player at which a bot catches up, in the large city
	const LOOK := {"grime": .2, "tex_scale": 1.6}

	static func faded_material() -> ShaderMaterial:
		return Mats.surf("bot_ghost", LOOK.merged({"ghostly": true}))

	func _measure() -> void:
		var box := AABB()
		for n: String in _parts:
			var x := Transform3D()
			var q: Node3D = _parts[n]
			while q != _model:
				x = q.transform * x
				q = q.get_parent()
			var part: AABB = x * _parts[n].mesh.get_aabb()
			box = box.merge(part) if box.size else part
		_middle = box.get_center().y
		_radius = maxf(box.size.x, box.size.z) * .5

	func middle() -> Vector3:
		return position + Vector3(0, _middle, 0) + (basis * cheer.off if cheer else Vector3.ZERO)

	## A bot that stays in front of a lens fades, for that camera only.
	func _fade(dt: float) -> void:
		var want := _ghost
		for i in world.players.size():
			var inside := world.bots.lens.depth(world.players[i], middle(), _radius, kind != "hauler") > 0
			_in_view[i] = clampf(_in_view[i] + (dt if inside else -dt), 0, ClearLens.PATIENCE * 1.5)
			var hide_ := _in_view[i] >= ClearLens.PATIENCE or inside and _ghost[i] > 0
			want[i] = move_toward(_ghost[i], ClearLens.FADED if hide_ else 0.0, dt * ClearLens.FADED / ClearLens.FADE_TIME)
		if want != _ghost:
			_ghost = want
			_show_ghost()

	func _show_ghost() -> void:
		badge.visible = _ghost == Vector2.ZERO
		if platform:
			platform.visible = badge.visible
		if topper:
			topper.visible = badge.visible
		var paint := int(profile.paint)
		var mat := Mats.surf("bot", LOOK)
		if _ghost:
			mat = faded_material()
		elif paint:
			mat = Mats.surf("crew_%d" % paint, LOOK.merged({"repaint": true, "crew_color": BotManager.INK[paint]}))
		for m in _meshes:
			m.material_override = mat
			if _ghost:
				m.set_instance_shader_parameter("ghost", _ghost)

	func stop_cheer() -> void:
		if cheer:
			cheer.end(self)
			cheer = null

	## True while it celebrates instead of working.
	func _cheers(dt: float) -> bool:
		if cheer == null or not cheer.step(self, dt):
			return false
		if kind == "hauler":
			_spin(dt)
		if kind == "sower":
			_walk()
		if cheer.done():
			stop_cheer()
		return true

	func answer(wait: float) -> void:
		stop_cheer()      # the player comes first
		_rush = world.rally.rush(position)
		_way.clear()
		_along = 0
		_boost = 0
		_fall = 0
		_route.clear()
		_reply = wait if kind == "breaker" or amount < Game.stat.bot_bin * .95 else -1.0
		_look_near = 0
		_planned = false
		_target = Vector3.INF
		_think = 0
		_stuck = 0
		item = -1
		stash = null
		waits = _reply >= 0
		if waits:
			state = "seek"

	## Runs to the place of a rally, once per call. Anywhere else, and on the way home, a bot keeps its own pace.
	func _pace(speed: float) -> float:
		if not world.rally.on() or world.rally.reached(position):
			_rush = 0
		return maxf(speed, _rush)

	func follow(way: PackedVector2Array) -> void:
		waits = false
		if _rush == 0:
			return
		_way = way
		_along = 0
		_rush = maxf(_rush, way.size() * WayFinder.STEP / Rally.ARRIVE)

	## Where to head on the way to the rally: a little further along the way, or straight there.
	func _toward(to: Vector3) -> Vector3:
		if _rush == 0:
			return to
		var here := Vector2(position.x, position.z)
		# Rejoin the route after being pushed off a corner by another bot.
		if _stuck > .35 or _along == 0:
			for n in range(_along + 1, mini(_along + 20, _way.size())):
				if _way[n].distance_to(here) < 2.5 or _way[n].distance_to(here) < _way[_along].distance_to(here):
					_along = n
		while _along < _way.size() and _way[_along].distance_to(here) < 1.5:
			_along += 1
		return to if _along >= _way.size() else Vector3(_way[_along].x, position.y, _way[_along].y)

	func eff() -> float:
		var e: float = Game.stat.bot_eff
		if player and position.distance_to(player.position) < 25:
			e *= Game.stat.bot_near
		return e

	func collect_point() -> Vector3:
		return to_global(picker.grip()) if picker else position + Vector3(0, .5, 0)

	func collect(m: int, u: float) -> bool:
		if amount >= Game.stat.bot_bin:
			return false
		load_[m] += u
		amount += u
		Game.diary.flow("load", "crew", u)
		if picker:
			picker.pickup(m)
		return true

	func _main_material() -> int:
		var r := randf() * maxf(.01, amount)
		for m in 5:
			r -= load_[m]
			if r <= 0:
				return m
		return 0

	## Ground bots compare routes to both sides of the truck, working
	## bin relays and the base. Drones fly directly to the nearest stop.
	func _dropoffs() -> Dictionary:
		var stops := {world.dropoff.tray(index): world.dropoff}
		for post in world.outposts.values():
			if post.accepts():
				stops[post.position] = post
		var t := world.truck
		if t and t.can_receive() and not t.pilot and absf(t.speed) < .2 and t.room() >= amount:
			for side in [-1, 1]:
				var at := t.to_global(Vector3(side * (Truck.HALF.x + .8), 0, .2 + (index % 3) * .9))
				stops[at] = t
		return stops

	func home() -> Vector3:
		var choices := _dropoffs()
		if choices != _stops:
			_stops = choices
			_dock = Vector3.INF
			_planned = false
			_route.clear()
		if state == "home" and _dock.is_finite():
			return _dock
		var nearest := Vector3.INF
		var best := INF
		for at: Vector3 in choices:
			var distance := position.distance_squared_to(at)
			if distance < best:
				best = distance
				nearest = at
		return nearest

	func _far_from_home() -> bool:
		return world.truck != null and position.distance_to(home()) > FOLLOW * 2

	func _mouth(at: Vector3) -> Vector3:
		var stop: Node3D = _stops[at]
		if stop is Truck:
			return stop.mouth(position)
		if stop is DistrictOutpost:
			return stop.position + Vector3.UP * .25
		return world.dropoff.mouth()

	## Nobody walks after a player for kilometers. Whoever is left behind comes on its thrusters once the player stops.
	func _keep_up() -> void:
		if world.truck == null or player == null or player.truck or player.velocity.length() > 9 or position.distance_to(player.position) < FOLLOW:
			return
		if state == "home" and amount > 0 and not _far_from_home():
			return
		for k in 8:
			var at: Vector3 = player.position + Vector3.FORWARD.rotated(Vector3.UP, index * 1.3 + kind.length() + k) * (4.0 + index % 3)
			at.y = world.trash.support(at)
			if not _travel.stable(world.trash, at, _foot()):
				continue
			world.fx.life(position)
			position = at + Vector3.UP * (2.4 if kind == "hauler" else 0.0)
			_bypass = Vector3.INF
			_bypass_retry = 0
			_fall = 0
			_route.clear()
			_pop = minf(_pop, .3)
			world.fx._fire("spark", position + Vector3(0, .5, 0), .8)
			item = -1
			stash = null
			state = "home" if amount > 0 else "seek"
			_dock = Vector3.INF
			_target = Vector3.INF
			_planned = false
			_dest = position
			_think = 0
			_stuck = 0
			return

	## Pickers hand their scrap over piece by piece.
	func _unload(dt: float, at: Vector3) -> void:
		_hit_t -= dt * Game.stat.bot_speed * eff() * picker.boost()
		var into := _stops[at] as Truck
		var to := _mouth(at) - position
		yaw += angle_difference(yaw, atan2(-to.x, -to.z)) * (1.0 - exp(-6.0 * dt))
		if _hit_t > 0:
			return
		_hit_t = .55
		var g := minf(amount, maxf(1.0, Game.stat.bot_bin * .25))
		var m := _main_material()
		var parts := PackedFloat32Array([0, 0, 0, 0, 0])
		for k in 5:
			parts[k] = load_[k] * g / maxf(.001, amount)
			load_[k] -= parts[k]
		if into:
			into.add(parts)
		else:
			world.press_add_all(parts)
		amount -= g
		Game.diary.flow("unload", "crew", g)
		world.toss(to_global(picker.mouth()), _mouth(at), m, into == null)
		if player and position.distance_to(player.position) < 25:
			Sfx.play_at("hit_metal", position, -19, 1.3)
		if amount < .05:
			if g > 0:
				_count_delivery()
			load_.fill(0)
			amount = 0
			_dock = Vector3.INF
			_planned = false
			state = "seek"
			if _rush > 0 and world.rally.on():      # called with a full bin: now it can come
				waits = true
				get_parent()._asked = true

	func _count_delivery() -> void:
		profile.loads += 1
		if int(profile.loads) % 20 == 0:
			Game.add_chips(1)
			var first: bool = profile.loads == 20 and not profile.has("topper")
			if first:
				profile.topper = 2
				refresh_badge()
			var found := "a Chip and a duck!" if first else "a spare Chip!"
			Game.toast.emit("%s found %s" % [BotManager.CALLSIGNS[int(profile.callsign)], found], "chips")

	func _deliver(at: Vector3) -> void:
		if amount > 0:
			_count_delivery()
		var into := _stops[at] as Truck
		if into:
			into.add(load_)
		else:
			world.press_add_all(load_)
		for n in 7:
			world.toss(position + Vector3(randf_range(-.3, .3), 1.0, randf_range(-.3, .3)), _mouth(at), _main_material(), into == null)
		load_ = PackedFloat32Array([0, 0, 0, 0, 0])
		amount = 0
		if player and position.distance_to(player.position) < 25:
			Sfx.play_at("deposit", position, -14, 1.25)

	func _physics_process(dt: float) -> void:
		_t += dt
		_retry -= dt
		if waits:
			_boost = 0
		_fade(dt)
		if _pop < 1:   # spring from small to full size
			_pop = minf(1, _pop + dt / .8)
			_model.scale = Vector3.ONE * (1.0 - exp(-5.0 * _pop) * cos(_pop * 13.0) * .5 * (1.0 - _pop))
		if _reply >= 0:
			_reply -= dt
			if _reply < 0:
				_pop = minf(_pop, .3)
				Sfx.play_at("bot_chirp", position, -4, .95 + .05 * (index % 4))
		_work(dt)
		# A rally or celebration can pause navigation halfway through a lift.
		if picker:
			picker.tick(self, dt, clampf(amount / Game.stat.bot_bin, 0, 1))

	func _work(dt: float) -> void:
		_boost = maxf(0, _boost - dt)
		if _rush > 0 and world.rally.on() and world.rally.reached(position) and position.y > maxf(world.rally.at.y + 2, world.trash.support(position) + .25):
			# Arriving over the rally is not landing there. Cut the jets and
			# settle before choosing a job or declaring arrival.
			_boost = 0
			_ground(dt)
			if _fall == 0:
				_rush = 0
			return
		if kind != "hauler" and _boost <= 0:
			_ground(dt)
		if _cheers(dt):
			return
		_keep_up()
		if waits:
			_vel = 0
			return
		match kind:
			"picker": _picker(dt)
			"breaker": _breaker(dt)
			"hauler": _hauler(dt)
			"sower": _sower(dt)

	func _foot() -> float:
		return clampf(_radius * .64, .24, .76)

	func shift(motion: Vector3) -> void:
		position = _travel.move(world.trash, position, motion, _foot(), Travel.STEP, maxf(.6, _middle * 2), true)

	## Compare alternative pickups in one terrain survey. Keep moving toward
	## the nearest candidate while the shared worker prices paths around walls.
	func _trip_options() -> Dictionary:
		if state == "home":
			return _stops.duplicate()
		var choices := {}
		var center := world.rally.at if world.rally.on() else position
		var radius := Rally.AREA if world.rally.on() else FOLLOW
		var scrap := world.scrap
		for i in scrap.MAX:
			if scrap.state[i] == 2 and not scrap.claimed[i] and scrap.p[i].distance_squared_to(center) <= radius * radius:
				choices[scrap.p[i]] = i
		for bundle in world.bundles.all:
			if bundle.position.distance_squared_to(center) <= radius * radius:
				choices[bundle.position] = bundle
		return choices

	func _take_route(options: Dictionary, goal: Vector3, path: PackedVector2Array) -> void:
		if not options.has(goal) or path.is_empty() or _rush > 0 or not _planned:
			return
		var selected: Variant = options[goal]
		if state == "home":
			if _stops != options:
				return
			_dock = goal
		elif selected is int:
			var scrap := world.scrap
			if scrap.state[selected] != 2 or scrap.claimed[selected] or scrap.p[selected] != goal:
				_planned = false
				return
			item = selected
			stash = null
		else:
			if not is_instance_valid(selected) or selected.is_queued_for_deletion() or selected.position.distance_to(goal) > 1:
				_planned = false
				return
			stash = selected
			item = -1
		_target = goal
		_route = path
		_node = 0
		# Join the route without doubling back to its start.
		var here := Vector2(position.x, position.z)
		for i in mini(24, path.size()):
			if here.distance_squared_to(path[i]) < here.distance_squared_to(path[_node]):
				_node = i
		_stuck = 0
		_best = INF

	func _drive(to: Vector3, speed: float, dt: float, trip := false) -> float:
		var here := Vector2(position.x, position.z)
		var target := Vector2(to.x, to.z)
		var dist := here.distance_to(target)
		if _target.distance_to(to) > 2 or (trip and _target.distance_to(to) > .5):
			_planned = false
			_target = to
			_best = INF
			_stuck = 0
			_route.clear()
		if dist < _best - .15:
			_best = dist
			_stuck = 0
		else:
			_stuck += dt
		var manager := world.bots
		var blocked := _stuck > (1.6 if _rush > 0 else .65) and _retry <= 0
		var plan := trip and not _planned and dist > 4 and _rush == 0
		if (plan or blocked) and not manager._asked and not is_instance_valid(manager._detour) and manager._runners.is_empty() and not manager._finder.busy():
			manager._detour = self
			manager._detour_goal = world.rally.at if _rush > 0 else to
			manager._finder.avoid = here.move_toward(target, 1.5) if blocked else Vector2.INF
			var goals: Array[Vector3] = [manager._detour_goal]
			if trip and _rush == 0:
				manager._options = _trip_options()
				manager._returning = state == "home"
				if not manager._options.is_empty():
					goals.assign(manager._options.keys())
				_planned = true
			manager._finder.find(world.trash, position, goals)
			if blocked:
				_retry = 3
		while _node < _route.size() and here.distance_to(_route[_node]) < .65:
			_node += 1
		if _node < _route.size():
			target = _route[_node]
		var d := Vector3(target.x - here.x, 0, target.y - here.y)
		if d.length() > .05:
			var dir := manager.lens.steer(d.normalized(), middle(), _radius, true)
			if world.rally.on() and (_sent or _rush > 0) and _stuck > .3:
				dir = d.normalized()
			_dodge -= dt
			if _dodge > 0 and _boost <= 0 and _node >= _route.size():
				dir = (_goal + dir * .3).normalized()
			yaw += angle_difference(yaw, atan2(-dir.x, -dir.z)) * (1.0 - exp(-7.0 * dt))
			var climb := maxf(0, -basis.y.dot(dir))
			_vel = lerpf(_vel, speed * (1 - climb), 1.0 - exp(-4.0 * dt))
			var motion := dir * minf(_vel * dt, d.length())
			var rallying := world.rally.on() and (_rush > 0 or _sent)
			if _boost > 0 and (trip or rallying):
				_hop(motion, dt)
				return maxf(dist, absf(position.y - to.y))
			shift(motion)
			# A grid route can clip the corner of a rotated scrap pile.
			var caught := trip and _travel.blocked and _travel.reason == "item" and _stuck > .3
			if _fall == 0 and (caught or (rallying and (_travel.blocked or _stuck > .55))):
				_takeoff = position.y
				_boost = .6
				world.fx._fire("spark", position, .45)
			elif _travel.blocked:
				_goal = d.normalized().cross(Vector3.UP) * (1 if index % 2 == 0 else -1)
				_dodge = .45
		if _stuck > 9:
			item = -1
			stash = null
			_think = 1
			_route.clear()
			_stuck = 0
		return maxf(dist, absf(position.y - to.y))

	## Thrusters carry a helper over a short obstruction on its route.
	## Sweep the body during takeoff and landing, just as for a flying hauler.
	func _hop(motion: Vector3, dt: float) -> void:
		var r := _foot()
		var centre := Vector3.UP * (r + .08)
		var tf := world.trash
		var to := position + motion
		if tf.wet(to):
			_boost = 0
			return
		var hit := tf.collide(to, r, Travel.STEP, _middle * 2)
		var lift := maxf(hit.y - position.y + .35, 0.0)
		var thrust := 8.0 if _rush > 0 else 6.0
		if hit.x or hit.z:
			# Follow the exposed edge of a wreck instead of climbing its face.
			var normal := Vector3(hit.x, 0, hit.z).normalized()
			var along := motion.slide(normal)
			if along.length_squared() > motion.length_squared() * .04:
				var next := position + along.normalized() * motion.length()
				var edge := tf.collide(next, r, Travel.STEP, _middle * 2)
				if edge.y <= next.y and not edge.x and not edge.z and _travel.clear_path(world, position + centre, next + centre, r):
					position = next
					return
			lift = maxf(lift, .5)
		to.y = position.y + minf(lift, dt * thrust)
		if lift == 0:
			_fall = minf(_fall + 16 * dt, 8)
			var landing := to - Vector3.UP * minf(_fall * dt, position.y - hit.y)
			var down := tf.collide(landing, r, Travel.STEP, _middle * 2)
			if not down.x and not down.z:
				to.y = maxf(landing.y, down.y)
		else:
			_fall = 0
		if not _travel.clear_path(world, position + centre, to + centre, r):
			# Slide along a facade toward the next corner. A roof is not a step.
			var side := motion.cross(Vector3.UP)
			if _along < _way.size():
				var look := _way[mini(_along + 12, _way.size() - 1)]
				if side.dot(Vector3(look.x, position.y, look.y) - position) < 0:
					side = -side
			for v: Vector3 in [side, -side]:
				var next := position + v
				var edge := tf.collide(next, r, Travel.STEP, _middle * 2)
				if edge.y <= next.y and not edge.x and not edge.z and _travel.clear_path(world, position + centre, next + centre, r):
					position = next
					return
			_boost = 0
			return
		if hit.y > to.y or hit.x or hit.z:
			to = position + Vector3.UP * dt * thrust
			# The rally uses the same jets as the catch-up animation.
			# A blocked wall has already stopped the horizontal sweep.
			var limit := _takeoff + (8.0 if _rush > 0 else 3.5)
			if to.y > limit or not _travel.clear_path(world, position + centre, to + centre, r):
				_boost = 0
				return
		if _travel.deck_between(world, to, position.y + Travel.STEP, to.y + _middle * 2):
			_boost = 0
			return
		position = to

	func _recover() -> void:
		var tf := world.trash
		for ring in range(1, 9):
			for k in 12:
				var at := position + Vector3.RIGHT.rotated(Vector3.UP, k * TAU / 12) * ring
				at.y = tf.support(at)
				if absf(at.y - position.y) > Travel.STEP + ring * Travel.DRIVE:
					continue
				if not _travel.stable(tf, at, _foot()):
					continue
				world.fx.life(position)
				position = at
				_fall = 0
				_stuck = 0
				_route.clear()
				_pop = .25
				world.fx.life(at)
				return

	func _ground(dt: float) -> void:
		var hit := world.trash.collide(position, _foot(), Travel.STEP, maxf(.6, _middle * 2))
		if position.y > hit.y + Travel.STEP:
			_fall += 16 * dt
			position.y = maxf(hit.y, position.y - _fall * dt)
		else:
			_fall = 0
			position.y = minf(hit.y, position.y + maxf(Travel.STEP, dt * 6))
		var f := Vector3(-sin(yaw), 0, -cos(yaw))
		var up := _travel.incline(world.trash, position, f, _foot())
		var embedded := hit.x * hit.x + hit.z * hit.z > .09
		if _stuck > .6 and _travel.reason == "wall":
			var centre := position + Vector3.UP * (_foot() + .06)
			embedded = embedded or not _travel.clear_path(world, centre, centre, _foot())
		if _fall == 0 and embedded:
			_unstable += dt
			if _unstable >= .75 and not cheer:
				_unstable = 0
				if not _travel.stable(world.trash, position, _foot()):
					_recover()
		else:
			_unstable = 0
		var angle := basis.y.angle_to(up)
		up = basis.y.slerp(up, minf(1.0, dt * PI * .5 / maxf(angle, .0001))).normalized()
		f = (f - up * f.dot(up)).normalized()
		basis = Basis(f.cross(up), up, -f).orthonormalized()

	const SWEEP := 2.0

	func _within_reach(bundle: ScrapBundles.Bundle) -> bool:
		var grip := collect_point()
		var target := bundle.collect_point()
		return grip.distance_squared_to(target) <= SWEEP * SWEEP and _travel.visible_from(world, grip, target)

	func _rally_bundle(from: Vector3) -> ScrapBundles.Bundle:
		var best: ScrapBundles.Bundle
		var distance := INF
		var grip := collect_point()
		for bundle in world.bundles.all:
			var d := grip.distance_squared_to(bundle.collect_point())
			if d >= distance or d > SWEEP * SWEEP or bundle.position.distance_squared_to(from) > Rally.AREA * Rally.AREA:
				continue
			if _travel.visible_from(world, grip, bundle.collect_point()):
				best = bundle
				distance = d
		return best

	func _picker(dt: float) -> void:
		var sp: float = 2.8 * Game.stat.bot_speed * eff() * picker.boost() * (1.0 - .1 * clampf(amount / Game.stat.bot_bin, 0, 1))
		var full: bool = amount >= Game.stat.bot_bin * .95
		if state == "home" or full:
			state = "home"
			var at := home()
			if world.truck and position.distance_to(at) > FOLLOW * 2:
				if player and position.distance_to(player.position) > 7:
					_drive(player.position, sp, dt)
				return
			if _drive(at, sp, dt, true) < 1.6:
				_unload(dt, at)
			return
		_think -= dt
		var called := world.rally.on()
		var from := world.rally.at if called else position
		var far := Rally.AREA if called else 95.0
		sp = _pace(sp)
		if _rush > 0:      # get there first, then look around
			_drive(_toward(world.rally.at), sp, dt)
			return
		# The nearest bundle to the call may be on top of the wreck. Recheck
		# along the approach and measure the same 2 m sweep as loose scrap
		# from the claw, even when the wheels cannot reach the bundle.
		_look_near -= dt
		if called and _look_near <= 0:
			_look_near = .1 / Game.stat.bot_speed
			var nearby := _rally_bundle(from)
			if nearby and nearby != stash:
				stash = nearby
				_target = Vector3.INF
				item = -1
				_route.clear()
				_stuck = 0
				_best = INF
		if is_instance_valid(stash) and not stash.is_queued_for_deletion() and stash.total > .01:
			var reached := called and _within_reach(stash)
			if reached or (_drive(stash.position, sp, dt, true) < 1.5 and is_instance_valid(stash)):
				_vel = 0
				_hit_t -= dt
				if _hit_t <= 0:
					_hit_t = .22
					world.bundles.give(stash, self, Game.stat.bot_bin - amount - world.scrap.coming(self))
			return
		stash = null
		if item < 0 or world.scrap.state[item] != 2 or world.scrap.claimed[item]:
			if _think <= 0:
				_think = .7 / Game.stat.bot_speed
				item = world.scrap.closest(from, far)
				stash = world.bundles.closest(from, far if item < 0 else from.distance_to(world.scrap.p[item]))
				if stash:
					item = -1
					return
			if item < 0 and called:      # wait for the breakers and the player to break something
				if not world.rally.reached(position):
					_drive(from, sp, dt)
				else:
					world.rally.spread(self, get_parent().bots, from, dt)
				return
			if item < 0:
				if amount > Game.stat.bot_bin * .2:
					state = "home"
				elif player and world.truck:
					_drive(player.position + Vector3(cos(index * 2.0), 0, sin(index * 2.0)) * 5, sp * .7, dt)
				elif player:
					_drive(home() + Vector3(cos(index * 2.0), 0, sin(index * 2.0)) * 4, sp * .5, dt)
				return
		if _drive(world.scrap.p[item], sp, dt, true) < 1.5:
			for slot in world.scrap.near_into(_scrap_ids, position, SWEEP, 8):
				var i := _scrap_ids[slot]
				if amount < Game.stat.bot_bin:
					world.scrap.pull_to(i, self)
			item = -1

	func _breaker(dt: float) -> void:
		if item >= 0 and world.lessons and world.lessons.manual(world.trash.pos[item]):
			item = -1
		_think -= dt
		# Somebody took it, or the call is over: back to its own work.
		if item >= 0 and (world.trash.alive[item] == 0 or world.trash.held.has(item) or _sent and not world.rally.on()):
			item = -1
		if item < 0:
			if _think > 0:
				return
			_think = .4
			item = _find()
			_sent = world.rally.on()
			if item < 0:
				_drive(player.position + Vector3(cos(index * 2.0), 0, sin(index * 2.0)) * 5 if world.truck and player else world.dropoff.to_global(Vector3(4 + index, 0, -4)), 1.5, dt)
				return
		var tf := world.trash
		var reach := tf.rad[item] + 1.3 + tier * .28
		var called := world.rally.on()
		var surface := tf.surface(item, middle()) if position.distance_to(tf.pos[item]) <= reach + tf.hgt[item] else tf.pos[item]
		if middle().distance_to(surface) > 1.4 + _foot() + tier * .28 or not _travel.visible_from(world, middle(), surface):
			var pace := _pace(1.5 * Game.stat.bot_speed * eff())
			var approach := tf.pos[item]
			if called and _rush == 0:
				var side := (position - approach).cross(Vector3.UP).normalized()
				approach += side * ((index % 3) - 1) * .85
			_drive(_toward(approach), pace, dt)
			_hit_t = .2
		else:
			_stuck = 0
			_rush = 0      # at work, so it has arrived, even if this lies a little away from the middle of the rally
			var d := tf.pos[item] - position
			yaw += angle_difference(yaw, atan2(-d.x, -d.z)) * (1.0 - exp(-8.0 * dt))
			if called:
				world.rally.spread(self, get_parent().bots, tf.pos[item], dt)
			var turn := world.bots.lens.swing(middle(), tf.pos[item], _radius)
			if turn:      # around the item, so it stays within reach
				var to := tf.pos[item] - d.rotated(Vector3.UP, turn * 1.6 * dt / maxf(1, Vector2(d.x, d.z).length()))
				shift(Vector3(to.x - position.x, 0, to.z - position.z))
			_hit_t -= dt
			if _hit_t <= 0:
				_hit_t = .55 * lerpf(1.6, 1.0, clampf(Game.stat.bot_speed - 1.0, 0, 1))
				_swing = 0
				var c := tf.center(item)
				var dmg: float = Game.stat.bot_power * eff() * Game.damage_mult(world.heal)
				for j in tf.near(c, .6):
					if world.lessons and world.lessons.manual(tf.pos[j]):
						continue
					tf.damage(j, dmg * (1.0 if j == item else .5), position, null, 0, Vector3.INF, "crew")
					if j == item:
						struck.emit(j)
				if player and position.distance_to(player.position) < 40:
					Sfx.play_at("bot_hit", position, -8)
					world.fx._fire("dust", c, .5)
		_swing = minf(1, _swing + dt * 4)
		if _parts.has("Arm"):
			_parts.Arm.rotation.x = -sin(_swing * PI) * .45 + .1
		if _parts.has("ArmB"):   # the second hammer strikes half a beat later
			_parts.ArmB.rotation.x = -sin(fposmod(_swing + .5, 1.0) * PI) * .45 * (1.0 if _swing < 1 else 0.0) + .1
		if _parts.has("ArmC"):
			_parts.ArmC.position.z = _ram_z - sin(_swing * PI) * .30 + .1

	## Nearest trash, preferring what is loose and small enough to finish.
	func _find() -> int:
		var tf := world.trash
		var rally := world.rally
		if rally.on():
			if rally.item >= 0 and tf.alive[rally.item] and not (world.lessons and world.lessons.manual(tf.pos[rally.item])):
				return rally.item
			for r in [Rally.AREA * .5, Rally.AREA]:
				var next := _nearest(rally.at, r)
				if next >= 0:
					return next
			_rush = 0      # nothing left there
		for r in [6.0, 14.0, 30.0, 60.0, 120.0]:
			var best := _nearest(position, r)
			if best >= 0:
				return best
		return -1

	## The closest to this bot of what lies within r of a place.
	func _nearest(around: Vector3, r: float) -> int:
		var tf := world.trash
		var best := -1
		var bs := INF
		for i in tf.near(around, r):
			if world.lessons and world.lessons.manual(tf.pos[i]):
				continue
			var s := position.distance_to(tf.pos[i]) + tf.hp[i] / maxf(Game.stat.bot_power, .1) * .02
			if s < bs:
				bs = s
				best = i
		return best

	func _hauler(dt: float) -> void:
		var sp: float = 6.5 * Game.stat.bot_speed * eff()
		var to: Vector3
		var cap: float = Game.stat.bot_bin * 4.0 * eff()
		if world is MetroWorld and (world as MetroWorld).works.stage > 0:
			if not platform:
				var kit := (world as MetroWorld).siding
				platform = kit.beam(Vector3.DOWN * .12, Vector3(2.4, .14, 1.7), NeighborhoodJob.BRASS, _model)
				_parts["Platform"] = platform
				_measure()
			platform.visible = not _ghost
			cap *= 2
		var available := state != "home" and not _far_from_home()
		var loaded := func(p: Player) -> bool: return available and p.carried > minf(p.capacity() * .45, cap) and not p.near_base and p.truck == null
		var who := world.players[index % world.players.size()]
		if state != "home":
			var best := -INF
			for p in world.players:
				if not loaded.call(p):
					continue
				var score := p.carried / p.capacity() + p.haul_wait / 10.0
				# Spread drones across requests before doubling up.
				for other in world.bots.bots:
					if other != self and other.state != "home" and other._pickup == p:
						score -= 2.0
				if score > best:
					best = score
					who = p
			_pickup = who if best > -INF else null
		if state == "home":
			var at := home()
			to = at + Vector3(0, 3.4, 0)
			if position.distance_to(to) < 1.2 and _travel.clear_path(world, position, to, .12):
				_deliver(at)
				state = "seek"
		else:
			var orbit := 2.6 + tier * .7   # bigger drones keep more distance from the player and each other
			var n := index / world.players.size()
			to = world.bots.lens.station(who, n, _t, orbit, 2.6 + who.rig.size + tier * .35 + index * .4, _radius)
			# Approach the player's road before tracking a moving orbit under cover.
			if world is MetroWorld and position.distance_to(who.position) > 7 and _travel.deck_between(world, who.position, who.position.y + 2, who.position.y + 40):
				to = who.position + Vector3.UP * 3.6
			if loaded.call(who):
				# Approach the hopper from above even when the orbit crosses a building.
				to = who.rig.hopper_pos() + Vector3.UP * (2.5 + .25 * tier)
				_check_pad -= dt
				if _check_pad <= 0 or _pad.distance_squared_to(to) > .25:
					_pad = to
					_check_pad = .4
					_approach = Vector3.ZERO
					for k in range(-1, 8):
						var offset := Vector3.ZERO if k < 0 else Vector3.RIGHT.rotated(Vector3.UP, k * TAU / 8) * 3.0
						var station := to + offset
						if _travel.clear_path(world, station + Vector3.UP * 28, station, _radius, RID(), true) and _travel.visible_from(world, who.rig.hopper_pos(), station):
							_approach = offset
							break
				to += _approach
			if position.distance_to(to) < 2.6 and loaded.call(who) and _travel.visible_from(world, who.rig.hopper_pos(), position):
				load_ = who.take_from_hopper(cap)
				amount = 0
				for units in load_:
					amount += units
				who.haul_wait = 0
				for k in 4:
					world.toss(who.rig.hopper_pos(), position)
				Sfx.play_at("bot_chirp", position, -6)
				state = "home"
		to = _flight_goal(to, dt)
		var d := to - position
		var dist := d.length()
		_vel = lerpf(_vel, minf(sp, dist * 2.5), 1.0 - exp(-3.0 * dt))
		var dir := d.normalized() if _bypass.is_finite() else world.bots.lens.steer(d.normalized(), middle(), _radius, false)
		if Vector2(d.x, d.z).length() > 10 and d.y < 0:
			dir = Vector3(dir.x, 0, dir.z).normalized()
		var motion := dir * minf(_vel * dt, dist)
		position = _travel.fly(world.trash, position, motion, _radius, 2.4, _vel, dt)
		if Vector2(d.x, d.z).length() > .6:
			yaw += angle_difference(yaw, atan2(-d.x, -d.z)) * (1.0 - exp(-4.0 * dt))
		rotation = Vector3(-minf(.35, _vel * .03), yaw, sin(_t * 1.7) * .04)
		_spin(dt)
		for q in [["ClawL", 1.0], ["ClawR", -1.0]]:
			if _parts.has(q[0]):
				_parts[q[0]].rotation = Vector3(sin(_t * 1.4 + q[1]) * .12 - (.35 if state == "home" else 0.0), 0, 0)

	## Keep the waypoint until level with the destination, or the drone
	## turns back under the bridge the instant it clears the edge.
	func _flight_goal(to: Vector3, dt := 1.0 / 60) -> Vector3:
		if not world is MetroWorld:
			return to
		_bypass_retry -= dt
		_bypass_left -= dt
		if _bypass_left <= 0 or _bypass_target.distance_squared_to(to) > 144:
			_bypass = Vector3.INF
		if _bypass.is_finite():
			var across := Vector3(_bypass.x, position.y, _bypass.z)
			if position.distance_to(across) > .15:
				return across
			if absf(position.y - _bypass.y) > .06:
				return Vector3(position.x, _bypass.y, position.z)
			_bypass = Vector3.INF
		var low := minf(position.y, to.y)
		var high := maxf(position.y, to.y)
		if _bypass_retry > 0 or not _travel.deck_between(world, position, low, high):
			return to
		var direction := Vector3(to.x - position.x, 0, to.z - position.z).normalized()
		if direction.is_zero_approx():
			direction = Vector3.RIGHT
		for ring in range(2, 49, 2):
			for k in 12:
				var side := direction.rotated(Vector3.UP, k * TAU / 12)
				var edge := position + side * ring
				var across := edge + side * (_radius + .5)
				if _travel.deck_between(world, edge, low - .5, high + .5):
					continue
				var exit := Vector3(across.x, to.y, across.z)
				if world.trash.support(exit) + 2.4 > exit.y:
					continue
				if _travel.clear_path(world, position, across, _radius, RID(), true) \
						and _travel.clear_path(world, across, exit, _radius, RID(), true) \
						and _travel.clear_path(world, exit, to, _radius, RID(), true):
					_bypass = exit
					_bypass_target = to
					_bypass_left = 5 + ring / 3.0 + (high - low) / 4
					return across
		_bypass_retry = .5
		return to

	func _spin(dt: float) -> void:
		for i in 8:
			if _parts.has("Rotor%d" % i):
				_parts["Rotor%d" % i].rotation.y += dt * 38 * (1 if i % 2 else -1)

	func _sower(dt: float) -> void:
		_think -= dt
		if _think <= 0 or _drive(_dest, 1.5 * Game.stat.bot_speed * eff(), dt) < 1.0:
			_think = 24
			var best := position
			var bs := -INF
			for k in 14:
				var field := world.def.bounds.grow(-6)
				if world.truck and player:
					field = field.intersection(Rect2(player.position.x - 45, player.position.z - 45, 90, 90))
				var x := randf_range(field.position.x, field.end.x)
				var z := randf_range(field.position.y, field.end.y)
				if world.is_water(x, z):
					continue
				var h := world.heal_at(x, z)
				var s := (1.0 - absf(h - .55)) * 40 + world.natural_at(x, z) * 25 - position.distance_to(Vector3(x, 0, z)) * .25
				if s > bs:
					bs = s
					best = Vector3(x, world.trash.support(Vector3(x, position.y, z)), z)
			_dest = best
		_hit_t -= dt
		if _hit_t <= 0:
			_hit_t = 1.4
			world.boost_heal(position.x, position.z, 7.0, .05 * eff())
			if player and position.distance_to(player.position) < 45:
				world.fx.life(position + Vector3(0, .4, 0))
		_walk()

	func _walk() -> void:
		for i in 6:
			if _parts.has("Leg%d" % i):
				_parts["Leg%d" % i].rotation = Vector3(sin(_t * 5 + i * PI * .5) * .12, 0, cos(_t * 5 + i * PI * .5) * .08)

	var _dest := Vector3.ZERO
