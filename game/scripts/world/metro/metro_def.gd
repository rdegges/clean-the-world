class_name MetroDef
extends "res://scripts/world/cities/portland.gd"
## Portland at its true size. The ground, the streets and the houses come from the bake, see CityStream. This has the rest: where the base
## stands, the districts and the air.

const DISTRICTS := "res://data/portland_districts.json"
const SHIFT := Vector3(774, 0, 1635)      ## from the small city that the opening was filmed in

var stream: CityStream


func _init() -> void:
	super()
	bounds = CityStream.EXTENT.grow(-60)
	base = Vector3(784, 0, 1655)
	spawn = base + Vector3(8, 0, -7)
	water_level = 2.0
	peaks = []
	bridges = []
	collision_boxes = {}
	zones = []


## The districts have their places from the bake, and their words from the table.
func read(from: CityStream) -> void:
	stream = from
	var words := {}
	for d: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(DISTRICTS)):
		words[d.id] = d
	for d: Dictionary in from.districts:
		var w: Dictionary = words[d.id]
		var hearts := []
		for h in d.hearts:
			hearts.append({"pos": Vector2(h.pos[0], h.pos[1]), "radius": float(h.radius)})
		zones.append({"id": d.id, "name": w.name, "stage": int(w.stage), "memory": w.memory, "capsules": w.capsules, "pos": Vector2(d.pos[0], d.pos[1]), "radius": float(d.radius),
			"hearts": hearts, "tiers": d.tiers})
	var up := from.ground(base.x, base.z)
	for k in opening.path:
		for i in [1, 2]:
			k[i] += SHIFT + Vector3(0, up, 0)


func height(x: float, z: float) -> float:
	return stream.ground(x, z)


func ground(x: float, z: float) -> Color:
	var k := stream.kind(x, z)
	return Color(0, 0, 0) if k == CityStream.DIRT or k == CityStream.GRASS else Color(0, 0, 1) if k == CityStream.SAND else Color(1, 0, 0) if k == CityStream.ASPHALT else Color(0, 1, 0)


func build(_w: CityWorld) -> void:
	pass
