class_name Cranes
extends Node3D
## The scrap cranes of the streamed city. data/cranes.json has their places: each stands clear of houses, water and main streets, with a
## pile over its foot. "drop" is the direction of its pile in degrees, from east over south, towards the nearest street.
## Saved in Game.city_state().cranes, by the id of each site, so new sites can be added.

signal told(title: String, sub: String, body: String)

const SITES := "res://data/cranes.json"
const PRICE := 1500.0                ## Watts for the first one
const DEARER := 1.9                  ## each further one costs this many times as much

var world: MetroWorld
var all: Array[Crane] = []


static func sites() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(SITES))


func setup() -> void:
	var st: Dictionary = Game.city_state(world.key).get("cranes", {})
	for site: Dictionary in sites():
		var c := Crane.new()
		c.world = world
		c.all = self
		add_child(c)
		c.setup(site)
		c.restore(st.get(site.id, {}))
		c.found.connect(func():
			Sfx.play("memory_found", -8)
			told.emit("SCRAP CRANE", c.title.to_upper(), "Clear the trash around its foot, then power it with Watts."))
		c.powered.connect(func():
			told.emit("CRANE RUNNING", c.title.to_upper(), "Park 5–12 m away. Use the switch to set the truck drop. Link two cranes for a city job."))
		all.append(c)


func store() -> void:
	var st := {}
	for c in all:
		st[c.id] = c.store()
	Game.city_state(world.key)["cranes"] = st


func running() -> int:
	return all.reduce(func(n: int, c: Crane): return n + int(c.own), 0)


func price() -> float:
	return roundf(PRICE * pow(DEARER, running()) / 100) * 100


## What the claws hold, for the save: [[where, units], ...].
func in_claws() -> Array:
	return all.map(func(c: Crane): return [c.drop, c.load_])


## Those that a player knows, for the compass and the map.
func known() -> Array[Crane]:
	return all.filter(func(c: Crane): return c.seen)


## Source for Interact.
func offer(p: Player) -> Dictionary:
	if p.truck or p.carry.holding():
		return {}
	for c in all:
		if c.free and not c.own and c.position.distance_to(p.position) < Crane.BESIDE:
			var hint := " • Hold [%s] for a free grab" % p.seat.glyph("scan") if not c.picks else ""
			return {"text": "Power crane • %s W" % Game.fmt(price()) + hint, "priority": 12, "at": c.position, "run": c.power.bind(p)}
		if c.own and c.position.distance_to(p.position) < Crane.BESIDE and world.truck.own and world.truck.riders.is_empty():
			var gap := c.position.distance_to(world.truck.position)
			if gap >= 5 and gap <= 12:
				return {"text": "Set crane drop toward truck", "priority": 12, "at": c.position, "run": c.link.bind(p)}
	return {}
